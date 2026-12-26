import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/admin_dashboard/presentation/providers/admin_dashboard_provider.dart';
import 'package:unity/features/admin_dashboard/presentation/screens/admin_dashboard_screen.dart';
import 'package:unity/features/admin_dashboard/presentation/shell/admin_shell.dart';
import 'package:unity/features/admin_dashboard/presentation/shell/admin_sidebar.dart';
import 'package:unity/features/admin_dashboard/presentation/shell/admin_top_bar.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';

class _FakeAdminAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAdminAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  final adminUser = AppUserModel(
    uid: 'admin_uid_1',
    fullName: 'Vikram Patel',
    email: 'vikram@unity.com',
    role: UserRole.admin,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  final sampleEmployees = [
    adminUser,
    AppUserModel(
      uid: 'emp_1',
      fullName: 'Mahesh Sharma',
      email: 'mahesh@unity.com',
      role: UserRole.employee,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: DateTime(2026, 1, 2),
      updatedAt: DateTime(2026, 1, 2),
    ),
    AppUserModel(
      uid: 'emp_2',
      fullName: 'Priya Nair',
      email: 'priya@unity.com',
      role: UserRole.employee,
      organizationId: 'org_unity_001',
      isActive: false,
      createdAt: DateTime(2026, 1, 3),
      updatedAt: DateTime(2026, 1, 3),
    ),
  ];

  final sampleOrders = [
    ProductionOrder(
      id: 'ord_1',
      orderNumber: 'WO-2026-101',
      productName: 'Turbine Flange SS-316',
      targetQuantity: 100,
      completedQuantity: 50,
      unit: 'PCS',
      status: 'in_production',
      priority: 'urgent',
      productionType: 'CUTTING',
      customerName: 'Apex Heavy',
      dueDate: DateTime.now().add(const Duration(days: 3)),
    ),
    ProductionOrder(
      id: 'ord_2',
      orderNumber: 'WO-2026-102',
      productName: 'Hydraulic Manifold Block',
      targetQuantity: 40,
      completedQuantity: 10,
      unit: 'PCS',
      status: 'scheduled',
      priority: 'normal',
      productionType: 'NON_CUTTING',
      dueDate: DateTime.now().subtract(const Duration(days: 1)),
    ),
    ProductionOrder(
      id: 'ord_3',
      orderNumber: 'WO-2026-100',
      productName: 'Mounting Bracket Rev B',
      targetQuantity: 200,
      completedQuantity: 200,
      unit: 'PCS',
      status: 'completed',
      priority: 'normal',
      productionType: 'CUTTING',
    ),
  ];

  final sampleStages = [
    const OrderProcessModel(
      id: 'stg_1',
      orderId: 'ord_1',
      templateStepId: 'step_5',
      name: 'CNC Machining',
      sequence: 5,
      targetQty: 100,
      completedQty: 50,
      status: 'IN_PROGRESS',
      assignedEmployeeUid: 'emp_1',
      assignedEmployeeName: 'Mahesh Sharma',
    ),
    const OrderProcessModel(
      id: 'stg_2',
      orderId: 'ord_1',
      templateStepId: 'step_4',
      name: 'Raw Material Prep',
      sequence: 4,
      targetQty: 100,
      completedQty: 100,
      status: 'PENDING_APPROVAL',
      assignedEmployeeUid: 'emp_1',
      assignedEmployeeName: 'Mahesh Sharma',
    ),
    const OrderProcessModel(
      id: 'stg_3',
      orderId: 'ord_2',
      templateStepId: 'step_6',
      name: 'Heat Treatment',
      sequence: 6,
      targetQty: 40,
      completedQty: 0,
      status: 'BLOCKED',
      assignedEmployeeUid: 'emp_2',
      assignedEmployeeName: 'Priya Nair',
    ),
    const OrderProcessModel(
      id: 'stg_4',
      orderId: 'ord_1',
      templateStepId: 'step_3',
      name: 'Quotation',
      sequence: 3,
      targetQty: 100,
      completedQty: 100,
      status: 'COMPLETED',
      assignedEmployeeUid: 'emp_1',
      assignedEmployeeName: 'Mahesh Sharma',
    ),
  ];

  final sampleTasks = [
    const ProcessTask(
      id: 'tsk_1',
      title: 'Calibrate Lathe Fixture',
      stage: 'CNC Machining',
      workOrder: 'WO-2026-101',
      assignedToUid: 'emp_1',
      assignedToName: 'Mahesh Sharma',
      status: 'pending',
      priority: 'high',
    ),
  ];

  final sampleLowStock = [
    const StockBalanceModel(
      id: 'stk_1',
      materialId: 'mat_1',
      materialSku: 'SS-316-BAR',
      materialName: 'Stainless Steel 316 Round Bar',
      locationName: 'Bay A',
      currentQuantity: 0,
      availableQuantity: 0,
      minimumStock: 50,
      unit: 'KG',
    ),
    const StockBalanceModel(
      id: 'stk_2',
      materialId: 'mat_2',
      materialSku: 'ALU-6061',
      materialName: 'Aluminum 6061 Plate',
      locationName: 'Main Store',
      currentQuantity: 12,
      availableQuantity: 12,
      minimumStock: 30,
      unit: 'PCS',
    ),
  ];

  GoRouter createTestRouter() {
    return GoRouter(
      initialLocation: RouteNames.adminDashboard,
      routes: [
        ShellRoute(
          builder: (context, state, child) => AdminShell(
            currentPath: state.matchedLocation,
            child: child,
          ),
          routes: [
            GoRoute(
              path: RouteNames.adminDashboard,
              builder: (_, _) => const AdminDashboardScreen(),
            ),
            GoRoute(
              path: RouteNames.adminEmployees,
              builder: (_, _) => const Scaffold(body: Text('EMPLOYEES_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminProduction,
              builder: (_, _) => const Scaffold(body: Text('PRODUCTION_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminInventory,
              builder: (_, _) => const Scaffold(body: Text('INVENTORY_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminProducts,
              builder: (_, _) => const Scaffold(body: Text('PRODUCTS_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminBilling,
              builder: (_, _) => const Scaffold(body: Text('BILLING_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminQueries,
              builder: (_, _) => const Scaffold(body: Text('QUERIES_PAGE')),
            ),
            GoRoute(
              path: RouteNames.adminReports,
              builder: (_, _) => const Scaffold(body: Text('REPORTS_PAGE')),
            ),
            GoRoute(
              path: RouteNames.profile,
              builder: (_, _) => const Scaffold(body: Text('PROFILE_PAGE')),
            ),
          ],
        ),
      ],
    );
  }

  Widget buildDashboardApp({
    required Size size,
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1.0,
    GoRouter? router,
    Stream<List<ProductionOrder>> Function(Ref)? ordersOverride,
    Stream<List<StockBalanceModel>> Function(Ref)? lowStockOverride,
  }) {
    final testRouter = router ?? createTestRouter();
    return ProviderScope(
      overrides: [
        authStateProvider.overrideWith(
          () => _FakeAdminAuthNotifier(AuthState.authenticated(adminUser)),
        ),
        employeesStreamProvider.overrideWith((ref) => Stream.value(sampleEmployees)),
        lowStockBalancesStreamProvider.overrideWith(
          lowStockOverride ?? (ref) => Stream.value(sampleLowStock),
        ),
        tasksStreamProvider.overrideWith((ref) => Stream.value(sampleTasks)),
        productionOrdersStreamProvider.overrideWith(
          ordersOverride ?? (ref) => Stream.value(sampleOrders),
        ),
        allActiveProcessesStreamProvider.overrideWith((ref) => Stream.value(sampleStages)),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          routerConfig: testRouter,
        ),
      ),
    );
  }

  group('AdminDashboardSummary derived provider tests', () {
    test('computes exact KPI counts, pipeline rollups, and filters', () async {
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAdminAuthNotifier(AuthState.authenticated(adminUser)),
          ),
          employeesStreamProvider.overrideWith((ref) => Stream.value(sampleEmployees)),
          lowStockBalancesStreamProvider.overrideWith((ref) => Stream.value(sampleLowStock)),
          tasksStreamProvider.overrideWith((ref) => Stream.value(sampleTasks)),
          productionOrdersStreamProvider.overrideWith((ref) => Stream.value(sampleOrders)),
          allActiveProcessesStreamProvider.overrideWith((ref) => Stream.value(sampleStages)),
        ],
      );
      addTearDown(container.dispose);

      // Keep derived summary subscribed so all 5 stream providers emit cleanly
      final sub = container.listen(adminDashboardSummaryProvider, (_, _) {});
      addTearDown(sub.close);
      await Future.wait([
        container.read(employeesStreamProvider.future),
        container.read(lowStockBalancesStreamProvider.future),
        container.read(tasksStreamProvider.future),
        container.read(productionOrdersStreamProvider.future),
        container.read(allActiveProcessesStreamProvider.future),
      ]);

      final summary = container.read(adminDashboardSummaryProvider);

      expect(summary.isInitialLoading, isFalse);
      expect(summary.hasError, isFalse);
      expect(summary.totalEmployees, equals(3));
      expect(summary.activeEmployeesCount, equals(2));
      expect(summary.activeProcessesCount, equals(1)); // 1 IN_PROGRESS stage
      expect(summary.pendingTasksCount, equals(2)); // 1 BLOCKED stage + 1 pending task
      expect(summary.lowStockCount, equals(2));
      expect(summary.outOfStockCount, equals(1));
      expect(summary.inProductionOrdersCount, equals(1));
      expect(summary.scheduledOrdersCount, equals(1));
      expect(summary.completedOrdersCount, equals(1));
      expect(summary.overdueOrdersCount, equals(1)); // ord_2 is overdue
      expect(summary.stagePendingApprovalCount, equals(1));
      expect(summary.stageBlockedOrReworkCount, equals(1));
      expect(summary.attentionStages.length, equals(2));
      expect(summary.urgentStockAlerts.first.materialSku, equals('SS-316-BAR'));

      // Filter floor operations
      container
          .read(adminOperationFilterProvider.notifier)
          .setFilter(AdminOperationFilter.pendingApproval);
      final approvals = container.read(filteredAdminOperationsProvider);
      expect(approvals.length, equals(1));
      expect(approvals.first.stage, equals('Raw Material Prep'));

      container
          .read(adminOperationFilterProvider.notifier)
          .setFilter(AdminOperationFilter.blocked);
      final blocked = container.read(filteredAdminOperationsProvider);
      expect(blocked.length, equals(1));
      expect(blocked.first.stage, equals('Heat Treatment'));
    });
  });

  group('AdminDashboardScreen & AdminShell Responsive + Theme Tests', () {
    const viewports = <String, Size>{
      'Small Mobile (320x568)': Size(320, 568),
      'Standard Mobile (360x800)': Size(360, 800),
      'Tablet (768x1024)': Size(768, 1024),
      'Small Desktop (1024x768)': Size(1024, 768),
      'Standard Desktop (1440x900)': Size(1440, 900),
    };

    for (final entry in viewports.entries) {
      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
          'renders cleanly on ${entry.key} in ${themeMode.name} mode with scaled text',
          (tester) async {
            tester.view.physicalSize = entry.value;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(() {
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            });

            final router = createTestRouter();
            addTearDown(router.dispose);

            await tester.pumpWidget(
              buildDashboardApp(
                size: entry.value,
                themeMode: themeMode,
                textScale: 1.3,
                router: router,
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.byType(AdminShell), findsOneWidget);
            expect(find.byType(AdminTopBar), findsOneWidget);
            expect(find.text('Production Overview'), findsOneWidget);
            expect(find.text('Welcome back, Vikram Patel'), findsOneWidget);
            expect(find.text('Order Pipeline Breakdown'), findsOneWidget);
            expect(find.text('Floor Stage Execution'), findsOneWidget);
            expect(find.text('Approvals & Stage Blockers'), findsOneWidget);
            expect(find.text('Urgent Stock Alerts'), findsOneWidget);
            expect(find.text('OUT OF STOCK'), findsOneWidget);

            // Verify progress bar bug fix: 50 / 100 must show 50% (not 1% or 0%)
            expect(find.text('50%'), findsOneWidget);
            expect(find.text('25%'), findsOneWidget);
          },
        );
      }
    }

    testWidgets('shows loading skeletons when streams are loading', (tester) async {
      const desktopSize = Size(1440, 900);
      tester.view.physicalSize = desktopSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = StreamController<List<ProductionOrder>>.broadcast();
      addTearDown(controller.close);

      final router = createTestRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        buildDashboardApp(
          size: desktopSize,
          router: router,
          ordersOverride: (_) => controller.stream,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('SYNCING...'), findsOneWidget);
    });

    testWidgets('shows truthful SYNC ISSUE banner when a stream errors', (tester) async {
      const desktopSize = Size(1440, 900);
      tester.view.physicalSize = desktopSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createTestRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        buildDashboardApp(
          size: desktopSize,
          router: router,
          lowStockOverride: (_) => Stream<List<StockBalanceModel>>.error(
            Exception('Permission denied'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('SYNC ISSUE'), findsOneWidget);
      expect(find.text('Some live streams could not sync'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('sidebar collapse toggle works on Small Desktop (1024px)', (tester) async {
      const smallDesktop = Size(1024, 768);
      tester.view.physicalSize = smallDesktop;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createTestRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        buildDashboardApp(
          size: smallDesktop,
          router: router,
        ),
      );
      await tester.pumpAndSettle();

      // At 1024px, starts collapsed (show expand icon)
      expect(find.byType(AdminSidebar), findsOneWidget);
      expect(find.byTooltip('Expand Sidebar'), findsOneWidget);

      await tester.tap(find.byTooltip('Expand Sidebar'));
      await tester.pumpAndSettle();

      // Now expanded: Collapse button and UNITY brand text are visible
      expect(find.byTooltip('Collapse Sidebar'), findsOneWidget);
      expect(find.text('Manufacturing ERP'), findsOneWidget);
    });
  });
}
