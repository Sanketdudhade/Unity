import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/sub_process_model.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';

void main() {
  group('ProcessTask Model Tests', () {
    test('Correctly computes boolean status helper getters', () {
      const taskInProgress = ProcessTask(
        id: 'task_1',
        title: 'Laser Cutting',
        stage: 'Cutting',
        workOrder: 'WO-101',
        assignedToUid: 'u_1',
        assignedToName: 'John',
        status: 'in_progress',
        priority: 'high',
      );

      const taskPending = ProcessTask(
        id: 'task_2',
        title: 'CNC Milling',
        stage: 'Machining',
        workOrder: 'WO-102',
        assignedToUid: 'u_2',
        assignedToName: 'Alice',
        status: 'pending',
        priority: 'urgent',
      );

      const taskPaused = ProcessTask(
        id: 'task_3',
        title: 'Welding',
        stage: 'Assembly',
        workOrder: 'WO-103',
        assignedToUid: 'u_3',
        assignedToName: 'Bob',
        status: 'paused',
        priority: 'normal',
      );

      const taskCompleted = ProcessTask(
        id: 'task_4',
        title: 'Quality Check',
        stage: 'Inspection',
        workOrder: 'WO-104',
        assignedToUid: 'u_4',
        assignedToName: 'Dan',
        status: 'completed',
        priority: 'normal',
      );

      expect(taskInProgress.isInProgress, isTrue);
      expect(taskInProgress.isPending, isFalse);

      expect(taskPending.isPending, isTrue);
      expect(taskPending.isInProgress, isFalse);

      expect(taskPaused.isPaused, isTrue);
      expect(taskPaused.isInProgress, isFalse);

      expect(taskCompleted.isCompleted, isTrue);
      expect(taskCompleted.isInProgress, isFalse);
    });

    test('Serializes to map suitable for Firestore', () {
      const task = ProcessTask(
        id: 'task_100',
        title: 'Milling Component A',
        stage: 'CNC Shop',
        workOrder: 'WO-2026-999',
        assignedToUid: 'worker_1',
        assignedToName: 'Sanket',
        status: 'in_progress',
        priority: 'urgent',
        notes: 'Check cutting tool wear',
      );

      final map = task.toMap();
      expect(map['title'], 'Milling Component A');
      expect(map['stage'], 'CNC Shop');
      expect(map['workOrder'], 'WO-2026-999');
      expect(map['assignedToUid'], 'worker_1');
      expect(map['assignedToName'], 'Sanket');
      expect(map['status'], 'in_progress');
      expect(map['priority'], 'urgent');
      expect(map['notes'], 'Check cutting tool wear');
      expect(map.containsKey('updatedAt'), isTrue);
    });

    test('buildEmployeeHistoryItems collects and sorts completed stages, sub-processes, and tasks', () {
      final t1 = DateTime(2026, 12, 10, 9, 0);
      final t2 = DateTime(2026, 12, 10, 11, 30);
      final t3 = DateTime(2026, 12, 10, 14, 15);

      final stages = [
        OrderProcessModel(
          id: 'st_completed',
          orderId: 'WO-100',
          templateStepId: 'tpl_1',
          name: 'BOM',
          sequence: 1,
          assignedEmployeeUid: 'emp_1',
          assignedEmployeeName: 'Aniket Bankar',
          targetQty: 50,
          completedQty: 50,
          status: 'COMPLETED',
          completedAt: t1,
        ),
        OrderProcessModel(
          id: 'st_in_progress',
          orderId: 'WO-100',
          templateStepId: 'tpl_4',
          name: 'M&G',
          sequence: 4,
          assignedEmployeeUid: 'emp_2',
          assignedEmployeeName: 'Other User',
          targetQty: 50,
          status: 'IN_PROGRESS',
          subProcesses: [
            SubProcessModel(
              id: 'sp_mine',
              orderId: 'WO-100',
              processId: 'st_in_progress',
              stageSequence: 4,
              stageName: 'M&G',
              title: 'Rough Milling',
              assignedEmployeeUid: '',
              assignedEmployeeName: 'aniket bankar',
              status: 'COMPLETED',
              targetQty: 50,
              completedQty: 50,
              completedAt: t3,
            ),
            const SubProcessModel(
              id: 'sp_not_done',
              title: 'Finish Milling',
              assignedEmployeeUid: 'emp_1',
              status: 'IN_PROGRESS',
            ),
          ],
        ),
      ];

      final completedTasks = [
        ProcessTask(
          id: 'task_done',
          title: 'Inspect Die Clearance',
          stage: 'QC',
          workOrder: 'WO-100',
          assignedToUid: 'emp_1',
          assignedToName: 'Aniket Bankar',
          status: 'completed',
          priority: 'normal',
          updatedAt: t2,
        ),
        const ProcessTask(
          id: 'task_pending',
          title: 'Active Task',
          stage: 'Machining',
          workOrder: 'WO-101',
          assignedToUid: 'emp_1',
          assignedToName: 'Aniket Bankar',
          status: 'pending',
          priority: 'normal',
        ),
      ];

      final history = buildEmployeeHistoryItems(
        stages: stages,
        completedTasks: completedTasks,
        orders: const [],
        currentUid: 'emp_1',
        currentName: 'Aniket Bankar',
      );

      expect(history.length, 3);
      expect(history.map((e) => e.id).toList(), ['sp_mine', 'task_done', 'st_completed']);
      expect(history[0].category, 'SUB_PROCESS');
      expect(history[1].category, 'TASK');
      expect(history[2].category, 'STAGE');
    });
  });
}
