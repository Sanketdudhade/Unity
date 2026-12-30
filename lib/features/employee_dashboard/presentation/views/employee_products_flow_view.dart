import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/widgets/assigned_stage_card.dart';
import 'package:unity/features/processes/presentation/widgets/unity_process_flow_chart_widget.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';
import 'package:unity/features/tasks/presentation/widgets/process_task_card.dart';

/// Simple product-first live workflow view for employees.
/// Shows active products first; tapping a product opens its live snake process
/// flow chart and tasks underneath.
class EmployeeProductsFlowView extends ConsumerStatefulWidget {
  const EmployeeProductsFlowView({super.key});

  @override
  ConsumerState<EmployeeProductsFlowView> createState() =>
      _EmployeeProductsFlowViewState();
}

class _EmployeeProductsFlowViewState
    extends ConsumerState<EmployeeProductsFlowView> {
  final _searchController = TextEditingController();
  String _selectedFilter = 'Active'; // 'Active', 'My Work', 'Completed'
  ProductionOrder? _selectedOrder;
  String? _taskTabOverride; // null = auto ('My Tasks' if any, else 'All Stages')

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _isStageMine(OrderProcessModel stage, String uid, String fullName) {
    if (stage.isAssignedTo(uid, fullName)) return true;
    final nameLower = fullName.trim().toLowerCase();
    for (final sp in stage.subProcesses) {
      final uidMatch = uid.isNotEmpty && sp.assignedEmployeeUid.trim() == uid;
      final nameMatch = nameLower.isNotEmpty &&
          sp.assignedEmployeeName.trim().toLowerCase() == nameLower;
      if (uidMatch || nameMatch) return true;
    }
    return false;
  }

  bool _isTaskForOrder(ProcessTask task, ProductionOrder order) {
    final wo = task.workOrder.trim().toLowerCase();
    if (wo.isEmpty) return false;
    return wo == order.orderNumber.trim().toLowerCase() ||
        wo == order.id.trim().toLowerCase();
  }

  void _openProduct(ProductionOrder order) {
    setState(() {
      _selectedOrder = order;
      _taskTabOverride = null;
    });
  }

  void _backToProducts() {
    setState(() {
      _selectedOrder = null;
      _taskTabOverride = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedOrder;
    if (selected != null) {
      final liveOrders = ref.watch(productionOrdersStreamProvider).value ?? const [];
      final liveOrder = liveOrders.cast<ProductionOrder?>().firstWhere(
            (o) => o != null && o.id == selected.id,
            orElse: () => selected,
          )!;
      return _buildProductDetail(context, liveOrder);
    }
    return _buildProductList(context);
  }

  Widget _buildLiveBadge(BuildContext context) {
    final tokens = context.adminTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.success.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.success.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: tokens.success,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            'LIVE',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: tokens.success,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductList(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor = isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0);

    final ordersAsync = ref.watch(productionOrdersStreamProvider);
    final myStages = ref.watch(employeeAssignedProcessesStreamProvider).value ?? const [];
    final myFloorTasks = ref.watch(myAssignedTasksProvider);

    final Map<String, int> myCountByOrderKey = {};
    for (final stage in myStages) {
      if (stage.isCompleted) continue;
      final key = stage.orderId.trim().toLowerCase();
      if (key.isEmpty) continue;
      myCountByOrderKey[key] = (myCountByOrderKey[key] ?? 0) + 1;
    }
    for (final task in myFloorTasks) {
      if (task.isCompleted) continue;
      final key = task.workOrder.trim().toLowerCase();
      if (key.isEmpty) continue;
      myCountByOrderKey[key] = (myCountByOrderKey[key] ?? 0) + 1;
    }

    int myTaskCountForOrder(ProductionOrder order) {
      final byId = myCountByOrderKey[order.id.trim().toLowerCase()] ?? 0;
      final orderNumKey = order.orderNumber.trim().toLowerCase();
      if (orderNumKey.isNotEmpty && orderNumKey != order.id.trim().toLowerCase()) {
        return byId + (myCountByOrderKey[orderNumKey] ?? 0);
      }
      return byId;
    }

    final query = _searchController.text.trim().toLowerCase();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(productionOrdersStreamProvider);
        ref.invalidate(employeeAssignedProcessesStreamProvider);
        ref.invalidate(tasksStreamProvider);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              isMobile ? 12 : 20,
              isMobile ? 12 : 20,
              isMobile ? 12 : 20,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Products',
                        style: TextStyle(
                          fontSize: isMobile ? 19 : 22,
                          fontWeight: FontWeight.w800,
                          color: textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _buildLiveBadge(context),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap any product to see its live workflow and tasks.',
                  style: TextStyle(fontSize: 12.5, color: textSecondary),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search product, order # or customer...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: ['Active', 'My Work', 'Completed'].map((filter) {
                            final selected = _selectedFilter == filter;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(filter),
                                selected: selected,
                                onSelected: (_) =>
                                    setState(() => _selectedFilter = filter),
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight:
                                      selected ? FontWeight.w700 : FontWeight.w500,
                                  color: selected ? Colors.white : textSecondary,
                                ),
                                selectedColor: theme.colorScheme.primary,
                                backgroundColor: isDark
                                    ? const Color(0xFF1E2B41)
                                    : const Color(0xFFF1F5F9),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ordersAsync.when(
              loading: () => const LoadingWidget(message: 'Loading live products...'),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Could not load products: $e',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tokens.danger),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () =>
                            ref.invalidate(productionOrdersStreamProvider),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (orders) {
                final filtered = orders.where((order) {
                  if (_selectedFilter == 'Active' && order.isCompleted) {
                    return false;
                  }
                  if (_selectedFilter == 'Completed' && !order.isCompleted) {
                    return false;
                  }
                  if (_selectedFilter == 'My Work' &&
                      (order.isCompleted || myTaskCountForOrder(order) == 0)) {
                    return false;
                  }
                  if (query.isNotEmpty) {
                    final match = order.productName.toLowerCase().contains(query) ||
                        order.orderNumber.toLowerCase().contains(query) ||
                        order.customerName.toLowerCase().contains(query);
                    if (!match) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 12 : 20,
                      vertical: 8,
                    ),
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          vertical: 40,
                          horizontal: 20,
                        ),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.precision_manufacturing_outlined,
                              size: 40,
                              color: textSecondary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              orders.isEmpty
                                  ? 'No products in production yet'
                                  : 'No matching products',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _selectedFilter == 'My Work'
                                  ? 'No active tasks are assigned to you right now. Tap "Active" to browse all products.'
                                  : 'Try clearing your search or switching the filter.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    isMobile ? 12 : 20,
                    0,
                    isMobile ? 12 : 20,
                    24,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final order = filtered[index];
                    return _EmployeeProductCard(
                      order: order,
                      myTaskCount: myTaskCountForOrder(order),
                      onTap: () => _openProduct(order),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductDetail(BuildContext context, ProductionOrder order) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final user = ref.watch(authStateProvider).user;
    final uid = user?.uid.trim() ?? '';
    final fullName = user?.fullName.trim() ?? '';

    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor = isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0);

    final processesAsync = ref.watch(orderProcessesStreamProvider(order.id));
    final floorTasks = ref
        .watch(myAssignedTasksProvider)
        .where((t) => _isTaskForOrder(t, order))
        .toList();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(productionOrdersStreamProvider);
        ref.invalidate(orderProcessesStreamProvider(order.id));
        ref.invalidate(tasksStreamProvider);
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(isMobile ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Back + Product Header Card
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(isMobile ? 12 : 16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: _backToProducts,
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('All Products'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          visualDensity: VisualDensity.compact,
                          foregroundColor: theme.colorScheme.primary,
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _buildLiveBadge(context),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    order.productName,
                    style: TextStyle(
                      fontSize: isMobile ? 18 : 21,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primarySoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          order.orderNumber,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                            color: isDark
                                ? const Color(0xFF5EEAD4)
                                : theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      if (order.customerName.trim().isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.business_rounded,
                              size: 14,
                              color: textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              order.customerName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E2B41)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          ProductionWorkflows.getLabel(order.productionType),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 2. Live Flow Chart + Tasks
            processesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: LoadingWidget(message: 'Loading live process flow...'),
              ),
              error: (e, _) => Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: tokens.danger.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Could not load live workflow: $e',
                      style: TextStyle(color: tokens.danger, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: () =>
                          ref.invalidate(orderProcessesStreamProvider(order.id)),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (processes) {
                final sorted = [...processes]
                  ..sort((a, b) => a.sequence.compareTo(b.sequence));
                final stepStatusMap = {
                  for (final p in sorted) p.sequence: p.status,
                };
                final myStages = sorted
                    .where((p) => _isStageMine(p, uid, fullName))
                    .toList();
                final myCount = myStages.length + floorTasks.length;
                final activeTaskTab = _taskTabOverride ??
                    (myCount > 0 ? 'My Tasks' : 'All Stages');

                void openStageDialog(OrderProcessModel stage) {
                  ProcessStageActionsDialog.show(
                    context,
                    order: order,
                    process: stage.orderId.isNotEmpty
                        ? stage
                        : stage.copyWith(orderId: order.id),
                    allStageStatuses: stepStatusMap,
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Live Snake Flow Chart (exact match to admin flow, read-only assign)
                    UnityProcessFlowChartWidget(
                      liveOrderStages: sorted,
                      productionType: order.productionType,
                      showHeader: false,
                      canAssign: false,
                      onAssignEmployee: (seq, name, liveStage) {
                        if (liveStage != null && liveStage.id.isNotEmpty) {
                          openStageDialog(liveStage);
                        }
                      },
                      onStageTap: (seq, name) {
                        final matched = sorted.where((p) => p.sequence == seq);
                        if (matched.isNotEmpty) {
                          openStageDialog(matched.first);
                        }
                      },
                    ),

                    const SizedBox(height: 20),

                    // Tasks Header + Simple Toggle
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Tasks',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: Text('My Tasks ($myCount)'),
                              selected: activeTaskTab == 'My Tasks',
                              onSelected: (_) => setState(
                                () => _taskTabOverride = 'My Tasks',
                              ),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: activeTaskTab == 'My Tasks'
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: activeTaskTab == 'My Tasks'
                                    ? Colors.white
                                    : textSecondary,
                              ),
                              selectedColor: theme.colorScheme.primary,
                              backgroundColor: isDark
                                  ? const Color(0xFF1E2B41)
                                  : const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            ChoiceChip(
                              label: Text('All Stages (${sorted.length})'),
                              selected: activeTaskTab == 'All Stages',
                              onSelected: (_) => setState(
                                () => _taskTabOverride = 'All Stages',
                              ),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: activeTaskTab == 'All Stages'
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: activeTaskTab == 'All Stages'
                                    ? Colors.white
                                    : textSecondary,
                              ),
                              selectedColor: theme.colorScheme.primary,
                              backgroundColor: isDark
                                  ? const Color(0xFF1E2B41)
                                  : const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    if (activeTaskTab == 'My Tasks') ...[
                      if (myCount == 0)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.task_alt_rounded,
                                size: 32,
                                color: textSecondary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No tasks assigned to you on this product',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Tap "All Stages" to follow live progress on every step.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        for (final stage in myStages)
                          AssignedStageCard(
                            stage: stage.orderId.isNotEmpty
                                ? stage
                                : stage.copyWith(orderId: order.id),
                            order: order,
                          ),
                        for (final task in floorTasks)
                          ProcessTaskCard(task: task),
                      ],
                    ] else ...[
                      if (sorted.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor),
                          ),
                          child: Text(
                            'No workflow stages have been set up for this product yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: textSecondary,
                            ),
                          ),
                        )
                      else
                        for (final stage in sorted)
                          _CompactStageRow(
                            stage: stage,
                            isMine: _isStageMine(stage, uid, fullName),
                            onTap: () => openStageDialog(stage),
                          ),
                    ],
                  ],
                );
              },
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

class _EmployeeProductCard extends ConsumerWidget {
  final ProductionOrder order;
  final int myTaskCount;
  final VoidCallback onTap;

  const _EmployeeProductCard({
    required this.order,
    required this.myTaskCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor = myTaskCount > 0
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : (isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0));

    final processes = ref.watch(orderProcessesStreamProvider(order.id)).value;
    int doneCount = 0;
    int workingCount = 0;
    int overdueCount = 0;
    final totalStages = processes?.length ?? 0;
    if (processes != null) {
      for (final p in processes) {
        if (p.isOverdue()) {
          overdueCount++;
        } else if (p.isCompleted) {
          doneCount++;
        } else if (p.isInProgress || p.isPendingApproval || p.isReworkRequired) {
          workingCount++;
        }
      }
    }
    final progress = totalStages > 0
        ? (doneCount / totalStages).clamp(0.0, 1.0)
        : order.progressPercentage.clamp(0.0, 1.0);

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: myTaskCount > 0 ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.primarySoft,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                order.orderNumber,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                  color: isDark
                                      ? const Color(0xFF5EEAD4)
                                      : theme.colorScheme.primary,
                                ),
                              ),
                            ),
                            if (myTaskCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$myTaskCount Your ${myTaskCount == 1 ? 'Task' : 'Tasks'}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            if (order.isCompleted)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.success.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'DONE',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.success,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          order.productName,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        if (order.customerName.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(
                                Icons.business_rounded,
                                size: 13,
                                color: textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  order.customerName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: textSecondary,
                    size: 24,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: isDark
                      ? const Color(0xFF1E2B41)
                      : const Color(0xFFF1F5F9),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    overdueCount > 0
                        ? tokens.danger
                        : (order.isCompleted ||
                                (totalStages > 0 && doneCount == totalStages)
                            ? tokens.success
                            : theme.colorScheme.primary),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (totalStages > 0) ...[
                    Text(
                      '$doneCount / $totalStages Done',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    if (workingCount > 0)
                      Text(
                        '$workingCount Working',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.warning,
                        ),
                      ),
                    if (overdueCount > 0)
                      Text(
                        '$overdueCount Overdue',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.danger,
                        ),
                      ),
                  ] else
                    Text(
                      ProductionWorkflows.getLabel(order.productionType),
                      style: TextStyle(fontSize: 11.5, color: textSecondary),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactStageRow extends StatelessWidget {
  final OrderProcessModel stage;
  final bool isMine;
  final VoidCallback onTap;

  const _CompactStageRow({
    required this.stage,
    required this.isMine,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor = isMine
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : (isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0));

    final status = stage.status.toUpperCase();
    final isOverdue = stage.isOverdue();
    final Color statusColor;
    final String statusLabel;
    if (isOverdue) {
      statusColor = tokens.danger;
      statusLabel = 'OVERDUE';
    } else if (status == 'COMPLETED') {
      statusColor = tokens.success;
      statusLabel = 'DONE';
    } else if (status == 'PENDING_APPROVAL') {
      statusColor = tokens.warning;
      statusLabel = 'APPROVAL';
    } else if (status == 'IN_PROGRESS' || status == 'REWORK_REQUIRED') {
      statusColor = tokens.warning;
      statusLabel = status == 'REWORK_REQUIRED' ? 'REWORK' : 'WORKING';
    } else if (status == 'BLOCKED') {
      statusColor = tokens.danger;
      statusLabel = 'BLOCKED';
    } else {
      statusColor = const Color(0xFF64748B);
      statusLabel = 'PENDING';
    }

    final assigned = stage.hasAssignedOperator
        ? stage.assignedOperatorsDisplay
        : 'Unassigned';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: borderColor,
                width: isMine ? 1.3 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${stage.sequence}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            stage.name,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          if (isMine)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'YOU',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        children: [
                          Text(
                            assigned,
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                          if (stage.plannedStartDate != null ||
                              stage.plannedEndDate != null)
                            Text(
                              '${FactoryDateUtils.formatFactoryDate(stage.plannedStartDate)} → ${FactoryDateUtils.formatFactoryDate(stage.plannedEndDate)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: isOverdue ? tokens.danger : textSecondary,
                                fontWeight: isOverdue
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
