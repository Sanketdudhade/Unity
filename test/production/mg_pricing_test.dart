import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/services/jobwork_po_excel_service.dart';
import 'package:unity/features/production/data/services/jobwork_po_pdf_service.dart';
import 'package:unity/features/production/data/services/mg_pricing.dart';

void main() {
  final pricing = MgPricing(MgRate.defaults);
  // PO 345/2026-27, dimensions in mm and actual extended amounts.
  const rows = [
    (36, 60, 120, 'MS', 4, 172.80),
    (65, 60, 120, 'MS', 4, 172.80),
    (45, 72, 10, 'MS', 1, 4.32),
    (16, 200, 540, 'MS', 1, 648.00),
    (122, 78, 215, 'D2IMP', 1, 134.16),
    (122, 84, 215, 'D2IMP', 3, 433.44),
    (65, 155, 200, 'D2IMP', 1, 248.00),
    (65, 155, 230, 'D2IMP', 1, 285.20),
    (98, 200, 50, 'D2IMP', 2, 160.00),
    (98, 200, 240, 'D2IMP', 2, 768.00),
  ];
  final items = [
    for (final (index, row) in rows.indexed)
      pricing.calculate(
        JobworkPoItemModel(
          srNo: index + 1,
          description: 'Plate & base',
          thk: row.$1.toString(),
          width: row.$2.toString(),
          length: row.$3.toString(),
          grade: row.$4,
          nos: row.$5,
          total: 0,
        ),
      ),
  ];
  final totals = MgTotals(items);
  final po = JobworkPoModel(
    id: 'po1',
    poNumber: '345/2026-27',
    orderId: '1',
    orderNumber: 'UT-3077',
    productName: 'Plate',
    processId: 'mg',
    date: DateTime(2026, 10, 7),
    vendorName: 'Vendor A',
    vendorId: 'v1',
    mgRates: MgRate.defaults,
    items: items,
    subTotal: totals.subtotal,
    cgstAmount: totals.cgst,
    sgstAmount: totals.sgst,
    grandTotal: totals.total,
  );

  test('reference M/G order, with separate tax rounding', () {
    expect(items.map((i) => i.total), rows.map((r) => r.$6));
    expect(items[5].milling, closeTo(72.24, 1e-8));
    expect(items[5].rate, closeTo(144.48, 1e-8));
    expect(po.totalNos, 20);
    expect(totals.subtotal, 3026.72);
    expect(totals.cgst, 272.40);
    expect(totals.sgst, 272.40);
    expect(totals.total, 3571.52);
    expect(MgPricing.money(1.005), 1.01);
  });

  test('manual rate survives recalculation, invalid edits and storage until restored', () {
    final manual = pricing.calculate(items.first.copyWith(rate: 100.25, rateOverridden: true));
    expect(manual.total, 401);
    expect(manual.milling, closeTo(21.6, 1e-8));
    expect(manual.grinding, closeTo(21.6, 1e-8));
    final stored = JobworkPoItemModel.fromMap(manual.toMap());
    expect(stored.rateOverridden, isTrue);
    expect(JobworkPoItemModel.fromMap(items.first.toMap()).rateOverridden, isFalse);
    final incomplete = pricing.calculate(stored.copyWith(width: ''));
    expect(incomplete.total, 401);
    expect(incomplete.rate, 100.25);
    expect(pricing.error(incomplete), isNull);
    final valid = pricing.calculate(incomplete.copyWith(width: '80', nos: 2, grade: 'D2IMP'));
    expect(valid.total, 200.50);
    expect(pricing.calculate(valid.copyWith(rateOverridden: false)).total, 153.60);
    for (final rate in [0.0, -1.0, 0.125, double.nan, double.infinity]) {
      final invalid = manual.copyWith(rate: rate);
      expect(pricing.error(invalid), isNotNull);
      expect(pricing.calculate(invalid).total, 0);
    }
  });

  test('XLSX preserves a manual price only on the edited row and calculates the remaining rates', () {
    final lines = [...items];
    lines[0] = pricing.calculate(lines.first.copyWith(rate: 100.25, rateOverridden: true));
    final amounts = MgTotals(lines);
    final saved = JobworkPoModel.fromMap(
      po
          .copyWith(
            items: lines,
            subTotal: amounts.subtotal,
            cgstAmount: amounts.cgst,
            sgstAmount: amounts.sgst,
            grandTotal: amounts.total,
          )
          .toMap(),
    );
    final archive = ZipDecoder().decodeBytes(JobworkPoExcelService.generateXlsx(saved));
    final sheet = XmlDocument.parse(utf8.decode(archive.findFile('xl/worksheets/sheet1.xml')!.content));
    final cells = {for (final cell in sheet.findAllElements('c')) cell.getAttribute('r'): cell};
    expect(cells['K14']!.getElement('f'), isNull);
    expect(cells['K14']!.getElement('v')!.innerText, '100.25');
    expect(cells['L14']!.getElement('f')!.innerText, contains('ROUND(K14*H14,2)'));
    expect(cells['L14']!.getElement('v')!.innerText, '401.0');
    expect(cells['K15']!.getElement('f')!.innerText, 'I15+J15');
    expect(cells['L25']!.getElement('v')!.innerText, '3254.92');
  });

  test('grade, dimensions and quantity are mandatory, and invalid edits clear prices', () {
    final item = items.first;
    for (final input in [
      item.copyWith(grade: ''),
      item.copyWith(width: 'NaN'),
      item.copyWith(length: 'Infinity'),
      item.copyWith(width: '0'),
      item.copyWith(length: '-12'),
      item.copyWith(nos: 0),
    ]) {
      expect(pricing.error(input), isNotNull);
      expect(pricing.calculate(input).total, 0);
    }
    expect(pricing.calculate(item.copyWith(grade: 'D2', nos: 1)).total, 57.60);
    expect(pricing.calculate(item.copyWith(grade: ' d2 imp ', nos: 1)).total, 57.60);
    expect(pricing.calculate(item.copyWith(width: '10.5', length: '10', nos: 3)).total, 1.89);
    expect(pricing.calculate(item.copyWith(thk: '1000')).total, item.total);
  });

  test('saved vendor rates, process default and PO price snapshot round-trip', () {
    const vendor = JobworkVendor(
      id: 'v1',
      name: '  Vendor A ',
      phone: '12345',
      email: 'x@example.org',
      address: 'Shop A',
      gstin: 'ab12',
      paymentTerms: '30 days',
      rates: [MgRate('MS', .001, .002)],
    );
    final saved = JobworkVendor.fromMap('v1', vendor.toMap());
    expect(saved.name, 'Vendor A');
    expect(saved.gstin, 'AB12');
    expect(saved.paymentTerms, '30 days');
    final directory = VendorDirectory([saved], {'M_G': 'v1'});
    expect(directory.preferred('M_G'), saved);
    expect(directory.preferred('W_C'), isNull);
    expect(MgPricing(saved.rates).calculate(items.first).total, 86.40);
    final stored = JobworkPoModel.fromMap(po.copyWith(id: 'new').toMap());
    expect(stored.vendorId, 'v1');
    expect(MgPricing(stored.mgRates).calculate(stored.items.first).total, 172.80);
    expect(JobworkPoModel.fromMap(po.toMap()..remove('mgRates')).usesAreaPricing, isFalse);
  });

  test('company address is snapshotted and used in every exported layout', () {
    const address = 'Unit 8 & 9, West Wing\nSecond floor\nWaluj, 431136\nIndia';
    for (final type in ['M_G', 'VMC', 'W_C']) {
      final sample = po.copyWith(companyAddress: address, poType: type);
      final saved = JobworkPoModel.fromMap(sample.toMap());
      expect(saved.companyAddress, address);
      final archive = ZipDecoder().decodeBytes(JobworkPoExcelService.generateXlsx(saved));
      XmlDocument file(String path) => XmlDocument.parse(utf8.decode(archive.findFile(path)!.content));
      final sheet = file('xl/worksheets/sheet1.xml');
      final strings = file('xl/sharedStrings.xml').findAllElements('si').toList();
      final cell = sheet
          .findAllElements('c')
          .singleWhere((c) => c.getAttribute('r') == (saved.isVmc ? 'B7' : 'B5'));
      expect(strings[int.parse(cell.getElement('v')!.innerText)].innerText, address);
      expect(
        sheet.findAllElements('mergeCell').single.getAttribute('ref'),
        saved.isVmc ? 'B7:C9' : 'B5:D7',
      );
      final styles = file('xl/styles.xml').findAllElements('cellXfs').single.findElements('xf');
      final style = styles.elementAt(int.parse(cell.getAttribute('s')!));
      expect(style.getElement('alignment')!.getAttribute('wrapText'), '1');
      expect(strings.map((e) => e.innerText), isNot(contains('E-70/14')));
      expect(strings.map((e) => e.innerText), isNot(contains('B-15/2/61')));
    }
  });

  test('M/G XLSX uses numeric dimensions, editable grade rates, formulas and matching caches', () async {
    for (final sample in [po, po.copyWith(vendorAddress: 'Factory', vendorGstin: 'AA123')]) {
      final archive = ZipDecoder().decodeBytes(JobworkPoExcelService.generateXlsx(sample));
      final files = {for (final f in archive.files) f.name: XmlDocument.parse(utf8.decode(f.content))};
      final sheet = files['xl/worksheets/sheet1.xml']!;
      final first = sample.vendorAddress.isEmpty ? 14 : 16;
      final sub = first + items.length + 1;
      final cells = {for (final c in sheet.findAllElements('c')) c.getAttribute('r'): c};
      String formula(String ref) => cells[ref]!.getElement('f')!.innerText;
      double value(String ref) => double.parse(cells[ref]!.getElement('v')!.innerText);
      expect(value('E$first'), 60);
      expect(formula('I$first'), contains(r'Rates!$B$2:$B$2'));
      expect(formula('J$first'), contains(r'Rates!$C$2:$C$2'));
      expect(formula('K$first'), 'I$first+J$first');
      expect(formula('L$first'), contains('ROUND(K$first*H$first,2)'));
      expect(formula('H$sub'), 'SUM(H$first:H${first + 9})');
      expect(formula('L$sub'), 'ROUND(SUM(L$first:L${first + 9}),2)');
      for (final (idx, row) in rows.indexed) {
        expect(value('L${first + idx}'), row.$6);
      }
      expect(value('L$sub'), 3026.72);
      expect(value('L${sub + 1}'), 272.40);
      expect(value('L${sub + 2}'), 272.40);
      expect(value('L${sub + 3}'), 3571.52);
      expect(formula('L${sub + 3}'), 'ROUND(SUM(L$sub:L${sub + 2}),2)');
      expect(formula('I$first'), contains('0.004'));
      expect(files['xl/sharedStrings.xml']!.innerText, contains('THICKNESS'));
    }
    expect(await JobworkPoPdfService.generatePdf(po), isNotEmpty);
  });

  test('legacy and other processes do not get repriced or receive area formulas', () {
    for (final sample in [
      po.copyWith(mgRates: const []),
      po.copyWith(poType: 'VMC'),
      po.copyWith(poType: 'W_C'),
    ]) {
      final archive = ZipDecoder().decodeBytes(JobworkPoExcelService.generateXlsx(sample));
      expect(archive.findFile('xl/worksheets/sheet2.xml'), isNull);
      expect(utf8.decode(archive.findFile('xl/worksheets/sheet1.xml')!.content), isNot(contains('<f>')));
    }
  });
}
