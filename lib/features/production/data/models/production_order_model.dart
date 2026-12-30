import 'package:cloud_firestore/cloud_firestore.dart';
import 'bom_document_status.dart';

class ProductionOrder {
  final String id;
  final String orderNumber;
  final String productName;
  final double targetQuantity;
  final double completedQuantity;
  final String unit;
  final String status; // 'scheduled', 'in_production', 'completed', 'on_hold'
  final String priority; // 'normal', 'high', 'urgent'
  final String productionType; // 'CUTTING', 'NON_CUTTING'
  final DateTime? startDate;
  final DateTime? dueDate;
  final String customerName;
  final String notes;
  final String? bomId;
  final int? bomVersion;
  final String? bomRevision;
  final BomDocumentStatus bomDocuments;
  final String? parentOrderId;
  final int? modificationNumber;
  final DateTime? updatedAt;

  const ProductionOrder({
    required this.id,
    required this.orderNumber,
    required this.productName,
    required this.targetQuantity,
    this.completedQuantity = 0.0,
    required this.unit,
    required this.status,
    required this.priority,
    this.productionType = 'CUTTING',
    this.startDate,
    this.dueDate,
    this.customerName = '',
    this.notes = '',
    this.bomId,
    this.bomVersion,
    this.bomRevision,
    this.bomDocuments = const BomDocumentStatus(),
    this.parentOrderId,
    this.modificationNumber,
    this.updatedAt,
  });

  static final RegExp _modNameSuffixPattern =
      RegExp(r'\s*-\s*mod\s*(\d+)$', caseSensitive: false);
  static final RegExp _modOrderSuffixPattern =
      RegExp(r'-MOD\d+$', caseSensitive: false);
  static final RegExp _orderNumberChunkPattern = RegExp(r'\d+|\D+');

  /// Natural descending sort by [orderNumber] so latest work orders appear
  /// first (`10000` before `3190` before `3189`, `WO-100-MOD1` before `WO-100`).
  static int compareByOrderNumber(ProductionOrder a, ProductionOrder b) {
    final aChunks = _orderNumberChunkPattern
        .allMatches(a.orderNumber.trim())
        .map((m) => m.group(0)!)
        .toList();
    final bChunks = _orderNumberChunkPattern
        .allMatches(b.orderNumber.trim())
        .map((m) => m.group(0)!)
        .toList();
    final len = aChunks.length < bChunks.length ? aChunks.length : bChunks.length;
    for (var i = 0; i < len; i++) {
      final ac = aChunks[i];
      final bc = bChunks[i];
      final an = BigInt.tryParse(ac);
      final bn = BigInt.tryParse(bc);
      final cmp = (an != null && bn != null)
          ? bn.compareTo(an)
          : bc.toLowerCase().compareTo(ac.toLowerCase());
      if (cmp != 0) return cmp;
    }
    final lenCmp = bChunks.length.compareTo(aChunks.length);
    return lenCmp != 0 ? lenCmp : b.id.compareTo(a.id);
  }

  /// Strips trailing `- Mod N` suffix so modification batches match their base product.
  static String baseProductName(String productName) {
    return productName.trim().replaceAll(_modNameSuffixPattern, '').trim();
  }

  /// Generates the next modification batch name (e.g. `BRACKET1 - Mod 1`, `BRACKET1 - Mod 2`).
  static ({String productName, int modNumber}) buildNextModificationName(
    String parentProductName,
    List<ProductionOrder> existingOrders,
  ) {
    final base = baseProductName(parentProductName);
    final baseLower = base.toLowerCase();
    int maxMod = 0;

    for (final o in existingOrders) {
      if (baseProductName(o.productName).toLowerCase() != baseLower) continue;
      if (o.modificationNumber != null && o.modificationNumber! > maxMod) {
        maxMod = o.modificationNumber!;
      }
      final match = _modNameSuffixPattern.firstMatch(o.productName.trim());
      if (match != null) {
        final parsed = int.tryParse(match.group(1) ?? '');
        if (parsed != null && parsed > maxMod) {
          maxMod = parsed;
        }
      }
    }

    final nextMod = maxMod + 1;
    return (productName: '$base - Mod $nextMod', modNumber: nextMod);
  }

  /// Generates a sequential modification work order number (`WO-861139-MOD1`, etc.).
  static String buildNextModificationOrderNumber(
    String parentOrderNumber,
    int modNumber,
  ) {
    final base = parentOrderNumber.trim().replaceAll(_modOrderSuffixPattern, '').trim();
    return '${base.isEmpty ? 'WO' : base}-MOD$modNumber';
  }

