import 'package:cloud_firestore/cloud_firestore.dart';
import 'production_workflows.dart';
import 'sub_process_model.dart';

/// Represents a single process stage within a production order, snapshotted from a template.
class OrderProcessModel {
  final String id;
  final String orderId;
  final String templateStepId;
  final String name;
  final int sequence;
  final List<int> dependsOnStepSequence;
  final String assignedEmployeeUid;
  final String assignedEmployeeName;
  final List<String> assignedEmployeeUids;
  final List<String> assignedEmployeeNames;
  final int targetQty;
  final int completedQty;
  final String status;
  final DateTime? dueAt;
  final DateTime? plannedStartDate;
  final DateTime? plannedEndDate;
  final DateTime? startedAt;
  final DateTime? employeeCompletedAt;
  final DateTime? completedAt;
  final String startedByUid;
  final String startedByName;
  final String completedByUid;
  final String completedByName;
  final int expectedDurationHours;
  final String? approvedBy;
  final String reworkReason;
  final String notes;
  final bool? _hasOpenBlocker;
  final List<String> selectedBomItemIds;
  final List<SubProcessModel> subProcesses;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const OrderProcessModel({
    required this.id,
    this.orderId = '',
    required this.templateStepId,
    required this.name,
    required this.sequence,
    this.dependsOnStepSequence = const [],
    this.assignedEmployeeUid = '',
    this.assignedEmployeeName = 'Unassigned',
    this.assignedEmployeeUids = const [],
    this.assignedEmployeeNames = const [],
    required this.targetQty,
    this.completedQty = 0,
    this.status = 'NOT_STARTED',
    this.dueAt,
    this.plannedStartDate,
    this.plannedEndDate,
    this.startedAt,
    this.employeeCompletedAt,
    this.completedAt,
    this.startedByUid = '',
    this.startedByName = '',
    this.completedByUid = '',
    this.completedByName = '',
    this.expectedDurationHours = 0,
    this.approvedBy,
    this.reworkReason = '',
    this.notes = '',
    bool hasOpenBlocker = false,
    this.selectedBomItemIds = const [],
    this.subProcesses = const [],
    this.createdAt,
    this.updatedAt,
  }) : _hasOpenBlocker = hasOpenBlocker;

  // The 17-stage template puts BOM release at step 7, not step 1.
  bool get isBomStage => RegExp(
    r'^(BOM|BILL OF MATERIALS?)(\b|_)',
    caseSensitive: false,
  ).hasMatch(name.trim());

  bool get isNotStarted => status == 'NOT_STARTED';
  bool get isAssigned => status == 'ASSIGNED';
  bool get isInProgress => status == 'IN_PROGRESS';
  bool get isBlocked => status == 'BLOCKED';
  bool get isPendingApproval => status == 'PENDING_APPROVAL';
  bool get isCompleted => status == 'COMPLETED';
  bool get isReworkRequired => status == 'REWORK_REQUIRED';
  bool get isCancelled => status == 'CANCELLED';
  bool get hasOpenBlocker => _hasOpenBlocker ?? false;
  bool get showBlockerIndicator => !isCompleted && (isBlocked || hasOpenBlocker);

  /// Timestamp when the employee completed this stage (submitted for sign-off or directly completed).
  DateTime? get effectiveCompletedAt => employeeCompletedAt ?? completedAt;

  /// Returns true if an allotted [plannedEndDate] exists and the stage was not completed by end of that day.
  bool isOverdue([DateTime? now]) {
    final targetEnd = plannedEndDate;
    if (targetEnd == null) return false;
    final deadline = DateTime(targetEnd.year, targetEnd.month, targetEnd.day, 23, 59, 59, 999);
    final completed = effectiveCompletedAt;
    if (completed != null) {
      return completed.isAfter(deadline);
    }
    if (isCompleted || isPendingApproval) return false;
    return (now ?? DateTime.now()).isAfter(deadline);
  }

