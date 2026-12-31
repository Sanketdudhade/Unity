import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/process_queries/presentation/providers/query_providers.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';

/// Navigation tab indices for the Employee Workspace.
enum EmployeeTab {
  overview,      // 0: Terminal Overview & Shift Status
  stationQueue,  // 1: Assigned Manufacturing Stages (17-Stage flow)
  myTasks,       // 2: Assigned Work Orders & Floor Tasks
  materials,     // 3: Log Raw Material Consumption & Stock View
  tickets,       // 4: Shop-Floor Tickets & Maintenance Requests
  history,       // 5: Completed Tasks & Stage Work History
}

/// Riverpod 3.x Notifier for managing active tab index.
class EmployeeSelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 1;

  @override
  set state(int value) => super.state = value;
  void setTab(int index) => state = index;
}

final employeeSelectedTabProvider = NotifierProvider<EmployeeSelectedTabNotifier, int>(
  EmployeeSelectedTabNotifier.new,
);

/// Riverpod 3.x Notifier for filtering employee tasks.
class EmployeeTaskFilterNotifier extends Notifier<String> {
  @override
  String build() => 'All';

  @override
  set state(String value) => super.state = value;
  void setFilter(String filter) => state = filter;
}

final employeeTaskFilterProvider = NotifierProvider<EmployeeTaskFilterNotifier, String>(
  EmployeeTaskFilterNotifier.new,
);

/// Riverpod 3.x Notifier for searching employee tasks.
class EmployeeTaskSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  @override
  set state(String value) => super.state = value;
  void setSearch(String search) => state = search;
}

final employeeTaskSearchProvider = NotifierProvider<EmployeeTaskSearchNotifier, String>(
  EmployeeTaskSearchNotifier.new,
);

/// Riverpod 3.x Notifier for filtering assigned stages.
class EmployeeStageFilterNotifier extends Notifier<String> {
  @override
  String build() => 'All';

  @override
  set state(String value) => super.state = value;
  void setFilter(String filter) => state = filter;
}

final employeeStageFilterProvider = NotifierProvider<EmployeeStageFilterNotifier, String>(
  EmployeeStageFilterNotifier.new,
);

/// Riverpod 3.x Notifier for searching assigned stages.
class EmployeeStageSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  @override
  set state(String value) => super.state = value;
  void setSearch(String search) => state = search;
}

final employeeStageSearchProvider = NotifierProvider<EmployeeStageSearchNotifier, String>(
  EmployeeStageSearchNotifier.new,
);

/// Riverpod 3.x Notifier for string UI filter/search state.
class EmployeeStringStateNotifier extends Notifier<String> {
  final String _initialValue;
  EmployeeStringStateNotifier([this._initialValue = '']);

  @override
  String build() => _initialValue;

  @override
  set state(String value) => super.state = value;
  void setValue(String value) => state = value;
}

final employeeHistoryFilterProvider = NotifierProvider<EmployeeStringStateNotifier, String>(
  () => EmployeeStringStateNotifier('All'),
);

final employeeHistorySearchProvider = NotifierProvider<EmployeeStringStateNotifier, String>(
  () => EmployeeStringStateNotifier(''),
);

/// Normalized record representing a completed stage, sub-process, or floor task in employee history.
class EmployeeHistoryItem {
  final String id;
  final String title;
  final String subtitle;
  final String workOrder;
  final String category; // 'STAGE', 'SUB_PROCESS', 'TASK'
  final DateTime? startedAt;
  final DateTime? completedAt;
  final int? targetQty;
  final int? completedQty;
  final String unit;
  final String notes;
  final OrderProcessModel? stage;
  final ProductionOrder? order;

  const EmployeeHistoryItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.workOrder,
    required this.category,
    this.startedAt,
    this.completedAt,
    this.targetQty,
    this.completedQty,
    this.unit = 'PCS',
    this.notes = '',
    this.stage,
    this.order,
  });
}

