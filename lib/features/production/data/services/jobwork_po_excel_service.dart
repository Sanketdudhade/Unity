import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import '../models/jobwork_po_model.dart';
import '../models/jobwork_vendor.dart';

/// Service creating standard Excel (.xlsx) documents replicating the reference M/G and VMC Purchase Orders.
class JobworkPoExcelService {
  JobworkPoExcelService._();

  static Uint8List generateXlsx(JobworkPoModel po) {
    final archive = Archive();
    final area = po.usesAreaPricing && po.items.isNotEmpty;
    _addFile(archive, 'xl/styles.xml', _styles);
    if (area) {
      _addFile(archive, 'xl/worksheets/sheet2.xml', _rateSheet(po.mgRates));
    }

    // 1. [Content_Types].xml
    final contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
  ${area ? '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' : ''}
</Types>''';
    _addFile(archive, '[Content_Types].xml', contentTypesXml);

    // 2. _rels/.rels
    const rootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';
    _addFile(archive, '_rels/.rels', rootRels);

    // 3. xl/_rels/workbook.xml.rels
    final wbRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
  <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  ${area ? '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>' : ''}
</Relationships>''';
    _addFile(archive, 'xl/_rels/workbook.xml.rels', wbRels);

    // 4. xl/workbook.xml
    final sheetName = po.isVmc
        ? 'PURCHASE ORDER'
        : (po.isWireCut
            ? 'W-C JOBWORK PO'
            : (po.isMaterialOrder ? 'MATERIAL PO' : 'M-G JOBWORK PO'));
    final workbookXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="$sheetName" sheetId="1" r:id="rId1"/>
    ${area ? '<sheet name="Rates" sheetId="2" r:id="rId3"/>' : ''}
  </sheets>
  ${area ? '<calcPr calcMode="auto" fullCalcOnLoad="1"/>' : ''}
</workbook>''';
    _addFile(archive, 'xl/workbook.xml', workbookXml);

    // Shared Strings collector
    final List<String> sharedStrings = [];
    final Map<String, int> stringMap = {};

    int getOrAddString(String text) {
      if (stringMap.containsKey(text)) return stringMap[text]!;
      final idx = sharedStrings.length;
      sharedStrings.add(text);
      stringMap[text] = idx;
      return idx;
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(po.date);

    // 5. xl/worksheets/sheet1.xml
    final sb = StringBuffer();
    sb.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    sb.writeln('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    if (area) {
      sb.writeln('<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>');
      sb.writeln('<sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>');
      sb.writeln('<cols><col min="1" max="1" width="3" customWidth="1"/>'
          '<col min="2" max="2" width="10" customWidth="1"/>'
          '<col min="3" max="3" width="30" customWidth="1"/>'
          '<col min="4" max="7" width="14" customWidth="1"/>'
          '<col min="8" max="8" width="10" customWidth="1"/>'
          '<col min="9" max="12" width="16" customWidth="1"/></cols>');
    } else {
      sb.writeln('<cols><col min="2" max="2" width="12" customWidth="1"/>'
          '<col min="3" max="3" width="36" customWidth="1"/>'
          '<col min="4" max="12" width="15" customWidth="1"/></cols>');
    }
    sb.writeln('  <sheetData>');

    int r = 1;

    void writeEmptyRow() {
      sb.writeln('    <row r="$r"/>');
      r++;
    }

    void writeStringCell(String col, String val, {int style = 0}) {
      final sIdx = getOrAddString(val);
      final attr = style != 0 ? ' s="$style"' : '';
      sb.writeln('      <c r="$col$r" t="s"$attr><v>$sIdx</v></c>');
    }

    // Keep the existing three address rows so the table and its formulas
    // stay in place. Excel cannot auto-fit merged cells.
    final address = po.companyAddress.trim().replaceAll(RegExp(r'\r\n?'), '\n');
    final lines = address.split('\n').fold<int>(
      0, (count, line) => count + (line.isEmpty ? 1 : (line.length / 36).ceil()),
    );
    final rowHeight = ((lines * 18 + 6) / 3).ceil().clamp(18, 409);
    void startAddressRow({bool first = false}) {
      sb.writeln('    <row r="$r" ht="$rowHeight" customHeight="1">');
      if (first) writeStringCell('B', address, style: 5);
    }

    void writeNumCell(String col, num val, {String? formula, int style = 0}) {
      final attr = area && style != 0 ? ' s="$style"' : '';
      final expression = formula == null ? '' : '<f>${_escapeXml(formula)}</f>';
      sb.writeln('      <c r="$col$r"$attr>$expression<v>$val</v></c>');
    }

    if (po.isVmc) {
      // VMC layout based on PO_VMC.xlsx
      writeEmptyRow(); // 1
      writeEmptyRow(); // 2
      writeEmptyRow(); // 3

      // Row 4: Title
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'PURCHASE ORDER');
      sb.writeln('    </row>');
      r++;

      // Row 5: PO No & Dated
      sb.writeln('    <row r="$r">');
      writeStringCell('D', 'Po No :${po.poNumber}');
      writeStringCell('H', 'Dated');
      sb.writeln('    </row>');
      r++;

      // Row 6: Company & Date Value
      sb.writeln('    <row r="$r">');
      writeStringCell('B', po.companyName);
      writeStringCell('H', dateStr);
      sb.writeln('    </row>');
      r++;

      // Row 7: Delivery Note & Terms
      startAddressRow(first: true);
      writeStringCell('D', 'Delivery Note');
      writeStringCell('H', 'Mode/Terms of Payment');
      sb.writeln('    </row>');
      r++;

      // Row 8: Continuation of the address.
      startAddressRow();
      sb.writeln('    </row>');
      r++;

      // Row 9: Supplier's Ref & Other Ref
      startAddressRow();
      writeStringCell('D', "Supplier's Ref.");
      writeStringCell('H', 'Other Reference(s)');
      sb.writeln('    </row>');
      r++;

      // Row 10: Email
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'E-mail : ${po.companyEmail}');
      if (po.suppliersRef.isNotEmpty) writeStringCell('D', po.suppliersRef);
      if (po.otherReference.isNotEmpty) writeStringCell('H', po.otherReference);
      sb.writeln('    </row>');
      r++;

      // Row 11: GSTIN & Destination
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'GSTIN/UIN');
      writeStringCell('C', po.companyGstin);
      writeStringCell('D', 'Despatch through');
      writeStringCell('H', 'Destination');
      sb.writeln('    </row>');
      r++;

      // Row 12
      sb.writeln('    <row r="$r">');
      if (po.dispatchedThrough.isNotEmpty) writeStringCell('D', po.dispatchedThrough);
      if (po.destination.isNotEmpty) writeStringCell('H', po.destination);
      sb.writeln('    </row>');
      r++;

      writeEmptyRow(); // 13

      // Row 14: To, Vendor Name
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'To,');
      writeStringCell('C', po.vendorName);
      sb.writeln('    </row>');
      r++;

      // Row 15: Vendor Address line 1 & Port of Loading / Discharge
      sb.writeln('    <row r="$r">');
      writeStringCell('C', po.vendorAddress);
      writeStringCell('D', 'City/Port of Loading');
      writeStringCell('H', 'City/Port of Discharge');
      sb.writeln('    </row>');
      r++;

      // Row 16: City
      sb.writeln('    <row r="$r">');
      if (po.cityPortLoading.isNotEmpty) writeStringCell('D', po.cityPortLoading);
      if (po.cityPortDischarge.isNotEmpty) writeStringCell('H', po.cityPortDischarge);
      sb.writeln('    </row>');
      r++;

      // Row 17: Country
      sb.writeln('    <row r="$r">');
      sb.writeln('    </row>');
      r++;

      // Row 18: Vendor GSTIN
      sb.writeln('    <row r="$r">');
      if (po.vendorGstin.isNotEmpty) writeStringCell('C', 'GSTIN ${po.vendorGstin}');
      sb.writeln('    </row>');
      r++;

      writeEmptyRow(); // 19
      writeEmptyRow(); // 20

      // Row 21: Table Header
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'SR NO');
      writeStringCell('C', 'Description of Goods');
      writeStringCell('D', 'HSN CODE');
      writeStringCell('E', 'Quantity           NOS');
      writeStringCell('F', 'Rate');
      writeStringCell('G', 'per');
      writeStringCell('H', 'Amount');
      sb.writeln('    </row>');
      r++;

      // Rows 22+: Table Data
      for (final it in po.items) {
        sb.writeln('    <row r="$r">');
        writeNumCell('B', it.srNo);
        writeStringCell('C', it.description);
        writeStringCell('D', it.hsnCode.isNotEmpty ? it.hsnCode : '998898');
        writeNumCell('E', it.nos);
        writeNumCell('F', it.rate);
        writeStringCell('G', it.per.isNotEmpty ? it.per : 'NOS');
        writeNumCell('H', it.total);
        sb.writeln('    </row>');
        r++;
      }

      writeEmptyRow();

      // TOTAL Row
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'TOTAL');
      writeNumCell('H', po.subTotal);
      sb.writeln('    </row>');
      r++;

      // E. & O.E
      sb.writeln('    <row r="$r">');
      writeStringCell('H', 'E. & O.E');
      sb.writeln('    </row>');
      r++;

      writeEmptyRow();
      writeEmptyRow();

      // Terms & Conditions
      sb.writeln('    <row r="$r">');
      writeStringCell('C', 'TERMS AND CONDITION');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', '*');
      writeStringCell('C', po.paymentTerms.isNotEmpty ? po.paymentTerms : 'PAYMENT =90 DAYS');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', '1');
      writeStringCell('C', 'DELIVERY PERIOD AS PER DISCUSS');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', '2');
      writeStringCell('C', 'TAXES - AS A APPLICABLE  18%                                           (C GST & S GST )');
      sb.writeln('    </row>');
      r++;

      writeEmptyRow();
      writeEmptyRow();

      // Footer
      sb.writeln('    <row r="$r">');
      writeStringCell('B', "Company's VAT TIN:");
      writeStringCell('G', 'For : ${po.companyName}');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', "Company's CST No. :");
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'Declaration');
      writeStringCell('G', '              Authorised Signatory');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'THIS IS A COMPUTER GENERATED PURCHASE ORDER. NO SIGNATURE IS REQUIRED.');
      sb.writeln('    </row>');
      r++;
    } else {
      // M/G layout based on PO_M&G.xlsx
      writeEmptyRow();

      // Row 2: Title
      sb.writeln('    <row r="$r">');
      writeStringCell('B', po.isWireCut ? 'W/C  JOBWORK PO' : (po.isMaterialOrder ? 'MATERIAL  PO' : 'M/G  JOBWORK PO'), style: 4);
      sb.writeln('    </row>');
      r++;

      // Row 3: PO Number & Date
      sb.writeln('    <row r="$r">');
      writeStringCell('F', 'Po No :${po.poNumber}');
      writeStringCell('I', 'Dated');
      writeStringCell('K', dateStr);
      sb.writeln('    </row>');
      r++;

      // Row 4: Company Name
      sb.writeln('    <row r="$r">');
      writeStringCell('B', po.companyName);
      sb.writeln('    </row>');
      r++;

      // Row 5: Address line 1 & Delivery note
      startAddressRow(first: true);
      writeStringCell('E', 'Delivery Note');
      writeStringCell('F', po.deliveryNote);
      writeStringCell('H', 'Mode/Terms of Payment');
      writeStringCell('K', po.paymentTerms);
      sb.writeln('    </row>');
      r++;

      // Row 6: Address line 2 & Supplier Ref
      startAddressRow();
      writeStringCell('E', "Supplier's Ref.");
      writeStringCell('H', po.suppliersRef);
      sb.writeln('    </row>');
      r++;

      // Row 7: Address line 3
      startAddressRow();
      writeStringCell('E', 'Dispatched Through');
      writeStringCell('H', po.dispatchedThrough.isNotEmpty ? po.dispatchedThrough : '-');
      sb.writeln('    </row>');
      r++;

      // Row 8: Email & GSTIN
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'E-mail : ${po.companyEmail}');
      sb.writeln('    </row>');
      r++;

      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'GSTIN/UIN : ${po.companyGstin}');
      writeStringCell('G', 'City/Port of Discharge');
      writeStringCell('I', po.destination);
      sb.writeln('    </row>');
      r++;

      writeEmptyRow();

      // Row 11: Vendor "To,"
      sb.writeln('    <row r="$r">');
      writeStringCell('B', 'To,');
      writeStringCell('C', po.vendorName);
      sb.writeln('    </row>');
      r++;

      if (po.vendorAddress.isNotEmpty) {
        sb.writeln('    <row r="$r">');
        writeStringCell('C', po.vendorAddress);
        sb.writeln('    </row>');
        r++;
      }

      if (po.vendorGstin.isNotEmpty) {
        sb.writeln('    <row r="$r">');
        writeStringCell('C', po.vendorGstin);
        sb.writeln('    </row>');
        r++;
      }

      writeEmptyRow();

      // Table Header
      final isMat = po.isMaterialOrder;
      final totalCol = isMat ? 'M' : 'L';
      sb.writeln('    <row r="$r">');
      final headers = [
        'SR NO',
        'DESCRIPTION',
        'THICKNESS',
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
      for (var i = 0; i < headers.length; i++) {
        writeStringCell(String.fromCharCode(66 + i), headers[i], style: 2);
      }
      sb.writeln('    </row>');
      r++;

      // Table Data Rows
      final first = r;
      for (final it in po.items) {
        sb.writeln('    <row r="$r">');
        writeNumCell('B', it.srNo);
        writeStringCell('C', it.description);
        writeStringCell('D', it.thk);
        if (area) {
          final width = double.tryParse(it.width.trim());
          final length = double.tryParse(it.length.trim());
          if (width != null && width.isFinite) {
            writeNumCell('E', width, style: 3);
          } else {
            writeStringCell('E', it.width, style: 3);
          }
          if (length != null && length.isFinite) {
            writeNumCell('F', length, style: 3);
          } else {
            writeStringCell('F', it.length, style: 3);
          }
          writeStringCell('G', MgRate.normalize(it.grade), style: 3);
          writeNumCell('H', it.nos, style: 3);
          final hasDims = width != null && length != null && width > 0 && length > 0;
          final end = po.mgRates.length + 1;
          final grades = 'Rates!\$A\$2:\$A\$$end';
          final grade = 'SUBSTITUTE(UPPER(TRIM(G$r))," ","")';
          for (final op in [('I','B',it.milling), ('J','C',it.grinding)]) {
            if (!hasDims && it.rateOverridden) {
              writeNumCell(op.$1, op.$3, style: 1);
              continue;
            }
            final column = op.$2;
            final factors = 'Rates!\$$column\$2:\$$column\$$end';
            // Use a single exact match when configured; otherwise non-MS grades default to 0.004.
            final matched = 'SUMPRODUCT(--($grades=$grade),--ISNUMBER($factors))=1';
            final factor = 'IF($matched,SUMPRODUCT(--($grades=$grade),$factors),${MgRate.otherDefault})';
            final valid = 'AND(ISNUMBER(E$r),ISNUMBER(F$r),E$r>0,F$r>0,$grade<>"",IF($matched,$factor>=0,$grade<>"MS"))';
            writeNumCell(op.$1, op.$3, style: 1, formula: 'IF($valid,E$r*F$r*$factor,NA())');
          }
          // A formula on an overridden row would erase its price on Excel recalculation.
          writeNumCell('K', it.rate,
              style: it.rateOverridden ? 6 : 1,
              formula: it.rateOverridden ? null : 'I$r+J$r');
          writeNumCell('L', it.total, style: 1,
            formula: 'IF(AND(ISNUMBER(H$r),H$r>0,INT(H$r)=H$r,ISNUMBER(K$r),K$r>0),ROUND(K$r*H$r,2),NA())');
        } else {
          writeStringCell('E', it.width);
          writeStringCell('F', it.length);
          writeStringCell('G', it.grade);
          writeNumCell('H', it.nos);
          writeNumCell('I', it.milling);
          writeNumCell('J', it.grinding);
          if (isMat) {
            writeNumCell('K', double.parse(it.weightKg.toStringAsFixed(2)));
            writeNumCell('L', it.rate);
            writeNumCell('M', it.total);
          } else {
            writeNumCell('K', it.rate);
            writeNumCell('L', it.total);
          }
        }
        sb.writeln('    </row>');
        r++;
      }

      writeEmptyRow();

      // Subtotal Row
      final subtotalRow = r;
      final last = r - 2;
      sb.writeln('    <row r="$r">');
      writeNumCell('H', po.totalNos, formula: area ? 'SUM(H$first:H$last)' : null);
      writeStringCell('I', 'SUB TOTAL', style: 4);
      writeNumCell(totalCol, po.subTotal, style: 1, formula: area ? 'ROUND(SUM(L$first:L$last),2)' : null);
      sb.writeln('    </row>');
      r++;

      if (area && po.taxRate > 0) {
        for (final tax in [('CGST', po.cgstAmount), ('SGST', po.sgstAmount)]) {
          sb.writeln('<row r="$r">');
          writeStringCell('I', '${tax.$1} (${po.taxRate / 2}%)');
          writeNumCell('L', tax.$2, style: 1, formula: 'ROUND(L$subtotalRow*${po.taxRate / 2}%,2)');
          sb.writeln('</row>');
          r++;
        }
        sb.writeln('<row r="$r">');
        writeStringCell('I', 'GRAND TOTAL', style: 4);
        writeNumCell('L', po.grandTotal, style: 1, formula: 'ROUND(SUM(L$subtotalRow:L${r-1}),2)');
        sb.writeln('</row>');
        r++;
      } else if (po.taxRate > 0) {
        sb.writeln('    <row r="$r">');
        writeStringCell('I', 'TAX (18%)');
        writeNumCell(totalCol, po.cgstAmount + po.sgstAmount);
        sb.writeln('    </row>');
        r++;

        sb.writeln('    <row r="$r">');
        writeStringCell('I', 'GRAND TOTAL');
        writeNumCell(totalCol, po.grandTotal);
        sb.writeln('    </row>');
        r++;
      }

      writeEmptyRow();

      // Terms
      for (final term in po.termsAndConditions) {
        sb.writeln('    <row r="$r">');
        writeStringCell('B', '* $term');
        sb.writeln('    </row>');
        r++;
      }

      writeEmptyRow();
      sb.writeln('    <row r="$r">');
      writeStringCell('I', 'For : ${po.companyName}');
      sb.writeln('    </row>');
      r++;
      sb.writeln('    <row r="$r">');
      writeStringCell('I', 'Authorised Signatory');
      sb.writeln('    </row>');
      r++;
      if (area) {
        sb.writeln('<row r="$r">');
        writeStringCell('B', 'THIS IS A COMPUTER GENERATED PURCHASE ORDER. NO SIGNATURE IS REQUIRED.');
        sb.writeln('</row>');
      }
    }

    sb.writeln('  </sheetData>');
    final addressRange = po.isVmc ? 'B7:C9' : 'B5:D7';
    sb.writeln('<mergeCells count="1"><mergeCell ref="$addressRange"/></mergeCells>');
    if (area) {
      sb.writeln('<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>');
    }
    sb.writeln('</worksheet>');

    _addFile(archive, 'xl/worksheets/sheet1.xml', sb.toString());

    // 6. xl/sharedStrings.xml
    final ss = StringBuffer();
    ss.writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    ss.writeln('<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${sharedStrings.length}" uniqueCount="${sharedStrings.length}">');
    for (final str in sharedStrings) {
      final escaped = _escapeXml(str);
      ss.writeln('  <si><t>$escaped</t></si>');
    }
    ss.writeln('</sst>');
    _addFile(archive, 'xl/sharedStrings.xml', ss.toString());

    final zipEncoder = ZipEncoder();
    final encodedBytes = zipEncoder.encode(archive);
    return Uint8List.fromList(encodedBytes);
  }

  static String _rateSheet(List<MgRate> rates) {
    final xml = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<cols><col min="1" max="3" width="24" customWidth="1"/></cols><sheetData>');
    void label(String cell, String text, int style) {
      xml.write('<c r="$cell" s="$style" t="inlineStr"><is><t>${_escapeXml(text)}</t></is></c>');
    }
    xml.write('<row r="1">');
    label('A1', 'GRADE', 2);
    label('B1', 'MILLING (Rs/mm²)', 2);
    label('C1', 'GRINDING (Rs/mm²)', 2);
    xml.write('</row>');
    for (final (index, rate) in rates.indexed) {
      final r = index + 2;
      xml.write('<row r="$r">');
      label('A$r', MgRate.normalize(rate.grade), 3);
      xml.write('<c r="B$r" s="3"><v>${rate.milling}</v></c>'
          '<c r="C$r" s="3"><v>${rate.grinding}</v></c></row>');
    }
    final note = rates.length + 3;
    xml.write('<row r="$note">');
    label('A$note', 'Edit blue cells to change this workbook only. Use one row per grade.', 0);
    xml.write('</row></sheetData></worksheet>');
    return xml.toString();
  }

  static const _styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="4">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><sz val="11"/><color rgb="FF174EA6"/><name val="Calibri"/></font>
    <font><b/><sz val="12"/><color rgb="FF115E59"/><name val="Calibri"/></font>
  </fonts>
  <fills count="4">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF115E59"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFEFF6FF"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="1"><border/></borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="7">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
    <xf numFmtId="0" fontId="2" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1">
      <alignment wrapText="1" vertical="center"/>
    </xf>
    <xf numFmtId="4" fontId="2" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1"/>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';

  static void _addFile(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