  /// Actual working duration between start and employee completion (or approval if unrecorded).
  Duration? get workDuration {
    final end = effectiveCompletedAt;
    if (startedAt == null || end == null) return null;
    final diff = end.difference(startedAt!);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Expected duration in hours from snapshot or standard workflow definition.
  int get resolvedExpectedDurationHours {
    if (expectedDurationHours > 0) return expectedDurationHours;
    return ProductionWorkflows.getDefaultDurationHours(
      templateStepId: templateStepId,
      stageName: name,
    );
  }

  /// All assigned operator UIDs (supports both legacy single field and multi-operator list).
  List<String> get resolvedAssignedUids {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in assignedEmployeeUids) {
      final clean = raw.trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        result.add(clean);
      }
    }
    if (result.isEmpty) {
      final legacy = assignedEmployeeUid.trim();
      if (legacy.isNotEmpty) result.add(legacy);
    }
    return result;
  }

  /// All assigned operator display names (excluding 'Unassigned').
  List<String> get resolvedAssignedNames {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in assignedEmployeeNames) {
      final clean = raw.trim();
      if (clean.isNotEmpty &&
          clean.toLowerCase() != 'unassigned' &&
          seen.add(clean.toLowerCase())) {
        result.add(clean);
      }
    }
    if (result.isEmpty) {
      final legacy = assignedEmployeeName.trim();
      if (legacy.isNotEmpty && legacy.toLowerCase() != 'unassigned') {
        result.add(legacy);
      }
    }
    return result;
  }

  /// True when at least one operator is assigned to this stage.
  bool get hasAssignedOperator =>
      resolvedAssignedUids.isNotEmpty || resolvedAssignedNames.isNotEmpty;

  /// Comma-separated operator names, or 'Unassigned' when none.
  String get assignedOperatorsDisplay =>
      resolvedAssignedNames.isNotEmpty ? resolvedAssignedNames.join(', ') : 'Unassigned';

  /// Returns true if [uid] or [fullName] matches any operator assigned to this stage.
  bool isAssignedTo(String uid, [String? fullName]) {
    final cleanUid = uid.trim();
    if (cleanUid.isNotEmpty && resolvedAssignedUids.contains(cleanUid)) {
      return true;
    }
    final cleanNameLower = (fullName ?? '').trim().toLowerCase();
    if (cleanNameLower.isNotEmpty) {
      return resolvedAssignedNames.any((n) => n.toLowerCase() == cleanNameLower);
    }
    return false;
  }

  /// Primary accountable worker UID for efficiency attribution.
  String get accountableWorkerUid {
    if (completedByUid.trim().isNotEmpty) return completedByUid.trim();
    if (startedByUid.trim().isNotEmpty) return startedByUid.trim();
    final uids = resolvedAssignedUids;
    return uids.isNotEmpty ? uids.first : '';
  }

  /// Primary accountable worker display name for efficiency attribution.
  String get accountableWorkerName {
    if (completedByName.trim().isNotEmpty) return completedByName.trim();
    if (startedByName.trim().isNotEmpty) return startedByName.trim();
    return assignedOperatorsDisplay;
  }

  /// Manufacturing stages from Step 4 to Step 11 allow modular sub-process definition & operator assignment.
  bool get allowsSubProcesses => sequence >= 4 && sequence <= 11;

  double get progressPercentage {
    if (targetQty <= 0) return 0.0;
    return (completedQty / targetQty).clamp(0.0, 1.0);
  }

  /// Verifies if this process step is unlocked given the completion state of all steps in the order.
  bool isUnlocked(Map<int, String> stepStatusesBySequence) {
    if (dependsOnStepSequence.isEmpty) return true;
    for (final seq in dependsOnStepSequence) {
      final status = stepStatusesBySequence[seq];
      if (status != 'COMPLETED') {
        return false;
      }
    }
    return true;
  }

  factory OrderProcessModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    final parentOrderId = doc.reference.parent.parent?.id ?? '';
    return OrderProcessModel.fromMap(doc.id, data, parentOrderId);
  }

  factory OrderProcessModel.fromMap(String id, Map<String, dynamic> data, [String defaultOrderId = '']) {
    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      return null;
    }

    final orderId = (data['orderId'] as String?)?.isNotEmpty == true
        ? data['orderId'] as String
        : defaultOrderId;

    final legacyUid = (data['assignedEmployeeUid'] as String? ?? '').trim();
    final legacyName = (data['assignedEmployeeName'] as String? ?? 'Unassigned').trim();
    final parsedUids = (data['assignedEmployeeUids'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList() ??
        <String>[];
    if (parsedUids.isEmpty && legacyUid.isNotEmpty) {
      parsedUids.add(legacyUid);
    }
    final parsedNames = (data['assignedEmployeeNames'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty && e.toLowerCase() != 'unassigned')
            .toList() ??
        <String>[];
    if (parsedNames.isEmpty &&
        legacyName.isNotEmpty &&
        legacyName.toLowerCase() != 'unassigned') {
      parsedNames.add(legacyName);
    }

    return OrderProcessModel(
      id: id,
      orderId: orderId,
      templateStepId: data['templateStepId'] as String? ?? '',
      name: data['name'] as String? ?? 'Stage',
      sequence: (data['sequence'] as num?)?.toInt() ?? 1,
      dependsOnStepSequence: (data['dependsOnStepSequence'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          [],
      assignedEmployeeUid: legacyUid.isNotEmpty
          ? legacyUid
          : (parsedUids.isNotEmpty ? parsedUids.first : ''),
      assignedEmployeeName: parsedNames.isNotEmpty
          ? parsedNames.join(', ')
          : (legacyName.isNotEmpty ? legacyName : 'Unassigned'),
      assignedEmployeeUids: parsedUids,
      assignedEmployeeNames: parsedNames,
      targetQty: (data['targetQty'] as num?)?.toInt() ?? 100,
      completedQty: (data['completedQty'] as num?)?.toInt() ?? 0,
      status: (data['status'] as String? ?? 'NOT_STARTED').toUpperCase(),
      dueAt: parseDate(data['dueAt']),
      plannedStartDate: parseDate(data['plannedStartDate']),
      plannedEndDate: parseDate(data['plannedEndDate']),
      startedAt: parseDate(data['startedAt']),
      employeeCompletedAt: parseDate(data['employeeCompletedAt']),
      completedAt: parseDate(data['completedAt']),
      startedByUid: data['startedByUid'] as String? ?? '',
      startedByName: data['startedByName'] as String? ?? '',
      completedByUid: data['completedByUid'] as String? ?? '',
      completedByName: data['completedByName'] as String? ?? '',
      expectedDurationHours: (data['expectedDurationHours'] as num?)?.toInt() ?? 0,
      approvedBy: (data['approvedBy'] as String?) ?? (data['approvedByUid'] as String?),
      reworkReason: data['reworkReason'] as String? ?? '',
      notes: data['notes'] as String? ?? '',
      hasOpenBlocker: data['hasOpenBlocker'] as bool? ?? false,
      selectedBomItemIds: (data['selectedBomItemIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      subProcesses: (data['subProcesses'] as List<dynamic>?)
              ?.map((e) => SubProcessModel.fromMap(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      createdAt: parseDate(data['createdAt']),
      updatedAt: parseDate(data['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'orderId': orderId,
      'templateStepId': templateStepId,
      'name': name.trim(),
      'sequence': sequence,
      'dependsOnStepSequence': dependsOnStepSequence,
      'assignedEmployeeUid': resolvedAssignedUids.isNotEmpty ? resolvedAssignedUids.first : '',
      'assignedEmployeeName': assignedOperatorsDisplay,
      'assignedEmployeeUids': resolvedAssignedUids,
      'assignedEmployeeNames': resolvedAssignedNames,
      'targetQty': targetQty,
      'completedQty': completedQty,
      'status': status.toUpperCase(),
      'dueAt': dueAt != null ? Timestamp.fromDate(dueAt!) : null,
      'plannedStartDate': plannedStartDate != null ? Timestamp.fromDate(plannedStartDate!) : null,
      'plannedEndDate': plannedEndDate != null ? Timestamp.fromDate(plannedEndDate!) : null,
      'startedAt': startedAt != null ? Timestamp.fromDate(startedAt!) : null,
      'employeeCompletedAt': employeeCompletedAt != null ? Timestamp.fromDate(employeeCompletedAt!) : null,
      'completedAt': completedAt != null ? Timestamp.fromDate(completedAt!) : null,
      'startedByUid': startedByUid.trim(),
      'startedByName': startedByName.trim(),
      'completedByUid': completedByUid.trim(),
      'completedByName': completedByName.trim(),
      'expectedDurationHours': expectedDurationHours,
      'approvedBy': approvedBy,
      'reworkReason': reworkReason.trim(),
      'notes': notes.trim(),
      'hasOpenBlocker': hasOpenBlocker,
      'selectedBomItemIds': selectedBomItemIds,
      'subProcesses': subProcesses.map((e) => e.toMap()).toList(),
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  OrderProcessModel copyWith({
    String? id,
    String? orderId,
    String? templateStepId,
    String? name,
    int? sequence,
    List<int>? dependsOnStepSequence,
    String? assignedEmployeeUid,
    String? assignedEmployeeName,
    List<String>? assignedEmployeeUids,
    List<String>? assignedEmployeeNames,
    int? targetQty,
    int? completedQty,
    String? status,
    DateTime? dueAt,
    DateTime? plannedStartDate,
    DateTime? plannedEndDate,
    DateTime? startedAt,
    DateTime? employeeCompletedAt,
    DateTime? completedAt,
    String? startedByUid,
    String? startedByName,
    String? completedByUid,
    String? completedByName,
    int? expectedDurationHours,
    String? approvedBy,
    String? reworkReason,
    String? notes,
    bool? hasOpenBlocker,
    List<String>? selectedBomItemIds,
    List<SubProcessModel>? subProcesses,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OrderProcessModel(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      templateStepId: templateStepId ?? this.templateStepId,
      name: name ?? this.name,
      sequence: sequence ?? this.sequence,
      dependsOnStepSequence: dependsOnStepSequence ?? this.dependsOnStepSequence,
      assignedEmployeeUid: assignedEmployeeUid ?? this.assignedEmployeeUid,
      assignedEmployeeName: assignedEmployeeName ?? this.assignedEmployeeName,
      assignedEmployeeUids: assignedEmployeeUids ?? this.assignedEmployeeUids,
      assignedEmployeeNames: assignedEmployeeNames ?? this.assignedEmployeeNames,
      targetQty: targetQty ?? this.targetQty,
      completedQty: completedQty ?? this.completedQty,
      status: status ?? this.status,
      dueAt: dueAt ?? this.dueAt,
      plannedStartDate: plannedStartDate ?? this.plannedStartDate,
      plannedEndDate: plannedEndDate ?? this.plannedEndDate,
      startedAt: startedAt ?? this.startedAt,
      employeeCompletedAt: employeeCompletedAt ?? this.employeeCompletedAt,
      completedAt: completedAt ?? this.completedAt,
      startedByUid: startedByUid ?? this.startedByUid,
      startedByName: startedByName ?? this.startedByName,
      completedByUid: completedByUid ?? this.completedByUid,
      completedByName: completedByName ?? this.completedByName,
      expectedDurationHours: expectedDurationHours ?? this.expectedDurationHours,
      approvedBy: approvedBy ?? this.approvedBy,
      reworkReason: reworkReason ?? this.reworkReason,
      notes: notes ?? this.notes,
      hasOpenBlocker: hasOpenBlocker ?? this.hasOpenBlocker,
      selectedBomItemIds: selectedBomItemIds ?? this.selectedBomItemIds,
      subProcesses: subProcesses ?? this.subProcesses,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