ProductionOrder? _findOrderForStage(
  List<ProductionOrder> orders,
  OrderProcessModel stage,
) {
  return orders.cast<ProductionOrder?>().firstWhere(
        (o) => o != null && (o.id == stage.orderId || o.orderNumber == stage.orderId),
        orElse: () => null,
      );
}

bool _isAssignedToCurrentEmployee(
  String itemUid,
  String itemName,
  String currentUid,
  String currentNameLower,
) {
  final uidMatch = currentUid.isNotEmpty && itemUid.trim() == currentUid;
  final nameMatch = currentNameLower.isNotEmpty &&
      itemName.trim().isNotEmpty &&
      itemName.trim().toLowerCase() == currentNameLower;
  return uidMatch || nameMatch;
}

/// Builds deduplicated, reverse-chronological work history entries for an employee.
List<EmployeeHistoryItem> buildEmployeeHistoryItems({
  required List<OrderProcessModel> stages,
  required List<ProcessTask> completedTasks,
  required List<ProductionOrder> orders,
  required String currentUid,
  required String currentName,
}) {
  final uid = currentUid.trim();
  final nameLower = currentName.trim().toLowerCase();
  final Map<String, EmployeeHistoryItem> byKey = {};

  for (final stage in stages) {
    final matchingOrder = _findOrderForStage(orders, stage);
    final orderNum = matchingOrder?.orderNumber ??
        (stage.orderId.isNotEmpty ? stage.orderId : 'WO-ACTIVE');
    final prodName = matchingOrder?.productName ?? '';
    final unit = matchingOrder?.unit ?? 'PCS';

    final stageAssignedToMe = stage.isAssignedTo(uid, currentName);

    if (stageAssignedToMe && stage.isCompleted) {
      byKey['stage_${stage.id}'] = EmployeeHistoryItem(
        id: stage.id,
        title: 'Step ${stage.sequence}: ${stage.name}',
        subtitle: prodName.isNotEmpty ? prodName : 'Manufacturing Stage',
        workOrder: orderNum,
        category: 'STAGE',
        startedAt: stage.startedAt,
        completedAt: stage.effectiveCompletedAt ?? stage.updatedAt ?? stage.dueAt,
        targetQty: stage.targetQty,
        completedQty: stage.completedQty,
        unit: unit,
        notes: stage.notes,
        stage: stage,
        order: matchingOrder,
      );
    }

    for (final sp in stage.subProcesses) {
      final isMine = _isAssignedToCurrentEmployee(
        sp.assignedEmployeeUid,
        sp.assignedEmployeeName,
        uid,
        nameLower,
      );
      if (isMine && sp.isCompleted) {
        byKey['sp_${sp.id}'] = EmployeeHistoryItem(
          id: sp.id,
          title: 'Step ${stage.sequence}: ${stage.name} -> ${sp.title}',
          subtitle: prodName.isNotEmpty ? prodName : stage.name,
          workOrder: orderNum,
          category: 'SUB_PROCESS',
          startedAt: sp.startedAt,
          completedAt: sp.completedAt ?? sp.updatedAt ?? sp.startedAt ?? stage.dueAt,
          targetQty: sp.targetQty,
          completedQty: sp.completedQty,
          unit: unit,
          notes: sp.description,
          stage: stage,
          order: matchingOrder,
        );
      }
    }
  }

  for (final task in completedTasks) {
    if (!task.isCompleted) continue;
    byKey['task_${task.id}'] = EmployeeHistoryItem(
      id: task.id,
      title: task.title,
      subtitle: task.stage,
      workOrder: task.workOrder,
      category: 'TASK',
      completedAt: task.updatedAt ?? task.scheduledDate,
      notes: task.notes,
    );
  }

  final items = byKey.values.toList()
    ..sort((a, b) {
      final bTime = b.completedAt;
      final aTime = a.completedAt;
      if (bTime == null && aTime == null) return 0;
      if (bTime == null) return -1;
      if (aTime == null) return 1;
      return bTime.compareTo(aTime);
    });
  return items;
}

