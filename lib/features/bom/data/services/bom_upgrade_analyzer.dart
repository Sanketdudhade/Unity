import 'dart:math';

import 'package:unity/core/utils/formatters.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/bom_standard_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';

enum BomChangeType {
  added,
  upgraded,
  removed,
  unchanged,
}

/// Comparison and stock-shortfall analysis for a single BOM component or standard part.
class BomDiffItemAnalysis {
  final String kind; // 'COMPONENT' | 'STANDARD'
  final String detNo;
  final String nameOfPart;
  final String sectionOrVendor;
  final BomChangeType changeType;
  final List<String> changeReasons;
  final int oldQty;
  final int newQty;
  final String oldMaterialSpec;
  final String newMaterialSpec;
  final String oldSizeSpec;
  final String newSizeSpec;
  final int requiredForBatch;
  final int additionalDeltaForBatch;
  final String? linkedMaterialId;
  final String? linkedMaterialSku;
  final String? linkedMaterialName;
  final String unit;
  final int unitScale;
  final int availableBaseUnits;
  final int requiredBaseUnits;
  final int shortfallBaseUnits;
  final bool isMappedToCatalog;
  final bool matchedByHeuristic;

  const BomDiffItemAnalysis({
    required this.kind,
    required this.detNo,
    required this.nameOfPart,
    required this.sectionOrVendor,
    required this.changeType,
    required this.changeReasons,
    required this.oldQty,
    required this.newQty,
    required this.oldMaterialSpec,
    required this.newMaterialSpec,
    required this.oldSizeSpec,
    required this.newSizeSpec,
    required this.requiredForBatch,
    required this.additionalDeltaForBatch,
    required this.linkedMaterialId,
    required this.linkedMaterialSku,
    required this.linkedMaterialName,
    required this.unit,
    required this.unitScale,
    required this.availableBaseUnits,
    required this.requiredBaseUnits,
    required this.shortfallBaseUnits,
    required this.isMappedToCatalog,
    required this.matchedByHeuristic,
  });

  bool get needsNewPurchase =>
      changeType != BomChangeType.removed &&
      (!isMappedToCatalog || shortfallBaseUnits > 0);

  String get formattedAvailable => FactoryFormatters.formatBaseUnitsToDisplay(
        baseUnits: availableBaseUnits,
        unitScale: unitScale,
      );

  String get formattedRequired => FactoryFormatters.formatBaseUnitsToDisplay(
        baseUnits: requiredBaseUnits,
        unitScale: unitScale,
      );

  String get formattedShortfall => FactoryFormatters.formatBaseUnitsToDisplay(
        baseUnits: shortfallBaseUnits,
        unitScale: unitScale,
      );
}

class BomUpgradeAnalysisResult {
  final List<BomDiffItemAnalysis> items;
  final int addedCount;
  final int upgradedCount;
  final int removedCount;
  final int unchangedCount;
  final int shortfallCount;
  final int unmappedCount;

  const BomUpgradeAnalysisResult({
    required this.items,
    required this.addedCount,
    required this.upgradedCount,
    required this.removedCount,
    required this.unchangedCount,
    required this.shortfallCount,
    required this.unmappedCount,
  });

  int get procurementAttentionCount =>
      items.where((item) => item.needsNewPurchase).length;
}

/// Pure analyzer comparing a base (original) BOM against a modified/target BOM
/// and evaluating live inventory availability for new or upgraded materials.
class BomUpgradeAnalyzer {
  BomUpgradeAnalyzer._();

