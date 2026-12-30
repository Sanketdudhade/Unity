import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:unity/core/constants/firestore_paths.dart';
import 'package:unity/features/notifications/data/models/app_notification_model.dart';

/// Repository for real-time in-app notifications stored in Firestore.
/// Works on the free Firebase Spark plan without Cloud Functions or composite indexes.
class NotificationRepository {
  final FirebaseFirestore firestore;

  NotificationRepository({required this.firestore});

  /// Streams notifications addressed to [uid] inside [orgId], sorted newest-first in memory
  /// so no custom composite Firestore index is required.
  Stream<List<AppNotificationModel>> streamNotificationsForUser({
    required String orgId,
    required String uid,
    int limit = 200,
  }) {
    return firestore
        .collection(FirestorePaths.notificationsCollection(orgId))
        .where('recipientUid', isEqualTo: uid.trim())
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final items = snapshot.docs
          .map((doc) => AppNotificationModel.fromFirestore(doc))
          .toList()
        ..sort((a, b) {
          // Local pending serverTimestamp writes have null createdAt; keep them at the top.
          final aTime = a.createdAt;
          final bTime = b.createdAt;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return -1;
          if (bTime == null) return 1;
          return bTime.compareTo(aTime);
        });
      return items;
    });
  }

  /// Adds a notification document into an existing [WriteBatch] atomically.
  static void addNotificationToBatch({
    required FirebaseFirestore firestore,
    required WriteBatch batch,
    required String orgId,
    required String recipientUid,
    required String title,
    required String body,
    required String type,
    String orderId = '',
    String orderNumber = '',
    String productName = '',
    String processId = '',
  }) {
    final cleanUid = recipientUid.trim();
    final cleanOrg = orgId.trim();
    if (cleanUid.isEmpty || cleanOrg.isEmpty) return;

    final ref = firestore
        .collection(FirestorePaths.notificationsCollection(cleanOrg))
        .doc();
    final notification = AppNotificationModel(
      id: ref.id,
      organizationId: cleanOrg,
      recipientUid: cleanUid,
      title: title,
      body: body,
      type: type,
      orderId: orderId,
      orderNumber: orderNumber,
      productName: productName,
      processId: processId,
    );
    batch.set(ref, notification.toMap());
  }

  /// Best-effort helper to create a single notification document.
  Future<void> createNotification({
    required String orgId,
    required String recipientUid,
    required String title,
    required String body,
    required String type,
    String orderId = '',
    String orderNumber = '',
    String productName = '',
    String processId = '',
  }) async {
    final cleanUid = recipientUid.trim();
    final cleanOrg = orgId.trim();
    if (cleanUid.isEmpty || cleanOrg.isEmpty) return;

    final ref = firestore
        .collection(FirestorePaths.notificationsCollection(cleanOrg))
        .doc();
    final notification = AppNotificationModel(
      id: ref.id,
      organizationId: cleanOrg,
      recipientUid: cleanUid,
      title: title,
      body: body,
      type: type,
      orderId: orderId,
      orderNumber: orderNumber,
      productName: productName,
      processId: processId,
    );
    await ref.set(notification.toMap());
  }

  /// Marks a single notification read without modifying restricted keys (`recipientUid`, `organizationId`).
  Future<void> markAsRead({
    required String orgId,
    required String notificationId,
  }) async {
    await firestore
        .doc(FirestorePaths.notificationDoc(orgId, notificationId))
        .update({
      'isRead': true,
      'readAt': FieldValue.serverTimestamp(),
    });
  }

  /// Marks all provided unread notifications as read in safe Firestore batch chunks.
  Future<void> markAllAsRead({
    required String orgId,
    required List<AppNotificationModel> notifications,
  }) async {
    final unread = notifications.where((n) => !n.isRead && n.id.isNotEmpty).toList();
    if (unread.isEmpty) return;

    const chunkSize = 400;
    for (int i = 0; i < unread.length; i += chunkSize) {
      final batch = firestore.batch();
      final end = (i + chunkSize < unread.length) ? i + chunkSize : unread.length;
      for (int j = i; j < end; j++) {
        final ref = firestore.doc(FirestorePaths.notificationDoc(orgId, unread[j].id));
        batch.update(ref, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  /// Formats a concise notification body for production orders and stages.
  static String formatAssignmentBody({
    required String productName,
    required String orderNumber,
    required String detail,
  }) {
    final cleanProduct = productName.trim();
    final cleanOrder = orderNumber.trim();
    final cleanDetail = detail.trim();
    final prefix = [
      if (cleanProduct.isNotEmpty) cleanProduct,
      if (cleanOrder.isNotEmpty)
        (cleanProduct.isNotEmpty ? '($cleanOrder)' : cleanOrder),
    ].join(' ');
    if (prefix.isEmpty) return cleanDetail;
    if (cleanDetail.isEmpty) return prefix;
    return '$prefix • $cleanDetail';
  }
}
