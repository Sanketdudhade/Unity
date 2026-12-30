import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';

/// Searchable selector for fixed customers from `organizations/{orgId}/customers`,
/// with inline creation of new fixed customers without leaving the Product Master dialog.
class CustomerReferenceField extends ConsumerStatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  const CustomerReferenceField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  ConsumerState<CustomerReferenceField> createState() =>
      _CustomerReferenceFieldState();
}

class _CustomerReferenceFieldState
    extends ConsumerState<CustomerReferenceField> {
  String? _pendingSavedName;
  bool _isQuickSaving = false;
  String? _quickSaveError;

  List<String> _buildSortedUniqueNames(List<CustomerBillingModel> customers) {
    final byLower = <String, String>{};
    for (final c in customers) {
      final trimmed = c.customerName.trim();
      if (trimmed.isEmpty) continue;
      byLower.putIfAbsent(trimmed.toLowerCase(), () => trimmed);
    }
    final names = byLower.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  String? _findCanonicalMatch(String raw, List<String> names) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty) return null;
    for (final name in names) {
      if (name.toLowerCase() == lower) return name;
    }
    return null;
  }

  Future<void> _saveCustomer(String name) async {
    await ref
        .read(billingRepositoryProvider)
        .saveCustomer(CustomerBillingModel(id: '', customerName: name));
  }

  Future<void> _openPicker({
    required String currentValue,
    required bool isUnsavedLegacy,
  }) async {
    if (!widget.enabled || _isQuickSaving) return;
    final result = await showDialog<_CustomerPickerResult>(
      context: context,
      builder: (_) => _CustomerSearchPickerDialog(
        currentValue: currentValue,
        isUnsavedLegacy: isUnsavedLegacy,
        buildSortedUniqueNames: _buildSortedUniqueNames,
        findCanonicalMatch: _findCanonicalMatch,
        onSaveCustomer: _saveCustomer,
      ),
    );
    if (!mounted || result == null) return;
    if (result.wasAdded && result.value.isNotEmpty) {
      setState(() {
        _pendingSavedName = result.value;
        _quickSaveError = null;
      });
    }
    widget.onChanged(result.value);
  }

  Future<void> _openAddCustomerDialog(List<String> existingNames) async {
    if (!widget.enabled || _isQuickSaving) return;
    final added = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddFixedCustomerDialog(
        existingNames: existingNames,
        onSave: _saveCustomer,
      ),
    );
    if (!mounted || added == null || added.isEmpty) return;
    setState(() {
      _pendingSavedName = added;
      _quickSaveError = null;
    });
    widget.onChanged(added);
  }

  Future<void> _saveCurrentAsFixedCustomer(String name) async {
    if (!widget.enabled || _isQuickSaving) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    setState(() {
      _isQuickSaving = true;
      _quickSaveError = null;
    });
    try {
      await _saveCustomer(trimmed);
      if (!mounted) return;
      setState(() {
        _pendingSavedName = trimmed;
        _isQuickSaving = false;
      });
      widget.onChanged(trimmed);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _quickSaveError = 'Failed to save customer: $e';
        _isQuickSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final customersAsync = ref.watch(billingCustomersStreamProvider);
    final customers = customersAsync.asData?.value ?? const [];
    final customerNames = _buildSortedUniqueNames(customers);

    final trimmedValue = widget.value.trim();
    final matchedSaved = _findCanonicalMatch(trimmedValue, customerNames);
    final isPendingMatch = _pendingSavedName != null &&
        trimmedValue.toLowerCase() == _pendingSavedName!.toLowerCase();

    final effectiveValue =
        trimmedValue.isEmpty ? '' : (matchedSaved ?? trimmedValue);
    final isUnsavedLegacy = trimmedValue.isNotEmpty &&
        matchedSaved == null &&
        !isPendingMatch &&
        !customersAsync.isLoading &&
        !customersAsync.hasError;

    final isInteractive = widget.enabled && !_isQuickSaving;
    final displayText = effectiveValue.isEmpty
        ? 'Select or search customer'
        : (isUnsavedLegacy ? '$effectiveValue (existing)' : effectiveValue);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: InkWell(
                onTap: isInteractive
                    ? () => _openPicker(
                          currentValue: effectiveValue,
                          isUnsavedLegacy: isUnsavedLegacy,
                        )
                    : null,
                borderRadius: BorderRadius.circular(8),
                child: InputDecorator(
                  isEmpty: false,
                  decoration: InputDecoration(
                    labelText: 'Customer Reference',
                    enabled: isInteractive,
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (effectiveValue.isNotEmpty && isInteractive)
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            tooltip: 'Clear customer',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            onPressed: () => widget.onChanged(''),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 22,
                            color: isInteractive
                                ? theme.colorScheme.onSurfaceVariant
                                : theme.disabledColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  child: Text(
                    displayText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: effectiveValue.isEmpty
                          ? theme.colorScheme.onSurfaceVariant
                          : (isInteractive
                              ? theme.colorScheme.onSurface
                              : theme.disabledColor),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Add fixed customer',
              child: SizedBox(
                width: 48,
                height: 48,
                child: OutlinedButton(
                  onPressed: isInteractive
                      ? () => _openAddCustomerDialog(customerNames)
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: tokens.primarySoft,
                    foregroundColor: theme.colorScheme.primary,
                    side: BorderSide(
                      color: theme.colorScheme.primary.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Icon(Icons.person_add_alt_1_rounded, size: 20),
                ),
              ),
            ),
          ],
        ),
        if (_quickSaveError != null) ...[
          const SizedBox(height: 6),
          Text(
            _quickSaveError!,
            style: TextStyle(fontSize: 12, color: tokens.danger),
          ),
        ] else if (customersAsync.hasError) ...[
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                'Could not load saved customers.',
                style: TextStyle(fontSize: 12, color: tokens.danger),
              ),
              TextButton(
                onPressed: isInteractive
                    ? () => ref.invalidate(billingCustomersStreamProvider)
                    : null,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Retry', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ] else if (customersAsync.isLoading) ...[
          const SizedBox(height: 4),
          Text(
            'Loading saved customers...',
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ] else if (isUnsavedLegacy) ...[
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                'Not in fixed customer list.',
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton.icon(
                onPressed: isInteractive
                    ? () => _saveCurrentAsFixedCustomer(trimmedValue)
                    : null,
                icon: _isQuickSaving
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    : const Icon(Icons.bookmark_add_outlined, size: 14),
                label: Text(
                  'Save "$trimmedValue"',
                  style: const TextStyle(fontSize: 11),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ] else if (customerNames.isEmpty && trimmedValue.isEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'No fixed customers yet. Tap + to add one.',
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _CustomerPickerResult {
  final String value;
  final bool wasAdded;

  const _CustomerPickerResult({required this.value, this.wasAdded = false});
}

class _CustomerSearchPickerDialog extends ConsumerStatefulWidget {
  final String currentValue;
  final bool isUnsavedLegacy;
  final List<String> Function(List<CustomerBillingModel>)
      buildSortedUniqueNames;
  final String? Function(String, List<String>) findCanonicalMatch;
  final Future<void> Function(String name) onSaveCustomer;

  const _CustomerSearchPickerDialog({
    required this.currentValue,
    required this.isUnsavedLegacy,
    required this.buildSortedUniqueNames,
    required this.findCanonicalMatch,
    required this.onSaveCustomer,
  });

  @override
  ConsumerState<_CustomerSearchPickerDialog> createState() =>
      _CustomerSearchPickerDialogState();
}

class _CustomerSearchPickerDialogState
    extends ConsumerState<_CustomerSearchPickerDialog> {
  final _searchController = TextEditingController();
  bool _isSaving = false;
  String? _saveError;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _quickAdd(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _isSaving) return;

    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    try {
      await widget.onSaveCustomer(trimmed);
      if (mounted) {
        Navigator.pop(
          context,
          _CustomerPickerResult(value: trimmed, wasAdded: true),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saveError = 'Failed to save customer: $e';
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _openAddDialog(List<String> existingNames) async {
    if (_isSaving) return;
    final added = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddFixedCustomerDialog(
        existingNames: existingNames,
        initialName: _searchController.text.trim(),
        onSave: widget.onSaveCustomer,
      ),
    );
    if (!mounted || added == null || added.isEmpty) return;
    Navigator.pop(
      context,
      _CustomerPickerResult(value: added, wasAdded: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final customersAsync = ref.watch(billingCustomersStreamProvider);
    final customers = customersAsync.asData?.value ?? const [];
    final allNames = widget.buildSortedUniqueNames(customers);

    final query = _searchController.text.trim();
    final lowerQuery = query.toLowerCase();

    final filtered = query.isEmpty
        ? allNames
        : allNames.where((n) => n.toLowerCase().contains(lowerQuery)).toList();

    final currentTrimmed = widget.currentValue.trim();
    final showLegacyItem = widget.isUnsavedLegacy &&
        currentTrimmed.isNotEmpty &&
        widget.findCanonicalMatch(currentTrimmed, allNames) == null &&
        (query.isEmpty || currentTrimmed.toLowerCase().contains(lowerQuery));

    final hasExactMatch = query.isNotEmpty &&
        widget.findCanonicalMatch(query, allNames) != null;

    final maxListHeight = min(280.0, MediaQuery.sizeOf(context).height * 0.42);

    return AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      title: Row(
        children: [
          Icon(
            Icons.business_rounded,
            size: 20,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Select Customer',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            tooltip: 'Close',
            onPressed: _isSaving ? null : () => Navigator.pop(context),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: min(400.0, MediaQuery.sizeOf(context).width - 32),
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _searchController,
                enabled: !_isSaving,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() => _saveError = null),
                onSubmitted: (_) {
                  if (filtered.length == 1) {
                    Navigator.pop(
                      context,
                      _CustomerPickerResult(value: filtered.first),
                    );
                  } else if (filtered.isEmpty && showLegacyItem) {
                    Navigator.pop(
                      context,
                      _CustomerPickerResult(value: currentTrimmed),
                    );
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Search customer name...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          tooltip: 'Clear search',
                          onPressed: _isSaving
                              ? null
                              : () {
                                  _searchController.clear();
                                  setState(() => _saveError = null);
                                },
                        )
                      : null,
                  isDense: true,
                ),
              ),
              if (_saveError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _saveError!,
                  style: TextStyle(fontSize: 12, color: tokens.danger),
                ),
              ],
              const SizedBox(height: 10),
              if (customersAsync.isLoading && allNames.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (customersAsync.hasError && allNames.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    children: [
                      Text(
                        'Could not load saved customers.',
                        style: TextStyle(fontSize: 13, color: tokens.danger),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(billingCustomersStreamProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxListHeight),
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      if (query.isEmpty)
                        _CustomerOptionTile(
                          label: 'No customer',
                          isMuted: true,
                          isSelected: currentTrimmed.isEmpty,
                          onTap: _isSaving
                              ? null
                              : () => Navigator.pop(
                                    context,
                                    const _CustomerPickerResult(value: ''),
                                  ),
                        ),
                      for (final name in filtered)
                        _CustomerOptionTile(
                          label: name,
                          isSelected: name.toLowerCase() ==
                              currentTrimmed.toLowerCase(),
                          onTap: _isSaving
                              ? null
                              : () => Navigator.pop(
                                    context,
                                    _CustomerPickerResult(value: name),
                                  ),
                        ),
                      if (showLegacyItem)
                        _CustomerOptionTile(
                          label: '$currentTrimmed (existing)',
                          isSelected: true,
                          onTap: _isSaving
                              ? null
                              : () => Navigator.pop(
                                    context,
                                    _CustomerPickerResult(
                                      value: currentTrimmed,
                                    ),
                                  ),
                        ),
                      if (query.isNotEmpty &&
                          filtered.isEmpty &&
                          !showLegacyItem)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: Text(
                            'No customers match "$query"',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 4),
              if (query.isNotEmpty && !hasExactMatch)
                TextButton.icon(
                  onPressed: _isSaving ? null : () => _quickAdd(query),
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: theme.colorScheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    'Add "$query" as fixed customer',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                )
              else
                TextButton.icon(
                  onPressed: _isSaving ? null : () => _openAddDialog(allNames),
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: theme.colorScheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    'Add fixed customer...',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerOptionTile extends StatelessWidget {
  final String label;
  final bool isSelected;
  final bool isMuted;
  final VoidCallback? onTap;

  const _CustomerOptionTile({
    required this.label,
    required this.isSelected,
    this.isMuted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

    return Material(
      color: isSelected ? tokens.primarySoft : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight:
                        isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: isMuted
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AddFixedCustomerDialog extends StatefulWidget {
  final List<String> existingNames;
  final String initialName;
  final Future<void> Function(String name) onSave;

  const _AddFixedCustomerDialog({
    required this.existingNames,
    this.initialName = '',
    required this.onSave,
  });

  @override
  State<_AddFixedCustomerDialog> createState() =>
      _AddFixedCustomerDialogState();
}

class _AddFixedCustomerDialogState extends State<_AddFixedCustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.initialName);
  bool _isSaving = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    final trimmed = _nameController.text.trim();

    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    try {
      await widget.onSave(trimmed);
      if (mounted) Navigator.pop(context, trimmed);
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = 'Failed to save customer: $e';
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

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
            child: Icon(
              Icons.person_add_alt_1_rounded,
              color: theme.colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Add Fixed Customer',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: min(380.0, MediaQuery.sizeOf(context).width - 32),
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Customer Name *',
                    hintText: 'e.g. AeroTech Systems',
                  ),
                  validator: (v) {
                    final trimmed = v?.trim() ?? '';
                    if (trimmed.isEmpty) return 'Customer name is required';
                    final duplicate = widget.existingNames.any(
                      (n) => n.toLowerCase() == trimmed.toLowerCase(),
                    );
                    if (duplicate) {
                      return 'Customer already exists. Select it from the list.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'Saved to your customer list for Products, Invoices, and Quotations.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorText!,
                    style: TextStyle(fontSize: 12, color: tokens.danger),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: Colors.white,
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Save Customer'),
        ),
      ],
    );
  }
}
