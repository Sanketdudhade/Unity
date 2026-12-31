import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';

class OrderCompletionStats {
  final int completedStages;
  final int totalStages;
  final double ratio; // 0.0 to 1.0

  const OrderCompletionStats({
    required this.completedStages,
    required this.totalStages,
    required this.ratio,
  });

  int get percentRounded => (ratio * 100).round();
}

class _SheetSpec {
  final String name;
  final List<List<dynamic>> rows;
  final Set<int> titleRows;
  final Set<int> headerRows;

  const _SheetSpec({
    required this.name,
    required this.rows,
    this.titleRows = const {},
    this.headerRows = const {0},
  });
}

/// Pure-Dart Excel (.xlsx) exporter for Production Orders Report (single work order or all).
class ProductionReportExcelService {
  ProductionReportExcelService._();

  static final RegExp _invalidFileChars = RegExp(r'[^a-zA-Z0-9_-]+');
  static final RegExp _illegalXmlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  /// Computes real-time completion from non-cancelled stages, falling back to quantity progress
  /// when no stages have been snapshotted yet.
  static OrderCompletionStats computeCompletion(
    ProductionOrder order,
    List<OrderProcessModel> stages,
  ) {
    final applicable = stages.where((s) => !s.isCancelled).toList();
    final completed = applicable.where((s) => s.isCompleted).length;

    if (order.isCompleted) {
      return OrderCompletionStats(
        completedStages: applicable.isNotEmpty ? completed : 0,
        totalStages: applicable.length,
        ratio: 1.0,
      );
    }

    if (applicable.isNotEmpty) {
      return OrderCompletionStats(
        completedStages: completed,
        totalStages: applicable.length,
        ratio: (completed / applicable.length).clamp(0.0, 1.0),
      );
    }

    return OrderCompletionStats(
      completedStages: 0,
      totalStages: 0,
      ratio: order.progressPercentage,
    );
  }

  static String _dateTag(DateTime? timestamp) {
    final ts = timestamp ?? DateTime.now();
    return '${ts.year}${ts.month.toString().padLeft(2, '0')}${ts.day.toString().padLeft(2, '0')}';
  }

  static String buildOrderFilename(String orderNumber, {DateTime? timestamp}) {
    final clean = orderNumber
        .trim()
        .replaceAll(_invalidFileChars, '_')
        .replaceAll(RegExp(r'_+'), '_');
    return '${clean.isEmpty ? 'WorkOrder' : clean}_Work_Order_Report_${_dateTag(timestamp)}.xlsx';
  }

  static String buildAllOrdersFilename({DateTime? timestamp}) {
    return 'Production_Orders_Report_${_dateTag(timestamp)}.xlsx';
  }

  static String _fmtDate(DateTime? dt) =>
      dt == null ? '-' : FactoryDateUtils.formatFactoryDate(dt);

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

  static List<OrderProcessModel> _sortedStages(List<OrderProcessModel> stages) {
    final copy = [...stages];
    copy.sort((a, b) => a.sequence.compareTo(b.sequence));
    return copy;
  }

  /// Generates a 2-sheet Excel workbook for a single work order.
  static Uint8List generateOrderXlsx({
    required ProductionOrder order,
    required List<OrderProcessModel> stages,
    DateTime? generatedAt,
  }) {
    final stats = computeCompletion(order, stages);
    final sorted = _sortedStages(stages);
    final ts = generatedAt ?? DateTime.now();

    final summaryRows = <List<dynamic>>[
      ['UNITY ENGINEERS — WORK ORDER REPORT (${order.orderNumber})'],
      ['Generated On', FactoryDateUtils.formatFactoryDateTime(ts)],
      ['Metric', 'Value'],
      ['Order Number', order.orderNumber],
      ['Product Name', order.productName],
      ['Workflow Type', order.productionType.toUpperCase()],
      ['Status', order.status.toUpperCase()],
      ['Priority', order.priority.toUpperCase()],
      ['Real-Time Completion %', '${stats.percentRounded}%'],
      ['Completed Stages', stats.completedStages],
      ['Total Stages', stats.totalStages],
      ['Target Quantity', order.targetQuantity],
      ['Completed Quantity', order.completedQuantity],
      ['Unit', order.unit],
      ['Customer', order.customerName.isNotEmpty ? order.customerName : '-'],
      ['Start Date', _fmtDate(order.startDate)],
      ['Due Date', _fmtDate(order.dueDate)],
      ['Notes', order.notes.isNotEmpty ? order.notes : '-'],
    ];

    final stageRows = <List<dynamic>>[
      [
        'Seq',
        'Stage Name',
        'Status',
        'Assigned Operator(s)',
        'Target Qty',
        'Completed Qty',
        'Planned Start',
        'Planned End',
        'Started At',
        'Completed At',
        'Notes',
      ],
      ...sorted.map((s) => [
            s.sequence,
            s.name,
            s.status,
            s.assignedOperatorsDisplay,
            s.targetQty,
            s.completedQty,
            _fmtDate(s.plannedStartDate),
            _fmtDate(s.plannedEndDate),
            _fmtDate(s.startedAt),
            _fmtDate(s.effectiveCompletedAt),
            s.notes,
          ]),
    ];

    return _buildXlsx([
      _SheetSpec(
        name: 'Work Order Summary',
        rows: summaryRows,
        titleRows: const {0},
        headerRows: const {2},
      ),
      _SheetSpec(
        name: 'Stage Details',
        rows: stageRows,
        headerRows: const {0},
      ),
    ]);
  }

