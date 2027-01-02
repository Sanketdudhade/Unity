import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:unity/core/constants/firestore_paths.dart';
import 'package:unity/core/errors/app_exceptions.dart';
import 'package:unity/features/notifications/data/repositories/notification_repository.dart';
import 'package:unity/features/processes/data/models/process_step_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/bom_document_status.dart';
import 'package:unity/features/production/data/models/sub_process_model.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/models/process_update_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';

/// Repository managing production work orders, batches, and snapshotted process stages.
class ProductionRepository {
  final FirebaseFirestore firestore;

  ProductionRepository({required this.firestore});

  /// Real-time stream of recent production orders in [orgId], bounded by [limit] and optional date range.
  Stream<List<ProductionOrder>> getOrdersStream(
    String orgId, {
    int limit = 100,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    Query<Map<String, dynamic>> query = firestore
        .collection(FirestorePaths.productionOrdersCollection(orgId))
        .orderBy('updatedAt', descending: true);

    if (startDate != null) {
      final startOfDay = DateTime(startDate.year, startDate.month, startDate.day);
      query = query.where(
        'updatedAt',
        isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay),
      );
    }
    if (endDate != null) {
      final endOfDay = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999);
      query = query.where(
        'updatedAt',
        isLessThanOrEqualTo: Timestamp.fromDate(endOfDay),
      );
    }

