import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/working_status_chart_builder.dart';
import 'package:unity/features/reports/data/working_status_chart_excel_service.dart';
import 'package:unity/features/reports/presentation/screens/working_status_chart_screen.dart';

void main() {
  final refNow = DateTime(2026, 12, 29);

  final products = [
    const ProductModel(
      id: 'p1',
      partCode: 'BOOT-PROP-01',
      name: 'Blanking Tool',
      unit: 'PCS',
    ),
  ];

  final cuttingOrder = ProductionOrder(
    id: 'ord_cut',
    orderNumber: '3020',
    productName: 'Blanking Tool - Mod 1',
    targetQuantity: 1,
    completedQuantity: 0,
    unit: 'PCS',
    status: 'in_production',
    priority: 'high',
    productionType: 'CUTTING',
    customerName: 'Bajaj Auto',
    notes: 'Priority press line & trial',
  );

  final completedOrder = ProductionOrder(
    id: 'ord_done',
    orderNumber: '2990',
    productName: 'Form-1 Die',
    targetQuantity: 1,
    completedQuantity: 1,
    unit: 'PCS',
    status: 'completed',
    priority: 'normal',
    productionType: 'NON_CUTTING',
  );

  final stages = [
    const OrderProcessModel(
      id: 's1',
      orderId: 'ord_cut',
      templateStepId: 'cut_1',
      name: 'BOM',
      sequence: 1,
      targetQty: 1,
      status: 'COMPLETED',
    ),
    OrderProcessModel(
      id: 's2',
      orderId: 'ord_cut',
      templateStepId: 'cut_2',
      name: 'Material Order Date',
      sequence: 2,
      targetQty: 1,
      status: 'COMPLETED',
      completedAt: DateTime(2026, 9, 22),
    ),
    const OrderProcessModel(
      id: 's4',
      orderId: 'ord_cut',
      templateStepId: 'cut_4',
      name: 'M&G (Milling & Grinding)',
      sequence: 4,
      targetQty: 1,
      status: 'IN_PROGRESS',
      assignedEmployeeName: 'Mahesh',
    ),
    const OrderProcessModel(
      id: 's10',
      orderId: 'ord_cut',
      templateStepId: 'cut_10',
      name: 'VMC',
      sequence: 10,
      targetQty: 1,
      status: 'PENDING_APPROVAL',
    ),
    OrderProcessModel(
      id: 's11',
      orderId: 'ord_cut',
      templateStepId: 'cut_11',
      name: 'W/C (Wire Cutting)',
      sequence: 11,
      targetQty: 1,
      status: 'REWORK_REQUIRED',
      reworkReason: 'Tolerance < 0.02mm',
      plannedEndDate: DateTime(2026, 12, 20),
    ),
    OrderProcessModel(
      id: 's14',
      orderId: 'ord_cut',
      templateStepId: 'cut_14',
      name: 'Tool Final Date',
      sequence: 14,
      targetQty: 1,
      status: 'ASSIGNED',
      assignedEmployeeName: 'Vikram',
      plannedEndDate: DateTime(2027, 1, 10),
    ),
    OrderProcessModel(
      id: 'sd1',
      orderId: 'ord_done',
      templateStepId: 'ncut_15',
      name: 'Tool Final Date',
      sequence: 15,
      targetQty: 1,
      status: 'COMPLETED',
      completedAt: DateTime(2026, 10, 5),
    ),
  ];

  group('WorkingStatusChartBuilder', () {
    test('maps stages to whiteboard columns, dates, symbols, and sorts pending tasks by urgency', () {
      final chart = WorkingStatusChartBuilder.build(
        orders: [completedOrder, cuttingOrder],
        stages: stages,
        products: products,
        now: refNow,
      );

      expect(chart.totalTools, 2);
      expect(chart.pendingTools, 1);
      expect(chart.completedTools, 1);

      final row = chart.rows.first;
      expect(row.utNo, '3020');
      expect(row.partNo, 'BOOT-PROP-01');
      expect(row.cells[WorkingStatusColumn.bom]!.symbol, '✓');
      expect(row.cells[WorkingStatusColumn.matOrderDate]!.symbol, '22/9');
      expect(row.cells[WorkingStatusColumn.mg]!.symbol, '◐');
      expect(row.cells[WorkingStatusColumn.vmc]!.symbol, '?');
      expect(row.cells[WorkingStatusColumn.wc]!.symbol, '!');
      expect(row.cells[WorkingStatusColumn.toolFinalDate]!.symbol, '10/1');
      expect(row.cells[WorkingStatusColumn.blankDev]!.symbol, '-');

      // Pending task urgency order: REWORK_REQUIRED -> PENDING_APPROVAL -> IN_PROGRESS -> ASSIGNED
      expect(chart.pendingTasks.length, 4);
      expect(chart.pendingTasks[0].status, 'REWORK_REQUIRED');
      expect(chart.pendingTasks[0].isOverdue, isTrue);
      expect(chart.pendingTasks[1].status, 'PENDING_APPROVAL');
      expect(chart.pendingTasks[2].status, 'IN_PROGRESS');
      expect(chart.pendingTasks[3].status, 'ASSIGNED');
      expect(chart.blockedOrReworkCount, 1);
    });
  });

  group('WorkingStatusChartExcelService', () {
    test('generates valid 2-sheet xlsx matching whiteboard layout with XML escaping', () {
      final chart = WorkingStatusChartBuilder.build(
        orders: [cuttingOrder, completedOrder],
        stages: stages,
        products: products,
        now: refNow,
      );

      final bytes = WorkingStatusChartExcelService.generateXlsx(chart, generatedAt: refNow);
      final archive = ZipDecoder().decodeBytes(bytes);

      final wbXml = utf8.decode(archive.findFile('xl/workbook.xml')!.content);
      expect(wbXml, contains('name="Working Status Chart"'));
      expect(wbXml, contains('name="Pending Tasks"'));

      final sheet1 = utf8.decode(archive.findFile('xl/worksheets/sheet1.xml')!.content);
      expect(sheet1, contains('state="frozen"'));
      expect(sheet1, contains('orientation="landscape"'));
      expect(sheet1, contains('fitToWidth="1"'));

      final sst = utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content);
      expect(sst, contains('WORKING STATUS CHART'));
      expect(sst, contains('Priority press line &amp; trial'));
      expect(sst, contains('Tolerance &lt; 0.02mm'));
      expect(sst, contains('MAT. ORDER DATE'));
      expect(sst, contains('PENDING TASKS'));
      expect(sst, contains('✓'));
      expect(sst, contains('22/9'));
    });
  });

  group('WorkingStatusChartScreen UI', () {
    for (final vp in const [
      ('Mobile 320x568', Size(320, 568)),
      ('Tablet 768x1024', Size(768, 1024)),
      ('Desktop 1440x900', Size(1440, 900)),
    ]) {
      testWidgets('renders Status Chart and Pending Tasks tabs with zero overflow on ${vp.$1}', (tester) async {
        tester.view.physicalSize = vp.$2;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('wsc_${vp.$1}'),
            overrides: [
              productionOrdersStreamProvider.overrideWith((ref) => Stream.value([cuttingOrder, completedOrder])),
              allOrganizationProcessesStreamProvider.overrideWith((ref) => Stream.value(stages)),
              productsStreamProvider.overrideWith((ref) => Stream.value(products)),
            ],
            child: MediaQuery(
              data: MediaQueryData(size: vp.$2, textScaler: const TextScaler.linear(1.2)),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: const WorkingStatusChartScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final e1 = tester.takeException();
        expect(e1, isNull, reason: e1 is FlutterError ? e1.toStringDeep() : '$e1');
        expect(find.text('Working Status Chart'), findsOneWidget);
        expect(find.text('3020'), findsOneWidget);

        // Switch to Pending Tasks tab
        final pendingTab = vp.$2.width >= 600 ? find.text('Pending Tasks (4)') : find.text('Pending (4)');
        await tester.tap(pendingTab);
        await tester.pumpAndSettle();

        final e2 = tester.takeException();
        expect(e2, isNull, reason: e2 is FlutterError ? e2.toStringDeep() : '$e2');
        expect(find.text('W/C (Wire Cutting)'), findsOneWidget);
      });
    }
  });
}