  static BomUpgradeAnalysisResult analyze({
    ProductBomModel? baseBom,
    required ProductBomModel targetBom,
    required List<MaterialModel> catalogMaterials,
    required List<StockBalanceModel> stockBalances,
    int batchMultiplier = 1,
  }) {
    final safeBatch = max(1, batchMultiplier);
    final materialById = {for (final m in catalogMaterials) m.id: m};

    // Sum available base units per material across warehouse locations.
    final availableByMaterialId = <String, int>{};
    for (final bal in stockBalances) {
      availableByMaterialId[bal.materialId] =
          (availableByMaterialId[bal.materialId] ?? 0) + bal.availableQuantity;
    }

    final results = <BomDiffItemAnalysis>[];

    // 1. Main Components diff
    final baseCompMatched = <int>{};
    final baseComps = baseBom?.mainComponents ?? const <BomComponentItem>[];

    for (final target in targetBom.mainComponents) {
      final baseIdx = baseBom == null
          ? -1
          : _findMatchingComponentIndex(target, baseComps, baseCompMatched);
      if (baseIdx >= 0) {
        baseCompMatched.add(baseIdx);
      }
      final base = baseIdx >= 0 ? baseComps[baseIdx] : null;
      results.add(
        _buildComponentAnalysis(
          base: base,
          target: target,
          hasBaseBom: baseBom != null,
          safeBatch: safeBatch,
          materialById: materialById,
          catalogMaterials: catalogMaterials,
          availableByMaterialId: availableByMaterialId,
        ),
      );
    }

    if (baseBom != null) {
      for (int i = 0; i < baseComps.length; i++) {
        if (!baseCompMatched.contains(i)) {
          final removed = baseComps[i];
          results.add(
            BomDiffItemAnalysis(
              kind: 'COMPONENT',
              detNo: removed.detNo,
              nameOfPart: removed.nameOfPart,
              sectionOrVendor: removed.sectionName,
              changeType: BomChangeType.removed,
              changeReasons: const ['Removed from modified BOM'],
              oldQty: removed.qty,
              newQty: 0,
              oldMaterialSpec: removed.material,
              newMaterialSpec: '-',
              oldSizeSpec: removed.rowDimensions,
              newSizeSpec: '-',
              requiredForBatch: 0,
              additionalDeltaForBatch: -(removed.qty * safeBatch),
              linkedMaterialId: removed.inventoryMaterialId,
              linkedMaterialSku: removed.inventoryMaterialSku,
              linkedMaterialName: removed.inventoryMaterialName,
              unit: removed.inventoryUnit ?? 'pcs',
              unitScale: removed.inventoryUnitScale,
              availableBaseUnits: 0,
              requiredBaseUnits: 0,
              shortfallBaseUnits: 0,
              isMappedToCatalog: removed.isMapped,
              matchedByHeuristic: false,
            ),
          );
        }
      }
    }

    // 2. Standard Items diff
    final baseStdMatched = <int>{};
    final baseStds = baseBom?.standardItems ?? const <BomStandardItem>[];

    for (final target in targetBom.standardItems) {
      final baseIdx = baseBom == null
          ? -1
          : _findMatchingStandardIndex(target, baseStds, baseStdMatched);
      if (baseIdx >= 0) {
        baseStdMatched.add(baseIdx);
      }
      final base = baseIdx >= 0 ? baseStds[baseIdx] : null;
      results.add(
        _buildStandardAnalysis(
          base: base,
          target: target,
          hasBaseBom: baseBom != null,
          safeBatch: safeBatch,
          materialById: materialById,
          catalogMaterials: catalogMaterials,
          availableByMaterialId: availableByMaterialId,
        ),
      );
    }

    if (baseBom != null) {
      for (int i = 0; i < baseStds.length; i++) {
        if (!baseStdMatched.contains(i)) {
          final removed = baseStds[i];
          results.add(
            BomDiffItemAnalysis(
              kind: 'STANDARD',
              detNo: removed.detNo,
              nameOfPart: removed.nameOfPart,
              sectionOrVendor: removed.vendor,
              changeType: BomChangeType.removed,
              changeReasons: const ['Removed from modified BOM'],
              oldQty: removed.qty,
              newQty: 0,
              oldMaterialSpec: removed.partCode,
              newMaterialSpec: '-',
              oldSizeSpec: removed.partCode,
              newSizeSpec: '-',
              requiredForBatch: 0,
              additionalDeltaForBatch: -(removed.qty * safeBatch),
              linkedMaterialId: removed.inventoryMaterialId,
              linkedMaterialSku: removed.inventoryMaterialSku,
              linkedMaterialName: removed.inventoryMaterialName,
              unit: removed.inventoryUnit ?? 'pcs',
              unitScale: removed.inventoryUnitScale,
              availableBaseUnits: 0,
              requiredBaseUnits: 0,
              shortfallBaseUnits: 0,
              isMappedToCatalog: removed.isMapped,
              matchedByHeuristic: false,
            ),
          );
        }
      }
    }

    int added = 0;
    int upgraded = 0;
    int removed = 0;
    int unchanged = 0;
    int shortfall = 0;
    int unmapped = 0;

    for (final r in results) {
      switch (r.changeType) {
        case BomChangeType.added:
          added++;
          break;
        case BomChangeType.upgraded:
          upgraded++;
          break;
        case BomChangeType.removed:
          removed++;
          break;
        case BomChangeType.unchanged:
          unchanged++;
          break;
      }
      if (r.changeType != BomChangeType.removed) {
        if (!r.isMappedToCatalog) {
          unmapped++;
        } else if (r.shortfallBaseUnits > 0) {
          shortfall++;
        }
      }
    }

    return BomUpgradeAnalysisResult(
      items: results,
      addedCount: added,
      upgradedCount: upgraded,
      removedCount: removed,
      unchangedCount: unchanged,
      shortfallCount: shortfall,
      unmappedCount: unmapped,
    );
  }

