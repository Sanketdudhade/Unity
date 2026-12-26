import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Pure-Dart generator for BOM Excel (.xlsx) in the standardized NI-953 STD BOM format and CSV exports.
class BomExportService {
  BomExportService._();

  /// Generates a standardized, multi-section CSV string with proper escaping and UTF-8 encoding.
  static Uint8List generateBomCsv({
    required ProductModel product,
    required ProductBomModel bom,
  }) {
    final buffer = StringBuffer();

    String escape(String value) {
      if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
        return '"${value.replaceAll('"', '""')}"';
      }
      return value;
    }

    // 1. Header Information Block
    buffer.writeln('BILL OF MATERIAL');
    buffer.writeln('PROJECT:,${escape(bom.project)},TOOL NO:,${escape(bom.toolNo.isNotEmpty ? bom.toolNo : product.partCode)}');
    buffer.writeln('PART NO / REV.:,${escape(bom.partNoExtracted.isNotEmpty ? bom.partNoExtracted : product.partCode)},TOOL NAME:,${escape(bom.toolName.isNotEmpty ? bom.toolName : product.name)}');
    buffer.writeln('PART NAME:,${escape(product.name)},DESIGNED BY:,${escape(bom.designedBy)}');
    buffer.writeln('MATERIAL (SHEET):,${escape(bom.materialSheet)},DATE:,${escape(bom.date.isNotEmpty ? bom.date : DateTime.now().toString().split(' ').first)}');
    buffer.writeln('MATERIAL THICKNESS:,${escape(bom.materialThickness)},CUSTOMER:,${escape(bom.customer.isNotEmpty ? bom.customer : product.customerReference)}');
    buffer.writeln('');

    // 2. Main Manufacturing Components Section
    buffer.writeln('MAIN COMPONENTS / MACHINED PARTS');
    buffer.writeln([
      'Det No.',
      'Name of Part',
      'Qty',
      'Material',
      'Finish Height',
      'Finish Width',
      'Finish Length',
      'Row Height',
      'Row Width',
      'Row Length',
      'Material Vendor',
      'Material In',
      'Milling/Grinding',
      'Jig Boring',
      'VMC',
      'Wire Cut',
      'Hardening',
      'Assly',
      'Spare Qty',
      'Weight',
      'Remark',
      'Inventory SKU',
      'Inventory Mapping Status',
    ].map(escape).join(','));

    for (final c in bom.mainComponents) {
      buffer.writeln([
        c.detNo,
        c.nameOfPart,
        c.qty.toString(),
        c.material,
        c.finishHeight,
        c.finishWidth,
        c.finishLength,
        c.rowHeight,
        c.rowWidth,
        c.rowLength,
        c.materialVendor,
        c.materialIn,
        c.millingGrinding,
        c.jigBoring,
        c.vmc,
        c.wireCut,
        c.hardening,
        c.assly,
        c.spareQty,
        c.weight,
        c.remark,
        c.inventoryMaterialSku ?? '',
        c.mappingStatus.label,
      ].map(escape).join(','));
    }

    buffer.writeln('');

    // 3. Standard BOM List Section
    buffer.writeln('STD BOM LIST / OFF-THE-SHELF PARTS');
    buffer.writeln([
      'Det No.',
      'Name of Part',
      'Vendor / Supplier',
      'Part Code',
      'Qty',
      'Inventory SKU',
      'Inventory Mapping Status',
    ].map(escape).join(','));

    for (final s in bom.standardItems) {
      buffer.writeln([
        s.detNo,
        s.nameOfPart,
        s.vendor,
        s.partCode,
        s.qty.toString(),
        s.inventoryMaterialSku ?? '',
        s.mappingStatus.label,
      ].map(escape).join(','));
    }

