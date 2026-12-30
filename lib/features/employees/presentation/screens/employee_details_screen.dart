import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/reports/data/employee_efficiency_calculator.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';

/// Admin evaluation screen displaying an employee's Cutting & Non-Cutting efficiency,
/// stage strengths, and timestamped stage execution log.
class EmployeeDetailsScreen extends ConsumerStatefulWidget {
  final AppUserModel employee;
  final String initialWorkflowFilter;

  const EmployeeDetailsScreen({
    super.key,
    required this.employee,
    this.initialWorkflowFilter = 'ALL',
  });

  @override
  ConsumerState<EmployeeDetailsScreen> createState() => _EmployeeDetailsScreenState();
}

class _EmployeeDetailsScreenState extends ConsumerState<EmployeeDetailsScreen> {
  late String _workflowFilter;
  late bool _canManageInventory;
  bool _savingInventoryAccess = false;

  @override
  void initState() {
    super.initState();
    _workflowFilter = widget.initialWorkflowFilter;
    _canManageInventory = widget.employee.canManageInventory;
  }

  Future<void> _toggleInventoryAccess(bool nextValue) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _savingInventoryAccess = true;
      _canManageInventory = nextValue;
    });

    try {
      await ref.read(employeeRepositoryProvider).setInventoryAccess(
            uid: widget.employee.uid,
            canManageInventory: nextValue,
            orgId: widget.employee.organizationId,
          );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            nextValue
                ? 'Granted Materials & Stock access to ${widget.employee.fullName}.'
                : 'Revoked Materials & Stock access from ${widget.employee.fullName}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _canManageInventory = !nextValue);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to update inventory access: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _savingInventoryAccess = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final stagesAsync = ref.watch(allOrganizationProcessesStreamProvider);
    final ordersAsync = ref.watch(productionOrdersStreamProvider);
    final summaries = ref.watch(employeeEfficiencySummariesProvider(_workflowFilter));

    final summary = summaries.cast<EmployeeEfficiencySummary?>().firstWhere(
          (s) => s?.employee.uid == widget.employee.uid,
          orElse: () => null,
        ) ??
        EmployeeEfficiencyCalculator.evaluateSingle(
          employee: widget.employee,
          stages: stagesAsync.value ?? const [],
          orders: ordersAsync.value ?? const [],
          workflowFilter: _workflowFilter,
        );

    final isLoading = stagesAsync.isLoading && (stagesAsync.value == null);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('${widget.employee.fullName} — Evaluation'),
      ),
      body: isLoading
          ? const LoadingWidget(message: 'Loading stage timestamps & metrics...')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Profile Header Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                        child: Text(
                          widget.employee.fullName.isNotEmpty
                              ? widget.employee.fullName[0].toUpperCase()
                              : '?',
                          style: AppTextStyles.titleMedium.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.employee.fullName,
                              style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              widget.employee.email,
                              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                _Pill(
                                  label: widget.employee.role.value,
                                  color: widget.employee.role == UserRole.admin
                                      ? AppColors.primary
                                      : AppColors.info,
                                ),
                                _Pill(
                                  label: widget.employee.isActive ? 'ACTIVE' : 'INACTIVE',
                                  color: widget.employee.isActive ? AppColors.success : AppColors.error,
                                ),
                                if (widget.employee.role != UserRole.admin && _canManageInventory)
                                  const _Pill(
                                    label: 'STOCK ACCESS',
                                    color: AppColors.info,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.employee.role != UserRole.admin) ...[
                  const SizedBox(height: 12),
                  Material(
                    color: AppColors.surface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: AppColors.border),
                    ),
                    child: SwitchListTile(
                      secondary: Icon(
                        _canManageInventory ? Icons.inventory_2_rounded : Icons.inventory_2_outlined,
                        color: _canManageInventory ? AppColors.primary : AppColors.textSecondary,
                      ),
                      title: Text(
                        'Materials & Stock Access',
                        style: AppTextStyles.titleSmall.copyWith(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Allows adding/editing materials, receiving stock (GRN), and issuing stock in the Employee Terminal.',
                        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                      ),
                      value: _canManageInventory,
                      onChanged: _savingInventoryAccess ? null : _toggleInventoryAccess,
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // Workflow Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('ALL', 'All Workflows'),
                        (ProductionWorkflows.cutting, 'Cutting (14 Stages)'),
                        (ProductionWorkflows.nonCutting, 'Non-Cutting (15 Stages)'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: _workflowFilter == entry.$1,
                          onSelected: (_) => setState(() => _workflowFilter = entry.$1),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Efficiency KPI Grid
                LayoutBuilder(
                  builder: (context, constraints) {
                    final effText = summary.overallEfficiencyPercent != null
                        ? '${summary.overallEfficiencyPercent!.toStringAsFixed(0)}%'
                        : '—';
                    final onTimeText = summary.onTimeRatePercent != null
                        ? '${summary.onTimeRatePercent!.toStringAsFixed(0)}% on time'
                        : 'No timed stages';
                    final avgTimeText = FactoryDateUtils.formatDuration(summary.averageStageDuration);
                    final totalTimeText = summary.timedStagesCount > 0
                        ? 'Total: ${FactoryDateUtils.formatDuration(summary.totalWorkDuration)}'
                        : 'Start & complete stages to track';

                    final cards = [
                      _KpiTile(
                        label: 'Completed Stages',
                        value: '${summary.completedStagesCount}',
                        sub: '${summary.cuttingCompletedCount} Cut • ${summary.nonCuttingCompletedCount} Non-Cut',
                        color: AppColors.success,
                      ),
                      _KpiTile(
                        label: 'Avg Stage Time',
                        value: avgTimeText,
                        sub: totalTimeText,
                        color: AppColors.info,
                      ),
                      _KpiTile(
                        label: 'Working Efficiency',
                        value: effText,
                        sub: onTimeText,
                        color: AppColors.primary,
                      ),
                      _KpiTile(
                        label: 'Active / Rework',
                        value: '${summary.inProgressCount} / ${summary.reworkCount}',
                        sub: '${summary.inProgressCount} active • ${summary.reworkCount} rework',
                        color: summary.reworkCount > 0 ? AppColors.warning : AppColors.textSecondary,
                      ),
                    ];

                    const spacing = 10.0;
                    final cols = constraints.maxWidth >= 720
                        ? 4
                        : (constraints.maxWidth >= 340 ? 2 : 1);
                    final cardWidth = (constraints.maxWidth - (spacing * (cols - 1))) / cols;

                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: cards
                          .map(
                            (card) => SizedBox(
                              width: cardWidth,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 88),
                                child: card,
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 20),

                // Stage Strengths Section
                Text('Stage Strengths (Ranked by Output & Efficiency)', style: AppTextStyles.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Identifies which Cutting and Non-Cutting stages this employee completes fastest and most reliably.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                if (summary.strengths.isEmpty)
                  _EmptyCard(message: 'No completed stages recorded for this employee yet.')
                else
                  ...summary.strengths.asMap().entries.map((item) {
                    final rank = item.key + 1;
                    final st = item.value;
                    final effStr = st.efficiencyPercent != null
                        ? '${st.efficiencyPercent!.toStringAsFixed(0)}% eff'
                        : 'Untimed';
                    final effColor = (st.efficiencyPercent ?? 100) >= 100
                        ? AppColors.success
                        : ((st.efficiencyPercent ?? 100) >= 75 ? AppColors.warning : AppColors.error);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: rank == 1 ? AppColors.success.withValues(alpha: 0.5) : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: (rank == 1 ? AppColors.success : AppColors.primary).withValues(alpha: 0.14),
                            child: Text(
                              '#$rank',
                              style: AppTextStyles.labelSmall.copyWith(
                                color: rank == 1 ? AppColors.success : AppColors.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  st.stageName,
                                  style: AppTextStyles.titleSmall.copyWith(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${st.completedCount} completed'
                                  '${st.timedCount > 0 ? ' • Avg: ${FactoryDateUtils.formatDuration(st.averageDuration)}' : ''}'
                                  '${st.expectedHours > 0 ? ' (Est ${st.expectedHours}h)' : ''}',
                                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          _Pill(label: effStr, color: effColor),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 20),

                // Stage Timestamp History Section
                Text('Stage Timestamp Audit Log', style: AppTextStyles.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Exact start and completion timestamps for every assigned or worked stage.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                if (summary.stageLogs.isEmpty)
                  _EmptyCard(message: 'No stage activity recorded under this filter.')
                else
                  ...summary.stageLogs.map((entry) {
                    final proc = entry.stage;
                    final isNonCut = entry.productionType == ProductionWorkflows.nonCutting;
                    final completedAt = proc.effectiveCompletedAt;
                    final statusColor = proc.isCompleted
                        ? AppColors.success
                        : (proc.isInProgress || proc.isPendingApproval
                            ? AppColors.warning
                            : (proc.isReworkRequired || proc.isBlocked ? AppColors.error : AppColors.textSecondary));

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _Pill(label: 'Step ${proc.sequence}', color: AppColors.primary),
                              _Pill(
                                label: isNonCut ? 'NON-CUTTING' : 'CUTTING',
                                color: isNonCut ? AppColors.info : Colors.orange,
                              ),
                              _Pill(label: proc.status.replaceAll('_', ' '), color: statusColor),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            proc.name,
                            style: AppTextStyles.titleSmall.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${entry.orderNumber}${entry.productName.isNotEmpty ? ' • ${entry.productName}' : ''}',
                            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Started: ${FactoryDateUtils.formatFactoryDateTime(proc.startedAt)}',
                                style: AppTextStyles.labelSmall.copyWith(color: AppColors.textPrimary),
                              ),
                              Text(
                                'Completed: ${FactoryDateUtils.formatFactoryDateTime(completedAt)}',
                                style: AppTextStyles.labelSmall.copyWith(
                                  color: completedAt != null ? AppColors.success : AppColors.textSecondary,
                                  fontWeight: completedAt != null ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                              if (entry.duration != null)
                                Text(
                                  'Time Taken: ${FactoryDateUtils.formatDuration(entry.duration)}'
                                  '${entry.efficiencyPercent != null ? ' (${entry.efficiencyPercent!.toStringAsFixed(0)}% eff)' : ''}',
                                  style: AppTextStyles.labelSmall.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 24),
              ],
            ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final Color color;

  const _KpiTile({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTextStyles.titleMedium.copyWith(color: color, fontWeight: FontWeight.w800),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary, fontSize: 10.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: AppTextStyles.labelSmall.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 10.5,
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final String message;

  const _EmptyCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
      ),
    );
  }
}
