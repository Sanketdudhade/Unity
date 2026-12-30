import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:unity/core/utils/csv_exporter.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/utils/formatters.dart';
import 'product_report_builder.dart';

class _SheetSpec {
  final String name;
  final List<List<dynamic>> rows;
  final Set<int> headerRowIndices; // 0-based
  final Set<int> titleRowIndices; // 0-based

  const _SheetSpec({
    required this.name,
    required this.rows,
    this.headerRowIndices = const {0},
    this.titleRowIndices = const {},
  });
}

/// Pure-Dart generator for Product-Wise multi-sheet Excel (.xlsx) and UTF-8 CSV reports.
class ProductReportExportService {
  ProductReportExportService._();

  static final RegExp _invalidSheetChars = RegExp(r'[\\/?*\[\]:]');
  static final RegExp _invalidFileChars = RegExp(r'[^a-zA-Z0-9_-]+');
  static final RegExp _illegalXmlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  static String buildFilename({
    String? partCode,
    required bool isExcel,
    required bool isAllProducts,
    DateTime? timestamp,
  }) {
    final ts = timestamp ?? DateTime.now();
    final dateTag =
        '${ts.year}${ts.month.toString().padLeft(2, '0')}${ts.day.toString().padLeft(2, '0')}';
    final ext = isExcel ? 'xlsx' : 'csv';
    if (isAllProducts) {
      return 'All_Products_Report_$dateTag.$ext';
    }
    final cleanCode = (partCode ?? 'Product')
        .trim()
        .replaceAll(_invalidFileChars, '_')
        .replaceAll(RegExp(r'_+'), '_');
    return '${cleanCode}_Product_Report_$dateTag.$ext';
  }

