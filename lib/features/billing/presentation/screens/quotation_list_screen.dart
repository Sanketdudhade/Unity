import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import '../../data/models/quotation_model.dart';
import '../../data/services/indian_currency_formatter.dart';
import '../../data/services/quotation_pdf_service.dart';
import '../providers/billing_providers.dart';

class QuotationListScreen extends ConsumerStatefulWidget {
  const QuotationListScreen({super.key});

  @override
  ConsumerState<QuotationListScreen> createState() => _QuotationListScreenState();
}

class _QuotationListScreenState extends ConsumerState<QuotationListScreen> {
  final _searchCtrl = TextEditingController();
  final _pdfService = QuotationPdfService();
  final _dateFmt = DateFormat('dd MMM yyyy');
  String _statusFilter = 'ALL';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'APPROVED':
        return const Color(0xFF16A34A);
      case 'CONVERTED':
        return const Color(0xFF0F766E);
      case 'SENT':
        return const Color(0xFF2563EB);
      case 'REJECTED':
        return const Color(0xFFDC2626);
      case 'DRAFT':
      default:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quotationsAsync = ref.watch(quotationsStreamProvider);

    return Scaffold(
      body: quotationsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading quotations...'),
        error: (err, _) => Center(child: Text('Error loading quotations: $err')),
        data: (quotations) {
          final query = _searchCtrl.text.trim().toLowerCase();
          final filtered = quotations.where((q) {
            if (_statusFilter != 'ALL' && q.status != _statusFilter) return false;
            if (query.isNotEmpty) {
              final hit = q.quotationNumber.toLowerCase().contains(query) ||
                  q.customerDetails.customerName.toLowerCase().contains(query) ||
                  q.subject.toLowerCase().contains(query) ||
                  q.referenceNo.toLowerCase().contains(query);
              if (!hit) return false;
            }
            return true;
          }).toList();

          final sentCount = quotations.where((q) => q.isSent).length;
          final approvedCount = quotations.where((q) => q.isApproved).length;
          final convertedCount = quotations.where((q) => q.isConverted).length;
          final totalValue = quotations
              .where((q) => !q.isRejected)
              .fold<double>(0.0, (sum, q) => sum + q.grandTotal);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 680;
                    final title = Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.request_quote_rounded,
                            color: Theme.of(context).colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Quotations & Estimates',
                                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: isCompact ? 18 : 22,
                                    ),
                              ),
                              Text(
                                'Create customer quotations, share PDF estimates & convert to GST invoices',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      fontSize: isCompact ? 11 : 13,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );

                    final createBtn = FilledButton.icon(
                      onPressed: () => context.goNamed(RouteNames.adminQuotationCreate),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New Quotation'),
                    );

                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, const SizedBox(height: 12), createBtn],
                      );
                    }
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [Expanded(child: title), const SizedBox(width: 16), createBtn],
                    );
                  },
                ),
                const SizedBox(height: 20),

                // KPI Summary
                LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final cols = w >= 1000 ? 4 : (w >= 520 ? 2 : 1);
                    const spacing = 12.0;
                    final cardWidth = (w - (spacing * (cols - 1))) / cols;
                    final cards = [
                      _KpiCard(
                        label: 'Total Quotations',
                        value: '${quotations.length}',
                        sub: IndianCurrencyFormatter.format(totalValue),
                        color: Colors.indigo,
                      ),
                      _KpiCard(
                        label: 'Sent / Pending',
                        value: '$sentCount',
                        sub: 'Awaiting customer reply',
                        color: const Color(0xFF2563EB),
                      ),
                      _KpiCard(
                        label: 'Approved',
                        value: '$approvedCount',
                        sub: 'Ready for invoice / order',
                        color: const Color(0xFF16A34A),
                      ),
                      _KpiCard(
                        label: 'Converted',
                        value: '$convertedCount',
                        sub: 'Converted to GST Invoice',
                        color: const Color(0xFF0F766E),
                      ),
                    ];

                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: cards
                          .map(
                            (card) => SizedBox(
                              width: cardWidth,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 94),
                                child: card,
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 20),

                // Search & Filter Toolbar
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: 'Search quotation #, customer, subject or reference...',
                            prefixIcon: const Icon(Icons.search, size: 18),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () => setState(() => _searchCtrl.clear()),
                                  )
                                : null,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: ['ALL', 'DRAFT', 'SENT', 'APPROVED', 'REJECTED', 'CONVERTED']
                                .map((st) => Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: ChoiceChip(
                                        label: Text(st, style: const TextStyle(fontSize: 12)),
                                        selected: _statusFilter == st,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) => setState(() => _statusFilter = st),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // List
                if (filtered.isEmpty)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(36),
                      child: Column(
                        children: [
                          Icon(Icons.request_quote_outlined, size: 48, color: Theme.of(context).colorScheme.outline),
                          const SizedBox(height: 12),
                          const Text('No Quotations Found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          const Text('Click "New Quotation" above to create and send a customer estimate.'),
                        ],
                      ),
                    ),
                  )
                else
                  ...filtered.map((q) {
                    final color = _statusColor(q.status);
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => context.goNamed(
                          RouteNames.adminQuotationDetails,
                          pathParameters: {'id': q.id},
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          q.quotationNumber,
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: color.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            q.status,
                                            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 11),
                                          ),
                                        ),
                                        if (q.isExpired)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.red.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'EXPIRED',
                                              style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700, fontSize: 10.5),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      q.customerDetails.customerName.isNotEmpty
                                          ? q.customerDetails.customerName
                                          : 'Unnamed Customer',
                                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                                    ),
                                    if (q.subject.isNotEmpty)
                                      Text(
                                        q.subject,
                                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Date: ${_dateFmt.format(q.quotationDate)}'
                                      '${q.validUntil != null ? ' • Valid until: ${_dateFmt.format(q.validUntil!)}' : ''}'
                                      ' • ${q.items.length} item${q.items.length == 1 ? '' : 's'}',
                                      style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    IndianCurrencyFormatter.format(q.grandTotal),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Download / Share PDF',
                                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                                        onPressed: () => _pdfService.sharePdf(q),
                                      ),
                                      if (q.isDraft)
                                        IconButton(
                                          tooltip: 'Delete Draft',
                                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                          onPressed: () => _confirmDelete(q),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(QuotationModel q) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Draft Quotation?'),
        content: Text('Delete draft quotation for "${q.customerDetails.customerName}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(billingRepositoryProvider).deleteDraftQuotation(q.id);
      final actor = ref.read(authStateProvider).user;
      if (actor != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: actor.organizationId,
            actorUid: actor.uid,
            actorName: actor.fullName,
            action: 'QUOTATION_DELETED',
            entityType: 'QUOTATION',
            entityId: q.id,
            details: {
              'quotationNumber': q.quotationNumber,
              'customerName': q.customerDetails.customerName,
            },
          );
        } catch (_) {}
      }
    }
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final Color color;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
