import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/core/responsive/responsive.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/data/repositories/auth_repository.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:unity/features/auth/presentation/screens/login_screen.dart';
import 'package:unity/features/auth/presentation/screens/splash_screen.dart';
import 'package:unity/features/billing/data/models/company_billing_config_model.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/models/quotation_model.dart';
import 'package:unity/features/billing/data/repositories/billing_repository.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/billing/presentation/screens/quotation_create_edit_screen.dart';
import 'package:unity/features/billing/presentation/screens/quotation_list_screen.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/bom/presentation/widgets/bom_mapping_dialog.dart';
import 'package:unity/features/bom/presentation/widgets/bom_mod_dialog.dart';
import 'package:unity/features/bom/presentation/widgets/product_bom_viewer_sheet.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/notifications/presentation/providers/notification_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_shell.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_sidebar.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_top_bar.dart';
import 'package:unity/features/employee_dashboard/presentation/views/employee_history_view.dart';
import 'package:unity/features/employee_dashboard/presentation/widgets/assigned_stage_card.dart';
import 'package:unity/features/processes/presentation/widgets/unity_process_flow_chart_widget.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/sub_process_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/profile/presentation/screens/profile_screen.dart';
import 'package:unity/features/reports/presentation/widgets/csv_export_modal.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';
import 'package:unity/features/tasks/presentation/widgets/process_task_card.dart';

class MockAuthRepo extends Mock implements AuthRepository {}

class MockBillingRepo extends Mock implements BillingRepository {}