  /// Generates a 2-sheet Excel workbook for all production orders and their stages.
  static Uint8List generateAllOrdersXlsx({
    required List<ProductionOrder> orders,
    required Map<String, List<OrderProcessModel>> stagesByOrder,
    DateTime? generatedAt,
  }) {
    final ts = generatedAt ?? DateTime.now();

    final orderRows = <List<dynamic>>[
      ['UNITY ENGINEERS — PRODUCTION ORDERS REPORT'],
      ['Generated On', FactoryDateUtils.formatFactoryDateTime(ts)],
      [
        'Order Number',
        'Product Name',
        'Workflow',
        'Status',
        'Priority',
        'Target Qty',
        'Completed Qty',
        'Unit',
        'Completed Stages',
        'Total Stages',
        'Completion %',
        'Customer',
        'Start Date',
        'Due Date',
      ],
      ...orders.map((o) {
        final stats = computeCompletion(o, stagesByOrder[o.id] ?? const []);
        return [
          o.orderNumber,
          o.productName,
          o.productionType.toUpperCase(),
          o.status.toUpperCase(),
          o.priority.toUpperCase(),
          o.targetQuantity,
          o.completedQuantity,
          o.unit,
          stats.completedStages,
          stats.totalStages,
          '${stats.percentRounded}%',
          o.customerName.isNotEmpty ? o.customerName : '-',
          _fmtDate(o.startDate),
          _fmtDate(o.dueDate),
        ];
      }),
    ];

    final stageRows = <List<dynamic>>[
      [
        'Order Number',
        'Product Name',
        'Seq',
        'Stage Name',
        'Status',
        'Assigned Operator(s)',
        'Target Qty',
        'Completed Qty',
        'Planned Start',
        'Planned End',
        'Started At',
        'Completed At',
        'Notes',
      ],
      for (final o in orders)
        for (final s in _sortedStages(stagesByOrder[o.id] ?? const []))
          [
            o.orderNumber,
            o.productName,
            s.sequence,
            s.name,
            s.status,
            s.assignedOperatorsDisplay,
            s.targetQty,
            s.completedQty,
            _fmtDate(s.plannedStartDate),
            _fmtDate(s.plannedEndDate),
            _fmtDate(s.startedAt),
            _fmtDate(s.effectiveCompletedAt),
            s.notes,
          ],
    ];

    return _buildXlsx([
      _SheetSpec(
        name: 'Work Orders',
        rows: orderRows,
        titleRows: const {0},
        headerRows: const {2},
      ),
      _SheetSpec(
        name: 'Stage Details',
        rows: stageRows,
        headerRows: const {0},
      ),
    ]);
  }

  static Uint8List _buildXlsx(List<_SheetSpec> specs) {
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

    final sheetOverrides = List.generate(
      specs.length,
      (i) =>
          '  <Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    ).join('\n');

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
$sheetOverrides
</Types>''',
    );

    _addText(
      archive,
      '_rels/.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''',
    );

    final sheetRels = List.generate(
      specs.length,
      (i) =>
          '  <Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>',
    ).join('\n');

    _addText(
      archive,
      'xl/_rels/workbook.xml.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
$sheetRels
  <Relationship Id="rId${specs.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId${specs.length + 2}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
</Relationships>''',
    );

    final sheetEntries = List.generate(
      specs.length,
      (i) => '    <sheet name="${_escapeXml(specs[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    ).join('\n');

    _addText(
      archive,
      'xl/workbook.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
$sheetEntries
  </sheets>
</workbook>''',
    );

    _addText(
      archive,
      'xl/styles.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="3">
    <font><sz val="10"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="12"/><color rgb="FF0F766E"/><name val="Calibri"/></font>
  </fonts>
  <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="1">
    <border><left/><right/><top/><bottom/><diagonal/></border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="3">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>
  </cellXfs>
</styleSheet>''',
    );

    for (int i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final maxCols = spec.rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
      final colWidths = List<double>.filled(maxCols, 14.0);
      for (final row in spec.rows) {
        for (int c = 0; c < row.length; c++) {
          final len = (row[c]?.toString() ?? '').length.toDouble();
          final wanted = (len + 3).clamp(12.0, 42.0);
          if (wanted > colWidths[c]) colWidths[c] = wanted;
        }
      }

      final xml = StringBuffer()
        ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');

      if (maxCols > 0) {
        xml.write('<cols>');
        for (int c = 0; c < maxCols; c++) {
          xml.write('<col min="${c + 1}" max="${c + 1}" width="${colWidths[c].toStringAsFixed(1)}" customWidth="1"/>');
        }
        xml.write('</cols>');
      }

      xml.write('<sheetData>');
      for (int r = 0; r < spec.rows.length; r++) {
        final row = spec.rows[r];
        final styleIdx = spec.titleRows.contains(r)
            ? 2
            : (spec.headerRows.contains(r) ? 1 : 0);
        xml.write('<row r="${r + 1}">');
        for (int c = 0; c < row.length; c++) {
          final val = row[c];
          final ref = '${_colLetter(c)}${r + 1}';
          final styleAttr = styleIdx > 0 ? ' s="$styleIdx"' : '';
          if (val is num && val.isFinite) {
            xml.write('<c r="$ref"$styleAttr><v>$val</v></c>');
          } else {
            final text = val?.toString() ?? '';
            if (text.isNotEmpty) {
              final sIdx = getStrIndex(text);
              xml.write('<c r="$ref"$styleAttr t="s"><v>$sIdx</v></c>');
            } else if (styleIdx > 0) {
              xml.write('<c r="$ref"$styleAttr/>');
            }
          }
        }
        xml.write('</row>');
      }
      xml.write('</sheetData></worksheet>');

      _addText(archive, 'xl/worksheets/sheet${i + 1}.xml', xml.toString());
    }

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
