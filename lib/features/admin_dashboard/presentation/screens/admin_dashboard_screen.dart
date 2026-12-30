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

/// Simplified, action-focused Admin Dashboard.
/// Prioritizes live KPIs, quick actions, active work orders (with search,
/// Assign Stages, and Open Flow), approvals/blockers, and low-stock alerts,
/// with compact charts and a collapsible full task/stage list below.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  final TextEditingController _orderSearchCtrl = TextEditingController();
  final TextEditingController _opsSearchCtrl = TextEditingController();
  String _orderFilter = 'Active'; // 'Active', 'Overdue'

  @override
  void dispose() {
    _orderSearchCtrl.dispose();
    _opsSearchCtrl.dispose();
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
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isMobile = width < 600;
          final isWide = width >= 960;
          final pad = width >= 1024 ? 24.0 : (isMobile ? 12.0 : 20.0);

          return SingleChildScrollView(
            padding: EdgeInsets.all(pad),
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Simple Welcome Header
                _buildHeader(
                  context: context,
                  userFullName: user.fullName,
                  summary: summary,
                  lastRefreshed: lastRefreshed,
                  isCompact: width < 820,
                  isMobile: isMobile,
                ),

                if (summary.hasError) ...[
                  const SizedBox(height: 14),
                  _buildSyncErrorBanner(context, summary),
                ],

                const SizedBox(height: 16),

                // 2. 4 Key Numbers
                _buildKpiGrid(context, summary),

                const SizedBox(height: 14),

                // 3. One-Tap Quick Actions
                _buildQuickActions(context),

                const SizedBox(height: 18),

                // 4. Primary Workspace: Active Work Orders + Alerts
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 64,
                        child: _buildActiveOrdersCard(context, summary),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 36,
                        child: _buildAlertsColumn(context, summary),
                      ),
                    ],
                  )
                else ...[
                  _buildActiveOrdersCard(context, summary),
                  const SizedBox(height: 16),
                  _buildAlertsColumn(context, summary),
                ],

                const SizedBox(height: 18),

                // 5. Compact Charts (no cluttered nested card boxes)
                _buildCompactCharts(context, summary),

                const SizedBox(height: 16),

                // 6. Collapsible Full Task & Stage List (closed by default)
                _buildCollapsibleOperations(
                  context: context,
                  summary: summary,
                  filteredOps: filteredOps,
                  selectedFilter: selectedOpFilter,
                ),

                const SizedBox(height: 28),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required String userFullName,
    required AdminDashboardSummary summary,
    required DateTime lastRefreshed,
    required bool isCompact,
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
                : (tokens.success, 'LIVE • $formattedTime', Icons.circle);

    final titleBlock = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 6,
      children: [
        Text(
          'Welcome back, $userFullName',
          style: TextStyle(
            fontSize: isMobile ? 20 : 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: theme.colorScheme.onSurface,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: syncColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: syncColor.withValues(alpha: 0.35)),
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
              Text(
                syncLabel,
                style: TextStyle(
                  color: syncColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ],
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onPressed: _refreshAllFeeds,
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('New Order'),
          style: ElevatedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          onPressed: () => context.push(RouteNames.adminProduction),
        ),
      ],
    );

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleBlock,
          const SizedBox(height: 10),
          actionsBlock,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: 12),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: tokens.danger, size: 20),
          const SizedBox(width: 10),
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
                Text(
                  summary.errorMessages.first,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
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
            ? '${summary.activeEmployeesCount} active'
            : 'No staff yet',
        icon: Icons.people_outline_rounded,
        accentColor: theme.colorScheme.primary,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminEmployees),
      ),
      MetricCard(
        title: 'Active Processes',
        value: '${summary.activeProcessesCount}',
        subtitle: summary.stagePendingApprovalCount > 0
            ? '${summary.stagePendingApprovalCount} need approval'
            : 'Running now',
        icon: Icons.precision_manufacturing_rounded,
        accentColor: tokens.info,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminProduction),
      ),
      MetricCard(
        title: 'Pending Tasks',
        value: '${summary.pendingTasksCount}',
        subtitle: summary.stageBlockedOrReworkCount > 0
            ? '${summary.stageBlockedOrReworkCount} blocked'
            : 'Queue clear',
        icon: Icons.pending_actions_rounded,
        accentColor: tokens.warning,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminProduction),
      ),
      MetricCard(
        title: 'Low Stock Alerts',
        value: '${summary.lowStockCount}',
        subtitle: summary.outOfStockCount > 0
            ? '${summary.outOfStockCount} out of stock'
            : (summary.lowStockCount > 0 ? 'Below minimum' : 'Stock OK'),
        icon: Icons.warning_amber_rounded,
        accentColor: summary.lowStockCount > 0 ? tokens.danger : tokens.success,
        isLoading: summary.isInitialLoading,
        onTap: () => context.push(RouteNames.adminInventory),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 1000 ? 4 : (w >= 460 ? 2 : 1);
        const spacing = 12.0;
        final cardWidth = (w - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final card in cards)
              SizedBox(width: cardWidth, child: card),
          ],
        );
      },
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final actions = [
      (Icons.category_outlined, 'Products', RouteNames.adminProducts),
      (Icons.precision_manufacturing_outlined, 'Production', RouteNames.adminProduction),
      (Icons.inventory_2_outlined, 'Materials', RouteNames.adminInventory),
      (Icons.people_outline_rounded, 'Staff', RouteNames.adminEmployees),
      (Icons.receipt_long_outlined, 'Billing', RouteNames.adminBilling),
      (Icons.analytics_outlined, 'Reports', RouteNames.adminReports),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (int i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ActionChip(
              avatar: Icon(
                actions[i].$1,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              label: Text(
                actions[i].$2,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              backgroundColor:
                  isDark ? const Color(0xFF152235) : Colors.white,
              side: BorderSide(color: theme.colorScheme.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              onPressed: () => context.push(actions[i].$3),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveOrdersCard(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final query = _orderSearchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();

    final filtered = summary.activeOrders.where((order) {
      if (_orderFilter == 'Overdue') {
        final isOverdue = order.dueDate != null &&
            !order.isCompleted &&
            order.dueDate!.isBefore(now);
        if (!isOverdue) return false;
      }
      if (query.isNotEmpty) {
        final match = order.productName.toLowerCase().contains(query) ||
            order.orderNumber.toLowerCase().contains(query) ||
            order.customerName.toLowerCase().contains(query);
        if (!match) return false;
      }
      return true;
    }).toList();

    return SectionCard(
      title: 'Active Work Orders',
      subtitle: summary.activeOrders.isEmpty
          ? 'No orders in progress'
          : '${summary.activeOrders.length} active • ${summary.overdueOrdersCount} overdue',
      icon: Icons.work_outline_rounded,
      iconColor: theme.colorScheme.primary,
      badgeCount: summary.activeOrders.length,
      trailing: TextButton(
        onPressed: () => context.push(RouteNames.adminProduction),
        child: const Text('View All'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary.activeOrders.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: TextField(
                    controller: _orderSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search product, order # or customer...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                _orderSearchCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                    ),
                  ),
                ),
                for (final f in ['Active', 'Overdue'])
                  ChoiceChip(
                    label: Text(
                      f == 'Overdue' && summary.overdueOrdersCount > 0
                          ? 'Overdue (${summary.overdueOrdersCount})'
                          : f,
                    ),
                    selected: _orderFilter == f,
                    onSelected: (_) => setState(() => _orderFilter = f),
                    visualDensity: VisualDensity.compact,
                    selectedColor: f == 'Overdue'
                        ? tokens.danger
                        : theme.colorScheme.primary,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: _orderFilter == f
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: _orderFilter == f
                          ? Colors.white
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (summary.isInitialLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: LoadingWidget(message: 'Loading active orders...'),
            )
          else if (filtered.isEmpty)
            EmptyStateWidget(
              icon: Icons.inbox_outlined,
              title: summary.activeOrders.isEmpty
                  ? 'No active work orders'
                  : 'No matching orders',
              description: summary.activeOrders.isEmpty
                  ? 'Tap "New Order" above to start production.'
                  : 'Try clearing your search or switching filter.',
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: min(8, filtered.length),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final order = filtered[index];
                return _buildCompactOrderCard(
                  context,
                  order,
                  summary.orderStageSummaries[order.id],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCompactOrderCard(
    BuildContext context,
    ProductionOrder order,
    AdminOrderStageSummary? stageSummary,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final progressRatio = order.progressPercentage.clamp(0.0, 1.0);
    final progressPct = (progressRatio * 100).round();
    final isOverdue = order.dueDate != null &&
        !order.isCompleted &&
        order.dueDate!.isBefore(DateTime.now());
    final isUrgent = order.priority.toLowerCase() == 'urgent';

    final stageNotes = <String>[];
    if (stageSummary != null && stageSummary.totalStages > 0) {
      stageNotes.add(
        '${stageSummary.completedStages}/${stageSummary.totalStages} done',
      );
      if (stageSummary.inProgressStages > 0) {
        stageNotes.add('${stageSummary.inProgressStages} working');
      }
      if (stageSummary.pendingApprovalStages > 0) {
        stageNotes.add('${stageSummary.pendingApprovalStages} approval');
      }
      if (stageSummary.blockedOrReworkStages > 0) {
        stageNotes.add('${stageSummary.blockedOrReworkStages} blocked');
      }
    }

    return Material(
      color: isDark
          ? const Color(0xFF1C2B41).withValues(alpha: 0.45)
          : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ProductionDetailsScreen(order: order),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(12),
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
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  if (isOverdue)
                    const StatusChip(
                      label: 'OVERDUE',
                      variant: StatusVariant.error,
                      icon: Icons.warning_amber_rounded,
                    )
                  else if (isUrgent)
                    const StatusChip(
                      label: 'URGENT',
                      variant: StatusVariant.error,
                    ),
                  if (order.customerName.trim().isNotEmpty)
                    Text(
                      order.customerName,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                order.productName,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progressRatio,
                        minHeight: 6,
                        backgroundColor: isDark
                            ? const Color(0xFF0E1728)
                            : const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isOverdue
                              ? tokens.danger
                              : (progressPct >= 100
                                  ? tokens.success
                                  : theme.colorScheme.primary),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$progressPct%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (stageNotes.isNotEmpty)
                    Text(
                      stageNotes.join(' • '),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Text(
                      '${order.completedQuantity.toInt()} / ${order.targetQuantity.toInt()} ${order.unit}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            AssignStagesModal.show(context, ref, order),
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                        label: const Text('Assign'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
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
                              builder: (_) =>
                                  ProductionDetailsScreen(order: order),
                            ),
                          );
                        },
                        icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                        label: const Text('Open Flow'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          textStyle: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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
          _buildStageAttentionCard(context, summary),
          const SizedBox(height: 16),
        ],
        _buildStockAlertsCard(context, summary),
      ],
    );
  }

  Widget _buildStageAttentionCard(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final attention = summary.attentionStages;

    return SectionCard(
      title: 'Approvals & Stage Blockers',
      subtitle: '${attention.length} waiting for review',
      icon: Icons.approval_rounded,
      iconColor: tokens.warning,
      badgeCount: attention.length,
      badgeColor: tokens.warning,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: min(5, attention.length),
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
                    const SizedBox(height: 4),
                    Text(
                      '${order?.orderNumber ?? stage.orderId} • ${stage.assignedOperatorsDisplay}',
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
            ),
          );
        },
      ),
    );
  }

  Widget _buildStockAlertsCard(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final tokens = context.adminTokens;
    final lowStock = summary.urgentStockAlerts;

    return SectionCard(
      title: 'Urgent Stock Alerts',
      subtitle: lowStock.isEmpty
          ? 'All materials OK'
          : '${lowStock.length} below minimum',
      icon: Icons.warning_amber_rounded,
      iconColor: lowStock.isEmpty ? tokens.success : tokens.danger,
      badgeCount: lowStock.length,
      badgeColor: tokens.danger,
      trailing: TextButton(
        onPressed: () => context.push(RouteNames.adminInventory),
        child: const Text('Inventory'),
      ),
      child: summary.isInitialLoading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: LoadingWidget(message: 'Checking safety stock...'),
            )
          : lowStock.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Stock levels optimal',
                  description: 'No items are below minimum safety levels.',
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: min(5, lowStock.length),
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildStockAlertRow(context, lowStock[index]),
                ),
    );
  }

  Widget _buildStockAlertRow(BuildContext context, StockBalanceModel balance) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isOut = balance.availableQuantity <= 0;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (isOut ? tokens.danger : tokens.warning).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: (isOut ? tokens.danger : tokens.warning).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  balance.materialName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${balance.availableQuantity} / ${balance.minimumStock} ${balance.unit}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusChip(
            label: isOut ? 'OUT OF STOCK' : 'LOW STOCK',
            variant: isOut ? StatusVariant.error : StatusVariant.warning,
          ),
        ],
      ),
    );
  }

  Widget _buildCompactCharts(
    BuildContext context,
    AdminDashboardSummary summary,
  ) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

    final orderChartCard = SectionCard(
      title: 'Order Pipeline Breakdown',
      subtitle: '${summary.totalOrdersCount} total orders',
      icon: Icons.pie_chart_outline_rounded,
      iconColor: theme.colorScheme.primary,
      child: ProductionProgressChart(
        emptyMessage: 'No work orders yet.',
        showZeroSegments: false,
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
    );

    final stageChartCard = SectionCard(
      title: 'Floor Stage Execution',
      subtitle: '${summary.totalActiveStagesCount} active stages',
      icon: Icons.layers_outlined,
      iconColor: tokens.info,
      child: ProductionProgressChart(
        emptyMessage: 'No active stages found.',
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
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: orderChartCard),
              const SizedBox(width: 18),
              Expanded(child: stageChartCard),
            ],
          );
        }
        return Column(
          children: [
            orderChartCard,
            const SizedBox(height: 16),
            stageChartCard,
          ],
        );
      },
    );
  }

  Widget _buildCollapsibleOperations({
    required BuildContext context,
    required AdminDashboardSummary summary,
    required List<AdminFloorOperationItem> filteredOps,
    required AdminOperationFilter selectedFilter,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: Icon(
            Icons.list_alt_rounded,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            'All Tasks & Stages (${summary.floorOperations.length})',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          subtitle: Text(
            'Expand to search and filter every floor operation',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: TextField(
                    controller: _opsSearchCtrl,
                    onChanged: (v) =>
                        ref.read(adminOperationSearchProvider.notifier).setQuery(v),
                    decoration: InputDecoration(
                      hintText: 'Search task, stage, worker...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _opsSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                _opsSearchCtrl.clear();
                                ref
                                    .read(adminOperationSearchProvider.notifier)
                                    .setQuery('');
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                    ),
                  ),
                ),
                for (final filter in AdminOperationFilter.values)
                  ChoiceChip(
                    label: Text(filter.label),
                    selected: selectedFilter == filter,
                    onSelected: (_) => ref
                        .read(adminOperationFilterProvider.notifier)
                        .setFilter(filter),
                    visualDensity: VisualDensity.compact,
                    selectedColor: theme.colorScheme.primary,
                    labelStyle: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selectedFilter == filter
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: selectedFilter == filter
                          ? Colors.white
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (filteredOps.isEmpty)
              const EmptyStateWidget(
                icon: Icons.filter_list_off_rounded,
                title: 'No matching operations',
                description: 'Try clearing your search or picking another filter.',
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: min(20, filteredOps.length),
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = filteredOps[index];
                  return Material(
                    color: isDark
                        ? const Color(0xFF0E1728)
                        : const Color(0xFFF8FAFC),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: theme.colorScheme.outline),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: item.order != null
                          ? () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ProductionDetailsScreen(order: item.order!),
                                ),
                              );
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${item.workOrder} • ${item.assignedToName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusChip.fromStatus(item.status),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
