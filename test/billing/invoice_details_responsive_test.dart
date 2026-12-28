import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/app/theme/app_theme.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/auth/data/models/app_user_model.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/models/company_billing_config_model.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/models/invoice_item_model.dart';
import 'package:unity/features/billing/data/models/invoice_model.dart';
import 'package:unity/features/billing/data/models/invoice_payment_model.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/billing/presentation/screens/invoice_details_screen.dart';

class _FakeAdminAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _FakeAdminAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

void main() {
  final adminUser = AppUserModel(
    uid: 'admin_test_uid',
    fullName: 'Sanket Dudhade',
    email: 'dudhadesanket378@gmail.com',
    role: UserRole.admin,
    organizationId: 'org_unity_001',
    isActive: true,
    createdAt: DateTime(2026, 12, 15),
    updatedAt: DateTime(2026, 12, 15),
  );

  final sampleInvoice = InvoiceModel(
    id: 'inv_draft_1',
    invoiceNumber: 'DRAFT',
    financialYear: '2026-27',
    invoiceStatus: InvoiceRecordStatus.draft,
    paymentStatus: 'PENDING',
    invoiceDate: DateTime(2026, 12, 15),
    deliveryNote: 'DN-2026-014',
    modeOfPayment: '50% Advance, 50% Against Delivery',
    buyerOrderNumber: 'PO-TM-8892',
    motorVehicleNumber: 'MH-20-AB-1234',
    destination: 'Pune MIDC',
    companySnapshot: CompanyBillingConfigModel.defaultConfig(),
    customerSnapshot: const CustomerBillingModel(
      id: 'cust_1',
      customerName: 'Tata Motors Limited',
      billingAddress: 'Plot 14, Bhosari Industrial Area, Pune 411026',
      gstin: '27AAACT2727Q1ZW',
      stateName: 'Maharashtra',
      stateCode: '27',
      placeOfSupply: 'Maharashtra',
    ),
    items: [
      InvoiceItemModel.calculate(
        description: 'Precision CNC Machined Flange Bushing 25mm SS316L',
        hsnSac: '84669390',
        quantity: 100,
        unit: 'PCS',
        rate: 450,
        discountPercent: 5,
        gstRate: 18,
        isIntraState: true,
      ),
    ],
    totalQuantity: 100,
    taxableAmount: 42750,
    cgstAmount: 3847.5,
    sgstAmount: 3847.5,
    igstAmount: 0,
    totalTax: 7695,
    grandTotal: 50445,
    totalPaid: 25000,
    outstandingAmount: 25445,
    amountInWords: 'INR Fifty Thousand Four Hundred Forty Five Only',
    taxAmountInWords: 'INR Seven Thousand Six Hundred Ninety Five Only',
  );

  final samplePayments = [
    InvoicePaymentModel(
      id: 'pay_1',
      invoiceId: 'inv_draft_1',
      amount: 25000,
      paymentDate: DateTime(2026, 12, 16),
      paymentMethod: 'NEFT / RTGS',
      transactionReference: 'UTR998877665544',
      notes: '50% advance received',
    ),
  ];

  const viewports = <String, Size>{
    'Small Mobile (320x568)': Size(320, 568),
    'Standard Mobile (360x800)': Size(360, 800),
    'Pixel Mobile (412x915)': Size(412, 915),
    'Tablet (768x1024)': Size(768, 1024),
    'Small Desktop (1024x768)': Size(1024, 768),
    'Desktop (1440x900)': Size(1440, 900),
  };

  group('InvoiceDetailsScreen Responsive & Zero-Overflow Tests', () {
    for (final entry in viewports.entries) {
      testWidgets('Zero layout overflow on ${entry.key} (1.0x and 1.3x text)', (tester) async {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final scale in [1.0, 1.3]) {
          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            errors.add(details);
            prevOnError?.call(details);
          };

          try {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  authStateProvider.overrideWith(
                    () => _FakeAdminAuthNotifier(AuthState.authenticated(adminUser)),
                  ),
                  invoicesStreamProvider.overrideWith((ref) => Stream.value([sampleInvoice])),
                  invoicePaymentsStreamProvider('inv_draft_1')
                      .overrideWith((ref) => Stream.value(samplePayments)),
                ],
                child: MediaQuery(
                  data: MediaQueryData(
                    size: entry.value,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: MaterialApp(
                    theme: AppTheme.lightTheme,
                    home: const InvoiceDetailsScreen(invoiceId: 'inv_draft_1'),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          } finally {
            FlutterError.onError = prevOnError;
          }

          expect(
            errors,
            isEmpty,
            reason: 'Overflow/layout error on ${entry.key} at scale $scale: ${errors.map((e) => e.exceptionAsString()).join('\n')}',
          );
          expect(tester.takeException(), isNull);
          expect(find.text('TAX INVOICE'), findsOneWidget);
          expect(find.text('50% Advance, 50% Against Delivery'), findsOneWidget);
          expect(find.text('Payment History & Transactions'), findsOneWidget);
        }
      });
    }
  });
}
