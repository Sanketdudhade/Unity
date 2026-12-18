import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/bom_mapping_status.dart';
import 'package:unity/features/bom/data/models/bom_standard_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/data/services/bom_upgrade_analyzer.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';

void main() {
  group('BomUpgradeAnalyzer', () {
    const matMs = MaterialModel(
      id: 'mat-ms',
      sku: 'MS-PLATE',
      name: 'Mild Steel Plate',
      category: 'RAW_MATERIAL',
      unit: 'pcs',
      unitScale: 1,
    );
    const matD2 = MaterialModel(
      id: 'mat-d2',
      sku: 'D2-STEEL',
      name: 'D2 Tool Steel',
      category: 'RAW_MATERIAL',
      unit: 'pcs',
      unitScale: 1,
    );
    const matSpring = MaterialModel(
      id: 'mat-spr',
      sku: 'SPR-M20',
      name: 'Heavy Die Spring M20',
      category: 'HARDWARE',
      unit: 'pcs',
      unitScale: 1,
    );

    const stockBalances = [
      StockBalanceModel(
        id: 'mat-d2_MAIN',
        materialId: 'mat-d2',
        materialSku: 'D2-STEEL',
        materialName: 'D2 Tool Steel',
        currentQuantity: 2,
        availableQuantity: 2,
        unit: 'pcs',
      ),
      StockBalanceModel(
        id: 'mat-spr_MAIN',
        materialId: 'mat-spr',
        materialSku: 'SPR-M20',
        materialName: 'Heavy Die Spring M20',
        currentQuantity: 10,
        availableQuantity: 10,
        unit: 'pcs',
      ),
    ];

    test('detects added, upgraded, removed items and stock shortfalls accurately', () {
      const baseBom = ProductBomModel(
        id: 'bom-v1',
        productId: 'prod-1',
        productCode: 'DIE-01',
        productName: 'Trim Die',
        version: 1,
        mainComponents: [
          BomComponentItem(
            id: 'cmp-1',
            detNo: '1',
            nameOfPart: 'Die Plate',
            qty: 1,
            material: 'MS',
            inventoryMaterialId: 'mat-ms',
            mappingStatus: BomMappingStatus.manuallyMapped,
          ),
          BomComponentItem(
            id: 'cmp-old',
            detNo: '2',
            nameOfPart: 'Old Spacer',
            qty: 2,
            material: 'MS',
          ),
        ],
        standardItems: [
          BomStandardItem(
            id: 'std-1',
            detNo: 'S1',
            nameOfPart: 'Die Spring',
            partCode: 'SPR-M20',
            qty: 4,
            inventoryMaterialId: 'mat-spr',
            mappingStatus: BomMappingStatus.matched,
          ),
        ],
      );

      const modifiedBom = ProductBomModel(
        id: 'bom-v2',
        productId: 'prod-1',
        productCode: 'DIE-01',
        productName: 'Trim Die',
        version: 2,
        revision: 'Mod V2',
        mainComponents: [
          // Upgraded from MS qty 1 -> D2 Steel qty 2
          BomComponentItem(
            id: 'cmp-1',
            detNo: '1',
            nameOfPart: 'Die Plate',
            qty: 2,
            material: 'D2 Tool Steel',
            inventoryMaterialId: 'mat-d2',
            mappingStatus: BomMappingStatus.manuallyMapped,
          ),
          // Newly added unmapped new material
          BomComponentItem(
            id: 'cmp-new',
            detNo: '3',
            nameOfPart: 'Carbide Insert',
            qty: 3,
            material: 'Tungsten Carbide G20',
          ),
        ],
        standardItems: [
          // Unchanged qty 4 vs available 10 (in stock for batch 2 -> 8 <= 10)
          BomStandardItem(
            id: 'std-1',
            detNo: 'S1',
            nameOfPart: 'Die Spring',
            partCode: 'SPR-M20',
            qty: 4,
            inventoryMaterialId: 'mat-spr',
            mappingStatus: BomMappingStatus.matched,
          ),
        ],
      );

      final result = BomUpgradeAnalyzer.analyze(
        baseBom: baseBom,
        targetBom: modifiedBom,
        catalogMaterials: const [matMs, matD2, matSpring],
        stockBalances: stockBalances,
        batchMultiplier: 2,
      );

      expect(result.upgradedCount, 1);
      expect(result.addedCount, 1);
      expect(result.removedCount, 1);
      expect(result.unchangedCount, 1);
      expect(result.shortfallCount, 1); // Die Plate needs 2*2=4, available 2 -> short by 2
      expect(result.unmappedCount, 1); // Carbide Insert is new / unmapped

      final diePlate = result.items.firstWhere((i) => i.detNo == '1');
      expect(diePlate.changeType, BomChangeType.upgraded);
      expect(diePlate.requiredBaseUnits, 4);
      expect(diePlate.availableBaseUnits, 2);
      expect(diePlate.shortfallBaseUnits, 2);
      expect(diePlate.needsNewPurchase, isTrue);

      final spring = result.items.firstWhere((i) => i.detNo == 'S1');
      expect(spring.changeType, BomChangeType.unchanged);
      expect(spring.requiredBaseUnits, 8);
      expect(spring.shortfallBaseUnits, 0);
      expect(spring.needsNewPurchase, isFalse);

      final carbide = result.items.firstWhere((i) => i.detNo == '3');
      expect(carbide.changeType, BomChangeType.added);
      expect(carbide.isMappedToCatalog, isFalse);
      expect(carbide.needsNewPurchase, isTrue);
    });

    test('heuristically matches unlinked BOM partCode to catalog material SKU', () {
      const singleBom = ProductBomModel(
        id: 'bom-1',
        productId: 'prod-1',
        productCode: 'DIE-01',
        productName: 'Trim Die',
        standardItems: [
          BomStandardItem(
            id: 'std-1',
            detNo: 'S1',
            nameOfPart: 'Spring',
            partCode: 'SPR-M20',
            qty: 12,
          ),
        ],
      );

      final result = BomUpgradeAnalyzer.analyze(
        targetBom: singleBom,
        catalogMaterials: const [matSpring],
        stockBalances: stockBalances,
      );

      final item = result.items.single;
      expect(item.isMappedToCatalog, isTrue);
      expect(item.matchedByHeuristic, isTrue);
      expect(item.linkedMaterialId, 'mat-spr');
      expect(item.availableBaseUnits, 10);
      expect(item.shortfallBaseUnits, 2);
    });
  });
}