    // Include UTF-8 BOM so Excel opens with proper character rendering
    final bytes = utf8.encode(buffer.toString());
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...bytes]);
  }

  /// Generates a styled Office Open XML (.xlsx) workbook formatted to the NI-953 STD BOM layout.
  static Uint8List generateBomXlsx({
    required ProductModel product,
    required ProductBomModel bom,
  }) {
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypes = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
  <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
</Types>''';
    _addFile(archive, '[Content_Types].xml', contentTypes);

    // 2. _rels/.rels
    const rootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';
    _addFile(archive, '_rels/.rels', rootRels);

    // 3. xl/_rels/workbook.xml.rels
    const wbRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
</Relationships>''';
    _addFile(archive, 'xl/_rels/workbook.xml.rels', wbRels);

    // 4. xl/workbook.xml
    const workbookXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="STD BOM" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>''';
    _addFile(archive, 'xl/workbook.xml', workbookXml);

    // 5. xl/styles.xml
    // Style indices (cellXfs):
    // 0: default (thin border, left/center)
    // 1: title bold centered (A1:H1)
    // 2: bold bordered label/header (centered)
    // 3: bold bordered left-aligned
    // 4: regular bordered centered (numeric / size cells)
    // 5: regular bordered left-aligned (description / remark)
    // 6: section banner (#C3D69B olive green, bold left)
    // 7: legend Milling Size (#00B0F0 blue, bold centered)
    // 8: legend One Side Grinding (#E46C0A orange, bold centered)
    // 9: legend Overall Grinding (#92D050 green, bold centered)
    const stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="3">
    <font><sz val="10"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><name val="Calibri"/></font>
    <font><b/><sz val="12"/><name val="Calibri"/></font>
  </fonts>
  <fills count="6">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFC3D69B"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF00B0F0"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE46C0A"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF92D050"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color auto="1"/></left>
      <right style="thin"><color auto="1"/></right>
      <top style="thin"><color auto="1"/></top>
      <bottom style="thin"><color auto="1"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="10">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="1" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
  </cellXfs>
</styleSheet>''';
    _addFile(archive, 'xl/styles.xml', stylesXml);

    // Shared Strings collector
    final List<String> sharedStrings = [];
    final Map<String, int> stringMap = {};

    int getStrIndex(String text) {
      if (stringMap.containsKey(text)) return stringMap[text]!;
      final idx = sharedStrings.length;
      sharedStrings.add(text);
      stringMap[text] = idx;
      return idx;
    }

    String xmlEscape(String text) {
      return text
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;')
          .replaceAll('"', '&quot;')
          .replaceAll("'", '&apos;');
    }

    String cellRef(int colIndex, int rowIndex) {
      String colLetter = '';
      int temp = colIndex;
      while (temp >= 0) {
        colLetter = String.fromCharCode((temp % 26) + 65) + colLetter;
        temp = (temp ~/ 26) - 1;
      }
      return '$colLetter$rowIndex';
    }

    final sheetRows = StringBuffer();
    final merges = <String>[];
    int rowNum = 1;

    void writeRow(List<dynamic> values, {List<int>? styles, int minCols = 14}) {
      final colCount = values.length > minCols ? values.length : minCols;
      sheetRows.write('<row r="$rowNum">');
      for (int c = 0; c < colCount; c++) {
        final val = c < values.length ? values[c] : '';
        final ref = cellRef(c, rowNum);
        final styleIdx = styles != null && c < styles.length ? styles[c] : 4;
        if (val is num) {
          sheetRows.write('<c r="$ref" s="$styleIdx"><v>$val</v></c>');
        } else {
          final sVal = val.toString();
          if (sVal.isNotEmpty) {
            final sIdx = getStrIndex(sVal);
            sheetRows.write('<c r="$ref" s="$styleIdx" t="s"><v>$sIdx</v></c>');
          } else {
            sheetRows.write('<c r="$ref" s="$styleIdx"/>');
          }
        }
      }
      sheetRows.write('</row>');
      rowNum++;
    }

    // Header Block (Rows 1..5, Columns A..N)
    final dateStr = bom.date.isNotEmpty ? bom.date : DateTime.now().toString().split(' ').first;
    final toolName = bom.toolName.isNotEmpty ? bom.toolName : product.name;
    final partNo = bom.partNoExtracted.isNotEmpty ? bom.partNoExtracted : product.partCode;
    final customer = bom.customer.isNotEmpty ? bom.customer : product.customerReference;

    // Row 1
    writeRow(
      ['BILL OF MATERIAL', '', '', '', '', '', '', '', 'Milling Size', '', 'One Side Grinding', '', 'Overall Grinding', ''],
      styles: [1, 1, 1, 1, 1, 1, 1, 1, 7, 7, 8, 8, 9, 9],
    );
    merges.addAll(['A1:H1', 'I1:J1', 'K1:L1', 'M1:N1']);

    // Row 2
    writeRow(
      ['TOOL NAME:-', toolName, '', '', '', 'WO. NO.', '', bom.toolNo, '', '', '', 'DATE:-$dateStr', '', ''],
      styles: [3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5, 3, 3, 3],
    );
    merges.addAll(['B2:E2', 'F2:G2', 'H2:K2', 'L2:N2']);

    // Row 3
    writeRow(
      ['PART NO :-', partNo, '', '', '', 'PROJECT NAME:', '', bom.project, '', '', '', 'ORDER DATE:-${bom.orderDate}', '', ''],
      styles: [3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5, 3, 3, 3],
    );
    merges.addAll(['B3:E3', 'F3:G3', 'H3:K3', 'L3:N3']);

    // Row 4
    final toolSizeParts = bom.toolSize
        .split(RegExp(r'\s*[xX×]\s*'))
        .where((p) => p.trim().isNotEmpty)
        .toList();
    writeRow(
      [
        'CUST NAME:-',
        customer,
        '',
        '',
        '',
        'TOOL SIZE',
        '',
        toolSizeParts.isNotEmpty ? toolSizeParts[0] : '',
        toolSizeParts.length > 1 ? toolSizeParts[1] : '',
        '',
        toolSizeParts.length > 2 ? toolSizeParts[2] : '',
        'RECEIVE DATE:-${bom.receiveDate}',
        '',
        '',
      ],
      styles: [3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 3, 3, 3],
    );
    merges.addAll(['B4:E4', 'F4:G4', 'L4:N4']);

    // Row 5
    writeRow(
      ['DESIG NAME:-', bom.designedBy, '', '', '', 'CHECKED BY:-', '', bom.checkedBy, '', '', '', 'DIE MAKER:-${bom.dieMaker}', '', ''],
      styles: [3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5, 3, 3, 3],
    );
    merges.addAll(['B5:E5', 'F5:G5', 'H5:K5', 'L5:N5']);

    // Rows 6..7: Two-row Table Header
    writeRow(
      ['Detail No.', 'Description', 'Material', 'Heat Treatment', 'Raw Material Size', '', '', 'Qty.', 'Spare Qty.', 'Weight', 'Final Sizes', '', '', 'Remark'],
      styles: List.filled(14, 2),
    );
    writeRow(
      ['', '', '', '', 'L', 'W', 'T', '', '', '', 'L', 'W', 'T', ''],
      styles: List.filled(14, 2),
    );
    merges.addAll([
      'A6:A7', 'B6:B7', 'C6:C7', 'D6:D7', 'E6:G6', 'H6:H7', 'I6:I7', 'J6:J7', 'K6:M6', 'N6:N7',
    ]);

    // Group main components by section in order of appearance
    final sectionOrder = <String>[];
    final grouped = <String, List<BomComponentItem>>{};
    for (final comp in bom.mainComponents) {
      final sec = comp.sectionName.trim().isEmpty || comp.sectionName.trim().toUpperCase() == 'GENERAL'
          ? 'DETAIL MS PLATES & CASTING'
          : comp.sectionName.trim();
      if (!grouped.containsKey(sec)) {
        sectionOrder.add(sec);
        grouped[sec] = [];
      }
      grouped[sec]!.add(comp);
    }

    const baseRowStyles = [4, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 5];
    int resolveStyle(BomComponentItem c, String key, int defaultStyle) {
      final hex = c.cellColors[key]?.toUpperCase();
      if (hex == '#FF00B0F0') return 7;
      if (hex == '#FFE46C0A') return 8;
      if (hex == '#FF92D050' || hex == '#FF00FF00') return 9;
      return defaultStyle;
    }

    for (final sec in sectionOrder) {
      final bannerRow = rowNum;
      writeRow([sec], styles: List.filled(14, 6));
      merges.add('A$bannerRow:M$bannerRow');

      for (final c in grouped[sec]!) {
        final effectiveRemark = c.remark.isNotEmpty
            ? c.remark
            : (c.materialVendor.isNotEmpty ? c.materialVendor : '');
        final styles = c.cellColors.isEmpty
            ? baseRowStyles
            : [
                resolveStyle(c, 'detNo', 4),
                resolveStyle(c, 'nameOfPart', 5),
                resolveStyle(c, 'material', 4),
                resolveStyle(c, 'hardening', 4),
                resolveStyle(c, 'rowLength', 4),
                resolveStyle(c, 'rowWidth', 4),
                resolveStyle(c, 'rowHeight', 4),
                resolveStyle(c, 'qty', 4),
                resolveStyle(c, 'spareQty', 4),
                resolveStyle(c, 'weight', 4),
                resolveStyle(c, 'finishLength', 4),
                resolveStyle(c, 'finishWidth', 4),
                resolveStyle(c, 'finishHeight', 4),
                resolveStyle(c, 'remark', 5),
              ];
        writeRow([
          int.tryParse(c.detNo) ?? c.detNo,
          c.nameOfPart,
          c.material,
          c.hardening,
          num.tryParse(c.rowLength) ?? c.rowLength,
          num.tryParse(c.rowWidth) ?? c.rowWidth,
          num.tryParse(c.rowHeight) ?? c.rowHeight,
          c.qty,
          num.tryParse(c.spareQty) ?? c.spareQty,
          num.tryParse(c.weight) ?? c.weight,
          num.tryParse(c.finishLength) ?? c.finishLength,
          num.tryParse(c.finishWidth) ?? c.finishWidth,
          num.tryParse(c.finishHeight) ?? c.finishHeight,
          effectiveRemark,
        ], styles: styles);
      }
    }

    // Standard Elements Section
    if (bom.standardItems.isNotEmpty) {
      final stdBannerRow = rowNum;
      writeRow(['STD ELEMENTS'], styles: List.filled(14, 6));
      merges.add('A$stdBannerRow:M$stdBannerRow');

      for (final s in bom.standardItems) {
        writeRow([
          int.tryParse(s.detNo) ?? s.detNo,
          s.nameOfPart,
          'STD',
          '',
          s.partCode,
          '',
          '',
          s.qty,
          '',
          '',
          '',
          '',
          '',
          s.vendor,
        ], styles: baseRowStyles);
      }
    }

    // Footer Grinding Legend Note
    rowNum++;
    final noteRow = rowNum;
    writeRow(
      ['', '', '', '', '', '', '', '', '', '', 'GREEN COLOUR FOR GRINDING FINISH', '', '', ''],
      styles: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 9, 9, 9],
    );
    merges.add('K$noteRow:N$noteRow');

    final mergeXml = merges.isEmpty
        ? ''
        : '<mergeCells count="${merges.length}">${merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>';

    final sheet1Xml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <cols>
    <col min="1" max="1" width="10" customWidth="1"/>
    <col min="2" max="2" width="26" customWidth="1"/>
    <col min="3" max="3" width="13" customWidth="1"/>
    <col min="4" max="4" width="15" customWidth="1"/>
    <col min="5" max="7" width="9" customWidth="1"/>
    <col min="8" max="8" width="8" customWidth="1"/>
    <col min="9" max="10" width="10" customWidth="1"/>
    <col min="11" max="13" width="9" customWidth="1"/>
    <col min="14" max="14" width="18" customWidth="1"/>
  </cols>
  <sheetData>
    $sheetRows
  </sheetData>
  $mergeXml
</worksheet>''';
    _addFile(archive, 'xl/worksheets/sheet1.xml', sheet1Xml);

    // 7. xl/sharedStrings.xml
    final ssBuilder = StringBuffer();
    ssBuilder.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    ssBuilder.write('<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${sharedStrings.length}" uniqueCount="${sharedStrings.length}">\n');
    for (final s in sharedStrings) {
      ssBuilder.write('  <si><t>${xmlEscape(s)}</t></si>\n');
    }
    ssBuilder.write('</sst>');
    _addFile(archive, 'xl/sharedStrings.xml', ssBuilder.toString());

    final zipEncoder = ZipEncoder();
    final output = zipEncoder.encode(archive);
    return Uint8List.fromList(output);
  }

  static void _addFile(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }
}
