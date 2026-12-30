import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/bom_document_status.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';

/// Displays customer documents (`Quotation issued` / `Customer PO received`)
/// specifically assigned to the logged-in employee, regardless of whether they
/// are assigned to the work order's BOM stage or whether that stage is completed.
/// Hidden completely when no customer documents are assigned to the user.
class AssignedBomDocumentsSection extends ConsumerStatefulWidget {
  const AssignedBomDocumentsSection({
    super.key,
    this.bottomSpacing = 24,
  });

  final double bottomSpacing;

  @override
  ConsumerState<AssignedBomDocumentsSection> createState() =>
      _AssignedBomDocumentsSectionState();
}

class _AssignedBomDocumentsSectionState
    extends ConsumerState<AssignedBomDocumentsSection> {
  final _saving = <String>{};
  final _failed = <String>{};

  String _key(String orderId, BomDocument document) => '$orderId:${document.field}';

  Future<void> _save(
    ProductionOrder order,
    BomDocument document,
    bool value,
  ) async {
    final user = ref.read(authStateProvider).user;
    final key = _key(order.id, document);
    if (user == null || order.id.isEmpty || _saving.contains(key)) return;
    setState(() {
      _failed.remove(key);
      _saving.add(key);
    });
    try {
      await ref.read(productionRepositoryProvider).updateBomDocument(
            orgId: user.organizationId,
            orderId: order.id,
            document: document,
            value: value,
          );
    } catch (_) {
      if (mounted) _failed.add(key);
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).user;
    if (user == null || user.uid.trim().isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final textPrimary = isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor = isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0);

    final ordersAsync = ref.watch(assignedBomDocumentOrdersProvider);
    return ordersAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => Padding(
        padding: EdgeInsets.only(bottom: widget.bottomSpacing),
        child: TextButton.icon(
          onPressed: () => ref.invalidate(assignedBomDocumentOrdersProvider),
          icon: Icon(Icons.refresh, color: tokens.danger),
          label: Text(
            'Could not load assigned customer documents. Retry',
            style: TextStyle(color: tokens.danger),
          ),
        ),
      ),
      data: (orders) {
        final entries = <({ProductionOrder order, List<BomDocument> documents})>[];
        var totalDocs = 0;
        for (final order in orders) {
          final docs = order.bomDocuments.visibleDocuments(
            isAdmin: false,
            uid: user.uid,
          );
          if (docs.isNotEmpty) {
            entries.add((order: order, documents: docs));
            totalDocs += docs.length;
          }
        }
        if (entries.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: EdgeInsets.only(bottom: widget.bottomSpacing),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.description_outlined,
                    size: 18,
                    color: Color(0xFF0F766E),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Assigned Customer Documents',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$totalDocs',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final entry in entries)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.25 : 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              entry.order.orderNumber,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'monospace',
                                color: isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E),
                              ),
                            ),
                          ),
                          Text(
                            entry.order.productName,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      for (final doc in entry.documents) ...[
                        if (doc != entry.documents.first) const Divider(height: 20),
                        _buildQuestionRow(
                          context,
                          order: entry.order,
                          document: doc,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildQuestionRow(
    BuildContext context, {
    required ProductionOrder order,
    required BomDocument document,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final theme = Theme.of(context);
    final status = order.bomDocuments;
    final value = status.answer(document);
    final date = status.updatedAt(document);
    final key = _key(order.id, document);
    final saving = _saving.contains(key);
    final failed = _failed.contains(key);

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
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: failed ? theme.colorScheme.error : textSecondary,
          ),
        ),
      ],
    );

    final control = SegmentedButton<bool>(
      key: ValueKey('emp_${order.id}_${document.field}'),
      showSelectedIcon: false,
      emptySelectionAllowed: value == null,
      selected: {?value},
      segments: [
        ButtonSegment(
          value: true,
          label: const Text('Yes'),
          tooltip: '${document.label} · Yes',
        ),
        ButtonSegment(
          value: false,
          label: const Text('No'),
          tooltip: '${document.label} · No',
        ),
      ],
      onSelectionChanged: saving
          ? null
          : (answer) {
              if (answer.isNotEmpty && answer.single != value) {
                _save(order, document, answer.single);
              }
            },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(14) > 17) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [label, const SizedBox(height: 6), control],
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
