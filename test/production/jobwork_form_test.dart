import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/models/company_billing_config_model.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_po_dialog.dart';
import 'package:unity/features/production/presentation/widgets/jobwork_vendor_editor.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';

class _Admin extends AuthNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    AppUserModel(
      uid: 'test',
      fullName: 'Test',
      email: 'test@example.org',
      role: UserRole.admin,
      organizationId: 'org',
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  );
}

class _Repo extends Fake implements ProductionRepository {
  JobworkPoModel? saved;
  @override
  Future<void> updateJobworkPoAddress(String orgId, String poId, String address) async {
    expect(orgId, 'org');
    expect(poId, saved!.id);
    saved = saved!.copyWith(companyAddress: address);
  }

  @override
  Future<String> saveJobworkPo(String orgId, JobworkPoModel po) async {
    expect(orgId, 'org');
    saved = po;
    return po.id;
  }
}

void main() {
  testWidgets('default vendor fills new PO, updates on edit, blocks invalid lines and saves snapshot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const vendor = JobworkVendor(
      id: 'v1',
      name: 'Saved party',
      paymentTerms: '60 days',
      rates: MgRate.defaults,
    );
    final repo = _Repo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Admin.new),
          companyBillingConfigProvider.overrideWith(
            (ref) async => const CompanyBillingConfigModel(registeredAddress: 'Factory 14, Waluj'),
          ),
          productionRepositoryProvider.overrideWithValue(repo),
          productsStreamProvider.overrideWith((ref) => Stream.value([])),
          jobworkPosStreamProvider('order').overrideWith((ref) => Stream.value([?repo.saved])),
          jobworkVendorsProvider.overrideWith(
            (ref) => Stream.value(const VendorDirectory([vendor], {'M_G': 'v1'})),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: JobworkPoDialog(
              order: ProductionOrder(
                id: 'order',
                orderNumber: 'WO',
                productName: 'Plate',
                targetQuantity: 4,
                unit: 'NOS',
                status: 'scheduled',
                priority: 'normal',
              ),
              process: OrderProcessModel(
                id: 'mg',
                templateStepId: 'mg',
                name: 'M/G',
                sequence: 4,
                targetQty: 4,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label).first;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Create M/G PO');
    expect(find.text('60 days'), findsOneWidget);
    expect(find.text('Factory 14, Waluj'), findsOneWidget);
    final address = find.widgetWithText(TextFormField, 'Company address *');
    await tester.enterText(address, '   ');
    await tester.pumpAndSettle();
    expect(find.text('Enter the company address.'), findsOneWidget);
    await tester.enterText(address, '  Workshop A\nNorth Park  ');
    await tap('Add Custom Item');
    const save = 'Save & Issue M/G Jobwork PO';
    await tap(save);
    expect(repo.saved, isNull);
    final cells = find.descendant(of: find.byType(DataTable), matching: find.byType(TextFormField));
    Future<void> type(int index, String text) async {
      await tester.enterText(cells.at(index), text);
      await tester.pump();
    }

    await type(0, 'Spacer');
    await type(2, '60');
    await type(3, '120');
    await type(5, '4');
    expect(find.text('172.80'), findsOneWidget);
    await type(4, 'D2IMP');
    expect(find.text('230.40'), findsOneWidget);
    expect(find.text('57.60'), findsOneWidget);
    await type(6, '2145.25');
    expect(find.text('8581.00'), findsOneWidget);
    await type(5, '2');
    expect(find.text('4290.50'), findsOneWidget);
    await type(2, '80');
    expect(find.text('4290.50'), findsOneWidget);
    final restore = find.byTooltip('Restore calculated rate');
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(find.text('76.80'), findsOneWidget);
    expect(find.text('153.60'), findsOneWidget);
    expect(restore, findsNothing);
    await type(6, '9.999');
    await tap(save);
    expect(repo.saved, isNull);
    expect(find.textContaining('Enter a positive rate'), findsWidgets);
    await type(6, '');
    await tap(save);
    expect(repo.saved, isNull);
    await type(6, '2145.25');
    await type(5, '4');
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tap(save);
    expect(repo.saved?.vendorId, 'v1');
    expect(repo.saved?.items.single.description, 'Spacer');
    expect(repo.saved?.items.single.rateOverridden, isTrue);
    expect(repo.saved?.items.single.rate, 2145.25);
    expect(repo.saved?.subTotal, 8581);
    expect(repo.saved?.cgstAmount, 772.29);
    expect(repo.saved?.sgstAmount, 772.29);
    expect(repo.saved?.grandTotal, 10125.58);
    expect(repo.saved?.paymentTerms, '60 days');
    expect(repo.saved?.usesAreaPricing, isTrue);
    expect(repo.saved?.companyAddress, 'Workshop A\nNorth Park');
    final edit = find.byTooltip('Edit company address');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Workshop A\nNorth Park'), findsOneWidget);
    await tester.enterText(address, '    ');
    await tap('Save address');
    expect(repo.saved?.companyAddress, 'Workshop A\nNorth Park');
    await tester.enterText(address, 'Updated factory');
    await tap('Save address');
    expect(repo.saved?.companyAddress, 'Updated factory');
    expect(repo.saved?.subTotal, 8581);
    await tap('Create M/G PO');
    expect(find.text('Factory 14, Waluj'), findsOneWidget);
    expect(find.text('Updated factory'), findsNothing);
  });

  testWidgets('M/G PO table fits all columns including total and remove without clipping on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Admin.new),
          companyBillingConfigProvider.overrideWith(
            (ref) async => const CompanyBillingConfigModel(registeredAddress: 'Factory 14, Waluj'),
          ),
          productionRepositoryProvider.overrideWithValue(_Repo()),
          productsStreamProvider.overrideWith((ref) => Stream.value([])),
          jobworkPosStreamProvider('order').overrideWith((ref) => Stream.value([])),
          jobworkVendorsProvider.overrideWith(
            (ref) => Stream.value(
              const VendorDirectory([JobworkVendor(id: 'v1', name: 'Vendor', rates: MgRate.defaults)], {'M_G': 'v1'}),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: JobworkPoDialog(
              order: ProductionOrder(
                id: 'order',
                orderNumber: 'WO',
                productName: 'Plate',
                targetQuantity: 4,
                unit: 'NOS',
                status: 'scheduled',
                priority: 'normal',
              ),
              process: OrderProcessModel(
                id: 'mg',
                templateStepId: 'mg',
                name: 'M/G',
                sequence: 4,
                targetQty: 4,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create M/G PO').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Custom Item'));
    await tester.pumpAndSettle();

    final tableFinder = find.byType(DataTable);
    final dialogRect = tester.getRect(find.byType(Dialog));
    final tableRect = tester.getRect(tableFinder);
    final totalHeaderRect = tester.getRect(find.text('TOTAL (Rs)'));
    final removeRect = tester.getRect(find.byTooltip('Remove item'));
    final horizontalScrollable = tester.state<ScrollableState>(
      find.ancestor(of: tableFinder, matching: find.byType(Scrollable)).first,
    );

    expect(horizontalScrollable.position.maxScrollExtent, 0.0);
    expect(tableRect.right, lessThanOrEqualTo(dialogRect.right));
    expect(totalHeaderRect.right, lessThanOrEqualTo(dialogRect.right - 20));
    expect(removeRect.right, lessThanOrEqualTo(dialogRect.right - 20));
  });

  testWidgets('vendor editor saves custom operation rates and contact details', (tester) async {
    JobworkVendor? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JobworkVendorEditor(
            vendor: const JobworkVendor(name: 'Saved party'),
            vendors: const [],
            save: (v) async {
              saved = v;
              return v;
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Phone'), '12345');
    await tester.enterText(find.widgetWithText(TextFormField, 'Milling').first, '0.005');
    await tester.tap(find.text('Save & use'));
    await tester.pumpAndSettle();
    expect(saved?.phone, '12345');
    expect(saved?.rates.first.milling, .005);
    expect(saved?.rates.first.grinding, .003);
  });
}