class _FakeEmployeeAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeEmployeeAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  group('Centralized Responsive Breakpoints & Utilities Unit Tests', () {
    test('DeviceScreenType classification across all breakpoint ranges', () {
      expect(ResponsiveBreakpoints.fromWidth(300), equals(DeviceScreenType.smallMobile));
      expect(ResponsiveBreakpoints.fromWidth(359.9), equals(DeviceScreenType.smallMobile));

      expect(ResponsiveBreakpoints.fromWidth(360), equals(DeviceScreenType.standardMobile));
      expect(ResponsiveBreakpoints.fromWidth(599.9), equals(DeviceScreenType.standardMobile));

      expect(ResponsiveBreakpoints.fromWidth(600), equals(DeviceScreenType.tablet));
      expect(ResponsiveBreakpoints.fromWidth(899.9), equals(DeviceScreenType.tablet));

      expect(ResponsiveBreakpoints.fromWidth(900), equals(DeviceScreenType.smallDesktop));
      expect(ResponsiveBreakpoints.fromWidth(1199.9), equals(DeviceScreenType.smallDesktop));

      expect(ResponsiveBreakpoints.fromWidth(1200), equals(DeviceScreenType.desktop));
      expect(ResponsiveBreakpoints.fromWidth(1599.9), equals(DeviceScreenType.desktop));

      expect(ResponsiveBreakpoints.fromWidth(1600), equals(DeviceScreenType.largeDesktop));
      expect(ResponsiveBreakpoints.fromWidth(2560), equals(DeviceScreenType.largeDesktop));
    });

    test('Helper booleans on ResponsiveBreakpoints', () {
      expect(ResponsiveBreakpoints.isSmallMobileWidth(320), isTrue);
      expect(ResponsiveBreakpoints.isSmallMobileWidth(400), isFalse);

      expect(ResponsiveBreakpoints.isMobileWidth(320), isTrue);
      expect(ResponsiveBreakpoints.isMobileWidth(500), isTrue);
      expect(ResponsiveBreakpoints.isMobileWidth(600), isFalse);

      expect(ResponsiveBreakpoints.isTabletWidth(700), isTrue);
      expect(ResponsiveBreakpoints.isTabletWidth(900), isFalse);

      expect(ResponsiveBreakpoints.isSmallDesktopWidth(1000), isTrue);
      expect(ResponsiveBreakpoints.isDesktopWidth(1300), isTrue);
      expect(ResponsiveBreakpoints.isLargeDesktopWidth(1920), isTrue);
    });

    test('ResponsiveBreakpoints.valueFromWidth resolves correctly', () {
      String resolve(double width) => ResponsiveBreakpoints.valueFromWidth<String>(
            width: width,
            mobile: 'mobile',
            tablet: 'tablet',
            desktop: 'desktop',
          );

      expect(resolve(320), equals('mobile'));
      expect(resolve(480), equals('mobile'));
      expect(resolve(720), equals('tablet'));
      expect(resolve(1024), equals('desktop'));
      expect(resolve(1440), equals('desktop'));
    });

    test('ResponsiveHelper gridColumnsFromWidth and dialog constraints', () {
      expect(ResponsiveHelper.gridColumnsFromWidth(320), equals(1));
      expect(ResponsiveHelper.gridColumnsFromWidth(480), equals(1));
      expect(ResponsiveHelper.gridColumnsFromWidth(720), equals(2));
      expect(ResponsiveHelper.gridColumnsFromWidth(1000), equals(3));
      expect(ResponsiveHelper.gridColumnsFromWidth(1400), equals(4));

      expect(ResponsiveHelper.dialogMaxWidthFromWidth(320, desktopMax: 600), equals(320 - 24));
      expect(ResponsiveHelper.dialogMaxWidthFromWidth(1000, desktopMax: 600), equals(600));
    });
  });

  const deviceConfigurations = <String, Size>{
    'Small Mobile (320x568)': Size(320, 568),
    'Standard Mobile (360x800)': Size(360, 800),
    'Pixel Mobile (412x915)': Size(412, 915),
    'Android Tablet (600x960)': Size(600, 960),
    'iPad / Large Tablet (768x1024)': Size(768, 1024),
    'Small Desktop (1024x768)': Size(1024, 768),
    'Standard Desktop (1440x900)': Size(1440, 900),
    'Large Desktop 1080p (1920x1080)': Size(1920, 1080),
    'Mobile Landscape (800x360)': Size(800, 360),
  };

  group('Universal Device Responsiveness & Layout Tests Across All Breakpoints', () {
    for (final entry in deviceConfigurations.entries) {
      final deviceName = entry.key;
      final size = entry.value;

      testWidgets('SplashScreen layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockRepo = MockAuthRepo();
        final controller = StreamController<dynamic>.broadcast();
        when(() => mockRepo.authStateChanges).thenAnswer((_) => controller.stream.cast());
        addTearDown(controller.close);

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(mockRepo),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: AppTheme.lightTheme,
                  home: const SplashScreen(),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('UNITY'), findsOneWidget);
        }
      });

      testWidgets('LoginScreen layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockRepo = MockAuthRepo();
        final controller = StreamController<dynamic>.broadcast();
        when(() => mockRepo.authStateChanges).thenAnswer((_) => controller.stream.cast());
        addTearDown(controller.close);

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(mockRepo),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: AppTheme.lightTheme,
                  home: const LoginScreen(),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('Unity Technologies'), findsOneWidget);
          expect(find.text('Sign In'), findsOneWidget);
        }
      });

      testWidgets('UnityProcessFlowChartWidget layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: const Scaffold(
                  body: SingleChildScrollView(
                    child: UnityProcessFlowChartWidget(
                      showHeader: true,
                    ),
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('UNITY ENGINEERS'), findsOneWidget);
          expect(find.text('PROCESS FLOW CHART PLAN:-'), findsOneWidget);
        }
      });

      testWidgets('ProcessTaskCard layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final task = ProcessTask(
          id: 'task-101',
          workOrder: 'WO-2026-9081',
          title: 'Precision CNC Turning & Facing of Hex Spindles',
          stage: 'Sub-Assembly Inspection & Quality Clearance Stage',
          assignedToName: 'Rajesh Kumar Chandrasekharan',
          assignedToUid: 'user-101',
          priority: 'urgent',
          status: 'in_progress',
          notes: 'Ensure concentricity tolerance within ±0.005mm per technical drawing',
        );

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            ProviderScope(
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: AppTheme.lightTheme,
                  home: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: ProcessTaskCard(task: task),
                    ),
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('WO-2026-9081'), findsOneWidget);
          expect(find.text('URGENT'), findsOneWidget);
        }
      });

      testWidgets('EmployeeTopBar layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockRepo = MockAuthRepo();
        final controller = StreamController<dynamic>.broadcast();
        when(() => mockRepo.authStateChanges).thenAnswer((_) => controller.stream.cast());
        addTearDown(controller.close);

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(mockRepo),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: AppTheme.lightTheme,
                  home: const Scaffold(
                    appBar: EmployeeTopBar(showDrawerButton: true),
                    body: SizedBox.expand(),
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(EmployeeTopBar), findsOneWidget);
        }
      });

      testWidgets('CsvExportModal layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: const MaterialApp(
                home: Scaffold(
                  body: CsvExportModal(
                    title: 'Workforce Directory Audit Report 2026',
                    filename: 'employee_directory_enterprise_audit_export_20261103.csv',
                    csvContent: 'id,name,role,status\n1,Rajesh Kumar,Operator,Active\n2,Priya Sharma,Admin,Active',
                    recordCount: 2,
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('Workforce Directory Audit Report 2026'), findsOneWidget);
        }
      });

      testWidgets('ProcessStageActionsDialog layout on $deviceName (normal & scaled fonts)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockRepo = MockAuthRepo();
        final controller = StreamController<dynamic>.broadcast();
        when(() => mockRepo.authStateChanges).thenAnswer((_) => controller.stream.cast());
        addTearDown(controller.close);

        for (final scale in [1.0, 1.3]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(mockRepo),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: const MaterialApp(
                  home: Scaffold(
                    body: ProcessStageActionsDialog(
                      order: ProductionOrder(
                        id: 'order_test_1',
                        orderNumber: 'WO-336939',
                        productName: 'Stainless Steel Mounting Bracket',
                        targetQuantity: 100,
                        completedQuantity: 0,
                        unit: 'PCS',
                        status: 'in_production',
                        priority: 'normal',
                      ),
                      process: OrderProcessModel(
                        id: 'stage_test_3',
                        orderId: 'order_test_1',
                        templateStepId: 'step_3',
                        name: 'Quotation',
                        sequence: 3,
                        targetQty: 100,
                        completedQty: 0,
                        status: 'NOT_STARTED',
                        assignedEmployeeUid: '',
                        assignedEmployeeName: 'Unassigned',
                      ),
                      allStageStatuses: {
                        1: 'COMPLETED',
                        2: 'IN_PROGRESS',
                        3: 'NOT_STARTED',
                      },
                    ),
                  ),
                ),
              ),
            ),
          );

          expect(tester.takeException(), isNull);
          expect(find.text('Quotation'), findsOneWidget);
        }
      });
    }
  });

  group('Employee Profile Shell & Navigation Tests', () {
    testWidgets('Employee on /profile displays EmployeeSidebar, hides User ID, and returns to dashboard', (tester) async {
      const desktopSize = Size(1280, 800);
      tester.view.physicalSize = desktopSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final employeeUser = AppUserModel(
        uid: 'emp_test_uid_1',
        fullName: 'Aniket Bankar',
        email: 'aniket@unity.com',
        role: UserRole.employee,
        organizationId: 'org_unity_001',
        isActive: true,
        createdAt: DateTime(2026, 11, 3, 14, 33, 56),
        updatedAt: DateTime(2026, 11, 3, 14, 33, 56),
      );

      final router = GoRouter(
        initialLocation: RouteNames.profile,
        routes: [
          GoRoute(
            path: RouteNames.employeeDashboard,
            builder: (_, _) => const Scaffold(body: Center(child: Text('DASHBOARD_HOME'))),
          ),
          ShellRoute(
            builder: (context, state, child) => EmployeeShell(
              currentPath: state.matchedLocation,
              child: child,
            ),
            routes: [
              GoRoute(
                path: RouteNames.profile,
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              () => _FakeEmployeeAuthNotifier(AuthState.authenticated(employeeUser)),
            ),
            employeeSummaryMetricsProvider.overrideWithValue(const EmployeeSummaryMetrics.zero()),
            employeeNotificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(EmployeeSidebar), findsOneWidget);
      expect(find.text('User ID'), findsNothing);
      expect(find.text('emp_test_uid_1'), findsNothing);
      expect(find.text('Return to Dashboard'), findsOneWidget);

      await tester.tap(find.text('Terminal Overview'));
      await tester.pumpAndSettle();
      expect(find.text('DASHBOARD_HOME'), findsOneWidget);
    });
  });

  group('Android & Windows Responsive Overflow Verification (BOM, Quotations)', () {
    const viewports = <String, Size>{
      'Android Small (320x568)': Size(320, 568),
      'Android Pixel (412x915)': Size(412, 915),
      'Windows Small (1024x768)': Size(1024, 768),
      'Windows Standard (1440x900)': Size(1440, 900),
    };

    const sampleProduct = ProductModel(
      id: 'prod_1',
      partCode: 'UT-2000',
      name: 'BRACKET1 BLANKING TOOL ASSEMBLY',
      hasBom: true,
      bomVersion: 1,
    );

    final sampleBom = ProductBomModel(
      id: 'bom_1',
      productId: 'prod_1',
      productCode: 'UT-2000',
      productName: 'BRACKET1',
      toolName: 'BLANKING TOOL',
      customer: 'BADVE',
      project: 'MAXIMA Z',
      toolSize: '760 x 590 x 330',
      designedBy: 'R.S. VARMA',
      version: 1,
      isActive: true,
      colorLegend: const {'#FF00B0F0': 'Milling Size'},
      mainComponents: const [
        BomComponentItem(
          id: 'c1',
          detNo: '1',
          nameOfPart: 'TOP PLATE',
          material: 'MS',
          rowLength: '760',
          rowWidth: '590',
          rowHeight: '50',
          qty: 1,
          finishLength: '760',
          finishWidth: '590',
          finishHeight: '50',
          cellColors: {'rawSize': '#FF00B0F0'},
        ),
      ],
    );

    final sampleQuotation = QuotationModel(
      id: 'q1',
      quotationNumber: 'QT-2026/001',
      financialYear: '2026-27',
      status: 'SENT',
      quotationDate: DateTime(2026, 12, 15),
      validUntil: DateTime(2026, 12, 30),
      subject: 'Blanking Tool Die Quote',
      customerDetails: CustomerBillingModel(
        id: 'cust1',
        customerName: 'Acme Stampings Pvt Ltd',
      ),
      grandTotal: 125000,
    );

    for (final vp in viewports.entries) {
      testWidgets('ProductBomViewerSheet, BomModDialog & BomMappingDialog zero overflow on ${vp.key}', (tester) async {
        tester.view.physicalSize = vp.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final baseOverrides = [
          authStateProvider.overrideWith(() => _FakeEmployeeAuthNotifier(AuthState.unauthenticated())),
          productBomsStreamProvider('prod_1').overrideWith((ref) => Stream.value([sampleBom])),
          productBomFilesStreamProvider('prod_1').overrideWith((ref) => Stream.value(const [])),
          materialsStreamProvider.overrideWith((ref) => Stream.value(const <MaterialModel>[])),
        ];

        for (final widgetUnderTest in [
          ProductBomViewerSheet(product: sampleProduct),
          BomModDialog(product: sampleProduct, baseBom: sampleBom, nextVersion: 2),
          BomMappingDialog(bom: sampleBom, onBomUpdated: (_) {}),
        ]) {
          final captured = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (d) {
            captured.add(d);
            prevOnError?.call(d);
          };
          try {
            await tester.pumpWidget(
              ProviderScope(
                overrides: baseOverrides,
                child: MediaQuery(
                  data: MediaQueryData(size: vp.value),
                  child: MaterialApp(
                    theme: AppTheme.lightTheme,
                    home: Scaffold(body: widgetUnderTest),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          } finally {
            FlutterError.onError = prevOnError;
          }
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason: '${widgetUnderTest.runtimeType} on ${vp.key}: ${captured.map((e) => e.toString()).join('\n')}',
          );
        }
      });

      testWidgets('QuotationListScreen & QuotationCreateEditScreen zero overflow on ${vp.key}', (tester) async {
        tester.view.physicalSize = vp.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockBilling = MockBillingRepo();

        final billingOverrides = [
          authStateProvider.overrideWith(() => _FakeEmployeeAuthNotifier(AuthState.unauthenticated())),
          billingRepositoryProvider.overrideWithValue(mockBilling),
          quotationsStreamProvider.overrideWith((ref) => Stream.value([sampleQuotation])),
          billingCustomersStreamProvider.overrideWith((ref) => Stream.value(const <CustomerBillingModel>[])),
          productsStreamProvider.overrideWith((ref) => Stream.value(const [sampleProduct])),
          companyBillingConfigProvider.overrideWith(
            (ref) async => CompanyBillingConfigModel.defaultConfig(),
          ),
        ];

        for (final screen in [
          const QuotationListScreen(),
          const QuotationCreateEditScreen(),
        ]) {
          final captured = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (d) {
            captured.add(d);
            prevOnError?.call(d);
          };
          try {
            await tester.pumpWidget(
              ProviderScope(
                overrides: billingOverrides,
                child: MediaQuery(
                  data: MediaQueryData(size: vp.value),
                  child: MaterialApp(
                    theme: AppTheme.lightTheme,
                    home: screen,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          } finally {
            FlutterError.onError = prevOnError;
          }
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason: '${screen.runtimeType} on ${vp.key}: ${captured.map((e) => e.toString()).join('\n')}',
          );
        }
      });
    }
  });

  group('Android Employee Views & Work History Overflow Tests', () {
    const androidViewports = <String, Size>{
      'Android Small (320x568)': Size(320, 568),
      'Android Compact (360x640)': Size(360, 640),
      'Android Standard (360x800)': Size(360, 800),
      'Android Pixel (412x915)': Size(412, 915),
      'Android Large (480x960)': Size(480, 960),
    };

    final employeeUser = AppUserModel(
      uid: 'emp_test_uid_1',
      fullName: 'Aniket Bankar',
      email: 'aniket@unity.com',
      role: UserRole.employee,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: DateTime(2026, 11, 3, 14, 33, 56),
      updatedAt: DateTime(2026, 11, 3, 14, 33, 56),
    );

    final historyItems = [
      EmployeeHistoryItem(
        id: 'hist_1',
        title: 'Step 5: DWG (Drawing) -> 3D CAD Clearance Check & Verification',
        subtitle: 'BRACKET1 BLANKING TOOL ASSEMBLY LONG NAME',
        workOrder: 'WO-009815',
        category: 'SUB_PROCESS',
        startedAt: DateTime(2026, 12, 12, 12, 50),
        completedAt: DateTime(2026, 12, 12, 12, 51),
        targetQty: 1,
        completedQty: 0,
        unit: 'PCS',
      ),
      EmployeeHistoryItem(
        id: 'hist_2',
        title: 'Step 4: M&G (Milling & Grinding)',
        subtitle: 'BRACKET1',
        workOrder: 'WO-858278',
        category: 'STAGE',
        startedAt: DateTime(2026, 12, 12, 11, 57),
        completedAt: DateTime(2026, 12, 12, 12, 01),
        targetQty: 100,
        completedQty: 0,
        unit: 'PCS',
      ),
    ];

    final stageWithSubProcess = OrderProcessModel(
      id: 'stage_4',
      orderId: 'order_1',
      templateStepId: 'step_4',
      name: 'M&G (Milling & Grinding Operations)',
      sequence: 4,
      targetQty: 100,
      completedQty: 40,
      status: 'PENDING_APPROVAL',
      plannedEndDate: DateTime(2026, 12, 1),
      assignedEmployeeUid: 'emp_test_uid_1',
      assignedEmployeeName: 'Aniket Bankar',
      subProcesses: const [
        SubProcessModel(
          id: 'sp_1',
          orderId: 'order_1',
          processId: 'stage_4',
          stageSequence: 4,
          stageName: 'M&G',
          title: '3D CAD Clearance Check & Rough Milling',
          assignedEmployeeUid: 'emp_test_uid_1',
          assignedEmployeeName: 'Aniket Bankar',
          status: 'NOT_STARTED',
        ),
      ],
    );

    for (final vp in androidViewports.entries) {
      testWidgets('EmployeeShell + EmployeeHistoryView + AssignedStageCard zero overflow on ${vp.key}', (tester) async {
        tester.view.physicalSize = vp.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final scale in [1.0, 1.3]) {
          for (final bodyWidget in [
            const EmployeeHistoryView(),
            SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: AssignedStageCard(stage: stageWithSubProcess),
            ),
          ]) {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (d) {
              captured.add(d);
              prevOnError?.call(d);
            };
            try {
              await tester.pumpWidget(
                ProviderScope(
                  overrides: [
                    authStateProvider.overrideWith(
                      () => _FakeEmployeeAuthNotifier(AuthState.authenticated(employeeUser)),
                    ),
                    employeeSummaryMetricsProvider.overrideWithValue(const EmployeeSummaryMetrics.zero()),
                    employeeHistoryItemsProvider.overrideWithValue(historyItems),
                    filteredEmployeeHistoryProvider.overrideWithValue(historyItems),
                    employeeAllAssignedProcessesStreamProvider.overrideWith((ref) => Stream.value(const [])),
                    tasksStreamProvider.overrideWith((ref) => Stream.value(const [])),
                    orderProcessesStreamProvider('order_1').overrideWith((ref) => Stream.value(const [])),
                    employeeNotificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
                  ],
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: vp.value,
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: MaterialApp(
                      theme: AppTheme.lightTheme,
                      home: EmployeeShell(child: bodyWidget),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
            } finally {
              FlutterError.onError = prevOnError;
            }

            expect(
              tester.takeException(),
              isNull,
              reason: '${bodyWidget.runtimeType} overflow on ${vp.key} at scale $scale: ${captured.map((e) => e.toString()).join('\n')}',
            );
          }
        }
      });
    }
  });

  group('Dark Mode Auth Fields & Contrast Verification', () {
    testWidgets('LoginScreen & ForgotPasswordScreen use dark surface, readable text, and distinct field fill in darkTheme', (tester) async {
      const androidSize = Size(360, 800);
      tester.view.physicalSize = androidSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockRepo = MockAuthRepo();
      final controller = StreamController<dynamic>.broadcast();
      when(() => mockRepo.authStateChanges).thenAnswer((_) => controller.stream.cast());
      addTearDown(controller.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(mockRepo)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, equals(AppTheme.darkTheme.scaffoldBackgroundColor));

      final titleText = tester.widget<Text>(find.text('Unity Technologies'));
      expect(titleText.style?.color, equals(AppTheme.darkTheme.colorScheme.onSurface));

      final emailLabel = tester.widget<Text>(find.text('Email Address'));
      expect(emailLabel.style?.color, equals(AppTheme.darkTheme.colorScheme.onSurface));

      final forgotText = tester.widget<Text>(find.text('Forgot Password?'));
      expect(forgotText.style?.color, equals(AppTheme.darkTheme.colorScheme.primary));

      expect(
        AppTheme.darkTheme.inputDecorationTheme.fillColor,
        isNot(equals(AppTheme.darkTheme.cardTheme.color)),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(mockRepo)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const ForgotPasswordScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final resetScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(resetScaffold.backgroundColor, equals(AppTheme.darkTheme.scaffoldBackgroundColor));
      final resetTitle = tester.widget<Text>(find.text('Forgot Password?'));
      expect(resetTitle.style?.color, equals(AppTheme.darkTheme.colorScheme.onSurface));
    });

    testWidgets('ProcessStageActionsDialog dark mode & Blocker/Log forms zero overflow on small Android', (tester) async {
      for (final size in [const Size(320, 568), const Size(360, 800)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final employeeUser = AppUserModel(
          uid: 'emp_test_uid_1',
          fullName: 'Aniket Bankar',
          email: 'aniket@unity.com',
          role: UserRole.employee,
          organizationId: 'org_unity_001',
          isActive: true,
          createdAt: DateTime(2026, 12, 15),
          updatedAt: DateTime(2026, 12, 15),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith(
                () => _FakeEmployeeAuthNotifier(AuthState.authenticated(employeeUser)),
              ),
              orderProcessesStreamProvider('order_1').overrideWith((ref) => Stream.value(const [])),
              processUpdatesStreamProvider((orderId: 'order_1', processId: 'stage_1'))
                  .overrideWith((ref) => Stream.value(const [])),
              productsStreamProvider.overrideWith((ref) => Stream.value(const <ProductModel>[])),
              productBomsStreamProvider('BRAKET').overrideWith((ref) => Stream.value(const <ProductBomModel>[])),
            ],
            child: MediaQuery(
              data: MediaQueryData(size: size, textScaler: const TextScaler.linear(1.2)),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: ThemeMode.dark,
                home: const Scaffold(
                  body: ProcessStageActionsDialog(
                    order: ProductionOrder(
                      id: 'order_1',
                      orderNumber: 'WO-931794',
                      productName: 'BRAKET',
                      targetQuantity: 100,
                      completedQuantity: 0,
                      unit: 'PCS',
                      status: 'in_production',
                      priority: 'normal',
                    ),
                    process: OrderProcessModel(
                      id: 'stage_1',
                      orderId: 'order_1',
                      templateStepId: 'step_1',
                      name: 'BOM',
                      sequence: 1,
                      targetQty: 100,
                      completedQty: 0,
                      status: 'IN_PROGRESS',
                      assignedEmployeeUid: 'emp_test_uid_1',
                      assignedEmployeeName: 'Aniket Bankar',
                    ),
                    allStageStatuses: {1: 'IN_PROGRESS'},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify dark-mode text color on stage title & section header
        final stageTitle = tester.widget<Text>(find.text('BOM'));
        expect(stageTitle.style?.color, equals(AppTheme.darkTheme.colorScheme.onSurface));
        final actionsHeader = tester.widget<Text>(find.text('Station Actions'));
        expect(actionsHeader.style?.color, equals(AppTheme.darkTheme.colorScheme.onSurface));

        // Open Report Blocker form and verify zero overflow (including Halt & Mark Blocked button row)
        await tester.ensureVisible(find.text('Report Blocker'));
        await tester.tap(find.text('Report Blocker'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Halt & Mark Blocked'), findsOneWidget);

        // Switch to Log Output (+Qty) form and verify zero overflow
        await tester.ensureVisible(find.text('Log Output (+Qty)'));
        await tester.tap(find.text('Log Output (+Qty)'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Save Output Entry'), findsOneWidget);
      }
    });
  });
}
