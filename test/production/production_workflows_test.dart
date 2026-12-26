import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';

void main() {
  group('Production Workflows Specification Tests', () {
    test('Cutting workflow has exactly 14 stages in the required order', () {
      final stages = ProductionWorkflows.cuttingStages();
      expect(stages.length, equals(14));

      final expectedNames = [
        'BOM',
        'Material Order Date',
        'Raw Material',
        'M&G (Milling & Grinding)',
        'DWG (Drawing)',
        'Pillar / Bush / Button',
        'DRO',
        'ASY (Assembly)',
        'H/T (Heat Treatment)',
        'VMC',
        'W/C (Wire Cutting)',
        'F.ASY (Final Assembly)',
        'Trial',
        'Tool Final Date',
      ];

      for (int i = 0; i < expectedNames.length; i++) {
        expect(stages[i].sequence, equals(i + 1));
        expect(stages[i].name, equals(expectedNames[i]));
      }
    });

    test('Non-Cutting workflow has exactly 15 stages in the required order', () {
      final stages = ProductionWorkflows.nonCuttingStages();
      expect(stages.length, equals(15));

      final expectedNames = [
        'BOM',
        'Material Order Date',
        'Raw Material',
        'M&G (Milling & Grinding)',
        'DWG (Drawing)',
        'Pillar / Bush / Button',
        'DRO',
        'ASY (Assembly)',
        'VMC',
        'Machine / Drawing Operation',
        'W/C (Wire Cutting)',
        'F.ASY (Final Assembly)',
        'Trial',
        'H/T (Heat Treatment)',
        'Tool Final Date',
      ];

      for (int i = 0; i < expectedNames.length; i++) {
        expect(stages[i].sequence, equals(i + 1));
        expect(stages[i].name, equals(expectedNames[i]));
      }
    });

    test('ProductionOrder serialization preserves productionType field', () {
      final order = ProductionOrder(
        id: 'ord_123',
        orderNumber: 'WO-12345',
        productName: 'Sample Die',
        targetQuantity: 100,
        unit: 'PCS',
        status: 'scheduled',
        priority: 'high',
        productionType: ProductionWorkflows.cutting,
      );

      final map = order.toMap();
      expect(map['productionType'], equals('CUTTING'));

      final nonCutOrder = order.copyWith(productionType: ProductionWorkflows.nonCutting);
      expect(nonCutOrder.isNonCutting, isTrue);
      expect(nonCutOrder.isCutting, isFalse);

      final withBom = order.copyWith(
        bomId: 'bom_v2',
        bomVersion: 2,
        bomRevision: 'Mod V2',
      );
      final bomMap = withBom.toMap();
      expect(bomMap['bomId'], equals('bom_v2'));
      expect(bomMap['bomVersion'], equals(2));
      expect(bomMap['bomRevision'], equals('Mod V2'));

      final modOrder = withBom.copyWith(
        parentOrderId: 'ord_123',
        modificationNumber: 1,
        productName: 'Sample Die - Mod 1',
      );
      final modMap = modOrder.toMap();
      expect(modMap['parentOrderId'], equals('ord_123'));
      expect(modMap['modificationNumber'], equals(1));
    });

    test('Modification serial naming increments cleanly from completed parent or prior mods', () {
      const parent = ProductionOrder(
        id: 'o1',
        orderNumber: 'WO-861139',
        productName: 'BRACKET1',
        targetQuantity: 100,
        unit: 'PCS',
        status: 'completed',
        priority: 'normal',
      );

      final first = ProductionOrder.buildNextModificationName(
        parent.productName,
        [parent],
      );
      expect(first.modNumber, equals(1));
      expect(first.productName, equals('BRACKET1 - Mod 1'));
      expect(
        ProductionOrder.buildNextModificationOrderNumber(parent.orderNumber, first.modNumber),
        equals('WO-861139-MOD1'),
      );

      final existingMod1 = parent.copyWith(
        id: 'o2',
        orderNumber: 'WO-861139-MOD1',
        productName: 'BRACKET1 - Mod 1',
        modificationNumber: 1,
      );
      final second = ProductionOrder.buildNextModificationName(
        existingMod1.productName,
        [parent, existingMod1],
      );
      expect(second.modNumber, equals(2));
      expect(second.productName, equals('BRACKET1 - Mod 2'));
      expect(
        ProductionOrder.buildNextModificationOrderNumber(existingMod1.orderNumber, second.modNumber),
        equals('WO-861139-MOD2'),
      );
      expect(ProductionOrder.baseProductName('BRACKET1 - Mod 2'), equals('BRACKET1'));
    });
  });
}
