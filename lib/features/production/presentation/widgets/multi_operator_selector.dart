import 'package:flutter/material.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';

/// Resolves deduplicated (uid, name) lists for a selection against [employees].
({List<String> uids, List<String> names}) resolveOperatorSelection(
  List<String> rawUids,
  List<AppUserModel> employees,
) {
  final byUid = <String, AppUserModel>{};
  for (final emp in employees) {
    if (emp.uid.trim().isNotEmpty) {
      byUid[emp.uid.trim()] = emp;
    }
  }
  final uids = <String>[];
  final names = <String>[];
  final seen = <String>{};
  for (final raw in rawUids) {
    final uid = raw.trim();
    if (uid.isEmpty || !seen.add(uid)) continue;
    final match = byUid[uid];
    if (match != null) {
      uids.add(uid);
      names.add(match.fullName.trim());
    }
  }
  return (uids: uids, names: names);
}

/// Multi-select checklist of active shop-floor operators with name search and selected summary chips.
class MultiOperatorChecklist extends StatefulWidget {
  final List<AppUserModel> employees;
  final List<String> selectedUids;
  final bool enabled;
  final double maxListHeight;
  final void Function(List<String> uids, List<String> names) onChanged;

  const MultiOperatorChecklist({
    super.key,
    required this.employees,
    required this.selectedUids,
    required this.onChanged,
    this.enabled = true,
    this.maxListHeight = 220,
  });

  @override
  State<MultiOperatorChecklist> createState() => _MultiOperatorChecklistState();
}

