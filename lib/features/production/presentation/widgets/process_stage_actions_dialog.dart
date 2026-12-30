import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/process_update_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/bom/presentation/widgets/bom_import_dialog.dart';
import 'package:unity/features/bom/presentation/widgets/product_bom_viewer_sheet.dart';
import 'package:unity/features/bom/presentation/widgets/stage_bom_inventory_dialog.dart';
import 'package:unity/features/production/presentation/widgets/stage_date_range_fields.dart';
import 'package:unity/features/production/presentation/widgets/multi_operator_selector.dart';
import 'package:unity/features/production/presentation/widgets/stage_sub_processes_dialog.dart';
import 'package:unity/features/production/presentation/widgets/bom_document_tracker.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_po_dialog.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';

/// Modal dialog providing interactive workflow actions and daily update logging for a manufacturing stage.
class ProcessStageActionsDialog extends ConsumerStatefulWidget {
  final ProductionOrder order;
  final OrderProcessModel process;
  final Map<int, String> allStageStatuses;

  const ProcessStageActionsDialog({
    super.key,
    required this.order,
    required this.process,
    required this.allStageStatuses,
  });

  static Future<void> show(
    BuildContext context, {
    required ProductionOrder order,
    required OrderProcessModel process,
    required Map<int, String> allStageStatuses,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => ProcessStageActionsDialog(
        order: order,
        process: process,
        allStageStatuses: allStageStatuses,
      ),
    );
  }

  @override
  ConsumerState<ProcessStageActionsDialog> createState() => _ProcessStageActionsDialogState();
}

class _ProcessStageActionsDialogState extends ConsumerState<ProcessStageActionsDialog> {
  bool _isSaving = false;
  bool _showLogOutputForm = false;
  bool _showBlockerForm = false;
  bool _markReworkDoneOnLog = true;

  String get _effectiveOrderId =>
      widget.process.orderId.isNotEmpty ? widget.process.orderId : widget.order.id;

  final TextEditingController _deltaQtyController = TextEditingController(text: '0');
  final TextEditingController _hoursSpentController = TextEditingController(text: '4.0');
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _blockerReasonController = TextEditingController();

  @override
  void dispose() {
    _deltaQtyController.dispose();
    _hoursSpentController.dispose();
    _notesController.dispose();
    _blockerReasonController.dispose();
    super.dispose();
  }

  Color _getStatusColor(String status) {
    switch (status.toUpperCase()) {
      case 'COMPLETED':
        return const Color(0xFF16A34A); // Done (Green)
      case 'IN_PROGRESS':
      case 'PENDING_APPROVAL':
        return const Color(0xFFD97706); // Working (Amber)
      case 'BLOCKED':
      case 'REWORK_REQUIRED':
        return AppColors.error;
      case 'ASSIGNED':
      case 'NOT_STARTED':
      default:
        return const Color(0xFF64748B); // Pending (Slate)
    }
  }

