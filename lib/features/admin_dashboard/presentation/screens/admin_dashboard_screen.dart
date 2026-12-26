import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/admin_dashboard/presentation/providers/admin_dashboard_provider.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/screens/production_details_screen.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';
import '../widgets/assign_stages_modal.dart';
import '../widgets/empty_state.dart';
import '../widgets/metric_card.dart';
import '../widgets/progress_chart.dart';
import '../widgets/section_card.dart';
import '../widgets/status_chip.dart';
import '../widgets/summary_card.dart';

/// Modern Enterprise Admin Dashboard: High-density operational overview.
/// Surfaces live manufacturing KPIs, pipeline & stage distribution charts,
/// active work orders, stage approvals/blockers, stock alerts, and filterable
/// floor operations strictly derived from existing Firestore subscriptions.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  final TextEditingController _opsSearchController = TextEditingController();

  @override
  void dispose() {
    _opsSearchController.dispose();
    super.dispose();
  }

  void _refreshAllFeeds() {
    ref.invalidate(employeesStreamProvider);
    ref.invalidate(lowStockBalancesStreamProvider);
    ref.invalidate(tasksStreamProvider);
    ref.invalidate(productionOrdersStreamProvider);
    ref.invalidate(allActiveProcessesStreamProvider);
    ref.read(adminLastRefreshedProvider.notifier).markRefreshed();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).user;

    if (user == null) {
      return const LoadingWidget(message: 'Loading administrator profile...');
    }

    final summary = ref.watch(adminDashboardSummaryProvider);
    final filteredOps = ref.watch(filteredAdminOperationsProvider);
    final selectedOpFilter = ref.watch(adminOperationFilterProvider);
    final lastRefreshed = ref.watch(adminLastRefreshedProvider);

    return RefreshIndicator(
      onRefresh: () async => _refreshAllFeeds(),
      child: LayoutBuilder(
        builder: (context, screenConstraints) {
          final width = screenConstraints.maxWidth;
          final isMobile = width < 600;
          final horizontalPad = width >= 1024 ? 24.0 : (isMobile ? 12.0 : 20.0);

          return SingleChildScrollView(
            padding: EdgeInsets.all(horizontalPad),
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // -------------------------------------------------------------
                // SECTION 1: COMPACT OPERATIONS COMMAND HEADER
                // -------------------------------------------------------------
                _buildCommandHeader(
                  context: context,
                  userFullName: user.fullName,
                  summary: summary,
                  lastRefreshed: lastRefreshed,
                  isCompactHeader: width < 860,
                  isMobile: isMobile,
                ),

                if (summary.hasError) ...[
                  const SizedBox(height: 16),
                  _buildSyncErrorBanner(context, summary),
                ],

                const SizedBox(height: 20),

                // -------------------------------------------------------------
                // SECTION 2: 4 LIVE KPI TILES (Responsive without fixed aspect)
                // -------------------------------------------------------------
                _buildKpiGrid(context, summary),

                const SizedBox(height: 20),

                // -------------------------------------------------------------
                // SECTION 3: PRODUCTION VISIBILITY (Pipeline & Stage Charts)
                // -------------------------------------------------------------
                _buildProductionVisibilitySection(context, summary),

                const SizedBox(height: 20),

                // -------------------------------------------------------------
                // SECTION 4: ACTION-REQUIRED ZONE (2/3 Orders, 1/3 Alerts)
                // -------------------------------------------------------------
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 960;

                    if (!isWide) {
                      return Column(
                        children: [
                          _buildActiveWorkOrdersSection(context, summary),
                          const SizedBox(height: 20),
                          _buildAlertsColumn(context, summary),
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 64,
                          child:
                              _buildActiveWorkOrdersSection(context, summary),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          flex: 36,
                          child: _buildAlertsColumn(context, summary),
                        ),
                      ],
                    );
                  },
                ),

                const SizedBox(height: 20),

                // -------------------------------------------------------------
                // SECTION 5: FILTERABLE FLOOR OPERATIONS & TASKS
                // -------------------------------------------------------------
                _buildFloorOperationsSection(
                  context: context,
                  summary: summary,
                  filteredOps: filteredOps,
                  selectedFilter: selectedOpFilter,
                  screenWidth: width,
                ),

                const SizedBox(height: 32),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCommandHeader({
    required BuildContext context,
    required String userFullName,
    required AdminDashboardSummary summary,
    required DateTime lastRefreshed,
    required bool isCompactHeader,
    required bool isMobile,
  }) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final formattedTime = DateFormat('HH:mm').format(lastRefreshed);

    final (Color syncColor, String syncLabel, IconData syncIcon) =
        summary.hasError
            ? (tokens.danger, 'SYNC ISSUE', Icons.error_outline_rounded)
            : (summary.isInitialLoading || summary.isSyncing)
                ? (tokens.warning, 'SYNCING...', Icons.sync_rounded)
                : (
                    tokens.success,
                    'LIVE SYNC • $formattedTime',
                    Icons.circle
                  );

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            Text(
              'Welcome back, $userFullName',
              style: TextStyle(
                fontSize: isMobile ? 20 : 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: theme.colorScheme.onSurface,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: syncColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: syncColor.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    syncIcon,
                    size: syncIcon == Icons.circle ? 7 : 12,
                    color: syncColor,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      syncLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: syncColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Real-time work orders, stage approvals, safety stock levels, and personnel operations.',
          style: TextStyle(
            fontSize: 12.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final actionsBlock = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Refresh'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          onPressed: _refreshAllFeeds,
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Launch Work Order'),
          style: ElevatedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
          onPressed: () => context.push(RouteNames.adminProduction),
        ),
      ],
    );

    if (isCompactHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleBlock,
          const SizedBox(height: 12),
          actionsBlock,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: 16),
        actionsBlock,
      ],
    );
  }

  Widget _buildSyncErrorBanner(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final tokens = context.adminTokens;
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: tokens.danger, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Some live streams could not sync',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  summary.errorMessages.first,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          TextButton.icon(
            onPressed: _refreshAllFeeds,
            icon: Icon(Icons.refresh_rounded, size: 16, color: tokens.danger),
            label: Text(
              'Retry',
              style: TextStyle(
                color: tokens.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid(BuildContext context, AdminDashboardSummary summary) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

    final cards = [
      MetricCard(
        title: 'Total Personnel',
        value: '${summary.totalEmployees}',
        subtitle: summary.totalEmployees > 0
            ? '${summary.operatorCount} operators • ${summary.adminCount} admins'
            : 'No team members registered',
        badgeText: summary.activeEmployeesCount > 0
            ? '${summary.activeEmployeesCount} Active'
            : null,
        badgeColor: tokens.success,
        icon: Icons.people_outline_rounded,
        accentColor: theme.colorScheme.primary,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminEmployees),
      ),
      MetricCard(
        title: 'Active Processes',
        value: '${summary.activeProcessesCount}',
        subtitle: summary.activeProcessesCount > 0
            ? '${summary.inProductionOrdersCount} orders in production'
            : 'Stations currently idle',
        badgeText: summary.stagePendingApprovalCount > 0
            ? '${summary.stagePendingApprovalCount} Approvals'
            : null,
        badgeColor: tokens.warning,
        icon: Icons.precision_manufacturing_rounded,
        accentColor: tokens.info,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminProduction),
      ),
      MetricCard(
        title: 'Pending Tasks',
        value: '${summary.pendingTasksCount}',
        subtitle: summary.pendingTasksCount > 0
            ? 'Awaiting technician action'
            : 'All floor tasks cleared',
        badgeText: summary.stageBlockedOrReworkCount > 0
            ? '${summary.stageBlockedOrReworkCount} Blocked'
            : null,
        badgeColor: tokens.danger,
        icon: Icons.assignment_outlined,
        accentColor: tokens.warning,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminProduction),
      ),
      MetricCard(
        title: 'Low Stock Alerts',
        value: '${summary.lowStockCount}',
        subtitle: summary.lowStockCount > 0
            ? '${summary.lowStockCount} items below safety minimum'
            : 'All materials optimal',
        badgeText: summary.outOfStockCount > 0
            ? '${summary.outOfStockCount} Out of Stock'
            : null,
        badgeColor: tokens.danger,
        icon: Icons.warning_amber_rounded,
        accentColor:
            summary.lowStockCount > 0 ? tokens.danger : tokens.success,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminInventory),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        if (w >= 960) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) const SizedBox(width: 12),
              ],
            ],
          );
        }

        if (w >= 540) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[1]),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[3]),
                ],
              ),
            ],
          );
        }

        return Column(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              cards[i],
              if (i < cards.length - 1) const SizedBox(height: 10),
            ],
          ],
        );
      },
    );
  }

  Widget _buildProductionVisibilitySection(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final tokens = context.adminTokens;
    final theme = Theme.of(context);
    final avgPct = (summary.avgActiveOrderProgress * 100).round();

    final orderPipelineCard = SectionCard(
      title: 'Order Pipeline Breakdown',
      subtitle: summary.totalOrdersCount > 0
          ? '${summary.totalOrdersCount} total orders • $avgPct% avg active batch progress'
          : 'No work orders created yet',
      icon: Icons.bar_chart_rounded,
      iconColor: theme.colorScheme.primary,
      trailing: TextButton(
        onPressed: () => context.push(RouteNames.adminProduction),
        child: const Text('Production'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductionProgressChart(
            emptyMessage:
                'Launch a work order to track in-production, scheduled, and completed batches.',
            segments: [
              ProgressChartSegment(
                label: 'In Production',
                count: summary.inProductionOrdersCount,
                color: tokens.info,
              ),
              ProgressChartSegment(
                label: 'Scheduled',
                count: summary.scheduledOrdersCount,
                color: tokens.warning,
              ),
              ProgressChartSegment(
                label: 'Completed',
                count: summary.completedOrdersCount,
                color: tokens.success,
              ),
              ProgressChartSegment(
                label: 'On Hold',
                count: summary.onHoldOrdersCount,
                color: tokens.danger,
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 380;
              final overdueTile = SummaryCard(
                label: 'Schedule Health',
                value: summary.overdueOrdersCount > 0
                    ? '${summary.overdueOrdersCount} Overdue'
                    : 'On Track',
                helper: summary.overdueOrdersCount > 0 ? 'Past due' : null,
                icon: summary.overdueOrdersCount > 0
                    ? Icons.event_busy_rounded
                    : Icons.event_available_rounded,
                color: summary.overdueOrdersCount > 0
                    ? tokens.danger
                    : tokens.success,
                onTap: () => context.push(RouteNames.adminProduction),
              );
              final workflowTile = SummaryCard(
                label: 'Workflow Mix',
                value:
                    '${summary.cuttingOrdersCount} / ${summary.nonCuttingOrdersCount}',
                helper: 'Cut / Non-Cut',
                icon: Icons.alt_route_rounded,
                color: theme.colorScheme.primary,
                onTap: () => context.push(RouteNames.adminProduction),
              );

              if (stack) {
                return Column(
                  children: [
                    overdueTile,
                    const SizedBox(height: 8),
                    workflowTile,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: overdueTile),
                  const SizedBox(width: 10),
                  Expanded(child: workflowTile),
                ],
              );
            },
          ),
        ],
      ),
    );

    final stageExecutionCard = SectionCard(
      title: 'Floor Stage Execution',
      subtitle: summary.totalActiveStagesCount > 0
          ? '${summary.totalActiveStagesCount} stages across non-completed orders'
          : 'No active stage snapshots loaded',
      icon: Icons.layers_outlined,
      iconColor: tokens.info,
      badgeCount: summary.stagePendingApprovalCount +
          summary.stageBlockedOrReworkCount,
      badgeColor: summary.stageBlockedOrReworkCount > 0
          ? tokens.danger
          : tokens.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductionProgressChart(
            emptyMessage:
                'No active manufacturing stages found for open work orders.',
            showZeroSegments: false,
            segments: [
              ProgressChartSegment(
                label: 'In Progress',
                count: summary.stageInProgressCount,
                color: tokens.info,
              ),
              ProgressChartSegment(
                label: 'Needs Approval',
                count: summary.stagePendingApprovalCount,
                color: tokens.warning,
              ),
              ProgressChartSegment(
                label: 'Assigned',
                count: summary.stageAssignedCount,
                color: theme.colorScheme.primary,
              ),
              ProgressChartSegment(
                label: 'Blocked / Rework',
                count: summary.stageBlockedOrReworkCount,
                color: tokens.danger,
              ),
              ProgressChartSegment(
                label: 'Completed',
                count: summary.stageCompletedCount,
                color: tokens.success,
              ),
              ProgressChartSegment(
                label: 'Not Started',
                count: summary.stageNotStartedCount,
                color: const Color(0xFF94A3B8),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 380;
              final approvalTile = SummaryCard(
                label: 'Stage Approvals',
                value: '${summary.stagePendingApprovalCount}',
                helper: summary.stagePendingApprovalCount > 0
                    ? 'Ready for sign-off'
                    : 'Queue clear',
                icon: Icons.approval_rounded,
                color: summary.stagePendingApprovalCount > 0
                    ? tokens.warning
                    : tokens.success,
                onTap: () => ref
                    .read(adminOperationFilterProvider.notifier)
                    .setFilter(AdminOperationFilter.pendingApproval),
              );
              final blockedTile = SummaryCard(
                label: 'Blocked / Rework',
                value: '${summary.stageBlockedOrReworkCount}',
                helper: summary.stageBlockedOrReworkCount > 0
                    ? 'Needs attention'
                    : 'Zero blockers',
                icon: Icons.report_problem_outlined,
                color: summary.stageBlockedOrReworkCount > 0
                    ? tokens.danger
                    : tokens.success,
                onTap: () => ref
                    .read(adminOperationFilterProvider.notifier)
                    .setFilter(AdminOperationFilter.blocked),
              );

              if (stack) {
                return Column(
                  children: [
                    approvalTile,
                    const SizedBox(height: 8),
                    blockedTile,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: approvalTile),
                  const SizedBox(width: 10),
                  Expanded(child: blockedTile),
                ],
              );
            },
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 960) {
          return Column(
            children: [
              orderPipelineCard,
              const SizedBox(height: 16),
              stageExecutionCard,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: orderPipelineCard),
            const SizedBox(width: 20),
            Expanded(child: stageExecutionCard),
          ],
        );
      },
    );
  }

  Widget _buildActiveWorkOrdersSection(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final activeOrders = summary.activeOrders;

    return SectionCard(
      title: 'In-Flight Work Orders & Batches',
      subtitle:
          '${activeOrders.length} active production orders prioritized by due date & urgency',
      icon: Icons.precision_manufacturing_outlined,
      badgeCount: activeOrders.length,
      trailing: TextButton.icon(
        icon: const Icon(Icons.arrow_forward_rounded, size: 14),
        label: const Text('All Orders'),
        onPressed: () => context.push(RouteNames.adminProduction),
      ),
      child: summary.isInitialLoading
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 140),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: LoadingWidget(message: 'Loading active work orders...'),
              ),
            )
          : activeOrders.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.inventory_2_outlined,
                  title: 'No active production orders',
                  description:
                      'All work orders are completed or none have been launched yet.',
                  action: ElevatedButton.icon(
                    onPressed: () => context.push(RouteNames.adminProduction),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Launch Work Order'),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: min(5, activeOrders.length),
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final order = activeOrders[index];
                    return _buildOrderCard(
                      context,
                      order,
                      summary.orderStageSummaries[order.id],
                    );
                  },
                ),
    );
  }

  Widget _buildOrderCard(
    BuildContext context,
    ProductionOrder order,
    AdminOrderStageSummary? stageSummary,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final progressRatio = order.progressPercentage.clamp(0.0, 1.0);
    final progressPct = (progressRatio * 100).round();
    final now = DateTime.now();
    final isOverdue =
        order.dueDate != null && !order.isCompleted && order.dueDate!.isBefore(now);
    final isElevatedPriority = order.priority.toLowerCase() == 'urgent' ||
        order.priority.toLowerCase() == 'high';

    return Material(
      color: isDark
          ? const Color(0xFF1C2B41).withValues(alpha: 0.48)
          : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ProductionDetailsScreen(order: order),
            ),
          );
        },
        hoverColor: theme.colorScheme.primary.withValues(alpha: 0.04),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isOverdue
                  ? tokens.danger.withValues(alpha: 0.5)
                  : theme.colorScheme.outline,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top row: status, order number, badges, quantity
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusChip.fromStatus(order.status),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primarySoft,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          order.orderNumber,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      if (isElevatedPriority)
                        StatusChip.fromStatus(order.priority),
                      if (isOverdue)
                        const StatusChip(
                          label: 'OVERDUE',
                          variant: StatusVariant.error,
                          icon: Icons.event_busy_rounded,
                        ),
                    ],
                  ),
                  Text(
                    '${order.completedQuantity.toStringAsFixed(0)} / ${order.targetQuantity.toStringAsFixed(0)} ${order.unit}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Product Name
              Text(
                order.productName,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),

              // Metadata row: customer, workflow type, due date, stage rollup
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.alt_route_rounded,
                        size: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          order.isCutting ? 'Cutting' : 'Non-Cutting',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (order.customerName.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.business_outlined,
                          size: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            order.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (order.dueDate != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.event_outlined,
                          size: 13,
                          color: isOverdue
                              ? tokens.danger
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Due ${DateFormat('dd MMM').format(order.dueDate!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight:
                                  isOverdue ? FontWeight.w700 : FontWeight.w500,
                              color: isOverdue
                                  ? tokens.danger
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (stageSummary != null && stageSummary.totalStages > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.checklist_rounded,
                          size: 13,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${stageSummary.completedStages}/${stageSummary.totalStages} stages done',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),

              const SizedBox(height: 10),

              // Progress Bar (fixed 0.0–1.0 scale)
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progressRatio,
                        backgroundColor: isDark
                            ? const Color(0xFF304155)
                            : const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          order.isOnHold
                              ? tokens.danger
                              : (order.isInProduction
                                  ? theme.colorScheme.primary
                                  : tokens.warning),
                        ),
                        minHeight: 7,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$progressPct%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // Actions
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        AssignStagesModal.show(context, ref, order),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                    label: const Text('Assign Stages'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              ProductionDetailsScreen(order: order),
                        ),
                      );
                    },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                    label: const Text('Stage Details'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlertsColumn(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    return Column(
      children: [
        if (summary.attentionStages.isNotEmpty) ...[
          _buildStageAttentionSection(context, summary),
          const SizedBox(height: 20),
        ],
        _buildUrgentStockAlertsSection(context, summary),
      ],
    );
  }

  Widget _buildStageAttentionSection(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final tokens = context.adminTokens;
    final theme = Theme.of(context);
    final attention = summary.attentionStages;

    return SectionCard(
      title: 'Approvals & Stage Blockers',
      subtitle: '${attention.length} stages requiring supervisor review',
      icon: Icons.approval_rounded,
      iconColor: tokens.warning,
      badgeCount: attention.length,
      badgeColor: tokens.warning,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: min(4, attention.length),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final stage = attention[index];
          final order = summary.ordersById[stage.orderId];
          final isBlocker = stage.isBlocked || stage.isReworkRequired;
          final accent = isBlocker ? tokens.danger : tokens.warning;

          return Material(
            color: accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: order != null
                  ? () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ProductionDetailsScreen(order: order),
                        ),
                      );
                    }
                  : () => context.push(RouteNames.adminProduction),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Step ${stage.sequence}: ${stage.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        StatusChip.fromStatus(stage.status),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${order?.orderNumber ?? stage.orderId} • ${stage.assignedOperatorsDisplay}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildUrgentStockAlertsSection(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final tokens = context.adminTokens;
    final lowStockBalances = summary.urgentStockAlerts;

    return SectionCard(
      title: 'Urgent Stock Alerts',
      subtitle: lowStockBalances.isEmpty
          ? 'All materials above safety minimum'
          : '${lowStockBalances.length} materials below safety threshold',
      icon: Icons.warning_amber_rounded,
      iconColor: lowStockBalances.isEmpty ? tokens.success : tokens.danger,
      badgeCount: lowStockBalances.length,
      badgeColor: tokens.danger,
      trailing: TextButton.icon(
        icon: const Icon(Icons.arrow_forward_rounded, size: 14),
        label: const Text('Inventory'),
        onPressed: () => context.push(RouteNames.adminInventory),
      ),
      child: summary.isInitialLoading
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 130),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LoadingWidget(message: 'Checking safety stock...'),
              ),
            )
          : lowStockBalances.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Stock levels optimal',
                  description:
                      'No inventory items are currently below minimum safety levels.',
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: min(5, lowStockBalances.length),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final balance = lowStockBalances[index];
                    return _buildAlertCard(context, balance);
                  },
                ),
    );
  }

  Widget _buildAlertCard(BuildContext context, StockBalanceModel balance) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final isOutOfStock = balance.availableQuantity <= 0;
    final minStock = max(1, balance.minimumStock);
    final stockRatio = (balance.availableQuantity / minStock).clamp(0.0, 1.0);

    return Material(
      color: tokens.danger.withValues(alpha: isDark ? 0.14 : 0.06),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => context.push(RouteNames.adminInventory),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: tokens.danger.withValues(alpha: isDark ? 0.45 : 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.danger,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            balance.materialSku,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              fontSize: 10,
                              color: isDark
                                  ? const Color(0xFF0B1220)
                                  : Colors.white,
                            ),
                          ),
                        ),
                        if (isOutOfStock)
                          const StatusChip(
                            label: 'OUT OF STOCK',
                            variant: StatusVariant.error,
                          ),
                      ],
                    ),
                    Text(
                      'Min: ${balance.formattedMinimumStock} ${balance.unit}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                balance.materialName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: stockRatio,
                  minHeight: 4,
                  backgroundColor: tokens.danger.withValues(alpha: 0.18),
                  valueColor: AlwaysStoppedAnimation<Color>(tokens.danger),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Available: ${balance.formattedAvailable} ${balance.unit}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: tokens.danger,
                      ),
                    ),
                    Text(
                      balance.locationName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloorOperationsSection({
    required BuildContext context,
    required AdminDashboardSummary summary,
    required List<AdminFloorOperationItem> filteredOps,
    required AdminOperationFilter selectedFilter,
    required double screenWidth,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final useTable = screenWidth >= 880;
    final visibleOps = filteredOps.take(8).toList();

    final countByFilter = <AdminOperationFilter, int>{
      AdminOperationFilter.all: summary.floorOperations.length,
      AdminOperationFilter.inProgress:
          summary.floorOperations.where((o) => o.isInProgress).length,
      AdminOperationFilter.pendingApproval:
          summary.floorOperations.where((o) => o.isPendingApproval).length,
      AdminOperationFilter.pending:
          summary.floorOperations.where((o) => o.isPending).length,
      AdminOperationFilter.blocked:
          summary.floorOperations.where((o) => o.isBlockedOrRework).length,
    };

    return SectionCard(
      title: 'Floor Operations & Assignments',
      subtitle:
          'Active stages & tasks sorted by urgency across manufacturing workstations',
      icon: Icons.assignment_outlined,
      badgeCount: summary.floorOperations.length,
      trailing: TextButton.icon(
        icon: const Icon(Icons.arrow_forward_rounded, size: 14),
        label: const Text('View All in Production'),
        onPressed: () => context.push(RouteNames.adminProduction),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filter Chips + Search Toolbar
          LayoutBuilder(
            builder: (context, constraints) {
              final isWideToolbar = constraints.maxWidth >= 700;
              final filterChips = SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: AdminOperationFilter.values.map((filter) {
                    final isSelected = selectedFilter == filter;
                    final count = countByFilter[filter] ?? 0;

                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(7),
                        onTap: () => ref
                            .read(adminOperationFilterProvider.notifier)
                            .setFilter(filter),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? theme.colorScheme.primary
                                : (isDark
                                    ? const Color(0xFF0E1728)
                                    : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: isSelected
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.outline,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                filter.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? theme.colorScheme.onPrimary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? theme.colorScheme.onPrimary
                                          .withValues(alpha: 0.2)
                                      : theme.colorScheme.outline
                                          .withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '$count',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: isSelected
                                        ? theme.colorScheme.onPrimary
                                        : theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              );

              final searchBox = SizedBox(
                width: isWideToolbar ? 250 : double.infinity,
                height: 36,
                child: TextField(
                  controller: _opsSearchController,
                  onChanged: (val) => ref
                      .read(adminOperationSearchProvider.notifier)
                      .setQuery(val),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Filter operation, order, operator...',
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    suffixIcon: _opsSearchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 15),
                            onPressed: () {
                              _opsSearchController.clear();
                              ref
                                  .read(adminOperationSearchProvider.notifier)
                                  .setQuery('');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? const Color(0xFF0E1728)
                        : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: theme.colorScheme.outline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: theme.colorScheme.outline),
                    ),
                  ),
                ),
              );

              if (isWideToolbar) {
                return Row(
                  children: [
                    Expanded(child: filterChips),
                    const SizedBox(width: 12),
                    searchBox,
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  filterChips,
                  const SizedBox(height: 10),
                  searchBox,
                ],
              );
            },
          ),

          const SizedBox(height: 14),

          if (summary.isInitialLoading)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 140),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: LoadingWidget(message: 'Loading floor operations...'),
              ),
            )
          else if (visibleOps.isEmpty)
            EmptyStateWidget(
              icon: Icons.assignment_outlined,
              title: summary.floorOperations.isEmpty
                  ? 'No operations currently dispatched'
                  : 'No matching floor operations',
              description: summary.floorOperations.isEmpty
                  ? 'Launch a work order in Production to assign manufacturing stages.'
                  : 'Try clearing your filter or search query.',
              action: summary.floorOperations.isNotEmpty
                  ? TextButton(
                      onPressed: () {
                        _opsSearchController.clear();
                        ref
                            .read(adminOperationSearchProvider.notifier)
                            .setQuery('');
                        ref
                            .read(adminOperationFilterProvider.notifier)
                            .setFilter(AdminOperationFilter.all);
                      },
                      child: const Text('Reset Filters'),
                    )
                  : null,
            )
          else if (useTable)
            _buildOperationsDesktopTable(context, visibleOps)
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleOps.length,
              separatorBuilder: (_, _) => Divider(
                color: theme.colorScheme.outline,
                height: 16,
              ),
              itemBuilder: (context, index) =>
                  _buildOperationMobileRow(context, visibleOps[index]),
            ),

          if (filteredOps.length > visibleOps.length) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Showing ${visibleOps.length} of ${filteredOps.length} operations',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                TextButton(
                  onPressed: () => context.push(RouteNames.adminProduction),
                  child: const Text('View Full Queue'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOperationsDesktopTable(
    BuildContext context,
    List<AdminFloorOperationItem> items,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final now = DateTime.now();

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: isDark
                ? const Color(0xFF1C2B41).withValues(alpha: 0.6)
                : const Color(0xFFF8FAFC),
            child: Row(
              children: [
                Expanded(
                  flex: 31,
                  child: Text(
                    'OPERATION / STAGE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  flex: 15,
                  child: Text(
                    'WORK ORDER',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  flex: 19,
                  child: Text(
                    'OPERATOR',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: Text(
                    'DUE DATE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  flex: 22,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'STATUS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (int i = 0; i < items.length; i++) ...[
            _buildDesktopTableRow(context, items[i], now, tokens),
            if (i < items.length - 1) const Divider(height: 1),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopTableRow(
    BuildContext context,
    AdminFloorOperationItem item,
    DateTime now,
    AdminThemeExtension tokens,
  ) {
    final theme = Theme.of(context);
    final isOverdue = item.isOverdueAt(now);

    return InkWell(
      onTap: item.order != null
          ? () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProductionDetailsScreen(order: item.order!),
                ),
              );
            }
          : () => context.push(RouteNames.adminProduction),
      hoverColor: theme.colorScheme.primary.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Expanded(
              flex: 31,
              child: Row(
                children: [
                  Icon(
                    item.isStage
                        ? Icons.layers_outlined
                        : Icons.task_alt_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 15,
              child: Text(
                item.workOrder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            Expanded(
              flex: 19,
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      item.assignedToName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 13,
              child: Text(
                item.dueDate != null
                    ? DateFormat('dd MMM').format(item.dueDate!)
                    : '—',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isOverdue ? FontWeight.w700 : FontWeight.w500,
                  color: isOverdue
                      ? tokens.danger
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              flex: 22,
              child: Align(
                alignment: Alignment.centerRight,
                child: StatusChip.fromStatus(item.status),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOperationMobileRow(
    BuildContext context,
    AdminFloorOperationItem item,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final isOverdue = item.isOverdueAt(DateTime.now());

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: item.order != null
          ? () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProductionDetailsScreen(order: item.order!),
                ),
              );
            }
          : () => context.push(RouteNames.adminProduction),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1C2B41)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    item.isStage
                        ? Icons.layers_outlined
                        : Icons.task_alt_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.workOrder} • ${item.stage}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusChip.fromStatus(item.status),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.person_outline_rounded,
                        size: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.assignedToName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (item.dueDate != null)
                    Text(
                      'Due ${DateFormat('dd MMM').format(item.dueDate!)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            isOverdue ? FontWeight.w700 : FontWeight.w500,
                        color: isOverdue
                            ? tokens.danger
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
