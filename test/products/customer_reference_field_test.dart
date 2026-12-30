import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/repositories/billing_repository.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/data/repositories/product_repository.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/products/presentation/screens/product_list_screen.dart';
import 'package:unity/features/products/presentation/widgets/customer_reference_field.dart';

class _MockBillingRepository extends Mock implements BillingRepository {}

class _MockProductRepository extends Mock implements ProductRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FakeAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _CustomerHarness extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String>? onChanged;

  const _CustomerHarness({this.initialValue = '', this.onChanged});

  @override
  State<_CustomerHarness> createState() => _CustomerHarnessState();
}

class _CustomerHarnessState extends State<_CustomerHarness> {
  late String _value = widget.initialValue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: CustomerReferenceField(
          value: _value,
          onChanged: (v) {
            setState(() => _value = v);
            widget.onChanged?.call(v);
          },
        ),
      ),
    );
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const CustomerBillingModel(id: '', customerName: 'fallback'),
    );
    registerFallbackValue(
      const ProductModel(id: '', partCode: 'P-01', name: 'Part'),
    );
  });

  Widget wrap(Widget child, List<dynamic> overrides) {
    return ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: child,
      ),
    );
  }

  testWidgets('searches, filters, selects, and clears saved customers',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    final changes = <String>[];
    final customers = [
      const CustomerBillingModel(id: '1', customerName: 'Tool Tech'),
      const CustomerBillingModel(id: '2', customerName: 'BAJAJ'),
      const CustomerBillingModel(id: '3', customerName: 'KESHARDEEP'),
      const CustomerBillingModel(id: '4', customerName: 'tool tech'),
    ];

    await tester.pumpWidget(
      wrap(
        _CustomerHarness(onChanged: changes.add),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider
              .overrideWith((ref) => Stream.value(customers)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // Open searchable customer picker
    await tester.tap(find.text('Select or search customer'));
    await tester.pumpAndSettle();

    expect(find.text('Select Customer'), findsOneWidget);
    expect(find.text('No customer'), findsOneWidget);
    expect(find.text('BAJAJ'), findsOneWidget);
    expect(find.text('KESHARDEEP'), findsOneWidget);
    expect(find.text('Tool Tech'), findsOneWidget);
    expect(find.text('tool tech'), findsNothing);
    expect(find.text('Add fixed customer...'), findsOneWidget);

    // Filter with search query (case-insensitive)
    await tester.enterText(
      find.widgetWithText(TextField, 'Search customer name...'),
      'kesh',
    );
    await tester.pumpAndSettle();

    expect(find.text('KESHARDEEP'), findsOneWidget);
    expect(find.text('BAJAJ'), findsNothing);
    expect(find.text('Tool Tech'), findsNothing);

    // Select filtered result
    await tester.tap(find.text('KESHARDEEP'));
    await tester.pumpAndSettle();
    expect(changes.last, 'KESHARDEEP');
    expect(find.text('KESHARDEEP'), findsOneWidget);

    // Clear with inline clear button
    await tester.tap(find.byTooltip('Clear customer'));
    await tester.pumpAndSettle();
    expect(changes.last, '');
    expect(find.text('Select or search customer'), findsOneWidget);
  });

  testWidgets('quick-adds non-matching search query as fixed customer',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    final changes = <String>[];
    when(() => mockBilling.saveCustomer(any())).thenAnswer((_) async {});

    await tester.pumpWidget(
      wrap(
        _CustomerHarness(onChanged: changes.add),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith(
            (ref) => Stream.value(const [
              CustomerBillingModel(id: '1', customerName: 'BAJAJ'),
            ]),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select or search customer'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search customer name...'),
      '  AeroTech Systems  ',
    );
    await tester.pumpAndSettle();

    expect(find.text('No customers match "AeroTech Systems"'), findsOneWidget);
    await tester.tap(find.text('Add "AeroTech Systems" as fixed customer'));
    await tester.pumpAndSettle();

    final captured = verify(() => mockBilling.saveCustomer(captureAny()))
        .captured
        .single as CustomerBillingModel;
    expect(captured.customerName, 'AeroTech Systems');
    expect(changes.last, 'AeroTech Systems');
    expect(find.text('AeroTech Systems'), findsOneWidget);
    expect(find.text('Not in fixed customer list.'), findsNothing);
  });

  testWidgets('matches existing value case-insensitively without error',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    final customers = [
      const CustomerBillingModel(id: '1', customerName: 'bajaj'),
    ];

    await tester.pumpWidget(
      wrap(
        const _CustomerHarness(initialValue: 'BAJAJ'),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider
              .overrideWith((ref) => Stream.value(customers)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('bajaj'), findsOneWidget);
    expect(find.text('Not in fixed customer list.'), findsNothing);
  });

  testWidgets('preserves unsaved legacy customer and saves it on one tap',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    final controller = StreamController<List<CustomerBillingModel>>();
    addTearDown(controller.close);
    controller.add(const []);

    when(() => mockBilling.saveCustomer(any())).thenAnswer((_) async {
      controller.add(const [
        CustomerBillingModel(id: 'new-1', customerName: 'TOOL TECH'),
      ]);
    });

    await tester.pumpWidget(
      wrap(
        const _CustomerHarness(initialValue: 'TOOL TECH'),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith((ref) => controller.stream),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TOOL TECH (existing)'), findsOneWidget);
    expect(find.text('Not in fixed customer list.'), findsOneWidget);

    await tester.tap(find.text('Save "TOOL TECH"'));
    await tester.pumpAndSettle();

    final captured = verify(() => mockBilling.saveCustomer(captureAny()))
        .captured
        .single as CustomerBillingModel;
    expect(captured.customerName, 'TOOL TECH');
    expect(find.text('Not in fixed customer list.'), findsNothing);
    expect(find.text('TOOL TECH'), findsOneWidget);
  });

  testWidgets('adds new fixed customer, blocks duplicates, and selects it',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    final changes = <String>[];
    final controller = StreamController<List<CustomerBillingModel>>();
    addTearDown(controller.close);
    controller.add(const [
      CustomerBillingModel(id: '1', customerName: 'AeroTech Systems'),
    ]);

    when(() => mockBilling.saveCustomer(any())).thenAnswer((_) async {});

    await tester.pumpWidget(
      wrap(
        _CustomerHarness(onChanged: changes.add),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith((ref) => controller.stream),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add fixed customer'));
    await tester.pumpAndSettle();
    expect(find.text('Add Fixed Customer'), findsOneWidget);

    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();
    expect(find.text('Customer name is required'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Customer Name *'),
      '  aerotech systems ',
    );
    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Customer already exists. Select it from the list.'),
      findsOneWidget,
    );
    verifyNever(() => mockBilling.saveCustomer(any()));

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Customer Name *'),
      '  Bharat Forge  ',
    );
    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();

    final captured = verify(() => mockBilling.saveCustomer(captureAny()))
        .captured
        .single as CustomerBillingModel;
    expect(captured.customerName, 'Bharat Forge');
    expect(changes.last, 'Bharat Forge');
    expect(find.text('Bharat Forge'), findsOneWidget);
    expect(find.text('Not in fixed customer list.'), findsNothing);
  });

  testWidgets('closing picker dialog keeps prior selection', (tester) async {
    final mockBilling = _MockBillingRepository();
    await tester.pumpWidget(
      wrap(
        const _CustomerHarness(initialValue: 'Tool Tech'),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith(
            (ref) => Stream.value(const [
              CustomerBillingModel(id: '1', customerName: 'Tool Tech'),
            ]),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tool Tech'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Tool Tech'), findsOneWidget);
  });

  testWidgets('shows retry control when saved customers fail to load',
      (tester) async {
    final mockBilling = _MockBillingRepository();
    await tester.pumpWidget(
      wrap(
        const _CustomerHarness(),
        [
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith(
            (ref) => Stream.error(Exception('network')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load saved customers.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Add Product Master dialog searches, adds customer, and saves on 320px width',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockBilling = _MockBillingRepository();
    final mockProducts = _MockProductRepository();
    final now = DateTime(2026, 12, 30);
    final adminUser = AppUserModel(
      uid: 'admin-1',
      email: 'admin@unity.test',
      fullName: 'Admin',
      role: UserRole.admin,
      organizationId: 'org_unity_001',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const ProductListScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    when(() => mockBilling.saveCustomer(any())).thenAnswer((_) async {});
    when(() => mockProducts.createProduct(any(), any()))
        .thenAnswer((_) async {});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(
            () => _FakeAuthNotifier(AuthState.authenticated(adminUser)),
          ),
          billingRepositoryProvider.overrideWithValue(mockBilling),
          billingCustomersStreamProvider.overrideWith(
            (ref) => Stream.value(const <CustomerBillingModel>[
              CustomerBillingModel(id: '1', customerName: 'BAJAJ'),
              CustomerBillingModel(id: '2', customerName: 'KESHARDEEP'),
            ]),
          ),
          productRepositoryProvider.overrideWithValue(mockProducts),
          productsStreamProvider.overrideWith(
            (ref) => Stream.value(const <ProductModel>[]),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Part'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Part Code / SKU *'),
      'UT-4001',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Product / Part Name *'),
      'TRIM DIE',
    );

    await tester.ensureVisible(find.text('Select or search customer'));
    await tester.tap(find.text('Select or search customer'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search customer name...'),
      'TOOL TECH',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add "TOOL TECH" as fixed customer'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Create Product'));
    await tester.tap(find.text('Create Product'));
    await tester.pumpAndSettle();

    final savedProduct =
        verify(() => mockProducts.createProduct('org_unity_001', captureAny()))
            .captured
            .single as ProductModel;
    expect(savedProduct.partCode, 'UT-4001');
    expect(savedProduct.customerReference, 'TOOL TECH');
    expect(tester.takeException(), isNull);
  });
}
