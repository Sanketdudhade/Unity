import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/views/employee_products_flow_view.dart';
import 'package:unity/features/processes/presentation/widgets/unity_process_flow_chart_widget.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FakeAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

void main() {
  final now = DateTime(2026, 12, 30);
  final employee = AppUserModel(
    uid: 'emp-1',
    email: 'emp@unity.test',
    fullName: 'Rahul Sharma',
    role: UserRole.employee,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  final formingOrder = ProductionOrder(
    id: 'order-1',
    orderNumber: 'WO-1001',
    productName: 'FORMING TOOL',
    customerName: 'TOOL TECH',
    targetQuantity: 1,
    completedQuantity: 0,
    unit: 'SET',
    status: 'in_production',
    priority: 'normal',
    productionType: 'NON_CUTTING',
    startDate: now,
  );

  final blankingOrder = ProductionOrder(
    id: 'order-2',
    orderNumber: 'WO-1002',
    productName: 'BLANKING TOOL',
    customerName: 'BAJAJ',
    targetQuantity: 1,
    completedQuantity: 0,
    unit: 'SET',
    status: 'scheduled',
    priority: 'normal',
    productionType: 'CUTTING',
    startDate: now,
  );

  final doneOrder = ProductionOrder(
    id: 'order-3',
    orderNumber: 'WO-0999',
    productName: 'PIERCING TOOL',
    customerName: 'TOOL TECH',
    targetQuantity: 1,
    completedQuantity: 1,
    unit: 'SET',
    status: 'completed',
    priority: 'normal',
    productionType: 'NON_CUTTING',
    startDate: now,
  );

  List<OrderProcessModel> buildOrder1Stages({
    String step1Status = 'COMPLETED',
    String step4Status = 'IN_PROGRESS',
  }) {
    return [
      OrderProcessModel(
        id: 'p1',
        orderId: 'order-1',
        templateStepId: 's1',
        name: 'BOM',
        sequence: 1,
        targetQty: 1,
        completedQty: step1Status == 'COMPLETED' ? 1 : 0,
        status: step1Status,
        assignedEmployeeUid: 'emp-2',
        assignedEmployeeName: 'Amit',
      ),
      OrderProcessModel(
        id: 'p2',
        orderId: 'order-1',
        templateStepId: 's2',
        name: 'Material Order Date',
        sequence: 2,
        targetQty: 1,
        status: 'NOT_STARTED',
      ),
      OrderProcessModel(
        id: 'p3',
        orderId: 'order-1',
        templateStepId: 's3',
        name: 'Raw Material',
        sequence: 3,
        targetQty: 1,
        status: 'NOT_STARTED',
      ),
      OrderProcessModel(
        id: 'p4',
        orderId: 'order-1',
        templateStepId: 's4',
        name: 'M&G (Milling & Grinding)',
        sequence: 4,
        targetQty: 1,
        status: step4Status,
        assignedEmployeeUid: 'emp-1',
        assignedEmployeeName: 'Rahul Sharma',
      ),
    ];
  }

  Widget wrap(Widget child, List<dynamic> overrides, {ThemeData? theme}) {
    return ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        home: Scaffold(body: child),
      ),
    );
  }

  test('employeeSelectedTabProvider defaults to Products & Flow tab (1)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(employeeSelectedTabProvider), 1);
  });

  testWidgets('lists products first, filters, and opens live flow without Assign Stages',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final order1Stream = StreamController<List<OrderProcessModel>>.broadcast();
    addTearDown(order1Stream.close);

    final initialStages = buildOrder1Stages();

    await tester.pumpWidget(
      wrap(
        const EmployeeProductsFlowView(),
        [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          productionOrdersStreamProvider.overrideWith(
            (ref) => Stream.value([formingOrder, blankingOrder, doneOrder]),
          ),
          orderProcessesStreamProvider('order-1').overrideWith(
            (ref) => Stream.multi((controller) {
              controller.add(initialStages);
              final sub = order1Stream.stream.listen(controller.add);
              controller.onCancel = sub.cancel;
            }),
          ),
          orderProcessesStreamProvider('order-2').overrideWith(
            (ref) => Stream.value(const <OrderProcessModel>[]),
          ),
          orderProcessesStreamProvider('order-3').overrideWith(
            (ref) => Stream.value(const <OrderProcessModel>[]),
          ),
          employeeAssignedProcessesStreamProvider.overrideWith(
            (ref) => Stream.value([initialStages[3]]),
          ),
          tasksStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProcessTask>[]),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // First screen shows active products (not completed), with live counts & badge
    expect(find.text('FORMING TOOL'), findsOneWidget);
    expect(find.text('BLANKING TOOL'), findsOneWidget);
    expect(find.text('PIERCING TOOL'), findsNothing);
    expect(find.text('1 Your Task'), findsOneWidget);
    expect(find.text('1 / 4 Done'), findsOneWidget);
    expect(find.text('1 Working'), findsOneWidget);

    // Filter to My Work
    await tester.tap(find.text('My Work'));
    await tester.pumpAndSettle();
    expect(find.text('FORMING TOOL'), findsOneWidget);
    expect(find.text('BLANKING TOOL'), findsNothing);

    // Filter to Completed
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    expect(find.text('PIERCING TOOL'), findsOneWidget);
    expect(find.text('FORMING TOOL'), findsNothing);

    // Switch back to Active and tap FORMING TOOL
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FORMING TOOL'));
    await tester.pumpAndSettle();

    // Shows live snake flow chart WITHOUT Assign Stages button
    expect(find.byType(UnityProcessFlowChartWidget), findsOneWidget);
    expect(find.text('Assign Stages'), findsNothing);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);

    // Auto-selects My Tasks (1 assigned stage for Rahul Sharma)
    expect(find.text('My Tasks (1)'), findsOneWidget);
    expect(find.text('All Stages (4)'), findsOneWidget);
    expect(find.text('Step 4'), findsOneWidget);

    // Push a LIVE update: Step 4 finishes (COMPLETED)
    order1Stream.add(buildOrder1Stages(step1Status: 'COMPLETED', step4Status: 'COMPLETED'));
    await tester.pumpAndSettle();

    // Status pill & live counts update immediately without leaving screen
    expect(find.text('COMPLETED'), findsWidgets);

    // Switch to All Stages to see all stages cleanly (no Start Working on coworker's stage)
    await tester.tap(find.text('All Stages (4)'));
    await tester.pumpAndSettle();
    expect(find.text('Amit'), findsNWidgets(2)); // flow chart node + All Stages row
    expect(find.text('YOU'), findsOneWidget);
    expect(find.text('Start Working'), findsNothing);

    // Go back to Products list
    await tester.tap(find.text('All Products'));
    await tester.pumpAndSettle();
    expect(find.text('BLANKING TOOL'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('defaults to All Stages when employee has no assigned tasks on product',
      (tester) async {
    final stages = buildOrder1Stages();
    await tester.pumpWidget(
      wrap(
        const EmployeeProductsFlowView(),
        [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          productionOrdersStreamProvider.overrideWith(
            (ref) => Stream.value([blankingOrder]),
          ),
          orderProcessesStreamProvider('order-2').overrideWith(
            (ref) => Stream.value([
              stages[0].copyWith(orderId: 'order-2'),
              stages[1].copyWith(orderId: 'order-2'),
            ]),
          ),
          employeeAssignedProcessesStreamProvider.overrideWith(
            (ref) => Stream.value(const <OrderProcessModel>[]),
          ),
          tasksStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProcessTask>[]),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('BLANKING TOOL'));
    await tester.pumpAndSettle();

    expect(find.byType(UnityProcessFlowChartWidget), findsOneWidget);
    expect(find.text('My Tasks (0)'), findsOneWidget);
    expect(find.text('All Stages (2)'), findsOneWidget);
    expect(find.text('Amit'), findsNWidgets(2)); // flow chart node + All Stages row
    expect(find.text('Unassigned'), findsWidgets);
  });

  testWidgets('renders cleanly with zero overflow on 320px dark mode viewport',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final stages = buildOrder1Stages();
    await tester.pumpWidget(
      wrap(
        const EmployeeProductsFlowView(),
        [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          productionOrdersStreamProvider.overrideWith(
            (ref) => Stream.value([formingOrder]),
          ),
          orderProcessesStreamProvider('order-1').overrideWith(
            (ref) => Stream.value(stages),
          ),
          employeeAssignedProcessesStreamProvider.overrideWith(
            (ref) => Stream.value([stages[3]]),
          ),
          tasksStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProcessTask>[]),
          ),
        ],
        theme: AppTheme.darkTheme,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('FORMING TOOL'));
    await tester.pumpAndSettle();
    expect(find.byType(UnityProcessFlowChartWidget), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
