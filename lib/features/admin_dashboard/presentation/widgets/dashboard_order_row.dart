import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/utils/formatters.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';

import '../providers/admin_dashboard_provider.dart';
import 'status_chip.dart';

DateTime _factoryDay(DateTime instant) {
  final d = FactoryDateUtils.toKolkata(instant);
  return DateTime.utc(d.year, d.month, d.day);
}

bool _dueWithinSevenDays(DateTime? deadline, DateTime now) {
  if (deadline == null) return false;
  final days = _factoryDay(deadline).difference(_factoryDay(now)).inDays;
  return days >= 0 && days <= 7;
}

/// Compact expandable Work Orders row showing current stage, stage owner,
/// stage-based progress (falling back when `completedQuantity` is 0), due date,
/// and inline Assign / Open Flow actions.
class DashboardOrderRow extends StatefulWidget {
  final ProductionOrder order;
  final AdminOrderStageSummary? stages;
  final bool overdue;
  final DateTime? now;
  final VoidCallback assign;
  final VoidCallback open;

  const DashboardOrderRow({
    super.key,
    required this.order,
    required this.stages,
    required this.overdue,
    this.now,
    required this.assign,
    required this.open,
  });

  @override
  State<DashboardOrderRow> createState() => _DashboardOrderRowState();
}

class _DashboardOrderRowState extends State<DashboardOrderRow> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final stages = widget.stages;
    final colors = Theme.of(context).colorScheme;
    final secondary = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    final stage =
        stages?.displayStage ??
        (o.isOnHold
            ? 'On hold'
            : o.isScheduled
            ? 'Scheduled'
            : 'In production');
    final owner = stages?.displayOwner?.trim();
    // Tooling orders progress stage-by-stage while parent completedQuantity stays 0.
    // Fall back to stage completion ratio whenever completedQuantity is not logged yet.
    final useStageProgress =
        o.completedQuantity <= 0 && stages != null && stages.totalStages > 0;
    final progressValue = useStageProgress
        ? stages.stageProgress
        : o.progressPercentage;
    final due = o.dueDate;
    final now = widget.now ?? DateTime.now();
    final dueSoon = _dueWithinSevenDays(due, now);
    final urgent = o.priority.toLowerCase() == 'urgent';
    final deadline = due == null
        ? 'No due date'
        : DateFormat('d MMM').format(_factoryDay(due));

    final part = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          o.orderNumber,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        Text(
          o.productName,
          style: secondary,
          maxLines: expanded ? null : 2,
          overflow: expanded ? null : TextOverflow.ellipsis,
        ),
      ],
    );

    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stage,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          maxLines: expanded ? null : 2,
          overflow: expanded ? null : TextOverflow.ellipsis,
        ),
        if (owner != null && owner.isNotEmpty)
          Text(
            'Stage owner: $owner',
            style: secondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: progressValue,
                backgroundColor: colors.outline,
                minHeight: 5,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              FactoryFormatters.formatPercentage(progressValue),
              style: secondary,
            ),
          ],
        ),
        if (useStageProgress)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${stages.completedStages}/${stages.totalStages} stages done',
              style: secondary.copyWith(fontSize: 11),
            ),
          ),
      ],
    );

    final date = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          deadline,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        if (widget.overdue || urgent)
          Text(
            [if (widget.overdue) 'Overdue', if (urgent) 'Urgent'].join(' · '),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.adminTokens.danger,
            ),
          )
        else if (due != null)
          Text(
            _factoryDay(due) == _factoryDay(now)
                ? 'Today'
                : dueSoon
                ? 'Due within 7 days'
                : 'Due date',
            style: secondary,
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: colors.outline),
        Semantics(
          expanded: expanded,
          child: InkWell(
            onTap: () => setState(() => expanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact =
                      box.maxWidth <
                      410 * MediaQuery.textScalerOf(context).scale(1);
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(flex: 5, child: part),
                          if (!compact) ...[
                            const SizedBox(width: 14),
                            Expanded(flex: 4, child: progress),
                          ],
                          const SizedBox(width: 14),
                          Expanded(flex: 3, child: date),
                          Icon(
                            expanded ? Icons.expand_less : Icons.expand_more,
                            color: colors.onSurfaceVariant,
                            size: 20,
                          ),
                        ],
                      ),
                      if (compact) ...[const SizedBox(height: 8), progress],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          alignment: Alignment.topCenter,
          child: !expanded
              ? const SizedBox(width: double.infinity)
              : Container(
                  width: double.infinity,
                  color: context.adminTokens.canvasBackground,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusChip.fromStatus(o.status),
                          Text(
                            '${NumberFormat.decimalPattern().format(o.completedQuantity)} / ${NumberFormat.decimalPattern().format(o.targetQuantity)} ${o.unit}',
                            style: secondary,
                          ),
                          if (o.customerName.isNotEmpty)
                            Text(o.customerName, style: secondary),
                          if (due != null)
                            Text(
                              'Due ${DateFormat.yMMMd().format(_factoryDay(due))}',
                              style: secondary,
                            ),
                        ],
                      ),
                      if (stages != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            [
                              '${stages.completedStages}/${stages.totalStages} stages done',
                              if (stages.inProgressStages > 0)
                                '${stages.inProgressStages} running',
                              if (stages.pendingApprovalStages > 0)
                                '${stages.pendingApprovalStages} awaiting approval',
                              if (stages.blockedOrReworkStages > 0)
                                '${stages.blockedOrReworkStages} blocked or in rework',
                            ].join(' · '),
                            style: secondary,
                          ),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.person_add_alt_1_rounded,
                              size: 16,
                            ),
                            label: const Text('Assign'),
                            onPressed: widget.assign,
                          ),
                          TextButton.icon(
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                            ),
                            label: const Text('Open Flow'),
                            onPressed: widget.open,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
