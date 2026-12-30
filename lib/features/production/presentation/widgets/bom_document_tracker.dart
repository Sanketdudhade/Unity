import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';

import '../../data/models/bom_document_status.dart';
import '../../data/models/order_process_model.dart';
import '../providers/production_providers.dart';

/// Small, read-only summary for cards that already have a live work order.
/// Only admins and the specifically assigned employee can see each document.
class BomDocumentBadges extends ConsumerWidget {
  const BomDocumentBadges({
    super.key,
    required this.status,
    this.padding = EdgeInsets.zero,
  });

  final BomDocumentStatus status;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).user;
    if (user == null) return const SizedBox.shrink();
    final isAdmin = user.role.isAdmin;
    final visibleDocuments = status.visibleDocuments(isAdmin: isAdmin, uid: user.uid);
    if (visibleDocuments.isEmpty) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final document in visibleDocuments)
            Builder(
              builder: (context) {
                final (text, icon, color) = switch (status.answer(document)) {
                  true => (
                    'Yes',
                    Icons.check_circle_outline,
                    colors.brightness == Brightness.dark
                        ? const Color(0xff5eead4)
                        : const Color(0xff0f766e),
                  ),
                  false => (
                    'No',
                    Icons.schedule_outlined,
                    colors.brightness == Brightness.dark
                        ? const Color(0xfffcd34d)
                        : const Color(0xff92400e),
                  ),
                  null => ('Not recorded', Icons.help_outline, colors.onSurfaceVariant),
                };
                final assignedName = status.assigneeName(document);
                final badge = Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 15, color: color),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '${document.label} · $text',
                          style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                );
                if (isAdmin && assignedName != null && assignedName.isNotEmpty) {
                  return Tooltip(message: 'Assigned to: $assignedName', child: badge);
                }
                return badge;
              },
            ),
        ],
      ),
    );
  }
}

class BomDocumentTracker extends ConsumerStatefulWidget {
  const BomDocumentTracker({
    super.key,
    required this.orderId,
    required this.stage,
    this.summary = false,
  });

  final String orderId;
  final OrderProcessModel stage;
  final bool summary;

  @override
  ConsumerState<BomDocumentTracker> createState() => _BomDocumentTrackerState();
}

class _BomDocumentTrackerState extends ConsumerState<BomDocumentTracker> {
  final _saving = <BomDocument>{};
  final _failed = <BomDocument>{};
  final _assigning = <BomDocument>{};
  final _assignFailed = <BomDocument>{};

  Future<void> _save(BomDocument document, bool value) async {
    final user = ref.read(authStateProvider).user;
    if (user == null || _saving.contains(document)) return;
    setState(() {
      _failed.remove(document);
      _saving.add(document);
    });
    try {
      await ref
          .read(productionRepositoryProvider)
          .updateBomDocument(
            orgId: user.organizationId,
            orderId: widget.orderId,
            document: document,
            value: value,
          );
    } catch (_) {
      if (mounted) _failed.add(document);
    } finally {
      if (mounted) setState(() => _saving.remove(document));
    }
  }

  Future<void> _assign(
    BomDocument document,
    String? employeeUid,
    String? employeeName,
  ) async {
    final user = ref.read(authStateProvider).user;
    if (user == null || !user.role.isAdmin || _assigning.contains(document)) return;
    setState(() {
      _assignFailed.remove(document);
      _assigning.add(document);
    });
    try {
      await ref
          .read(productionRepositoryProvider)
          .assignBomDocumentEmployee(
            orgId: user.organizationId,
            orderId: widget.orderId,
            document: document,
            employeeUid: employeeUid,
            employeeName: employeeName,
          );
    } catch (_) {
      if (mounted) _assignFailed.add(document);
    } finally {
      if (mounted) setState(() => _assigning.remove(document));
    }
  }