  /// Neutralizes spreadsheet formula injection for CSV exports.
  static dynamic _safeCsvCell(dynamic val) {
    if (val is String && val.isNotEmpty) {
      final first = val[0];
      if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t' || first == '\r') {
        return "'$val";
      }
    }
    return val;
  }

  static String _formatDateRange(DateTime? start, DateTime? end) {
    if (start == null && end == null) return 'All Time';
    final s = start != null ? FactoryDateUtils.formatFactoryDate(start) : 'Beginning';
    final e = end != null ? FactoryDateUtils.formatFactoryDate(end) : 'Today';
    return '$s to $e';
  }

  static String _formatDuration(Duration? d) =>
      d == null ? '-' : FactoryDateUtils.formatDuration(d);

  static double _round2(double value) => (value * 100).round() / 100;

  static _SheetSpec _buildSummarySheet(ProductReportData data) {
    final p = data.product;
    final bom = data.activeBom;
    final rows = <List<dynamic>>[
      ['UNITY ENGINEERS — PRODUCT-WISE REPORT SUMMARY'],
      ['Metric', 'Value'],
      ['Part Code', p.partCode],
      ['Product Name', p.name],
      ['Drawing Number', p.drawingNumber.isNotEmpty ? p.drawingNumber : '-'],
      ['Revision', p.revision],
      ['Unit', p.unit],
      ['Customer Reference', p.customerReference.isNotEmpty ? p.customerReference : '-'],
      ['Product Status', p.isActive ? 'ACTIVE' : 'INACTIVE'],
      ['Report Date Range', _formatDateRange(data.startDate, data.endDate)],
      ['Include Modifications (- Mod N)', data.includeModifications ? 'YES' : 'NO'],
      ['Active BOM Version', bom != null ? 'V${bom.version} (${bom.revision})' : 'None'],
      ['BOM Mapping', bom != null ? '${bom.mappedItemsCount} / ${bom.totalItemsCount} mapped' : '-'],
      ['Total Work Orders', data.totalOrders],
      ['Modification Batches', data.modificationOrdersCount],
      ['Completed Work Orders', data.completedOrdersCount],
      ['Total Target Quantity', _round2(data.totalTargetQty)],
      ['Total Completed Quantity', _round2(data.totalCompletedQty)],
      ['Active Stages', data.activeStagesCount],
      ['Overdue Stages', data.overdueStagesCount],
      ['Rework Stages', data.reworkStagesCount],
      ['Material Transactions Count', data.materialTransactions.length],
      ['Jobwork POs Count', data.jobworkPos.length],
      ['Total Jobwork Spend (INR)', _round2(data.totalJobworkSpend)],
      ['Invoice Lines Count', data.invoiceLines.length],
      ['Total Billed Value (INR)', _round2(data.totalBilledAmount)],
      ['Open Queries / Tickets', data.openQueriesCount],
    ];
    return _SheetSpec(
      name: 'Summary',
      rows: rows,
      titleRowIndices: const {0},
      headerRowIndices: const {1},
    );
  }

  static _SheetSpec _buildWorkOrdersSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      [
        'Order No',
        'Batch Type',
        'Product / Batch Name',
        'Workflow',
        'Status',
        'Priority',
        'Start Date',
        'Due Date',
        'Target Qty',
        'Completed Qty',
        'Unit',
        'Progress %',
        'Customer',
        'BOM Rev',
      ],
      ...data.orders.map((o) {
        final isMod = (o.modificationNumber != null && o.modificationNumber! > 0) ||
            (o.parentOrderId != null && o.parentOrderId!.isNotEmpty);
        return <dynamic>[
          o.orderNumber,
          isMod ? 'Mod ${o.modificationNumber ?? ''}'.trim() : 'Base',
          o.productName,
          o.productionType,
          o.status.toUpperCase(),
          o.priority.toUpperCase(),
          o.startDate != null ? FactoryDateUtils.formatFactoryDate(o.startDate!) : '-',
          o.dueDate != null ? FactoryDateUtils.formatFactoryDate(o.dueDate!) : '-',
          _round2(o.targetQuantity),
          _round2(o.completedQuantity),
          o.unit,
          '${(o.progressPercentage * 100).toStringAsFixed(1)}%',
          o.customerName,
          o.bomRevision ?? (o.bomVersion != null ? 'V${o.bomVersion}' : '-'),
        ];
      }),
    ];
    return _SheetSpec(name: 'Work Orders', rows: rows);
  }

  static _SheetSpec _buildStageTimelineSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      [
        'Order No',
        'Step #',
        'Stage Name',
        'Assigned Operator(s)',
        'Status',
        'Planned Start',
        'Planned End',
        'Actual Started',
        'Actual Completed',
        'Duration',
        'Overdue',
        'Rework Reason',
        'Notes',
      ],
      ...data.stageRows.map((entry) {
        final s = entry.stage;
        return <dynamic>[
          entry.order.orderNumber,
          s.sequence,
          s.name,
          s.assignedOperatorsDisplay,
          s.status,
          s.plannedStartDate != null ? FactoryDateUtils.formatFactoryDate(s.plannedStartDate!) : '-',
          s.plannedEndDate != null ? FactoryDateUtils.formatFactoryDate(s.plannedEndDate!) : '-',
          s.startedAt != null ? FactoryDateUtils.formatFactoryDateTime(s.startedAt!) : '-',
          s.effectiveCompletedAt != null ? FactoryDateUtils.formatFactoryDateTime(s.effectiveCompletedAt!) : '-',
          _formatDuration(s.workDuration),
          s.isOverdue() ? 'YES' : 'NO',
          s.reworkReason,
          s.notes,
        ];
      }),
    ];
    return _SheetSpec(name: 'Stage Timeline', rows: rows);
  }

  static _SheetSpec _buildBomSheet(ProductReportData data) {
    final bom = data.activeBom;
    final rows = <List<dynamic>>[
      ['MAIN COMPONENTS / MACHINED PARTS'],
      [
        'Det No',
        'Section',
        'Name of Part',
        'Qty',
        'Material',
        'Finish Size',
        'Raw Size',
        'Vendor',
        'M&G',
        'Jig Boring',
        'VMC',
        'Wire Cut',
        'Hardening',
        'Assembly',
        'Weight',
        'Inventory SKU',
        'Mapping Status',
        'Remark',
      ],
    ];

    final headerRows = <int>{1};
    final titleRows = <int>{0};

    if (bom != null) {
      for (final c in bom.mainComponents) {
        rows.add([
          c.detNo,
          c.sectionName,
          c.nameOfPart,
          c.qty,
          c.material,
          c.finishDimensions,
          c.rowDimensions,
          c.materialVendor,
          c.millingGrinding,
          c.jigBoring,
          c.vmc,
          c.wireCut,
          c.hardening,
          c.assly,
          c.weight,
          c.inventoryMaterialSku ?? '',
          c.mappingStatus.label,
          c.remark,
        ]);
      }
    } else {
      rows.add(['No active BOM uploaded for this product.']);
    }

    rows.add([]);
    titleRows.add(rows.length);
    rows.add(['STANDARD / OFF-THE-SHELF ITEMS']);
    headerRows.add(rows.length);
    rows.add([
      'Det No',
      'Name of Part',
      'Vendor',
      'Part Code',
      'Qty',
      'Inventory SKU',
      'Mapping Status',
    ]);

    if (bom != null) {
      for (final s in bom.standardItems) {
        rows.add([
          s.detNo,
          s.nameOfPart,
          s.vendor,
          s.partCode,
          s.qty,
          s.inventoryMaterialSku ?? '',
          s.mappingStatus.label,
        ]);
      }
    }

    return _SheetSpec(
      name: 'BOM',
      rows: rows,
      titleRowIndices: titleRows,
      headerRowIndices: headerRows,
    );
  }

  static _SheetSpec _buildMaterialUsageSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      [
        'Date',
        'Transaction #',
        'Type',
        'Order Ref',
        'SKU',
        'Material Name',
        'Qty Delta',
        'Balance After',
        'Unit',
        'Performed By',
        'Reference',
        'Notes',
      ],
      ...data.materialTransactions.map((tx) {
        final deltaVal = FactoryFormatters.formatBaseUnitsToDisplay(
          baseUnits: tx.quantityDelta.abs(),
          unitScale: tx.unitScale,
        );
        final afterVal = FactoryFormatters.formatBaseUnitsToDisplay(
          baseUnits: tx.balanceAfter,
          unitScale: tx.unitScale,
        );
        return <dynamic>[
          tx.createdAt != null ? FactoryDateUtils.formatFactoryDateTime(tx.createdAt!) : '-',
          tx.transactionNumber,
          tx.type,
          tx.orderId ?? '-',
          tx.materialSku,
          tx.materialName,
          '${tx.quantityDelta >= 0 ? '+' : '-'}$deltaVal',
          afterVal,
          tx.unit,
          tx.performedByName,
          tx.referenceNumber ?? '',
          tx.notes,
        ];
      }),
    ];
    return _SheetSpec(name: 'Material Usage', rows: rows);
  }

  static _SheetSpec _buildJobworkPosSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      [
        'PO Number',
        'Type',
        'Date',
        'Vendor',
        'Vendor GSTIN',
        'Order No',
        'Total NOS',
        'Subtotal (INR)',
        'CGST (INR)',
        'SGST (INR)',
        'Grand Total (INR)',
        'Status',
      ],
      ...data.jobworkPos.map((po) => <dynamic>[
            po.poNumber,
            po.poType,
            FactoryDateUtils.formatFactoryDate(po.date),
            po.vendorName,
            po.vendorGstin,
            po.orderNumber,
            po.totalNos,
            _round2(po.subTotal),
            _round2(po.cgstAmount),
            _round2(po.sgstAmount),
            _round2(po.grandTotal),
            po.status,
          ]),
    ];
    return _SheetSpec(name: 'Jobwork POs', rows: rows);
  }

  static _SheetSpec _buildInvoicesSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      [
        'Invoice No',
        'Date',
        'Status',
        'Customer',
        'Customer GSTIN',
        'Item Description',
        'HSN/SAC',
        'Qty',
        'Unit',
        'Rate (INR)',
        'Taxable (INR)',
        'GST %',
        'CGST (INR)',
        'SGST (INR)',
        'IGST (INR)',
        'Line Total (INR)',
        'Payment Status',
        'Paid (INR)',
        'Outstanding (INR)',
      ],
      ...data.invoiceLines.map((line) {
        final inv = line.invoice;
        final item = line.item;
        return <dynamic>[
          inv.invoiceNumber,
          FactoryDateUtils.formatFactoryDate(inv.invoiceDate),
          inv.status,
          inv.customerDetails.customerName,
          inv.customerDetails.gstin,
          item.description,
          item.hsnSac,
          _round2(item.quantity),
          item.unit,
          _round2(item.rate),
          _round2(item.taxableAmount),
          item.gstRate,
          _round2(item.cgstAmount),
          _round2(item.sgstAmount),
          _round2(item.igstAmount),
          _round2(item.totalAmount),
          inv.paymentStatus,
          _round2(inv.totalPaid),
          _round2(inv.outstandingAmount),
        ];
      }),
    ];
    return _SheetSpec(name: 'Invoices', rows: rows);
  }

  static _SheetSpec _buildQueriesSheet(ProductReportData data) {
    final rows = <List<dynamic>>[
      ['FLOOR QUERIES / TICKETS'],
      [
        'Ticket No',
        'Work Order',
        'Stage',
        'Severity',
        'Status',
        'Title',
        'Description',
        'Reported By',
        'Created At',
        'Resolution Notes',
      ],
      ...data.queries.map((q) => <dynamic>[
            q.ticketNumber,
            q.workOrder,
            q.stage,
            q.severity.toUpperCase(),
            q.status.toUpperCase(),
            q.title,
            q.description,
            q.reportedByName,
            q.createdAt != null ? FactoryDateUtils.formatFactoryDateTime(q.createdAt!) : '-',
            q.resolutionNotes,
          ]),
    ];

    final headerRows = <int>{1};
    final titleRows = <int>{0};

    rows.add([]);
    titleRows.add(rows.length);
    rows.add(['STAGE REWORK & BLOCKER LOG']);
    headerRows.add(rows.length);
    rows.add(['Order No', 'Step #', 'Stage Name', 'Status', 'Rework / Blocker Reason', 'Operator(s)']);

    for (final entry in data.stageRows) {
      final s = entry.stage;
      if (s.isReworkRequired || s.isBlocked || s.reworkReason.trim().isNotEmpty || s.hasOpenBlocker) {
        rows.add([
          entry.order.orderNumber,
          s.sequence,
          s.name,
          s.status,
          s.reworkReason,
          s.assignedOperatorsDisplay,
        ]);
      }
    }

    return _SheetSpec(
      name: 'Queries & Rework',
      rows: rows,
      titleRowIndices: titleRows,
      headerRowIndices: headerRows,
    );
  }

  static List<_SheetSpec> _collectSheets(
    ProductReportData data,
    Set<ProductReportSection> sections,
  ) {
    final sheets = <_SheetSpec>[];
    if (sections.contains(ProductReportSection.summary)) {
      sheets.add(_buildSummarySheet(data));
    }
    if (sections.contains(ProductReportSection.workOrders)) {
      sheets.add(_buildWorkOrdersSheet(data));
    }
    if (sections.contains(ProductReportSection.stageTimeline)) {
      sheets.add(_buildStageTimelineSheet(data));
    }
    if (sections.contains(ProductReportSection.bom)) {
      sheets.add(_buildBomSheet(data));
    }
    if (sections.contains(ProductReportSection.materialUsage)) {
      sheets.add(_buildMaterialUsageSheet(data));
    }
    if (sections.contains(ProductReportSection.jobworkPos)) {
      sheets.add(_buildJobworkPosSheet(data));
    }
    if (sections.contains(ProductReportSection.invoices)) {
      sheets.add(_buildInvoicesSheet(data));
    }
    if (sections.contains(ProductReportSection.queriesAndRework)) {
      sheets.add(_buildQueriesSheet(data));
    }
    if (sheets.isEmpty) {
      sheets.add(_buildSummarySheet(data));
    }
    return sheets;
  }

  static _SheetSpec _buildAllProductsSheet(
    List<ProductAllSummaryRow> summaryRows, {
    DateTime? startDate,
    DateTime? endDate,
    required bool includeModifications,
  }) {
    final rows = <List<dynamic>>[
      [
        'UNITY ENGINEERS — ALL PRODUCTS REPORT (${_formatDateRange(startDate, endDate)} | Mods: ${includeModifications ? 'Included' : 'Excluded'})',
      ],
      [
        'Part Code',
        'Product Name',
        'Drawing #',
        'Revision',
        'Customer',
        'BOM Status',
        'BOM Ver',
        'Total Orders',
        'Mod Orders',
        'Completed Orders',
        'Target Qty',
        'Completed Qty',
        'Unit',
        'Active Stages',
        'Overdue Stages',
        'Jobwork Spend (INR)',
        'Billed Amount (INR)',
        'Open Issues',
      ],
      ...summaryRows.map((r) {
        final p = r.product;
        return <dynamic>[
          p.partCode,
          p.name,
          p.drawingNumber,
          p.revision,
          p.customerReference,
          p.hasBom ? 'YES' : 'NONE',
          p.hasBom ? 'V${p.bomVersion}' : '-',
          r.ordersCount,
          r.modOrdersCount,
          r.completedOrdersCount,
          _round2(r.targetQty),
          _round2(r.completedQty),
          p.unit,
          r.activeStagesCount,
          r.overdueStagesCount,
          _round2(r.jobworkSpend),
          _round2(r.billedAmount),
          r.openIssuesCount,
        ];
      }),
    ];

    return _SheetSpec(
      name: 'All Products Summary',
      rows: rows,
      titleRowIndices: const {0},
      headerRowIndices: const {1},
    );
  }

  /// Generates a styled multi-sheet Excel (.xlsx) workbook for a single product.
  static Uint8List generateSingleProductXlsx(
    ProductReportData data,
    Set<ProductReportSection> sections,
  ) {
    return _buildWorkbook(_collectSheets(data, sections));
  }

  /// Generates an Excel (.xlsx) comparison workbook across all products.
  static Uint8List generateAllProductsXlsx(
    List<ProductAllSummaryRow> summaryRows, {
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) {
    return _buildWorkbook([
      _buildAllProductsSheet(
        summaryRows,
        startDate: startDate,
        endDate: endDate,
        includeModifications: includeModifications,
      ),
    ]);
  }

  /// Generates a UTF-8 (with BOM) sectioned CSV file for a single product.
  static Uint8List generateSingleProductCsv(
    ProductReportData data,
    Set<ProductReportSection> sections,
  ) {
    final sheets = _collectSheets(data, sections);
    final buffer = StringBuffer('\uFEFF');
    for (int i = 0; i < sheets.length; i++) {
      final sheet = sheets[i];
      if (i > 0) buffer.writeln();
      buffer.writeln(CsvExporter.escapeCell('=== ${sheet.name.toUpperCase()} ==='));
      for (final row in sheet.rows) {
        buffer.writeln(row.map((c) => CsvExporter.escapeCell(_safeCsvCell(c))).join(','));
      }
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  /// Generates a UTF-8 (with BOM) flat CSV comparison file across all products.
  static Uint8List generateAllProductsCsv(
    List<ProductAllSummaryRow> summaryRows, {
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) {
    final sheet = _buildAllProductsSheet(
      summaryRows,
      startDate: startDate,
      endDate: endDate,
      includeModifications: includeModifications,
    );
    final buffer = StringBuffer('\uFEFF');
    for (final row in sheet.rows.skip(1)) {
      buffer.writeln(row.map((c) => CsvExporter.escapeCell(_safeCsvCell(c))).join(','));
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  static String _sanitizeSheetName(String raw, Set<String> usedNames) {
    var base = raw.replaceAll(_invalidSheetChars, ' ').trim();
    if (base.isEmpty) base = 'Sheet';
    if (base.length > 31) base = base.substring(0, 31).trim();
    var candidate = base;
    var suffix = 2;
    while (!usedNames.add(candidate.toLowerCase())) {
      final tag = ' $suffix';
      final maxLen = 31 - tag.length;
      candidate = '${base.length > maxLen ? base.substring(0, maxLen) : base}$tag';
      suffix++;
    }
    return candidate;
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

  static Uint8List _buildWorkbook(List<_SheetSpec> specs) {
    final archive = Archive();
    final usedNames = <String>{};
    final sheetNames = [for (final s in specs) _sanitizeSheetName(s.name, usedNames)];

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
    final sheetRels = List.generate(
      specs.length,
      (i) =>
          '  <Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>',
    ).join('\n');
    final stylesRelId = specs.length + 1;
    final sharedStringsRelId = specs.length + 2;

    _addText(
      archive,
      'xl/_rels/workbook.xml.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
$sheetRels
  <Relationship Id="rId$stylesRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId$sharedStringsRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
</Relationships>''',
    );

    // 4. xl/workbook.xml
    final sheetEntries = List.generate(
      specs.length,
      (i) => '    <sheet name="${_escapeXml(sheetNames[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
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

    // 5. xl/styles.xml (0=default, 1=teal bold header, 2=bold title)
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

    // 6. Worksheets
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
        final styleIdx = spec.titleRowIndices.contains(r)
            ? 2
            : (spec.headerRowIndices.contains(r) ? 1 : 0);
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

    // 7. xl/sharedStrings.xml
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
