import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_shell.dart';
import 'package:unity/features/notifications/data/models/app_notification_model.dart';
import 'package:unity/features/notifications/data/repositories/notification_repository.dart';
import 'package:unity/features/notifications/presentation/providers/notification_providers.dart';
import 'package:unity/features/notifications/presentation/screens/notifications_screen.dart';

class _MockNotificationRepo extends Mock implements NotificationRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FakeAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

void main() {
  final now = DateTime(2026, 12, 30, 16, 30);
  final employee = AppUserModel(
    uid: 'emp-1',
    email: 'emp@unity.test',
    fullName: 'Rahul Sharma',
    role: UserRole.employee,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  final stageNotification = AppNotificationModel(
    id: 'n1',
    organizationId: 'org_unity_001',
    recipientUid: 'emp-1',
    title: 'New Stage Assigned',
    body: 'FORMING TOOL (WO-1001) • Step 4: M&G (Milling & Grinding)',
    type: 'STAGE_ASSIGNED',
    orderId: 'order-1',
    orderNumber: 'WO-1001',
    productName: 'FORMING TOOL',
    processId: 'proc-4',
    isRead: false,
    createdAt: now,
  );

  final taskNotification = AppNotificationModel(
    id: 'n2',
    organizationId: 'org_unity_001',
    recipientUid: 'emp-1',
    title: 'New Task Assigned',
    body: 'WO-1002 • Check plate thickness',
    type: 'TASK_ASSIGNED',
    isRead: true,
    createdAt: now.subtract(const Duration(hours: 2)),
  );

  test('formatAssignmentBody formats cleanly with missing fields', () {
    expect(
      NotificationRepository.formatAssignmentBody(
        productName: 'FORMING TOOL',
        orderNumber: 'WO-1001',
        detail: 'Step 4: M&G',
      ),
      'FORMING TOOL (WO-1001) • Step 4: M&G',
    );
    expect(
      NotificationRepository.formatAssignmentBody(
        productName: '',
        orderNumber: 'WO-1001',
        detail: 'Step 2',
      ),
      'WO-1001 • Step 2',
    );
    expect(
      NotificationRepository.formatAssignmentBody(
        productName: 'FORMING TOOL',
        orderNumber: '',
        detail: '',
      ),
      'FORMING TOOL',
    );
  });

  test('AppNotificationModel round-trips via fromMap/toMap', () {
    final map = stageNotification.toMap();
    final restored = AppNotificationModel.fromMap('n1', map);
    expect(restored.organizationId, 'org_unity_001');
    expect(restored.recipientUid, 'emp-1');
    expect(restored.title, 'New Stage Assigned');
    expect(restored.type, 'STAGE_ASSIGNED');
    expect(restored.isRead, false);
  });

  testWidgets('NotificationBellButton shows unread count and opens inbox',
      (tester) async {
    final mockRepo = _MockNotificationRepo();
    when(
      () => mockRepo.markAsRead(
        orgId: any(named: 'orgId'),
        notificationId: any(named: 'notificationId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockRepo.markAllAsRead(
        orgId: any(named: 'orgId'),
        notifications: any(named: 'notifications'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          notificationRepositoryProvider.overrideWithValue(mockRepo),
          employeeNotificationsStreamProvider.overrideWith(
            (ref) => Stream.value([stageNotification, taskNotification]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            appBar: AppBar(actions: const [NotificationBellButton()]),
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byType(NotificationBellButton));
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Mark all read'), findsOneWidget);
    expect(find.text('New Stage Assigned'), findsOneWidget);
    expect(find.text('New Task Assigned'), findsOneWidget);

    // Mark all read
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    verify(
      () => mockRepo.markAllAsRead(
        orgId: 'org_unity_001',
        notifications: [stageNotification, taskNotification],
      ),
    ).called(1);

    // Tap unread notification marks it read and pops inbox
    await tester.tap(find.text('New Stage Assigned'));
    await tester.pumpAndSettle();
    verify(
      () => mockRepo.markAsRead(
        orgId: 'org_unity_001',
        notificationId: 'n1',
      ),
    ).called(1);
    expect(find.text('Notifications'), findsNothing);
  });

  testWidgets('EmployeeShell pops SnackBar only for newly arrived unread notifications',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final streamController = StreamController<List<AppNotificationModel>>();
    addTearDown(streamController.close);
    streamController.add([taskNotification]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          employeeSummaryMetricsProvider
              .overrideWithValue(const EmployeeSummaryMetrics.zero()),
          employeeNotificationsStreamProvider
              .overrideWith((ref) => streamController.stream),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const EmployeeShell(
            child: Center(child: Text('HOME')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Existing notification on initial load does NOT trigger SnackBar
    expect(find.text('View'), findsNothing);

    // Brand-new unread notification triggers live floating banner
    streamController.add([stageNotification, taskNotification]);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'New Stage Assigned: FORMING TOOL (WO-1001) • Step 4: M&G (Milling & Grinding)',
      ),
      findsOneWidget,
    );
    expect(find.text('View'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
