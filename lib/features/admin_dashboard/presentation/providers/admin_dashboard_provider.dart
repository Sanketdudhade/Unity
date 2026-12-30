import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';

/// Filter options for the Floor Operations & Tasks panel on the Admin Dashboard.
enum AdminOperationFilter {
  all('All'),
  inProgress('In Progress'),
  pendingApproval('Approvals'),
  pending('Pending'),
  blocked('Blocked');

  final String label;
  const AdminOperationFilter(this.label);
}

class AdminOperationFilterNotifier extends Notifier<AdminOperationFilter> {
  @override
  AdminOperationFilter build() => AdminOperationFilter.all;

  void setFilter(AdminOperationFilter filter) => state = filter;
}

final adminOperationFilterProvider =
    NotifierProvider<AdminOperationFilterNotifier, AdminOperationFilter>(
  AdminOperationFilterNotifier.new,
);

/// Search query for filtering Floor Operations & Tasks client-side.
class AdminOperationSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String query) => state = query;
}

final adminOperationSearchProvider =
    NotifierProvider<AdminOperationSearchNotifier, String>(
  AdminOperationSearchNotifier.new,
);

/// Tracks the last manual or initial refresh timestamp for display in the header.
class AdminLastRefreshedNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => DateTime.now();

  void markRefreshed() => state = DateTime.now();
}

final adminLastRefreshedProvider =
    NotifierProvider<AdminLastRefreshedNotifier, DateTime>(
  AdminLastRefreshedNotifier.new,
);

/// Per-order stage rollup computed from already-fetched active stages.
class AdminOrderStageSummary {
  final String? runningStage;
  final String? runningOwner;
  final String? currentStageLabel;
  final String? currentOwner;
  final int totalStages;
  final int completedStages;
  final int inProgressStages;
  final int pendingApprovalStages;
  final int blockedOrReworkStages;

  double get stageProgress =>
      totalStages > 0 ? (completedStages / totalStages).clamp(0.0, 1.0) : 0.0;

  String? get displayStage => runningStage ?? currentStageLabel;
  String? get displayOwner => runningOwner ?? currentOwner;

  const AdminOrderStageSummary({
    this.runningStage,
    this.runningOwner,
    this.currentStageLabel,
    this.currentOwner,
    required this.totalStages,
    required this.completedStages,
    required this.inProgressStages,
    required this.pendingApprovalStages,
    required this.blockedOrReworkStages,
  });
}

/// Unified operational row representing either a 17-stage process or a floor task.
class AdminFloorOperationItem {
  final String id;
  final String title;
  final String stage;
  final String workOrder;
  final String assignedToName;
  final String status;
  final String priority;
  final DateTime? dueDate;
  final ProductionOrder? order;
  final bool isStage;
  final double? progressRatio;

  const AdminFloorOperationItem({
    required this.id,
    required this.title,
    required this.stage,
    required this.workOrder,
    required this.assignedToName,
    required this.status,
    required this.priority,
    this.dueDate,
    this.order,
    required this.isStage,
    this.progressRatio,
  });

  String get _normalized => status.toUpperCase();

  bool get isCompleted => _normalized == 'COMPLETED';
  bool get isInProgress => _normalized == 'IN_PROGRESS' || _normalized == 'RUNNING';
  bool get isPendingApproval => _normalized == 'PENDING_APPROVAL';
  bool get isBlockedOrRework =>
      _normalized == 'BLOCKED' ||
      _normalized == 'REWORK_REQUIRED' ||
      _normalized == 'PAUSED';
  bool get isPending =>
      _normalized == 'PENDING' ||
      _normalized == 'ASSIGNED' ||
      _normalized == 'NOT_STARTED';

  bool isOverdueAt(DateTime now) =>
      dueDate != null && !isCompleted && dueDate!.isBefore(now);
}

/// Aggregated Admin Dashboard state derived strictly from existing Firestore stream providers.
class AdminDashboardSummary {
  final bool isInitialLoading;
  final bool isSyncing;
  final bool hasError;
  final List<String> errorMessages;

  // Workforce
  final int totalEmployees;
  final int activeEmployeesCount;
  final int adminCount;
  final int operatorCount;

