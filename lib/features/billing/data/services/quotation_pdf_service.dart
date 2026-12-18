import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/quotation_model.dart';
import 'indian_currency_formatter.dart';

class QuotationPdfService {
  static final _dateFormat = DateFormat('dd-MMM-yyyy');

  /// Generates an A4 Quotation PDF document.
  Future<Uint8List> generatePdf(QuotationModel quotation) async {
    final pdf = pw.Document();

    pw.MemoryImage? logoImage;
    try {
      final data = await rootBundle.load('assets/icons/invoice_logo.jpg');
      logoImage = pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      // Allow headless tests without Flutter asset bundles.
    }

    final isIntraState = quotation.customerDetails.stateCode.trim() ==
        quotation.companyDetails.stateCode.trim();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        build: (pw.Context context) => [
          pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 1),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _buildTitle(quotation),
                _buildHeaderDetails(quotation, logoImage),
                _buildCustomerBlock(quotation),
                if (quotation.subject.trim().isNotEmpty) _buildSubjectBanner(quotation),
                _buildItemsTable(quotation),
                _buildTotalsSection(quotation, isIntraState),
                _buildFooterSection(quotation),
              ],
            ),
          ),
        ],
      ),
    );

    return pdf.save();
  }

  Future<void> printQuotation(QuotationModel quotation) async {
    final bytes = await generatePdf(quotation);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: 'Quotation_${quotation.quotationNumber.replaceAll('/', '_')}',
    );
  }

  Future<void> sharePdf(QuotationModel quotation) async {
    final bytes = await generatePdf(quotation);
    final filename = 'Quotation_${quotation.quotationNumber.replaceAll('/', '_')}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }

  pw.Widget _buildTitle(QuotationModel q) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
      color: PdfColors.grey200,
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'QUOTATION / ESTIMATE',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, letterSpacing: 1.0),
          ),
          pw.Text(
            q.status,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildHeaderDetails(QuotationModel q, pw.MemoryImage? logoImage) {
    final company = q.companyDetails;
    return pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: PdfColors.black, width: 1),
          bottom: pw.BorderSide(color: PdfColors.black, width: 1),
        ),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 6,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: const pw.BoxDecoration(
                border: pw.Border(right: pw.BorderSide(color: PdfColors.black, width: 1)),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (logoImage != null) ...[
                    pw.Image(logoImage, width: 40, height: 40, fit: pw.BoxFit.contain),
                    pw.SizedBox(width: 8),
                  ],
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          company.companyName.toUpperCase(),
                          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(company.registeredAddress, style: const pw.TextStyle(fontSize: 8)),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'GSTIN: ${company.gstin} | State: ${company.state} (${company.stateCode})',
                          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                        ),
                        if (company.email.isNotEmpty)
                          pw.Text(
                            'Email: ${company.email}',
                            style: const pw.TextStyle(fontSize: 8),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          pw.Expanded(
            flex: 4,
            child: pw.Padding(
              padding: const pw.EdgeInsets.all(8),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _metaLine('Quotation No.:', q.quotationNumber),
                  _metaLine('Date:', _dateFormat.format(q.quotationDate)),
                  if (q.validUntil != null)
                    _metaLine('Valid Until:', _dateFormat.format(q.validUntil!)),
                  if (q.referenceNo.isNotEmpty)
                    _metaLine('Ref / Enquiry:', q.referenceNo),
                  if (q.deliverySchedule.isNotEmpty)
                    _metaLine('Delivery:', q.deliverySchedule),
                  if (q.paymentTerms.isNotEmpty)
                    _metaLine('Payment:', q.paymentTerms),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _metaLine(String label, String val) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 66,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          ),
          pw.Expanded(
            child: pw.Text(val, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildCustomerBlock(QuotationModel q) {
    final c = q.customerDetails;
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.black, width: 1)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('TO (CUSTOMER):', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
          pw.SizedBox(height: 2),
          pw.Text(c.customerName, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          if (c.billingAddress.isNotEmpty)
            pw.Text(c.billingAddress, style: const pw.TextStyle(fontSize: 8.5)),
          pw.SizedBox(height: 2),
          pw.Text(
            [
              if (c.gstin.isNotEmpty) 'GSTIN: ${c.gstin}',
              if (c.stateName.isNotEmpty) 'State: ${c.stateName} (${c.stateCode})',
              if (c.phone.isNotEmpty) 'Ph: ${c.phone}',
              if (c.email.isNotEmpty) c.email,
            ].join('  |  '),
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSubjectBanner(QuotationModel q) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: const pw.BoxDecoration(
        color: PdfColors.grey100,
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.black, width: 1)),
      ),
      child: pw.Text(
        'Subject: ${q.subject}',
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ),
    );
  }

  pw.Widget _buildItemsTable(QuotationModel q) {
    final headers = ['#', 'Description of Goods / Services', 'HSN/SAC', 'Qty', 'Unit', 'Rate (Rs.)', 'Disc %', 'GST %', 'Taxable (Rs.)'];
    final data = q.items.map((item) {
      return [
        '${item.slNo}',
        item.description,
        item.hsnSac,
        item.quantity.toStringAsFixed(item.quantity == item.quantity.roundToDouble() ? 0 : 2),
        item.unit,
        item.rate.toStringAsFixed(2),
        item.discountPercentage > 0 ? '${item.discountPercentage.toStringAsFixed(1)}%' : '-',
        '${item.gstRate.toStringAsFixed(0)}%',
        item.taxableAmount.toStringAsFixed(2),
      ];
    }).toList();

    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
        verticalInside: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
        bottom: pw.BorderSide(color: PdfColors.black, width: 1),
      ),
      headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      cellStyle: const pw.TextStyle(fontSize: 8),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      columnWidths: {
        0: const pw.FlexColumnWidth(0.6),
        1: const pw.FlexColumnWidth(3.4),
        2: const pw.FlexColumnWidth(1.1),
        3: const pw.FlexColumnWidth(0.9),
        4: const pw.FlexColumnWidth(0.8),
        5: const pw.FlexColumnWidth(1.3),
        6: const pw.FlexColumnWidth(0.9),
        7: const pw.FlexColumnWidth(0.8),
        8: const pw.FlexColumnWidth(1.5),
      },
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.center,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.center,
        5: pw.Alignment.centerRight,
        6: pw.Alignment.centerRight,
        7: pw.Alignment.centerRight,
        8: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildTotalsSection(QuotationModel q, bool isIntraState) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.black, width: 1)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 6,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Amount in Words:', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 2),
                pw.Text(
                  q.amountInWords.isNotEmpty
                      ? q.amountInWords
                      : IndianCurrencyFormatter.convertToWords(q.grandTotal),
                  style: pw.TextStyle(fontSize: 8.5, fontStyle: pw.FontStyle.italic),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 4,
            child: pw.Column(
              children: [
                _totalLine('Taxable Amount', 'Rs. ${IndianCurrencyFormatter.format(q.taxableAmount, includeSymbol: false)}'),
                if (isIntraState) ...[
                  _totalLine('CGST', 'Rs. ${IndianCurrencyFormatter.format(q.cgstAmount, includeSymbol: false)}'),
                  _totalLine('SGST', 'Rs. ${IndianCurrencyFormatter.format(q.sgstAmount, includeSymbol: false)}'),
                ] else
                  _totalLine('IGST', 'Rs. ${IndianCurrencyFormatter.format(q.igstAmount, includeSymbol: false)}'),
                if (q.otherCharges != 0)
                  _totalLine('Other Charges', 'Rs. ${IndianCurrencyFormatter.format(q.otherCharges, includeSymbol: false)}'),
                if (q.roundOff != 0)
                  _totalLine('Round Off', 'Rs. ${IndianCurrencyFormatter.format(q.roundOff, includeSymbol: false)}'),
                pw.Divider(height: 6),
                _totalLine('Grand Total', 'Rs. ${IndianCurrencyFormatter.format(q.grandTotal, includeSymbol: false)}', isBold: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _totalLine(String label, String val, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(fontSize: isBold ? 9.5 : 8, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(val, style: pw.TextStyle(fontSize: isBold ? 9.5 : 8, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ),
    );
  }

  pw.Widget _buildFooterSection(QuotationModel q) {
    final terms = q.termsAndConditions.isNotEmpty
        ? q.termsAndConditions
        : q.companyDetails.declaration;
    return pw.Padding(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Expanded(
            flex: 6,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Terms & Conditions:', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 2),
                pw.Text(terms, style: const pw.TextStyle(fontSize: 7.5)),
              ],
            ),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 4,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('For ${q.companyDetails.companyName}', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 24),
                pw.Text('Authorised Signatory', style: const pw.TextStyle(fontSize: 8)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
