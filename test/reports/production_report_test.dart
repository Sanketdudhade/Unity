import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/reports/data/production_report_excel_service.dart';
import 'package:unity/features/reports/presentation/screens/production_report_screen.dart';

void main() {
  final order = ProductionOrder(
    id: 'ord_3188',
    orderNumber: '3188',
    productName: 'FORMING TOOL',
    targetQuantity: 1,
    completedQuantity: 0,
    unit: 'nos',
    status: 'in_production',
    priority: 'high',
    productionType: 'CUTTING',
    customerName: 'ACME',
  );

  OrderProcessModel makeStage(String id, int seq, String name, String status) {
    return OrderProcessModel(
      id: id,
      orderId: order.id,
      templateStepId: 'tpl_$seq',
      name: name,
      sequence: seq,
      targetQty: 1,
      completedQty: status == 'COMPLETED' ? 1 : 0,
      status: status,
    );
  }

  group('ProductionReportExcelService', () {
    test('computes real-time completion excluding cancelled stages', () {
      final stages = [
        makeStage('s1', 1, 'BOM', 'COMPLETED'),
        makeStage('s2', 2, 'RAW MAT', 'COMPLETED'),
        makeStage('s3', 3, 'VMC', 'IN_PROGRESS'),
        makeStage('s4', 4, 'CANCELLED OP', 'CANCELLED'),
      ];

      final stats = ProductionReportExcelService.computeCompletion(order, stages);
      expect(stats.completedStages, 2);
      expect(stats.totalStages, 3);
      expect(stats.percentRounded, 67);
    });

    test('falls back to quantity progress when no stages exist', () {
      final qtyOrder = ProductionOrder(
        id: 'o2',
        orderNumber: '3200',
        productName: 'PART X',
        targetQuantity: 10,
        completedQuantity: 4,
        unit: 'pcs',
        status: 'in_production',
        priority: 'normal',
      );
      final stats = ProductionReportExcelService.computeCompletion(qtyOrder, const []);
      expect(stats.totalStages, 0);
      expect(stats.percentRounded, 40);
    });

    test('generates valid single-order and all-orders xlsx files', () {
      final stages = [
        makeStage('s1', 1, 'BOM', 'COMPLETED'),
        makeStage('s2', 2, 'VMC', 'IN_PROGRESS'),
      ];

      final singleBytes = ProductionReportExcelService.generateOrderXlsx(
        order: order,
        stages: stages,
      );
      final singleArchive = ZipDecoder().decodeBytes(singleBytes);
      final singleWb = utf8.decode(
        singleArchive.findFile('xl/workbook.xml')!.content as List<int>,
      );
      final singleSst = utf8.decode(
        singleArchive.findFile('xl/sharedStrings.xml')!.content as List<int>,
      );
      expect(singleWb, contains('Work Order Summary'));
      expect(singleWb, contains('Stage Details'));
      expect(singleSst, contains('FORMING TOOL'));
      expect(singleSst, contains('50%'));

      final allBytes = ProductionReportExcelService.generateAllOrdersXlsx(
        orders: [order],
        stagesByOrder: {order.id: stages},
      );
      final allArchive = ZipDecoder().decodeBytes(allBytes);
      final allWb = utf8.decode(
        allArchive.findFile('xl/workbook.xml')!.content as List<int>,
      );
      expect(allWb, contains('Work Orders'));
      expect(allWb, contains('Stage Details'));
    });
  });

  testWidgets('ProductionReportScreen shows real-time completion % and Export Excel button', (tester) async {
    final stages = [
      makeStage('s1', 1, 'BOM', 'COMPLETED'),
      makeStage('s2', 2, 'RAW MAT', 'COMPLETED'),
      makeStage('s3', 3, 'VMC', 'IN_PROGRESS'),
      makeStage('s4', 4, 'TRIAL', 'NOT_STARTED'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productionOrdersStreamProvider.overrideWith((ref) => Stream.value([order])),
          allOrganizationProcessesStreamProvider.overrideWith((ref) => Stream.value(stages)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProductionReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3188'), findsOneWidget);
    expect(find.text('FORMING TOOL'), findsOneWidget);
    expect(find.text('Stages: 2 / 4 completed'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Export Excel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