  static int _findMatchingComponentIndex(
    BomComponentItem target,
    List<BomComponentItem> baseList,
    Set<int> alreadyMatched,
  ) {
    for (int i = 0; i < baseList.length; i++) {
      if (!alreadyMatched.contains(i) &&
          target.id.isNotEmpty &&
          baseList[i].id == target.id) {
        return i;
      }
    }
    final targetKey =
        '${_norm(target.detNo)}|${_norm(target.nameOfPart)}';
    for (int i = 0; i < baseList.length; i++) {
      if (alreadyMatched.contains(i)) continue;
      final baseKey =
          '${_norm(baseList[i].detNo)}|${_norm(baseList[i].nameOfPart)}';
      if (targetKey != '|' && baseKey == targetKey) return i;
    }
    return -1;
  }

  static int _findMatchingStandardIndex(
    BomStandardItem target,
    List<BomStandardItem> baseList,
    Set<int> alreadyMatched,
  ) {
    for (int i = 0; i < baseList.length; i++) {
      if (!alreadyMatched.contains(i) &&
          target.id.isNotEmpty &&
          baseList[i].id == target.id) {
        return i;
      }
    }
    final targetKey =
        '${_norm(target.detNo)}|${_norm(target.nameOfPart)}';
    for (int i = 0; i < baseList.length; i++) {
      if (alreadyMatched.contains(i)) continue;
      final baseKey =
          '${_norm(baseList[i].detNo)}|${_norm(baseList[i].nameOfPart)}';
      if (targetKey != '|' && baseKey == targetKey) return i;
    }
    return -1;
  }

