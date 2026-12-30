import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/jobwork_po_model.dart';

/// PDF Generator matching the official boxed M/G, W/C, Material & VMC PO template.
class JobworkPoPdfService {
  JobworkPoPdfService._();

  static const _line = pw.BorderSide(color: PdfColors.black, width: 0.8);
  static const _thick = pw.BorderSide(color: PdfColors.black, width: 1.2);

  static Future<Uint8List> generatePdf(JobworkPoModel po) async {
    final pdf = pw.Document();
    final formattedDate = DateFormat('dd-MMM-yy').format(po.date);
    final baseFont = pw.Font.times();
    final boldFont = pw.Font.timesBold();
    final symbolFont = pw.Font.symbol();

    final title = po.isVmc
        ? 'PURCHASE ORDER'
        : (po.isWireCut
            ? 'W/C JOBWORK PO'
            : (po.isMaterialOrder ? 'MATERIAL PO' : 'M/G JOBWORK PO'));

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(26, 28, 26, 28),
        theme: pw.ThemeData.withFont(
          base: baseFont,
          bold: boldFont,
          fontFallback: [symbolFont],
        ),
        build: (pw.Context context) {
          return [
            pw.Container(
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.black, width: 1.2),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  // Title Banner
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 6),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(bottom: _thick),
                    ),
                    alignment: pw.Alignment.center,
                    child: pw.Text(
                      title,
                      style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, letterSpacing: 0.5),
                    ),
                  ),

                  // Header Split: Left (Company + To/Vendor, open white) | Right (Boxed metadata grid)
                  pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      // Left column (~38% width) — Company & Vendor with no dividing line between them
                      pw.Expanded(
                        flex: 38,
                        child: pw.Container(
                          padding: const pw.EdgeInsets.fromLTRB(6, 12, 6, 14),
                          decoration: const pw.BoxDecoration(
                            border: pw.Border(right: _thick),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                po.companyName,
                                style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold),
                              ),
                              pw.SizedBox(height: 1.5),
                              pw.Text(po.companyAddress, style: const pw.TextStyle(fontSize: 8.5, lineSpacing: 1.2)),
                              pw.Text('E-mail :${po.companyEmail}', style: const pw.TextStyle(fontSize: 8.5)),
                              pw.Text(
                                'GSTIN/UIN : ${po.companyGstin}',
                                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                              ),
                              pw.SizedBox(height: 28),
                              pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text('To,', style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                                  pw.SizedBox(width: 14),
                                  pw.Expanded(
                                    child: pw.Column(
                                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                                      children: [
                                        pw.Text(
                                          po.vendorName,
                                          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                                        ),
                                        if (po.vendorAddress.isNotEmpty) ...[
                                          pw.SizedBox(height: 1.5),
                                          pw.Text(po.vendorAddress, style: const pw.TextStyle(fontSize: 8.5, lineSpacing: 1.2)),
                                        ],
                                        if (po.vendorGstin.isNotEmpty) ...[
                                          pw.SizedBox(height: 1.5),
                                          pw.Text(po.vendorGstin, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Right column (~62% width) — Stacked boxed metadata cells
                      pw.Expanded(
                        flex: 62,
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            _metaPair('Po No :${po.poNumber}', '', 'Dated', formattedDate, height: 28, boldLeft: true),
                            _metaPair('Delivery Note', po.deliveryNote, 'Mode/Terms of Payment', po.paymentTerms, height: 26),
                            _metaPair("Supplier's Ref.", '', po.suppliersRef.isNotEmpty ? po.suppliersRef : 'Other Ref.', po.suppliersRef.isNotEmpty ? '' : po.otherReference, height: 26, boldRight: po.suppliersRef.isNotEmpty),
                            _metaPair('Dispatched Through', po.dispatchedThrough, '', '', height: 28),
                            _metaPair('City/Port of Loading', po.cityPortLoading, 'City/Port of Discharge', po.destination, height: 34, isLast: true),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // Heavy divider between header & table
                  pw.Container(height: 1.2, color: PdfColors.black),

                  // Items Table
                  if (po.isVmc) _buildVmcItemsTable(po) else _buildMgItemsTable(po),

                  // Terms, Declaration & Signatory
                  _buildTermsAndSignature(po),

                  // Bottom Footer Bar
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 4),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(top: _thick),
                    ),
                    alignment: pw.Alignment.center,
                    child: pw.Text(
                      'THIS IS COMPUTER GENERATED INVOICE HENCE SIGNATURE IS NOT REQUIRED',
                      style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _metaPair(
    String leftLabel,
    String leftValue,
    String rightLabel,
    String rightValue, {
    double height = 26,
    bool isLast = false,
    bool boldLeft = false,
    bool boldRight = false,
  }) {
    final bottom = isLast ? pw.BorderSide.none : _thick;
    return pw.SizedBox(
      height: height,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Expanded(
            flex: 48,
            child: pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(4, 2.5, 4, 2.5),
              decoration: pw.BoxDecoration(
                border: pw.Border(right: _thick, bottom: bottom),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.start,
                children: [
                  pw.Text(
                    leftLabel,
                    style: pw.TextStyle(
                      fontSize: boldLeft ? 8.5 : 7.2,
                      fontWeight: boldLeft ? pw.FontWeight.bold : pw.FontWeight.normal,
                    ),
                  ),
                  if (leftValue.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 1.5),
                      child: pw.Text(leftValue, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                    ),
                ],
              ),
            ),
          ),
          pw.Expanded(
            flex: 52,
            child: pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(4, 2.5, 4, 2.5),
              decoration: pw.BoxDecoration(
                border: pw.Border(bottom: bottom),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.start,
                children: [
                  pw.Text(
                    rightLabel,
                    style: pw.TextStyle(
                      fontSize: boldRight ? 8.5 : 7.2,
                      fontWeight: boldRight ? pw.FontWeight.bold : pw.FontWeight.normal,
                    ),
                  ),
                  if (rightValue.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 1.5),
                      child: pw.Text(rightValue, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// VMC items table with crisp white header and column-aligned subtotal row.
  static pw.Widget _buildVmcItemsTable(JobworkPoModel po) {
    const widths = <int, pw.TableColumnWidth>{
      0: pw.FixedColumnWidth(34),
      1: pw.FlexColumnWidth(4.0),
      2: pw.FixedColumnWidth(64),
      3: pw.FixedColumnWidth(58),
      4: pw.FixedColumnWidth(50),
      5: pw.FixedColumnWidth(38),
      6: pw.FixedColumnWidth(60),
    };

    const headers = ['SR NO', 'Description of Goods', 'HSN CODE', 'Quantity NOS', 'Rate', 'per', 'Amount'];

    return pw.Table(
      border: const pw.TableBorder(
        horizontalInside: _line,
        verticalInside: _line,
        bottom: _thick,
      ),
      columnWidths: widths,
      children: [
        pw.TableRow(
          children: headers
              .map((h) => _cell(h, align: pw.Alignment.center, bold: true, fontSize: 7.5, vPad: 7))
              .toList(),
        ),
        ...po.items.map((item) => pw.TableRow(children: [
              _cell('${item.srNo}', align: pw.Alignment.center, bold: true),
              _cell(item.description, align: pw.Alignment.centerLeft),
              _cell(item.hsnCode.isNotEmpty ? item.hsnCode : '998898', align: pw.Alignment.center),
              _cell('${item.nos}', align: pw.Alignment.center),
              _cell(item.rate > 0 ? item.rate.toStringAsFixed(0) : '0', align: pw.Alignment.centerRight),
              _cell(item.per.isNotEmpty ? item.per : 'NOS', align: pw.Alignment.center),
              _cell(item.total.toStringAsFixed(2), align: pw.Alignment.centerRight, bold: true),
            ])),
        // Blank spacer row
        pw.TableRow(children: List.generate(7, (_) => pw.SizedBox(height: 12))),
        // Subtotal row aligned under columns
        pw.TableRow(children: [
          _cell(''),
          _cell(''),
          _cell(''),
          _cell('${po.totalNos}.00', align: pw.Alignment.center, bold: true),
          _cell('SUB TOTAL', align: pw.Alignment.center, bold: true, fontSize: 7.2),
          _cell(''),
          _cell(po.subTotal.toStringAsFixed(2), align: pw.Alignment.centerRight, bold: true),
        ]),
      ],
    );
  }

  /// M/G, W/C & Material items table (12 columns for Material PO with WEIGHT(kg), 11 otherwise).
  static pw.Widget _buildMgItemsTable(JobworkPoModel po) {
    final isMat = po.isMaterialOrder;
    final widths = isMat
        ? const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(24), // SR NO
            1: pw.FlexColumnWidth(2.8), // DESCRIPTION
            2: pw.FixedColumnWidth(32), // THK
            3: pw.FixedColumnWidth(32), // WIDTH
            4: pw.FixedColumnWidth(36), // LENGTH
            5: pw.FixedColumnWidth(38), // GRADE
            6: pw.FixedColumnWidth(24), // NOS
            7: pw.FixedColumnWidth(38), // MILLING
            8: pw.FixedColumnWidth(41), // GRINDING
            9: pw.FixedColumnWidth(44), // WEIGHT(kg)
            10: pw.FixedColumnWidth(44), // Rate(Rs/kg)
            11: pw.FixedColumnWidth(48), // TOTAL
          }
        : const <int, pw.TableColumnWidth>{
            0: pw.FixedColumnWidth(29), // SR NO
            1: pw.FlexColumnWidth(3.1), // DESCRIPTION
            2: pw.FixedColumnWidth(38), // THK
            3: pw.FixedColumnWidth(36), // WIDTH
            4: pw.FixedColumnWidth(42), // LENGTH
            5: pw.FixedColumnWidth(44), // GRADE
            6: pw.FixedColumnWidth(28), // NOS
            7: pw.FixedColumnWidth(46), // MILLING
            8: pw.FixedColumnWidth(49), // GRINDING
            9: pw.FixedColumnWidth(42), // RATE
            10: pw.FixedColumnWidth(48), // TOTAL
          };

    final headers = [
      'SR NO',
      'DESCRIPTION',
      'THK',
      'WIDTH',
      'LENGTH',
      'GRADE',
      'NOS',
      'MILLING',
      'GRINDING',
      if (isMat) 'WEIGHT(kg)',
      isMat ? 'Rate(Rs/kg)' : 'RATE',
      'TOTAL',
    ];

    String fmtTrim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');

    return pw.Table(
      border: const pw.TableBorder(
        horizontalInside: _line,
        verticalInside: _line,
        bottom: _thick,
      ),
      columnWidths: widths,
      children: [
        // Crisp white header row
        pw.TableRow(
          children: headers
              .map((h) => _cell(h, align: pw.Alignment.center, bold: true, fontSize: isMat ? 6.5 : 7.2, vPad: 8))
              .toList(),
        ),
        // Item rows
        ...po.items.map((item) => pw.TableRow(
              children: [
                _cell('${item.srNo}', align: pw.Alignment.center, bold: true),
                _cell(item.description, align: pw.Alignment.centerLeft),
                _cell(item.thk, align: pw.Alignment.center),
                _cell(item.width, align: pw.Alignment.center),
                _cell(item.length, align: pw.Alignment.center),
                _cell(item.grade, align: pw.Alignment.center),
                _cell('${item.nos}', align: pw.Alignment.center),
                _cell(item.milling > 0 ? fmtTrim(item.milling) : '', align: pw.Alignment.centerLeft),
                _cell(item.grinding > 0 ? fmtTrim(item.grinding) : '', align: pw.Alignment.centerLeft),
                if (isMat) _cell(item.weightKg.toStringAsFixed(2), align: pw.Alignment.center),
                _cell(item.rate > 0 ? (isMat ? item.rate.toStringAsFixed(2) : item.rate.toStringAsFixed(0)) : '', align: pw.Alignment.center, bold: true),
                _cell(item.total.toStringAsFixed(isMat ? 2 : 0), align: pw.Alignment.center, bold: true),
              ],
            )),
        // Blank spacer row
        pw.TableRow(children: List.generate(headers.length, (_) => pw.SizedBox(height: 11))),
        // Subtotal row aligned directly under NOS / MILLING-GRINDING / TOTAL
        pw.TableRow(
          children: [
            _cell(''),
            _cell(''),
            _cell(''),
            _cell(''),
            _cell(''),
            _cell(''),
            _cell(po.totalNos.toStringAsFixed(2), align: pw.Alignment.center, bold: true, fontSize: 7.5),
            _cell('SUB', align: pw.Alignment.centerRight, bold: true, fontSize: 7.5),
            _cell('TOTAL', align: pw.Alignment.centerLeft, bold: true, fontSize: 7.5),
            if (isMat) _cell(''),
            _cell(''),
            _cell(po.subTotal.toStringAsFixed(2), align: pw.Alignment.centerRight, bold: true, fontSize: 7.8),
          ],
        ),
      ],
    );
  }

  /// Replaces diameter/empty-set glyphs missing from Type1 Times with WinAnsi Ø
  /// while letting Greek φ/Φ render via the Symbol fallback font.
  static String _pdfText(String text) =>
      text.replaceAll('∅', 'Ø').replaceAll('⌀', 'Ø');

  static pw.Widget _cell(
    String text, {
    pw.Alignment align = pw.Alignment.centerLeft,
    bool bold = false,
    double fontSize = 8,
    double vPad = 3,
  }) {
    return pw.Container(
      padding: pw.EdgeInsets.symmetric(horizontal: 3, vertical: vPad),
      alignment: align,
      child: pw.Text(
        _pdfText(text),
        style: pw.TextStyle(fontSize: fontSize, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
      ),
    );
  }

  static pw.Widget _buildTermsAndSignature(JobworkPoModel po) {
    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(5, 8, 8, 4),
      constraints: const pw.BoxConstraints(minHeight: 175),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Top: Terms & Conditions
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('* TERMS AND CONDITION', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 2),
              ...po.termsAndConditions.map((term) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 1.5),
                    child: pw.Text('* $term', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                  )),
              if (po.taxRate > 0) ...[
                pw.SizedBox(height: 4),
                pw.Text(
                  'CGST (${po.taxRate / 2}%): Rs. ${po.cgstAmount.toStringAsFixed(2)}   |   SGST (${po.taxRate / 2}%): Rs. ${po.sgstAmount.toStringAsFixed(2)}   |   GRAND TOTAL: Rs. ${po.grandTotal.toStringAsFixed(2)}',
                  style: const pw.TextStyle(fontSize: 7.5),
                ),
              ],
            ],
          ),

          pw.SizedBox(height: 56),

          // Bottom: Company tax IDs (left) & Authorised Signatory (right)
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text("Company's VAT TIN:", style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 2),
                  pw.Text("Company's CST No. :", style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 2),
                  pw.Text('Declaration', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text('For : ${po.companyName}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 24),
                  pw.Text('Authorised Signatory', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Future<void> printPo(JobworkPoModel po) async {
    final bytes = await generatePdf(po);
    await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: 'Jobwork_PO_${po.poNumber.replaceAll('/', '_')}',
    );
  }
}
