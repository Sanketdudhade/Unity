import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/bom_document_status.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/bom_document_tracker.dart';

class _User extends AuthNotifier {
  _User(this.role);
  final UserRole role;
  @override
  AuthState build() => AuthState.authenticated(
    AppUserModel(
      uid: 'operator',
      fullName: 'Operator',
      email: 'user@example.org',
      role: role,
      organizationId: 'factory',
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  );
}

class _Repository extends Fake implements ProductionRepository {
  final changes = StreamController<BomDocumentStatus>.broadcast();
  final data = <String, dynamic>{};
  bool fail = false;
  int writes = 0;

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

Widget _screen(
  _Repository repo, {
  OrderProcessModel stage = _stage,
  UserRole role = UserRole.employee,
}) => ProviderScope(
  overrides: [
    authStateProvider.overrideWith(() => _User(role)),
    productionRepositoryProvider.overrideWithValue(repo),
  ],
  child: MaterialApp(
    home: Scaffold(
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
);

void main() {
  test('BOM stage is identified by name across current and legacy workflows', () {
    expect(_stage.isBomStage, isTrue);
    expect(_stage.copyWith(name: 'bom release', sequence: 7).isBomStage, isTrue);
    expect(_stage.copyWith(name: 'Bill of Materials').isBomStage, isTrue);
    expect(_stage.copyWith(name: 'RFQ received').isBomStage, isFalse);
    expect(_stage.copyWith(name: 'M/G').isBomStage, isFalse);
  });

  test('unrecorded, no and yes are distinct, and round-trip with the work order', () {
    final original = BomDocumentStatus.fromMap({});
    expect(original.quotationIssued, isNull);
    expect(original.poReceived, isNull);
    expect(original.toMap(), isEmpty);
    final date = DateTime(2026, 12, 28);
    final status = BomDocumentStatus(quotationIssued: false, poReceived: true, poUpdatedAt: date);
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
    final patch = BomDocument.quotation.update(true);
    expect(patch.keys, unorderedEquals(['quotationIssued', 'quotationIssuedUpdatedAt', 'updatedAt']));
    expect(patch['quotationIssued'], isTrue);
    expect(BomDocument.customerPo.update(false)['poReceived'], isFalse);
  });

  testWidgets('independent answers update the summary and persist on reopen', (tester) async {
    final repo = _Repository();
    addTearDown(repo.changes.close);
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_screen(repo));
    await tester.pumpAndSettle();
    expect(find.text('Not recorded'), findsNWidgets(2));
    Future<void> choose(String key, String choice) async {
      await tester.tap(
        find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(choice)).first,
      );
      await tester.pumpAndSettle();
    }

    await choose('poReceived', 'Yes');
    expect(find.text('Customer PO received · Yes'), findsOneWidget);
    expect(find.text('Quotation issued · Not recorded'), findsOneWidget);
    await choose('quotationIssued', 'No');
    expect(find.text('Quotation issued · No'), findsOneWidget);
    await choose('quotationIssued', 'Yes');
    await choose('poReceived', 'No');
    expect(repo.writes, 4);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(850, 720);
    await tester.pumpWidget(_screen(repo, role: UserRole.admin));
    await tester.pumpAndSettle();
    expect(find.text('Customer PO received · No'), findsOneWidget);
    expect(find.text('Quotation issued · Yes'), findsOneWidget);
    expect(find.textContaining('Updated 07 Oct 2026'), findsNWidgets(2));
    repo.fail = true;
    await choose('poReceived', 'Yes');
    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(find.text('Customer PO received · No'), findsOneWidget);
  });

  testWidgets('non-assignees see read-only status, other stages hide tracking', (tester) async {
    final repo = _Repository();
    addTearDown(repo.changes.close);
    await tester.pumpWidget(_screen(repo, stage: _stage.copyWith(assignedEmployeeUid: 'other')));
    await tester.pumpAndSettle();
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('Quotation issued · Not recorded'), findsNWidgets(2));
    await tester.pumpWidget(_screen(repo, stage: _stage.copyWith(name: 'Assembly')));
    await tester.pumpAndSettle();
    expect(find.byType(BomDocumentBadges), findsNothing);
    expect(repo.writes, 0);
  });
}
