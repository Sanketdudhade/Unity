import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:unity/core/constants/firestore_paths.dart';

/// Append-only audit entry stored in `organizations/{orgId}/auditLogs`.
class AuditLogEntry {
  final String id;
  final String actorUid;
  final String actorName;
  final String action;
  final String entityType;
  final String entityId;
  final Map<String, dynamic> details;
  final DateTime? timestamp;

  const AuditLogEntry({
    required this.id,
    required this.actorUid,
    required this.actorName,
    required this.action,
    required this.entityType,
    required this.entityId,
    this.details = const {},
    this.timestamp,
  });

  factory AuditLogEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      AuditLogEntry.fromMap(doc.id, doc.data() ?? const {});

  factory AuditLogEntry.fromMap(String id, Map<String, dynamic> data) {
    final rawTime = data['timestamp'];
    DateTime? timestamp;
    if (rawTime is Timestamp) {
      timestamp = rawTime.toDate();
    } else if (rawTime is DateTime) {
      timestamp = rawTime;
    } else if (rawTime is String) {
      timestamp = DateTime.tryParse(rawTime);
    }

    final rawDetails = data['details'];
    return AuditLogEntry(
      id: id,
      actorUid: (data['actorUid'] as String? ?? '').trim(),
      actorName: (data['actorName'] as String? ?? '').trim().isEmpty
          ? 'Unknown Admin'
          : (data['actorName'] as String).trim(),
      action: (data['action'] as String? ?? 'ACTION').trim(),
      entityType: (data['entityType'] as String? ?? '').trim(),
      entityId: (data['entityId'] as String? ?? '').trim(),
      details: rawDetails is Map ? Map<String, dynamic>.from(rawDetails) : const {},
      timestamp: timestamp,
    );
  }

  /// Coarse filter bucket for the Admin Logs & Work screen.
  String get category {
    final a = action.toUpperCase();
    final e = entityType.toUpperCase();
    if (a.contains('EXPORT') || e.contains('REPORT')) return 'EXPORT';
    if (a.contains('JOBWORK_PO') || e == 'JOBWORK_PO') return 'PO';
    if (a.contains('QUOTATION') || e == 'QUOTATION') return 'QUOTATION';
    if (a.contains('INVOICE') || e == 'INVOICE') return 'INVOICE';
    if (a.contains('PRODUCT') || e == 'PRODUCT') return 'PRODUCT';
    if (a.contains('WORK_ORDER') || e == 'PRODUCTION_ORDER') return 'ORDER';
    if (a.contains('STAGE') || e.contains('STAGE') || e.contains('PROCESS')) return 'STAGE';
    return 'OTHER';
  }

  String get actionLabel => action
      .replaceAll('_', ' ')
      .toLowerCase()
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  String get summary {
    final parts = <String>[];
    if (details['poNumber'] != null) parts.add('PO ${details['poNumber']}');
    if (details['quotationNumber'] != null && '${details['quotationNumber']}'.trim().isNotEmpty) {
      parts.add('Quotation ${details['quotationNumber']}');
    }
    if (details['invoiceNumber'] != null && '${details['invoiceNumber']}'.trim().isNotEmpty) {
      parts.add('Invoice ${details['invoiceNumber']}');
    }
    if (details['customerName'] != null && '${details['customerName']}'.trim().isNotEmpty) {
      parts.add('${details['customerName']}');
    }
    if (details['status'] != null && '${details['status']}'.trim().isNotEmpty) {
      parts.add('Status: ${details['status']}');
    }
    if (details['amount'] != null) {
      final amt = details['amount'];
      parts.add('Rs. ${amt is num ? amt.toStringAsFixed(2) : amt}');
    }
    if (details['poType'] != null) parts.add('${details['poType']}');
    if (details['vendorName'] != null) parts.add('${details['vendorName']}');
    if (details['orderNumber'] != null) parts.add('Order ${details['orderNumber']}');
    if (details['partCode'] != null && '${details['partCode']}'.trim().isNotEmpty) {
      parts.add('${details['partCode']}');
    }
    if (details['productName'] != null && '${details['productName']}'.trim().isNotEmpty) {
      parts.add('${details['productName']}');
    }
    if (details['deletedOrders'] is num && (details['deletedOrders'] as num) > 0) {
      parts.add('${details['deletedOrders']} related order(s) deleted');
    }
    if (details['stageName'] != null) parts.add('${details['stageName']}');
    if (details['reason'] != null && '${details['reason']}'.trim().isNotEmpty) {
      parts.add('Reason: ${details['reason']}');
    }
    if (details['notes'] != null && '${details['notes']}'.trim().isNotEmpty) {
      parts.add('${details['notes']}');
    }
    if (details['format'] != null) parts.add('Format: ${details['format']}');
    if (details['recordCount'] != null) parts.add('${details['recordCount']} records');
    if (details['grandTotal'] != null) {
      final total = details['grandTotal'];
      final text = total is num ? total.toStringAsFixed(2) : '$total';
      parts.add('Rs. $text');
    }
    if (parts.isNotEmpty) return parts.join(' • ');
    if (entityId.isNotEmpty) return '$entityType: $entityId';
    return entityType;
  }

  bool matchesSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return actorName.toLowerCase().contains(q) ||
        action.toLowerCase().contains(q) ||
        actionLabel.toLowerCase().contains(q) ||
        entityType.toLowerCase().contains(q) ||
        entityId.toLowerCase().contains(q) ||
        summary.toLowerCase().contains(q);
  }
}

/// Shared append-only audit logger. Errors are swallowed so logging never blocks user flows.
class AuditLogService {
  AuditLogService._();

  static Future<void> log({
    required FirebaseFirestore firestore,
    required String orgId,
    required String actorUid,
    required String actorName,
    required String action,
    required String entityType,
    required String entityId,
    Map<String, dynamic> details = const {},
  }) async {
    if (orgId.trim().isEmpty || actorUid.trim().isEmpty) return;
    try {
      await firestore.collection(FirestorePaths.auditLogsCollection(orgId)).add({
        'actorUid': actorUid,
        'actorName': actorName.trim().isEmpty ? 'Admin' : actorName.trim(),
        'action': action,
        'entityType': entityType,
        'entityId': entityId,
        'details': details,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Never block primary admin action if audit logging fails.
    }
  }
}