  bool get isCutting => productionType.toUpperCase() == 'CUTTING';
  bool get isNonCutting => productionType.toUpperCase() == 'NON_CUTTING';

  bool get isInProduction => status.toLowerCase() == 'in_production';
  bool get isCompleted => status.toLowerCase() == 'completed';
  bool get isScheduled => status.toLowerCase() == 'scheduled';
  bool get isOnHold => status.toLowerCase() == 'on_hold';

  double get progressPercentage {
    if (targetQuantity <= 0) return 0.0;
    return (completedQuantity / targetQuantity).clamp(0.0, 1.0);
  }

  factory ProductionOrder.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};

    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      return null;
    }

    return ProductionOrder(
      id: doc.id,
      orderNumber: data['orderNumber'] as String? ?? 'WO-NEW',
      productName: data['productName'] as String? ?? 'Custom Part',
      targetQuantity: (data['targetQuantity'] as num?)?.toDouble() ?? 100.0,
      completedQuantity: (data['completedQuantity'] as num?)?.toDouble() ?? 0.0,
      unit: data['unit'] as String? ?? 'pcs',
      status: data['status'] as String? ?? 'scheduled',
      priority: data['priority'] as String? ?? 'normal',
      productionType: (data['productionType'] as String? ?? 'CUTTING').toUpperCase(),
      startDate: parseDate(data['startDate']),
      dueDate: parseDate(data['dueDate']),
      customerName: data['customerName'] as String? ?? '',
      notes: data['notes'] as String? ?? '',
      bomId: data['bomId'] as String?,
      bomVersion: (data['bomVersion'] as num?)?.toInt(),
      bomRevision: data['bomRevision'] as String?,
      bomDocuments: BomDocumentStatus.fromMap(data),
      parentOrderId: data['parentOrderId'] as String?,
      modificationNumber: (data['modificationNumber'] as num?)?.toInt(),
      updatedAt: parseDate(data['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'orderNumber': orderNumber.trim().toUpperCase(),
      'productName': productName.trim(),
      'targetQuantity': targetQuantity,
      'completedQuantity': completedQuantity,
      'unit': unit.trim(),
      'status': status.toLowerCase(),
      'priority': priority.toLowerCase(),
      'productionType': productionType.toUpperCase(),
      'startDate': startDate != null ? Timestamp.fromDate(startDate!) : null,
      'dueDate': dueDate != null ? Timestamp.fromDate(dueDate!) : null,
      'customerName': customerName.trim(),
      'notes': notes.trim(),
      if (bomId != null && bomId!.isNotEmpty) 'bomId': bomId,
      if (bomVersion != null) 'bomVersion': bomVersion,
      if (bomRevision != null && bomRevision!.isNotEmpty) 'bomRevision': bomRevision,
      ...bomDocuments.toMap(),
      if (parentOrderId != null && parentOrderId!.isNotEmpty) 'parentOrderId': parentOrderId,
      if (modificationNumber != null) 'modificationNumber': modificationNumber,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  ProductionOrder copyWith({
    String? id,
    String? orderNumber,
    String? productName,
    double? targetQuantity,
    double? completedQuantity,
    String? unit,
    String? status,
    String? priority,
    String? productionType,
    DateTime? startDate,
    DateTime? dueDate,
    String? customerName,
    String? notes,
    String? bomId,
    int? bomVersion,
    String? bomRevision,
    BomDocumentStatus? bomDocuments,
    String? parentOrderId,
    int? modificationNumber,
    DateTime? updatedAt,
  }) {
    return ProductionOrder(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      productName: productName ?? this.productName,
      targetQuantity: targetQuantity ?? this.targetQuantity,
      completedQuantity: completedQuantity ?? this.completedQuantity,
      unit: unit ?? this.unit,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      productionType: productionType ?? this.productionType,
      startDate: startDate ?? this.startDate,
      dueDate: dueDate ?? this.dueDate,
      customerName: customerName ?? this.customerName,
      notes: notes ?? this.notes,
      bomId: bomId ?? this.bomId,
      bomVersion: bomVersion ?? this.bomVersion,
      bomRevision: bomRevision ?? this.bomRevision,
      bomDocuments: bomDocuments ?? this.bomDocuments,
      parentOrderId: parentOrderId ?? this.parentOrderId,
      modificationNumber: modificationNumber ?? this.modificationNumber,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