  String _employeeLabel(AppUserModel employee) {
    final name = employee.fullName.trim();
    return name.isNotEmpty ? name : employee.email;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.stage.isBomStage || widget.orderId.isEmpty) return const SizedBox.shrink();
    final user = ref.watch(authStateProvider).user;
    if (user == null) return const SizedBox.shrink();
    final isAdmin = user.role.isAdmin;
    final provider = bomDocumentsProvider(widget.orderId);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ref
        .watch(provider)
        .when(
          loading: () => widget.summary
              ? const SizedBox.shrink()
              : const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LinearProgressIndicator(),
                ),
          error: (_, _) => widget.summary
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextButton.icon(
                    onPressed: () => ref.invalidate(provider),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Could not load document status. Retry'),
                  ),
                ),
          data: (status) {
            final visibleDocuments = status.visibleDocuments(isAdmin: isAdmin, uid: user.uid);
            if (visibleDocuments.isEmpty) return const SizedBox.shrink();
            if (widget.summary) {
              return BomDocumentBadges(
                status: status,
                padding: const EdgeInsets.only(bottom: 12),
              );
            }
            final employeesAsync = isAdmin ? ref.watch(employeesStreamProvider) : null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Customer documents',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    for (final document in visibleDocuments) ...[
                      if (document != visibleDocuments.first) const Divider(height: 20),
                      _question(document, status, isAdmin: isAdmin, employeesAsync: employeesAsync),
                    ],
                  ],
                ),
              ),
            );
          },
        );
  }

  Widget _question(
    BomDocument document,
    BomDocumentStatus status, {
    required bool isAdmin,
    required AsyncValue<List<AppUserModel>>? employeesAsync,
  }) {
    final theme = Theme.of(context);
    final value = status.answer(document);
    final date = status.updatedAt(document);
    final saving = _saving.contains(document);
    final failed = _failed.contains(document);
    final detail = failed
        ? 'Could not save. Try again.'
        : saving
        ? 'Saving…'
        : value == null
        ? 'Not recorded'
        : date == null
        ? 'Recorded'
        : 'Updated ${DateFormat('dd MMM yyyy, HH:mm').format(date.toLocal())}';
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${document.label}?',
          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: failed ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final control = SegmentedButton<bool>(
      key: ValueKey(document.field),
      showSelectedIcon: false,
      emptySelectionAllowed: value == null,
      selected: {?value},
      segments: [
        ButtonSegment(value: true, label: const Text('Yes'), tooltip: '${document.label} · Yes'),
        ButtonSegment(value: false, label: const Text('No'), tooltip: '${document.label} · No'),
      ],
      onSelectionChanged: saving
          ? null
          : (answer) {
              if (answer.isNotEmpty && answer.single != value) _save(document, answer.single);
            },
    );
    final answerRow = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(14) > 17) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [label, const SizedBox(height: 4), control],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            const SizedBox(width: 8),
            control,
          ],
        );
      },
    );
    if (!isAdmin) return answerRow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        answerRow,
        const SizedBox(height: 10),
        _assigneeDropdown(document, status, employeesAsync),
      ],
    );
  }

  Widget _assigneeDropdown(
    BomDocument document,
    BomDocumentStatus status,
    AsyncValue<List<AppUserModel>>? employeesAsync,
  ) {
    final theme = Theme.of(context);
    final assigning = _assigning.contains(document);
    final assignFailed = _assignFailed.contains(document);
    final currentUid = (status.assigneeUid(document) ?? '').trim();
    final currentName = (status.assigneeName(document) ?? '').trim();

    final rawEmployees = employeesAsync?.value ?? const <AppUserModel>[];
    final byUid = <String, String>{};
    for (final emp in rawEmployees) {
      final uid = emp.uid.trim();
      if (!emp.isActive || uid.isEmpty) continue;
      byUid[uid] = _employeeLabel(emp);
    }
    final sortedEntries = byUid.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    if (currentUid.isNotEmpty && !byUid.containsKey(currentUid)) {
      sortedEntries.insert(0, MapEntry(currentUid, currentName.isNotEmpty ? currentName : currentUid));
      byUid[currentUid] = currentName.isNotEmpty ? currentName : currentUid;
    }

    final helperText = assignFailed
        ? 'Could not update assignment. Try again.'
        : assigning
        ? 'Saving assignment…'
        : (employeesAsync?.hasError == true)
        ? 'Could not load employee list.'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('${document.assigneeUidField}:$currentUid'),
          initialValue: currentUid,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Assign employee',
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: '',
              child: Text(
                'Unassigned (Admin only)',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final entry in sortedEntries)
              DropdownMenuItem<String>(
                value: entry.key,
                child: Text(
                  entry.value,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: assigning
              ? null
              : (selectedUid) {
                  final nextUid = (selectedUid ?? '').trim();
                  if (nextUid == currentUid) return;
                  final nextName = nextUid.isEmpty ? null : byUid[nextUid];
                  _assign(document, nextUid.isEmpty ? null : nextUid, nextName);
                },
        ),
        if (helperText != null) ...[
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                helperText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: (assignFailed || employeesAsync?.hasError == true)
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (employeesAsync?.hasError == true)
                TextButton(
                  onPressed: () => ref.invalidate(employeesStreamProvider),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Retry'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