  static BomDiffItemAnalysis _buildComponentAnalysis({
    required BomComponentItem? base,
    required BomComponentItem target,
    required bool hasBaseBom,
    required int safeBatch,
    required Map<String, MaterialModel> materialById,
    required List<MaterialModel> catalogMaterials,
    required Map<String, int> availableByMaterialId,
  }) {
    final reasons = <String>[];
    BomChangeType changeType = BomChangeType.unchanged;

    if (hasBaseBom && base == null) {
      changeType = BomChangeType.added;
      reasons.add('New component added');
    } else if (base != null) {
      if (_norm(base.material) != _norm(target.material)) {
        reasons.add(
          'Material: ${base.material.isEmpty ? "-" : base.material} -> ${target.material.isEmpty ? "-" : target.material}',
        );
      }
      if (base.qty != target.qty) {
        final delta = target.qty - base.qty;
        reasons.add('Qty: ${base.qty} -> ${target.qty} (${delta >= 0 ? '+$delta' : delta})');
      }
      if (_norm(base.rowDimensions) != _norm(target.rowDimensions)) {
        reasons.add('Raw Size: ${base.rowDimensions} -> ${target.rowDimensions}');
      }
      if (_norm(base.finishDimensions) != _norm(target.finishDimensions)) {
        reasons.add('Final Size: ${base.finishDimensions} -> ${target.finishDimensions}');
      }
      if (_norm(base.hardening) != _norm(target.hardening)) {
        reasons.add(
          'Heat Treat: ${base.hardening.isEmpty ? "-" : base.hardening} -> ${target.hardening.isEmpty ? "-" : target.hardening}',
        );
      }
      if (reasons.isNotEmpty) {
        changeType = BomChangeType.upgraded;
      }
    }

    final resolved = _resolveMaterial(
      explicitMaterialId: target.inventoryMaterialId,
      fallbackSkuOrCode: target.material,
      fallbackName: target.nameOfPart,
      materialById: materialById,
      catalogMaterials: catalogMaterials,
    );

    final requiredBatch = target.qty * safeBatch;
    final deltaBatch = (target.qty - (base?.qty ?? 0)) * safeBatch;
    final unitScale = resolved.material?.unitScale ?? target.inventoryUnitScale;
    final unit = resolved.material?.unit ?? target.inventoryUnit ?? 'pcs';
    final availableBase = resolved.material != null
        ? (availableByMaterialId[resolved.material!.id] ?? 0)
        : 0;
    final requiredBase = requiredBatch * unitScale;
    final shortfallBase =
        resolved.material != null ? max(0, requiredBase - availableBase) : requiredBase;

    return BomDiffItemAnalysis(
      kind: 'COMPONENT',
      detNo: target.detNo,
      nameOfPart: target.nameOfPart,
      sectionOrVendor: target.sectionName,
      changeType: changeType,
      changeReasons: reasons,
      oldQty: base?.qty ?? (hasBaseBom ? 0 : target.qty),
      newQty: target.qty,
      oldMaterialSpec: base?.material ?? (hasBaseBom ? '-' : target.material),
      newMaterialSpec: target.material,
      oldSizeSpec: base?.rowDimensions ?? (hasBaseBom ? '-' : target.rowDimensions),
      newSizeSpec: target.rowDimensions,
      requiredForBatch: requiredBatch,
      additionalDeltaForBatch: deltaBatch,
      linkedMaterialId: resolved.material?.id ?? target.inventoryMaterialId,
      linkedMaterialSku: resolved.material?.sku ?? target.inventoryMaterialSku,
      linkedMaterialName: resolved.material?.name ?? target.inventoryMaterialName,
      unit: unit,
      unitScale: unitScale,
      availableBaseUnits: availableBase,
      requiredBaseUnits: requiredBase,
      shortfallBaseUnits: shortfallBase,
      isMappedToCatalog: resolved.material != null,
      matchedByHeuristic: resolved.byHeuristic,
    );
  }

