import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';

ProductionOrder _order(String id, String number) => ProductionOrder(
      id: id,
      orderNumber: number,
      productName: 'Part $id',
      targetQuantity: 1,
      unit: 'NOS',
      status: 'in_production',
      priority: 'normal',
    );

void main() {
  test('compareByOrderNumber sorts numeric, prefixed, and MOD numbers naturally', () {
    final orders = [
      _order('5', 'WO-3189-MOD2'),
      _order('1', '10000'),
      _order('4', 'WO-3189-MOD1'),
      _order('2', '3189'),
      _order('3', 'WO-3189'),
      _order('6', '3190'),
    ]..sort(ProductionOrder.compareByOrderNumber);

    expect(
      orders.map((o) => o.orderNumber).toList(),
      ['WO-3189-MOD2', 'WO-3189-MOD1', 'WO-3189', '10000', '3190', '3189'],
    );
  });
}