class _MultiOperatorChecklistState extends State<MultiOperatorChecklist> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary =
        isDark ? const Color(0xFFA6B6CB) : AppColors.textSecondary;
    final borderColor = theme.colorScheme.outline;

    final uniqueEmployees = <AppUserModel>[];
    final seenUids = <String>{};
    for (final emp in widget.employees) {
      final uid = emp.uid.trim();
      if (uid.isNotEmpty && seenUids.add(uid)) {
        uniqueEmployees.add(emp);
      }
    }

    final selectedSet = widget.selectedUids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    final selectedEmployees =
        uniqueEmployees.where((e) => selectedSet.contains(e.uid.trim())).toList();

    final normalizedQuery = _query.trim().toLowerCase();
    final filteredEmployees = normalizedQuery.isEmpty
        ? uniqueEmployees
        : uniqueEmployees
            .where((e) => e.fullName.toLowerCase().contains(normalizedQuery))
            .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                selectedEmployees.isEmpty
                    ? 'Assigned Operators: Unassigned (Shop-Floor Team)'
                    : 'Assigned Operators (${selectedEmployees.length})',
                style: AppTextStyles.labelSmall.copyWith(
                  color: selectedEmployees.isEmpty ? textSecondary : theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (selectedEmployees.isNotEmpty && widget.enabled)
              TextButton(
                onPressed: () => widget.onChanged(const [], const []),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Clear all', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        if (selectedEmployees.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: selectedEmployees.map((emp) {
              return InputChip(
                label: Text(
                  emp.fullName,
                  style: TextStyle(fontSize: 11.5, color: textPrimary, fontWeight: FontWeight.w600),
                ),
                avatar: Icon(Icons.person_rounded, size: 15, color: theme.colorScheme.primary),
                onDeleted: widget.enabled
                    ? () {
                        final nextUids = widget.selectedUids
                            .where((u) => u.trim() != emp.uid.trim())
                            .toList();
                        final resolved = resolveOperatorSelection(nextUids, uniqueEmployees);
                        widget.onChanged(resolved.uids, resolved.names);
                      }
                    : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                backgroundColor: theme.colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.08),
                side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: 0.35)),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _searchController,
          enabled: widget.enabled,
          onChanged: (value) => setState(() => _query = value),
          style: AppTextStyles.bodySmall.copyWith(color: textPrimary),
          decoration: InputDecoration(
            hintText: 'Search operator by name...',
            hintStyle: AppTextStyles.bodySmall.copyWith(color: textSecondary),
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: textSecondary),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear_rounded, size: 16, color: textSecondary),
                    onPressed: widget.enabled
                        ? () {
                            _searchController.clear();
                            setState(() => _query = '');
                          }
                        : null,
                  )
                : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxListHeight),
          child: Material(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: filteredEmployees.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      uniqueEmployees.isEmpty
                          ? 'No active operators available.'
                          : 'No operators matching "${_query.trim()}".',
                      style: AppTextStyles.bodySmall.copyWith(color: textSecondary),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: filteredEmployees.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: borderColor.withValues(alpha: 0.5)),
                    itemBuilder: (context, index) {
                      final emp = filteredEmployees[index];
                      final isChecked = selectedSet.contains(emp.uid.trim());
                      return CheckboxListTile(
                        value: isChecked,
                        enabled: widget.enabled,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                        title: Text(
                          emp.fullName,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: textPrimary,
                            fontWeight: isChecked ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          emp.role.value,
                          style: TextStyle(fontSize: 10.5, color: textSecondary),
                        ),
                        onChanged: widget.enabled
                            ? (checked) {
                                final nextUids = List<String>.from(widget.selectedUids);
                                if (checked == true) {
                                  nextUids.add(emp.uid.trim());
                                } else {
                                  nextUids.removeWhere((u) => u.trim() == emp.uid.trim());
                                }
                                final resolved = resolveOperatorSelection(nextUids, uniqueEmployees);
                                widget.onChanged(resolved.uids, resolved.names);
                              }
                            : null,
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// Compact field displaying assigned operators and opening a multi-operator picker dialog on tap.
class MultiOperatorPickerField extends StatelessWidget {
  final List<AppUserModel> employees;
  final List<String> selectedUids;
  final String? fallbackDisplayName;
  final String labelText;
  final String dialogTitle;
  final bool enabled;
  final bool isDense;
  final Future<void> Function(List<String> uids, List<String> names) onApply;

  const MultiOperatorPickerField({
    super.key,
    required this.employees,
    required this.selectedUids,
    required this.onApply,
    this.fallbackDisplayName,
    this.labelText = 'Assigned Operators',
    this.dialogTitle = 'Select Stage Operators',
    this.enabled = true,
    this.isDense = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resolved = resolveOperatorSelection(selectedUids, employees);
    final displayText = resolved.names.isNotEmpty
        ? resolved.names.join(', ')
        : ((fallbackDisplayName != null &&
                fallbackDisplayName!.trim().isNotEmpty &&
                fallbackDisplayName!.trim().toLowerCase() != 'unassigned')
            ? fallbackDisplayName!.trim()
            : 'Unassigned (Shop-Floor Team)');
    final hasAny = resolved.uids.isNotEmpty ||
        (fallbackDisplayName != null &&
            fallbackDisplayName!.trim().isNotEmpty &&
            fallbackDisplayName!.trim().toLowerCase() != 'unassigned');

    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: !enabled ? null : () => _openPickerDialog(context, resolved.uids),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: labelText,
          isDense: isDense,
          prefixIcon: Icon(
            resolved.uids.length > 1 ? Icons.groups_rounded : Icons.person_outline,
            size: 16,
          ),
          suffixIcon: const Icon(Icons.arrow_drop_down_rounded, size: 20),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: hasAny ? FontWeight.w600 : FontWeight.w400,
                  color: hasAny
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (resolved.uids.length > 1) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${resolved.uids.length}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openPickerDialog(BuildContext context, List<String> initialUids) async {
    var draftUids = List<String>.from(initialUids);
    var draftNames = resolveOperatorSelection(draftUids, employees).names;
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(dialogTitle, style: AppTextStyles.titleMedium),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SizedBox(
              width: double.maxFinite,
              child: MultiOperatorChecklist(
                employees: employees,
                selectedUids: draftUids,
                enabled: !saving,
                onChanged: (uids, names) {
                  setDialogState(() {
                    draftUids = uids;
                    draftNames = names;
                  });
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await onApply(draftUids, draftNames);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (_) {
                        if (ctx.mounted) setDialogState(() => saving = false);
                      }
                    },
              child: Text(
                draftUids.isEmpty
                    ? 'Clear'
                    : (draftUids.length == 1 ? 'Assign 1 Operator' : 'Assign ${draftUids.length} Operators'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
