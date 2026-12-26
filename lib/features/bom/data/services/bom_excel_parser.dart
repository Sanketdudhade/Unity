import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/bom_standard_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';

/// Result container for BOM parsing and pre-flight validation.
class ParsedBomResult {
  final ProductBomModel bom;
  final List<String> errors;
  final List<String> warnings;
  final int totalRowsParsed;

  const ParsedBomResult({
    required this.bom,
    this.errors = const [],
    this.warnings = const [],
    this.totalRowsParsed = 0,
  });

  bool get isValid => errors.isEmpty && bom.totalItemsCount > 0;
}

/// Dynamic, resilient parser for Excel (.xlsx) and CSV Bill of Material documents.
/// Built with zero external native dependencies using Dart standard OpenXML/Archive + XML.
class BomExcelParser {
  BomExcelParser._();

  /// Parses an uploaded file (either .xlsx binary or .csv bytes) and associates it with [productId].
  static ParsedBomResult parseBytes({
    required Uint8List bytes,
    required String fileName,
    required String productId,
    required String productCode,
    required String productName,
    required String uploadedByUid,
    required String uploadedByName,
  }) {
    List<List<String>> grid = [];
    List<List<String?>> colorGrid = [];

    // 1. Check if the file is an OpenXML ZIP container (starts with PK\x03\x04)
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      final parsed = _parseXlsxArchiveWithColors(bytes);
      grid = parsed.grid;
      colorGrid = parsed.colors;
    } else {
      // 2. Fallback to standard RFC 4180 / CSV text decoding
      grid = _parseCsvBytes(bytes);
    }

