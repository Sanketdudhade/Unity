import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/multi_operator_selector.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  final now = DateTime(2026, 12, 18, 10, 0);

  AppUserModel makeEmployee(String uid, String name) => AppUserModel(
        uid: uid,
        fullName: name,
        email: '$uid@unity.in',
        role: UserRole.employee,
        organizationId: 'org_1',
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );

  final emp1 = makeEmployee('emp_1', 'Aniket Bankar');
  final emp2 = makeEmployee('emp_2', 'Priya Patel');
  final emp3 = makeEmployee('emp_3', 'Rohan Verma');

  group('OrderProcessModel multi-operator support', () {
    test('serializes and parses multiple assigned operators while keeping legacy fields synced', () {
      const stage = OrderProcessModel(
        id: 'proc_2',
        orderId: 'ord_1',
        templateStepId: 'ncut_2',
        name: 'Material Order Date',
        sequence: 2,
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aniket Bankar, Priya Patel',
        assignedEmployeeUids: ['emp_1', 'emp_2'],
        assignedEmployeeNames: ['Aniket Bankar', 'Priya Patel'],
        targetQty: 100,
        status: 'ASSIGNED',
      );

      final map = stage.toMap();
      expect(map['assignedEmployeeUid'], equals('emp_1'));
      expect(map['assignedEmployeeName'], equals('Aniket Bankar, Priya Patel'));
      expect(map['assignedEmployeeUids'], equals(['emp_1', 'emp_2']));
      expect(map['assignedEmployeeNames'], equals(['Aniket Bankar', 'Priya Patel']));

      final parsed = OrderProcessModel.fromMap('proc_2', map, 'ord_1');
      expect(parsed.resolvedAssignedUids, equals(['emp_1', 'emp_2']));
      expect(parsed.resolvedAssignedNames, equals(['Aniket Bankar', 'Priya Patel']));
      expect(parsed.assignedOperatorsDisplay, equals('Aniket Bankar, Priya Patel'));
      expect(parsed.hasAssignedOperator, isTrue);
      expect(parsed.isAssignedTo('emp_1', 'Aniket Bankar'), isTrue);
      expect(parsed.isAssignedTo('emp_2', 'Priya Patel'), isTrue);
      expect(parsed.isAssignedTo('emp_3', 'Rohan Verma'), isFalse);
    });

    test('falls back cleanly for legacy single-operator documents', () {
      final legacy = OrderProcessModel.fromMap('proc_legacy', {
        'templateStepId': 'step_4',
        'name': 'M&G',
        'sequence': 4,
        'assignedEmployeeUid': 'emp_2',
        'assignedEmployeeName': 'Priya Patel',
        'targetQty': 50,
        'status': 'ASSIGNED',
      });

      expect(legacy.resolvedAssignedUids, equals(['emp_2']));
      expect(legacy.resolvedAssignedNames, equals(['Priya Patel']));
      expect(legacy.isAssignedTo('emp_2', 'Priya Patel'), isTrue);
      expect(legacy.isAssignedTo('emp_1', 'Aniket Bankar'), isFalse);
    });

    test('buildEmployeeHistoryItems includes completed multi-operator stage for all assigned operators', () {
      final completedStage = OrderProcessModel(
        id: 'proc_2',
        orderId: 'ord_1',
        templateStepId: 'ncut_2',
        name: 'Material Order Date',
        sequence: 2,
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aniket Bankar, Priya Patel',
        assignedEmployeeUids: const ['emp_1', 'emp_2'],
        assignedEmployeeNames: const ['Aniket Bankar', 'Priya Patel'],
        targetQty: 100,
        completedQty: 100,
        status: 'COMPLETED',
        completedAt: now,
      );

      final orders = [
        const ProductionOrder(
          id: 'ord_1',
          orderNumber: 'WO-931794',
          productName: 'BRAKET',
          targetQuantity: 100,
          unit: 'PCS',
          status: 'in_production',
          priority: 'normal',
        ),
      ];

      final hist1 = buildEmployeeHistoryItems(
        stages: [completedStage],
        completedTasks: const [],
        orders: orders,
        currentUid: emp1.uid,
        currentName: emp1.fullName,
      );
      final hist2 = buildEmployeeHistoryItems(
        stages: [completedStage],
        completedTasks: const [],
        orders: orders,
        currentUid: emp2.uid,
        currentName: emp2.fullName,
      );
      final hist3 = buildEmployeeHistoryItems(
        stages: [completedStage],
        completedTasks: const [],
        orders: orders,
        currentUid: emp3.uid,
        currentName: emp3.fullName,
      );

      expect(hist1.length, equals(1));
      expect(hist2.length, equals(1));
      expect(hist3, isEmpty);
    });
  });

  group('MultiOperatorChecklist & dual-operator permissions', () {
    testWidgets('MultiOperatorChecklist lets admin select multiple operators and clear', (tester) async {
      var selectedUids = <String>[];
      var selectedNames = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => MultiOperatorChecklist(
                employees: [emp1, emp2, emp3],
                selectedUids: selectedUids,
                onChanged: (uids, names) {
                  setState(() {
                    selectedUids = uids;
                    selectedNames = names;
                  });
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Assigned Operators: Unassigned (Shop-Floor Team)'), findsOneWidget);

      // Search by letter/substring to filter list
      await tester.enterText(find.byType(TextField), 'pri');
      await tester.pump();
      expect(find.text('Priya Patel'), findsOneWidget);
      expect(find.text('Aniket Bankar'), findsNothing);
      expect(find.text('Rohan Verma'), findsNothing);

      // Select filtered operator, then clear search and select second operator
      await tester.tap(find.text('Priya Patel'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.clear_rounded));
      await tester.pump();
      await tester.tap(find.text('Aniket Bankar'));
      await tester.pump();

      expect(selectedUids, equals(['emp_2', 'emp_1']));
      expect(selectedNames, equals(['Priya Patel', 'Aniket Bankar']));
      expect(find.text('Assigned Operators (2)'), findsOneWidget);

      await tester.tap(find.text('Clear all'));
      await tester.pump();
      expect(selectedUids, isEmpty);
      expect(selectedNames, isEmpty);
    });

    testWidgets('Both assigned operators see unlocked Station Actions while unassigned operator is locked out', (tester) async {
      const order = ProductionOrder(
        id: 'ord_1',
        orderNumber: 'WO-931794',
        productName: 'BRAKET',
        targetQuantity: 100,
        unit: 'PCS',
        status: 'in_production',
        priority: 'normal',
      );
      const multiStage = OrderProcessModel(
        id: 'proc_2',
        orderId: 'ord_1',
        templateStepId: 'ncut_2',
        name: 'Material Order Date',
        sequence: 2,
        assignedEmployeeUid: 'emp_1',
        assignedEmployeeName: 'Aniket Bankar, Priya Patel',
        assignedEmployeeUids: ['emp_1', 'emp_2'],
        assignedEmployeeNames: ['Aniket Bankar', 'Priya Patel'],
        targetQty: 100,
        status: 'IN_PROGRESS',
      );

      Future<void> pumpForUser(AppUserModel user) async {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('scope_${user.uid}'),
            overrides: [
              authStateProvider.overrideWith(
                () => _FakeAuthNotifier(AuthState.authenticated(user)),
              ),
              orderProcessesStreamProvider('ord_1').overrideWith(
                (ref) => Stream.value([multiStage]),
              ),
              processUpdatesStreamProvider((orderId: 'ord_1', processId: 'proc_2')).overrideWith(
                (ref) => Stream.value(const []),
              ),
              employeesStreamProvider.overrideWith(
                (ref) => Stream.value([emp1, emp2, emp3]),
              ),
              productsStreamProvider.overrideWith((ref) => Stream.value(const [])),
              productBomsStreamProvider('ord_1').overrideWith((ref) => Stream.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Scaffold(
                body: ProcessStageActionsDialog(
                  order: order,
                  process: multiStage,
                  allStageStatuses: {2: 'IN_PROGRESS'},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // Operator 1 can update status
      await pumpForUser(emp1);
      expect(find.text('Submit Sign-off'), findsOneWidget);
      expect(find.textContaining('Station actions are reserved'), findsNothing);

      // Operator 2 can ALSO update status
      await pumpForUser(emp2);
      expect(find.text('Submit Sign-off'), findsOneWidget);
      expect(find.textContaining('Station actions are reserved'), findsNothing);

      // Unassigned Operator 3 cannot update status
      await pumpForUser(emp3);
      expect(find.text('Submit Sign-off'), findsNothing);
      expect(
        find.textContaining('Station actions are reserved for the assigned operator (Aniket Bankar, Priya Patel)'),
        findsOneWidget,
      );
    });
  });
}