  void _showChangeOperatorDialog(
    BuildContext context,
    String orgId,
    List<AppUserModel> activeEmployees,
    OrderProcessModel currentProcess,
  ) {
    List<String> selectedUids = List<String>.from(currentProcess.resolvedAssignedUids);
    List<String> selectedNames = List<String>.from(currentProcess.resolvedAssignedNames);
    DateTime? selectedStartDate = currentProcess.plannedStartDate;
    DateTime? selectedEndDate = currentProcess.plannedEndDate;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dialogTheme = Theme.of(ctx);
          final isDarkDialog = dialogTheme.brightness == Brightness.dark;
          final dialogTextPrimary = dialogTheme.colorScheme.onSurface;
          final dialogTextSecondary =
              isDarkDialog ? const Color(0xFFA6B6CB) : AppColors.textSecondary;
          final resolved = resolveOperatorSelection(selectedUids, activeEmployees);
          selectedUids = resolved.uids;
          selectedNames = resolved.names;

          return AlertDialog(
          title: Text(
            'Assign Stage Operators',
            style: AppTextStyles.titleMedium.copyWith(color: dialogTextPrimary),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select one or more operators for Step ${currentProcess.sequence}: ${currentProcess.name}. All assigned operators can update stage status.',
                      style: AppTextStyles.bodySmall.copyWith(color: dialogTextSecondary),
                    ),
                    const SizedBox(height: 14),
                    MultiOperatorChecklist(
                      employees: activeEmployees,
                      selectedUids: selectedUids,
                      onChanged: (uids, names) {
                        setDialogState(() {
                          selectedUids = uids;
                          selectedNames = names;
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Allotted Stage Schedule (Optional)',
                      style: AppTextStyles.labelSmall.copyWith(
                        color: dialogTextSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    StageDateRangeFields(
                      startDate: selectedStartDate,
                      endDate: selectedEndDate,
                      onStartDateChanged: (d) => setDialogState(() => selectedStartDate = d),
                      onEndDateChanged: (d) => setDialogState(() => selectedEndDate = d),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await ref.read(productionRepositoryProvider).assignEmployeeToProcess(
                      orgId: orgId,
                      orderId: _effectiveOrderId,
                      processId: currentProcess.id,
                      employeeUids: selectedUids,
                      employeeNames: selectedNames,
                      plannedStartDate: selectedStartDate,
                      plannedEndDate: selectedEndDate,
                      updatePlannedDates: true,
                    );
                if (context.mounted) {
                  final displayNames = selectedNames.isNotEmpty ? selectedNames.join(', ') : 'Unassigned';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Stage operators & schedule updated for $displayNames!'),
                      backgroundColor: AppColors.secondary,
                    ),
                  );
                }
              },
              child: Text(
                selectedUids.isEmpty
                    ? 'Clear Assignment'
                    : (selectedUids.length == 1
                        ? 'Confirm'
                        : 'Assign ${selectedUids.length} Operators'),
              ),
            ),
          ],
        );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).user;
    final orgId = user?.organizationId ?? '';
    final isAdmin = user?.role.isAdmin ?? false;

    // Real-time sibling stage status lookup from Firestore so prerequisite checks never fail falsely
    final allProcessesAsync = ref.watch(orderProcessesStreamProvider(_effectiveOrderId));
    final Map<int, String> resolvedStatuses = Map.from(widget.allStageStatuses);
    if (allProcessesAsync.hasValue && allProcessesAsync.value != null) {
      for (final p in allProcessesAsync.value!) {
        resolvedStatuses[p.sequence] = p.status;
      }
    }

    final currentProcess = (allProcessesAsync.value ?? const <OrderProcessModel>[])
            .where((p) => p.id == widget.process.id)
            .firstOrNull ??
        widget.process;

    final isAssignedToMe = currentProcess.isAssignedTo(
      user?.uid ?? '',
      user?.fullName,
    );
    final canPerformActions =
        isAdmin || isAssignedToMe || !currentProcess.hasAssignedOperator;

    final isUnlocked = currentProcess.isUnlocked(resolvedStatuses);
    final statusColor = _getStatusColor(currentProcess.status);
    final updatesAsync = ref.watch(processUpdatesStreamProvider((
      orderId: _effectiveOrderId,
      processId: widget.process.id,
    )));
    final hasOpenRework = currentProcess.status == 'REWORK_REQUIRED' ||
        (updatesAsync.value?.any((u) => u.isReworkOpen) ?? false);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : AppColors.textSecondary;
    final mutedCardBg = isDark
        ? colorScheme.surfaceContainerHighest
        : AppColors.surfaceVariant.withValues(alpha: 0.5);
    final formCardBg = isDark ? const Color(0xFF0E1728) : AppColors.surface;
    final borderColor = colorScheme.outline;
    final dangerColor = tokens.danger;
    final warningColor = tokens.warning;
    final successColor = tokens.success;
    final infoColor = tokens.info;
    final primaryActionBg = isDark ? const Color(0xFF0F766E) : AppColors.primary;

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: screenWidth < 600 ? 16 : 40,
        vertical: 24,
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      actionsPadding: const EdgeInsets.all(16),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Step ${widget.process.sequence}',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  currentProcess.status.replaceAll('_', ' '),
                  style: AppTextStyles.labelSmall.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Consumer(
                builder: (context, ref, _) {
                  final productsAsync = ref.watch(productsStreamProvider);
                  final products = productsAsync.value ?? [];
                  final target = widget.order.productName.trim().toLowerCase();
                  final baseTarget = ProductionOrder.baseProductName(widget.order.productName).toLowerCase();

                  final matchingProduct = products.firstWhere(
                    (p) {
                      final n = p.name.trim().toLowerCase();
                      final c = p.partCode.trim().toLowerCase();
                      return n == target || c == target || n == baseTarget || c == baseTarget;
                    },
                    orElse: () => ProductModel(
                      id: widget.order.productName.trim().replaceAll(RegExp(r'\s+'), '_'),
                      partCode: widget.order.productName.trim(),
                      name: widget.order.productName.trim(),
                      unit: widget.order.unit,
                    ),
                  );

                  final bomsAsync = ref.watch(productBomsStreamProvider(matchingProduct.id));
                  final boms = bomsAsync.value ?? [];
                  final hasBom = boms.isNotEmpty;

                  if (widget.process.sequence == 1) {
                    return OutlinedButton.icon(
                      icon: Icon(
                        hasBom ? Icons.table_view_rounded : Icons.upload_file_rounded,
                        size: 13,
                        color: hasBom ? Colors.blue : Colors.orange[800],
                      ),
                      label: Text(
                        hasBom ? 'View BOM' : 'Import BOM',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: hasBom ? Colors.blue : Colors.orange[800],
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(color: hasBom ? Colors.blue : Colors.orange),
                      ),
                      onPressed: () {
                        if (hasBom) {
                          showDialog(
                            context: context,
                            builder: (_) => ProductBomViewerSheet(
                              product: matchingProduct,
                              initialBomId: widget.order.bomId,
                            ),
                          );
                        } else {
                          showDialog(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => BomImportDialog(product: matchingProduct),
                          );
                        }
                      },
                    );
                  }

                  // Sequence > 1
                  if (!hasBom) {
                    return OutlinedButton.icon(
                      icon: Icon(Icons.upload_file_rounded, size: 13, color: Colors.orange[800]),
                      label: Text(
                        'Import BOM',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.orange[800]),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        visualDensity: VisualDensity.compact,
                        side: const BorderSide(color: Colors.orange),
                      ),
                      onPressed: () {
                        showDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => BomImportDialog(product: matchingProduct),
                        );
                      },
                    );
                  }

                  final activeBom = (widget.order.bomId != null && widget.order.bomId!.isNotEmpty)
                      ? boms.firstWhere(
                          (b) => b.id == widget.order.bomId,
                          orElse: () => boms.firstWhere((b) => b.isActive, orElse: () => boms.first),
                        )
                      : boms.firstWhere((b) => b.isActive, orElse: () => boms.first);
                  int allocatedCount = 0;
                  try {
                    allocatedCount = widget.process.selectedBomItemIds.length;
                  } catch (_) {
                    allocatedCount = 0;
                  }

                  return OutlinedButton.icon(
                    icon: Icon(
                      allocatedCount > 0 ? Icons.inventory_2_rounded : Icons.playlist_add_check_rounded,
                      size: 13,
                      color: allocatedCount > 0 ? Colors.green[800] : const Color(0xFF0F766E),
                    ),
                    label: Text(
                      allocatedCount > 0 ? 'Stage Inventory ($allocatedCount)' : 'Select Stage Inventory',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: allocatedCount > 0 ? Colors.green[800] : const Color(0xFF0F766E),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: allocatedCount > 0 ? Colors.green : const Color(0xFF0F766E)),
                    ),
                    onPressed: () {
                      StageBomInventoryDialog.show(
                        context,
                        product: matchingProduct,
                        bom: activeBom,
                        process: widget.process,
                        orderId: _effectiveOrderId,
                        orgId: orgId,
                      );
                    },
                  );
                },
              ),
              if (widget.process.sequence >= 4 && widget.process.sequence <= 11) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.account_tree_rounded, size: 13, color: Color(0xFF6366F1)),
                  label: Text(
                    widget.process.subProcesses.isEmpty
                        ? 'Sub-Processes'
                        : 'Sub-Processes (${widget.process.subProcesses.length})',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFF6366F1)),
                  ),
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) => StageSubProcessesDialog(
                        order: widget.order,
                        process: widget.process,
                      ),
                    );
                  },
                ),
              ],
              if (widget.process.sequence == 2 ||
                  widget.process.name.toUpperCase().contains('MATERIAL ORDER')) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.request_quote_rounded, size: 13, color: Color(0xFF0284C7)),
                  label: const Text(
                    'Material PO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFF0284C7)),
                  ),
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: widget.order,
                      process: widget.process,
                    );
                  },
                ),
              ],
              if (widget.process.sequence == 4 ||
                  widget.process.name.toUpperCase().contains('M&G') ||
                  widget.process.name.toUpperCase().contains('MILLING')) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.request_quote_rounded, size: 13, color: Color(0xFFEA580C)),
                  label: const Text(
                    'Jobwork PO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFEA580C)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFFEA580C)),
                  ),
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: widget.order,
                      process: widget.process,
                    );
                  },
                ),
              ],
              if (widget.process.name.toUpperCase().contains('VMC')) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long_rounded, size: 13, color: Color(0xFF0F766E)),
                  label: const Text(
                    'VMC Jobwork PO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFF0F766E)),
                  ),
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: widget.order,
                      process: widget.process,
                    );
                  },
                ),
              ],
              if (widget.process.name.toUpperCase().contains('W/C') ||
                  widget.process.name.toUpperCase().contains('WIRE CUT')) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long_rounded, size: 13, color: Color(0xFF7C3AED)),
                  label: const Text(
                    'W/C Jobwork PO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF7C3AED)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    side: const BorderSide(color: Color(0xFF7C3AED)),
                  ),
                  onPressed: () {
                    JobworkPoDialog.show(
                      context,
                      order: widget.order,
                      process: widget.process,
                    );
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            widget.process.name,
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.w800,
              color: textPrimary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            '${widget.order.orderNumber} • ${widget.order.productName}',
            style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: min(520.0, screenWidth - 32),
          maxHeight: min(600.0, screenHeight * 0.72),
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (currentProcess.isBomStage)
                BomDocumentTracker(orderId: _effectiveOrderId, stage: currentProcess),

              // Sequential Lock Status Banner
              if (!isUnlocked)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: dangerColor.withValues(alpha: isDark ? 0.14 : 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: dangerColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_rounded, color: dangerColor, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'STAGE LOCKED: Cannot advance until prerequisite Step(s) ${widget.process.dependsOnStepSequence.join(', ')} are completed and approved.',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: dangerColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Rework Reason Banner
              if (widget.process.status == 'REWORK_REQUIRED' &&
                  widget.process.reworkReason.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: warningColor.withValues(alpha: isDark ? 0.14 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: warningColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.assignment_return_rounded, color: warningColor, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SUPERVISOR REWORK REQUIRED',
                              style: AppTextStyles.labelSmall.copyWith(
                                color: warningColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.process.reworkReason,
                              style: AppTextStyles.bodySmall.copyWith(color: textPrimary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              // Metric Summary Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: mutedCardBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Batch Progress',
                            style: AppTextStyles.titleSmall.copyWith(color: textPrimary),
                          ),
                          Text(
                            '${widget.process.completedQty} / ${widget.process.targetQty} ${widget.order.unit}',
                            style: AppTextStyles.titleSmall.copyWith(
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: widget.process.targetQty > 0
                            ? (widget.process.completedQty / widget.process.targetQty).clamp(0.0, 1.0)
                            : 0.0,
                        minHeight: 8,
                        backgroundColor: isDark ? const Color(0xFF334155) : AppColors.borderSubtle,
                        valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Consumer(
                            builder: (context, ref, _) {
                              final employeesAsync = ref.watch(employeesStreamProvider);
                              final employees = employeesAsync.value ?? [];
                              final activeEmployees = employees.where((e) => e.isActive).toList();

                              if (!isAdmin) {
                                return Text(
                                  'Assigned: ${currentProcess.assignedOperatorsDisplay}',
                                  style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
                                );
                              }

                              return InkWell(
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _showChangeOperatorDialog(
                                  context,
                                  orgId,
                                  activeEmployees,
                                  currentProcess,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      currentProcess.resolvedAssignedUids.length > 1
                                          ? Icons.groups_rounded
                                          : Icons.person_pin_rounded,
                                      size: 14,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        '${currentProcess.resolvedAssignedUids.length > 1 ? "Operators" : "Operator"}: ${currentProcess.assignedOperatorsDisplay}',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(Icons.edit_outlined, size: 12, color: colorScheme.primary),
                                  ],
                                ),
                              );
                            },
                          ),
                          if (widget.process.dueAt != null)
                            Text(
                              'Due: ${FactoryDateUtils.formatFactoryDate(widget.process.dueAt!)}',
                              style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
                            ),
                        ],
                      ),
                    ),
                    if (widget.process.startedAt != null ||
                        widget.process.effectiveCompletedAt != null ||
                        widget.process.plannedStartDate != null ||
                        widget.process.plannedEndDate != null) ...[
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      _StageTimestampSummary(process: widget.process),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Station Actions Section
              Text(
                'Station Actions',
                style: AppTextStyles.titleSmall.copyWith(color: textPrimary),
              ),
              const SizedBox(height: 8),

              if (!canPerformActions) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: mutedCardBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline_rounded, color: textSecondary, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Station actions are reserved for the assigned operator (${currentProcess.assignedOperatorsDisplay}) or administrators.',
                          style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ] else ...[
                // Informational Status Banners for finished or waiting stages
                if (widget.process.isCompleted) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: successColor.withValues(alpha: isDark ? 0.14 : 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: successColor.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_rounded, color: successColor, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Stage Operations Completed',
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: successColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'All work and quality checks for this stage are signed off and verified.',
                                style: AppTextStyles.bodySmall.copyWith(color: textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (widget.process.status == 'PENDING_APPROVAL') ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: warningColor.withValues(alpha: isDark ? 0.14 : 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: warningColor.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.hourglass_top_rounded, color: warningColor, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Awaiting Supervisor Approval',
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: warningColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Stage has been submitted for review. Awaiting quality sign-off to unlock the next manufacturing stage.',
                                style: AppTextStyles.bodySmall.copyWith(color: textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // 1. Start Stage Button
                    if (currentProcess.isNotStarted || currentProcess.status == 'ASSIGNED') ...[
                      ElevatedButton.icon(
                        onPressed: (!isUnlocked || _isSaving)
                            ? null
                            : () => _handleTransitionStatus('IN_PROGRESS'),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Start Operation'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.info,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      if (isAdmin && isUnlocked)
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : () => _handleAdminApprove(orgId, user!),
                          icon: const Icon(Icons.verified_rounded, size: 18),
                          label: const Text('Direct Sign-off'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.success,
                          ),
                        ),
                    ],

                    // 2. Active Stage Buttons (IN_PROGRESS or REWORK_REQUIRED)
                    if (currentProcess.isInProgress || currentProcess.status == 'REWORK_REQUIRED') ...[
                      if (currentProcess.status == 'REWORK_REQUIRED' && user != null)
                        ElevatedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _handleReworkDone(orgId: orgId, user: user),
                          icon: const Icon(Icons.task_alt_rounded, size: 18),
                          label: const Text('Rework Done'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ElevatedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() {
                                  _showLogOutputForm = !_showLogOutputForm;
                                  _showBlockerForm = false;
                                }),
                        icon: const Icon(Icons.add_task_rounded, size: 18),
                        label: Text(_showLogOutputForm ? 'Hide Log Form' : 'Log Output (+Qty)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryActionBg,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() {
                                  _showBlockerForm = !_showBlockerForm;
                                  _showLogOutputForm = false;
                                }),
                        icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
                        label: Text(_showBlockerForm ? 'Hide Form' : 'Report Blocker'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: dangerColor,
                          side: BorderSide(color: dangerColor.withValues(alpha: 0.6)),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isSaving ? null : () => _handleSubmitForApproval(),
                        icon: const Icon(Icons.send_rounded, size: 16),
                        label: const Text('Submit Sign-off'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.secondary,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      if (isAdmin)
                        ElevatedButton.icon(
                          onPressed: _isSaving ? null : () => _handleAdminApprove(orgId, user!),
                          icon: const Icon(Icons.verified_rounded, size: 18),
                          label: const Text('Direct Sign-off'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                          ),
                        ),
                    ],

                    // 3. Pending Approval Actions
                    if (currentProcess.status == 'PENDING_APPROVAL') ...[
                      ElevatedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() {
                                  _showLogOutputForm = !_showLogOutputForm;
                                  _showBlockerForm = false;
                                }),
                        icon: const Icon(Icons.add_comment_outlined, size: 18),
                        label: Text(_showLogOutputForm ? 'Hide Form' : 'Add Note / Remark'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryActionBg,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isSaving ? null : () => _handleTransitionStatus('IN_PROGRESS'),
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: const Text('Return to In Progress'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: textSecondary,
                        ),
                      ),
                      if (isAdmin) ...[
                        ElevatedButton.icon(
                          onPressed: _isSaving ? null : () => _handleAdminApprove(orgId, user!),
                          icon: const Icon(Icons.check_circle_rounded, size: 18),
                          label: const Text('Approve Stage'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : () => _showRejectDialog(orgId, user!),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: const Text('Request Rework'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                          ),
                        ),
                      ],
                    ],

                    // 4. Completed Stage Actions
                    if (currentProcess.isCompleted) ...[
                      ElevatedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() {
                                  _showLogOutputForm = !_showLogOutputForm;
                                  _showBlockerForm = false;
                                }),
                        icon: const Icon(Icons.note_add_outlined, size: 18),
                        label: Text(_showLogOutputForm ? 'Hide Form' : 'Log Output / Note'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryActionBg,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      if (isAdmin) ...[
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : _confirmReopenStage,
                          icon: const Icon(Icons.replay_rounded, size: 18),
                          label: const Text('Reopen Stage'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.warning,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : () => _showRejectDialog(orgId, user!),
                          icon: const Icon(Icons.assignment_return_outlined, size: 18),
                          label: const Text('Request Rework'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                          ),
                        ),
                      ],
                    ],

                    // 5. Resume from Blocked
                    if (currentProcess.status == 'BLOCKED')
                      ElevatedButton.icon(
                        onPressed: _isSaving ? null : () => _handleTransitionStatus('IN_PROGRESS'),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Clear Blocker & Resume'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          foregroundColor: Colors.white,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Inline Log Output Form
                if (_showLogOutputForm)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: formCardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colorScheme.primary.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.process.isCompleted
                              ? 'Log Audit Entry / Remarks'
                              : (isAdmin ? 'Log Daily Output' : 'Log Progress Notes'),
                          style: AppTextStyles.titleSmall.copyWith(color: textPrimary),
                        ),
                        const SizedBox(height: 10),
                        if (isAdmin) ...[
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final stackFields = constraints.maxWidth < 290;
                              final qtyField = TextFormField(
                                controller: _deltaQtyController,
                                keyboardType: TextInputType.number,
                                style: TextStyle(color: textPrimary),
                                decoration: InputDecoration(
                                  labelText: 'Produced Today *',
                                  suffixText: widget.order.unit,
                                  border: const OutlineInputBorder(),
                                ),
                              );
                              final hoursField = TextFormField(
                                controller: _hoursSpentController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: TextStyle(color: textPrimary),
                                decoration: const InputDecoration(
                                  labelText: 'Hours Spent',
                                  suffixText: 'hrs',
                                  border: OutlineInputBorder(),
                                ),
                              );
                              if (stackFields) {
                                return Column(
                                  children: [
                                    qtyField,
                                    const SizedBox(height: 10),
                                    hoursField,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: qtyField),
                                  const SizedBox(width: 10),
                                  Expanded(child: hoursField),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          style: TextStyle(color: textPrimary),
                          decoration: const InputDecoration(
                            labelText: 'Daily Progress Notes / Station Remarks',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        if (hasOpenRework) ...[
                          const SizedBox(height: 6),
                          CheckboxListTile(
                            value: _markReworkDoneOnLog,
                            onChanged: _isSaving
                                ? null
                                : (v) => setState(() => _markReworkDoneOnLog = v ?? true),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            dense: true,
                            title: Text(
                              'Mark Rework Done with this daily output log',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              TextButton(
                                onPressed: () => setState(() => _showLogOutputForm = false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                onPressed: _isSaving
                                    ? null
                                    : () => _saveDailyUpdate(
                                          markReworkDone: hasOpenRework && _markReworkDoneOnLog,
                                        ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primaryActionBg,
                                  foregroundColor: Colors.white,
                                ),
                                child: _isSaving
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : Text(
                                        currentProcess.isCompleted
                                            ? 'Save Audit Entry'
                                            : (isAdmin ? 'Save Output Entry' : 'Save Progress Notes'),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                // Inline Blocker Form
                if (_showBlockerForm)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: formCardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: dangerColor.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Report Station Blocker',
                          style: AppTextStyles.titleSmall.copyWith(color: dangerColor),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _blockerReasonController,
                          maxLines: 2,
                          style: TextStyle(color: textPrimary),
                          decoration: const InputDecoration(
                            labelText: 'Reason for hold/blocker *',
                            hintText: 'e.g. Tooling wear, raw material delay, power interruption',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              TextButton(
                                onPressed: () => setState(() => _showBlockerForm = false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                onPressed: _isSaving ? null : _saveBlockerUpdate,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.error,
                                  foregroundColor: Colors.white,
                                ),
                                child: _isSaving
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Text('Halt & Mark Blocked'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
              ],

              // Admin Sign-off & Quality Inspection Actions
              if (isAdmin) ...[
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  'Supervisor / Quality Sign-off',
                  style: AppTextStyles.titleSmall.copyWith(color: textPrimary),
                ),
                const SizedBox(height: 8),

                if (widget.process.isCompleted) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: successColor.withValues(alpha: isDark ? 0.14 : 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: successColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.verified_user_rounded, color: successColor, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Quality sign-off verified. Stage marked complete and approved.',
                            style: AppTextStyles.bodySmall.copyWith(color: successColor, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (widget.process.status == 'PENDING_APPROVAL') ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: warningColor.withValues(alpha: isDark ? 0.14 : 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: warningColor.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.rate_review_rounded, color: warningColor, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Stage submitted by operator. Awaiting your approval to unlock the next manufacturing stage.',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isSaving ? null : () => _handleAdminApprove(orgId, user!),
                          icon: const Icon(Icons.check_circle_rounded, size: 18),
                          label: const Text('Approve Stage'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : () => _showRejectDialog(orgId, user!),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: const Text('Request Rework'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: dangerColor,
                            side: BorderSide(color: dangerColor.withValues(alpha: 0.6)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Assign/Reassign Operators selector
                _EmployeeAssignRow(
                  orgId: orgId,
                  orderId: _effectiveOrderId,
                  processId: currentProcess.id,
                  assignedUids: currentProcess.resolvedAssignedUids,
                  assignedDisplay: currentProcess.assignedOperatorsDisplay,
                  isAdmin: isAdmin,
                ),
                const SizedBox(height: 16),
              ],

              // Daily Updates Audit Stream
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Stage Daily Logs & Audit Trail',
                style: AppTextStyles.titleSmall.copyWith(color: textPrimary),
              ),
              const SizedBox(height: 8),

              updatesAsync.when(
                loading: () => const LoadingWidget(message: 'Loading updates...'),
                error: (e, _) => Text(
                  'Error loading updates: $e',
                  style: AppTextStyles.bodySmall.copyWith(color: dangerColor),
                ),
                data: (updates) {
                  if (updates.isEmpty) {
                    return Container(
                      padding: const EdgeInsets.all(16),
                      alignment: Alignment.center,
                      child: Text(
                        'No daily updates logged for this stage yet.',
                        style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
                      ),
                    );
                  }

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < updates.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        () {
                          final u = updates[i];
                          final isOpenBlocker = u.isBlockerOpen;
                          final isResolved = u.isBlockerResolved;
                          final isSkipped = u.isBlockerSkipped;
                          final isReworkOpen = u.isReworkOpen;
                          final isReworkDone = u.isReworkDone;

                          final Color cardBg = (isOpenBlocker || isReworkOpen)
                              ? dangerColor.withValues(alpha: isDark ? 0.14 : 0.08)
                              : ((isResolved || isReworkDone)
                                  ? successColor.withValues(alpha: isDark ? 0.14 : 0.10)
                                  : mutedCardBg);
                          final Color cardBorder = (isOpenBlocker || isReworkOpen)
                              ? dangerColor.withValues(alpha: 0.4)
                              : ((isResolved || isReworkDone)
                                  ? successColor.withValues(alpha: 0.4)
                                  : borderColor);

                          return Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cardBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: double.infinity,
                                  child: Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isOpenBlocker
                                                ? Icons.warning_amber_rounded
                                                : (isReworkOpen
                                                    ? Icons.assignment_return_outlined
                                                    : (isSkipped
                                                        ? Icons.skip_next_rounded
                                                        : Icons.verified_rounded)),
                                            size: 16,
                                            color: (isOpenBlocker || isReworkOpen)
                                                ? dangerColor
                                                : (isSkipped
                                                    ? textSecondary
                                                    : ((isResolved || isReworkDone)
                                                        ? successColor
                                                        : infoColor)),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              u.actorName,
                                              style: AppTextStyles.labelSmall.copyWith(
                                                fontWeight: FontWeight.w700,
                                                color: textPrimary,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (u.isReworkNote) ...[
                                      if (isReworkDone)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppColors.successLight,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'REWORK DONE',
                                            style: AppTextStyles.labelSmall.copyWith(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.success,
                                            ),
                                          ),
                                        )
                                      else if (canPerformActions && user != null)
                                        OutlinedButton.icon(
                                          onPressed: _isSaving
                                              ? null
                                              : () => _handleReworkDone(
                                                    orgId: orgId,
                                                    user: user,
                                                    updateId: u.id,
                                                  ),
                                          icon: const Icon(Icons.task_alt_rounded, size: 13),
                                          label: const Text('Rework Done'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: const Color(0xFF0F766E),
                                            side: const BorderSide(color: Color(0xFF0F766E)),
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                          ),
                                        )
                                      else
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppColors.errorLight.withValues(alpha: 0.4),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'REWORK REQUIRED',
                                            style: AppTextStyles.labelSmall.copyWith(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.error,
                                            ),
                                          ),
                                        ),
                                    ] else if (u.hasBlocker) ...[
                                      if (isResolved || isSkipped)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isResolved
                                                ? AppColors.successLight
                                                : AppColors.textMuted.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            isResolved ? 'RESOLVED' : 'SKIPPED',
                                            style: AppTextStyles.labelSmall.copyWith(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: isResolved ? AppColors.success : AppColors.textSecondary,
                                            ),
                                          ),
                                        )
                                      else if (isAdmin && user != null)
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            OutlinedButton.icon(
                                              onPressed: _isSaving
                                                  ? null
                                                  : () => _handleBlockerDecision(u, 'RESOLVED', orgId, user),
                                              icon: const Icon(Icons.check_circle_outline_rounded, size: 13),
                                              label: const Text('Resolved'),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: AppColors.success,
                                                side: const BorderSide(color: AppColors.success),
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                            OutlinedButton.icon(
                                              onPressed: _isSaving
                                                  ? null
                                                  : () => _handleBlockerDecision(u, 'SKIPPED', orgId, user),
                                              icon: const Icon(Icons.skip_next_rounded, size: 13),
                                              label: const Text('Skipped'),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: AppColors.textSecondary,
                                                side: BorderSide(color: AppColors.textMuted.withValues(alpha: 0.6)),
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                          ],
                                        )
                                      else
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppColors.errorLight.withValues(alpha: 0.4),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'OPEN BLOCKER',
                                            style: AppTextStyles.labelSmall.copyWith(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.error,
                                            ),
                                          ),
                                        ),
                                    ] else if (u.deltaCompletedQty > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.successLight,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          '+${u.deltaCompletedQty} ${widget.order.unit}',
                                          style: AppTextStyles.labelSmall.copyWith(
                                            color: AppColors.success,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                ),
                                if (u.notes.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    u.notes,
                                    style: AppTextStyles.bodySmall.copyWith(color: textPrimary),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child: Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      if (u.hoursSpent != null && u.hoursSpent! > 0)
                                        Text(
                                          'Hours: ${u.hoursSpent} hrs',
                                          style: AppTextStyles.labelSmall.copyWith(color: textSecondary),
                                        ),
                                      if ((isResolved || isSkipped) &&
                                          (u.blockerResolvedByName ?? '').isNotEmpty)
                                        Text(
                                          '${isResolved ? "Resolved" : "Skipped"} by ${u.blockerResolvedByName}',
                                          style: AppTextStyles.labelSmall.copyWith(
                                            color: isResolved ? successColor : textSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (isReworkDone &&
                                          (u.reworkCompletedByName ?? '').isNotEmpty)
                                        Text(
                                          'Rework done by ${u.reworkCompletedByName}',
                                          style: AppTextStyles.labelSmall.copyWith(
                                            color: successColor,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (u.createdAt != null)
                                        Text(
                                          FactoryDateUtils.formatFactoryDate(u.createdAt!),
                                          style: AppTextStyles.labelSmall.copyWith(color: textSecondary),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }(),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Future<void> _handleTransitionStatus(String newStatus) async {
    final user = ref.read(authStateProvider).user;
    if (user == null) return;
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isSaving = true);
    try {
      await ref.read(productionRepositoryProvider).updateProcessStatus(
            orgId: user.organizationId,
            orderId: _effectiveOrderId,
            processId: widget.process.id,
            newStatus: newStatus,
            actorUid: user.uid,
            actorName: user.fullName,
          );
      if (mounted) {
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text('Stage status updated to $newStatus'),
            backgroundColor: AppColors.secondary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _saveDailyUpdate({bool markReworkDone = false}) async {
    final user = ref.read(authStateProvider).user;
    if (user == null) return;
    final messenger = ScaffoldMessenger.of(context);

    final isAdmin = user.role.isAdmin;
    final delta = isAdmin ? (int.tryParse(_deltaQtyController.text.trim()) ?? 0) : 0;
    final hours = isAdmin ? double.tryParse(_hoursSpentController.text.trim()) : null;
    final notes = _notesController.text.trim();

    if (!markReworkDone && delta <= 0 && notes.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAdmin
                ? 'Please specify units produced or progress notes.'
                : 'Please enter progress notes.',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      if (markReworkDone) {
        await ref.read(productionRepositoryProvider).markReworkDone(
              orgId: user.organizationId,
              orderId: _effectiveOrderId,
              processId: widget.process.id,
              workerUid: user.uid,
              workerName: user.fullName,
              deltaCompletedQty: delta,
              hoursSpent: hours,
              note: notes,
            );
      } else {
        final update = ProcessUpdateModel(
          id: '',
          actorUid: user.uid,
          actorName: user.fullName,
          deltaCompletedQty: delta,
          hoursSpent: hours,
          notes: notes,
        );

        await ref.read(productionRepositoryProvider).logProcessUpdate(
              orgId: user.organizationId,
              orderId: _effectiveOrderId,
              processId: widget.process.id,
              update: update,
            );
      }

      if (mounted) {
        setState(() {
          _isSaving = false;
          _showLogOutputForm = false;
          _deltaQtyController.text = '0';
          _notesController.clear();
        });
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              markReworkDone
                  ? (isAdmin
                      ? 'Marked Rework Done & logged daily output (+$delta ${widget.order.unit})!'
                      : 'Marked Rework Done & saved progress notes!')
                  : (isAdmin
                      ? 'Logged output: +$delta ${widget.order.unit}'
                      : 'Progress notes saved.'),
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Error logging update: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _saveBlockerUpdate() async {
    final user = ref.read(authStateProvider).user;
    if (user == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final reason = _blockerReasonController.text.trim();

    if (reason.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Blocker reason is required when halting station.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final update = ProcessUpdateModel(
        id: '',
        actorUid: user.uid,
        actorName: user.fullName,
        deltaCompletedQty: 0,
        blockerReason: reason,
        notes: 'Hold/Blocker: $reason',
      );

      await ref.read(productionRepositoryProvider).logProcessUpdate(
            orgId: user.organizationId,
            orderId: _effectiveOrderId,
            processId: widget.process.id,
            update: update,
            transitionStatus: 'BLOCKED',
          );

      if (mounted) {
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text('Stage marked BLOCKED: $reason'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Error marking blocker: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _handleBlockerDecision(
    ProcessUpdateModel update,
    String resolutionStatus,
    String orgId,
    AppUserModel user,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);
    try {
      await ref.read(productionRepositoryProvider).resolveOrSkipBlockerUpdate(
            orgId: orgId,
            orderId: _effectiveOrderId,
            processId: widget.process.id,
            updateId: update.id,
            resolutionStatus: resolutionStatus,
            adminUid: user.uid,
            adminName: user.fullName,
          );
      if (mounted) {
        setState(() => _isSaving = false);
        final isResolved = resolutionStatus.toUpperCase() == 'RESOLVED';
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isResolved ? 'Blocker marked Resolved.' : 'Blocker report Skipped.',
            ),
            backgroundColor: isResolved ? AppColors.success : AppColors.secondary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(content: Text('Failed to update blocker report: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _handleReworkDone({
    required String orgId,
    required AppUserModel user,
    String? updateId,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);
    try {
      await ref.read(productionRepositoryProvider).markReworkDone(
            orgId: orgId,
            orderId: _effectiveOrderId,
            processId: widget.process.id,
            updateId: updateId,
            workerUid: user.uid,
            workerName: user.fullName,
          );
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Rework marked done and logged in daily audit trail.'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(content: Text('Failed to mark rework done: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _handleSubmitForApproval() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Submit Stage for Sign-off'),
        content: Text(
          'Confirm submission for "${widget.process.name}". Supervisor will review and approve to unlock the next manufacturing stage.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.secondary),
            child: const Text('Submit for Review'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _handleTransitionStatus('PENDING_APPROVAL');
    }
  }

  Future<void> _confirmReopenStage() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reopen Stage'),
        content: Text(
          'Reopen Step ${widget.process.sequence}: "${widget.process.name}"?\n\nThis will reset the stage to IN_PROGRESS so further work, units, or remarks can be logged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            child: const Text('Reopen to In Progress'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _handleTransitionStatus('IN_PROGRESS');
    }
  }

  Future<void> _handleAdminApprove(String orgId, dynamic user) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);

    try {
      await ref.read(productionRepositoryProvider).approveProcessStage(
            orgId: orgId,
            orderId: _effectiveOrderId,
            processId: widget.process.id,
            adminUid: user.uid,
            adminName: user.fullName,
            approvalNotes: 'Quality inspection verified. Stage approved.',
          );

      if (mounted) {
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(
            content: Text('Step ${widget.process.sequence} (${widget.process.name}) approved & completed!'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Error approving stage: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _showRejectDialog(String orgId, dynamic user) async {
    final reasonController = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request Stage Rework'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter specific rework instructions or defects for the operator to correct:'),
            const SizedBox(height: 10),
            TextFormField(
              controller: reasonController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Defect / Rework Instructions *',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (reasonController.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Send for Rework'),
          ),
        ],
      ),
    );

    if (confirmed == true && reasonController.text.trim().isNotEmpty) {
      setState(() => _isSaving = true);
      try {
        await ref.read(productionRepositoryProvider).rejectProcessStageForRework(
              orgId: orgId,
              orderId: _effectiveOrderId,
              processId: widget.process.id,
              adminUid: user.uid,
              adminName: user.fullName,
              reworkReason: reasonController.text.trim(),
            );
        if (mounted) {
          Navigator.pop(context);
          messenger.showSnackBar(
            SnackBar(
              content: Text('Step ${widget.process.sequence} flagged for rework.'),
              backgroundColor: AppColors.warning,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }
}

class _EmployeeAssignRow extends ConsumerWidget {
  final String orgId;
  final String orderId;
  final String processId;
  final List<String> assignedUids;
  final String assignedDisplay;
  final bool isAdmin;

  const _EmployeeAssignRow({
    required this.orgId,
    required this.orderId,
    required this.processId,
    required this.assignedUids,
    required this.assignedDisplay,
    required this.isAdmin,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final employeesAsync = ref.watch(employeesStreamProvider);
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : AppColors.textSecondary;
    final cardBg = isDark ? theme.colorScheme.surfaceContainerHighest : const Color(0xFFF8FAFC);
    final borderColor = theme.colorScheme.outline;

    if (!isAdmin) {
      final hasAssigned = assignedUids.isNotEmpty ||
          (assignedDisplay.isNotEmpty && assignedDisplay != 'Unassigned');
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(
              assignedUids.length > 1 ? Icons.groups_outlined : Icons.badge_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              assignedUids.length > 1 ? 'Assigned Operators: ' : 'Assigned Operator: ',
              style: AppTextStyles.labelSmall.copyWith(color: textSecondary),
            ),
            Expanded(
              child: Text(
                hasAssigned ? assignedDisplay : 'Unassigned (Shop-Floor Team)',
                style: AppTextStyles.labelSmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: hasAssigned ? textPrimary : textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return employeesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (e, stack) => const SizedBox.shrink(),
      data: (employees) {
        final activeEmployees = employees.where((e) => e.isActive).toList();

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.person_add_alt_1_rounded, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Stage Operator Assignment (Admin Control)',
                      style: AppTextStyles.labelSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              MultiOperatorPickerField(
                employees: activeEmployees,
                selectedUids: assignedUids,
                fallbackDisplayName: assignedDisplay,
                labelText: 'Accountable Technicians / Operators',
                dialogTitle: 'Assign Stage Operators',
                isDense: true,
                onApply: (uids, names) async {
                  try {
                    await ref.read(productionRepositoryProvider).assignEmployeeToProcess(
                          orgId: orgId,
                          orderId: orderId,
                          processId: processId,
                          employeeUids: uids,
                          employeeNames: names,
                        );
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          uids.isNotEmpty
                              ? 'Assigned Stage to ${names.join(", ")}'
                              : 'Stage marked as Unassigned',
                        ),
                        backgroundColor: AppColors.secondary,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  } catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Failed to assign: $e'), backgroundColor: AppColors.error),
                    );
                    rethrow;
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StageTimestampSummary extends StatelessWidget {
  final OrderProcessModel process;

  const _StageTimestampSummary({required this.process});

  @override
  Widget build(BuildContext context) {
    final completed = process.effectiveCompletedAt;
    final duration = process.workDuration;
    final expectedHours = process.resolvedExpectedDurationHours;
    final isOverdue = process.isOverdue();
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : AppColors.textSecondary;
    final accentPrimary = theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (process.plannedStartDate != null || process.plannedEndDate != null) ...[
          Row(
            children: [
              Icon(
                isOverdue ? Icons.event_busy_rounded : Icons.date_range_rounded,
                size: 14,
                color: isOverdue ? tokens.danger : accentPrimary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Allotted: ${FactoryDateUtils.formatFactoryDate(process.plannedStartDate)} → ${FactoryDateUtils.formatFactoryDate(process.plannedEndDate)}'
                  '${isOverdue ? ' (OVERDUE)' : ''}',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: isOverdue ? tokens.danger : accentPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (process.startedAt != null)
          Row(
            children: [
              Icon(Icons.play_circle_outline_rounded, size: 14, color: tokens.info),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Started: ${FactoryDateUtils.formatFactoryDateTime(process.startedAt)}'
                  '${process.startedByName.isNotEmpty ? ' (${process.startedByName})' : ''}',
                  style: AppTextStyles.labelSmall.copyWith(color: textPrimary),
                ),
              ),
            ],
          ),
        if (completed != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 14, color: tokens.success),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Completed: ${FactoryDateUtils.formatFactoryDateTime(completed)}'
                  '${process.completedByName.isNotEmpty ? ' (${process.completedByName})' : ''}',
                  style: AppTextStyles.labelSmall.copyWith(color: textPrimary),
                ),
              ),
            ],
          ),
        ],
        if (process.completedAt != null &&
            process.employeeCompletedAt != null &&
            process.completedAt != process.employeeCompletedAt) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.verified_outlined, size: 14, color: accentPrimary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Approved: ${FactoryDateUtils.formatFactoryDateTime(process.completedAt)}',
                  style: AppTextStyles.labelSmall.copyWith(color: textSecondary),
                ),
              ),
            ],
          ),
        ],
        if (duration != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.timer_outlined, size: 14, color: accentPrimary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Time Taken: ${FactoryDateUtils.formatDuration(duration)}'
                  '${expectedHours > 0 ? ' (Est: ${expectedHours}h)' : ''}',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: accentPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
