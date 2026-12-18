import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/bom/data/services/bom_excel_parser.dart';
import 'package:unity/features/bom/data/services/bom_export_service.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Builds a minimal valid OpenXML .xlsx archive containing the exact NI-953 STD BOM layout & merges.
Uint8List _buildNi953SampleXlsx() {
  final archive = Archive();

  void addXml(String path, String xml) {
    final b = utf8.encode(xml);
    archive.addFile(ArchiveFile(path, b.length, b));
  }

  addXml('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''');

  addXml('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');

  addXml('xl/_rels/workbook.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
</Relationships>''');

  addXml('xl/workbook.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="NI-953 STD BOM " sheetId="1" r:id="rId1"/></sheets>
</workbook>''');

  String esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  String rowXml(int r, Map<String, String> cells) {
    final buf = StringBuffer('<row r="$r">');
    cells.forEach((col, val) {
      buf.write('<c r="$col$r" t="inlineStr"><is><t>${esc(val)}</t></is></c>');
    });
    buf.write('</row>');
    return buf.toString();
  }

  final rows = [
    rowXml(1, {'A': 'BILL OF MATERIAL ', 'I': 'Milling Size', 'K': 'One Side Grinding', 'M': 'Overall Grinding'}),
    rowXml(2, {'A': 'TOOL NAME:-', 'B': 'BLANKING TOOL', 'F': 'WO. NO. ', 'L': 'DATE:-02-10-2026'}),
    rowXml(3, {'A': 'PART NO :-', 'B': 'AZ211049_03', 'F': 'PROJECT NAME:', 'H': 'MAXIMA Z', 'L': 'ORDER DATE:-'}),
    rowXml(4, {'A': 'CUST NAME:-', 'B': 'BADVE', 'F': 'TOOL SIZE', 'H': '760', 'I': '590', 'K': '330', 'L': 'RECEIVE DATE:- '}),
    rowXml(5, {'A': 'DESIG NAME:-', 'B': 'R.S.VARMA', 'F': 'CHECKED BY:-', 'L': 'DIE MAKER:-'}),
    rowXml(6, {
      'A': 'Detail No.', 'B': 'Description', 'C': 'Material', 'D': 'Heat Treatment',
      'E': 'Raw Material Size', 'H': 'Qty.', 'I': 'Spare Qty.', 'J': 'Weight', 'K': 'Final Sizes', 'N': 'Remark',
    }),
    rowXml(7, {'E': 'L', 'F': 'W', 'G': 'T', 'K': 'L', 'L': 'W', 'M': 'T'}),
    rowXml(8, {'A': 'DETAIL  MS PLATES & CASTING '}),
    rowXml(9, {'A': '1', 'B': 'TOP PLATE', 'C': 'MS', 'E': '760', 'F': '590', 'G': '50', 'H': '1', 'K': '760', 'L': '590', 'M': '50', 'N': 'GAS CUT'}),
    rowXml(10, {'A': '2', 'B': 'BOTTOM PLATE', 'E': '760', 'F': '590', 'G': '63', 'H': '1', 'K': '760', 'L': '590', 'M': '60', 'N': 'GAS CUT'}),
    rowXml(18, {'A': '10', 'B': 'PLATE', 'E': '225', 'F': '170', 'G': '20', 'H': '1', 'K': '225', 'L': '170', 'M': '20'}),
    rowXml(19, {'A': 'DETAIL  INSERTS ( LOWER / UPPER STEEL/OTHER )'}),
    rowXml(20, {'A': '11', 'B': 'LINNER PLATE', 'C': 'EN31', 'E': '370', 'F': '40', 'G': '13', 'H': '2', 'K': '370', 'L': '38', 'M': '10'}),
    rowXml(28, {'A': 'ROUND ELEMENTS'}),
    rowXml(29, {'A': '17', 'B': 'SETTING STOPPER', 'C': 'EN-8', 'E': '∅', 'F': '40', 'G': '115', 'H': '4', 'K': '∅', 'L': '38', 'M': '112'}),
    rowXml(31, {'A': 'OTHER ELEMENTS'}),
    rowXml(32, {'A': '19', 'B': 'LIFTER', 'C': ' STD ', 'E': 'M10X40', 'H': '8'}),
    rowXml(33, {'A': 'STD ELEMENTS'}),
    rowXml(34, {'A': '20', 'B': 'GUIDE PILLAR', 'C': ' STD ', 'E': 'MYP38-200', 'H': '4', 'N': 'PAWAN STD'}),
    rowXml(35, {'A': '21', 'B': 'GUIDE PIN', 'C': 'STD', 'E': '∅', 'F': '16', 'G': '130', 'H': '4'}),
    rowXml(36, {'A': '22', 'B': 'GUIDE BUSH', 'C': 'STD', 'E': '∅', 'F': '16(ID)', 'G': '30', 'H': '8'}),
    rowXml(37, {'A': '23', 'B': 'SPRING', 'C': ' STD ', 'E': 'RED SPRING(∅40x76)', 'H': '8', 'N': 'PAWAN STD'}),
    rowXml(41, {'K': 'GREEN COLOUR FOR GRINDING FINISH'}),
    rowXml(47, {'A': 'BILL OF MATERIAL '}),
    rowXml(48, {'A': 'TOOL NAME:-', 'B': 'BLANKING TOOL', 'L': 'DATE:-02-10-2026'}),
    rowXml(52, {'A': 'Detail No.', 'B': 'Description', 'C': 'Material'}),
    rowXml(53, {'E': 'L', 'F': 'W', 'G': 'T', 'K': 'L', 'L': 'W', 'M': 'T'}),
    rowXml(55, {'A': '13', 'B': 'DIE INS 2', 'C': 'D2-IND', 'E': '170', 'F': '50', 'G': '32', 'H': '1', 'K': '164 *', 'L': '50', 'M': '32'}),
  ].join('\n');

  addXml('xl/worksheets/sheet1.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>$rows</sheetData>
  <mergeCells count="3">
    <mergeCell ref="A1:H1"/>
    <mergeCell ref="C9:C18"/>
    <mergeCell ref="A8:M8"/>
  </mergeCells>
</worksheet>''');

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('NI-953 STD BOM Format Parser & Exporter Tests', () {
    test('Parses NI-953 STD BOM format including merged Material cells, STD ELEMENTS, and page headers', () {
      final bytes = _buildNi953SampleXlsx();

      final result = BomExcelParser.parseBytes(
        bytes: bytes,
        fileName: 'NI-953 STD BOM.xlsx',
        productId: 'prod_az211049',
        productCode: 'AZ211049_03',
        productName: 'BLANKING TOOL',
        uploadedByUid: 'admin_1',
        uploadedByName: 'Admin',
      );

      expect(result.isValid, isTrue, reason: 'Errors: ${result.errors}');
      final bom = result.bom;

      // Header extraction
      expect(bom.toolName, equals('BLANKING TOOL'));
      expect(bom.partNoExtracted, equals('AZ211049_03'));
      expect(bom.customer, equals('BADVE'));
      expect(bom.designedBy, equals('R.S.VARMA'));
      expect(bom.project, equals('MAXIMA Z'));
      expect(bom.date, equals('02-10-2026'));
      expect(bom.toolSize, equals('760 × 590 × 330'));

      // Main components (Rows 9, 10, 18, 20, 29, 32, 55 = 7 items)
      expect(bom.mainComponents.length, equals(7));

      final bottomPlate = bom.mainComponents.firstWhere((c) => c.nameOfPart == 'BOTTOM PLATE');
      // Material propagated from vertical merge C9:C18!
      expect(bottomPlate.material, equals('MS'));
      expect(bottomPlate.rowLength, equals('760'));
      expect(bottomPlate.rowWidth, equals('590'));
      expect(bottomPlate.rowHeight, equals('63'));
      expect(bottomPlate.finishHeight, equals('60'));
      expect(bottomPlate.remark, equals('GAS CUT'));
      expect(bottomPlate.sectionName, contains('MS PLATES'));

      final stopper = bom.mainComponents.firstWhere((c) => c.nameOfPart == 'SETTING STOPPER');
      expect(stopper.rowLength, equals('∅'));
      expect(stopper.rowWidth, equals('40'));
      expect(stopper.rowHeight, equals('115'));
      expect(stopper.qty, equals(4));

      final dieIns2 = bom.mainComponents.firstWhere((c) => c.nameOfPart == 'DIE INS 2');
      expect(dieIns2.material, equals('D2-IND'));
      expect(dieIns2.finishLength, equals('164 *'));

      // Standard elements (Rows 34..37 = 4 items)
      expect(bom.standardItems.length, equals(4));
      final guidePillar = bom.standardItems.firstWhere((s) => s.nameOfPart == 'GUIDE PILLAR');
      expect(guidePillar.partCode, equals('MYP38-200'));
      expect(guidePillar.vendor, equals('PAWAN STD'));
      expect(guidePillar.qty, equals(4));

      final guidePin = bom.standardItems.firstWhere((s) => s.nameOfPart == 'GUIDE PIN');
      expect(guidePin.partCode, equals('∅16 × 130'));
    });

    test('Exports NI-953 STD BOM formatted .xlsx with styles/merges and round-trips cleanly', () {
      final parsed = BomExcelParser.parseBytes(
        bytes: _buildNi953SampleXlsx(),
        fileName: 'NI-953 STD BOM.xlsx',
        productId: 'prod_az211049',
        productCode: 'AZ211049_03',
        productName: 'BLANKING TOOL',
        uploadedByUid: 'admin_1',
        uploadedByName: 'Admin',
      );

      const product = ProductModel(
        id: 'prod_az211049',
        partCode: 'AZ211049_03',
        name: 'BLANKING TOOL',
        unit: 'PCS',
        customerReference: 'BADVE',
      );

      final exportedXlsx = BomExportService.generateBomXlsx(
        product: product,
        bom: parsed.bom,
      );

      // Verify ZIP structure contains styles.xml, sheet1.xml with NI-953 headers & merges
      final archive = ZipDecoder().decodeBytes(exportedXlsx);
      final sheetXml = utf8.decode(archive.findFile('xl/worksheets/sheet1.xml')!.content as List<int>);
      final ssXml = utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content as List<int>);

      expect(archive.findFile('xl/styles.xml'), isNotNull);
      expect(sheetXml, contains('<mergeCell ref="A1:H1"/>'));
      expect(sheetXml, contains('<mergeCell ref="E6:G6"/>'));
      expect(sheetXml, contains('<mergeCell ref="K6:M6"/>'));
      expect(ssXml, contains('Milling Size'));
      expect(ssXml, contains('One Side Grinding'));
      expect(ssXml, contains('Overall Grinding'));
      expect(ssXml, contains('Raw Material Size'));
      expect(ssXml, contains('Final Sizes'));
      expect(ssXml, contains('STD ELEMENTS'));

      // Round-trip re-parse
      final reParsed = BomExcelParser.parseBytes(
        bytes: exportedXlsx,
        fileName: 'exported_std.xlsx',
        productId: product.id,
        productCode: product.partCode,
        productName: product.name,
        uploadedByUid: 'admin_1',
        uploadedByName: 'Admin',
      );

      expect(reParsed.isValid, isTrue, reason: 'Round-trip errors: ${reParsed.errors}');
      expect(reParsed.bom.mainComponents.length, equals(parsed.bom.mainComponents.length));
      expect(reParsed.bom.standardItems.length, equals(parsed.bom.standardItems.length));
      expect(reParsed.bom.toolName, equals('BLANKING TOOL'));
      expect(reParsed.bom.customer, equals('BADVE'));
      expect(reParsed.bom.toolSize, equals('760 × 590 × 330'));
    });

    test('Parses top-right color legend & component cell fill colors and round-trips via export', () {
      final archive = Archive();
      void addXml(String path, String xml) {
        final b = utf8.encode(xml);
        archive.addFile(ArchiveFile(path, b.length, b));
      }

      addXml('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''');
      addXml('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
      addXml('xl/_rels/workbook.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
      addXml('xl/workbook.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="NI-953 STD BOM " sheetId="1" r:id="rId1"/></sheets>
</workbook>''');

      // Style indices: 0=none, 1=blue (#FF00B0F0), 2=orange (#FFE46C0A), 3=green (#FF92D050), 4=red (#FFC00000)
      addXml('xl/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fills count="6">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFFFFFF"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF00B0F0"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE46C0A"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF92D050"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFC00000"/></patternFill></fill>
  </fills>
  <cellXfs count="5">
    <xf fillId="1" applyFill="1"/>
    <xf fillId="2" applyFill="1"/>
    <xf fillId="3" applyFill="1"/>
    <xf fillId="4" applyFill="1"/>
    <xf fillId="5" applyFill="1"/>
  </cellXfs>
</styleSheet>''');

      addXml('xl/worksheets/sheet1.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" s="0" t="inlineStr"><is><t>BILL OF MATERIAL</t></is></c>
      <c r="I1" s="1" t="inlineStr"><is><t>Milling Size</t></is></c>
      <c r="K1" s="2" t="inlineStr"><is><t>One Side Grinding</t></is></c>
      <c r="M1" s="3" t="inlineStr"><is><t>Overall Grinding</t></is></c>
    </row>
    <row r="6">
      <c r="A6" t="inlineStr"><is><t>Detail No.</t></is></c>
      <c r="B6" t="inlineStr"><is><t>Description</t></is></c>
      <c r="C6" t="inlineStr"><is><t>Material</t></is></c>
      <c r="D6" t="inlineStr"><is><t>Heat Treatment</t></is></c>
      <c r="E6" t="inlineStr"><is><t>Raw Material Size</t></is></c>
      <c r="H6" t="inlineStr"><is><t>Qty.</t></is></c>
      <c r="I6" t="inlineStr"><is><t>Spare Qty.</t></is></c>
      <c r="J6" t="inlineStr"><is><t>Weight</t></is></c>
      <c r="K6" t="inlineStr"><is><t>Final Sizes</t></is></c>
      <c r="N6" t="inlineStr"><is><t>Remark</t></is></c>
    </row>
    <row r="7">
      <c r="E7" t="inlineStr"><is><t>L</t></is></c>
      <c r="F7" t="inlineStr"><is><t>W</t></is></c>
      <c r="G7" t="inlineStr"><is><t>T</t></is></c>
      <c r="K7" t="inlineStr"><is><t>L</t></is></c>
      <c r="L7" t="inlineStr"><is><t>W</t></is></c>
      <c r="M7" t="inlineStr"><is><t>T</t></is></c>
    </row>
    <row r="20">
      <c r="A20" s="0" t="inlineStr"><is><t>11</t></is></c>
      <c r="B20" s="0" t="inlineStr"><is><t>LINNER PLATE</t></is></c>
      <c r="C20" s="0" t="inlineStr"><is><t>EN31</t></is></c>
      <c r="E20" t="inlineStr"><is><t>370</t></is></c>
      <c r="F20" t="inlineStr"><is><t>40</t></is></c>
      <c r="G20" t="inlineStr"><is><t>13</t></is></c>
      <c r="H20" t="inlineStr"><is><t>2</t></is></c>
      <c r="K20" s="1" t="inlineStr"><is><t>370</t></is></c>
      <c r="L20" s="2" t="inlineStr"><is><t>38</t></is></c>
      <c r="M20" s="3" t="inlineStr"><is><t>10</t></is></c>
    </row>
    <row r="21">
      <c r="A21" s="0" t="inlineStr"><is><t>12</t></is></c>
      <c r="B21" s="0" t="inlineStr"><is><t>DIE INS 1</t></is></c>
      <c r="C21" s="0" t="inlineStr"><is><t>D2-IND</t></is></c>
      <c r="E21" t="inlineStr"><is><t>240</t></is></c>
      <c r="F21" t="inlineStr"><is><t>50</t></is></c>
      <c r="G21" t="inlineStr"><is><t>32</t></is></c>
      <c r="H21" t="inlineStr"><is><t>2</t></is></c>
      <c r="K21" s="3" t="inlineStr"><is><t>234</t></is></c>
      <c r="L21" s="4" t="inlineStr"><is><t>48</t></is></c>
      <c r="M21" s="3" t="inlineStr"><is><t>32</t></is></c>
    </row>
  </sheetData>
</worksheet>''');

      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final result = BomExcelParser.parseBytes(
        bytes: bytes,
        fileName: 'styled_bom.xlsx',
        productId: 'prod_1',
        productCode: 'AZ211049_03',
        productName: 'BLANKING TOOL',
        uploadedByUid: 'admin_1',
        uploadedByName: 'Admin',
      );

      expect(result.isValid, isTrue);
      expect(result.bom.colorLegend['#FF00B0F0'], equals('Milling Size'));
      expect(result.bom.colorLegend['#FFE46C0A'], equals('One Side Grinding'));
      expect(result.bom.colorLegend['#FF92D050'], equals('Overall Grinding'));

      final liner = result.bom.mainComponents.firstWhere((c) => c.nameOfPart == 'LINNER PLATE');
      expect(liner.cellColors['detNo'], isNull); // White #FFFFFFFF ignored
      expect(liner.cellColors['finishLength'], equals('#FF00B0F0'));
      expect(liner.cellColors['finishWidth'], equals('#FFE46C0A'));
      expect(liner.cellColors['finishHeight'], equals('#FF92D050'));
      expect(result.bom.describeCellColor('#FF00B0F0'), equals('Milling Size'));
      expect(result.bom.describeCellColor('#FFE46C0A'), equals('One Side Grinding'));
      expect(result.bom.describeCellColor('#FF92D050'), equals('Overall Grinding'));

      final dieIns = result.bom.mainComponents.firstWhere((c) => c.nameOfPart == 'DIE INS 1');
      expect(dieIns.cellColors['finishWidth'], equals('#FFC00000'));

      // Export and re-parse preserves standard colored cells & legend
      const product = ProductModel(
        id: 'prod_1',
        partCode: 'AZ211049_03',
        name: 'BLANKING TOOL',
        unit: 'PCS',
      );
      final exported = BomExportService.generateBomXlsx(product: product, bom: result.bom);
      final reParsed = BomExcelParser.parseBytes(
        bytes: exported,
        fileName: 'exported.xlsx',
        productId: 'prod_1',
        productCode: 'AZ211049_03',
        productName: 'BLANKING TOOL',
        uploadedByUid: 'admin_1',
        uploadedByName: 'Admin',
      );
      final reLiner = reParsed.bom.mainComponents.firstWhere((c) => c.nameOfPart == 'LINNER PLATE');
      expect(reLiner.cellColors['finishLength'], equals('#FF00B0F0'));
      expect(reLiner.cellColors['finishWidth'], equals('#FFE46C0A'));
      expect(reLiner.cellColors['finishHeight'], equals('#FF92D050'));
      expect(reParsed.bom.colorLegend['#FF00B0F0'], equals('Milling Size'));
    });
  });
}
