import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/services/jobwork_po_excel_service.dart';
import 'package:unity/features/production/data/services/jobwork_po_pdf_service.dart';

void main() {
  group('Jobwork PO Tests', () {
    test('JobworkPoModel serializes and calculates totals properly', () {
      final items = [
        const JobworkPoItemModel(
          srNo: 1,
          description: 'Top Plate',
          thk: '36',
          width: '60',
          length: '120',
          grade: 'MS',
          nos: 4,
          milling: 21.6,
          grinding: 21.6,
          rate: 170.0,
          total: 680.0,
        ),
        const JobworkPoItemModel(
          srNo: 2,
          description: 'Die Insert',
          thk: '122',
          width: '78',
          length: '215',
          grade: 'D2IMP',
          nos: 1,
          milling: 67.08,
          grinding: 67.08,
          rate: 180.0,
          total: 180.0,
        ),
      ];

      final po = JobworkPoModel(
        id: 'po_test_01',
        poNumber: '345/2026-27',
        orderId: 'WO-861853',
        orderNumber: 'WO-861853',
        productName: 'AH141225',
        processId: 'proc_4',
        date: DateTime(2026, 10, 7),
        suppliersRef: 'UT-3077',
        paymentTerms: 'PAYMENT = 90 DAYS',
        vendorName: 'SANKET ENGINEERING',
        vendorAddress: 'Plot No B-15/2/41, Waluj MIDC, Aurangabad',
        vendorGstin: '27BAFPK2942H1ZQ',
        items: items,
        subTotal: 860.0,
        taxRate: 18.0,
        cgstAmount: 77.4,
        sgstAmount: 77.4,
        grandTotal: 1014.8,
      );

      expect(po.totalNos, 5);
      expect(po.subTotal, 860.0);
      expect(po.grandTotal, 1014.8);

      final map = po.toMap();
      expect(map['poNumber'], '345/2026-27');
      expect(map['vendorName'], 'SANKET ENGINEERING');
      expect(map['items'], isA<List>());
      expect((map['items'] as List).length, 2);

      final reconstructed = JobworkPoModel.fromMap(map, 'po_test_01');
      expect(reconstructed.id, 'po_test_01');
      expect(reconstructed.poNumber, '345/2026-27');
      expect(reconstructed.items.length, 2);
      expect(reconstructed.items[0].description, 'Top Plate');
      expect(reconstructed.items[1].grade, 'D2IMP');
      expect(reconstructed.totalNos, 5);
    });

    test('JobworkPoPdfService generates valid PDF bytes', () async {
      final po = JobworkPoModel(
        id: 'po_pdf_01',
        poNumber: '345/2026-27',
        orderId: 'WO-861853',
        orderNumber: 'WO-861853',
        productName: 'AH141225',
        processId: 'proc_4',
        date: DateTime(2026, 10, 7),
        suppliersRef: 'UT-3077',
        paymentTerms: 'PAYMENT = 90 DAYS',
        vendorName: 'SANKET ENGINEERING',
        vendorAddress: 'Plot No B-15/2/41, Waluj MIDC, Aurangabad',
        vendorGstin: '27BAFPK2942H1ZQ',
        items: const [
          JobworkPoItemModel(
            srNo: 1,
            description: 'Punch Plate',
            thk: '36',
            width: '60',
            length: '120',
            grade: 'MS',
            nos: 4,
            rate: 170.0,
            total: 680.0,
          ),
        ],
        subTotal: 680.0,
        taxRate: 18.0,
        cgstAmount: 61.2,
        sgstAmount: 61.2,
        grandTotal: 802.4,
      );

      final bytes = await JobworkPoPdfService.generatePdf(po);
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(100));
    });

    test('JobworkPoExcelService generates valid Excel .xlsx bytes', () {
      final po = JobworkPoModel(
        id: 'po_xlsx_01',
        poNumber: '345/2026-27',
        orderId: 'WO-861853',
        orderNumber: 'WO-861853',
        productName: 'AH141225',
        processId: 'proc_4',
        date: DateTime(2026, 10, 7),
        suppliersRef: 'UT-3077',
        paymentTerms: 'PAYMENT = 90 DAYS',
        vendorName: 'SANKET ENGINEERING',
        vendorAddress: 'Plot No B-15/2/41, Waluj MIDC, Aurangabad',
        vendorGstin: '27BAFPK2942H1ZQ',
        items: const [
          JobworkPoItemModel(
            srNo: 1,
            description: 'Punch Plate',
            thk: '36',
            width: '60',
            length: '120',
            grade: 'MS',
            nos: 4,
            rate: 170.0,
            total: 680.0,
          ),
        ],
        subTotal: 680.0,
        taxRate: 18.0,
        cgstAmount: 61.2,
        sgstAmount: 61.2,
        grandTotal: 802.4,
      );

      final bytes = JobworkPoExcelService.generateXlsx(po);
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(100));
    });

    test('W/C (Wire Cutting) Jobwork PO generates PDF and Excel like M/G', () async {
      final wcPo = JobworkPoModel(
        id: 'po_wc_01',
        poNumber: '401/2026-27',
        orderId: 'WO-861139',
        orderNumber: 'WO-861139',
        productName: 'BRACKET1',
        processId: 'cut_11',
        poType: 'W_C',
        date: DateTime(2026, 12, 15),
        vendorName: 'PRECISION WIRE CUTTERS',
        items: const [
          JobworkPoItemModel(
            srNo: 1,
            description: 'DIE INS 1',
            thk: '32',
            width: '50',
            length: '240',
            grade: 'D2-IND',
            nos: 2,
            rate: 250.0,
            total: 500.0,
          ),
        ],
        subTotal: 500.0,
        taxRate: 18.0,
        cgstAmount: 45.0,
        sgstAmount: 45.0,
        grandTotal: 590.0,
      );

      expect(wcPo.isWireCut, isTrue);
      expect(wcPo.isVmc, isFalse);

      final pdfBytes = await JobworkPoPdfService.generatePdf(wcPo);
      expect(pdfBytes, isNotEmpty);

      final xlsxBytes = JobworkPoExcelService.generateXlsx(wcPo);
      final archive = ZipDecoder().decodeBytes(xlsxBytes);
      final ssXml = utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content as List<int>);
      expect(ssXml, contains('W/C  JOBWORK PO'));
      expect(ssXml, contains('DIE INS 1'));
    });

    test('Material PO computes WEIGHT(kg) and total from weight * nos * rate', () async {
      const topPlate = JobworkPoItemModel(
        srNo: 1,
        description: 'TOP PLATE',
        thk: '50',
        width: '375',
        length: '500',
        grade: 'MS',
        nos: 2,
        rate: 170.0,
        total: 0.0,
      );

      expect(topPlate.weightKg, closeTo(50 * 375 * 500 / 127000.0, 0.0001));
      expect(topPlate.materialTotal, closeTo(topPlate.weightKg * 2 * 170.0, 0.01));

      final matPo = JobworkPoModel(
        id: 'po_mat_01',
        poNumber: '501/2026-27',
        orderId: 'WO-3189',
        orderNumber: '3189',
        productName: 'BLANKING TOOL',
        processId: 'proc_2',
        poType: 'MAT',
        date: DateTime(2026, 12, 30),
        vendorName: 'SANKET ENGINEERING',
        items: [topPlate.copyWith(total: topPlate.materialTotal)],
        subTotal: topPlate.materialTotal,
        taxRate: 18.0,
        cgstAmount: topPlate.materialTotal * 0.09,
        sgstAmount: topPlate.materialTotal * 0.09,
        grandTotal: topPlate.materialTotal * 1.18,
      );

      final pdfBytes = await JobworkPoPdfService.generatePdf(matPo);
      expect(pdfBytes, isNotEmpty);

      final xlsxBytes = JobworkPoExcelService.generateXlsx(matPo);
      final archive = ZipDecoder().decodeBytes(xlsxBytes);
      final ssXml = utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content as List<int>);
      expect(ssXml, contains('WEIGHT(kg)'));
      expect(ssXml, contains('Rate(Rs/kg)'));
    });

    test('nextPoNumber starts from 1 and increments per poType and year', () {
      JobworkPoModel po(String num, String type) => JobworkPoModel(
            id: num,
            poNumber: num,
            orderId: 'WO-1',
            orderNumber: '3190',
            productName: 'PIERCING TOOL',
            processId: 'proc_4',
            poType: type,
            date: DateTime(2027, 1, 2),
            vendorName: 'SANKET ENGINEERING',
            items: const [],
            subTotal: 0,
            cgstAmount: 0,
            sgstAmount: 0,
            grandTotal: 0,
          );

      final date = DateTime(2027, 1, 2);
      expect(
        JobworkPoModel.nextPoNumber(existing: const [], poType: 'M_G', date: date),
        '1/2027-28',
      );
      expect(
        JobworkPoModel.nextPoNumber(
          existing: [po('1/2027-28', 'M_G'), po('2/2027-28', 'M_G'), po('9/2027-28', 'VMC')],
          poType: 'M_G',
          date: date,
        ),
        '3/2027-28',
      );
      expect(
        JobworkPoModel.nextPoNumber(
          existing: [po('5/2026-27', 'M_G'), po('abc/2027-28', 'M_G')],
          poType: 'M_G',
          date: date,
        ),
        '1/2027-28',
      );
    });
  });
}