/// All completed work history items (stages, sub-processes, floor tasks) for the logged-in employee.
final employeeHistoryItemsProvider = Provider<List<EmployeeHistoryItem>>((ref) {
  final allStagesAsync = ref.watch(employeeAllAssignedProcessesStreamProvider);
  final activeStagesAsync = ref.watch(employeeAssignedProcessesStreamProvider);
  final completedTasks = ref.watch(myCompletedTasksProvider);
  final orders = ref.watch(productionOrdersStreamProvider).value ?? [];
  final user = ref.watch(authStateProvider).user;

  final Map<String, OrderProcessModel> mergedStages = {};
  for (final s in activeStagesAsync.value ?? const <OrderProcessModel>[]) {
    mergedStages[s.id] = s;
  }
  for (final s in allStagesAsync.value ?? const <OrderProcessModel>[]) {
    mergedStages[s.id] = s;
  }

  return buildEmployeeHistoryItems(
    stages: mergedStages.values.toList(),
    completedTasks: completedTasks,
    orders: orders,
    currentUid: user?.uid ?? '',
    currentName: user?.fullName ?? '',
  );
});

/// Filtered employee work history based on category chip and search text.
final filteredEmployeeHistoryProvider = Provider<List<EmployeeHistoryItem>>((ref) {
  final items = ref.watch(employeeHistoryItemsProvider);
  final filter = ref.watch(employeeHistoryFilterProvider);
  final search = ref.watch(employeeHistorySearchProvider).trim().toLowerCase();

  return items.where((item) {
    if (filter != 'All') {
      if (filter == 'Stages' && item.category != 'STAGE') return false;
      if (filter == 'Sub-Processes' && item.category != 'SUB_PROCESS') return false;
      if (filter == 'Floor Tasks' && item.category != 'TASK') return false;
    }

    if (search.isNotEmpty) {
      final matches = item.title.toLowerCase().contains(search) ||
          item.subtitle.toLowerCase().contains(search) ||
          item.workOrder.toLowerCase().contains(search) ||
          item.notes.toLowerCase().contains(search);
      if (!matches) return false;
    }

    return true;
  }).toList();
});

/// Aggregated performance summary metrics for the logged-in employee.
class EmployeeSummaryMetrics {
  final int assignedStagesCount;
  final int inProgressStagesCount;
  final int activeTasksCount;
  final int pendingOrPausedCount;
  final int completedTasksCount;
  final int openTicketsCount;

  const EmployeeSummaryMetrics({
    required this.assignedStagesCount,
    required this.inProgressStagesCount,
    required this.activeTasksCount,
    required this.pendingOrPausedCount,
    required this.completedTasksCount,
    required this.openTicketsCount,
  });

  const EmployeeSummaryMetrics.zero()
      : assignedStagesCount = 0,
        inProgressStagesCount = 0,
        activeTasksCount = 0,
        pendingOrPausedCount = 0,
        completedTasksCount = 0,
        openTicketsCount = 0;
}

final employeeSummaryMetricsProvider = Provider<EmployeeSummaryMetrics>((ref) {
  final stagesAsync = ref.watch(employeeAssignedProcessesStreamProvider);
  final myTasks = ref.watch(myAssignedTasksProvider);
  final historyItems = ref.watch(employeeHistoryItemsProvider);
  final queriesAsync = ref.watch(queriesStreamProvider);
  final user = ref.watch(authStateProvider).user;

  final stages = stagesAsync.value ?? [];
  final queries = queriesAsync.value ?? [];

  final inProgressStages = stages.where((s) => s.isInProgress).length;
  final activeTasks = myTasks.where((t) => t.isInProgress).length;
  final pendingOrPaused = myTasks.where((t) => t.isPending || t.isPaused).length +
      stages.where((s) => s.status == 'BLOCKED' || s.status == 'REWORK_REQUIRED').length;

  final myOpenTickets = queries.where((q) {
    final isMine = user != null && q.reportedByUid == user.uid;
    return isMine && !q.isResolved;
  }).length;

  return EmployeeSummaryMetrics(
    assignedStagesCount: stages.length,
    inProgressStagesCount: inProgressStages,
    activeTasksCount: activeTasks,
    pendingOrPausedCount: pendingOrPaused,
    completedTasksCount: historyItems.length,
    openTicketsCount: myOpenTickets,
  );
});