  // Operations KPIs (preserving exact existing query definitions)
  final int activeProcessesCount;
  final int pendingTasksCount;
  final int lowStockCount;
  final int outOfStockCount;

  // Order Pipeline
  final int totalOrdersCount;
  final int inProductionOrdersCount;
  final int scheduledOrdersCount;
  final int completedOrdersCount;
  final int onHoldOrdersCount;
  final int overdueOrdersCount;
  final int cuttingOrdersCount;
  final int nonCuttingOrdersCount;
  final double avgActiveOrderProgress;

  // Stage Execution Distribution
  final int totalActiveStagesCount;
  final int stageInProgressCount;
  final int stagePendingApprovalCount;
  final int stageAssignedCount;
  final int stageBlockedOrReworkCount;
  final int stageCompletedCount;
  final int stageNotStartedCount;

  // Action Lists
  final List<ProductionOrder> activeOrders;
  final Map<String, AdminOrderStageSummary> orderStageSummaries;
  final Map<String, ProductionOrder> ordersById;
  final List<OrderProcessModel> attentionStages;
  final List<StockBalanceModel> urgentStockAlerts;
  final List<AdminFloorOperationItem> floorOperations;

  const AdminDashboardSummary({
    required this.isInitialLoading,
    required this.isSyncing,
    required this.hasError,
    required this.errorMessages,
    required this.totalEmployees,
    required this.activeEmployeesCount,
    required this.adminCount,
    required this.operatorCount,
    required this.activeProcessesCount,
    required this.pendingTasksCount,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalOrdersCount,
    required this.inProductionOrdersCount,
    required this.scheduledOrdersCount,
    required this.completedOrdersCount,
    required this.onHoldOrdersCount,
    required this.overdueOrdersCount,
    required this.cuttingOrdersCount,
    required this.nonCuttingOrdersCount,
    required this.avgActiveOrderProgress,
    required this.totalActiveStagesCount,
    required this.stageInProgressCount,
    required this.stagePendingApprovalCount,
    required this.stageAssignedCount,
    required this.stageBlockedOrReworkCount,
    required this.stageCompletedCount,
    required this.stageNotStartedCount,
    required this.activeOrders,
    required this.orderStageSummaries,
    required this.ordersById,
    required this.attentionStages,
    required this.urgentStockAlerts,
    required this.floorOperations,
  });
}

int _priorityRank(String priority) {
  switch (priority.toLowerCase()) {
    case 'urgent':
      return 0;
    case 'high':
      return 1;
    default:
      return 2;
  }
}

int _operationUrgencyRank(AdminFloorOperationItem item) {
  if (item.isBlockedOrRework) return 0;
  if (item.isPendingApproval) return 1;
  if (item.isInProgress) return 2;
  if (item.isPending) return 3;
  return 4;
}

