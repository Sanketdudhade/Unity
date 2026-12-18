import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/processes/presentation/widgets/unity_process_flow_chart_widget.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/reports/data/employee_efficiency_calculator.dart';

void main() {
  group('Stage Start/Completion Timestamps & Duration', () {
    test('OrderProcessModel serializes and parses start, employeeCompletedAt, and actor metadata', () {
      final started = DateTime(2026, 12, 14, 9, 0);
      final empDone = DateTime(2026, 12, 14, 13, 30);
      final approved = DateTime(2026, 12, 14, 18, 0);

      final stage = OrderProcessModel(
        id: 'proc_cut_10',
        orderId: 'ord_cut_1',
        templateStepId: 'cut_10',
        name: 'VMC',
        sequence: 10,
        targetQty: 50,
        completedQty: 50,
        status: 'COMPLETED',
        startedAt: started,
        employeeCompletedAt: empDone,
        completedAt: approved,
        startedByUid: 'emp_1',
        startedByName: 'Aarav',
        completedByUid: 'emp_1',
        completedByName: 'Aarav',
        expectedDurationHours: 32,
      );

      final map = stage.toMap();
      expect((map['startedAt'] as Timestamp).toDate(), equals(started));
      expect((map['employeeCompletedAt'] as Timestamp).toDate(), equals(empDone));
      expect((map['completedAt'] as Timestamp).toDate(), equals(approved));
      expect(map['startedByUid'], equals('emp_1'));
      expect(map['completedByName'], equals('Aarav'));
      expect(map['expectedDurationHours'], equals(32));

      final parsed = OrderProcessModel.fromMap('proc_cut_10', map, 'ord_cut_1');
      expect(parsed.startedAt, equals(started));
      expect(parsed.employeeCompletedAt, equals(empDone));
      expect(parsed.completedAt, equals(approved));
      expect(parsed.effectiveCompletedAt, equals(empDone));
      // Duration must reflect employee work time (4h30m), not supervisor approval delay (9h).
      expect(parsed.workDuration, equals(const Duration(hours: 4, minutes: 30)));
      expect(parsed.resolvedExpectedDurationHours, equals(32));
    });

    test('OrderProcessModel falls back to completedAt and workflow default hours when new fields absent', () {
      final started = DateTime(2026, 12, 14, 8, 0);
      final completed = DateTime(2026, 12, 14, 16, 0);

      final nonCutStage = OrderProcessModel.fromMap('proc_ncut_10', {
        'orderId': 'ord_ncut_1',
        'templateStepId': 'ncut_10',
        'name': 'Machine / Drawing Operation',
        'sequence': 10,
        'targetQty': 20,
        'status': 'COMPLETED',
        'assignedEmployeeUid': 'emp_2',
        'assignedEmployeeName': 'Priya',
        'startedAt': Timestamp.fromDate(started),
        'completedAt': Timestamp.fromDate(completed),
      });

      expect(nonCutStage.effectiveCompletedAt, equals(completed));
      expect(nonCutStage.workDuration, equals(const Duration(hours: 8)));
      expect(nonCutStage.resolvedExpectedDurationHours, equals(24));
      expect(nonCutStage.accountableWorkerUid, equals('emp_2'));
      expect(nonCutStage.accountableWorkerName, equals('Priya'));
    });

    test('FactoryDateUtils.formatDuration formats sub-minute, minutes, hours, and days', () {
      expect(FactoryDateUtils.formatDuration(null), equals('—'));
      expect(FactoryDateUtils.formatDuration(const Duration(seconds: 25)), equals('< 1m'));
      expect(FactoryDateUtils.formatDuration(const Duration(minutes: 45)), equals('45m'));
      expect(FactoryDateUtils.formatDuration(const Duration(hours: 4, minutes: 30)), equals('4h 30m'));
      expect(FactoryDateUtils.formatDuration(const Duration(days: 1, hours: 3)), equals('1d 3h'));
    });
  });

  group('EmployeeEfficiencyCalculator across Cutting & Non-Cutting', () {
    final now = DateTime(2026, 12, 10, 8, 0);
    final emp1 = AppUserModel(
      uid: 'emp_1',
      fullName: 'Aarav',
      email: 'aarav@unity.in',
      role: UserRole.employee,
      organizationId: 'org_1',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    final emp2 = AppUserModel(
      uid: 'emp_2',
      fullName: 'Priya',
      email: 'priya@unity.in',
      role: UserRole.employee,
      organizationId: 'org_1',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    final orders = [
      const ProductionOrder(
        id: 'ord_cut',
        orderNumber: 'WO-CUT-1',
        productName: 'Trim Die',
        targetQuantity: 10,
        unit: 'PCS',
        status: 'in_production',
        priority: 'high',
        productionType: ProductionWorkflows.cutting,
      ),
      const ProductionOrder(
        id: 'ord_ncut',
        orderNumber: 'WO-NCUT-1',
        productName: 'Forming Punch',
        targetQuantity: 10,
        unit: 'PCS',
        status: 'completed',
        priority: 'normal',
        productionType: ProductionWorkflows.nonCutting,
      ),
    ];

    final t0 = DateTime(2026, 12, 10, 9, 0);
    final stages = [
      // emp1 completes VMC in Cutting (16h actual vs 32h est => 200% efficiency, on time)
      OrderProcessModel(
        id: 's1',
        orderId: 'ord_cut',
        templateStepId: 'cut_10',
        name: 'VMC',
        sequence: 10,
        targetQty: 10,
        status: 'PENDING_APPROVAL',
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aarav',
        startedAt: t0,
        employeeCompletedAt: t0.add(const Duration(hours: 16)),
        completedByUid: 'emp_1',
        completedByName: 'Aarav',
        expectedDurationHours: 32,
      ),
      // emp1 completes VMC in Non-Cutting (32h actual vs 32h est => 100% efficiency, on time)
      OrderProcessModel(
        id: 's2',
        orderId: 'ord_ncut',
        templateStepId: 'ncut_9',
        name: 'VMC',
        sequence: 9,
        targetQty: 10,
        status: 'COMPLETED',
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aarav',
        startedAt: t0,
        employeeCompletedAt: t0.add(const Duration(hours: 32)),
        completedAt: t0.add(const Duration(hours: 40)),
        expectedDurationHours: 32,
      ),
      // emp1 completes M&G in Cutting slowly (48h actual vs 24h est => 50% efficiency, late)
      OrderProcessModel(
        id: 's3',
        orderId: 'ord_cut',
        templateStepId: 'cut_4',
        name: 'M&G (Milling & Grinding)',
        sequence: 4,
        targetQty: 10,
        status: 'COMPLETED',
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aarav',
        startedAt: t0,
        employeeCompletedAt: t0.add(const Duration(hours: 48)),
        expectedDurationHours: 24,
      ),
      // emp2 currently working on DRO in Non-Cutting
      OrderProcessModel(
        id: 's4',
        orderId: 'ord_ncut',
        templateStepId: 'ncut_7',
        name: 'DRO',
        sequence: 7,
        targetQty: 10,
        status: 'IN_PROGRESS',
        assignedEmployeeUid: 'emp_2',
        assignedEmployeeName: 'Priya',
        startedAt: t0,
        expectedDurationHours: 16,
      ),
    ];

    test('Calculates Cutting + Non-Cutting totals, efficiency %, on-time rate, and top strength', () {
      final summaries = EmployeeEfficiencyCalculator.evaluate(
        employees: [emp1, emp2],
        stages: stages,
        orders: orders,
      );

      final s1 = summaries.firstWhere((s) => s.employee.uid == 'emp_1');
      expect(s1.completedStagesCount, equals(3));
      expect(s1.cuttingCompletedCount, equals(2));
      expect(s1.nonCuttingCompletedCount, equals(1));
      expect(s1.timedStagesCount, equals(3));
      // Total expected: 32 + 32 + 24 = 88h; Total actual: 16 + 32 + 48 = 96h => 88/96 = 91.67%
      expect(s1.totalWorkDuration, equals(const Duration(hours: 96)));
      expect(s1.averageStageDuration, equals(const Duration(hours: 32)));
      expect(s1.overallEfficiencyPercent, closeTo(91.67, 0.1));
      expect(s1.onTimeRatePercent, closeTo(66.67, 0.1));
      expect(s1.topStrength?.stageName, equals('VMC'));
      expect(s1.topStrength?.completedCount, equals(2));
      expect(s1.topStrength?.averageDuration, equals(const Duration(hours: 24)));

      final s2 = summaries.firstWhere((s) => s.employee.uid == 'emp_2');
      expect(s2.completedStagesCount, equals(0));
      expect(s2.inProgressCount, equals(1));
      expect(s2.topStrength, isNull);
    });

    test('Filters metrics cleanly by CUTTING and NON_CUTTING workflow types', () {
      final cuttingOnly = EmployeeEfficiencyCalculator.evaluateSingle(
        employee: emp1,
        stages: stages,
        orders: orders,
        workflowFilter: ProductionWorkflows.cutting,
      );
      expect(cuttingOnly.completedStagesCount, equals(2));
      expect(cuttingOnly.cuttingCompletedCount, equals(2));
      expect(cuttingOnly.nonCuttingCompletedCount, equals(0));

      final nonCuttingOnly = EmployeeEfficiencyCalculator.evaluateSingle(
        employee: emp1,
        stages: stages,
        orders: orders,
        workflowFilter: ProductionWorkflows.nonCutting,
      );
      expect(nonCuttingOnly.completedStagesCount, equals(1));
      expect(nonCuttingOnly.cuttingCompletedCount, equals(0));
      expect(nonCuttingOnly.nonCuttingCompletedCount, equals(1));
      expect(nonCuttingOnly.overallEfficiencyPercent, closeTo(100.0, 0.01));
    });
  });

  group('Stage Schedule Allotment & Overdue Detection', () {
    test('plannedStartDate and plannedEndDate serialize and round-trip via OrderProcessModel', () {
      final start = DateTime(2026, 12, 15);
      final end = DateTime(2026, 12, 18);

      final stage = OrderProcessModel(
        id: 'proc_sched_1',
        templateStepId: 'cut_4',
        name: 'M&G (Milling & Grinding)',
        sequence: 4,
        targetQty: 50,
        plannedStartDate: start,
        plannedEndDate: end,
      );

      final map = stage.toMap();
      expect((map['plannedStartDate'] as Timestamp).toDate(), equals(start));
      expect((map['plannedEndDate'] as Timestamp).toDate(), equals(end));

      final parsed = OrderProcessModel.fromMap('proc_sched_1', map);
      expect(parsed.plannedStartDate, equals(start));
      expect(parsed.plannedEndDate, equals(end));
    });

    test('isOverdue flags uncompleted stages past plannedEndDate and stages completed late', () {
      final start = DateTime(2026, 12, 10);
      final end = DateTime(2026, 12, 12);

      const noSchedule = OrderProcessModel(
        id: 'p0',
        templateStepId: 'cut_1',
        name: 'BOM',
        sequence: 1,
        targetQty: 10,
      );
      expect(noSchedule.isOverdue(DateTime(2026, 12, 20)), isFalse);

      final inProgress = OrderProcessModel(
        id: 'p1',
        templateStepId: 'cut_2',
        name: 'Material Order Date',
        sequence: 2,
        targetQty: 10,
        status: 'IN_PROGRESS',
        plannedStartDate: start,
        plannedEndDate: end,
      );
      // Same day as end date before midnight is still within allotted time
      expect(inProgress.isOverdue(DateTime(2026, 12, 12, 22, 0)), isFalse);
      // Next day after end date is overdue
      expect(inProgress.isOverdue(DateTime(2026, 12, 13, 0, 1)), isTrue);

      // Completed within allotted end date is NOT overdue even when checked later
      final completedOnTime = inProgress.copyWith(
        status: 'COMPLETED',
        employeeCompletedAt: DateTime(2026, 12, 12, 17, 30),
      );
      expect(completedOnTime.isOverdue(DateTime(2026, 12, 20)), isFalse);

      // Completed after allotted end date IS overdue/late
      final completedLate = inProgress.copyWith(
        status: 'COMPLETED',
        employeeCompletedAt: DateTime(2026, 12, 13, 9, 0),
      );
      expect(completedLate.isOverdue(DateTime(2026, 12, 13, 10, 0)), isTrue);
    });

    testWidgets('UnityProcessFlowChartWidget shows Approval notification badge only on PENDING_APPROVAL stage box', (tester) async {
      final stages = [
        const OrderProcessModel(
          id: 's1',
          templateStepId: 'cut_1',
          name: 'BOM',
          sequence: 1,
          targetQty: 10,
          status: 'IN_PROGRESS',
          assignedEmployeeUid: 'emp_1',
          assignedEmployeeName: 'Aniket Bankar',
        ),
        const OrderProcessModel(
          id: 's2',
          templateStepId: 'cut_2',
          name: 'Material Order Date',
          sequence: 2,
          targetQty: 10,
          status: 'PENDING_APPROVAL',
          assignedEmployeeUid: 'emp_1',
          assignedEmployeeName: 'Aniket Bankar',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: UnityProcessFlowChartWidget(
                liveOrderStages: stages,
                productionType: ProductionWorkflows.cutting,
                showHeader: false,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Approval'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_active_rounded), findsNWidgets(2));
    });

    testWidgets('UnityProcessFlowChartWidget shows Blocker symbol on BLOCKED and open-blocker stages', (tester) async {
      final stages = [
        const OrderProcessModel(
          id: 's1',
          templateStepId: 'cut_1',
          name: 'BOM',
          sequence: 1,
          targetQty: 10,
          status: 'COMPLETED',
        ),
        const OrderProcessModel(
          id: 's4',
          templateStepId: 'cut_4',
          name: 'M&G (Milling & Grinding)',
          sequence: 4,
          targetQty: 10,
          status: 'IN_PROGRESS',
          hasOpenBlocker: true,
        ),
        const OrderProcessModel(
          id: 's5',
          templateStepId: 'cut_5',
          name: 'DWG (Drawing)',
          sequence: 5,
          targetQty: 10,
          status: 'BLOCKED',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: UnityProcessFlowChartWidget(
                liveOrderStages: stages,
                productionType: ProductionWorkflows.cutting,
                showHeader: false,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Blocker'), findsNWidgets(2));
      expect(find.byIcon(Icons.block_rounded), findsNWidgets(3)); // 2 badges + 1 BLOCKED status icon
    });
  });
}
