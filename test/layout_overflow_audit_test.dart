import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/models/company_billing_config_model.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/models/invoice_item_model.dart';
import 'package:unity/features/billing/data/models/invoice_model.dart';
import 'package:unity/features/billing/data/models/quotation_model.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/billing/presentation/screens/billing_dashboard_screen.dart';
import 'package:unity/features/billing/presentation/screens/quotation_list_screen.dart';
import 'package:unity/features/employees/data/repositories/employee_repository.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/employees/presentation/screens/employee_details_screen.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_address.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_vendor_editor.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/product_report_builder.dart';
import 'package:unity/features/reports/data/product_report_repository.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';
import 'package:unity/features/reports/presentation/screens/inventory_report_screen.dart';
import 'package:unity/features/reports/presentation/screens/product_report_screen.dart';
import 'package:unity/features/reports/presentation/screens/production_report_screen.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

class _MockProductReportRepo extends Mock implements ProductReportRepository {}

class _MockEmployeeRepo extends Mock implements EmployeeRepository {}

void main() {
  final now = DateTime(2026, 12, 29);

  final admin = AppUserModel(
    uid: 'admin_1',
    fullName: 'Sanket Dudhade',
    email: 'admin@unity.com',
    role: UserRole.admin,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  final employee = AppUserModel(
    uid: 'emp_1',
    fullName: 'Very Long Employee Operator Name',
    email: 'operator.longname@unity.com',
    role: UserRole.employee,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  final product = ProductModel(
    id: 'prod_1',
    partCode: 'BRK-100-LONG-CODE',
    name: 'Heavy Duty Trim Die Patch Plate Assembly',
    drawingNumber: 'DWG-546761408201',
    revision: 'Rev C',
    unit: 'PCS',
    hasBom: true,
    activeBomId: 'bom_1',
    bomVersion: 3,
  );

  setUpAll(() {
    registerFallbackValue(product);
  });

  final order = ProductionOrder(
    id: 'ord_1',
    orderNumber: 'WO-2026-998877-LONG',
    productName: product.name,
    targetQuantity: 1250,
    completedQuantity: 980,
    unit: 'PCS',
    status: 'in_production',
    priority: 'urgent',
    startDate: now.subtract(const Duration(days: 10)),
    dueDate: now.add(const Duration(days: 10)),
    customerName: 'Tata Motors Limited',
  );

  final stage = OrderProcessModel(
    id: 'st_1',
    orderId: 'ord_1',
    templateStepId: 'cut_4',
    name: 'M&G (Milling & Grinding)',
    sequence: 4,
    targetQty: 1250,
    completedQty: 980,
    status: 'REWORK_REQUIRED',
    reworkReason: 'Surface finish check required',
    startedAt: now.subtract(const Duration(hours: 6)),
    employeeCompletedAt: now.subtract(const Duration(hours: 1)),
    plannedEndDate: now.subtract(const Duration(days: 1)),
    assignedEmployeeUid: 'emp_1',
    assignedEmployeeName: employee.fullName,
  );

  final invoice = InvoiceModel(
    id: 'inv_1',
    invoiceNumber: 'UT/2026-27/0042',
    financialYear: '2026-27',
    status: 'ISSUED',
    paymentStatus: 'PARTIALLY_PAID',
    invoiceDate: now,
    dueDate: now.subtract(const Duration(days: 5)),
    customerDetails: const CustomerBillingModel(
      id: 'c1',
      customerName: 'Bharat Forge Manufacturing Pvt. Ltd.',
      gstin: '27AAACB1234F1Z5',
    ),
    grandTotal: 12345678.90,
    totalPaid: 5000000.00,
    outstandingAmount: 7345678.90,
    items: const [
      InvoiceItemModel(
        productId: 'prod_1',
        productCode: 'BRK-100-LONG-CODE',
        description: 'Heavy Duty Trim Die Patch Plate Assembly',
        quantity: 10,
        rate: 1000000,
        taxableAmount: 10000000,
        cgstAmount: 900000,
        sgstAmount: 900000,
        totalAmount: 11800000,
      ),
    ],
  );

  final quotation = QuotationModel(
    id: 'qt_1',
    quotationNumber: 'QT/2026-27/0012',
    financialYear: '2026-27',
    status: 'SENT',
    quotationDate: now,
    customerDetails: const CustomerBillingModel(
      id: 'c1',
      customerName: 'Bharat Forge Manufacturing Pvt. Ltd.',
    ),
    grandTotal: 9876543.21,
  );

  final balance = StockBalanceModel(
    id: 'b_1',
    materialId: 'm_1',
    materialSku: 'VERY-LONG-MATERIAL-SKU-2026',
    materialName: 'EN31 Hardened Alloy Steel Round Bar',
    locationName: 'Warehouse A - Rack 12',
    currentQuantity: 15000,
    allocatedQuantity: 10000,
    availableQuantity: 5000,
    unit: 'KG',
    unitScale: 1000,
    minimumStock: 20000,
  );

  final populatedReport = ProductReportData(
    product: product,
    orders: [order],
    stageRows: [(order: order, stage: stage)],
    jobworkPos: [
      JobworkPoModel(
        id: 'po_1',
        poNumber: '345/2026-27',
        orderId: 'ord_1',
        orderNumber: order.orderNumber,
        productName: product.name,
        processId: 'st_1',
        date: now,
        vendorName: 'Sanket Engineering',
        items: const [],
        subTotal: 2500000,
        cgstAmount: 225000,
        sgstAmount: 225000,
        grandTotal: 2950000,
      ),
    ],
    invoiceLines: [(invoice: invoice, item: invoice.items.first)],
  );

  final viewports = <String, Size>{
    'Mobile Small 320x568': const Size(320, 568),
    'Mobile 360x800': const Size(360, 800),
    'Tablet 768x1024': const Size(768, 1024),
    'Laptop 1024x768': const Size(1024, 768),
    'Desktop 1440x900': const Size(1440, 900),
  };

  for (final vp in viewports.entries) {
    testWidgets('ProductReportScreen populated KPI cards zero overflow on ${vp.key} at 1.2x text', (tester) async {
      final mockRepo = _MockProductReportRepo();
      when(
        () => mockRepo.loadSingleProductReport(
          orgId: any(named: 'orgId'),
          product: any(named: 'product'),
          isAdmin: any(named: 'isAdmin'),
          sections: any(named: 'sections'),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
          includeModifications: any(named: 'includeModifications'),
        ),
      ).thenAnswer((_) async => populatedReport);

      tester.view.physicalSize = vp.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('pr_${vp.key}'),
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(AuthState.authenticated(admin))),
            productsStreamProvider.overrideWith((ref) => Stream.value([product])),
            productReportRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MediaQuery(
            data: MediaQueryData(size: vp.value, textScaler: const TextScaler.linear(1.2)),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: ProductReportScreen(initialProduct: product),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Work Orders'), findsWidgets);
      await tester.scrollUntilVisible(find.text('Jobwork Spend'), 200);
      expect(find.text('Jobwork Spend'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Billed Revenue'), 200);
      expect(find.text('Billed Revenue'), findsOneWidget);
    });

    testWidgets('BillingDashboardScreen KPI cards zero overflow on ${vp.key}', (tester) async {
      tester.view.physicalSize = vp.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('bd_${vp.key}'),
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(AuthState.authenticated(admin))),
            invoicesStreamProvider.overrideWith((ref) => Stream.value([invoice])),
            companyBillingConfigProvider.overrideWith((ref) async => CompanyBillingConfigModel.defaultConfig()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const BillingDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final err = tester.takeException();
      expect(err, isNull, reason: err is FlutterError ? err.toStringDeep() : '$err');
      expect(find.text('Total Invoices'), findsOneWidget);
    });

    testWidgets('QuotationListScreen KPI cards zero overflow on ${vp.key}', (tester) async {
      tester.view.physicalSize = vp.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('ql_${vp.key}'),
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(AuthState.authenticated(admin))),
            quotationsStreamProvider.overrideWith((ref) => Stream.value([quotation])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const QuotationListScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Total Quotations'), findsOneWidget);
    });
  }

  testWidgets('EmployeeDetailsScreen, InventoryReportScreen, ProductionReportScreen & Jobwork dialogs zero overflow at 320x568', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    void expectNoError() {
      final e = tester.takeException();
      expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
    }

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('emp_det'),
        overrides: [
          employeeRepositoryProvider.overrideWithValue(_MockEmployeeRepo()),
          allOrganizationProcessesStreamProvider.overrideWith((ref) => Stream.value([stage])),
          productionOrdersStreamProvider.overrideWith((ref) => Stream.value([order])),
          employeesStreamProvider.overrideWith((ref) => Stream.value([employee])),
        ],
        child: MediaQuery(
          data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.2)),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: EmployeeDetailsScreen(employee: employee),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoError();

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('inv_rep'),
        overrides: [
          stockBalancesStreamProvider.overrideWith((ref) => Stream.value([balance])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const InventoryReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoError();

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('prod_rep'),
        overrides: [
          productionOrdersStreamProvider.overrideWith((ref) => Stream.value([order])),
          allOrganizationProcessesStreamProvider.overrideWith((ref) => Stream.value([stage])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProductionReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoError();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: JobworkAddressDialog(
            poNumber: '345/2026-27',
            address: 'B-15/2/61, MIDC Waluj, Aurangabad',
            save: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoError();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: JobworkVendorEditor(
            vendor: const JobworkVendor(name: ''),
            vendors: const [],
            save: (v) async => v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoError();
  });
}