    return query.limit(limit).snapshots().map((snapshot) {
      return snapshot.docs
          .map((doc) => ProductionOrder.fromFirestore(doc))
          .toList()
        ..sort(ProductionOrder.compareByOrderNumber);
    });
  }

  Stream<BomDocumentStatus> streamBomDocuments(String orgId, String orderId) {
    return firestore.doc(FirestorePaths.productionOrderDoc(orgId, orderId))
        .snapshots().map((snapshot) {
      final data = snapshot.data();
      if (data == null) throw StateError('Work order no longer available.');
      return BomDocumentStatus.fromMap(data);
    });
  }

  Future<void> updateBomDocument({
    required String orgId,
    required String orderId,
    required BomDocument document,
    required bool value,
  }) async {
    final order = firestore.doc(FirestorePaths.productionOrderDoc(orgId, orderId));
    try {
      await order.update(document.update(value));
    } on FirebaseException catch (e) {
      throw DatabaseException('Could not update BOM document status: ${e.message}', code: e.code);
    }
  }

  Future<void> assignBomDocumentEmployee({
    required String orgId,
    required String orderId,
    required BomDocument document,
    required String? employeeUid,
    required String? employeeName,
  }) async {
    final order = firestore.doc(FirestorePaths.productionOrderDoc(orgId, orderId));
    try {
      String previousUid = '';
      String orderNumber = '';
      String productName = '';
      try {
        final orderSnap = await order.get();
        final orderData = orderSnap.data() ?? const <String, dynamic>{};
        previousUid = (orderData[document.assigneeUidField] as String? ?? '').trim();
        orderNumber = orderData['orderNumber'] as String? ?? '';
        productName = orderData['productName'] as String? ?? '';
      } catch (_) {}

      await order.update(document.assignUpdate(uid: employeeUid, name: employeeName));

      final nextUid = (employeeUid ?? '').trim();
      if (nextUid.isNotEmpty && nextUid != previousUid) {
        await NotificationRepository(firestore: firestore)
            .createNotification(
              orgId: orgId,
              recipientUid: nextUid,
              title: 'Document Task Assigned',
              body: NotificationRepository.formatAssignmentBody(
                productName: productName,
                orderNumber: orderNumber,
                detail: document.label,
              ),
              type: 'BOM_DOC_ASSIGNED',
              orderId: orderId,
              orderNumber: orderNumber,
              productName: productName,
            )
            .catchError((_) {});
      }
    } on FirebaseException catch (e) {
      throw DatabaseException(
        'Could not assign employee for ${document.label}: ${e.message}',
        code: e.code,
      );
    }
  }

  /// Real-time stream of work orders where [employeeUid] is assigned to
  /// either `Quotation issued` or `Customer PO received`.
  /// Uses two single-field equality queries so no composite index is required
  /// and assignments remain visible even when the employee is not assigned to
  /// the BOM stage or the stage is already completed.
  Stream<List<ProductionOrder>> streamAssignedBomDocumentOrders(
    String orgId,
    String employeeUid,
  ) {
    final cleanOrg = orgId.trim();
    final cleanUid = employeeUid.trim();
    if (cleanOrg.isEmpty || cleanUid.isEmpty) {
      return Stream.value(const []);
    }

    final collection = firestore.collection(FirestorePaths.productionOrdersCollection(cleanOrg));
    late final StreamController<List<ProductionOrder>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? quotationSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? poSub;
    final quotationOrders = <String, ProductionOrder>{};
    final poOrders = <String, ProductionOrder>{};
    var quotationLoaded = false;
    var poLoaded = false;

    void emit() {
      if (controller.isClosed || (!quotationLoaded && !poLoaded)) return;
      final merged = <String, ProductionOrder>{...quotationOrders, ...poOrders}.values.toList()
        ..sort(ProductionOrder.compareByOrderNumber);
      controller.add(merged);
    }

    void listenField(
      String field,
      Map<String, ProductionOrder> target,
      void Function(StreamSubscription<QuerySnapshot<Map<String, dynamic>>>) assignSub,
      void Function() markLoaded,
    ) {
      final sub = collection.where(field, isEqualTo: cleanUid).snapshots().listen(
        (snapshot) {
          target
            ..clear()
            ..addEntries(
              snapshot.docs.map((doc) => MapEntry(doc.id, ProductionOrder.fromFirestore(doc))),
            );
          markLoaded();
          emit();
        },
        onError: (Object error, StackTrace stack) {
          if (!controller.isClosed) controller.addError(error, stack);
        },
      );
      assignSub(sub);
    }

    controller = StreamController<List<ProductionOrder>>(
      onListen: () {
        listenField(
          BomDocument.quotation.assigneeUidField,
          quotationOrders,
          (sub) => quotationSub = sub,
          () => quotationLoaded = true,
        );
        listenField(
          BomDocument.customerPo.assigneeUidField,
          poOrders,
          (sub) => poSub = sub,
          () => poLoaded = true,
        );
      },
      onCancel: () async {
        await Future.wait([
          if (quotationSub != null) quotationSub!.cancel(),
          if (poSub != null) poSub!.cancel(),
        ]);
      },
    );

    return controller.stream;
  }

  /// Real-time stream of all snapshotted process stages for a specific order.
  Stream<List<OrderProcessModel>> getOrderProcessesStream(String orgId, String orderId) {
    return firestore
        .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
        .orderBy('sequence')
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => OrderProcessModel.fromFirestore(doc))
          .toList();
    });
  }

  /// Creates a production order and atomically snapshots template steps into the subcollection.
  /// Supports assigning accountable employees to each stage individually.
  Future<String> createOrderWithSnapshottedTemplate({
    required String orgId,
    required ProductionOrder order,
    required List<ProcessStepModel> templateSteps,
    String? assignedEmployeeUid,
    String? assignedEmployeeName,
    Map<int, ({String uid, String name})>? stageAssignmentsBySequence,
  }) async {
    try {
      final effectiveSteps = templateSteps.isNotEmpty
          ? templateSteps
          : ProductionWorkflows.getStages(order.productionType);

      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc();
      final batch = firestore.batch();

      // Write parent order document
      batch.set(orderRef, {
        ...order.toMap(),
        'totalProcesses': effectiveSteps.length,
        'completedProcesses': 0,
      });

      // Snapshot each step into `productionOrders/{orderId}/processes/{processId}`
      for (int i = 0; i < effectiveSteps.length; i++) {
        final step = effectiveSteps[i];
        final processRef = orderRef.collection('processes').doc();

        final isFirst = i == 0 || step.dependsOnStepSequence.isEmpty;
        final stageAssignment = stageAssignmentsBySequence?[step.sequence];

        final String stepEmpUid;
        final String stepEmpName;

        if (stageAssignment != null && stageAssignment.uid.isNotEmpty) {
          stepEmpUid = stageAssignment.uid.trim();
          stepEmpName = stageAssignment.name.trim();
        } else if (isFirst && assignedEmployeeUid != null && assignedEmployeeUid.isNotEmpty) {
          stepEmpUid = assignedEmployeeUid.trim();
          stepEmpName = (assignedEmployeeName ?? 'Unassigned').trim();
        } else {
          stepEmpUid = '';
          stepEmpName = 'Unassigned';
        }

        final isAssigned = stepEmpUid.isNotEmpty;

        final process = OrderProcessModel(
          id: processRef.id,
          orderId: orderRef.id,
          templateStepId: step.id,
          name: step.name,
          sequence: step.sequence,
          dependsOnStepSequence: step.dependsOnStepSequence,
          assignedEmployeeUid: stepEmpUid,
          assignedEmployeeName: stepEmpName,
          assignedEmployeeUids: isAssigned ? [stepEmpUid] : const [],
          assignedEmployeeNames: isAssigned ? [stepEmpName] : const [],
          targetQty: order.targetQuantity.toInt(),
          completedQty: 0,
          status: isAssigned ? 'ASSIGNED' : 'NOT_STARTED',
          dueAt: order.dueDate,
          expectedDurationHours: step.defaultDurationHours,
        );

        batch.set(processRef, process.toMap());
        if (isAssigned) {
          NotificationRepository.addNotificationToBatch(
            firestore: firestore,
            batch: batch,
            orgId: orgId,
            recipientUid: stepEmpUid,
            title: 'New Stage Assigned',
            body: NotificationRepository.formatAssignmentBody(
              productName: order.productName,
              orderNumber: order.orderNumber,
              detail: 'Step ${step.sequence}: ${step.name}',
            ),
            type: 'STAGE_ASSIGNED',
            orderId: orderRef.id,
            orderNumber: order.orderNumber,
            productName: order.productName,
            processId: processRef.id,
          );
        }
      }

      await batch.commit();
      return orderRef.id;
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to create order with process snapshot: ${e.message}', code: e.code);
    }
  }

  /// Snapshots stages for an existing order if it currently has none.
  Future<void> initializeStagesForOrder({
    required String orgId,
    required String orderId,
    List<ProcessStepModel>? steps,
    Map<int, ({String uid, String name})>? stageAssignmentsBySequence,
  }) async {
    try {
      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      final orderSnap = await orderRef.get();
      final orderData = orderSnap.data() ?? {};
      final orderProductionType = orderData['productionType'] as String? ?? 'CUTTING';

      final effectiveSteps = (steps != null && steps.isNotEmpty)
          ? steps
          : ProductionWorkflows.getStages(orderProductionType);

      final processesCol = firestore.collection(FirestorePaths.orderProcessesCollection(orgId, orderId));
      final existingSnap = await processesCol.limit(1).get();
      if (existingSnap.docs.isNotEmpty) return; // Already initialized

      final targetQuantity = (orderData['targetQuantity'] as num?)?.toInt() ?? 100;
      final dueDate = (orderData['dueDate'] as Timestamp?)?.toDate();

      final batch = firestore.batch();
      for (int i = 0; i < effectiveSteps.length; i++) {
        final step = effectiveSteps[i];
        final processRef = processesCol.doc();
        final stageAssignment = stageAssignmentsBySequence?[step.sequence];
        final stepEmpUid = stageAssignment?.uid.trim() ?? '';
        final stepEmpName = stageAssignment?.name.trim() ?? (stepEmpUid.isNotEmpty ? 'Assigned' : 'Unassigned');

        final process = OrderProcessModel(
          id: processRef.id,
          orderId: orderId,
          templateStepId: step.id,
          name: step.name,
          sequence: step.sequence,
          dependsOnStepSequence: step.dependsOnStepSequence,
          assignedEmployeeUid: stepEmpUid,
          assignedEmployeeName: stepEmpName,
          assignedEmployeeUids: stepEmpUid.isNotEmpty ? [stepEmpUid] : const [],
          assignedEmployeeNames: stepEmpUid.isNotEmpty ? [stepEmpName] : const [],
          targetQty: targetQuantity,
          completedQty: 0,
          status: stepEmpUid.isNotEmpty ? 'ASSIGNED' : 'NOT_STARTED',
          dueAt: dueDate,
          expectedDurationHours: step.defaultDurationHours,
        );
        batch.set(processRef, process.toMap());
        if (stepEmpUid.isNotEmpty) {
          NotificationRepository.addNotificationToBatch(
            firestore: firestore,
            batch: batch,
            orgId: orgId,
            recipientUid: stepEmpUid,
            title: 'New Stage Assigned',
            body: NotificationRepository.formatAssignmentBody(
              productName: orderData['productName'] as String? ?? '',
              orderNumber: orderData['orderNumber'] as String? ?? '',
              detail: 'Step ${step.sequence}: ${step.name}',
            ),
            type: 'STAGE_ASSIGNED',
            orderId: orderId,
            orderNumber: orderData['orderNumber'] as String? ?? '',
            productName: orderData['productName'] as String? ?? '',
            processId: processRef.id,
          );
        }
      }

      batch.update(orderRef, {
        'totalProcesses': effectiveSteps.length,
        'completedProcesses': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to initialize stages for order: ${e.message}', code: e.code);
    }
  }

  /// Completely replaces/resets the workflow stages for an existing order with a selected workflow type.
  Future<void> replaceWorkflowStagesForOrder({
    required String orgId,
    required String orderId,
    required String productionType,
    List<ProcessStepModel>? steps,
    Map<int, ({String uid, String name})>? stageAssignmentsBySequence,
  }) async {
    try {
      final effectiveSteps = (steps != null && steps.isNotEmpty)
          ? steps
          : ProductionWorkflows.getStages(productionType);

      final processesCol = firestore.collection(FirestorePaths.orderProcessesCollection(orgId, orderId));
      final existingDocs = await processesCol.get();

      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      final orderSnap = await orderRef.get();
      final orderData = orderSnap.data() ?? {};
      final targetQuantity = (orderData['targetQuantity'] as num?)?.toInt() ?? 100;
      final dueDate = (orderData['dueDate'] as Timestamp?)?.toDate();

      final batch = firestore.batch();

      // Delete old processes
      for (final doc in existingDocs.docs) {
        batch.delete(doc.reference);
      }

      // Snapshot new processes
      for (int i = 0; i < effectiveSteps.length; i++) {
        final step = effectiveSteps[i];
        final processRef = processesCol.doc();
        final stageAssignment = stageAssignmentsBySequence?[step.sequence];
        final stepEmpUid = stageAssignment?.uid.trim() ?? '';
        final stepEmpName = stageAssignment?.name.trim() ?? (stepEmpUid.isNotEmpty ? 'Assigned' : 'Unassigned');

        final process = OrderProcessModel(
          id: processRef.id,
          orderId: orderId,
          templateStepId: step.id,
          name: step.name,
          sequence: step.sequence,
          dependsOnStepSequence: step.dependsOnStepSequence,
          assignedEmployeeUid: stepEmpUid,
          assignedEmployeeName: stepEmpName,
          assignedEmployeeUids: stepEmpUid.isNotEmpty ? [stepEmpUid] : const [],
          assignedEmployeeNames: stepEmpUid.isNotEmpty ? [stepEmpName] : const [],
          targetQty: targetQuantity,
          completedQty: 0,
          status: stepEmpUid.isNotEmpty ? 'ASSIGNED' : 'NOT_STARTED',
          dueAt: dueDate,
          expectedDurationHours: step.defaultDurationHours,
        );
        batch.set(processRef, process.toMap());
        if (stepEmpUid.isNotEmpty) {
          NotificationRepository.addNotificationToBatch(
            firestore: firestore,
            batch: batch,
            orgId: orgId,
            recipientUid: stepEmpUid,
            title: 'New Stage Assigned',
            body: NotificationRepository.formatAssignmentBody(
              productName: orderData['productName'] as String? ?? '',
              orderNumber: orderData['orderNumber'] as String? ?? '',
              detail: 'Step ${step.sequence}: ${step.name}',
            ),
            type: 'STAGE_ASSIGNED',
            orderId: orderId,
            orderNumber: orderData['orderNumber'] as String? ?? '',
            productName: orderData['productName'] as String? ?? '',
            processId: processRef.id,
          );
        }
      }

      batch.update(orderRef, {
        'productionType': productionType,
        'totalProcesses': effectiveSteps.length,
        'completedProcesses': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to replace workflow stages for order: ${e.message}', code: e.code);
    }
  }

  /// Updates the allocated BOM inventory items for a specific process stage.
  Future<void> updateProcessAllocatedBomItems({
    required String orgId,
    required String orderId,
    required String processId,
    required List<String> selectedBomItemIds,
  }) async {
    try {
      final docRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);
      await docRef.update({
        'selectedBomItemIds': selectedBomItemIds,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update stage BOM inventory: ${e.message}', code: e.code);
    }
  }

  /// Reassigns one or more accountable operators and optional allotted start/end dates to a process stage.
  Future<void> assignEmployeeToProcess({
    required String orgId,
    required String orderId,
    required String processId,
    String employeeUid = '',
    String employeeName = 'Unassigned',
    List<String>? employeeUids,
    List<String>? employeeNames,
    DateTime? plannedStartDate,
    DateTime? plannedEndDate,
    bool updatePlannedDates = false,
  }) async {
    try {
      final docRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);
      final orderRef = firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId);

      final currentDoc = await docRef.get();
      final currentData = currentDoc.data() ?? const <String, dynamic>{};
      final currentStatus = currentData['status'] as String? ?? 'NOT_STARTED';
      final stageName = currentData['name'] as String? ?? 'Stage';
      final stageSeq = (currentData['sequence'] as num?)?.toInt() ?? 0;

      final previousUids = <String>{};
      final prevList = currentData['assignedEmployeeUids'];
      if (prevList is List) {
        for (final raw in prevList) {
          final uid = raw.toString().trim();
          if (uid.isNotEmpty) previousUids.add(uid);
        }
      }
      final prevSingle = (currentData['assignedEmployeeUid'] as String? ?? '').trim();
      if (prevSingle.isNotEmpty) previousUids.add(prevSingle);

      final normalizedUids = <String>[];
      final normalizedNames = <String>[];
      final seen = <String>{};

      if (employeeUids != null) {
        final rawNames = employeeNames ?? const <String>[];
        for (int i = 0; i < employeeUids.length; i++) {
          final uid = employeeUids[i].trim();
          if (uid.isEmpty || !seen.add(uid)) continue;
          final name = i < rawNames.length ? rawNames[i].trim() : '';
          normalizedUids.add(uid);
          normalizedNames.add(name.isNotEmpty ? name : uid);
        }
      } else {
        final uid = employeeUid.trim();
        if (uid.isNotEmpty) {
          normalizedUids.add(uid);
          final name = employeeName.trim();
          normalizedNames.add(name.isNotEmpty && name.toLowerCase() != 'unassigned' ? name : uid);
        }
      }

      final primaryUid = normalizedUids.isNotEmpty ? normalizedUids.first : '';
      final displayName = normalizedNames.isNotEmpty ? normalizedNames.join(', ') : 'Unassigned';

      final Map<String, dynamic> updates = {
        'assignedEmployeeUid': primaryUid,
        'assignedEmployeeName': displayName,
        'assignedEmployeeUids': normalizedUids,
        'assignedEmployeeNames': normalizedNames,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (updatePlannedDates) {
        updates['plannedStartDate'] =
            plannedStartDate != null ? Timestamp.fromDate(plannedStartDate) : null;
        updates['plannedEndDate'] =
            plannedEndDate != null ? Timestamp.fromDate(plannedEndDate) : null;
        if (plannedEndDate != null) {
          updates['dueAt'] = Timestamp.fromDate(plannedEndDate);
        }
      }

      if (normalizedUids.isEmpty) {
        if (currentStatus == 'ASSIGNED') {
          updates['status'] = 'NOT_STARTED';
        }
      } else {
        if (currentStatus == 'NOT_STARTED') {
          updates['status'] = 'ASSIGNED';
        }
      }

      final newlyAssignedUids =
          normalizedUids.where((uid) => !previousUids.contains(uid)).toList();
      String orderNumber = '';
      String productName = '';
      if (newlyAssignedUids.isNotEmpty) {
        try {
          final orderSnap = await orderRef.get();
          final orderData = orderSnap.data() ?? const <String, dynamic>{};
          orderNumber = orderData['orderNumber'] as String? ?? '';
          productName = orderData['productName'] as String? ?? '';
        } catch (_) {}
      }

      final batch = firestore.batch();
      batch.update(docRef, updates);

      // Touch parent order updatedAt to trigger real-time listeners across employee dashboards
      batch.update(orderRef, {
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final stepLabel = stageSeq > 0 ? 'Step $stageSeq: $stageName' : stageName;
      for (final uid in newlyAssignedUids) {
        NotificationRepository.addNotificationToBatch(
          firestore: firestore,
          batch: batch,
          orgId: orgId,
          recipientUid: uid,
          title: 'New Stage Assigned',
          body: NotificationRepository.formatAssignmentBody(
            productName: productName,
            orderNumber: orderNumber,
            detail: stepLabel,
          ),
          type: 'STAGE_ASSIGNED',
          orderId: orderId,
          orderNumber: orderNumber,
          productName: productName,
          processId: processId,
        );
      }

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to assign employee: ${e.message}', code: e.code);
    }
  }

  /// Updates process status with sequential dependency invariant check and maintains start/completion timestamps.
  Future<void> updateProcessStatus({
    required String orgId,
    required String orderId,
    required String processId,
    required String newStatus,
    String? reworkReason,
    String? notes,
    String? actorUid,
    String? actorName,
  }) async {
    try {
      final processesCol = firestore.collection(FirestorePaths.orderProcessesCollection(orgId, orderId));
      final allProcessesSnap = await processesCol.get();

      final allProcesses = allProcessesSnap.docs
          .map((d) => OrderProcessModel.fromFirestore(d))
          .toList();

      final OrderProcessModel? target = allProcesses.cast<OrderProcessModel?>().firstWhere(
        (p) => p?.id == processId,
        orElse: () => null,
      );

      if (target == null) {
        throw ValidationException(
          'Process stage "$processId" was not found under work order "$orderId".',
        );
      }

      final upperStatus = newStatus.toUpperCase();
      final statusMap = {for (final p in allProcesses) p.sequence: p.status};

      // Sequential lock check: Cannot start or submit if prerequisites are not completed
      if (upperStatus == 'IN_PROGRESS' || upperStatus == 'ASSIGNED' || upperStatus == 'PENDING_APPROVAL') {
        if (!target.isUnlocked(statusMap)) {
          throw const ValidationException(
            'Cannot advance stage: Prerequisite manufacturing stages have not yet been approved and completed.',
          );
        }
      }

      final cleanActorUid = (actorUid ?? '').trim();
      final cleanActorName = (actorName ?? '').trim();
      final effectiveWorkerUid = cleanActorUid.isNotEmpty ? cleanActorUid : target.assignedEmployeeUid;
      final effectiveWorkerName = cleanActorName.isNotEmpty ? cleanActorName : target.assignedEmployeeName;

      final updates = <String, dynamic>{
        'status': upperStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (upperStatus == 'IN_PROGRESS' || upperStatus == 'PENDING_APPROVAL' || upperStatus == 'COMPLETED') {
        if (target.startedAt == null) {
          updates['startedAt'] = FieldValue.serverTimestamp();
        }
        if (target.startedByUid.isEmpty && effectiveWorkerUid.isNotEmpty) {
          updates['startedByUid'] = effectiveWorkerUid;
          updates['startedByName'] = effectiveWorkerName;
        }
      }

      if (upperStatus == 'PENDING_APPROVAL') {
        updates['employeeCompletedAt'] = FieldValue.serverTimestamp();
        if (effectiveWorkerUid.isNotEmpty) {
          updates['completedByUid'] = effectiveWorkerUid;
          updates['completedByName'] = effectiveWorkerName;
        }
      }

      if (upperStatus == 'COMPLETED') {
        if (target.employeeCompletedAt == null) {
          updates['employeeCompletedAt'] = FieldValue.serverTimestamp();
        }
        if (target.completedByUid.isEmpty && effectiveWorkerUid.isNotEmpty) {
          updates['completedByUid'] = effectiveWorkerUid;
          updates['completedByName'] = effectiveWorkerName;
        }
        updates['completedAt'] = FieldValue.serverTimestamp();
      }

      if (reworkReason != null && reworkReason.isNotEmpty) {
        updates['reworkReason'] = reworkReason;
      }
      if (notes != null && notes.isNotEmpty) {
        updates['notes'] = notes;
      }

      final batch = firestore.batch();
      final targetRef = processesCol.doc(processId);
      batch.update(targetRef, updates);

      // Record lifecycle timestamp entry in stage updates subcollection when actor is known
      if (cleanActorUid.isNotEmpty &&
          target.status != upperStatus &&
          (upperStatus == 'IN_PROGRESS' || upperStatus == 'PENDING_APPROVAL' || upperStatus == 'COMPLETED')) {
        final logNote = upperStatus == 'IN_PROGRESS'
            ? 'Started working on stage.'
            : (upperStatus == 'PENDING_APPROVAL'
                ? 'Completed stage work and submitted for supervisor sign-off.'
                : 'Stage marked completed.');
        batch.set(targetRef.collection('updates').doc(), {
          'actorUid': cleanActorUid,
          'actorName': cleanActorName.isNotEmpty ? cleanActorName : 'Operator',
          'deltaCompletedQty': 0,
          'notes': (notes != null && notes.trim().isNotEmpty) ? '$logNote (${notes.trim()})' : logNote,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      // Recompute completed processes counter on parent order and touch parent updatedAt
      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      final newlyCompleted = allProcesses
          .where((p) => p.id == processId ? upperStatus == 'COMPLETED' : (p.id != processId && p.isCompleted))
          .length;
      final orderUpdates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
        'completedProcesses': newlyCompleted,
      };
      if (newlyCompleted >= allProcesses.length && allProcesses.isNotEmpty) {
        orderUpdates['status'] = 'completed';
      } else if (newlyCompleted > 0 || upperStatus == 'IN_PROGRESS' || upperStatus == 'PENDING_APPROVAL') {
        orderUpdates['status'] = 'in_production';
      }
      batch.update(orderRef, orderUpdates);

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update stage: ${e.message}', code: e.code);
    }
  }

  /// Updates status and/or completed quantity of a work order.
  Future<void> updateOrderStatus({
    required String orgId,
    required String orderId,
    required String status,
    double? completedQuantity,
  }) async {
    try {
      final updates = <String, dynamic>{
        'status': status.toLowerCase(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (completedQuantity != null) {
        updates['completedQuantity'] = completedQuantity;
      }

      await firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId)
          .update(updates);
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update work order: ${e.message}', code: e.code);
    }
  }

  /// Deletes a work order.
  Future<void> deleteOrder(String orgId, String orderId) async {
    try {
      await firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId)
          .delete();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to delete work order: ${e.message}', code: e.code);
    }
  }

  /// Real-time stream of daily updates logged for a specific process stage.
  Stream<List<ProcessUpdateModel>> getProcessUpdatesStream(
    String orgId,
    String orderId,
    String processId,
  ) {
    return firestore
        .collection(FirestorePaths.processUpdatesCollection(orgId, orderId, processId))
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((d) => ProcessUpdateModel.fromFirestore(d)).toList());
  }

  /// Logs a daily update, atomically increments stage completed quantity, and optionally transitions status.
  Future<void> logProcessUpdate({
    required String orgId,
    required String orderId,
    required String processId,
    required ProcessUpdateModel update,
    String? transitionStatus,
  }) async {
    try {
      final orderProcessRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);
      final updateRef = orderProcessRef.collection('updates').doc();

      final processesCol = firestore.collection(FirestorePaths.orderProcessesCollection(orgId, orderId));
      final allProcessesSnap = await processesCol.get();
      final allProcesses = allProcessesSnap.docs.map((d) => OrderProcessModel.fromFirestore(d)).toList();
      final OrderProcessModel? target = allProcesses.cast<OrderProcessModel?>().firstWhere(
        (p) => p?.id == processId,
        orElse: () => null,
      );
      final statusMap = {for (final p in allProcesses) p.sequence: p.status};

      // Sequential lock check if transitioning to active or completed
      if (transitionStatus != null && target != null) {
        final upper = transitionStatus.toUpperCase();
        if ((upper == 'IN_PROGRESS' || upper == 'PENDING_APPROVAL' || upper == 'COMPLETED') &&
            !target.isUnlocked(statusMap)) {
          throw const ValidationException(
            'Cannot advance stage: Prerequisite manufacturing stages have not yet been approved and completed.',
          );
        }
      }

      final batch = firestore.batch();

      // 1. Insert immutable daily update record
      batch.set(updateRef, update.toMap());

      // 2. Prepare process document updates
      final processUpdates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (update.deltaCompletedQty > 0) {
        processUpdates['completedQty'] = FieldValue.increment(update.deltaCompletedQty);
        if (target != null && target.startedAt == null) {
          processUpdates['startedAt'] = FieldValue.serverTimestamp();
        }
        if (target != null && target.startedByUid.isEmpty && update.actorUid.isNotEmpty) {
          processUpdates['startedByUid'] = update.actorUid;
          processUpdates['startedByName'] = update.actorName;
        }
      }

      if (transitionStatus != null) {
        final upper = transitionStatus.toUpperCase();
        processUpdates['status'] = upper;
        if ((upper == 'IN_PROGRESS' || upper == 'PENDING_APPROVAL' || upper == 'COMPLETED') &&
            target?.startedAt == null) {
          processUpdates['startedAt'] = FieldValue.serverTimestamp();
          if ((target?.startedByUid ?? '').isEmpty && update.actorUid.isNotEmpty) {
            processUpdates['startedByUid'] = update.actorUid;
            processUpdates['startedByName'] = update.actorName;
          }
        }
        if (upper == 'PENDING_APPROVAL') {
          processUpdates['employeeCompletedAt'] = FieldValue.serverTimestamp();
          if (update.actorUid.isNotEmpty) {
            processUpdates['completedByUid'] = update.actorUid;
            processUpdates['completedByName'] = update.actorName;
          }
        }
        if (upper == 'COMPLETED') {
          if (target?.employeeCompletedAt == null) {
            processUpdates['employeeCompletedAt'] = FieldValue.serverTimestamp();
          }
          if ((target?.completedByUid ?? '').isEmpty && update.actorUid.isNotEmpty) {
            processUpdates['completedByUid'] = update.actorUid;
            processUpdates['completedByName'] = update.actorName;
          }
          processUpdates['completedAt'] = FieldValue.serverTimestamp();
        }
        if (upper == 'BLOCKED') {
          processUpdates['reworkReason'] = update.blockerReason ?? 'Station blocked';
          processUpdates['hasOpenBlocker'] = true;
        } else if (upper == 'IN_PROGRESS') {
          processUpdates['reworkReason'] = null; // Clear blocker once active again
        }
      }

      if (update.hasBlocker) {
        processUpdates['hasOpenBlocker'] = true;
      }

      if (update.notes.trim().isNotEmpty) {
        processUpdates['notes'] = update.notes.trim();
      }

      batch.update(orderProcessRef, processUpdates);

      // Touch parent order so active-stage streams refresh immediately
      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      batch.update(orderRef, {'updatedAt': FieldValue.serverTimestamp()});

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to log process update: ${e.message}', code: e.code);
    }
  }

  /// Marks an employee-reported blocker update as RESOLVED or SKIPPED (Admin only).
  /// If the stage is currently BLOCKED and no other open blocker remains, resumes to IN_PROGRESS.
  Future<void> resolveOrSkipBlockerUpdate({
    required String orgId,
    required String orderId,
    required String processId,
    required String updateId,
    required String resolutionStatus,
    required String adminUid,
    required String adminName,
  }) async {
    final normalized = resolutionStatus.trim().toUpperCase();
    if (normalized != 'RESOLVED' && normalized != 'SKIPPED') {
      throw const ValidationException('Blocker resolution must be RESOLVED or SKIPPED.');
    }

    try {
      final orderProcessRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);
      final updateRef = orderProcessRef.collection('updates').doc(updateId);

      final processSnap = await orderProcessRef.get();
      final updatesSnap = await orderProcessRef.collection('updates').get();

      final hasOtherOpenBlocker = updatesSnap.docs.any((d) {
        if (d.id == updateId) return false;
        return ProcessUpdateModel.fromFirestore(d).isBlockerOpen;
      });

      final batch = firestore.batch();
      batch.update(updateRef, {
        'blockerStatus': normalized,
        'blockerResolvedByUid': adminUid,
        'blockerResolvedByName': adminName,
        'blockerResolvedAt': FieldValue.serverTimestamp(),
      });

      final currentStatus = (processSnap.data()?['status'] as String? ?? '').toUpperCase();
      final processStageUpdates = <String, dynamic>{
        'hasOpenBlocker': hasOtherOpenBlocker,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (currentStatus == 'BLOCKED' && !hasOtherOpenBlocker) {
        processStageUpdates['status'] = 'IN_PROGRESS';
        processStageUpdates['reworkReason'] = null;
      }
      batch.update(orderProcessRef, processStageUpdates);

      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      batch.update(orderRef, {'updatedAt': FieldValue.serverTimestamp()});

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update blocker status: ${e.message}', code: e.code);
    }
  }

  /// Marks admin-requested rework log(s) as DONE (employee/admin action), optionally
  /// recording produced qty/hours/notes, and moves REWORK_REQUIRED stage back to IN_PROGRESS.
  Future<void> markReworkDone({
    required String orgId,
    required String orderId,
    required String processId,
    String? updateId,
    required String workerUid,
    required String workerName,
    int deltaCompletedQty = 0,
    double? hoursSpent,
    String note = '',
  }) async {
    try {
      final orderProcessRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);

      final processSnap = await orderProcessRef.get();
      final updatesSnap = await orderProcessRef.collection('updates').get();

      final targetReworkIds = <String>{};
      if (updateId != null && updateId.isNotEmpty) {
        targetReworkIds.add(updateId);
      } else {
        for (final d in updatesSnap.docs) {
          if (ProcessUpdateModel.fromFirestore(d).isReworkOpen) {
            targetReworkIds.add(d.id);
          }
        }
      }

      final hasRemainingOpenRework = updatesSnap.docs.any((d) {
        if (targetReworkIds.contains(d.id)) return false;
        return ProcessUpdateModel.fromFirestore(d).isReworkOpen;
      });

      final batch = firestore.batch();
      for (final id in targetReworkIds) {
        batch.update(orderProcessRef.collection('updates').doc(id), {
          'reworkStatus': 'DONE',
          'reworkCompletedByUid': workerUid,
          'reworkCompletedByName': workerName,
          'reworkCompletedAt': FieldValue.serverTimestamp(),
        });
      }

      final trimmedNote = note.trim();
      final logNotes = trimmedNote.isNotEmpty
          ? 'Rework done: $trimmedNote'
          : 'Rework done.';
      batch.set(
        orderProcessRef.collection('updates').doc(),
        ProcessUpdateModel(
          id: '',
          actorUid: workerUid,
          actorName: workerName,
          deltaCompletedQty: deltaCompletedQty,
          hoursSpent: hoursSpent,
          notes: logNotes,
        ).toMap(),
      );

      final processData = processSnap.data() ?? {};
      final currentStatus = (processData['status'] as String? ?? '').toUpperCase();
      final processUpdates = <String, dynamic>{
        'notes': logNotes,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (deltaCompletedQty > 0) {
        processUpdates['completedQty'] = FieldValue.increment(deltaCompletedQty);
      }
      if (currentStatus == 'REWORK_REQUIRED' && !hasRemainingOpenRework) {
        processUpdates['status'] = 'IN_PROGRESS';
        processUpdates['reworkReason'] = null;
      }
      batch.update(orderProcessRef, processUpdates);

      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      batch.update(orderRef, {'updatedAt': FieldValue.serverTimestamp()});

      await batch.commit();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to mark rework done: ${e.message}', code: e.code);
    }
  }

  /// Approves a process stage atomically (Admin action), preventing concurrent double-counting
  /// of `completedProcesses` when multiple supervisors approve different stages simultaneously.
  Future<void> approveProcessStage({
    required String orgId,
    required String orderId,
    required String processId,
    required String adminUid,
    required String adminName,
    String? approvalNotes,
  }) async {
    try {
      final processesCol = firestore.collection(FirestorePaths.orderProcessesCollection(orgId, orderId));
      final allProcessesSnap = await processesCol.get();
      final allProcesses = allProcessesSnap.docs.map((d) => OrderProcessModel.fromFirestore(d)).toList();
      final OrderProcessModel? target = allProcesses.cast<OrderProcessModel?>().firstWhere(
        (p) => p?.id == processId,
        orElse: () => null,
      );

      if (target == null) {
        throw ValidationException(
          'Process stage "$processId" was not found under work order "$orderId".',
        );
      }

      final statusMap = {for (final p in allProcesses) p.sequence: p.status};

      if (!target.isUnlocked(statusMap)) {
        throw const ValidationException(
          'Cannot approve stage: Prerequisite manufacturing stages are incomplete.',
        );
      }

      final processRef = processesCol.doc(processId);
      final orderRef = firestore.collection(FirestorePaths.productionOrdersCollection(orgId)).doc(orderId);
      final updateRef = processRef.collection('updates').doc();

      await firestore.runTransaction((tx) async {
        final procSnap = await tx.get(processRef);
        final orderSnap = await tx.get(orderRef);
        final procData = procSnap.data() ?? {};
        final currentStatus = (procData['status'] as String? ?? '').toUpperCase();
        if (currentStatus == 'COMPLETED') {
          return;
        }

        final orderData = orderSnap.data() ?? {};
        final currentCompleted = (orderData['completedProcesses'] as num?)?.toInt() ?? 0;
        final totalProcesses = (orderData['totalProcesses'] as num?)?.toInt() ?? allProcesses.length;

        final approvalUpdates = <String, dynamic>{
          'status': 'COMPLETED',
          'approvedBy': adminUid,
          'approvedByUid': adminUid,
          'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'reworkReason': null,
          'hasOpenBlocker': false,
        };
        if (procData['startedAt'] == null) {
          approvalUpdates['startedAt'] = FieldValue.serverTimestamp();
        }
        if (procData['employeeCompletedAt'] == null) {
          approvalUpdates['employeeCompletedAt'] = FieldValue.serverTimestamp();
        }
        if ((procData['completedByUid'] as String? ?? '').isEmpty) {
          final assignedUids = target.resolvedAssignedUids;
          approvalUpdates['completedByUid'] = assignedUids.isNotEmpty
              ? assignedUids.first
              : adminUid;
          approvalUpdates['completedByName'] = target.hasAssignedOperator
              ? target.assignedOperatorsDisplay
              : adminName;
        }

        tx.update(processRef, approvalUpdates);

        tx.set(updateRef, {
          'actorUid': adminUid,
          'actorName': adminName,
          'deltaCompletedQty': 0,
          'notes': approvalNotes ?? 'Stage approved and signed off by supervisor.',
          'createdAt': FieldValue.serverTimestamp(),
        });

        tx.update(orderRef, {
          'completedProcesses': FieldValue.increment(1),
          'status': (totalProcesses > 0 && currentCompleted + 1 >= totalProcesses)
              ? 'completed'
              : 'in_production',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      await AuditLogService.log(
        firestore: firestore,
        orgId: orgId,
        actorUid: adminUid,
        actorName: adminName,
        action: 'STAGE_APPROVED',
        entityType: 'PROCESS_STAGE',
        entityId: '$orderId/$processId',
        details: {
          'orderId': orderId,
          'stageName': target.name,
          if ((approvalNotes ?? '').trim().isNotEmpty) 'notes': approvalNotes!.trim(),
        },
      );
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to approve stage: ${e.message}', code: e.code);
    }
  }

  /// Rejects a process stage for rework (Admin action), requiring corrections before completion.
  Future<void> rejectProcessStageForRework({
    required String orgId,
    required String orderId,
    required String processId,
    required String adminUid,
    required String adminName,
    required String reworkReason,
  }) async {
    try {
      final orderRef = firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId);
      final processRef = firestore
          .collection(FirestorePaths.orderProcessesCollection(orgId, orderId))
          .doc(processId);

      final batch = firestore.batch();

      batch.update(processRef, {
        'status': 'REWORK_REQUIRED',
        'reworkReason': reworkReason.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Log rework request in updates subcollection
      final updateRef = processRef.collection('updates').doc();
      batch.set(updateRef, {
        'actorUid': adminUid,
        'actorName': adminName,
        'deltaCompletedQty': 0,
        'blockerReason': reworkReason.trim(),
        'notes': 'Rework required: ${reworkReason.trim()}',
        'createdAt': FieldValue.serverTimestamp(),
      });

      batch.update(orderRef, {'updatedAt': FieldValue.serverTimestamp()});

      await batch.commit();

      await AuditLogService.log(
        firestore: firestore,
        orgId: orgId,
        actorUid: adminUid,
        actorName: adminName,
        action: 'STAGE_REJECTED_FOR_REWORK',
        entityType: 'PROCESS_STAGE',
        entityId: '$orderId/$processId',
        details: {
          'orderId': orderId,
          'reason': reworkReason.trim(),
        },
      );
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to reject stage for rework: ${e.message}', code: e.code);
    }
  }

  /// Real-time stream of processes assigned to a specific employee across recent orders.
  Stream<List<OrderProcessModel>> getAssignedProcessesForEmployee(
    String orgId,
    String employeeUid, [
    String? employeeName,
    int orderLimit = 50,
    bool includeCompletedOrders = false,
  ]) {
    final cleanUid = employeeUid.trim();
    final cleanName = (employeeName ?? '').trim();

    return firestore
        .collection(FirestorePaths.productionOrdersCollection(orgId))
        .orderBy('updatedAt', descending: true)
        .limit(orderLimit)
        .snapshots()
        .asyncMap((ordersSnap) async {
          final targetOrders = includeCompletedOrders
              ? ordersSnap.docs
              : ordersSnap.docs.where((orderDoc) {
                  final orderStatus = (orderDoc.data()['status'] as String? ?? '').toLowerCase();
                  return orderStatus != 'completed';
                }).toList();

          final procSnaps = await Future.wait(
            targetOrders.map((orderDoc) => orderDoc.reference.collection('processes').get()),
          );

          final List<OrderProcessModel> assigned = [];
          for (int i = 0; i < targetOrders.length; i++) {
            final orderId = targetOrders[i].id;
            for (final pDoc in procSnaps[i].docs) {
              final p = OrderProcessModel.fromFirestore(pDoc);
              final isStageAssigned = p.isAssignedTo(cleanUid, cleanName);

              final isSubProcessAssigned = p.subProcesses.any((sp) =>
                  (cleanUid.isNotEmpty && sp.assignedEmployeeUid.trim() == cleanUid) ||
                  (cleanName.isNotEmpty &&
                      sp.assignedEmployeeName.trim().isNotEmpty &&
                      sp.assignedEmployeeName.trim().toLowerCase() == cleanName.toLowerCase()));

              if (isStageAssigned || isSubProcessAssigned) {
                assigned.add(p.orderId.isNotEmpty ? p : p.copyWith(orderId: orderId));
              }
            }
          }
          assigned.sort((a, b) => a.sequence.compareTo(b.sequence));
          return assigned;
        });
  }

  /// Adds a new sub-process under a manufacturing stage (Steps 4 to 11).
  Future<void> addSubProcess({
    required String orgId,
    required String orderId,
    required String processId,
    required SubProcessModel subProcess,
  }) async {
    try {
      final orderRef = firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId);
      final docRef = orderRef.collection('processes').doc(processId);

      String stageName = '';
      int stageSeq = 0;

      await firestore.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists) return;
        final data = snap.data() ?? {};
        stageName = data['name'] as String? ?? '';
        stageSeq = (data['sequence'] as num?)?.toInt() ?? 0;
        final existingList = (data['subProcesses'] as List<dynamic>?)
                ?.map((e) => SubProcessModel.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            [];
        existingList.add(subProcess);
        tx.update(docRef, {
          'subProcesses': existingList.map((e) => e.toMap()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      await orderRef.update({'updatedAt': FieldValue.serverTimestamp()}).catchError((_) {});

      final assigneeUid = subProcess.assignedEmployeeUid.trim();
      if (assigneeUid.isNotEmpty) {
        String orderNumber = '';
        String productName = '';
        try {
          final orderSnap = await orderRef.get();
          final orderData = orderSnap.data() ?? const <String, dynamic>{};
          orderNumber = orderData['orderNumber'] as String? ?? '';
          productName = orderData['productName'] as String? ?? '';
        } catch (_) {}

        final stagePrefix = stageSeq > 0
            ? 'Step $stageSeq: $stageName → ${subProcess.title}'
            : (stageName.isNotEmpty
                ? '$stageName → ${subProcess.title}'
                : subProcess.title);
        await NotificationRepository(firestore: firestore)
            .createNotification(
              orgId: orgId,
              recipientUid: assigneeUid,
              title: 'New Sub-Process Assigned',
              body: NotificationRepository.formatAssignmentBody(
                productName: productName,
                orderNumber: orderNumber,
                detail: stagePrefix,
              ),
              type: 'SUB_PROCESS_ASSIGNED',
              orderId: orderId,
              orderNumber: orderNumber,
              productName: productName,
              processId: processId,
            )
            .catchError((_) {});
      }
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to add sub-process: ${e.message}', code: e.code);
    }
  }

  /// Updates status of a sub-process (e.g., 'IN_PROGRESS', 'COMPLETED') by an assigned employee or admin.
  Future<void> updateSubProcessStatus({
    required String orgId,
    required String orderId,
    required String processId,
    required String subProcessId,
    required String newStatus,
  }) async {
    try {
      final orderRef = firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId);
      final docRef = orderRef.collection('processes').doc(processId);

      await firestore.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists) return;
        final data = snap.data() ?? {};
        final existingList = (data['subProcesses'] as List<dynamic>?)
                ?.map((e) => SubProcessModel.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            [];

        final index = existingList.indexWhere((sp) => sp.id == subProcessId);
        if (index == -1) return;

        final now = DateTime.now();
        final upperStatus = newStatus.toUpperCase();
        final current = existingList[index];

        final updatedSp = current.copyWith(
          status: upperStatus,
          startedAt: ((upperStatus == 'IN_PROGRESS' || upperStatus == 'COMPLETED') && current.startedAt == null)
              ? now
              : current.startedAt,
          completedAt: (upperStatus == 'COMPLETED') ? now : current.completedAt,
          updatedAt: now,
        );
        existingList[index] = updatedSp;

        // If stage itself is NOT_STARTED and a sub-process starts, advance stage to IN_PROGRESS
        final stageStatus = (data['status'] as String? ?? 'NOT_STARTED').toUpperCase();
        final Map<String, dynamic> updateMap = {
          'subProcesses': existingList.map((e) => e.toMap()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (upperStatus == 'IN_PROGRESS' && (stageStatus == 'NOT_STARTED' || stageStatus == 'ASSIGNED')) {
          updateMap['status'] = 'IN_PROGRESS';
          if (data['startedAt'] == null) {
            updateMap['startedAt'] = FieldValue.serverTimestamp();
          }
          if ((data['startedByUid'] as String? ?? '').isEmpty && current.assignedEmployeeUid.isNotEmpty) {
            updateMap['startedByUid'] = current.assignedEmployeeUid;
            updateMap['startedByName'] = current.assignedEmployeeName;
          }
        }

        tx.update(docRef, updateMap);
      });

      await orderRef.update({'updatedAt': FieldValue.serverTimestamp()}).catchError((_) {});
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to update sub-process status: ${e.message}', code: e.code);
    }
  }

  /// Removes a sub-process from a manufacturing stage.
  Future<void> deleteSubProcess({
    required String orgId,
    required String orderId,
    required String processId,
    required String subProcessId,
  }) async {
    try {
      final orderRef = firestore
          .collection(FirestorePaths.productionOrdersCollection(orgId))
          .doc(orderId);
      final docRef = orderRef.collection('processes').doc(processId);

      await firestore.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists) return;
        final data = snap.data() ?? {};
        final existingList = (data['subProcesses'] as List<dynamic>?)
                ?.map((e) => SubProcessModel.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            [];
        existingList.removeWhere((sp) => sp.id == subProcessId);
        tx.update(docRef, {
          'subProcesses': existingList.map((e) => e.toMap()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      await orderRef.update({'updatedAt': FieldValue.serverTimestamp()}).catchError((_) {});
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to delete sub-process: ${e.message}', code: e.code);
    }
  }

  /// Real-time stream of process stages across recent active (non-completed) orders in [orgId].
  Stream<List<OrderProcessModel>> getAllActiveProcessesStream(
    String orgId, {
    int orderLimit = 50,
  }) =>
      _streamProcessesAcrossOrders(orgId, orderLimit: orderLimit, includeCompleted: false);

  /// Real-time stream of all process stages across recent orders (active + completed) for efficiency analytics.
  Stream<List<OrderProcessModel>> getAllProcessesStream(
    String orgId, {
    int orderLimit = 100,
  }) =>
      _streamProcessesAcrossOrders(orgId, orderLimit: orderLimit, includeCompleted: true);

  Stream<List<OrderProcessModel>> _streamProcessesAcrossOrders(
    String orgId, {
    required int orderLimit,
    required bool includeCompleted,
  }) {
    return firestore
        .collection(FirestorePaths.productionOrdersCollection(orgId))
        .orderBy('updatedAt', descending: true)
        .limit(orderLimit)
        .snapshots()
        .asyncMap((ordersSnap) async {
          final targetOrders = includeCompleted
              ? ordersSnap.docs
              : ordersSnap.docs.where((orderDoc) {
                  final orderStatus = (orderDoc.data()['status'] as String? ?? '').toLowerCase();
                  return orderStatus != 'completed';
                }).toList();

          final procSnaps = await Future.wait(
            targetOrders.map((orderDoc) => orderDoc.reference.collection('processes').get()),
          );

          final List<OrderProcessModel> allProcesses = [];
          for (int i = 0; i < targetOrders.length; i++) {
            final orderId = targetOrders[i].id;
            for (final pDoc in procSnaps[i].docs) {
              final p = OrderProcessModel.fromFirestore(pDoc);
              allProcesses.add(p.orderId.isNotEmpty ? p : p.copyWith(orderId: orderId));
            }
          }
          allProcesses.sort((a, b) => a.sequence.compareTo(b.sequence));
          return allProcesses;
        });
  }

  // ==================== JOBWORK PURCHASE ORDERS (STAGE 4 M&G) ====================

  Stream<VendorDirectory> streamJobworkVendors(String orgId) {
    return firestore.collection(FirestorePaths.jobworkVendorsCollection(orgId))
        .snapshots().map((snap) {
      final vendors = <JobworkVendor>[];
      final defaults = <String, String>{};
      for (final doc in snap.docs) {
        if (doc.id == '_defaults') {
          defaults.addAll(Map<String, String>.from(doc.data()));
        } else {
          vendors.add(JobworkVendor.fromMap(doc.id, doc.data()));
        }
      }
      vendors.sort((a, b) => a.name.toUpperCase().compareTo(b.name.toUpperCase()));
      return VendorDirectory(vendors, defaults);
    });
  }

  Future<void> setPreferredVendor(String orgId, String type, String id) {
    return firestore.collection(FirestorePaths.jobworkVendorsCollection(orgId))
        .doc('_defaults').set({type: id}, SetOptions(merge: true));
  }

  Future<JobworkVendor> saveJobworkVendor(String orgId, JobworkVendor vendor) async {
    final vendors = firestore.collection(FirestorePaths.jobworkVendorsCollection(orgId));
    final doc = vendor.id.isEmpty ? vendors.doc() : vendors.doc(vendor.id);
    final data = vendor.toMap();
    await doc.set({...data, 'updatedAt': FieldValue.serverTimestamp()});
    return JobworkVendor.fromMap(doc.id, data);
  }

  /// Stream of recent Jobwork Purchase Orders created for an order.
  Stream<List<JobworkPoModel>> streamJobworkPos(String orgId, String orderId, {int limit = 50}) {
    return firestore
        .collection(FirestorePaths.jobworkPosCollection(orgId))
        .where('orderId', isEqualTo: orderId)
        .limit(limit)
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map((doc) => JobworkPoModel.fromMap(doc.data(), doc.id))
              .toList();
          // Sort client-side to avoid requiring a composite Firestore index on (orderId, createdAt).
          list.sort((a, b) {
            final aTime = a.createdAt ?? a.date;
            final bTime = b.createdAt ?? b.date;
            return bTime.compareTo(aTime);
          });
          return list;
        });
  }

  /// Returns the next sequential Jobwork PO number (starting from 1) for [poType].
  Future<String> getNextJobworkPoNumber(
    String orgId,
    String poType, {
    DateTime? date,
  }) async {
    final targetDate = date ?? DateTime.now();
    try {
      final snap = await firestore
          .collection(FirestorePaths.jobworkPosCollection(orgId))
          .where('poType', isEqualTo: poType)
          .get();
      final existing = snap.docs
          .map((doc) => JobworkPoModel.fromMap(doc.data(), doc.id));
      return JobworkPoModel.nextPoNumber(
        existing: existing,
        poType: poType,
        date: targetDate,
      );
    } catch (_) {
      return JobworkPoModel.nextPoNumber(
        existing: const [],
        poType: poType,
        date: targetDate,
      );
    }
  }

  /// Saves (creates or updates) an M/G Jobwork Purchase Order.
  Future<String> saveJobworkPo(String orgId, JobworkPoModel po) async {
    try {
      final collectionRef = firestore.collection(FirestorePaths.jobworkPosCollection(orgId));
      final docRef = po.id.isNotEmpty ? collectionRef.doc(po.id) : collectionRef.doc();
      final toSave = po.copyWith(id: docRef.id);
      await docRef.set(toSave.toMap(), SetOptions(merge: true));
      return docRef.id;
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to save Jobwork PO: ${e.message}', code: e.code);
    }
  }

  Future<void> updateJobworkPoAddress(String orgId, String poId, String address) async {
    if (address.trim().isEmpty) throw ArgumentError('Company address is required.');
    await firestore.doc(FirestorePaths.jobworkPoDoc(orgId, poId)).update({
      'companyAddress': address.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes a Jobwork Purchase Order.
  Future<void> deleteJobworkPo(String orgId, String poId) async {
    try {
      await firestore.doc(FirestorePaths.jobworkPoDoc(orgId, poId)).delete();
    } on FirebaseException catch (e) {
      throw DatabaseException('Failed to delete Jobwork PO: ${e.message}', code: e.code);
    }
  }
}
