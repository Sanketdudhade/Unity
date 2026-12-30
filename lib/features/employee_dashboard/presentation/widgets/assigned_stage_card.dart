import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/errors/error_handler.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/bom_document_tracker.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/production/presentation/widgets/stage_sub_processes_dialog.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_po_dialog.dart';
import 'package:unity/features/tasks/presentation/widgets/update_task_status_dialog.dart';

/// Modern Enterprise card representing an assigned manufacturing process stage.
/// Conforms to Section 5D & 5E: Clear representation of steps, progress, rework, and one-touch actions.
class AssignedStageCard extends ConsumerWidget {
  final OrderProcessModel stage;
  final ProductionOrder? order;

  const AssignedStageCard({
    super.key,
    required this.stage,
    this.order,
  });

  Color _getStatusColor(BuildContext context, String status) {
    final tokens = context.adminTokens;
    switch (status.toUpperCase()) {
      case 'COMPLETED':
        return tokens.success;
      case 'IN_PROGRESS':
        return tokens.info;
      case 'PENDING_APPROVAL':
        return tokens.warning;
      case 'ASSIGNED':
        return const Color(0xFF0F766E);
      case 'BLOCKED':
      case 'REWORK_REQUIRED':
        return tokens.danger;
      case 'NOT_STARTED':
      default:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final user = ref.watch(authStateProvider).user;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final statusColor = _getStatusColor(context, stage.status);

    final isRework = stage.status == 'REWORK_REQUIRED';
    final isOverdue = stage.isOverdue();
    final isInProgress = stage.isInProgress;
    final effectiveStatusColor = isOverdue ? tokens.danger : statusColor;

    final cardBorder = (isRework || isOverdue)
        ? tokens.danger
        : (isInProgress
            ? statusColor.withValues(alpha: 0.6)
            : (isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0)));

    final targetOrder = order ??
        ProductionOrder(
          id: stage.orderId,
          orderNumber: stage.orderId.isNotEmpty ? stage.orderId : 'WO-ACTIVE',
          productName: 'Production Batch',
          targetQuantity: stage.targetQty.toDouble(),
          completedQuantity: stage.completedQty.toDouble(),
          unit: 'PCS',
          status: 'in_production',
          priority: 'normal',
          startDate: DateTime.now(),
        );

    final pct = stage.targetQty > 0
        ? (stage.completedQty / stage.targetQty).clamp(0.0, 1.0)
        : 0.0;

    final effectiveOrderId = stage.orderId.isNotEmpty ? stage.orderId : targetOrder.id;
    final siblingProcesses = effectiveOrderId.isNotEmpty
        ? (ref.watch(orderProcessesStreamProvider(effectiveOrderId)).value ?? const <OrderProcessModel>[])
        : const <OrderProcessModel>[];
    final stepStatusMap = {for (final p in siblingProcesses) p.sequence: p.status};
    final isUnlocked = siblingProcesses.isEmpty || stage.isUnlocked(stepStatusMap);
    final pendingPrereqs = siblingProcesses
        .where((p) => stage.dependsOnStepSequence.contains(p.sequence) && !p.isCompleted)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.all(isMobile ? 12 : 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cardBorder,
          width: (isInProgress || isRework || isOverdue) ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Step Sequence, Stage Title, and Status Badge
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Step ${stage.sequence}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        stage.name,
                        style: TextStyle(
                          fontSize: isMobile ? 14 : 15,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: effectiveStatusColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: effectiveStatusColor.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    isOverdue ? '${stage.status.replaceAll('_', ' ')} • OVERDUE' : stage.status.replaceAll('_', ' '),
                    style: TextStyle(
                      color: effectiveStatusColor,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // 2. Order Number, Workflow Type & Product Info
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 14, color: textSecondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '${targetOrder.orderNumber} • ${targetOrder.productName} • ${targetOrder.isCutting ? "CUTTING" : "NON-CUTTING"}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),

          if (stage.isBomStage && order != null)
            BomDocumentBadges(
              status: targetOrder.bomDocuments,
              padding: const EdgeInsets.only(top: 8),
            ),

          if (stage.resolvedAssignedUids.length > 1) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.groups_outlined, size: 14, color: textSecondary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Operators: ${stage.assignedOperatorsDisplay}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],

          if (stage.plannedStartDate != null || stage.plannedEndDate != null) ...[
            const SizedBox(height: 6),
            Text(
              'Allotted: ${FactoryDateUtils.formatFactoryDate(stage.plannedStartDate)} → ${FactoryDateUtils.formatFactoryDate(stage.plannedEndDate)}'
              '${isOverdue ? ' (Past Deadline)' : ''}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isOverdue ? tokens.danger : const Color(0xFF0F766E),
              ),
            ),
          ],

          if (stage.startedAt != null || stage.effectiveCompletedAt != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (stage.startedAt != null)
                  Text(
                    'Started: ${FactoryDateUtils.formatFactoryDateTime(stage.startedAt)}',
                    style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.w500),
                  ),
                if (stage.effectiveCompletedAt != null)
                  Text(
                    'Completed: ${FactoryDateUtils.formatFactoryDateTime(stage.effectiveCompletedAt)}',
                    style: TextStyle(fontSize: 11, color: tokens.success, fontWeight: FontWeight.w600),
                  ),
                if (stage.workDuration != null)
                  Text(
                    'Duration: ${FactoryDateUtils.formatDuration(stage.workDuration)}',
                    style: TextStyle(fontSize: 11, color: tokens.info, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          // 3. Output Progress: Completed vs Target
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Progress: ${stage.completedQty} / ${stage.targetQty} ${targetOrder.unit}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(pct * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 6,
              backgroundColor: isDark ? const Color(0xFF1E2B41) : const Color(0xFFF1F5F9),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),

          // 4. Rework Alert Banner
          if (isRework && stage.reworkReason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: tokens.danger.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: tokens.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Rework Required: ${stage.reworkReason}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 4a. Sequential Prerequisite Lock Banner
          if (!isUnlocked && (stage.isNotStarted || stage.isAssigned || stage.isBlocked)) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.warning.withValues(alpha: isDark ? 0.16 : 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: tokens.warning.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 15, color: tokens.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pendingPrereqs.isNotEmpty
                          ? 'Locked: Waiting for ${pendingPrereqs.map((p) => 'Step ${p.sequence} (${p.name})').join(', ')} approval'
                          : 'Locked: Waiting for prerequisite stage approval',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 4b. Allocated Sub-Processes (Steps 4 to 11)
          if (stage.subProcesses.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E2B41).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_tree_rounded, size: 15, color: Color(0xFF6366F1)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Allocated Sub-Processes (${stage.subProcesses.length})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                        ),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (_) => StageSubProcessesDialog(
                              order: targetOrder,
                              process: stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: targetOrder.id),
                            ),
                          );
                        },
                        child: const Text('View All', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...stage.subProcesses.map((sp) {
                    final isMySubProcess = user != null && sp.assignedEmployeeUid.trim() == user.uid.trim();

                    return Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF152235) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isMySubProcess
                              ? const Color(0xFF6366F1).withValues(alpha: 0.5)
                              : (isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      sp.title,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                    if (isMySubProcess)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: Colors.green.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text('You', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.green)),
                                      ),
                                  ],
                                ),
                                Text(
                                  'Assigned: ${sp.assignedEmployeeName} • Status: ${sp.status.replaceAll('_', ' ')}',
                                  style: TextStyle(fontSize: 10.5, color: textSecondary),
                                ),
                              ],
                            ),
                            if (isMySubProcess || (user?.role.isAdmin ?? false)) ...[
                              if (sp.isNotStarted || sp.status == 'ASSIGNED')
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0F766E),
                                    foregroundColor: Colors.white,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  ),
                                  icon: const Icon(Icons.play_arrow_rounded, size: 14),
                                  label: const Text('Start Working', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                  onPressed: () async {
                                    try {
                                      await ref.read(productionRepositoryProvider).updateSubProcessStatus(
                                            orgId: user?.organizationId ?? '',
                                            orderId: stage.orderId.isNotEmpty ? stage.orderId : targetOrder.id,
                                            processId: stage.id,
                                            subProcessId: sp.id,
                                            newStatus: 'IN_PROGRESS',
                                          );
                                      ref.invalidate(employeeAssignedProcessesStreamProvider);
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Cannot start sub-process: $e')),
                                        );
                                      }
                                    }
                                  },
                                )
                              else if (sp.isInProgress)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: tokens.success,
                                    foregroundColor: Colors.white,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  ),
                                  icon: const Icon(Icons.check_circle_outline_rounded, size: 14),
                                  label: const Text('Mark Done', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                  onPressed: () async {
                                    try {
                                      await ref.read(productionRepositoryProvider).updateSubProcessStatus(
                                            orgId: user?.organizationId ?? '',
                                            orderId: stage.orderId.isNotEmpty ? stage.orderId : targetOrder.id,
                                            processId: stage.id,
                                            subProcessId: sp.id,
                                            newStatus: 'COMPLETED',
                                          );
                                      ref.invalidate(employeeAssignedProcessesStreamProvider);
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Cannot complete sub-process: $e')),
                                        );
                                      }
                                    }
                                  },
                                )
                              else if (sp.isCompleted)
                                const Icon(Icons.check_circle_rounded, size: 18, color: Colors.green),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // 5. Action Buttons Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (stage.sequence >= 4 && stage.sequence <= 11)
                OutlinedButton.icon(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) => StageSubProcessesDialog(
                        order: targetOrder,
                        process: stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: targetOrder.id),
                      ),
                    );
                  },
                  icon: const Icon(Icons.account_tree_rounded, size: 14, color: Color(0xFF6366F1)),
                  label: Text(
                    stage.subProcesses.isEmpty
                        ? 'Sub-Processes'
                        : 'Sub-Processes (${stage.subProcesses.length})',
                    style: const TextStyle(color: Color(0xFF6366F1)),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF6366F1)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              if (stage.sequence == 4)
                OutlinedButton.icon(
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: targetOrder,
                      process: stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: targetOrder.id),
                    );
                  },
                  icon: const Icon(Icons.request_quote_rounded, size: 14, color: Color(0xFFEA580C)),
                  label: const Text('Jobwork PO', style: TextStyle(color: Color(0xFFEA580C))),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFEA580C)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              if (stage.name.toUpperCase().contains('VMC') || stage.sequence == 9)
                OutlinedButton.icon(
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: targetOrder,
                      process: stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: targetOrder.id),
                    );
                  },
                  icon: const Icon(Icons.receipt_long_rounded, size: 14, color: Color(0xFF0F766E)),
                  label: const Text('VMC PO', style: TextStyle(color: Color(0xFF0F766E))),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF0F766E)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              if (stage.isNotStarted || stage.status == 'ASSIGNED')
                ElevatedButton.icon(
                  onPressed: !isUnlocked
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await ref.read(productionRepositoryProvider).updateProcessStatus(
                              orgId: user?.organizationId ?? '',
                              orderId: effectiveOrderId,
                              processId: stage.id,
                              newStatus: 'IN_PROGRESS',
                              actorUid: user?.uid,
                              actorName: user?.fullName,
                            );
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Started work on Step ${stage.sequence}: ${stage.name}'),
                                backgroundColor: tokens.success,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          } catch (e) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(ErrorHandler.getUserMessage(e)),
                                backgroundColor: tokens.danger,
                              ),
                            );
                          }
                        },
                  icon: Icon(isUnlocked ? Icons.play_arrow_rounded : Icons.lock_outline_rounded, size: 16),
                  label: Text(isUnlocked ? 'Start Working' : 'Locked'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                )
              else if (stage.status == 'BLOCKED')
                ElevatedButton.icon(
                  onPressed: !isUnlocked
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await ref.read(productionRepositoryProvider).updateProcessStatus(
                              orgId: user?.organizationId ?? '',
                              orderId: effectiveOrderId,
                              processId: stage.id,
                              newStatus: 'IN_PROGRESS',
                              actorUid: user?.uid,
                              actorName: user?.fullName,
                            );
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Resumed work on Step ${stage.sequence}: ${stage.name}'),
                                backgroundColor: tokens.success,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          } catch (e) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(ErrorHandler.getUserMessage(e)),
                                backgroundColor: tokens.danger,
                              ),
                            );
                          }
                        },
                  icon: Icon(isUnlocked ? Icons.play_arrow_rounded : Icons.lock_outline_rounded, size: 16),
                  label: Text(isUnlocked ? 'Resume Working' : 'Locked'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.success,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                )
              else if (isInProgress)
                OutlinedButton.icon(
                  onPressed: () => UpdateTaskStatusDialog.show(context, stage: stage),
                  icon: const Icon(Icons.edit_note_rounded, size: 16),
                  label: const Text('Update Status'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
                    side: BorderSide(color: isDark ? const Color(0xFF304155) : const Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),

              ElevatedButton.icon(
                onPressed: () {
                  ProcessStageActionsDialog.show(
                    context,
                    order: targetOrder,
                    process: stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: targetOrder.id),
                    allStageStatuses: stepStatusMap.isNotEmpty ? stepStatusMap : {stage.sequence: stage.status},
                  );
                },
                icon: const Icon(Icons.touch_app_rounded, size: 16),
                label: const Text('Stage Actions & Output (+Units)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF1E2B41) : const Color(0xFF142238),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
