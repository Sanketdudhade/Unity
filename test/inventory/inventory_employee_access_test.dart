import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_sidebar.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/data/models/stock_movement_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/inventory/presentation/screens/add_material_screen.dart';
import 'package:unity/features/inventory/presentation/screens/inventory_screen.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  final now = DateTime(2026, 12, 29);

  final sampleMaterial = MaterialModel(
    id: 'mat_1',
    sku: 'M10X110',
    name: 'ALLEN BOLT',
    category: 'FASTENER',
    unit: 'PCS',
    unitScale: 1,
    minimumStock: 20,
    defaultLocation: 'Main Warehouse',
  );

  final sampleBalance = StockBalanceModel(
    id: 'mat_1_MAIN',
    materialId: 'mat_1',
    materialSku: 'M10X110',
    materialName: 'ALLEN BOLT',
    locationId: 'MAIN',
    locationName: 'Main Warehouse',
    currentQuantity: 40,
    allocatedQuantity: 0,
    availableQuantity: 40,
    unit: 'PCS',
    unitScale: 1,
    minimumStock: 20,
    updatedAt: now,
  );

  final regularEmployee = AppUserModel(
    uid: 'emp_regular',
    fullName: 'Regular Operator',
    email: 'operator@unity.com',
    role: UserRole.employee,
    organizationId: 'org_unity_001',
    isActive: true,
    canManageInventory: false,
    createdAt: now,
    updatedAt: now,
  );

  final storekeeperEmployee = regularEmployee.copyWith(
    uid: 'emp_store',
    fullName: 'Storekeeper User',
    email: 'store@unity.com',
    canManageInventory: true,
  );

  final adminUser = AppUserModel(
    uid: 'admin_1',
    fullName: 'Admin User',
    email: 'admin@unity.com',
    role: UserRole.admin,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );

  Widget wrapWithApp(AppUserModel user, Widget child) {
    return ProviderScope(
      key: ValueKey(user.uid),
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthNotifier(AuthState.authenticated(user))),
        stockBalancesStreamProvider.overrideWith((ref) => Stream.value([sampleBalance])),
        lowStockBalancesStreamProvider.overrideWith((ref) => Stream.value(const <StockBalanceModel>[])),
        materialsStreamProvider.overrideWith((ref) => Stream.value([sampleMaterial])),
        stockTransactionsStreamProvider.overrideWith((ref, _) => Stream.value(const <StockTransactionModel>[])),
        productsStreamProvider.overrideWith((ref) => Stream.value(const <ProductModel>[])),
        employeeSummaryMetricsProvider.overrideWithValue(const EmployeeSummaryMetrics.zero()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: child,
      ),
    );
  }

  group('Delegated Materials & Stock Access', () {
    testWidgets('non-granted employee sees Access Restricted on InventoryScreen', (tester) async {
      await tester.pumpWidget(wrapWithApp(regularEmployee, const InventoryScreen(isEmployeeMode: true)));
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(find.text('ALLEN BOLT'), findsNothing);
    });

    testWidgets('granted employee sees Add/Edit/Issue/Receive without Ledger, Low Stock, or BOMs tabs', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapWithApp(storekeeperEmployee, const InventoryScreen(isEmployeeMode: true)));
      await tester.pumpAndSettle();

      expect(find.text('ALLEN BOLT'), findsOneWidget);
      expect(find.text('Add Material'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Issue'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);

      expect(find.text('Transaction Ledger'), findsNothing);
      expect(find.text('Low Stock Alerts'), findsNothing);
      expect(find.text('Product BOMs'), findsNothing);
      expect(find.text('Ledger'), findsNothing);
    });

    testWidgets('granted employee InventoryScreen has zero overflow on narrow mobile (360x800)', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapWithApp(storekeeperEmployee, const InventoryScreen(isEmployeeMode: true)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('ALLEN BOLT'), findsOneWidget);
    });

    testWidgets('admin still sees all 4 tabs and Edit + Ledger actions', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapWithApp(adminUser, const InventoryScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Materials & Stock'), findsOneWidget);
      expect(find.text('Transaction Ledger'), findsOneWidget);
      expect(find.text('Low Stock Alerts'), findsOneWidget);
      expect(find.text('Product BOMs'), findsOneWidget);
      expect(find.text('Ledger'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Issue'), findsOneWidget);
      expect(find.text('Receive'), findsOneWidget);
    });

    testWidgets('AddMaterialScreen opens in edit mode with locked unit and no opening stock field', (tester) async {
      await tester.pumpWidget(wrapWithApp(storekeeperEmployee, AddMaterialScreen(existingMaterial: sampleMaterial)));
      await tester.pumpAndSettle();

      expect(find.text('Edit Material'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
      expect(find.text('M10X110'), findsOneWidget);
      expect(find.text('ALLEN BOLT'), findsOneWidget);
      expect(find.textContaining('Initial Opening Stock'), findsNothing);
    });

    testWidgets('EmployeeSidebar label switches based on canManageInventory', (tester) async {
      await tester.pumpWidget(wrapWithApp(regularEmployee, const Scaffold(body: EmployeeSidebar())));
      await tester.pumpAndSettle();
      expect(find.text('Material Usage'), findsOneWidget);
      expect(find.text('Materials & Stock'), findsNothing);

      await tester.pumpWidget(wrapWithApp(storekeeperEmployee, const Scaffold(body: EmployeeSidebar())));
      await tester.pumpAndSettle();
      expect(find.text('Materials & Stock'), findsOneWidget);
      expect(find.text('Material Usage'), findsNothing);
    });
  });
}