  static BomDiffItemAnalysis _buildStandardAnalysis({
    required BomStandardItem? base,
    required BomStandardItem target,
    required bool hasBaseBom,
    required int safeBatch,
    required Map<String, MaterialModel> materialById,
    required List<MaterialModel> catalogMaterials,
    required Map<String, int> availableByMaterialId,
  }) {
    final reasons = <String>[];
    BomChangeType changeType = BomChangeType.unchanged;

    if (hasBaseBom && base == null) {
      changeType = BomChangeType.added;
      reasons.add('New standard part added');
    } else if (base != null) {
      if (_norm(base.partCode) != _norm(target.partCode)) {
        reasons.add('Part Code: ${base.partCode} -> ${target.partCode}');
      }
      if (_norm(base.vendor) != _norm(target.vendor)) {
        reasons.add('Vendor: ${base.vendor} -> ${target.vendor}');
      }
      if (base.qty != target.qty) {
        final delta = target.qty - base.qty;
        reasons.add('Qty: ${base.qty} -> ${target.qty} (${delta >= 0 ? '+$delta' : delta})');
      }
      if (reasons.isNotEmpty) {
        changeType = BomChangeType.upgraded;
      }
    }

    final resolved = _resolveMaterial(
      explicitMaterialId: target.inventoryMaterialId,
      fallbackSkuOrCode: target.partCode,
      fallbackName: target.nameOfPart,
      materialById: materialById,
      catalogMaterials: catalogMaterials,
    );

    final requiredBatch = target.qty * safeBatch;
    final deltaBatch = (target.qty - (base?.qty ?? 0)) * safeBatch;
    final unitScale = resolved.material?.unitScale ?? target.inventoryUnitScale;
    final unit = resolved.material?.unit ?? target.inventoryUnit ?? 'pcs';
    final availableBase = resolved.material != null
        ? (availableByMaterialId[resolved.material!.id] ?? 0)
        : 0;
    final requiredBase = requiredBatch * unitScale;
    final shortfallBase =
        resolved.material != null ? max(0, requiredBase - availableBase) : requiredBase;

    return BomDiffItemAnalysis(
      kind: 'STANDARD',
      detNo: target.detNo,
      nameOfPart: target.nameOfPart,
      sectionOrVendor: target.vendor,
      changeType: changeType,
      changeReasons: reasons,
      oldQty: base?.qty ?? (hasBaseBom ? 0 : target.qty),
      newQty: target.qty,
      oldMaterialSpec: base?.partCode ?? (hasBaseBom ? '-' : target.partCode),
      newMaterialSpec: target.partCode,
      oldSizeSpec: base?.vendor ?? '-',
      newSizeSpec: target.vendor,
      requiredForBatch: requiredBatch,
      additionalDeltaForBatch: deltaBatch,
      linkedMaterialId: resolved.material?.id ?? target.inventoryMaterialId,
      linkedMaterialSku: resolved.material?.sku ?? target.inventoryMaterialSku,
      linkedMaterialName: resolved.material?.name ?? target.inventoryMaterialName,
      unit: unit,
      unitScale: unitScale,
      availableBaseUnits: availableBase,
      requiredBaseUnits: requiredBase,
      shortfallBaseUnits: shortfallBase,
      isMappedToCatalog: resolved.material != null,
      matchedByHeuristic: resolved.byHeuristic,
    );
  }

  static ({MaterialModel? material, bool byHeuristic}) _resolveMaterial({
    required String? explicitMaterialId,
    required String fallbackSkuOrCode,
    required String fallbackName,
    required Map<String, MaterialModel> materialById,
    required List<MaterialModel> catalogMaterials,
  }) {
    if (explicitMaterialId != null &&
        explicitMaterialId.isNotEmpty &&
        materialById.containsKey(explicitMaterialId)) {
      return (material: materialById[explicitMaterialId], byHeuristic: false);
    }

    final codeNorm = _norm(fallbackSkuOrCode);
    final nameNorm = _norm(fallbackName);

    if (codeNorm.isNotEmpty) {
      for (final m in catalogMaterials) {
        if (_norm(m.sku) == codeNorm || _norm(m.name) == codeNorm) {
          return (material: m, byHeuristic: true);
        }
      }
    }

    if (nameNorm.isNotEmpty) {
      for (final m in catalogMaterials) {
        if (_norm(m.name) == nameNorm) {
          return (material: m, byHeuristic: true);
        }
      }
    }

    return (material: null, byHeuristic: false);
  }

  static String _norm(String val) => val.trim().toLowerCase();
}
