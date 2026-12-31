import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';

/// Opens a dialog to launch a new Modification batch cloned from a completed [parentOrder],
/// keeping the same process type and parent details with `- Mod N` naming.
Future<ProductionOrder?> showAddModificationDialog(
  BuildContext context, {
  required ProductionOrder parentOrder,
  required String orgId,
}) {
  return showDialog<ProductionOrder>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AddModificationDialog(
      parentOrder: parentOrder,
      orgId: orgId,
    ),
  );
}

class _AddModificationDialog extends ConsumerStatefulWidget {
  final ProductionOrder parentOrder;
  final String orgId;

  const _AddModificationDialog({
    required this.parentOrder,
    required this.orgId,
  });

  @override
  ConsumerState<_AddModificationDialog> createState() =>
      _AddModificationDialogState();
}

class _AddModificationDialogState
    extends ConsumerState<_AddModificationDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _orderNumCtrl;
  late TextEditingController _qtyCtrl;
  late TextEditingController _notesCtrl;

  late int _modNumber;
  late String _priority;
  late DateTime _dueDate;
  String? _selectedEmployeeUid;
  String? _selectedEmployeeName;
  ProductBomModel? _selectedBom;
  bool _initializedFromExisting = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existingOrders =
        ref.read(productionOrdersStreamProvider).value ?? const <ProductionOrder>[];
    final nextInfo = ProductionOrder.buildNextModificationName(
      widget.parentOrder.productName,
      existingOrders,
    );
    _modNumber = nextInfo.modNumber;
    _nameCtrl = TextEditingController(text: nextInfo.productName);
    _orderNumCtrl = TextEditingController(
      text: ProductionOrder.buildNextModificationOrderNumber(
        widget.parentOrder.orderNumber,
        _modNumber,
      ),
    );
    _qtyCtrl = TextEditingController(
      text: widget.parentOrder.targetQuantity.toStringAsFixed(0),
    );
    _notesCtrl = TextEditingController(text: widget.parentOrder.notes);
    _priority = widget.parentOrder.priority.toLowerCase();
    if (!['low', 'normal', 'high', 'urgent'].contains(_priority)) {
      _priority = 'normal';
    }
    final parentDue = widget.parentOrder.dueDate;
    _dueDate = (parentDue != null && parentDue.isAfter(DateTime.now()))
        ? parentDue
        : DateTime.now().add(const Duration(days: 7));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _orderNumCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final ordersAsync = ref.watch(productionOrdersStreamProvider);
    final products = ref.watch(productsStreamProvider).value ?? const <ProductModel>[];
    final activeEmployees = (ref.watch(employeesStreamProvider).value ?? const [])
        .where((e) => e.isActive)
        .toList();

    // Update suggested mod serial once if stream finishes after init
    if (!_initializedFromExisting && ordersAsync.hasValue) {
      _initializedFromExisting = true;
      final nextInfo = ProductionOrder.buildNextModificationName(
        widget.parentOrder.productName,
        ordersAsync.value!,
      );
      if (nextInfo.modNumber != _modNumber) {
        _modNumber = nextInfo.modNumber;
        _nameCtrl.text = nextInfo.productName;
        _orderNumCtrl.text = ProductionOrder.buildNextModificationOrderNumber(
          widget.parentOrder.orderNumber,
          _modNumber,
        );
      }
    }

    final baseLower = ProductionOrder.baseProductName(widget.parentOrder.productName)
        .toLowerCase();
    final matchingProduct = products.where((p) {
      return p.name.trim().toLowerCase() == baseLower ||
          p.partCode.trim().toLowerCase() == baseLower;
    }).firstOrNull;

    final boms = matchingProduct == null
        ? const <ProductBomModel>[]
        : (ref.watch(productBomsStreamProvider(matchingProduct.id)).value ??
            const <ProductBomModel>[]);

    if (boms.isNotEmpty &&
        (_selectedBom == null || !boms.any((b) => b.id == _selectedBom!.id))) {
      _selectedBom = widget.parentOrder.bomId != null
          ? boms.firstWhere(
              (b) => b.id == widget.parentOrder.bomId,
              orElse: () => boms.firstWhere((b) => b.isActive, orElse: () => boms.first),
            )
          : boms.firstWhere((b) => b.isActive, orElse: () => boms.first);
    }

    return AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tokens.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.build_circle_outlined, color: theme.colorScheme.primary, size: 20),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Add Production Modification',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: min(500.0, MediaQuery.sizeOf(context).width - 32),
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.colorScheme.outline),
                    ),
                    child: Text(
                      'Parent: ${widget.parentOrder.orderNumber} (${widget.parentOrder.productName})\n'
                      'Process Type: ${ProductionWorkflows.getLabel(widget.parentOrder.productionType)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Modification Production Name *',
                      prefixIcon: Icon(Icons.precision_manufacturing_outlined),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Name is required' : null,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _orderNumCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Work Order # *',
                            prefixIcon: Icon(Icons.tag_rounded),
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 130,
                        child: TextFormField(
                          controller: _qtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Target Qty (${widget.parentOrder.unit}) *',
                          ),
                          validator: (v) {
                            final n = double.tryParse((v ?? '').trim());
                            if (n == null || n <= 0) return 'Must be > 0';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  if (boms.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey('mod_bom_${_selectedBom?.id ?? "none"}'),
                      initialValue: _selectedBom?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'BOM Version (Original / Modified)',
                        prefixIcon: Icon(Icons.account_tree_outlined),
                      ),
                      items: boms
                          .map(
                            (b) => DropdownMenuItem<String>(
                              value: b.id,
                              child: Text(
                                'V${b.version} — ${b.revision}${b.isActive ? ' (Active)' : ''}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _isSaving
                          ? null
                          : (val) {
                              if (val == null) return;
                              setState(() {
                                _selectedBom = boms.firstWhere((b) => b.id == val);
                              });
                            },
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _priority,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Priority',
                            prefixIcon: Icon(Icons.flag_outlined),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'low', child: Text('Low')),
                            DropdownMenuItem(value: 'normal', child: Text('Normal')),
                            DropdownMenuItem(value: 'high', child: Text('High')),
                            DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                          ],
                          onChanged: _isSaving
                              ? null
                              : (v) => setState(() => _priority = v ?? 'normal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: _isSaving
                              ? null
                              : () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _dueDate,
                                    firstDate: DateTime.now()
                                        .subtract(const Duration(days: 1)),
                                    lastDate:
                                        DateTime.now().add(const Duration(days: 365)),
                                  );
                                  if (picked != null) {
                                    setState(() => _dueDate = picked);
                                  }
                                },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Target Due Date',
                              prefixIcon: Icon(Icons.calendar_today_outlined),
                            ),
                            child: Text(
                              '${_dueDate.day}/${_dueDate.month}/${_dueDate.year}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: _selectedEmployeeUid,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Default Stage 1 Operator (Optional)',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unassigned (Assign per stage later)'),
                      ),
                      ...activeEmployees.map(
                        (e) => DropdownMenuItem<String?>(
                          value: e.uid,
                          child: Text(
                            '${e.fullName} (${e.role.value})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: _isSaving
                        ? null
                        : (uid) {
                            setState(() {
                              _selectedEmployeeUid = uid;
                              _selectedEmployeeName = uid == null
                                  ? null
                                  : activeEmployees
                                      .firstWhere((e) => e.uid == uid)
                                      .fullName;
                            });
                          },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Modification Notes / Details',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          icon: _isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.rocket_launch_rounded, size: 16),
          label: Text(_isSaving ? 'Creating...' : 'Create Modification'),
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: _isSaving ? null : _submit,
        ),
      ],
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);

    final workflowSteps =
        ProductionWorkflows.getStages(widget.parentOrder.productionType);
    final newOrder = ProductionOrder(
      id: '',
      orderNumber: _orderNumCtrl.text.trim(),
      productName: _nameCtrl.text.trim(),
      targetQuantity: double.tryParse(_qtyCtrl.text.trim()) ??
          widget.parentOrder.targetQuantity,
      completedQuantity: 0,
      unit: widget.parentOrder.unit,
      status: 'scheduled',
      priority: _priority,
      productionType: widget.parentOrder.productionType,
      customerName: widget.parentOrder.customerName,
      notes: _notesCtrl.text.trim(),
      bomId: _selectedBom?.id ?? widget.parentOrder.bomId,
      bomVersion: _selectedBom?.version ?? widget.parentOrder.bomVersion,
      bomRevision: _selectedBom?.revision ?? widget.parentOrder.bomRevision,
      parentOrderId: widget.parentOrder.id,
      modificationNumber: _modNumber,
      startDate: DateTime.now(),
      dueDate: _dueDate,
      updatedAt: DateTime.now(),
    );

    try {
      final createdId = await ref
          .read(productionRepositoryProvider)
          .createOrderWithSnapshottedTemplate(
            orgId: widget.orgId,
            order: newOrder,
            templateSteps: workflowSteps,
            assignedEmployeeUid: _selectedEmployeeUid,
            assignedEmployeeName: _selectedEmployeeName,
          );
      final actor = ref.read(authStateProvider).user;
      if (actor != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: widget.orgId,
            actorUid: actor.uid,
            actorName: actor.fullName,
            action: 'WORK_ORDER_CREATED',
            entityType: 'PRODUCTION_ORDER',
            entityId: createdId,
            details: {
              'orderNumber': newOrder.orderNumber,
              'productName': newOrder.productName,
            },
          );
        } catch (_) {}
      }
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Created modification batch ${newOrder.productName} (${newOrder.orderNumber})!',
            ),
            backgroundColor: Colors.green[700],
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, newOrder.copyWith(id: createdId));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        messenger.showSnackBar(
          SnackBar(
            content: Text('Failed to create modification batch: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}
