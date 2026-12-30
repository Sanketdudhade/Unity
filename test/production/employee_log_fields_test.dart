import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/process_update_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';

class _MockProductionRepo extends Mock implements ProductionRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FakeAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const ProcessUpdateModel(
        id: '',
        actorUid: 'u',
        actorName: 'n',
        deltaCompletedQty: 0,
      ),
    );
  });

  final now = DateTime(2026, 12, 30);
  final order = ProductionOrder(
    id: 'order-1',
    orderNumber: 'WO-1001',
    productName: 'FORMING TOOL',
    targetQuantity: 1,
    unit: 'PCS',
    status: 'in_production',
    priority: 'normal',
    startDate: now,
  );
  final process = OrderProcessModel(
    id: 'proc-1',
    orderId: 'order-1',
    templateStepId: 's1',
    name: 'M&G',
    sequence: 4,
    targetQty: 1,
    status: 'IN_PROGRESS',
    assignedEmployeeUid: 'emp-1',
    assignedEmployeeName: 'Rahul',
  );

  Future<void> pumpDialog(
    WidgetTester tester, {
    required AppUserModel user,
    required _MockProductionRepo repo,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(user)),
          ),
          productionRepositoryProvider.overrideWithValue(repo),
          orderProcessesStreamProvider('order-1').overrideWith(
            (ref) => Stream.value([process]),
          ),
          processUpdatesStreamProvider((orderId: 'order-1', processId: 'proc-1'))
              .overrideWith((ref) => Stream.value(const <ProcessUpdateModel>[])),
          employeesStreamProvider.overrideWith(
            (ref) => Stream.value(const <AppUserModel>[]),
          ),
          productsStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProductModel>[]),
          ),
          jobworkPosStreamProvider('order-1').overrideWith(
            (ref) => Stream.value(const []),
          ),
          jobworkVendorsProvider.overrideWith(
            (ref) => Stream.value(const VendorDirectory([], {})),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: ProcessStageActionsDialog(
              order: order,
              process: process,
              allStageStatuses: const {4: 'IN_PROGRESS'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('hides Produced Today and Hours Spent for employee and saves null hours',
      (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = _MockProductionRepo();
    when(
      () => repo.logProcessUpdate(
        orgId: any(named: 'orgId'),
        orderId: any(named: 'orderId'),
        processId: any(named: 'processId'),
        update: any(named: 'update'),
      ),
    ).thenAnswer((_) async {});

    final employee = AppUserModel(
      uid: 'emp-1',
      email: 'emp@unity.test',
      fullName: 'Rahul',
      role: UserRole.employee,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    await pumpDialog(tester, user: employee, repo: repo);

    await tester.tap(find.text('Log Output (+Qty)'));
    await tester.pumpAndSettle();

    expect(find.text('Produced Today *'), findsNothing);
    expect(find.text('Hours Spent'), findsNothing);
    expect(find.text('Log Progress Notes'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Daily Progress Notes / Station Remarks'),
      'Setup done',
    );
    await tester.tap(find.text('Save Progress Notes'));
    await tester.pumpAndSettle();

    final saved = verify(
      () => repo.logProcessUpdate(
        orgId: 'org_unity_001',
        orderId: 'order-1',
        processId: 'proc-1',
        update: captureAny(named: 'update'),
      ),
    ).captured.single as ProcessUpdateModel;
    expect(saved.deltaCompletedQty, 0);
    expect(saved.hoursSpent, isNull);
    expect(saved.notes, 'Setup done');
  });

  testWidgets('keeps Produced Today and Hours Spent visible for admin',
      (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = _MockProductionRepo();
    final admin = AppUserModel(
      uid: 'admin-1',
      email: 'admin@unity.test',
      fullName: 'Admin',
      role: UserRole.admin,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    await pumpDialog(tester, user: admin, repo: repo);

    await tester.tap(find.text('Log Output (+Qty)'));
    await tester.pumpAndSettle();

    expect(find.text('Produced Today *'), findsOneWidget);
    expect(find.text('Hours Spent'), findsOneWidget);
    expect(find.text('Log Daily Output'), findsOneWidget);
  });
}
