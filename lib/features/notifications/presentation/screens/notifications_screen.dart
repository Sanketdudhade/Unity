import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/notifications/data/models/app_notification_model.dart';
import 'package:unity/features/notifications/presentation/providers/notification_providers.dart';

/// Compact bell icon button with a live unread badge for the Employee top bar.
class NotificationBellButton extends ConsumerWidget {
  const NotificationBellButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final unreadCount = ref.watch(unreadNotificationsCountProvider);

    return IconButton(
      tooltip: unreadCount > 0
          ? 'Notifications ($unreadCount unread)'
          : 'Notifications',
      visualDensity: VisualDensity.compact,
      onPressed: () => NotificationsScreen.show(context),
      icon: Badge(
        isLabelVisible: unreadCount > 0,
        backgroundColor: tokens.danger,
        textColor: Colors.white,
        label: Text(
          unreadCount > 99 ? '99+' : '$unreadCount',
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
        ),
        child: Icon(
          unreadCount > 0
              ? Icons.notifications_active_rounded
              : Icons.notifications_outlined,
          size: 21,
          color: unreadCount > 0
              ? theme.colorScheme.primary
              : (isDark ? const Color(0xFFA6B6CB) : const Color(0xFF475569)),
        ),
      ),
    );
  }
}

/// Real-time in-app notifications inbox for employees.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final _dateFormat = DateFormat('dd MMM yyyy, hh:mm a');
  bool _isMarkingAll = false;

  IconData _iconForType(String type) {
    switch (type.toUpperCase()) {
      case 'STAGE_ASSIGNED':
        return Icons.precision_manufacturing_rounded;
      case 'SUB_PROCESS_ASSIGNED':
        return Icons.account_tree_rounded;
      case 'BOM_DOC_ASSIGNED':
        return Icons.description_outlined;
      case 'TASK_ASSIGNED':
      default:
        return Icons.assignment_ind_rounded;
    }
  }

  int _targetTabForType(String type) {
    switch (type.toUpperCase()) {
      case 'STAGE_ASSIGNED':
      case 'SUB_PROCESS_ASSIGNED':
        return 1; // Products & Flow
      case 'BOM_DOC_ASSIGNED':
      case 'TASK_ASSIGNED':
      default:
        return 2; // My Tasks
    }
  }

  Future<void> _onTapNotification(AppNotificationModel notification) async {
    final orgId = ref.read(authStateProvider).user?.organizationId ?? '';
    if (!notification.isRead && orgId.isNotEmpty) {
      try {
        await ref.read(notificationRepositoryProvider).markAsRead(
              orgId: orgId,
              notificationId: notification.id,
            );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not mark notification as read: $e')),
          );
        }
      }
    }
    if (!mounted) return;
    ref.read(employeeSelectedTabProvider.notifier).state =
        _targetTabForType(notification.type);
    Navigator.of(context).pop();
  }

  Future<void> _markAllRead(List<AppNotificationModel> notifications) async {
    final orgId = ref.read(authStateProvider).user?.organizationId ?? '';
    if (orgId.isEmpty || _isMarkingAll) return;

    setState(() => _isMarkingAll = true);
    try {
      await ref.read(notificationRepositoryProvider).markAllAsRead(
            orgId: orgId,
            notifications: notifications,
          );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not mark all as read: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isMarkingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final textPrimary =
        isDark ? const Color(0xFFE8EEF7) : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFFA6B6CB) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF152235) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0);

    final notificationsAsync = ref.watch(employeeNotificationsStreamProvider);
    final notifications =
        notificationsAsync.value ?? const <AppNotificationModel>[];
    final unreadCount = notifications.where((n) => !n.isRead).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (unreadCount > 0)
            TextButton.icon(
              onPressed: _isMarkingAll ? null : () => _markAllRead(notifications),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: _isMarkingAll
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('Mark all read'),
            ),
        ],
      ),
      body: notificationsAsync.when(
        loading: () =>
            const LoadingWidget(message: 'Loading live notifications...'),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Could not load notifications: $e',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: tokens.danger),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () =>
                      ref.invalidate(employeeNotificationsStreamProvider),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 48,
                      color: textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No notifications yet',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'When an admin assigns you a stage or task, it will show up here live.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: textSecondary),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final isUnread = !item.isRead;
              final timeText = item.createdAt != null
                  ? _dateFormat.format(item.createdAt!.toLocal())
                  : 'Just now';

              return Material(
                color: isUnread ? tokens.primarySoft : cardBg,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: () => _onTapNotification(item),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isUnread
                            ? theme.colorScheme.primary.withValues(alpha: 0.4)
                            : borderColor,
                        width: isUnread ? 1.3 : 1.0,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: isUnread
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.14)
                                : (isDark
                                    ? const Color(0xFF1E2B41)
                                    : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _iconForType(item.type),
                            size: 20,
                            color: isUnread
                                ? theme.colorScheme.primary
                                : textSecondary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: isUnread
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (isUnread)
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                              if (item.body.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  item.body,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: textPrimary.withValues(
                                      alpha: isUnread ? 0.9 : 0.78,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                timeText,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
