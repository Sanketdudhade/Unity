import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'working_status_chart_builder.dart';

/// Pure-Dart Excel (.xlsx) generator mirroring Unity's "WORKING STATUS CHART" whiteboard
/// with a second actionable "Pending Tasks" sheet.
class WorkingStatusChartExcelService {
  WorkingStatusChartExcelService._();

  static final RegExp _illegalXmlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  static String buildFilename({DateTime? timestamp}) {
    final ts = timestamp ?? DateTime.now();
    final dateTag =
        '${ts.year}${ts.month.toString().padLeft(2, '0')}${ts.day.toString().padLeft(2, '0')}';
    return 'Working_Status_Chart_$dateTag.xlsx';
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll(_illegalXmlChars, '')
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _colLetter(int colIndex) {
    var temp = colIndex;
    var col = '';
    while (temp >= 0) {
      col = String.fromCharCode((temp % 26) + 65) + col;
      temp = (temp ~/ 26) - 1;
    }
    return col;
  }

  // Style indices defined in xl/styles.xml:
  // 0 = normal bordered cell
  // 1 = title banner (bold 14pt white on dark slate #142238)
  // 2 = table header (bold 9pt white on teal #0F766E, wrapped centered)
  // 3 = completed cell (✓ green text on soft green #DCFCE7)
  // 4 = in-progress cell (◐ blue text on soft blue #DBEAFE)
  // 5 = pending approval cell (? amber text on soft amber #FEF3C7)
  // 6 = blocked / rework cell (! red text on soft red #FEE2E2)
  // 7 = assigned cell (• slate text on soft slate #F1F5F9)
  // 8 = N/A cell (- muted gray on #F8FAFC)
  // 9 = text left-aligned bordered cell
  static int _styleForCell(WorkingCellState state) => switch (state) {
        WorkingCellState.completed => 3,
        WorkingCellState.inProgress => 4,
        WorkingCellState.pendingApproval => 5,
        WorkingCellState.blockedOrRework => 6,
        WorkingCellState.assigned => 7,
        WorkingCellState.notApplicable => 8,
        WorkingCellState.notStarted => 0,
      };

  static Uint8List generateXlsx(WorkingStatusChartData data, {DateTime? generatedAt}) {
    final ts = generatedAt ?? DateTime.now();
    final archive = Archive();
    final sharedStrings = <String>[];
    final stringMap = <String, int>{};

    int getStrIndex(String text) {
      final cleaned = text.replaceAll(_illegalXmlChars, '');
      final existing = stringMap[cleaned];
      if (existing != null) return existing;
      final idx = sharedStrings.length;
      sharedStrings.add(cleaned);
      stringMap[cleaned] = idx;
      return idx;
    }

    // 1. [Content_Types].xml
    _addText(
      archive,
      '[Content_Types].xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
  <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''',
    );

    // 2. _rels/.rels
    _addText(
      archive,
      '_rels/.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''',
    );

    // 3. xl/_rels/workbook.xml.rels
    _addText(
      archive,
      'xl/_rels/workbook.xml.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
</Relationships>''',
    );

    // 4. xl/workbook.xml
    _addText(
      archive,
      'xl/workbook.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Working Status Chart" sheetId="1" r:id="rId1"/>
    <sheet name="Pending Tasks" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>''',
    );

    // 5. xl/styles.xml
    _addText(
      archive,
      'xl/styles.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="7">
    <font><sz val="10"/><name val="Calibri"/></font>
    <font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="9"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF166534"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF1D4ED8"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF92400E"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF991B1B"/><name val="Calibri"/></font>
  </fonts>
  <fills count="9">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF142238"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFDCFCE7"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFDBEAFE"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF3C7"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEE2E2"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFCBD5E1"/></left>
      <right style="thin"><color rgb="FFCBD5E1"/></right>
      <top style="thin"><color rgb="FFCBD5E1"/></top>
      <bottom style="thin"><color rgb="FFCBD5E1"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="10">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="3" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="5" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="6" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="8" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="8" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
  </cellXfs>
</styleSheet>''',
    );

    // 6. Sheet 1: Working Status Chart Matrix
    final chartHeaders = <String>[
      'SR. NO',
      'UT NO',
      'PART NO.',
      'TOOL NAME',
      ...WorkingStatusColumn.values.map((c) => c.label),
      'PENDING TASKS',
      'REMARK',
    ];
    final lastCol = _colLetter(chartHeaders.length - 1);

    final s1 = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<sheetViews><sheetView workbookViewId="0"><pane xSplit="4" ySplit="2" topLeftCell="E3" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>')
      ..write('<cols>')
      ..write('<col min="1" max="1" width="7" customWidth="1"/>')
      ..write('<col min="2" max="2" width="14" customWidth="1"/>')
      ..write('<col min="3" max="3" width="22" customWidth="1"/>')
      ..write('<col min="4" max="4" width="24" customWidth="1"/>')
      ..write('<col min="5" max="${4 + WorkingStatusColumn.values.length}" width="8.5" customWidth="1"/>')
      ..write('<col min="${5 + WorkingStatusColumn.values.length}" max="${5 + WorkingStatusColumn.values.length}" width="28" customWidth="1"/>')
      ..write('<col min="${6 + WorkingStatusColumn.values.length}" max="${6 + WorkingStatusColumn.values.length}" width="26" customWidth="1"/>')
      ..write('</cols>')
      ..write('<sheetData>');

    // Title row (Row 1)
    final titleText =
        'WORKING STATUS CHART — UNITY ENGINEERS (Generated ${FactoryDateUtils.formatFactoryDateTime(ts)})';
    s1.write('<row r="1" ht="28" customHeight="1">');
    s1.write('<c r="A1" s="1" t="s"><v>${getStrIndex(titleText)}</v></c>');
    for (int c = 1; c < chartHeaders.length; c++) {
      s1.write('<c r="${_colLetter(c)}1" s="1"/>');
    }
    s1.write('</row>');

    // Header row (Row 2)
    s1.write('<row r="2" ht="36" customHeight="1">');
    for (int c = 0; c < chartHeaders.length; c++) {
      s1.write('<c r="${_colLetter(c)}2" s="2" t="s"><v>${getStrIndex(chartHeaders[c])}</v></c>');
    }
    s1.write('</row>');

    // Data rows
    int r = 3;
    for (final row in data.rows) {
      s1.write('<row r="$r" ht="22" customHeight="1">');
      s1.write('<c r="A$r" s="0" t="s"><v>${getStrIndex(row.srNo.toString().padLeft(2, '0'))}</v></c>');
      s1.write('<c r="B$r" s="9" t="s"><v>${getStrIndex(row.utNo)}</v></c>');
      s1.write('<c r="C$r" s="9" t="s"><v>${getStrIndex(row.partNo)}</v></c>');
      s1.write('<c r="D$r" s="9" t="s"><v>${getStrIndex(row.toolName)}</v></c>');

      int c = 4;
      for (final col in WorkingStatusColumn.values) {
        final cell = row.cells[col]!;
        final style = _styleForCell(cell.state);
        if (cell.symbol.isNotEmpty) {
          s1.write('<c r="${_colLetter(c)}$r" s="$style" t="s"><v>${getStrIndex(cell.symbol)}</v></c>');
        } else {
          s1.write('<c r="${_colLetter(c)}$r" s="$style"/>');
        }
        c++;
      }

      s1.write('<c r="${_colLetter(c)}$r" s="9" t="s"><v>${getStrIndex(row.pendingTasksSummary)}</v></c>');
      c++;
      s1.write('<c r="${_colLetter(c)}$r" s="9" t="s"><v>${getStrIndex(row.remark)}</v></c>');
      s1.write('</row>');
      r++;
    }

    // Legend row
    r++;
    final legend = 'LEGEND:  ✓ Completed   |   ◐ In Progress   |   ? Pending Approval   |   ! Blocked / Rework   |   • Assigned (Pending)   |   - Not Applicable';
    s1.write('<row r="$r" ht="20" customHeight="1">');
    s1.write('<c r="A$r" s="7" t="s"><v>${getStrIndex(legend)}</v></c>');
    for (int c = 1; c < chartHeaders.length; c++) {
      s1.write('<c r="${_colLetter(c)}$r" s="7"/>');
    }
    s1.write('</row>');

    s1
      ..write('</sheetData>')
      ..write('<mergeCells count="2"><mergeCell ref="A1:${lastCol}1"/><mergeCell ref="A$r:$lastCol$r"/></mergeCells>')
      ..write('<pageSetup orientation="landscape" fitToWidth="1" fitToHeight="0"/>')
      ..write('</worksheet>');
    _addText(archive, 'xl/worksheets/sheet1.xml', s1.toString());

    // 7. Sheet 2: Pending Tasks Checklist
    const pendingHeaders = [
      'SR. NO',
      'UT NO',
      'PART NO.',
      'TOOL NAME',
      'WORKFLOW',
      'STEP #',
      'PENDING STAGE',
      'ASSIGNED OPERATOR(S)',
      'STATUS',
      'PLANNED END',
      'OVERDUE',
      'REMARK / REASON',
    ];
    final lastPendingCol = _colLetter(pendingHeaders.length - 1);

    final s2 = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<sheetViews><sheetView workbookViewId="0"><pane ySplit="2" topLeftCell="A3" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
      ..write('<cols>')
      ..write('<col min="1" max="1" width="7" customWidth="1"/>')
      ..write('<col min="2" max="2" width="14" customWidth="1"/>')
      ..write('<col min="3" max="3" width="22" customWidth="1"/>')
      ..write('<col min="4" max="4" width="24" customWidth="1"/>')
      ..write('<col min="5" max="5" width="13" customWidth="1"/>')
      ..write('<col min="6" max="6" width="8" customWidth="1"/>')
      ..write('<col min="7" max="7" width="24" customWidth="1"/>')
      ..write('<col min="8" max="8" width="22" customWidth="1"/>')
      ..write('<col min="9" max="9" width="18" customWidth="1"/>')
      ..write('<col min="10" max="10" width="14" customWidth="1"/>')
      ..write('<col min="11" max="11" width="10" customWidth="1"/>')
      ..write('<col min="12" max="12" width="32" customWidth="1"/>')
      ..write('</cols>')
      ..write('<sheetData>');

    s2.write('<row r="1" ht="26" customHeight="1">');
    s2.write('<c r="A1" s="1" t="s"><v>${getStrIndex('PENDING TASKS — ${data.pendingTasks.length} OPEN STAGES')}</v></c>');
    for (int c = 1; c < pendingHeaders.length; c++) {
      s2.write('<c r="${_colLetter(c)}1" s="1"/>');
    }
    s2.write('</row>');

    s2.write('<row r="2" ht="28" customHeight="1">');
    for (int c = 0; c < pendingHeaders.length; c++) {
      s2.write('<c r="${_colLetter(c)}2" s="2" t="s"><v>${getStrIndex(pendingHeaders[c])}</v></c>');
    }
    s2.write('</row>');

    int pr = 3;
    for (final task in data.pendingTasks) {
      final statusStyle = task.isBlockedOrRework
          ? 6
          : (task.isPendingApproval ? 5 : (task.isInProgress ? 4 : 7));
      final vals = <String>[
        task.srNo.toString().padLeft(2, '0'),
        task.utNo,
        task.partNo,
        task.toolName,
        task.productionType,
        '${task.sequence}',
        task.stageName,
        task.assignedOperators,
        task.status.replaceAll('_', ' '),
        task.plannedEndDate != null ? FactoryDateUtils.formatFactoryDate(task.plannedEndDate!) : '-',
        task.isOverdue ? 'YES' : 'NO',
        task.remark,
      ];
      s2.write('<row r="$pr" ht="21" customHeight="1">');
      for (int c = 0; c < vals.length; c++) {
        final s = c == 8
            ? statusStyle
            : (c == 10 && task.isOverdue ? 6 : (c == 0 || c == 5 || c == 9 || c == 10 ? 0 : 9));
        s2.write('<c r="${_colLetter(c)}$pr" s="$s" t="s"><v>${getStrIndex(vals[c])}</v></c>');
      }
      s2.write('</row>');
      pr++;
    }

    s2
      ..write('</sheetData>')
      ..write('<mergeCells count="1"><mergeCell ref="A1:${lastPendingCol}1"/></mergeCells>')
      ..write('<pageSetup orientation="landscape" fitToWidth="1" fitToHeight="0"/>')
      ..write('</worksheet>');
    _addText(archive, 'xl/worksheets/sheet2.xml', s2.toString());

    // 8. xl/sharedStrings.xml
    final sst = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'count="${sharedStrings.length}" uniqueCount="${sharedStrings.length}">',
      );
    for (final s in sharedStrings) {
      sst.write('<si><t xml:space="preserve">${_escapeXml(s)}</t></si>');
    }
    sst.write('</sst>');
    _addText(archive, 'xl/sharedStrings.xml', sst.toString());

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static void _addText(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }
}
