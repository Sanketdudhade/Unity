import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import '../../data/models/quotation_model.dart';
import '../../data/services/indian_currency_formatter.dart';
import '../../data/services/quotation_pdf_service.dart';
import '../providers/billing_providers.dart';

class QuotationDetailsScreen extends ConsumerStatefulWidget {
  final String quotationId;

  const QuotationDetailsScreen({super.key, required this.quotationId});

  @override
  ConsumerState<QuotationDetailsScreen> createState() =>
      _QuotationDetailsScreenState();
}

class _QuotationDetailsScreenState extends ConsumerState<QuotationDetailsScreen> {
  final _pdfService = QuotationPdfService();
  final _dateFmt = DateFormat('dd MMM yyyy');
  bool _isBusy = false;

  Future<void> _updateStatus(String status) async {
    setState(() => _isBusy = true);
    try {
      await ref.read(billingRepositoryProvider).updateQuotationStatus(widget.quotationId, status);
      final actor = ref.read(authStateProvider).user;
      if (actor != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: actor.organizationId,
            actorUid: actor.uid,
            actorName: actor.fullName,
            action: 'QUOTATION_STATUS_UPDATED',
            entityType: 'QUOTATION',
            entityId: widget.quotationId,
            details: {'status': status},
          );
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Quotation marked as $status.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _convertToInvoice(QuotationModel q) async {
    setState(() => _isBusy = true);
    try {
      final user = ref.read(authStateProvider).user;
      final invoiceId = await ref.read(billingRepositoryProvider).convertQuotationToInvoice(
            q,
            userId: user?.uid ?? '',
            userName: user?.fullName ?? 'Admin',
          );
      if (user != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: user.organizationId,
            actorUid: user.uid,
            actorName: user.fullName,
            action: 'QUOTATION_CONVERTED_TO_INVOICE',
            entityType: 'QUOTATION',
            entityId: q.id,
            details: {
              'quotationNumber': q.quotationNumber,
              'customerName': q.customerDetails.customerName,
              'grandTotal': q.grandTotal,
            },
          );
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Draft GST Invoice created from quotation!')),
        );
        context.goNamed(RouteNames.adminBillingDetails, pathParameters: {'id': invoiceId});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Conversion failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quotationsAsync = ref.watch(quotationsStreamProvider);

    return quotationsAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, _) => Scaffold(appBar: AppBar(title: const Text('Quotation')), body: Center(child: Text('Error: $err'))),
      data: (list) {
        final match = list.where((q) => q.id == widget.quotationId).toList();
        if (match.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Quotation Not Found')),
            body: Center(
              child: FilledButton(
                onPressed: () => context.goNamed(RouteNames.adminQuotations),
                child: const Text('Back to Quotations'),
              ),
            ),
          );
        }

        final q = match.first;
        return Scaffold(
          appBar: AppBar(
            title: Text(q.quotationNumber),
            actions: [
              if (!q.isConverted)
                IconButton(
                  tooltip: 'Edit Quotation',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _isBusy
                      ? null
                      : () => context.goNamed(
                            RouteNames.adminQuotationCreate,
                            queryParameters: {'editId': q.id},
                          ),
                ),
              IconButton(
                tooltip: 'Print PDF',
                icon: const Icon(Icons.print_outlined),
                onPressed: _isBusy ? null : () => _pdfService.printQuotation(q),
              ),
              IconButton(
                tooltip: 'Download / Share PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: _isBusy ? null : () => _pdfService.sharePdf(q),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // Action Banner
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Status: ${q.status}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                          if (q.isExpired)
                            const Chip(
                              label: Text('EXPIRED', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (q.isDraft)
                            OutlinedButton(
                              onPressed: _isBusy ? null : () => _updateStatus('SENT'),
                              child: const Text('Mark Sent'),
                            ),
                          if (q.isDraft || q.isSent) ...[
                            FilledButton.icon(
                              onPressed: _isBusy ? null : () => _updateStatus('APPROVED'),
                              icon: const Icon(Icons.check_circle_outline, size: 16),
                              label: const Text('Mark Approved'),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                              onPressed: _isBusy ? null : () => _updateStatus('REJECTED'),
                              child: const Text('Mark Rejected'),
                            ),
                          ],
                          if (!q.isConverted && !q.isRejected)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                              onPressed: _isBusy ? null : () => _convertToInvoice(q),
                              icon: const Icon(Icons.receipt_long_rounded, size: 16),
                              label: const Text('Convert to Invoice'),
                            ),
                          if (q.isConverted && q.convertedInvoiceId != null)
                            OutlinedButton.icon(
                              onPressed: () => context.goNamed(
                                RouteNames.adminBillingDetails,
                                pathParameters: {'id': q.convertedInvoiceId!},
                              ),
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: const Text('View Linked Invoice'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Customer & Quote Info
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Customer: ${q.customerDetails.customerName}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      if (q.customerDetails.billingAddress.isNotEmpty)
                        Text(q.customerDetails.billingAddress),
                      if (q.customerDetails.gstin.isNotEmpty)
                        Text('GSTIN: ${q.customerDetails.gstin}'),
                      const Divider(height: 20),
                      Wrap(
                        spacing: 24,
                        runSpacing: 8,
                        children: [
                          Text('Date: ${_dateFmt.format(q.quotationDate)}'),
                          if (q.validUntil != null) Text('Valid Until: ${_dateFmt.format(q.validUntil!)}'),
                          if (q.referenceNo.isNotEmpty) Text('Ref: ${q.referenceNo}'),
                          if (q.deliverySchedule.isNotEmpty) Text('Delivery: ${q.deliverySchedule}'),
                          if (q.paymentTerms.isNotEmpty) Text('Payment: ${q.paymentTerms}'),
                        ],
                      ),
                      if (q.subject.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('Subject: ${q.subject}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Items Table
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Line Items', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('#')),
                            DataColumn(label: Text('Description')),
                            DataColumn(label: Text('HSN/SAC')),
                            DataColumn(label: Text('Qty')),
                            DataColumn(label: Text('Rate')),
                            DataColumn(label: Text('GST %')),
                            DataColumn(label: Text('Total')),
                          ],
                          rows: q.items.map((item) {
                            return DataRow(cells: [
                              DataCell(Text('${item.slNo}')),
                              DataCell(Text(item.description)),
                              DataCell(Text(item.hsnSac)),
                              DataCell(Text('${item.quantity} ${item.unit}')),
                              DataCell(Text(IndianCurrencyFormatter.format(item.rate))),
                              DataCell(Text('${item.gstRate.toStringAsFixed(0)}%')),
                              DataCell(Text(IndianCurrencyFormatter.format(item.totalAmount))),
                            ]);
                          }).toList(),
                        ),
                      ),
                      const Divider(height: 24),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Taxable Value: ${IndianCurrencyFormatter.format(q.taxableAmount)}'),
                            if (!q.isInterState) ...[
                              Text('CGST: ${IndianCurrencyFormatter.format(q.cgstAmount)}'),
                              Text('SGST: ${IndianCurrencyFormatter.format(q.sgstAmount)}'),
                            ] else
                              Text('IGST: ${IndianCurrencyFormatter.format(q.igstAmount)}'),
                            if (q.otherCharges != 0)
                              Text('Other Charges: ${IndianCurrencyFormatter.format(q.otherCharges)}'),
                            const SizedBox(height: 4),
                            Text(
                              'Grand Total: ${IndianCurrencyFormatter.format(q.grandTotal)}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            if (q.amountInWords.isNotEmpty)
                              Text(q.amountInWords, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