/// Filtered list of assigned manufacturing process stages based on search & filter state.
final filteredEmployeeStagesProvider = Provider<List<OrderProcessModel>>((ref) {
  final stagesAsync = ref.watch(employeeAssignedProcessesStreamProvider);
  final filter = ref.watch(employeeStageFilterProvider);
  final search = ref.watch(employeeStageSearchProvider).trim().toLowerCase();

  return stagesAsync.maybeWhen(
    data: (stages) {
      return stages.where((stage) {
        // Status filter
        if (filter != 'All') {
          switch (filter) {
            case 'In Progress':
              if (!stage.isInProgress) return false;
              break;
            case 'Assigned':
              if (stage.status != 'ASSIGNED' && !stage.isNotStarted) return false;
              break;
            case 'Attention / Blocked':
              if (stage.status != 'BLOCKED' && stage.status != 'REWORK_REQUIRED') return false;
              break;
            case 'Completed':
              if (!stage.isCompleted) return false;
              break;
          }
        }

        // Search match
        if (search.isNotEmpty) {
          final nameMatch = stage.name.toLowerCase().contains(search);
          final orderMatch = stage.orderId.toLowerCase().contains(search);
          final statusMatch = stage.status.toLowerCase().contains(search);
          if (!nameMatch && !orderMatch && !statusMatch) return false;
        }

        return true;
      }).toList();
    },
    orElse: () => [],
  );
});

/// Total count of active (non-completed) items assigned to the logged-in user:
/// assigned stages, assigned sub-processes, floor tasks, and pending BOM documents.
final assignedTaskCountProvider = Provider<int>((ref) {
  final user = ref.watch(authStateProvider).user;
  final currentUid = user?.uid.trim() ?? '';
  final currentName = user?.fullName.trim().toLowerCase() ?? '';
  if (currentUid.isEmpty) return 0;

  final tasks = ref.watch(myAssignedTasksProvider);
  final stages = ref.watch(employeeAssignedProcessesStreamProvider).value ?? [];
  final bomOrders = ref.watch(assignedBomDocumentOrdersProvider).value ?? [];

  int count = tasks.where((t) => !t.isCompleted).length;

  for (final stage in stages) {
    if (!stage.isCompleted) count++;
    for (final sp in stage.subProcesses) {
      if (sp.isCompleted) continue;
      if (_isAssignedToCurrentEmployee(
        sp.assignedEmployeeUid,
        sp.assignedEmployeeName,
        currentUid,
        currentName,
      )) {
        count++;
      }
    }
  }

  for (final order in bomOrders) {
    final docs = order.bomDocuments.visibleDocuments(isAdmin: false, uid: currentUid);
    count += docs.where((d) => order.bomDocuments.answer(d) != true).length;
  }

  return count;
});

