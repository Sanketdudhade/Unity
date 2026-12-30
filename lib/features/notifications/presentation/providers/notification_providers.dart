import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/notifications/data/models/app_notification_model.dart';
import 'package:unity/features/notifications/data/repositories/notification_repository.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  return NotificationRepository(firestore: firestore);
});

/// Real-time stream of in-app notifications for the currently logged-in user.
final employeeNotificationsStreamProvider =
    StreamProvider<List<AppNotificationModel>>((ref) {
  final user = ref.watch(authStateProvider).user;
  final orgId = user?.organizationId ?? '';
  final uid = user?.uid ?? '';
  if (orgId.isEmpty || uid.isEmpty) {
    return Stream.value(const []);
  }
  return ref
      .watch(notificationRepositoryProvider)
      .streamNotificationsForUser(orgId: orgId, uid: uid);
});

/// Unread notification count badge for the currently logged-in user.
final unreadNotificationsCountProvider = Provider<int>((ref) {
  final notifications = ref.watch(employeeNotificationsStreamProvider).value ??
      const <AppNotificationModel>[];
  return notifications.where((n) => !n.isRead).length;
});
