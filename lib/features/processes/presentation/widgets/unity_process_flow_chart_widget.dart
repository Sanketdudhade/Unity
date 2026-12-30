import 'package:flutter/material.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/core/constants/app_constants.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/features/processes/data/models/process_step_model.dart';
import 'package:unity/features/processes/data/models/process_template_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';

/// Interactive, high-fidelity visual rendering of the official:
/// UNITY ENGINEERS - PROCESS FLOW CHART PLAN (Cutting, Non-Cutting, or 17 Stages)
class UnityProcessFlowChartWidget extends StatelessWidget {
  /// Optional list of live order stages to display live execution status
  final List<OrderProcessModel>? liveOrderStages;

  /// Optional production type ('CUTTING' or 'NON-CUTTING') to select workflow
  final String? productionType;

  /// Optional custom stages to override defaults
  final List<ProcessStepModel>? customStages;

  /// Optional callback when a stage node is tapped
  final void Function(int sequence, String name)? onStageTap;

  /// Optional callback when assign employee is triggered for a stage
  final void Function(int sequence, String name, OrderProcessModel? liveStage)? onAssignEmployee;

  /// Optional callback to open mass stage assignment dialog
  final VoidCallback? onAssignAllStages;

  /// Whether current user is admin / can assign employees
  final bool canAssign;

  /// Whether to display the full company header
  final bool showHeader;
  final String? companyAddress;

  const UnityProcessFlowChartWidget({
    super.key,
    this.liveOrderStages,
    this.productionType,
    this.customStages,
    this.onStageTap,
    this.onAssignEmployee,
    this.onAssignAllStages,
    this.canAssign = false,
    this.companyAddress,
    this.showHeader = true,
  });