/// Pure derived provider combining the 5 existing dashboard stream subscriptions
/// with zero extra Firestore reads or listeners.
final adminDashboardSummaryProvider = Provider<AdminDashboardSummary>((ref) {
  final employeesAsync = ref.watch(employeesStreamProvider);
  final lowStockAsync = ref.watch(lowStockBalancesStreamProvider);
  final tasksAsync = ref.watch(tasksStreamProvider);
  final ordersAsync = ref.watch(productionOrdersStreamProvider);
  final activeStagesAsync = ref.watch(allActiveProcessesStreamProvider);

  final streamStates = [
    ('Employees', employeesAsync),
    ('Inventory', lowStockAsync),
    ('Tasks', tasksAsync),
    ('Work Orders', ordersAsync),
    ('Production Stages', activeStagesAsync),
  ];

  final isInitialLoading =
      streamStates.any((entry) => entry.$2.isLoading && !entry.$2.hasValue);
  final isSyncing = streamStates.any((entry) => entry.$2.isLoading);
  final errorMessages = <String>[
    for (final entry in streamStates)
      if (entry.$2.hasError) '${entry.$1}: ${entry.$2.error}',
  ];

  final employees = employeesAsync.value ?? [];
  final lowStockBalances = lowStockAsync.value ?? [];
  final tasks = tasksAsync.value ?? [];
  final orders = ordersAsync.value ?? [];
  final activeStages = activeStagesAsync.value ?? [];

  final now = DateTime.now();

  // Workforce breakdown
  final activeEmployeesCount = employees.where((e) => e.isActive).length;
  final adminCount = employees.where((e) => e.role == UserRole.admin).length;
  final operatorCount = employees.where((e) => e.role == UserRole.employee).length;

  // Preserve exact KPI definitions
  final activeStagesCount = activeStages.where((s) => s.isInProgress).length;
  final pendingStagesCount = activeStages
      .where((s) =>
          s.isAssigned ||
          s.status == 'BLOCKED' ||
          s.status == 'REWORK_REQUIRED')
      .length;

  final activeProcessesCount =
      activeStagesCount + tasks.where((t) => t.isInProgress).length;
  final pendingTasksCount =
      pendingStagesCount + tasks.where((t) => t.isPending || t.isPaused).length;

  // Order lookups & summaries
  final ordersById = <String, ProductionOrder>{};
  final ordersByNumber = <String, ProductionOrder>{};
  for (final o in orders) {
    ordersById[o.id] = o;
    if (o.orderNumber.isNotEmpty) {
      ordersByNumber[o.orderNumber] = o;
    }
  }

  final inProdCount = orders.where((o) => o.isInProduction).length;
  final schedCount = orders.where((o) => o.isScheduled).length;
  final compCount = orders.where((o) => o.isCompleted).length;
  final onHoldCount = orders.where((o) => o.isOnHold).length;
  final cuttingCount = orders.where((o) => o.isCutting).length;
  final nonCuttingCount = orders.where((o) => o.isNonCutting).length;
  final overdueOrdersCount = orders
      .where((o) => !o.isCompleted && o.dueDate != null && o.dueDate!.isBefore(now))
      .length;

  // Active orders sorted by overdue -> priority -> due date -> in_production first
  final activeOrders =
      orders.where((o) => o.isInProduction || o.isScheduled || o.isOnHold).toList()
        ..sort((a, b) {
          final aOverdue = a.dueDate != null && a.dueDate!.isBefore(now);
          final bOverdue = b.dueDate != null && b.dueDate!.isBefore(now);
          if (aOverdue != bOverdue) return aOverdue ? -1 : 1;

          final prioCmp = _priorityRank(a.priority).compareTo(_priorityRank(b.priority));
          if (prioCmp != 0) return prioCmp;

          if (a.isInProduction != b.isInProduction) {
            return a.isInProduction ? -1 : 1;
          }

          final aDue = a.dueDate ?? DateTime(2099);
          final bDue = b.dueDate ?? DateTime(2099);
          return aDue.compareTo(bDue);
        });

  final inFlightOrders =
      orders.where((o) => o.isInProduction || o.isScheduled).toList();
  final avgActiveOrderProgress = inFlightOrders.isEmpty
      ? 0.0
      : inFlightOrders.fold<double>(0.0, (sum, o) => sum + o.progressPercentage) /
          inFlightOrders.length;

  // Roll up stage metrics per order + global stage distribution
  final stageBuckets = <String, List<OrderProcessModel>>{};
  int stageInProgress = 0;
  int stagePendingApproval = 0;
  int stageAssigned = 0;
  int stageBlockedOrRework = 0;
  int stageCompleted = 0;
  int stageNotStarted = 0;

  for (final s in activeStages) {
    if (s.orderId.isNotEmpty) {
      final orderId =
          ordersById[s.orderId]?.id ??
          ordersByNumber[s.orderId]?.id ??
          s.orderId;
      stageBuckets.putIfAbsent(orderId, () => []).add(s);
    }
    if (s.isInProgress) {
      stageInProgress++;
    } else if (s.isPendingApproval) {
      stagePendingApproval++;
    } else if (s.isBlocked || s.isReworkRequired) {
      stageBlockedOrRework++;
    } else if (s.isAssigned) {
      stageAssigned++;
    } else if (s.isCompleted) {
      stageCompleted++;
    } else if (s.isNotStarted) {
      stageNotStarted++;
    }
  }

  final orderStageSummaries = <String, AdminOrderStageSummary>{};
  for (final entry in stageBuckets.entries) {
    final list = [...entry.value]
      ..sort((a, b) => a.sequence.compareTo(b.sequence));
    final running = list.where((stage) => stage.isInProgress).firstOrNull;
    final blockedOrRework = list
        .where((stage) => stage.isBlocked || stage.isReworkRequired)
        .firstOrNull;
    final pendingApproval = list
        .where((stage) => stage.isPendingApproval)
        .firstOrNull;
    final assigned = list.where((stage) => stage.isAssigned).firstOrNull;
    final notStarted = list.where((stage) => stage.isNotStarted).firstOrNull;

    final String? currentStageLabel;
    final String? currentOwner;
    if (running != null) {
      currentStageLabel = running.name;
      currentOwner = running.hasAssignedOperator
          ? running.assignedOperatorsDisplay
          : null;
    } else if (blockedOrRework != null) {
      final prefix = blockedOrRework.isReworkRequired ? 'Rework' : 'Blocked';
      currentStageLabel = '$prefix · ${blockedOrRework.name}';
      currentOwner = blockedOrRework.hasAssignedOperator
          ? blockedOrRework.assignedOperatorsDisplay
          : null;
    } else if (pendingApproval != null) {
      currentStageLabel = 'Awaiting approval · ${pendingApproval.name}';
      currentOwner = pendingApproval.hasAssignedOperator
          ? pendingApproval.assignedOperatorsDisplay
          : null;
    } else if (assigned != null) {
      currentStageLabel = 'Assigned · ${assigned.name}';
      currentOwner = assigned.hasAssignedOperator
          ? assigned.assignedOperatorsDisplay
          : null;
    } else if (notStarted != null) {
      currentStageLabel = 'Next · ${notStarted.name}';
      currentOwner = notStarted.hasAssignedOperator
          ? notStarted.assignedOperatorsDisplay
          : null;
    } else {
      currentStageLabel = null;
      currentOwner = null;
    }

    orderStageSummaries[entry.key] = AdminOrderStageSummary(
      runningStage: running?.name,
      runningOwner: running?.hasAssignedOperator == true
          ? running!.assignedOperatorsDisplay
          : null,
      currentStageLabel: currentStageLabel,
      currentOwner: currentOwner,
      totalStages: list.length,
      completedStages: list.where((s) => s.isCompleted).length,
      inProgressStages: list.where((s) => s.isInProgress).length,
      pendingApprovalStages: list.where((s) => s.isPendingApproval).length,
      blockedOrReworkStages:
          list.where((s) => s.isBlocked || s.isReworkRequired).length,
    );
  }

  // Actionable stage alerts (approvals & blockers)
  final attentionStages = activeStages
      .where((s) =>
          s.isPendingApproval || s.showBlockerIndicator || s.isReworkRequired)
      .toList()
    ..sort((a, b) {
      // Blocked/rework first, then pending approval
      final aBlocked = a.showBlockerIndicator || a.isReworkRequired;
      final bBlocked = b.showBlockerIndicator || b.isReworkRequired;
      if (aBlocked != bBlocked) return aBlocked ? -1 : 1;
      return (a.dueAt ?? DateTime(2099)).compareTo(b.dueAt ?? DateTime(2099));
    });

  // Low stock sorted: out of stock first, then lowest ratio of available / min
  final sortedLowStock = [...lowStockBalances]..sort((a, b) {
      final aOut = a.availableQuantity <= 0;
      final bOut = b.availableQuantity <= 0;
      if (aOut != bOut) return aOut ? -1 : 1;
      final aRatio = a.minimumStock > 0
          ? a.availableQuantity / a.minimumStock
          : a.availableQuantity.toDouble();
      final bRatio = b.minimumStock > 0
          ? b.availableQuantity / b.minimumStock
          : b.availableQuantity.toDouble();
      return aRatio.compareTo(bRatio);
    });

  final outOfStockCount =
      lowStockBalances.where((b) => b.availableQuantity <= 0).length;

  // Build unified Floor Operations list (preserving stage link to ProductionOrder)
  final stageOps = activeStages
      .where((s) =>
          s.isInProgress ||
          s.isPendingApproval ||
          s.isAssigned ||
          s.isBlocked ||
          s.isReworkRequired ||
          s.isCompleted)
      .map((s) {
    final matchingOrder =
        ordersById[s.orderId] ?? ordersByNumber[s.orderId];
    final orderLabel = matchingOrder?.orderNumber ??
        (s.orderId.isNotEmpty ? s.orderId : 'WO-ACTIVE');

    return AdminFloorOperationItem(
      id: s.id,
      title: 'Step ${s.sequence}: ${s.name}',
      stage: s.name,
      workOrder: orderLabel,
      assignedToName: s.assignedOperatorsDisplay,
      status: s.status,
      priority: matchingOrder?.priority ?? 'normal',
      dueDate: s.dueAt,
      order: matchingOrder,
      isStage: true,
      progressRatio: s.progressPercentage,
    );
  });

  final taskOps = tasks.map((t) {
    final matchingOrder = ordersByNumber[t.workOrder] ?? ordersById[t.workOrder];
    return AdminFloorOperationItem(
      id: t.id,
      title: t.title,
      stage: t.stage,
      workOrder: t.workOrder,
      assignedToName: t.assignedToName,
      status: t.status,
      priority: t.priority,
      dueDate: t.scheduledDate,
      order: matchingOrder,
      isStage: false,
    );
  });

  final allFloorOps = [...stageOps, ...taskOps]..sort((a, b) {
      final urgencyCmp =
          _operationUrgencyRank(a).compareTo(_operationUrgencyRank(b));
      if (urgencyCmp != 0) return urgencyCmp;

      final aOverdue = a.isOverdueAt(now);
      final bOverdue = b.isOverdueAt(now);
      if (aOverdue != bOverdue) return aOverdue ? -1 : 1;

      return (a.dueDate ?? DateTime(2099)).compareTo(b.dueDate ?? DateTime(2099));
    });

  return AdminDashboardSummary(
    isInitialLoading: isInitialLoading,
    isSyncing: isSyncing,
    hasError: errorMessages.isNotEmpty,
    errorMessages: errorMessages,
    totalEmployees: employees.length,
    activeEmployeesCount: activeEmployeesCount,
    adminCount: adminCount,
    operatorCount: operatorCount,
    activeProcessesCount: activeProcessesCount,
    pendingTasksCount: pendingTasksCount,
    lowStockCount: lowStockBalances.length,
    outOfStockCount: outOfStockCount,
    totalOrdersCount: orders.length,
    inProductionOrdersCount: inProdCount,
    scheduledOrdersCount: schedCount,
    completedOrdersCount: compCount,
    onHoldOrdersCount: onHoldCount,
    overdueOrdersCount: overdueOrdersCount,
    cuttingOrdersCount: cuttingCount,
    nonCuttingOrdersCount: nonCuttingCount,
    avgActiveOrderProgress: avgActiveOrderProgress,
    totalActiveStagesCount: activeStages.length,
    stageInProgressCount: stageInProgress,
    stagePendingApprovalCount: stagePendingApproval,
    stageAssignedCount: stageAssigned,
    stageBlockedOrReworkCount: stageBlockedOrRework,
    stageCompletedCount: stageCompleted,
    stageNotStartedCount: stageNotStarted,
    activeOrders: activeOrders,
    orderStageSummaries: orderStageSummaries,
    ordersById: ordersById,
    attentionStages: attentionStages,
    urgentStockAlerts: sortedLowStock,
    floorOperations: allFloorOps,
  );
});

/// Filtered list of floor operations driven by the dashboard filter chips & search box.
final filteredAdminOperationsProvider =
    Provider<List<AdminFloorOperationItem>>((ref) {
  final summary = ref.watch(adminDashboardSummaryProvider);
  final filter = ref.watch(adminOperationFilterProvider);
  final search = ref.watch(adminOperationSearchProvider).trim().toLowerCase();

  return summary.floorOperations.where((item) {
    final matchesFilter = switch (filter) {
      AdminOperationFilter.all => true,
      AdminOperationFilter.inProgress => item.isInProgress,
      AdminOperationFilter.pendingApproval => item.isPendingApproval,
      AdminOperationFilter.pending => item.isPending,
      AdminOperationFilter.blocked => item.isBlockedOrRework,
    };

    if (!matchesFilter) return false;

    if (search.isNotEmpty) {
      return item.title.toLowerCase().contains(search) ||
          item.workOrder.toLowerCase().contains(search) ||
          item.stage.toLowerCase().contains(search) ||
          item.assignedToName.toLowerCase().contains(search);
    }

    return true;
  }).toList();
});
