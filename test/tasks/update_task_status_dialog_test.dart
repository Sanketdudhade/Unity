import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/tasks/data/models/process_task_model.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';
import 'package:unity/features/tasks/presentation/widgets/update_task_status_dialog.dart';

class _MockProductionRepo extends Mock implements ProductionRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FakeAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

void main() {
  final now = DateTime(2026, 12, 30);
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

  OrderProcessModel buildStage({
    String status = 'IN_PROGRESS',
    String assignedUid = 'emp-1',
    String assignedName = 'Rahul Sharma',
  }) {
    return OrderProcessModel(
      id: 'proc-4',
      orderId: 'order-1',
      templateStepId: 's4',
      name: 'M&G (Milling & Grinding)',
      sequence: 4,
      targetQty: 1,
      status: status,
      assignedEmployeeUid: assignedUid,
      assignedEmployeeName: assignedName,
    );
  }

  Future<void> pumpDialog(
    WidgetTester tester, {
    required _MockProductionRepo mockRepo,
    required OrderProcessModel stage,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(employee)),
          ),
          productionRepositoryProvider.overrideWithValue(mockRepo),
          tasksStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProcessTask>[]),
          ),
          employeeAssignedProcessesStreamProvider.overrideWith(
            (ref) => Stream.value([stage]),
          ),
          productionOrdersStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProductionOrder>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: UpdateTaskStatusDialog(initialStage: stage),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('employee selecting Pending maps assigned stage to ASSIGNED (not PENDING_APPROVAL)',
      (tester) async {
    final mockRepo = _MockProductionRepo();
    when(
      () => mockRepo.updateProcessStatus(
        orgId: any(named: 'orgId'),
        orderId: any(named: 'orderId'),
        processId: any(named: 'processId'),
        newStatus: any(named: 'newStatus'),
        notes: any(named: 'notes'),
        actorUid: any(named: 'actorUid'),
        actorName: any(named: 'actorName'),
      ),
    ).thenAnswer((_) async {});

    await pumpDialog(tester, mockRepo: mockRepo, stage: buildStage());

    await tester.tap(find.text('Pending'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Update Status'));
    await tester.pumpAndSettle();

    verify(
      () => mockRepo.updateProcessStatus(
        orgId: 'org_unity_001',
        orderId: 'order-1',
        processId: 'proc-4',
        newStatus: 'ASSIGNED',
        notes: '',
        actorUid: 'emp-1',
        actorName: 'Rahul Sharma',
      ),
    ).called(1);
  });

  testWidgets('employee selecting Completed still submits PENDING_APPROVAL for sign-off',
      (tester) async {
    final mockRepo = _MockProductionRepo();
    when(
      () => mockRepo.updateProcessStatus(
        orgId: any(named: 'orgId'),
        orderId: any(named: 'orderId'),
        processId: any(named: 'processId'),
        newStatus: any(named: 'newStatus'),
        notes: any(named: 'notes'),
        actorUid: any(named: 'actorUid'),
        actorName: any(named: 'actorName'),
      ),
    ).thenAnswer((_) async {});

    await pumpDialog(tester, mockRepo: mockRepo, stage: buildStage());

    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Update Status'));
    await tester.pumpAndSettle();

    verify(
      () => mockRepo.updateProcessStatus(
        orgId: 'org_unity_001',
        orderId: 'order-1',
        processId: 'proc-4',
        newStatus: 'PENDING_APPROVAL',
        notes: '',
        actorUid: 'emp-1',
        actorName: 'Rahul Sharma',
      ),
    ).called(1);
  });

  testWidgets('saving notes on PENDING_APPROVAL stage preserves PENDING_APPROVAL',
      (tester) async {
    final mockRepo = _MockProductionRepo();
    when(
      () => mockRepo.updateProcessStatus(
        orgId: any(named: 'orgId'),
        orderId: any(named: 'orderId'),
        processId: any(named: 'processId'),
        newStatus: any(named: 'newStatus'),
        notes: any(named: 'notes'),
        actorUid: any(named: 'actorUid'),
        actorName: any(named: 'actorName'),
      ),
    ).thenAnswer((_) async {});

    await pumpDialog(
      tester,
      mockRepo: mockRepo,
      stage: buildStage(status: 'PENDING_APPROVAL'),
    );

    await tester.tap(find.widgetWithText(ElevatedButton, 'Update Status'));
    await tester.pumpAndSettle();

    verify(
      () => mockRepo.updateProcessStatus(
        orgId: 'org_unity_001',
        orderId: 'order-1',
        processId: 'proc-4',
        newStatus: 'PENDING_APPROVAL',
        notes: '',
        actorUid: 'emp-1',
        actorName: 'Rahul Sharma',
      ),
    ).called(1);
  });
}
