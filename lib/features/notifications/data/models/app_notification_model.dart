import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents an in-app notification stored under
/// `organizations/{orgId}/notifications/{notificationId}`.
class AppNotificationModel {
  final String id;
  final String organizationId;
  final String recipientUid;
  final String title;
  final String body;
  final String type; // 'STAGE_ASSIGNED', 'SUB_PROCESS_ASSIGNED', 'BOM_DOC_ASSIGNED', 'TASK_ASSIGNED'
  final String orderId;
  final String orderNumber;
  final String productName;
  final String processId;
  final bool isRead;
  final DateTime? createdAt;
  final DateTime? readAt;

  const AppNotificationModel({
    required this.id,
    required this.organizationId,
    required this.recipientUid,
    required this.title,
    required this.body,
    this.type = 'TASK_ASSIGNED',
    this.orderId = '',
    this.orderNumber = '',
    this.productName = '',
    this.processId = '',
    this.isRead = false,
    this.createdAt,
    this.readAt,
  });

  factory AppNotificationModel.fromFirestore(DocumentSnapshot doc) {
    return AppNotificationModel.fromMap(
      doc.id,
      (doc.data() as Map<String, dynamic>?) ?? {},
    );
  }

  factory AppNotificationModel.fromMap(String id, Map<String, dynamic> data) {
    DateTime? parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      return null;
    }

    return AppNotificationModel(
      id: id,
      organizationId: data['organizationId'] as String? ?? '',
      recipientUid: data['recipientUid'] as String? ?? '',
      title: data['title'] as String? ?? 'New Notification',
      body: data['body'] as String? ?? '',
      type: data['type'] as String? ?? 'TASK_ASSIGNED',
      orderId: data['orderId'] as String? ?? '',
      orderNumber: data['orderNumber'] as String? ?? '',
      productName: data['productName'] as String? ?? '',
      processId: data['processId'] as String? ?? '',
      isRead: data['isRead'] as bool? ?? false,
      createdAt: parseDate(data['createdAt']),
      readAt: parseDate(data['readAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'organizationId': organizationId.trim(),
      'recipientUid': recipientUid.trim(),
      'title': title.trim(),
      'body': body.trim(),
      'type': type.trim(),
      'orderId': orderId.trim(),
      'orderNumber': orderNumber.trim(),
      'productName': productName.trim(),
      'processId': processId.trim(),
      'isRead': isRead,
      'createdAt': createdAt != null
          ? Timestamp.fromDate(createdAt!)
          : FieldValue.serverTimestamp(),
      'readAt': readAt != null ? Timestamp.fromDate(readAt!) : null,
    };
  }

  AppNotificationModel copyWith({
    String? id,
    String? organizationId,
    String? recipientUid,
    String? title,
    String? body,
    String? type,
    String? orderId,
    String? orderNumber,
    String? productName,
    String? processId,
    bool? isRead,
    DateTime? createdAt,
    DateTime? readAt,
  }) {
    return AppNotificationModel(
      id: id ?? this.id,
      organizationId: organizationId ?? this.organizationId,
      recipientUid: recipientUid ?? this.recipientUid,
      title: title ?? this.title,
      body: body ?? this.body,
      type: type ?? this.type,
      orderId: orderId ?? this.orderId,
      orderNumber: orderNumber ?? this.orderNumber,
      productName: productName ?? this.productName,
      processId: processId ?? this.processId,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
      readAt: readAt ?? this.readAt,
    );
  }
}