  @override
  Widget build(BuildContext context) {
    final List<ProcessStepModel> stages;
    final pType = productionType;
    if (customStages != null && customStages!.isNotEmpty) {
      stages = customStages!;
    } else if (pType != null && pType.isNotEmpty) {
      stages = ProductionWorkflows.getStages(pType);
    } else if (liveOrderStages != null && liveOrderStages!.isNotEmpty) {
      stages = liveOrderStages!.map((p) => ProcessStepModel(
        id: p.templateStepId.isNotEmpty ? p.templateStepId : 'step_${p.sequence}',
        sequence: p.sequence,
        name: p.name,
        defaultDurationHours: 4,
        dependsOnStepSequence: p.dependsOnStepSequence,
      )).toList()..sort((a, b) => a.sequence.compareTo(b.sequence));
    } else {
      stages = ProcessTemplateModel.default17Stages();
    }

    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF152235) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF304155) : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showHeader) ...[
            _buildCompanyHeader(productionType: productionType, stageCount: stages.length),
            const SizedBox(height: 20),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 16),
          ],
          _buildStatusLegend(context, stages),
          const SizedBox(height: 20),
          if (isDesktop)
            _buildDesktopSerpentineFlow(context, stages)
          else
            _buildMobileAdaptiveFlow(context, stages),
        ],
      ),
    );
  }

  Widget _buildStatusLegend(BuildContext context, List<ProcessStepModel> stages) {
    int doneCount = 0;
    int workingCount = 0;
    int pendingCount = 0;
    int overdueCount = 0;
    int blockedCount = 0;

    if (liveOrderStages != null) {
      for (final s in liveOrderStages!) {
        final status = s.status.toUpperCase();
        if (s.showBlockerIndicator) {
          blockedCount++;
        }
        if (s.isOverdue()) {
          overdueCount++;
        } else if (status == 'COMPLETED') {
          doneCount++;
        } else if (status == 'IN_PROGRESS' ||
            status == 'PENDING_APPROVAL' ||
            status == 'REWORK_REQUIRED') {
          workingCount++;
        } else if (status != 'BLOCKED') {
          pendingCount++;
        }
      }
    } else {
      pendingCount = stages.length;
    }

    final legendWrap = Wrap(
      spacing: 20,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _buildLegendItem(
          context: context,
          color: const Color(0xFF64748B),
          label: 'Pending',
          count: liveOrderStages != null ? pendingCount : null,
          icon: Icons.radio_button_unchecked_rounded,
        ),
        _buildLegendItem(
          context: context,
          color: const Color(0xFFD97706),
          label: 'Working',
          count: liveOrderStages != null ? workingCount : null,
          icon: Icons.sync_rounded,
        ),
        _buildLegendItem(
          context: context,
          color: const Color(0xFF16A34A),
          label: 'Done',
          count: liveOrderStages != null ? doneCount : null,
          icon: Icons.check_circle_rounded,
        ),
        _buildLegendItem(
          context: context,
          color: const Color(0xFFDC2626),
          label: 'Overdue',
          count: liveOrderStages != null ? overdueCount : null,
          icon: Icons.warning_amber_rounded,
        ),
        if (blockedCount > 0)
          _buildLegendItem(
            context: context,
            color: const Color(0xFF991B1B),
            label: 'Blocked',
            count: blockedCount,
            icon: Icons.block_rounded,
          ),
      ],
    );

    final isNarrow = MediaQuery.sizeOf(context).width < 500;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0E1728) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF304155) : AppColors.border,
        ),
      ),
      child: canAssign && onAssignAllStages != null
          ? (isNarrow
              ? Column(
                  children: [
                    legendWrap,
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.assignment_ind_outlined, size: 14),
                      label: const Text('Assign Stages'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: onAssignAllStages,
                    ),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: legendWrap)),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.assignment_ind_outlined, size: 14),
                      label: const Text('Assign Stages'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: onAssignAllStages,
                    ),
                  ],
                ))
          : Center(child: legendWrap),
    );
  }

  Widget _buildLegendItem({
    required BuildContext context,
    required Color color,
    required String label,
    int? count,
    required IconData icon,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.35),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCompanyHeader({String? productionType, int stageCount = 0}) {
    final String titleText;
    if (productionType != null && productionType.isNotEmpty) {
      titleText = 'PROCESS FLOW CHART PLAN: ${ProductionWorkflows.getLabel(productionType).toUpperCase()} ($stageCount STAGES):-';
    } else if (stageCount > 0 && stageCount != 17) {
      titleText = 'PROCESS FLOW CHART PLAN ($stageCount STAGES):-';
    } else {
      titleText = 'PROCESS FLOW CHART PLAN:-';
    }

    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1565C0),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.precision_manufacturing_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'UNITY ENGINEERS',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.5,
                  color: Color(0xFF0D47A1),
                  fontFamily: 'serif',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F4F8),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            companyAddress ?? AppConstants.companyAddress,
            textAlign: TextAlign.center,
            softWrap: true,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A237E),
              letterSpacing: 0.6,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: Container(
                height: 2,
                color: const Color(0xFFD32F2F),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  titleText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFD32F2F),
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 2,
                color: const Color(0xFFD32F2F),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Builds a responsive serpentine flow matching the company's chart layout
  Widget _buildDesktopSerpentineFlow(
    BuildContext context,
    List<ProcessStepModel> stages,
  ) {
    if (stages.isEmpty) return const SizedBox.shrink();

    // Determine target items per row (5 for <=15 stages, 6 for 16+ stages)
    final int itemsPerRow;
    if (stages.length <= 8) {
      itemsPerRow = 4;
    } else if (stages.length <= 15) {
      itemsPerRow = 5;
    } else {
      itemsPerRow = 6;
    }

    final List<List<ProcessStepModel>> rows = [];
    for (int i = 0; i < stages.length; i += itemsPerRow) {
      final end = (i + itemsPerRow < stages.length) ? i + itemsPerRow : stages.length;
      rows.add(stages.sublist(i, end));
    }

    final children = <Widget>[];
    for (int r = 0; r < rows.length; r++) {
      final isEven = r % 2 == 0; // Row 0 (L->R), Row 1 (R->L), Row 2 (L->R)...
      final rowSteps = rows[r];
      final fillSlots = itemsPerRow - rowSteps.length;

      children.add(_buildRow(
        rowSteps,
        isReversed: !isEven,
        fillEmptySlots: fillSlots > 0 ? fillSlots : 0,
      ));

      if (r < rows.length - 1) {
        children.add(_buildVerticalConnector(context, alignRight: isEven));
      }
    }

    return Column(children: children);
  }

  Widget _buildRow(
    List<ProcessStepModel> steps, {
    required bool isReversed,
    int fillEmptySlots = 0,
  }) {
    final displaySteps = isReversed ? steps.reversed.toList() : steps;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (isReversed) ...[
          for (int i = 0; i < fillEmptySlots; i++) ...[
            const Spacer(),
            const SizedBox(width: 28),
          ],
        ],
        for (int i = 0; i < displaySteps.length; i++) ...[
          Expanded(
            child: _buildStageNode(displaySteps[i]),
          ),
          if (i < displaySteps.length - 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Icon(
                isReversed ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
                size: 20,
                color: const Color(0xFF78909C),
              ),
            ),
        ],
        if (!isReversed) ...[
          for (int i = 0; i < fillEmptySlots; i++) ...[
            const SizedBox(width: 28),
            const Spacer(),
          ],
        ],
      ],
    );
  }

  Widget _buildVerticalConnector(
    BuildContext context, {
    required bool alignRight,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 24.0),
      child: Align(
        alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE0E0E0),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.arrow_downward_rounded,
            size: 22,
            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF455A64),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileAdaptiveFlow(
    BuildContext context,
    List<ProcessStepModel> stages,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Row(
          children: [
            for (int i = 0; i < stages.length; i++) ...[
              SizedBox(
                width: 150,
                child: _buildStageNode(stages[i]),
              ),
              if (i < stages.length - 1)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6.0),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: Color(0xFF78909C),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStageNode(ProcessStepModel step) {
    final liveStage = liveOrderStages?.firstWhere(
      (s) => s.sequence == step.sequence,
      orElse: () => OrderProcessModel(
        id: '',
        templateStepId: step.id,
        name: step.name,
        sequence: step.sequence,
        targetQty: 0,
      ),
    );

    final isLive = liveOrderStages != null;
    final status = (liveStage?.status ?? 'NOT_STARTED').toUpperCase();
    final isOverdue = isLive && (liveStage?.isOverdue() ?? false);
    final isBlockedStatus = isLive && status == 'BLOCKED';
    final hasBlockerSymbol = isLive && (liveStage?.showBlockerIndicator ?? false);
    final isPendingApproval = isLive && status == 'PENDING_APPROVAL';
    final isDone = isLive && status == 'COMPLETED';
    final isWorking = isLive &&
        (status == 'IN_PROGRESS' ||
            isPendingApproval ||
            status == 'REWORK_REQUIRED');

    // 4 colors for the flow:
    // 1. Overdue -> Red (when allotted end date missed)
    // 2. Pending -> Slate Grey
    // 3. Working -> Amber / Safety Orange
    // 4. Done    -> Emerald Green
    final List<Color> gradientColors;
    final Color borderColor;
    final double borderWidth;
    final Color shadowColor;
    final IconData statusIcon;
    final String statusLabel;

    if (isOverdue) {
      gradientColors = const [Color(0xFFB91C1C), Color(0xFFEF4444)]; // Overdue (Red)
      borderColor = const Color(0xFFFCA5A5);
      borderWidth = 2.0;
      shadowColor = const Color(0xFFDC2626).withValues(alpha: 0.45);
      statusIcon = Icons.warning_amber_rounded;
      statusLabel = (isDone || status == 'PENDING_APPROVAL') ? 'Late' : 'Overdue';
    } else if (isBlockedStatus) {
      gradientColors = const [Color(0xFF991B1B), Color(0xFFDC2626)]; // Blocked (Crimson Red)
      borderColor = const Color(0xFFFCA5A5);
      borderWidth = 2.0;
      shadowColor = const Color(0xFFDC2626).withValues(alpha: 0.45);
      statusIcon = Icons.block_rounded;
      statusLabel = 'Blocked';
    } else if (isDone) {
      gradientColors = const [Color(0xFF15803D), Color(0xFF22C55E)]; // Done (Green)
      borderColor = const Color(0xFF86EFAC).withValues(alpha: 0.6);
      borderWidth = 1.0;
      shadowColor = const Color(0xFF15803D).withValues(alpha: 0.35);
      statusIcon = Icons.check_circle_rounded;
      statusLabel = 'Done';
    } else if (isPendingApproval) {
      gradientColors = const [Color(0xFFD97706), Color(0xFFF59E0B)]; // Working / Pending Approval
      borderColor = const Color(0xFFFDE68A);
      borderWidth = 2.0;
      shadowColor = const Color(0xFFD97706).withValues(alpha: 0.45);
      statusIcon = Icons.notifications_active_rounded;
      statusLabel = 'Approval Pending';
    } else if (isWorking) {
      gradientColors = const [Color(0xFFD97706), Color(0xFFF59E0B)]; // Working (Amber / Orange)
      borderColor = const Color(0xFFFDE68A);
      borderWidth = 2.0;
      shadowColor = const Color(0xFFD97706).withValues(alpha: 0.45);
      statusIcon = Icons.sync_rounded;
      statusLabel = 'Working';
    } else {
      gradientColors = const [Color(0xFF64748B), Color(0xFF475569)]; // Pending (Slate Grey)
      borderColor = const Color(0xFF94A3B8).withValues(alpha: 0.4);
      borderWidth = 1.0;
      shadowColor = const Color(0xFF334155).withValues(alpha: 0.25);
      statusIcon = Icons.radio_button_unchecked_rounded;
      statusLabel = 'Pending';
    }

    final assignedName = (liveStage != null && liveStage.hasAssignedOperator)
        ? liveStage.assignedOperatorsDisplay
        : 'Unassigned';

    final hasPlannedDates =
        liveStage?.plannedStartDate != null || liveStage?.plannedEndDate != null;

    final tooltipParts = <String>[
      'Step ${step.sequence}: ${step.name} ($statusLabel)',
      'Operator: $assignedName',
      if (hasPlannedDates)
        'Allotted: ${FactoryDateUtils.formatFactoryDate(liveStage!.plannedStartDate)} → ${FactoryDateUtils.formatFactoryDate(liveStage.plannedEndDate)}',
      if (liveStage?.startedAt != null)
        'Started: ${FactoryDateUtils.formatFactoryDateTime(liveStage!.startedAt)}',
      if (liveStage?.effectiveCompletedAt != null)
        'Completed: ${FactoryDateUtils.formatFactoryDateTime(liveStage!.effectiveCompletedAt)}',
      if (liveStage?.workDuration != null)
        'Duration: ${FactoryDateUtils.formatDuration(liveStage!.workDuration)}',
      if (hasBlockerSymbol)
        'Blocker reported${liveStage!.reworkReason.isNotEmpty ? ': ${liveStage.reworkReason}' : ''}',
    ];

    return Tooltip(
      message: tooltipParts.join(' • '),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (onAssignEmployee != null) {
              onAssignEmployee!(step.sequence, step.name, liveStage);
            } else {
              onStageTap?.call(step.sequence, step.name);
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 70),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: gradientColors,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: borderColor,
                    width: borderWidth,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor,
                      blurRadius: isWorking ? 8 : 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${step.sequence}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          statusIcon,
                          size: 13,
                          color: isWorking ? Colors.yellowAccent : Colors.white,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      step.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.1,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            (liveStage != null && liveStage.hasAssignedOperator)
                                ? (liveStage.resolvedAssignedUids.length > 1
                                    ? Icons.groups_rounded
                                    : Icons.person_rounded)
                                : Icons.person_outline_rounded,
                            size: 9,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              assignedName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.95),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (hasPlannedDates) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${FactoryDateUtils.formatFactoryDate(liveStage!.plannedStartDate)} → ${FactoryDateUtils.formatFactoryDate(liveStage.plannedEndDate)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasBlockerSymbol)
                Positioned(
                  top: -7,
                  left: isPendingApproval ? -4 : null,
                  right: isPendingApproval ? null : -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF991B1B),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.block_rounded, size: 10, color: Color(0xFFFEE2E2)),
                        SizedBox(width: 3),
                        Text(
                          'Blocker',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (isPendingApproval)
                Positioned(
                  top: -7,
                  right: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.notifications_active_rounded, size: 10, color: Color(0xFFFBBF24)),
                        SizedBox(width: 3),
                        Text(
                          'Approval',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