/// Filtered list of active (non-completed) tasks assigned to the employee.
/// Completed operations are stored exclusively in [employeeHistoryItemsProvider].
final filteredEmployeeTasksProvider = Provider<List<ProcessTask>>((ref) {
  final tasks = ref.watch(myAssignedTasksProvider);
  final stagesAsync = ref.watch(employeeAssignedProcessesStreamProvider);
  final ordersAsync = ref.watch(productionOrdersStreamProvider);
  final stages = stagesAsync.value ?? [];
  final orders = ordersAsync.value ?? [];

  final rawFilter = ref.watch(employeeTaskFilterProvider);
  final filter = rawFilter == 'Completed' ? 'All' : rawFilter;
  final search = ref.watch(employeeTaskSearchProvider).trim().toLowerCase();

  // Convert active 17-stages into ProcessTask objects for My Tasks (completed stages go to History)
  final stageTasks = stages.where((stage) => !stage.isCompleted).map((stage) {
    final matchingOrder = _findOrderForStage(orders, stage);
    final orderNum = matchingOrder?.orderNumber ?? (stage.orderId.isNotEmpty ? stage.orderId : 'WO-ACTIVE');
    final prodName = matchingOrder != null ? ' (${matchingOrder.productName})' : '';

    String mappedStatus = 'pending';
    if (stage.isInProgress) {
      mappedStatus = 'in_progress';
    } else if (stage.status == 'BLOCKED' || stage.status == 'REWORK_REQUIRED') {
      mappedStatus = 'paused';
    } else if (stage.status == 'ASSIGNED') {
      mappedStatus = 'pending';
    }

    return ProcessTask(
      id: stage.id,
      title: 'Step ${stage.sequence}: ${stage.name}$prodName',
      stage: stage.name,
      workOrder: orderNum,
      assignedToUid: stage.assignedEmployeeUid,
      assignedToName: stage.assignedOperatorsDisplay,
      status: mappedStatus,
      priority: 'normal',
      scheduledDate: stage.dueAt,
      notes: stage.notes,
      updatedAt: stage.updatedAt,
    );
  }).toList();

  // Convert active allocated sub-processes (Steps 4 to 11) for this employee
  final List<ProcessTask> subProcessTasks = [];
  final currentUser = ref.watch(authStateProvider).user;
  final currentUid = currentUser?.uid.trim() ?? '';
  final currentName = currentUser?.fullName.trim().toLowerCase() ?? '';

  for (final stage in stages) {
    final matchingOrder = _findOrderForStage(orders, stage);
    final orderNum = matchingOrder?.orderNumber ?? (stage.orderId.isNotEmpty ? stage.orderId : 'WO-ACTIVE');
    final prodName = matchingOrder != null ? ' (${matchingOrder.productName})' : '';

    for (final sp in stage.subProcesses) {
      if (sp.isCompleted) continue;
      final isMine = _isAssignedToCurrentEmployee(
        sp.assignedEmployeeUid,
        sp.assignedEmployeeName,
        currentUid,
        currentName,
      );

      if (isMine) {
        String spStatus = 'pending';
        if (sp.isInProgress) {
          spStatus = 'in_progress';
        } else if (sp.isBlocked) {
          spStatus = 'paused';
        }

        subProcessTasks.add(ProcessTask(
          id: sp.id,
          title: 'Step ${stage.sequence}: ${stage.name} → ${sp.title}$prodName',
          stage: '${stage.name} (${sp.title})',
          workOrder: orderNum,
          assignedToUid: sp.assignedEmployeeUid,
          assignedToName: sp.assignedEmployeeName,
          status: spStatus,
          priority: 'high',
          scheduledDate: sp.startedAt ?? stage.dueAt,
          notes: sp.description,
          updatedAt: sp.updatedAt,
        ));
      }
    }
  }

  final combined = [...stageTasks, ...subProcessTasks, ...tasks];

  return combined.where((task) {
    if (task.isCompleted) return false;

    if (filter != 'All') {
      switch (filter) {
        case 'In Progress':
          if (!task.isInProgress) return false;
          break;
        case 'Pending':
          if (!task.isPending) return false;
          break;
        case 'Paused':
          if (!task.isPaused) return false;
          break;
      }
    }

    if (search.isNotEmpty) {
      final titleMatch = task.title.toLowerCase().contains(search);
      final woMatch = task.workOrder.toLowerCase().contains(search);
      final stageMatch = task.stage.toLowerCase().contains(search);
      if (!titleMatch && !woMatch && !stageMatch) return false;
    }

    return true;
  }).toList();
});
