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
  String get assigneeUidField => '${field}AssigneeUid';
  String get assigneeNameField => '${field}AssigneeName';

  // Only patch one answer. A simultaneous edit to the other answer survives.
  Map<String, dynamic> update(bool value) => {
    field: value,
    updatedField: FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  // Only patch one document's assignee. Empty/null clears the assignment so
  // only admins can view and update that document.
  Map<String, dynamic> assignUpdate({
    required String? uid,
    required String? name,
  }) {
    final cleanUid = uid?.trim() ?? '';
    final cleanName = name?.trim() ?? '';
    return {
      assigneeUidField: cleanUid.isEmpty ? FieldValue.delete() : cleanUid,
      assigneeNameField:
          (cleanUid.isEmpty || cleanName.isEmpty) ? FieldValue.delete() : cleanName,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}

class BomDocumentStatus {
  const BomDocumentStatus({
    this.quotationIssued,
    this.poReceived,
    this.quotationUpdatedAt,
    this.poUpdatedAt,
    this.quotationAssigneeUid,
    this.quotationAssigneeName,
    this.poAssigneeUid,
    this.poAssigneeName,
  });

  // Null distinguishes a previously untracked order from a confirmed "No".
  final bool? quotationIssued;
  final bool? poReceived;
  final DateTime? quotationUpdatedAt;
  final DateTime? poUpdatedAt;
  final String? quotationAssigneeUid;
  final String? quotationAssigneeName;
  final String? poAssigneeUid;
  final String? poAssigneeName;

  bool? answer(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationIssued,
    BomDocument.customerPo => poReceived,
  };

  DateTime? updatedAt(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationUpdatedAt,
    BomDocument.customerPo => poUpdatedAt,
  };

  String? assigneeUid(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationAssigneeUid,
    BomDocument.customerPo => poAssigneeUid,
  };

  String? assigneeName(BomDocument document) => switch (document) {
    BomDocument.quotation => quotationAssigneeName,
    BomDocument.customerPo => poAssigneeName,
  };

  bool isAssignedTo(BomDocument document, String uid) {
    final cleanUid = uid.trim();
    final assigned = (assigneeUid(document) ?? '').trim();
    return cleanUid.isNotEmpty && assigned == cleanUid;
  }

  bool canView(
    BomDocument document, {
    required bool isAdmin,
    required String uid,
  }) => isAdmin || isAssignedTo(document, uid);

  List<BomDocument> visibleDocuments({
    required bool isAdmin,
    required String uid,
  }) => [
    for (final doc in BomDocument.values)
      if (canView(doc, isAdmin: isAdmin, uid: uid)) doc,
  ];

  factory BomDocumentStatus.fromMap(Map<String, dynamic> data) {
    bool? read(BomDocument document) {
      final value = data[document.field];
      return value is bool ? value : null;
    }

    DateTime? date(BomDocument document) {
      final value = data[document.updatedField];
      return value is Timestamp ? value.toDate() : null;
    }

    String? text(String key) {
      final value = data[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return BomDocumentStatus(
      quotationIssued: read(BomDocument.quotation),
      poReceived: read(BomDocument.customerPo),
      quotationUpdatedAt: date(BomDocument.quotation),
      poUpdatedAt: date(BomDocument.customerPo),
      quotationAssigneeUid: text(BomDocument.quotation.assigneeUidField),
      quotationAssigneeName: text(BomDocument.quotation.assigneeNameField),
      poAssigneeUid: text(BomDocument.customerPo.assigneeUidField),
      poAssigneeName: text(BomDocument.customerPo.assigneeNameField),
    );
  }

  Map<String, dynamic> toMap() => {
    for (final doc in BomDocument.values) ...{
      if (answer(doc) != null) doc.field: answer(doc),
      if (updatedAt(doc) case final date?) doc.updatedField: Timestamp.fromDate(date),
      if (assigneeUid(doc) case final uid? when uid.trim().isNotEmpty)
        doc.assigneeUidField: uid.trim(),
      if (assigneeName(doc) case final name? when name.trim().isNotEmpty)
        doc.assigneeNameField: name.trim(),
    },
  };
}
