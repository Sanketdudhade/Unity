import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';

void main() {
  test('AuditLogEntry parses map, categorizes, summarizes, and matches search', () {
    final entry = AuditLogEntry.fromMap('log1', {
      'actorUid': 'admin1',
      'actorName': 'Sanket',
      'action': 'JOBWORK_PO_CREATED',
      'entityType': 'JOBWORK_PO',
      'entityId': 'po_1',
      'details': {
        'poNumber': '345/2026-27',
        'poType': 'M_G',
        'vendorName': 'SANKET ENGINEERING',
        'grandTotal': 3571.52,
      },
      'timestamp': '2026-12-31T10:30:00Z',
    });

    expect(entry.actorUid, 'admin1');
    expect(entry.actorName, 'Sanket');
    expect(entry.category, 'PO');
    expect(entry.actionLabel, 'Jobwork Po Created');
    expect(entry.summary, contains('PO 345/2026-27'));
    expect(entry.summary, contains('Rs. 3571.52'));
    expect(entry.timestamp, isNotNull);
    expect(entry.matchesSearch('345/2026'), isTrue);
    expect(entry.matchesSearch('nonexistent'), isFalse);
  });

  test('AuditLogEntry handles missing optional fields and categories cleanly', () {
    final stage = AuditLogEntry.fromMap('log2', {
      'actorUid': 'a1',
      'action': 'STAGE_APPROVED',
      'entityType': 'PROCESS_STAGE',
      'entityId': 'ord1/p1',
      'details': {'stageName': 'VMC'},
    });
    expect(stage.actorName, 'Unknown Admin');
    expect(stage.category, 'STAGE');
    expect(stage.summary, 'VMC');

    final export = AuditLogEntry.fromMap('log3', {
      'actorUid': 'a1',
      'action': 'PRODUCT_REPORT_EXPORT',
      'entityType': 'PRODUCT_REPORT',
      'entityId': 'ALL',
      'details': {'format': 'XLSX', 'recordCount': 12},
    });
    expect(export.category, 'EXPORT');
    expect(export.summary, 'Format: XLSX • 12 records');

    final product = AuditLogEntry.fromMap('log4', {
      'actorUid': 'a1',
      'action': 'PRODUCT_DELETED',
      'entityType': 'PRODUCT',
      'entityId': 'p1',
      'details': {'partCode': 'UT-3189', 'productName': 'BLANKING TOOL', 'deletedOrders': 2},
    });
    expect(product.category, 'PRODUCT');
    expect(product.summary, 'UT-3189 • BLANKING TOOL • 2 related order(s) deleted');

    final order = AuditLogEntry.fromMap('log5', {
      'actorUid': 'a1',
      'action': 'WORK_ORDER_CREATED',
      'entityType': 'PRODUCTION_ORDER',
      'entityId': 'o1',
      'details': {'orderNumber': '3189', 'productName': 'BLANKING TOOL'},
    });
    expect(order.category, 'ORDER');
    expect(order.summary, 'Order 3189 • BLANKING TOOL');

    final quote = AuditLogEntry.fromMap('log6', {
      'actorUid': 'a1',
      'action': 'QUOTATION_CREATED',
      'entityType': 'QUOTATION',
      'entityId': 'q1',
      'details': {'quotationNumber': 'QT-001', 'customerName': 'ACME', 'grandTotal': 12000.0},
    });
    expect(quote.category, 'QUOTATION');
    expect(quote.summary, contains('Quotation QT-001'));

    final invoice = AuditLogEntry.fromMap('log7', {
      'actorUid': 'a1',
      'action': 'INVOICE_PAYMENT_RECORDED',
      'entityType': 'INVOICE',
      'entityId': 'inv1',
      'details': {'invoiceNumber': 'INV-010', 'amount': 5000.0},
    });
    expect(invoice.category, 'INVOICE');
    expect(invoice.summary, contains('Invoice INV-010'));
    expect(invoice.summary, contains('Rs. 5000.00'));
  });
}
