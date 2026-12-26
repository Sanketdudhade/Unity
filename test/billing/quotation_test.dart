import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/billing/data/models/company_billing_config_model.dart';
import 'package:unity/features/billing/data/models/customer_billing_model.dart';
import 'package:unity/features/billing/data/models/invoice_item_model.dart';
import 'package:unity/features/billing/data/models/quotation_model.dart';
import 'package:unity/features/billing/data/services/indian_currency_formatter.dart';
import 'package:unity/features/billing/data/services/quotation_pdf_service.dart';

void main() {
  group('QuotationModel & PDF Tests', () {
    test('QuotationModel serializes, deserializes, and tracks status/expiry', () {
      final quoteDate = DateTime(2026, 12, 10);
      final expiredDate = DateTime(2026, 12, 11);

      final item = InvoiceItemModel.calculate(
        slNo: 1,
        description: 'Blanking Tool Die',
        hsnSac: '8466',
        quantity: 2,
        unit: 'NOS',
        rate: 25000,
        gstRate: 18,
        isIntraState: true,
      );

      final q = QuotationModel(
        id: 'q_1',
        quotationNumber: 'QT/2026-27/0001',
        financialYear: '2026-27',
        status: 'SENT',
        quotationDate: quoteDate,
        validUntil: expiredDate,
        referenceNo: 'RFQ-889',
        subject: 'Quotation for Blanking Tool',
        deliverySchedule: '3 Weeks',
        paymentTerms: '50% Advance',
        companyDetails: CompanyBillingConfigModel.defaultConfig(),
        customerDetails: const CustomerBillingModel(
          id: 'cust_1',
          customerName: 'Badve Engineering',
          stateName: 'Maharashtra',
          stateCode: '27',
        ),
        items: [item],
        totalQuantity: 2,
        taxableAmount: item.taxableAmount,
        cgstAmount: item.cgstAmount,
        sgstAmount: item.sgstAmount,
        totalTaxAmount: item.totalTax,
        grandTotal: item.totalAmount,
        amountInWords: IndianCurrencyFormatter.convertToWords(item.totalAmount),
      );

      expect(q.isSent, isTrue);
      expect(q.isExpired, isTrue);

      final map = q.toMap();
      final parsed = QuotationModel.fromMap(map, 'q_1');
      expect(parsed.quotationNumber, equals('QT/2026-27/0001'));
      expect(parsed.customerDetails.customerName, equals('Badve Engineering'));
      expect(parsed.items.length, equals(1));
      expect(parsed.grandTotal, equals(59000.0));
      expect(parsed.subject, equals('Quotation for Blanking Tool'));
    });

    test('QuotationPdfService generates valid PDF bytes', () async {
      final item = InvoiceItemModel.calculate(
        slNo: 1,
        description: 'Progressive Die Set',
        hsnSac: '8466',
        quantity: 1,
        unit: 'SET',
        rate: 100000,
        gstRate: 18,
        isIntraState: true,
      );

      final q = QuotationModel(
        id: 'q_pdf_1',
        quotationNumber: 'QT/2026-27/0002',
        financialYear: '2026-27',
        status: 'SENT',
        quotationDate: DateTime(2026, 12, 15),
        validUntil: DateTime(2026, 12, 30),
        subject: 'Tooling Proposal',
        customerDetails: const CustomerBillingModel(
          id: 'c1',
          customerName: 'Acme Auto Components',
          billingAddress: 'MIDC Waluj, Aurangabad',
          stateName: 'Maharashtra',
          stateCode: '27',
        ),
        items: [item],
        taxableAmount: item.taxableAmount,
        cgstAmount: item.cgstAmount,
        sgstAmount: item.sgstAmount,
        totalTaxAmount: item.totalTax,
        grandTotal: item.totalAmount,
      );

      final pdfBytes = await QuotationPdfService().generatePdf(q);
      expect(pdfBytes.isNotEmpty, isTrue);
      expect(String.fromCharCodes(pdfBytes.take(5)), equals('%PDF-'));
    });
  });
}
