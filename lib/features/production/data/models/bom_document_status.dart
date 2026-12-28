import 'package:cloud_firestore/cloud_firestore.dart';

/// Customer documents belong to the work order. Replacing its workflow or
/// reusing the same product BOM must not reset or share the answers.
enum BomDocument {
  quotation('quotationIssued', 'Quotation issued'),
  customerPo('poReceived', 'Customer PO received');

  const BomDocument(this.field, this.label);
  final String field;
  final String label;
  String get updatedField => '${field}UpdatedAt';

  // Only patch one answer. A simultaneous edit to the other answer survives.
  Map<String, dynamic> update(bool value) => {
    field: value,
    updatedField: FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

class BomDocumentStatus {
  const BomDocumentStatus({
    this.quotationIssued,
    this.poReceived,
    this.quotationUpdatedAt,
    this.poUpdatedAt,
  });

  // Null distinguishes a previously untracked order from a confirmed "No".
  final bool? quotationIssued;
  final bool? poReceived;
  final DateTime? quotationUpdatedAt;
  final DateTime? poUpdatedAt;

  bool? answer(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationIssued,
    BomDocument.customerPo => poReceived,
  };

  DateTime? updatedAt(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationUpdatedAt,
    BomDocument.customerPo => poUpdatedAt,
  };

  factory BomDocumentStatus.fromMap(Map<String, dynamic> data) {
    bool? read(BomDocument document) {
      final value = data[document.field];
      return value is bool ? value : null;
    }

    DateTime? date(BomDocument document) {
      final value = data[document.updatedField];
      return value is Timestamp ? value.toDate() : null;
    }

    return BomDocumentStatus(
      quotationIssued: read(BomDocument.quotation),
      poReceived: read(BomDocument.customerPo),
      quotationUpdatedAt: date(BomDocument.quotation),
      poUpdatedAt: date(BomDocument.customerPo),
    );
  }

  Map<String, dynamic> toMap() => {
    for (final doc in BomDocument.values) ...{
      if (answer(doc) != null) doc.field: answer(doc),
      if (updatedAt(doc) case final date?) doc.updatedField: Timestamp.fromDate(date),
    },
  };
}