    return _extractBomFromGrid(
      grid: grid,
      colorGrid: colorGrid,
      fileName: fileName,
      productId: productId,
      productCode: productCode,
      productName: productName,
      uploadedByUid: uploadedByUid,
      uploadedByName: uploadedByName,
    );
  }

  /// Parses raw CSV string directly.
  static ParsedBomResult parseCsvString({
    required String csvString,
    required String fileName,
    required String productId,
    required String productCode,
    required String productName,
    required String uploadedByUid,
    required String uploadedByName,
  }) {
    final grid = _parseCsvLines(csvString);
    return _extractBomFromGrid(
      grid: grid,
      colorGrid: const [],
      fileName: fileName,
      productId: productId,
      productCode: productCode,
      productName: productName,
      uploadedByUid: uploadedByUid,
      uploadedByName: uploadedByName,
    );
  }

  /// Resolves OpenXML cell style index (`s="..."`) -> normalized ARGB fill hex color (`#AARRGGBB`),
  /// returning `null` for uncolored / white / transparent cells.
  static List<String?> _parseStylesFillColors(Archive archive) {
    final stylesFile =
        archive.findFile('xl/styles.xml') ?? archive.findFile('xl/Styles.xml');
    if (stylesFile == null) return const [];

    try {
      final doc =
          XmlDocument.parse(utf8.decode(stylesFile.content as List<int>));

      const indexedPalette = <int, String>{
        10: '#FF008000',
        11: '#FF0000FF',
        12: '#FFFFFF00',
        13: '#FFFF00FF',
        14: '#FF00FFFF',
        17: '#FF008080',
        22: '#FFC0C0C0',
        53: '#FFFF6600',
      };

      const themeDefaults = <int, String>{
        4: '#FF4F81BD',
        5: '#FFC0504D',
        6: '#FF9BBB59',
        7: '#FF8064A2',
        8: '#FF4BACC6',
        9: '#FFF79646',
      };

      String? normalizeHex(String? raw) {
        if (raw == null || raw.trim().isEmpty) return null;
        var h = raw.trim().toUpperCase();
        if (h.startsWith('#')) h = h.substring(1);
        if (h.length == 6) h = 'FF$h';
        if (h.length != 8) return null;
        if (h == '00000000' || h == 'FFFFFFFF') return null;
        return '#$h';
      }

      final fillColors = <String?>[];
      final fillsParent = doc.findAllElements('fills').firstOrNull;
      if (fillsParent != null) {
        for (final fill in fillsParent.findElements('fill')) {
          final patternFill = fill.findElements('patternFill').firstOrNull;
          final patternType =
              (patternFill?.getAttribute('patternType') ?? '').toLowerCase();
          if (patternFill == null ||
              patternType == 'none' ||
              patternType == 'gray125' ||
              patternType == 'gray0625') {
            fillColors.add(null);
            continue;
          }
          final fg = patternFill.findElements('fgColor').firstOrNull;
          String? hex = normalizeHex(fg?.getAttribute('rgb'));
          if (hex == null) {
            final idx = int.tryParse(fg?.getAttribute('indexed') ?? '');
            if (idx != null) hex = indexedPalette[idx];
          }
          if (hex == null) {
            final themeIdx = int.tryParse(fg?.getAttribute('theme') ?? '');
            if (themeIdx != null) hex = themeDefaults[themeIdx];
          }
          fillColors.add(hex);
        }
      }

      final xfColors = <String?>[];
      final cellXfsParent = doc.findAllElements('cellXfs').firstOrNull;
      if (cellXfsParent != null) {
        for (final xf in cellXfsParent.findElements('xf')) {
          final applyFill = xf.getAttribute('applyFill');
          final fillId = int.tryParse(xf.getAttribute('fillId') ?? '') ?? 0;
          if (fillId == 0 && applyFill == null) {
            xfColors.add(null);
          } else if (fillId >= 0 && fillId < fillColors.length) {
            xfColors.add(fillColors[fillId]);
          } else {
            xfColors.add(null);
          }
        }
      }
      return xfColors;
    } catch (_) {
      return const [];
    }
  }

  /// Decodes OpenXML .xlsx archive extracting shared strings, worksheet cells, and cell fill colors.
  static ({List<List<String>> grid, List<List<String?>> colors})
      _parseXlsxArchiveWithColors(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final xfColors = _parseStylesFillColors(archive);

      // Extract shared strings
      final sharedStrings = <String>[];
      final sharedStringsFile = archive.findFile('xl/sharedStrings.xml') ??
          archive.findFile('xl/SharedStrings.xml');

      if (sharedStringsFile != null) {
        final xmlDoc = XmlDocument.parse(utf8.decode(sharedStringsFile.content as List<int>));
        for (final si in xmlDoc.findAllElements('si')) {
          final tNodes = si.findAllElements('t');
          final text = tNodes.map((n) => n.innerText).join('');
          sharedStrings.add(text);
        }
      }

      // Parse all worksheet XML files and append their rows
      final sheetFiles = archive.where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml')).toList();
      sheetFiles.sort((a, b) => a.name.compareTo(b.name));

      if (sheetFiles.isEmpty) {
        return (grid: const [], colors: const []);
      }

      final List<List<String>> combinedGrid = [];
      final List<List<String?>> combinedColors = [];

      for (final sheetFile in sheetFiles) {
        final sheetXml = XmlDocument.parse(utf8.decode(sheetFile.content as List<int>));
        final rowsMap = <int, Map<int, String>>{};
        final colorRowsMap = <int, Map<int, String?>>{};
        int maxCol = 0;

        for (final rowElem in sheetXml.findAllElements('row')) {
          final rAttr = rowElem.getAttribute('r');
          int rowIdx = rAttr != null ? (int.tryParse(rAttr) ?? 1) - 1 : rowsMap.length;

          rowsMap.putIfAbsent(rowIdx, () => {});
          colorRowsMap.putIfAbsent(rowIdx, () => {});

          for (final cElem in rowElem.findAllElements('c')) {
            final rRef = cElem.getAttribute('r') ?? '';
            final tType = cElem.getAttribute('t');
            final sIdx = int.tryParse(cElem.getAttribute('s') ?? '');
            final vElem = cElem.findElements('v').firstOrNull;
            final rawVal = vElem?.innerText ?? '';

            int colIdx = _colLetterToIndex(rRef);
            if (colIdx > maxCol) maxCol = colIdx;

            String cellText = '';
            if (tType == 's') {
              final strIdx = int.tryParse(rawVal);
              if (strIdx != null && strIdx >= 0 && strIdx < sharedStrings.length) {
                cellText = sharedStrings[strIdx];
              }
            } else if (tType == 'inlineStr') {
              cellText = cElem.findAllElements('t').map((n) => n.innerText).join('');
            } else {
              cellText = rawVal;
            }

            rowsMap[rowIdx]![colIdx] = cellText;
            if (sIdx != null && sIdx >= 0 && sIdx < xfColors.length && xfColors[sIdx] != null) {
              colorRowsMap[rowIdx]![colIdx] = xfColors[sIdx];
            }
          }
        }

        final sortedRowKeys = rowsMap.keys.toList()..sort();
        if (sortedRowKeys.isNotEmpty) {
          // Propagate vertically merged cell values & colors (e.g. C9:C18) and horizontal legend merges
          for (final mergeElem in sheetXml.findAllElements('mergeCell')) {
            final ref = mergeElem.getAttribute('ref') ?? '';
            final parts = ref.split(':');
            if (parts.length != 2) continue;
            final startCol = _colLetterToIndex(parts[0]);
            final endCol = _colLetterToIndex(parts[1]);
            final startRow = _rowNumberFromRef(parts[0]) - 1;
            final endRow = _rowNumberFromRef(parts[1]) - 1;
            if (startCol == endCol && startRow >= 0 && endRow > startRow) {
              final topVal = rowsMap[startRow]?[startCol]?.trim() ?? '';
              final topColor = colorRowsMap[startRow]?[startCol];
              if (topVal.isNotEmpty || topColor != null) {
                if (startCol > maxCol) maxCol = startCol;
                for (int r = startRow + 1; r <= endRow; r++) {
                  rowsMap.putIfAbsent(r, () => {});
                  colorRowsMap.putIfAbsent(r, () => {});
                  if (topVal.isNotEmpty && (rowsMap[r]![startCol] ?? '').trim().isEmpty) {
                    rowsMap[r]![startCol] = topVal;
                  }
                  if (topColor != null && colorRowsMap[r]![startCol] == null) {
                    colorRowsMap[r]![startCol] = topColor;
                  }
                }
              }
            } else if (startRow == endRow && startRow >= 0 && endCol > startCol) {
              final leftColor = colorRowsMap[startRow]?[startCol];
              if (leftColor != null) {
                if (endCol > maxCol) maxCol = endCol;
                colorRowsMap.putIfAbsent(startRow, () => {});
                for (int c = startCol + 1; c <= endCol; c++) {
                  colorRowsMap[startRow]![c] ??= leftColor;
                }
              }
            }
          }

          final totalRows = (rowsMap.keys.toList()..sort()).last + 1;
          final totalCols = maxCol + 1;

          for (int r = 0; r < totalRows; r++) {
            final row = List<String>.filled(totalCols, '');
            final colorRow = List<String?>.filled(totalCols, null);
            if (rowsMap.containsKey(r)) {
              rowsMap[r]!.forEach((col, val) {
                if (col < totalCols) row[col] = val.trim();
              });
            }
            if (colorRowsMap.containsKey(r)) {
              colorRowsMap[r]!.forEach((col, colorHex) {
                if (col < totalCols) colorRow[col] = colorHex;
              });
            }
            combinedGrid.add(row);
            combinedColors.add(colorRow);
          }
        }
      }

      return (grid: combinedGrid, colors: combinedColors);
    } catch (_) {
      return (grid: const [], colors: const []);
    }
  }

  static int _rowNumberFromRef(String cellRef) {
    final digits = cellRef.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }

  static int _colLetterToIndex(String cellRef) {
    final colChars = cellRef.replaceAll(RegExp(r'[0-9]'), '').toUpperCase();
    if (colChars.isEmpty) return 0;
    int col = 0;
    for (int i = 0; i < colChars.length; i++) {
      col = col * 26 + (colChars.codeUnitAt(i) - 64);
    }
    return (col - 1).clamp(0, 500);
  }

  static List<List<String>> _parseCsvBytes(Uint8List bytes) {
    String content;
    try {
      content = utf8.decode(bytes);
    } catch (_) {
      content = latin1.decode(bytes);
    }
    return _parseCsvLines(content);
  }

  static List<List<String>> _parseCsvLines(String content) {
    final List<List<String>> rows = [];
    final lines = LineSplitter.split(content).toList();

    for (final line in lines) {
      final cells = <String>[];
      final buffer = StringBuffer();
      bool inQuotes = false;

      for (int i = 0; i < line.length; i++) {
        final char = line[i];
        if (char == '"') {
          if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            inQuotes = !inQuotes;
          }
        } else if (char == ',' && !inQuotes) {
          cells.add(buffer.toString().trim());
          buffer.clear();
        } else {
          buffer.write(char);
        }
      }
      cells.add(buffer.toString().trim());
      rows.add(cells);
    }

    return rows;
  }

  /// Core extraction logic operating on a uniform 2D grid of strings.
  static ParsedBomResult _extractBomFromGrid({
    required List<List<String>> grid,
    List<List<String?>> colorGrid = const [],
    required String fileName,
    required String productId,
    required String productCode,
    required String productName,
    required String uploadedByUid,
    required String uploadedByName,
  }) {
    final errors = <String>[];
    final warnings = <String>[];

    if (grid.isEmpty) {
      errors.add('The uploaded workbook contains no readable data.');
      return ParsedBomResult(
        bom: ProductBomModel(
          id: 'BOM_${productId}_v1',
          productId: productId,
          productCode: productCode,
          productName: productName,
        ),
        errors: errors,
      );
    }

    // 1. Extract Product Header Information
    String partNoExtracted = '';
    String partNameExtracted = '';
    String toolNo = '';
    String toolName = '';
    String designedBy = '';
    String dateExtracted = '';
    String customer = '';
    String project = '';
    String materialSheet = '';
    String materialThickness = '';
    String toolSize = '';
    String orderDate = '';
    String receiveDate = '';
    String checkedBy = '';
    String dieMaker = '';

    bool isHeaderLabelCell(String raw) {
      final u = raw.trim().toUpperCase();
      if (u.isEmpty) return false;
      const prefixes = [
        'PART NO',
        'PART NAME',
        'TOOL NAME',
        'TOOL NO',
        'WO. NO',
        'WO NO',
        'DESIGNED BY',
        'DESIG NAME',
        'DATE',
        'ORDER DATE',
        'RECEIVE DATE',
        'CUST NAME',
        'CUSTOMER',
        'PROJECT',
        'TOOL SIZE',
        'CHECKED BY',
        'DIE MAKER',
        'MATERIAL (SHEET)',
        'MATERIAL THICKNESS',
        'MILLING SIZE',
        'ONE SIDE GRINDING',
        'OVERALL GRINDING',
      ];
      return prefixes.any((p) => u.startsWith(p));
    }

    String? extractInlineValue(String cellText) {
      final idx = cellText.indexOf(':');
      if (idx == -1) return null;
      var after = cellText.substring(idx + 1).trim();
      if (after.startsWith('-')) after = after.substring(1).trim();
      return after.isNotEmpty ? after : null;
    }

    String? findValueInRow(List<String> row, int matchColIdx) {
      final inline = extractInlineValue(row[matchColIdx]);
      if (inline != null) return inline;
      for (int c = matchColIdx + 1; c < row.length; c++) {
        final val = row[c].trim();
        if (val.isEmpty) continue;
        if (isHeaderLabelCell(val)) break;
        if (!val.contains(':') && val != 'TOOL NO' && val != 'TOOL NAME' && val != 'CUSTOMER') {
          return val;
        }
      }
      return null;
    }

    String? findSegmentValues(List<String> row, int matchColIdx) {
      final parts = <String>[];
      for (int c = matchColIdx + 1; c < row.length; c++) {
        final val = row[c].trim();
        if (val.isEmpty) continue;
        if (isHeaderLabelCell(val)) break;
        parts.add(val);
      }
      return parts.isNotEmpty ? parts.join(' × ') : null;
    }

    int headerRowIdx = -1;

    for (int r = 0; r < grid.length && r < 15; r++) {
      final row = grid[r];
      for (int c = 0; c < row.length; c++) {
        final cell = row[c].trim().toUpperCase();

        if (cell.startsWith('PART NO') || cell.contains('PART NO / REV')) {
          partNoExtracted = findValueInRow(row, c) ?? partNoExtracted;
        } else if (cell.startsWith('PART NAME')) {
          partNameExtracted = findValueInRow(row, c) ?? partNameExtracted;
        } else if (cell.startsWith('TOOL NAME')) {
          toolName = findValueInRow(row, c) ?? toolName;
        } else if (cell == 'TOOL NO' || cell.startsWith('TOOL NO:') || cell.startsWith('WO. NO') || cell.startsWith('WO NO')) {
          toolNo = findValueInRow(row, c) ?? toolNo;
        } else if (cell.startsWith('DESIGNED BY') || cell.startsWith('DESIG NAME')) {
          designedBy = findValueInRow(row, c) ?? designedBy;
        } else if (cell.startsWith('ORDER DATE')) {
          orderDate = findValueInRow(row, c) ?? orderDate;
        } else if (cell.startsWith('RECEIVE DATE')) {
          receiveDate = findValueInRow(row, c) ?? receiveDate;
        } else if (cell.startsWith('DATE')) {
          dateExtracted = findValueInRow(row, c) ?? dateExtracted;
        } else if (cell.startsWith('CUSTOMER') || cell.startsWith('CUST NAME')) {
          customer = findValueInRow(row, c) ?? customer;
        } else if (cell.startsWith('PROJECT')) {
          project = findValueInRow(row, c) ?? project;
        } else if (cell.startsWith('TOOL SIZE')) {
          toolSize = findSegmentValues(row, c) ?? toolSize;
        } else if (cell.startsWith('CHECKED BY')) {
          checkedBy = findValueInRow(row, c) ?? checkedBy;
        } else if (cell.startsWith('DIE MAKER')) {
          dieMaker = findValueInRow(row, c) ?? dieMaker;
        } else if (cell.startsWith('MATERIAL (SHEET)')) {
          materialSheet = findValueInRow(row, c) ?? materialSheet;
        } else if (cell.startsWith('MATERIAL THICKNESS')) {
          materialThickness = findValueInRow(row, c) ?? materialThickness;
        } else if (cell == 'DET NO.' ||
            cell == 'DET NO' ||
            cell == 'DET. NO.' ||
            cell == 'DETAIL NO' ||
            cell == 'DETAIL NO.') {
          headerRowIdx = r;
        }
      }
    }

    // 2. Validate extracted product identity against selected product
    if (partNoExtracted.isNotEmpty && productCode.isNotEmpty) {
      final cleanExtracted = partNoExtracted.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      final cleanTarget = productCode.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      if (!cleanTarget.contains(cleanExtracted) && !cleanExtracted.contains(cleanTarget)) {
        warnings.add(
          'Extracted Part Number ($partNoExtracted) does not strictly match selected Product Code ($productCode).',
        );
      }
    }

    if (partNameExtracted.isNotEmpty && productName.isNotEmpty) {
      final cleanExtracted = partNameExtracted.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      final cleanTarget = productName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      if (!cleanTarget.contains(cleanExtracted) && !cleanExtracted.contains(cleanTarget)) {
        warnings.add(
          'Extracted Part Name ($partNameExtracted) differs from selected Product Name ($productName).',
        );
      }
    }

    if (headerRowIdx == -1) {
      // Fallback search anywhere in the first 25 rows
      for (int r = 0; r < grid.length && r < 25; r++) {
        final row = grid[r];
        for (final cell in row) {
          final norm = cell.trim().toUpperCase();
          if (norm.contains('DET NO') || norm.contains('DETAIL NO') || norm.contains('NAME OF PART')) {
            headerRowIdx = r;
            break;
          }
        }
        if (headerRowIdx != -1) break;
      }
    }

    if (headerRowIdx == -1) {
      errors.add('Could not locate the main component table header ("Det No." / "Detail No.", "Name of Part" / "Description").');
      return ParsedBomResult(
        bom: ProductBomModel(
          id: 'BOM_${productId}_v1',
          productId: productId,
          productCode: productCode,
          productName: productName,
          partNoExtracted: partNoExtracted,
          partNameExtracted: partNameExtracted,
          toolName: toolName,
        ),
        errors: errors,
        warnings: warnings,
      );
    }

    // 3. Map Columns (supports both legacy TRIM DIE-2 format and NI-953 STD BOM format)
    final headerRow = grid[headerRowIdx];
    final headerJoined = headerRow.map((c) => c.trim().toUpperCase()).join(' ');
    final bool isStdTemplateFormat = headerJoined.contains('DESCRIPTION') ||
        headerJoined.contains('RAW MATERIAL SIZE') ||
        headerJoined.contains('FINAL SIZES') ||
        headerJoined.contains('SPARE QTY') ||
        headerJoined.contains('HEAT TREATMENT');

    int colDetNo = 0;
    int colName = 1;
    int colQty = isStdTemplateFormat ? 7 : 2;
    int colMaterial = isStdTemplateFormat ? 2 : 3;
    int colFinishH = isStdTemplateFormat ? 12 : 4;
    int colFinishW = isStdTemplateFormat ? 11 : 5;
    int colFinishL = isStdTemplateFormat ? 10 : 6;
    int colRowH = isStdTemplateFormat ? 6 : 8;
    int colRowW = isStdTemplateFormat ? 5 : 9;
    int colRowL = isStdTemplateFormat ? 4 : 10;
    int colVendor = isStdTemplateFormat ? -1 : 11;
    int colMaterialIn = isStdTemplateFormat ? -1 : 12;
    int colMilling = isStdTemplateFormat ? -1 : 13;
    int colJigBoring = isStdTemplateFormat ? -1 : 14;
    int colVmc = isStdTemplateFormat ? -1 : 15;
    int colWireCut = isStdTemplateFormat ? -1 : 16;
    int colHardening = isStdTemplateFormat ? 3 : 17;
    int colAssly = isStdTemplateFormat ? -1 : 18;
    int colSpareQty = isStdTemplateFormat ? 8 : -1;
    int colWeight = isStdTemplateFormat ? 9 : -1;
    int colRemark = isStdTemplateFormat ? 13 : -1;

    for (int c = 0; c < headerRow.length; c++) {
      final text = headerRow[c].trim().toUpperCase();
      if (text.contains('DET NO') || text.contains('DETAIL NO')) colDetNo = c;
      if (text.contains('NAME OF PART') || text == 'PART NAME' || text == 'DESCRIPTION') colName = c;
      if (text == 'QTY' || text == 'QTY.' || text.startsWith('QTY')) colQty = c;
      if (text == 'MATERIAL') colMaterial = c;
      if (text.contains('HEAT TREATMENT') || text.contains('HARDENING')) colHardening = c;
      if (text.contains('RAW MATERIAL SIZE')) {
        colRowL = c;
        colRowW = c + 1;
        colRowH = c + 2;
      }
      if (text.contains('FINAL SIZE')) {
        colFinishL = c;
        colFinishW = c + 1;
        colFinishH = c + 2;
      }
      if (text.contains('SPARE QTY')) colSpareQty = c;
      if (text == 'WEIGHT') colWeight = c;
      if (text.contains('REMARK')) colRemark = c;
      if (text.contains('MATERIAL VENDOR') || text == 'VENDOR') colVendor = c;
      if (text.contains('MATERIAL IN')) colMaterialIn = c;
      if (text.contains('MILLING')) colMilling = c;
      if (text.contains('JIG BORING')) colJigBoring = c;
      if (text.contains('VMC')) colVmc = c;
      if (text.contains('WIRE CUT') || text == 'W/C') colWireCut = c;
      if (text.contains('ASSLY') || text.contains('ASSEMBLY')) colAssly = c;
    }

    // Extract top-right corner color legend (e.g., Row 1 Milling Size / One Side Grinding / Overall Grinding)
    final Map<String, String> colorLegend = {};
    for (int r = 0; r < headerRowIdx && r < grid.length; r++) {
      final row = grid[r];
      final colorsRow = r < colorGrid.length ? colorGrid[r] : const <String?>[];
      for (int c = 0; c < row.length && c < colorsRow.length; c++) {
        final colorHex = colorsRow[c];
        final label = row[c].trim();
        if (colorHex != null && label.isNotEmpty && num.tryParse(label) == null) {
          colorLegend.putIfAbsent(colorHex, () => label);
        }
      }
    }

    int startRow = headerRowIdx + 1;
    if (isStdTemplateFormat && startRow < grid.length) {
      final subRow = grid[startRow].map((c) => c.trim().toUpperCase()).toList();
      if (subRow.contains('L') && subRow.contains('W') && subRow.contains('T')) {
        // Refine L / W / T indices from sub-header row
        final lCols = <int>[];
        final wCols = <int>[];
        final tCols = <int>[];
        for (int c = 0; c < subRow.length; c++) {
          if (subRow[c] == 'L') lCols.add(c);
          if (subRow[c] == 'W') wCols.add(c);
          if (subRow[c] == 'T') tCols.add(c);
        }
        if (lCols.isNotEmpty && wCols.isNotEmpty && tCols.isNotEmpty) {
          colRowL = lCols.first;
          colRowW = wCols.first;
          colRowH = tCols.first;
        }
        if (lCols.length >= 2 && wCols.length >= 2 && tCols.length >= 2) {
          colFinishL = lCols[1];
          colFinishW = wCols[1];
          colFinishH = tCols[1];
        }
        startRow = headerRowIdx + 2;
      }
    }

    // 4. Parse Rows (Main Components & Standard Items)
    final mainComponents = <BomComponentItem>[];
    final standardItems = <BomStandardItem>[];
    String currentSection = 'GENERAL';
    bool inStandardBom = false;

    // Track standard list header indices
    int stdColDetNo = 0;
    int stdColName = 1;
    int stdColVendor = 3;
    int stdColPartCode = 5;
    int stdColQty = 7;

    String getCell(List<String> row, int idx) {
      if (idx < 0 || idx >= row.length) return '';
      return row[idx].trim();
    }

    for (int r = startRow; r < grid.length; r++) {
      final row = grid[r];
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;

      final joinedRow = row.map((c) => c.trim().toUpperCase()).join(' ');

      // Skip repeated page headers & legend notes in multi-page BOM workbooks
      if (joinedRow.contains('BILL OF MATERIAL') ||
          joinedRow.contains('TOOL NAME:-') ||
          joinedRow.contains('PART NO :-') ||
          joinedRow.contains('CUST NAME:-') ||
          joinedRow.contains('DESIG NAME:-') ||
          (joinedRow.contains('DETAIL NO') && joinedRow.contains('DESCRIPTION'))) {
        if (isStdTemplateFormat) inStandardBom = false;
        continue;
      }

      if (isStdTemplateFormat) {
        final upperCells = row.map((c) => c.trim().toUpperCase()).toSet();
        if (upperCells.contains('L') && upperCells.contains('W') && upperCells.contains('T')) {
          continue;
        }
      }

      // Check for Standard BOM List / STD ELEMENTS transition
      if (joinedRow.contains('STD BOM LIST') ||
          joinedRow.contains('STANDARD BOM') ||
          joinedRow.contains('STD ELEMENTS')) {
        inStandardBom = true;
        continue;
      }

      if (inStandardBom) {
        if (isStdTemplateFormat) {
          final detNo = getCell(row, colDetNo);
          final nameOfPart = getCell(row, colName);

          // If a new non-STD section banner appears after STD ELEMENTS, exit STD mode
          if (detNo.isEmpty || int.tryParse(detNo) == null) {
            final cand = nameOfPart.isNotEmpty ? nameOfPart : getCell(row, 0);
            if (cand.isNotEmpty &&
                !cand.toUpperCase().contains('STD') &&
                !cand.toUpperCase().contains('GREEN COLOUR')) {
              inStandardBom = false;
              currentSection = cand.trim();
            }
            continue;
          }

          if (nameOfPart.isEmpty) continue;
          final rawParts = [
            getCell(row, colRowL),
            getCell(row, colRowW),
            getCell(row, colRowH),
          ].where((s) => s.isNotEmpty).toList();
          final partCode = rawParts.isEmpty
              ? ''
              : (rawParts.length == 1
                  ? rawParts.first
                  : (rawParts.first == '∅' || rawParts.first == 'Ø'
                      ? '${rawParts.first}${rawParts.skip(1).join(' × ')}'
                      : rawParts.join(' × ')));
          final remark = colRemark >= 0 ? getCell(row, colRemark) : '';
          final qty = int.tryParse(getCell(row, colQty)) ?? 1;

          standardItems.add(
            BomStandardItem(
              id: 'STD_${productId}_${standardItems.length + 1}',
              detNo: detNo,
              nameOfPart: nameOfPart,
              vendor: remark.isNotEmpty ? remark : 'Standard Supplier',
              partCode: partCode,
              qty: qty > 0 ? qty : 1,
            ),
          );
          continue;
        }

        // Check for Standard BOM sub-header
        if (joinedRow.contains('NAME OF PART') && (joinedRow.contains('PART CODE') || joinedRow.contains('QTY'))) {
          for (int c = 0; c < row.length; c++) {
            final t = row[c].trim().toUpperCase();
            if (t.contains('DET NO')) stdColDetNo = c;
            if (t.contains('NAME OF PART')) stdColName = c;
            if (t.contains('VENDOR') || t.contains('SUPPLIER')) stdColVendor = c;
            if (t.contains('PART CODE')) stdColPartCode = c;
            if (t.contains('QTY')) stdColQty = c;
          }
          continue;
        }

        // Standard BOM item extraction
        final detNo = getCell(row, stdColDetNo);
        String nameOfPart = getCell(row, stdColName);

        // Fallback: look in adjacent columns if name column was merged
        if (nameOfPart.isEmpty && stdColName + 1 < row.length) {
          nameOfPart = getCell(row, stdColName + 1);
        }

        if (nameOfPart.isEmpty) continue;

        // Skip non-item separator text
        if (nameOfPart.toUpperCase().contains('NAME OF PART') ||
            nameOfPart.toUpperCase().contains('STD BOM') ||
            nameOfPart.toUpperCase().contains('STANDARD BOM') ||
            nameOfPart.toUpperCase().contains('PRODUCT CODE') ||
            nameOfPart.toUpperCase().contains('BOM VERSION')) {
          continue;
        }

        String vendor = getCell(row, stdColVendor);
        String partCode = getCell(row, stdColPartCode);
        String qtyStr = getCell(row, stdColQty);

        // If partCode is empty, search row for part code pattern
        if (partCode.isEmpty) {
          for (int c = 2; c < row.length; c++) {
            final val = row[c].trim();
            if (val.isNotEmpty && val != nameOfPart && val != vendor && int.tryParse(val) == null) {
              if (vendor.isEmpty && (val.equalsIgnoreCase('Misumi') || val.length < 8)) {
                vendor = val;
              } else {
                partCode = val;
              }
            }
          }
        }

        // If qty is empty, search for numeric value
        int qty = int.tryParse(qtyStr) ?? 0;
        if (qty == 0) {
          for (int c = row.length - 1; c >= 2; c--) {
            final parsed = int.tryParse(row[c].trim());
            if (parsed != null && parsed > 0) {
              qty = parsed;
              break;
            }
          }
        }
        if (qty == 0) qty = 1;

        standardItems.add(
          BomStandardItem(
            id: 'STD_${productId}_${standardItems.length + 1}',
            detNo: detNo.isNotEmpty ? detNo : '${standardItems.length + 37}',
            nameOfPart: nameOfPart,
            vendor: vendor.isNotEmpty ? vendor : 'Standard Supplier',
            partCode: partCode,
            qty: qty,
          ),
        );
        continue;
      }

      // --- Main Component Parsing ---
      final detNo = getCell(row, colDetNo);
      final nameOfPart = getCell(row, colName);

      // Section header detection:
      // If detNo is empty or not a number, and col A or B has text, it's a section header!
      if (detNo.isEmpty || int.tryParse(detNo) == null) {
        final text1 = getCell(row, 1);
        final text0 = getCell(row, 0);
        // Ignore footer notes whose text only appears in far-right legend columns (A & B empty)
        if (text0.isEmpty && text1.isEmpty) continue;
        final candidate = text1.isNotEmpty ? text1 : text0;

        if (candidate.isNotEmpty &&
            !candidate.toUpperCase().contains('FINISH SIZE') &&
            !candidate.toUpperCase().contains('FINAL SIZE') &&
            !candidate.toUpperCase().contains('ROW SIZE') &&
            !candidate.toUpperCase().contains('RAW MATERIAL SIZE') &&
            !candidate.toUpperCase().contains('DET NO') &&
            !candidate.toUpperCase().contains('DETAIL NO') &&
            !candidate.toUpperCase().contains('NAME OF PART')) {
          currentSection = candidate.replaceAll(RegExp(r'^,\s*'), '').trim();
          continue;
        }
      }

      // Skip sub-headers like "H, W, L" or "L, W, T"
      if (nameOfPart.isEmpty ||
          nameOfPart.toUpperCase() == 'NAME OF PART' ||
          nameOfPart.toUpperCase() == 'DESCRIPTION' ||
          nameOfPart == 'H' ||
          nameOfPart == 'W' ||
          nameOfPart == 'L') {
        continue;
      }

      // Parse quantity
      int qty = int.tryParse(getCell(row, colQty)) ?? 1;
      if (qty <= 0) qty = 1;

      final material = getCell(row, colMaterial);
      final finishH = getCell(row, colFinishH);
      final finishW = getCell(row, colFinishW);
      final finishL = getCell(row, colFinishL);
      final rowH = getCell(row, colRowH);
      final rowW = getCell(row, colRowW);
      final rowL = getCell(row, colRowL);
      final vendor = colVendor >= 0 ? getCell(row, colVendor) : '';
      final materialIn = colMaterialIn >= 0 ? getCell(row, colMaterialIn) : '';
      final milling = colMilling >= 0 ? getCell(row, colMilling) : '';
      final jigBoring = colJigBoring >= 0 ? getCell(row, colJigBoring) : '';
      final vmc = colVmc >= 0 ? getCell(row, colVmc) : '';
      final wireCut = colWireCut >= 0 ? getCell(row, colWireCut) : '';
      final hardening = getCell(row, colHardening);
      final assly = colAssly >= 0 ? getCell(row, colAssly) : '';
      final spareQty = colSpareQty >= 0 ? getCell(row, colSpareQty) : '';
      final weight = colWeight >= 0 ? getCell(row, colWeight) : '';
      final remark = colRemark >= 0 ? getCell(row, colRemark) : '';

      final colorsRow = r < colorGrid.length ? colorGrid[r] : const <String?>[];
      final Map<String, String> cellColors = {};
      void captureColor(String key, int colIdx) {
        if (colIdx >= 0 && colIdx < colorsRow.length) {
          final hex = colorsRow[colIdx];
          if (hex != null && hex.isNotEmpty) {
            cellColors[key] = hex;
          }
        }
      }

      captureColor('detNo', colDetNo);
      captureColor('nameOfPart', colName);
      captureColor('material', colMaterial);
      captureColor('hardening', colHardening);
      captureColor('rowLength', colRowL);
      captureColor('rowWidth', colRowW);
      captureColor('rowHeight', colRowH);
      captureColor('qty', colQty);
      captureColor('spareQty', colSpareQty);
      captureColor('weight', colWeight);
      captureColor('finishLength', colFinishL);
      captureColor('finishWidth', colFinishW);
      captureColor('finishHeight', colFinishH);
      captureColor('remark', colRemark);

      mainComponents.add(
        BomComponentItem(
          id: 'CMP_${productId}_${mainComponents.length + 1}',
          detNo: detNo.isNotEmpty ? detNo : '${mainComponents.length + 1}',
          nameOfPart: nameOfPart,
          sectionName: currentSection,
          qty: qty,
          material: material,
          finishHeight: finishH,
          finishWidth: finishW,
          finishLength: finishL,
          rowHeight: rowH,
          rowWidth: rowW,
          rowLength: rowL,
          materialVendor: vendor,
          materialIn: materialIn,
          millingGrinding: milling,
          jigBoring: jigBoring,
          vmc: vmc,
          wireCut: wireCut,
          hardening: hardening,
          assly: assly,
          spareQty: spareQty,
          weight: weight,
          remark: remark,
          cellColors: cellColors,
        ),
      );
    }

    if (mainComponents.isEmpty && standardItems.isEmpty) {
      errors.add('No valid BOM component records or standard items were extracted.');
    }

    final bom = ProductBomModel(
      id: 'BOM_${productId}_v1',
      productId: productId,
      productCode: productCode,
      productName: productName,
      partNoExtracted: partNoExtracted,
      partNameExtracted: partNameExtracted,
      toolNo: toolNo,
      toolName: toolName,
      designedBy: designedBy,
      date: dateExtracted,
      customer: customer,
      project: project,
      materialSheet: materialSheet,
      materialThickness: materialThickness,
      toolSize: toolSize,
      orderDate: orderDate,
      receiveDate: receiveDate,
      checkedBy: checkedBy,
      dieMaker: dieMaker,
      revision: 'Rev 1',
      version: 1,
      uploadedFileName: fileName,
      uploadedByUid: uploadedByUid,
      uploadedByName: uploadedByName,
      uploadedAt: DateTime.now(),
      mainComponents: mainComponents,
      standardItems: standardItems,
      colorLegend: colorLegend,
    );

    return ParsedBomResult(
      bom: bom,
      errors: errors,
      warnings: warnings,
      totalRowsParsed: grid.length,
    );
  }
}

extension _StringExt on String {
  bool equalsIgnoreCase(String other) => toLowerCase() == other.toLowerCase();
}
