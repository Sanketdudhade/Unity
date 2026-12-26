import 'package:cloud_firestore/cloud_firestore.dart';

/// Immutable daily update log for a single manufacturing stage in a production order.
/// Scoped under: `/organizations/{orgId}/productionOrders/{orderId}/processes/{processId}/updates/{updateId}`
class ProcessUpdateModel {
  final String id;
  final String actorUid;
  final String actorName;
  final int deltaCompletedQty;
  final double? hoursSpent;
  final String? blockerReason;
  final String notes;
  final List<String> attachmentRefs;
  final String? blockerStatus; // null/'OPEN', 'RESOLVED', 'SKIPPED'
  final String? blockerResolvedByUid;
  final String? blockerResolvedByName;
  final DateTime? blockerResolvedAt;
  final String? reworkStatus; // null/'OPEN', 'DONE'
  final String? reworkCompletedByUid;
  final String? reworkCompletedByName;
  final DateTime? reworkCompletedAt;
  final DateTime? createdAt;

  const ProcessUpdateModel({
    required this.id,
    required this.actorUid,
    required this.actorName,
    required this.deltaCompletedQty,
    this.hoursSpent,
    this.blockerReason,
    this.notes = '',
    this.attachmentRefs = const [],
    this.blockerStatus,
    this.blockerResolvedByUid,
    this.blockerResolvedByName,
    this.blockerResolvedAt,
    this.reworkStatus,
    this.reworkCompletedByUid,
    this.reworkCompletedByName,
    this.reworkCompletedAt,
    this.createdAt,
  });

  factory ProcessUpdateModel.fromFirestore(DocumentSnapshot doc) {
    return ProcessUpdateModel.fromMap(
      doc.id,
      (doc.data() as Map<String, dynamic>?) ?? {},
    );
  }

  factory ProcessUpdateModel.fromMap(String id, Map<String, dynamic> data) {
    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      return null;
    }

    return ProcessUpdateModel(
      id: id,
      actorUid: data['actorUid'] as String? ?? '',
      actorName: data['actorName'] as String? ?? 'Operator',
      deltaCompletedQty: (data['deltaCompletedQty'] as num?)?.toInt() ?? 0,
      hoursSpent: (data['hoursSpent'] as num?)?.toDouble(),
      blockerReason: data['blockerReason'] as String?,
      notes: data['notes'] as String? ?? '',
      attachmentRefs: (data['attachmentRefs'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      blockerStatus: (data['blockerStatus'] as String?)?.toUpperCase(),
      blockerResolvedByUid: data['blockerResolvedByUid'] as String?,
      blockerResolvedByName: data['blockerResolvedByName'] as String?,
      blockerResolvedAt: parseDate(data['blockerResolvedAt']),
      reworkStatus: (data['reworkStatus'] as String?)?.toUpperCase(),
      reworkCompletedByUid: data['reworkCompletedByUid'] as String?,
      reworkCompletedByName: data['reworkCompletedByName'] as String?,
      reworkCompletedAt: parseDate(data['reworkCompletedAt']),
      createdAt: parseDate(data['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'actorUid': actorUid,
      'actorName': actorName,
      'deltaCompletedQty': deltaCompletedQty,
      'hoursSpent': hoursSpent,
      'blockerReason': blockerReason,
      'notes': notes.trim(),
      'attachmentRefs': attachmentRefs,
      if (blockerStatus != null) 'blockerStatus': blockerStatus,
      if (blockerResolvedByUid != null) 'blockerResolvedByUid': blockerResolvedByUid,
      if (blockerResolvedByName != null) 'blockerResolvedByName': blockerResolvedByName,
      if (blockerResolvedAt != null) 'blockerResolvedAt': Timestamp.fromDate(blockerResolvedAt!),
      if (reworkStatus != null) 'reworkStatus': reworkStatus,
      if (reworkCompletedByUid != null) 'reworkCompletedByUid': reworkCompletedByUid,
      if (reworkCompletedByName != null) 'reworkCompletedByName': reworkCompletedByName,
      if (reworkCompletedAt != null) 'reworkCompletedAt': Timestamp.fromDate(reworkCompletedAt!),
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : FieldValue.serverTimestamp(),
    };
  }

  bool get isReworkNote => notes.trim().startsWith('Rework required:');
  bool get isReworkDone => isReworkNote && reworkStatus == 'DONE';
  bool get isReworkOpen => isReworkNote && !isReworkDone;
  bool get hasBlocker =>
      !isReworkNote && blockerReason != null && blockerReason!.trim().isNotEmpty;
  bool get isBlockerResolved => hasBlocker && blockerStatus == 'RESOLVED';
  bool get isBlockerSkipped => hasBlocker && blockerStatus == 'SKIPPED';
  bool get isBlockerOpen => hasBlocker && !isBlockerResolved && !isBlockerSkipped;
}
