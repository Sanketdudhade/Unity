import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/models/invoice_item_model.dart';
import 'package:unity/features/billing/data/models/invoice_model.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/bom_standard_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/inventory/data/models/stock_movement_model.dart';
import 'package:unity/features/process_queries/data/models/process_query_model.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/product_report_builder.dart';
import 'package:unity/features/reports/data/product_report_export_service.dart';
import 'package:unity/features/reports/presentation/screens/product_report_screen.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  final baseProduct = ProductModel(
    id: 'prod_1',
    partCode: 'BRK-100',
    name: 'Bracket Plate & Arm',
    drawingNumber: 'DWG-100',
    revision: 'Rev B',
    unit: 'PCS',
    customerReference: 'Tata Motors',
    hasBom: true,
    activeBomId: 'bom_1',
    bomVersion: 2,
  );

  final otherProduct = ProductModel(
    id: 'prod_2',
    partCode: 'FLG-200',
    name: 'Flange Housing',
    drawingNumber: 'DWG-200',
    unit: 'PCS',
  );

  final sampleBom = ProductBomModel(
    id: 'bom_1',
    productId: 'prod_1',
    productCode: 'BRK-100',
    productName: 'Bracket Plate & Arm',
    version: 2,
    revision: 'Rev B',
    mainComponents: const [
      BomComponentItem(
        id: 'c1',
        detNo: '1',
        nameOfPart: 'Die Plate <A>',
        qty: 2,
        material: 'D2',
      ),
    ],
    standardItems: const [
      BomStandardItem(
        id: 's1',
        detNo: 'S1',
        nameOfPart: 'Allen Bolt',
        partCode: 'M10X110',
        qty: 8,
      ),
    ],
  );

  final baseOrder = ProductionOrder(
    id: 'ord_1',
    orderNumber: 'WO-100',
    productName: 'Bracket Plate & Arm',
    targetQuantity: 10,
    completedQuantity: 6,
    unit: 'PCS',
    status: 'in_production',
    priority: 'high',
    startDate: DateTime(2026, 12, 1),
    dueDate: DateTime(2026, 12, 20),
    customerName: 'Tata Motors',
  );

  final modOrder = ProductionOrder(
    id: 'ord_2',
    orderNumber: 'WO-100-MOD1',
    productName: 'Bracket Plate & Arm - Mod 1',
    targetQuantity: 2,
    completedQuantity: 2,
    unit: 'PCS',
    status: 'completed',
    priority: 'normal',
    startDate: DateTime(2026, 12, 10),
    parentOrderId: 'ord_1',
    modificationNumber: 1,
  );

  final unrelatedOrder = ProductionOrder(
    id: 'ord_3',
    orderNumber: 'WO-999',
    productName: 'Flange Housing',
    targetQuantity: 5,
    completedQuantity: 0,
    unit: 'PCS',
    status: 'scheduled',
    priority: 'normal',
    startDate: DateTime(2026, 12, 5),
  );

  final oldOrder = ProductionOrder(
    id: 'ord_old',
    orderNumber: 'WO-001',
    productName: 'Bracket Plate & Arm',
    targetQuantity: 4,
    completedQuantity: 4,
    unit: 'PCS',
    status: 'completed',
    priority: 'normal',
    startDate: DateTime(2026, 1, 10),
  );

  final stages = [
    OrderProcessModel(
      id: 'st_1',
      orderId: 'ord_1',
      templateStepId: 'cut_4',
      name: 'M&G (Milling & Grinding)',
      sequence: 4,
      targetQty: 10,
      completedQty: 5,
      status: 'REWORK_REQUIRED',
      reworkReason: 'Flatness out by 0.05mm',
      plannedEndDate: DateTime(2026, 12, 5),
    ),
    const OrderProcessModel(
      id: 'st_2',
      orderId: 'ord_2',
      templateStepId: 'cut_14',
      name: 'Tool Final Date',
      sequence: 14,
      targetQty: 2,
      completedQty: 2,
      status: 'COMPLETED',
    ),
    const OrderProcessModel(
      id: 'st_other',
      orderId: 'ord_3',
      templateStepId: 'cut_1',
      name: 'BOM',
      sequence: 1,
      targetQty: 5,
      status: 'IN_PROGRESS',
    ),
  ];

  final transactions = [
    StockTransactionModel(
      id: 'tx_1',
      transactionNumber: 'TX-001',
      type: 'ISSUE',
      materialId: 'm1',
      materialSku: 'M10X110',
      materialName: 'ALLEN BOLT',
      quantityDelta: -10,
      balanceBefore: 50,
      balanceAfter: 40,
      orderId: 'WO-100',
      performedByUid: 'u1',
      performedByName: 'Operator',
      notes: '=SUM(A1)',
      unit: 'PCS',
      unitScale: 1,
      createdAt: DateTime(2026, 12, 12),
    ),
  ];

  final pos = [
    JobworkPoModel(
      id: 'po_1',
      poNumber: '101/2026-27',
      orderId: 'ord_1',
      orderNumber: 'WO-100',
      productName: 'Bracket Plate & Arm',
      processId: 'st_1',
      poType: 'M_G',
      date: DateTime(2026, 12, 11),
      vendorName: 'Sanket Engg',
      items: const [],
      subTotal: 1000,
      cgstAmount: 90,
      sgstAmount: 90,
      grandTotal: 1180,
      status: 'ISSUED',
    ),
    JobworkPoModel(
      id: 'po_cancelled',
      poNumber: '102/2026-27',
      orderId: 'ord_1',
      orderNumber: 'WO-100',
      productName: 'Bracket Plate & Arm',
      processId: 'st_1',
      poType: 'VMC',
      date: DateTime(2026, 12, 11),
      vendorName: 'Cancelled Vendor',
      items: const [],
      subTotal: 500,
      cgstAmount: 45,
      sgstAmount: 45,
      grandTotal: 590,
      status: 'CANCELLED',
    ),
  ];

  final invoices = [
    InvoiceModel(
      id: 'inv_1',
      invoiceNumber: 'UT/2026-27/0001',
      financialYear: '2026-27',
      status: 'ISSUED',
      invoiceDate: DateTime(2026, 12, 15),
      customerDetails: const CustomerBillingModel(id: 'cust_1', customerName: 'Tata Motors'),
      grandTotal: 5900,
      items: const [
        InvoiceItemModel(
          productId: 'prod_1',
          productCode: 'BRK-100',
          description: 'Bracket Plate & Arm',
          quantity: 10,
          rate: 500,
          taxableAmount: 5000,
          cgstAmount: 450,
          sgstAmount: 450,
          totalAmount: 5900,
        ),
      ],
    ),
  ];

  final queries = [
    ProcessQuery(
      id: 'q_1',
      ticketNumber: 'TK-001',
      title: 'Flatness issue',
      description: 'Needs regrind',
      workOrder: 'WO-100',
      stage: 'M&G',
      severity: 'high',
      status: 'open',
      reportedByName: 'Mahesh',
      createdAt: DateTime(2026, 12, 13),
    ),
  ];

  group('ProductReportBuilder', () {
    test('groups base and - Mod N orders when includeModifications is true', () {
      final report = ProductReportBuilder.buildSingleProductReport(
        product: baseProduct,
        activeBom: sampleBom,
        allOrders: [baseOrder, modOrder, unrelatedOrder, oldOrder],
        allStages: stages,
        allTransactions: transactions,
        allJobworkPos: pos,
        allInvoices: invoices,
        allQueries: queries,
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 31),
        includeModifications: true,
      );

      expect(report.totalOrders, 2);
      expect(report.modificationOrdersCount, 1);
      expect(report.completedOrdersCount, 1);
      expect(report.totalTargetQty, 12);
      expect(report.totalCompletedQty, 8);
      expect(report.stageRows.length, 2);
      expect(report.materialTransactions.length, 1);
      expect(report.jobworkPos.length, 2);
      expect(report.totalJobworkSpend, 1180); // excludes CANCELLED PO
      expect(report.invoiceLines.length, 1);
      expect(report.totalBilledAmount, 5900);
      expect(report.openQueriesCount, 1);
    });

    test('excludes modification batches when includeModifications is false', () {
      final report = ProductReportBuilder.buildSingleProductReport(
        product: baseProduct,
        allOrders: [baseOrder, modOrder],
        allStages: stages,
        allTransactions: const [],
        allJobworkPos: const [],
        allInvoices: const [],
        allQueries: const [],
        includeModifications: false,
      );

      expect(report.totalOrders, 1);
      expect(report.orders.single.id, 'ord_1');
    });

    test('builds one summary row per product in All Products mode', () {
      final summary = ProductReportBuilder.buildAllProductsSummary(
        products: [otherProduct, baseProduct],
        allOrders: [baseOrder, modOrder, unrelatedOrder],
        allStages: stages,
        allJobworkPos: pos,
        allInvoices: invoices,
        allQueries: queries,
      );

      expect(summary.length, 2);
      expect(summary.first.product.partCode, 'BRK-100');
      expect(summary.first.ordersCount, 2);
      expect(summary.first.billedAmount, 5900);
      expect(summary.last.product.partCode, 'FLG-200');
      expect(summary.last.ordersCount, 1);
    });
  });

  group('ProductReportExportService', () {
    test('generates valid multi-sheet xlsx with XML escaping for all selected sections', () {
      final report = ProductReportBuilder.buildSingleProductReport(
        product: baseProduct,
        activeBom: sampleBom,
        allOrders: [baseOrder, modOrder],
        allStages: stages,
        allTransactions: transactions,
        allJobworkPos: pos,
        allInvoices: invoices,
        allQueries: queries,
      );

      final bytes = ProductReportExportService.generateSingleProductXlsx(
        report,
        Set<ProductReportSection>.from(ProductReportSection.values),
      );

      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/styles.xml'));
      expect(names, contains('xl/sharedStrings.xml'));
      expect(names, contains('xl/worksheets/sheet8.xml'));

      final wbXml = utf8.decode(archive.findFile('xl/workbook.xml')!.content);
      expect(wbXml, contains('name="Summary"'));
      expect(wbXml, contains('name="Work Orders"'));
      expect(wbXml, contains('name="Stage Timeline"'));
      expect(wbXml, contains('name="BOM"'));
      expect(wbXml, contains('name="Material Usage"'));
      expect(wbXml, contains('name="Jobwork POs"'));
      expect(wbXml, contains('name="Invoices"'));
      expect(wbXml, contains('name="Queries &amp; Rework"'));

      final sstXml = utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content);
      expect(sstXml, contains('Bracket Plate &amp; Arm'));
      expect(sstXml, contains('Die Plate &lt;A&gt;'));
    });

    test('generates UTF-8 BOM CSV and neutralizes formula injection', () {
      final report = ProductReportBuilder.buildSingleProductReport(
        product: baseProduct,
        allOrders: [baseOrder],
        allStages: const [],
        allTransactions: transactions,
        allJobworkPos: const [],
        allInvoices: const [],
        allQueries: const [],
      );

      final bytes = ProductReportExportService.generateSingleProductCsv(
        report,
        {ProductReportSection.summary, ProductReportSection.materialUsage},
      );
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      final csv = utf8.decode(bytes);
      expect(csv, contains('=== SUMMARY ==='));
      expect(csv, contains('=== MATERIAL USAGE ==='));
      expect(csv, contains("'=SUM(A1)"));
    });

    test('generates All Products summary xlsx', () {
      final summary = ProductReportBuilder.buildAllProductsSummary(
        products: [baseProduct, otherProduct],
        allOrders: [baseOrder, unrelatedOrder],
        allStages: stages,
        allJobworkPos: pos,
        allInvoices: invoices,
        allQueries: queries,
      );
      final bytes = ProductReportExportService.generateAllProductsXlsx(summary);
      final archive = ZipDecoder().decodeBytes(bytes);
      final wbXml = utf8.decode(archive.findFile('xl/workbook.xml')!.content);
      expect(wbXml, contains('name="All Products Summary"'));
    });
  });

  group('ProductReportScreen UI', () {
    final admin = AppUserModel(
      uid: 'admin_1',
      fullName: 'Admin',
      email: 'admin@unity.com',
      role: UserRole.admin,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    Widget buildScreen() {
      return ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(AuthState.authenticated(admin))),
          productsStreamProvider.overrideWith((ref) => Stream.value([baseProduct, otherProduct])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProductReportScreen(),
        ),
      );
    }

    testWidgets('renders configuration controls cleanly on desktop (1440x900)', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Product-Wise Report & Export'), findsOneWidget);
      expect(find.text('Single Product'), findsOneWidget);
      expect(find.text('All Products Summary'), findsOneWidget);
      expect(find.text('Include Modifications (- Mod N)'), findsOneWidget);
      expect(find.text('Invoices'), findsOneWidget);
    });

    testWidgets('renders cleanly with zero overflow on narrow mobile (360x800)', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Product-Wise Report & Export'), findsOneWidget);
    });
  });
}
