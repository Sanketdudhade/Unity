import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';

import '../../data/models/bom_document_status.dart';
import '../../data/models/order_process_model.dart';
import '../providers/production_providers.dart';

/// Small, read-only summary for cards that already have a live work order.
class BomDocumentBadges extends StatelessWidget {
  const BomDocumentBadges({super.key, required this.status});
  final BomDocumentStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final document in BomDocument.values)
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
              return Container(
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
            },
          ),
      ],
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

  @override
  Widget build(BuildContext context) {
    if (!widget.stage.isBomStage || widget.orderId.isEmpty) return const SizedBox.shrink();
    final user = ref.watch(authStateProvider).user;
    final canEdit =
        user != null &&
        (user.role.isAdmin ||
            widget.stage.isAssignedTo(user.uid, user.fullName) ||
            !widget.stage.hasAssignedOperator);
    final provider = bomDocumentsProvider(widget.orderId);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ref
          .watch(provider)
          .when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton.icon(
              onPressed: () => ref.invalidate(provider),
              icon: const Icon(Icons.refresh),
              label: const Text('Could not load document status. Retry'),
            ),
            data: (status) {
              if (widget.summary || !canEdit) return BomDocumentBadges(status: status);
              return Container(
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
                    for (final document in BomDocument.values) ...[
                      if (document != BomDocument.values.first) const Divider(height: 20),
                      _question(document, status),
                    ],
                  ],
                ),
              );
            },
          ),
    );
  }

  Widget _question(BomDocument document, BomDocumentStatus status) {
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
    return LayoutBuilder(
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
  }
}
