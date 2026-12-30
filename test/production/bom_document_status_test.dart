import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/widgets/assigned_bom_documents_section.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/bom_document_status.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/bom_document_tracker.dart';

AppUserModel _buildUser({
  required String uid,
  required String fullName,
  UserRole role = UserRole.employee,
  bool isActive = true,
}) => AppUserModel(
  uid: uid,
  fullName: fullName,
  email: '$uid@example.org',
  role: role,
  organizationId: 'factory',
  isActive: isActive,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _User extends AuthNotifier {
  _User(this.user);
  final AppUserModel user;
  @override
  AuthState build() => AuthState.authenticated(user);
}

class _Repository extends Fake implements ProductionRepository {
  final changes = StreamController<BomDocumentStatus>.broadcast();
  final data = <String, dynamic>{};
  bool fail = false;
  bool assignFail = false;
  int writes = 0;
  int assignWrites = 0;

  @override
  Stream<BomDocumentStatus> streamBomDocuments(String orgId, String orderId) async* {
    expect((orgId, orderId), ('factory', 'WO1'));
    yield BomDocumentStatus.fromMap(data);
    yield* changes.stream;
  }

  @override
  Future<void> updateBomDocument({
    required String orgId,
    required String orderId,
    required BomDocument document,
    required bool value,
  }) async {
    expect((orgId, orderId), ('factory', 'WO1'));
    if (fail) throw StateError('write failed');
    writes++;
    data[document.field] = value;
    data[document.updatedField] = Timestamp.fromDate(DateTime(2026, 10, 7, 10));
    changes.add(BomDocumentStatus.fromMap(data));
  }

  @override
  Future<void> assignBomDocumentEmployee({
    required String orgId,
    required String orderId,
    required BomDocument document,
    required String? employeeUid,
    required String? employeeName,
  }) async {
    expect((orgId, orderId), ('factory', 'WO1'));
    if (assignFail) throw StateError('assign failed');
    assignWrites++;
    final cleanUid = employeeUid?.trim() ?? '';
    final cleanName = employeeName?.trim() ?? '';
    if (cleanUid.isEmpty) {
      data.remove(document.assigneeUidField);
      data.remove(document.assigneeNameField);
    } else {
      data[document.assigneeUidField] = cleanUid;
      if (cleanName.isEmpty) {
        data.remove(document.assigneeNameField);
      } else {
        data[document.assigneeNameField] = cleanName;
      }
    }
    changes.add(BomDocumentStatus.fromMap(data));
  }
}

const _stage = OrderProcessModel(
  id: 'bom',
  orderId: 'WO1',
  templateStepId: 'cut_1',
  name: 'BOM',
  sequence: 1,
  targetQty: 4,
  assignedEmployeeUid: 'operator',
);

final _employees = [
  _buildUser(uid: 'alice', fullName: 'Alice Patel'),
  _buildUser(uid: 'bob', fullName: 'Bob Rao'),
  _buildUser(uid: 'inactive', fullName: 'Inactive User', isActive: false),
];

Widget _screen(
  _Repository repo, {
  OrderProcessModel stage = _stage,
  AppUserModel? user,
  List<AppUserModel>? employees,
  double textScale = 1.0,
}) {
  final activeUser = user ?? _buildUser(uid: 'operator', fullName: 'Operator');
  return ProviderScope(
    key: ValueKey('${activeUser.uid}:${activeUser.role.name}:${stage.name}:${stage.assignedEmployeeUid}'),
    overrides: [
      authStateProvider.overrideWith(() => _User(activeUser)),
      productionRepositoryProvider.overrideWithValue(repo),
      if (employees != null) employeesStreamProvider.overrideWith((ref) => Stream.value(employees)),
    ],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                BomDocumentTracker(stage: stage, orderId: 'WO1'),
                BomDocumentTracker(stage: stage, orderId: 'WO1', summary: true),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('BOM stage is identified by name across current and legacy workflows', () {
    expect(_stage.isBomStage, isTrue);
    expect(_stage.copyWith(name: 'bom release', sequence: 7).isBomStage, isTrue);
    expect(_stage.copyWith(name: 'Bill of Materials').isBomStage, isTrue);
    expect(_stage.copyWith(name: 'RFQ received').isBomStage, isFalse);
    expect(_stage.copyWith(name: 'M/G').isBomStage, isFalse);
  });

  test('unrecorded, no, yes and per-document assignees round-trip with the work order', () {
    final original = BomDocumentStatus.fromMap({});
    expect(original.quotationIssued, isNull);
    expect(original.poReceived, isNull);
    expect(original.quotationAssigneeUid, isNull);
    expect(original.poAssigneeUid, isNull);
    expect(original.toMap(), isEmpty);
    expect(original.visibleDocuments(isAdmin: true, uid: 'admin'), BomDocument.values);
    expect(original.visibleDocuments(isAdmin: false, uid: 'alice'), isEmpty);

    final date = DateTime(2026, 12, 28);
    final status = BomDocumentStatus(
      quotationIssued: false,
      poReceived: true,
      poUpdatedAt: date,
      quotationAssigneeUid: 'alice',
      quotationAssigneeName: 'Alice Patel',
      poAssigneeUid: 'bob',
      poAssigneeName: 'Bob Rao',
    );
    final order = ProductionOrder(
      id: '1',
      orderNumber: 'WO1',
      productName: 'A',
      targetQuantity: 2,
      unit: 'pcs',
      status: 'scheduled',
      priority: 'normal',
      bomDocuments: status,
    );
    final saved = BomDocumentStatus.fromMap(order.copyWith(priority: 'high').toMap());
    expect(saved.quotationIssued, isFalse);
    expect(saved.poReceived, isTrue);
    expect(saved.poUpdatedAt, date);
    expect(saved.quotationUpdatedAt, isNull);
    expect(saved.quotationAssigneeUid, 'alice');
    expect(saved.quotationAssigneeName, 'Alice Patel');
    expect(saved.poAssigneeUid, 'bob');
    expect(saved.poAssigneeName, 'Bob Rao');

    expect(saved.visibleDocuments(isAdmin: false, uid: 'alice'), [BomDocument.quotation]);
    expect(saved.visibleDocuments(isAdmin: false, uid: 'bob'), [BomDocument.customerPo]);
    expect(saved.visibleDocuments(isAdmin: false, uid: 'other'), isEmpty);
    expect(saved.visibleDocuments(isAdmin: true, uid: 'other'), BomDocument.values);

    final answerPatch = BomDocument.quotation.update(true);
    expect(answerPatch.keys, unorderedEquals(['quotationIssued', 'quotationIssuedUpdatedAt', 'updatedAt']));
    expect(answerPatch['quotationIssued'], isTrue);
    expect(BomDocument.customerPo.update(false)['poReceived'], isFalse);

    final assignPatch = BomDocument.quotation.assignUpdate(uid: 'alice', name: 'Alice Patel');
    expect(
      assignPatch.keys,
      unorderedEquals(['quotationIssuedAssigneeUid', 'quotationIssuedAssigneeName', 'updatedAt']),
    );
    expect(assignPatch['quotationIssuedAssigneeUid'], 'alice');
    expect(assignPatch['quotationIssuedAssigneeName'], 'Alice Patel');

    final clearPatch = BomDocument.customerPo.assignUpdate(uid: '', name: null);
    expect(clearPatch['poReceivedAssigneeUid'], isA<FieldValue>());
    expect(clearPatch['poReceivedAssigneeName'], isA<FieldValue>());
  });

  testWidgets('assigned employee sees and edits only their assigned document', (tester) async {
    final repo = _Repository();
    repo.data.addAll({
      BomDocument.quotation.assigneeUidField: 'alice',
      BomDocument.quotation.assigneeNameField: 'Alice Patel',
      BomDocument.customerPo.assigneeUidField: 'bob',
      BomDocument.customerPo.assigneeNameField: 'Bob Rao',
    });
    addTearDown(repo.changes.close);
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final alice = _buildUser(uid: 'alice', fullName: 'Alice Patel');
    final bob = _buildUser(uid: 'bob', fullName: 'Bob Rao');

    await tester.pumpWidget(_screen(repo, user: alice));
    await tester.pumpAndSettle();

    expect(find.text('Quotation issued?'), findsOneWidget);
    expect(find.text('Customer PO received?'), findsNothing);
    expect(find.text('Quotation issued · Not recorded'), findsOneWidget);
    expect(find.textContaining('Customer PO received'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);

    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('quotationIssued')), matching: find.text('Yes')).first,
    );
    await tester.pumpAndSettle();
    expect(repo.writes, 1);
    expect(find.text('Quotation issued · Yes'), findsOneWidget);
    expect(find.textContaining('Updated 07 Oct 2026'), findsOneWidget);

    repo.fail = true;
    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('quotationIssued')), matching: find.text('No')).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(find.text('Quotation issued · Yes'), findsOneWidget);

    // Bob only sees and edits Customer PO received.
    repo.fail = false;
    await tester.pumpWidget(_screen(repo, user: bob));
    await tester.pumpAndSettle();
    expect(find.text('Customer PO received?'), findsOneWidget);
    expect(find.text('Quotation issued?'), findsNothing);
    expect(find.text('Customer PO received · Not recorded'), findsOneWidget);
    expect(find.textContaining('Quotation issued'), findsNothing);
  });

  testWidgets('unassigned employees see nothing and non-BOM stages hide tracking', (tester) async {
    final repo = _Repository();
    repo.data.addAll({
      BomDocument.quotation.assigneeUidField: 'alice',
      BomDocument.quotation.assigneeNameField: 'Alice Patel',
    });
    addTearDown(repo.changes.close);

    final bystander = _buildUser(uid: 'other', fullName: 'Other Employee');
    await tester.pumpWidget(_screen(repo, user: bystander));
    await tester.pumpAndSettle();
    expect(find.text('Customer documents'), findsNothing);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.byType(BomDocumentBadges), findsNothing);
    expect(find.textContaining('Quotation issued'), findsNothing);
    expect(find.textContaining('Customer PO received'), findsNothing);

    // Even a standalone BomDocumentBadges hides documents not assigned to the employee.
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('badges-only'),
        overrides: [authStateProvider.overrideWith(() => _User(bystander))],
        child: MaterialApp(
          home: Scaffold(
            body: BomDocumentBadges(status: BomDocumentStatus.fromMap(repo.data)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Quotation issued'), findsNothing);
    expect(find.textContaining('Customer PO received'), findsNothing);

    // Non-BOM stage hides tracking even for admins.
    final admin = _buildUser(uid: 'admin', fullName: 'Admin', role: UserRole.admin);
    await tester.pumpWidget(
      _screen(
        repo,
        stage: _stage.copyWith(name: 'Assembly'),
        user: admin,
        employees: _employees,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Customer documents'), findsNothing);
    expect(find.byType(BomDocumentBadges), findsNothing);
    expect(repo.writes, 0);
  });

  testWidgets('admin assigns, reassigns, and clears each document independently without overflow', (
    tester,
  ) async {
    final repo = _Repository();
    // Simulate a legacy deactivated assignee on Customer PO received.
    repo.data.addAll({
      BomDocument.customerPo.assigneeUidField: 'legacy',
      BomDocument.customerPo.assigneeNameField: 'Former Staff',
    });
    addTearDown(repo.changes.close);
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final admin = _buildUser(uid: 'admin', fullName: 'Admin User', role: UserRole.admin);
    await tester.pumpWidget(_screen(repo, user: admin, employees: _employees, textScale: 1.2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Quotation issued?'), findsOneWidget);
    expect(find.text('Customer PO received?'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
    expect(find.text('Former Staff'), findsOneWidget);

    // Assign Quotation issued to Alice Patel.
    await tester.tap(find.byKey(const ValueKey('quotationIssuedAssigneeUid:')));
    await tester.pumpAndSettle();
    expect(find.text('Inactive User'), findsNothing);
    await tester.tap(find.text('Alice Patel').last);
    await tester.pumpAndSettle();
    expect(repo.assignWrites, 1);
    expect(repo.data[BomDocument.quotation.assigneeUidField], 'alice');
    expect(repo.data[BomDocument.customerPo.assigneeUidField], 'legacy');

    // Reassign Customer PO received to Bob Rao.
    await tester.ensureVisible(find.byKey(const ValueKey('poReceivedAssigneeUid:legacy')));
    await tester.tap(find.byKey(const ValueKey('poReceivedAssigneeUid:legacy')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bob Rao').last);
    await tester.pumpAndSettle();
    expect(repo.assignWrites, 2);
    expect(repo.data[BomDocument.quotation.assigneeUidField], 'alice');
    expect(repo.data[BomDocument.customerPo.assigneeUidField], 'bob');

    // Assignment failure surfaces inline error without clobbering existing assignee.
    repo.assignFail = true;
    await tester.ensureVisible(find.byKey(const ValueKey('quotationIssuedAssigneeUid:alice')));
    await tester.tap(find.byKey(const ValueKey('quotationIssuedAssigneeUid:alice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unassigned (Admin only)').last);
    await tester.pumpAndSettle();
    expect(find.text('Could not update assignment. Try again.'), findsOneWidget);
    expect(repo.data[BomDocument.quotation.assigneeUidField], 'alice');

    // Clear Quotation issued back to unassigned; Customer PO stays assigned to Bob.
    repo.assignFail = false;
    await tester.tap(find.byKey(const ValueKey('quotationIssuedAssigneeUid:alice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unassigned (Admin only)').last);
    await tester.pumpAndSettle();
    expect(repo.data[BomDocument.quotation.assigneeUidField], isNull);
    expect(repo.data[BomDocument.customerPo.assigneeUidField], 'bob');

    // Desktop width check.
    tester.view.physicalSize = const Size(850, 720);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('employee dashboard section shows assigned customer documents without BOM stage', (
    tester,
  ) async {
    final repo = _Repository();
    addTearDown(repo.changes.close);
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final order = ProductionOrder(
      id: 'WO1',
      orderNumber: 'UT NO.3185',
      productName: 'PIERCING TOOL',
      targetQuantity: 1,
      unit: 'PCS',
      status: 'in_production',
      priority: 'normal',
      bomDocuments: const BomDocumentStatus(
        quotationAssigneeUid: 'aniket',
        quotationAssigneeName: 'Aniket Bankar',
        poAssigneeUid: 'aniket',
        poAssigneeName: 'Aniket Bankar',
      ),
    );
    final ordersController = StreamController<List<ProductionOrder>>.broadcast();
    addTearDown(ordersController.close);

    Widget buildDashboardFor(AppUserModel user) => ProviderScope(
      key: ValueKey('dash_${user.uid}'),
      overrides: [
        authStateProvider.overrideWith(() => _User(user)),
        productionRepositoryProvider.overrideWithValue(repo),
        assignedBomDocumentOrdersProvider.overrideWith((ref) => ordersController.stream),
      ],
      child: const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.2)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: AssignedBomDocumentsSection(),
            ),
          ),
        ),
      ),
    );

    final aniket = _buildUser(uid: 'aniket', fullName: 'Aniket Bankar');
    await tester.pumpWidget(buildDashboardFor(aniket));
    ordersController.add([order]);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Assigned Customer Documents'), findsOneWidget);
    expect(find.text('UT NO.3185'), findsOneWidget);
    expect(find.text('PIERCING TOOL'), findsOneWidget);
    expect(find.text('Quotation issued?'), findsOneWidget);
    expect(find.text('Customer PO received?'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('emp_WO1_quotationIssued')),
            matching: find.text('Yes'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(repo.writes, 1);

    // Emit updated order state and verify partial assignment isolation.
    ordersController.add([
      order.copyWith(
        bomDocuments: const BomDocumentStatus(
          quotationIssued: true,
          quotationAssigneeUid: 'aniket',
          quotationAssigneeName: 'Aniket Bankar',
          poAssigneeUid: 'bob',
          poAssigneeName: 'Bob Rao',
        ),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Quotation issued?'), findsOneWidget);
    expect(find.text('Customer PO received?'), findsNothing);
    expect(find.text('1'), findsOneWidget);

    // Bystander sees nothing at all.
    final other = _buildUser(uid: 'other', fullName: 'Other User');
    await tester.pumpWidget(buildDashboardFor(other));
    ordersController.add([order]);
    await tester.pumpAndSettle();
    expect(find.text('Assigned Customer Documents'), findsNothing);
    expect(find.text('UT NO.3185'), findsNothing);

    // Verify failure message renders cleanly on write failure.
    await tester.pumpWidget(buildDashboardFor(aniket));
    ordersController.add([order]);
    await tester.pumpAndSettle();
    repo.fail = true;
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('emp_WO1_poReceived')),
            matching: find.text('No'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
