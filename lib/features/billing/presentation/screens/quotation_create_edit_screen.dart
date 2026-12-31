import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import '../../data/models/company_billing_config_model.dart';
import '../../data/models/customer_billing_model.dart';
import '../../data/models/invoice_item_model.dart';
import '../../data/models/quotation_model.dart';
import '../../data/services/indian_currency_formatter.dart';
import '../../data/services/invoice_number_service.dart';
import '../providers/billing_providers.dart';

class QuotationCreateEditScreen extends ConsumerStatefulWidget {
  final String? quotationId;

  const QuotationCreateEditScreen({super.key, this.quotationId});

  @override
  ConsumerState<QuotationCreateEditScreen> createState() =>
      _QuotationCreateEditScreenState();
}

class _QuotationCreateEditScreenState
    extends ConsumerState<QuotationCreateEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _dateFmt = DateFormat('dd-MMM-yyyy');

  bool _isLoading = false;
  bool _isSaving = false;
  String? _prospectiveNumber;
  QuotationModel? _existing;

  DateTime _quotationDate = DateTime.now();
  DateTime? _validUntil = DateTime.now().add(const Duration(days: 15));
  final _refCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  final _deliveryCtrl = TextEditingController(text: '2-4 Weeks from PO');
  final _paymentTermsCtrl = TextEditingController(text: '50% Advance, 50% Against Delivery');
  final _termsCtrl = TextEditingController();
  final _otherChargesCtrl = TextEditingController(text: '0.00');

  CustomerBillingModel? _selectedCustomer;
  final _custNameCtrl = TextEditingController();
  final _custAddressCtrl = TextEditingController();
  final _custGstinCtrl = TextEditingController();
  final _custStateCtrl = TextEditingController(text: 'Maharashtra');
  final _custStateCodeCtrl = TextEditingController(text: '27');
  final _custEmailCtrl = TextEditingController();
  final _custPhoneCtrl = TextEditingController();
  bool _saveCustomer = true;

  final List<_EditableQuoteItem> _items = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    _subjectCtrl.dispose();
    _deliveryCtrl.dispose();
    _paymentTermsCtrl.dispose();
    _termsCtrl.dispose();
    _otherChargesCtrl.dispose();
    _custNameCtrl.dispose();
    _custAddressCtrl.dispose();
    _custGstinCtrl.dispose();
    _custStateCtrl.dispose();
    _custStateCodeCtrl.dispose();
    _custEmailCtrl.dispose();
    _custPhoneCtrl.dispose();
    for (final it in _items) {
      it.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    setState(() => _isLoading = true);
    if (widget.quotationId != null) {
      _existing = await ref.read(billingRepositoryProvider).getQuotation(widget.quotationId!);
      if (_existing != null) {
        final q = _existing!;
        _quotationDate = q.quotationDate;
        _validUntil = q.validUntil;
        _refCtrl.text = q.referenceNo;
        _subjectCtrl.text = q.subject;
        _deliveryCtrl.text = q.deliverySchedule;
        _paymentTermsCtrl.text = q.paymentTerms;
        _termsCtrl.text = q.termsAndConditions;
        _otherChargesCtrl.text = q.otherCharges.toStringAsFixed(2);
        _custNameCtrl.text = q.customerDetails.customerName;
        _custAddressCtrl.text = q.customerDetails.billingAddress;
        _custGstinCtrl.text = q.customerDetails.gstin;
        _custStateCtrl.text = q.customerDetails.stateName;
        _custStateCodeCtrl.text = q.customerDetails.stateCode;
        _custEmailCtrl.text = q.customerDetails.email;
        _custPhoneCtrl.text = q.customerDetails.phone;
        for (final it in q.items) {
          _items.add(_EditableQuoteItem(
            productId: it.productId,
            productCode: it.productCode,
            description: it.description,
            hsnSac: it.hsnSac,
            quantity: it.quantity,
            unit: it.unit,
            rate: it.rate,
            discountPercent: it.discountPercentage,
            gstRate: it.gstRate,
          ));
        }
      }
    } else {
      _addItem();
      final orgId = ref.read(authStateProvider).user?.organizationId;
      if (orgId != null && orgId.isNotEmpty) {
        _prospectiveNumber = await InvoiceNumberService(orgId: orgId).peekNextInvoiceNumber(
          prefix: 'QT',
          counterDocPrefix: 'QT_FY',
          date: _quotationDate,
        );
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  void _addItem() {
    setState(() {
      _items.add(_EditableQuoteItem(
        description: '',
        hsnSac: '8466',
        quantity: 1,
        unit: 'NOS',
        rate: 0,
        discountPercent: 0,
        gstRate: 18,
      ));
    });
  }

  Future<void> _save({required bool issue}) async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one line item.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(billingRepositoryProvider);
      final user = ref.read(authStateProvider).user;
      final company = ref.read(companyBillingConfigProvider).value ??
          CompanyBillingConfigModel.defaultConfig();

      final customer = CustomerBillingModel(
        id: _selectedCustomer?.id ?? _existing?.customerId ?? '',
        customerName: _custNameCtrl.text.trim(),
        billingAddress: _custAddressCtrl.text.trim(),
        gstin: _custGstinCtrl.text.trim().toUpperCase(),
        stateName: _custStateCtrl.text.trim(),
        stateCode: _custStateCodeCtrl.text.trim(),
        placeOfSupply: _custStateCtrl.text.trim(),
        email: _custEmailCtrl.text.trim(),
        phone: _custPhoneCtrl.text.trim(),
      );

      if (_saveCustomer && customer.customerName.isNotEmpty) {
        await repo.saveCustomer(customer);
      }

      final isInterState = customer.stateCode.trim() != company.stateCode.trim();
      final calculatedItems = <InvoiceItemModel>[];
      double totalQty = 0;
      double taxable = 0;
      double cgst = 0;
      double sgst = 0;
      double igst = 0;

      for (int i = 0; i < _items.length; i++) {
        final raw = _items[i];
        final calc = InvoiceItemModel.calculate(
          slNo: i + 1,
          productId: raw.productId,
          productCode: raw.productCode,
          description: raw.descriptionCtrl.text.trim(),
          hsnSac: raw.hsnCtrl.text.trim(),
          quantity: double.tryParse(raw.qtyCtrl.text.trim()) ?? 1,
          unit: raw.unitCtrl.text.trim().isEmpty ? 'NOS' : raw.unitCtrl.text.trim(),
          rate: double.tryParse(raw.rateCtrl.text.trim()) ?? 0,
          discountPercentage: double.tryParse(raw.discCtrl.text.trim()) ?? 0,
          gstRate: raw.gstRate,
          isInterState: isInterState,
        );
        calculatedItems.add(calc);
        totalQty += calc.quantity;
        taxable += calc.taxableAmount;
        cgst += calc.cgstAmount;
        sgst += calc.sgstAmount;
        igst += calc.igstAmount;
      }

      final totalTax = cgst + sgst + igst;
      final otherCharges = double.tryParse(_otherChargesCtrl.text.trim()) ?? 0.0;
      final rawTotal = taxable + totalTax + otherCharges;
      final grandTotal = rawTotal.roundToDouble();
      final roundOff = grandTotal - rawTotal;

      final model = QuotationModel(
        id: _existing?.id ?? '',
        quotationNumber: _existing?.quotationNumber ?? (issue ? '' : 'DRAFT'),
        financialYear: InvoiceNumberService.getFinancialYear(_quotationDate),
        status: issue ? (_existing?.isApproved == true ? 'APPROVED' : 'SENT') : 'DRAFT',
        quotationDate: _quotationDate,
        validUntil: _validUntil,
        referenceNo: _refCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        deliverySchedule: _deliveryCtrl.text.trim(),
        paymentTerms: _paymentTermsCtrl.text.trim(),
        termsAndConditions: _termsCtrl.text.trim(),
        companyDetails: company,
        customerId: customer.id.isNotEmpty ? customer.id : null,
        customerDetails: customer,
        items: calculatedItems,
        totalQuantity: totalQty,
        taxableAmount: taxable,
        cgstAmount: cgst,
        sgstAmount: sgst,
        igstAmount: igst,
        totalTaxAmount: totalTax,
        otherCharges: otherCharges,
        roundOff: roundOff,
        grandTotal: grandTotal,
        amountInWords: IndianCurrencyFormatter.convertToWords(grandTotal),
        isInterState: isInterState,
        createdByUid: _existing?.createdByUid ?? (user?.uid ?? ''),
        createdByName: _existing?.createdByName ?? (user?.fullName ?? 'Admin'),
        createdAt: _existing?.createdAt,
      );

      final String savedId;
      final isEdit = _existing != null;
      if (isEdit) {
        await repo.updateQuotation(model);
        savedId = model.id;
      } else {
        savedId = await repo.createQuotation(
          model,
          userId: user?.uid ?? '',
          userName: user?.fullName ?? 'Admin',
        );
      }

      if (user != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: user.organizationId,
            actorUid: user.uid,
            actorName: user.fullName,
            action: isEdit ? 'QUOTATION_UPDATED' : 'QUOTATION_CREATED',
            entityType: 'QUOTATION',
            entityId: savedId,
            details: {
              'quotationNumber': model.quotationNumber,
              'customerName': model.customerDetails.customerName,
              'grandTotal': model.grandTotal,
            },
          );
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(issue ? 'Quotation saved and issued!' : 'Quotation draft saved.')),
        );
        context.goNamed(RouteNames.adminQuotationDetails, pathParameters: {'id': savedId});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save quotation: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final q = _existing;
    if (q == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Quotation?'),
        content: Text('Permanently delete quotation "${q.quotationNumber}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await ref.read(billingRepositoryProvider).deleteQuotation(q.id);
      final actor = ref.read(authStateProvider).user;
      if (actor != null) {
        try {
          await AuditLogService.log(
            firestore: ref.read(firestoreProvider),
            orgId: actor.organizationId,
            actorUid: actor.uid,
            actorName: actor.fullName,
            action: 'QUOTATION_DELETED',
            entityType: 'QUOTATION',
            entityId: q.id,
            details: {
              'quotationNumber': q.quotationNumber,
              'customerName': q.customerDetails.customerName,
            },
          );
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Quotation ${q.quotationNumber} deleted.')),
        );
        context.goNamed(RouteNames.adminQuotations);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete quotation: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(billingCustomersStreamProvider).value ?? [];
    final products = ref.watch(productsStreamProvider).value ?? [];
    final company = ref.watch(companyBillingConfigProvider).value ??
        CompanyBillingConfigModel.defaultConfig();
    final isInterState = _custStateCodeCtrl.text.trim() != company.stateCode.trim();

    double taxable = 0;
    double totalTax = 0;
    for (final it in _items) {
      final qty = double.tryParse(it.qtyCtrl.text.trim()) ?? 0;
      final rate = double.tryParse(it.rateCtrl.text.trim()) ?? 0;
      final disc = double.tryParse(it.discCtrl.text.trim()) ?? 0;
      final lineTaxable = (qty * rate) * (1 - disc / 100);
      taxable += lineTaxable;
      totalTax += lineTaxable * (it.gstRate / 100);
    }
    final other = double.tryParse(_otherChargesCtrl.text.trim()) ?? 0;
    final grandTotal = (taxable + totalTax + other).roundToDouble();

    final maxFieldW = max(120.0, MediaQuery.sizeOf(context).width - 72);
    double w(double desired) => min(desired, maxFieldW);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to Quotations',
          icon: const Icon(Icons.arrow_back),
          onPressed: _isSaving ? null : () => context.goNamed(RouteNames.adminQuotations),
        ),
        title: Text(_existing != null ? 'Edit Quotation ${_existing!.quotationNumber}' : 'New Quotation'),
        actions: [
          if (_existing != null && !_existing!.isConverted)
            IconButton(
              tooltip: 'Delete Quotation',
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: _isSaving ? null : _confirmDelete,
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  // Header Metadata Card
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: w(220),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Quotation Number',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              child: Text(
                                _existing?.quotationNumber ?? (_prospectiveNumber ?? 'AUTO'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(180),
                            child: InkWell(
                              onTap: () async {
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: _quotationDate,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime(2100),
                                );
                                if (d != null) setState(() => _quotationDate = d);
                              },
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Quotation Date',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                child: Text(_dateFmt.format(_quotationDate)),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(180),
                            child: InkWell(
                              onTap: () async {
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: _validUntil ?? _quotationDate.add(const Duration(days: 15)),
                                  firstDate: _quotationDate,
                                  lastDate: DateTime(2100),
                                );
                                if (d != null) setState(() => _validUntil = d);
                              },
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Valid Until',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                child: Text(_validUntil != null ? _dateFmt.format(_validUntil!) : 'Select'),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(220),
                            child: TextFormField(
                              controller: _refCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Enquiry / RFQ Ref',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(340),
                            child: TextFormField(
                              controller: _subjectCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Subject (e.g. Blanking Tool Die Quote)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(240),
                            child: TextFormField(
                              controller: _deliveryCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Delivery Schedule',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: w(280),
                            child: TextFormField(
                              controller: _paymentTermsCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Payment Terms',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Customer Card
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Customer Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          const SizedBox(height: 12),
                          if (customers.isNotEmpty) ...[
                            DropdownButtonFormField<CustomerBillingModel?>(
                              initialValue: _selectedCustomer,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Load Existing Customer (Optional)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                const DropdownMenuItem<CustomerBillingModel?>(value: null, child: Text('Enter manually / New Customer')),
                                ...customers.map((c) => DropdownMenuItem(value: c, child: Text('${c.customerName} (${c.gstin})'))),
                              ],
                              onChanged: (c) {
                                setState(() {
                                  _selectedCustomer = c;
                                  if (c != null) {
                                    _custNameCtrl.text = c.customerName;
                                    _custAddressCtrl.text = c.billingAddress;
                                    _custGstinCtrl.text = c.gstin;
                                    _custStateCtrl.text = c.stateName;
                                    _custStateCodeCtrl.text = c.stateCode;
                                    _custEmailCtrl.text = c.email;
                                    _custPhoneCtrl.text = c.phone;
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: 12),
                          ],
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: w(300),
                                child: TextFormField(
                                  controller: _custNameCtrl,
                                  decoration: const InputDecoration(labelText: 'Customer / Company Name *', border: OutlineInputBorder(), isDense: true),
                                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                                ),
                              ),
                              SizedBox(
                                width: w(220),
                                child: TextFormField(
                                  controller: _custGstinCtrl,
                                  decoration: const InputDecoration(labelText: 'GSTIN (Optional)', border: OutlineInputBorder(), isDense: true),
                                ),
                              ),
                              SizedBox(
                                width: w(180),
                                child: TextFormField(
                                  controller: _custStateCtrl,
                                  decoration: const InputDecoration(labelText: 'State', border: OutlineInputBorder(), isDense: true),
                                ),
                              ),
                              SizedBox(
                                width: w(110),
                                child: TextFormField(
                                  controller: _custStateCodeCtrl,
                                  decoration: const InputDecoration(labelText: 'State Code', border: OutlineInputBorder(), isDense: true),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              SizedBox(
                                width: w(200),
                                child: TextFormField(
                                  controller: _custPhoneCtrl,
                                  decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder(), isDense: true),
                                ),
                              ),
                              SizedBox(
                                width: w(240),
                                child: TextFormField(
                                  controller: _custEmailCtrl,
                                  decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder(), isDense: true),
                                ),
                              ),
                              SizedBox(
                                width: w(460),
                                child: TextFormField(
                                  controller: _custAddressCtrl,
                                  decoration: const InputDecoration(labelText: 'Billing Address', border: OutlineInputBorder(), isDense: true),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            value: _saveCustomer,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Save customer to billing directory', style: TextStyle(fontSize: 13)),
                            onChanged: (v) => setState(() => _saveCustomer = v ?? true),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Line Items Card
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text('Quoted Items / Tooling Scope', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: _addItem,
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add Item'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ..._items.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final it = entry.value;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Text('#${idx + 1}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                      const SizedBox(width: 12),
                                      if (products.isNotEmpty)
                                        Expanded(
                                          child: DropdownButtonFormField<String?>(
                                            initialValue: it.productId,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                              labelText: 'Select Product (Optional)',
                                              border: OutlineInputBorder(),
                                              isDense: true,
                                            ),
                                            items: [
                                              const DropdownMenuItem<String?>(value: null, child: Text('Custom Description')),
                                              ...products.map((p) => DropdownMenuItem(value: p.id, child: Text('${p.partCode} - ${p.name}'))),
                                            ],
                                            onChanged: (pid) {
                                              setState(() {
                                                it.productId = pid;
                                                if (pid != null) {
                                                  final p = products.firstWhere((e) => e.id == pid);
                                                  it.productCode = p.partCode;
                                                  it.descriptionCtrl.text = '${p.partCode} - ${p.name}';
                                                  it.unitCtrl.text = p.unit.isNotEmpty ? p.unit : 'NOS';
                                                }
                                              });
                                            },
                                          ),
                                        ),
                                      const Spacer(),
                                      if (_items.length > 1)
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                                          onPressed: () => setState(() {
                                            _items.removeAt(idx).dispose();
                                          }),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [
                                      SizedBox(
                                        width: max(120.0, w(300) - 24),
                                        child: TextFormField(
                                          controller: it.descriptionCtrl,
                                          decoration: const InputDecoration(labelText: 'Description *', border: OutlineInputBorder(), isDense: true),
                                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 110,
                                        child: TextFormField(
                                          controller: it.hsnCtrl,
                                          decoration: const InputDecoration(labelText: 'HSN/SAC', border: OutlineInputBorder(), isDense: true),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 90,
                                        child: TextFormField(
                                          controller: it.qtyCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(labelText: 'Qty', border: OutlineInputBorder(), isDense: true),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 85,
                                        child: TextFormField(
                                          controller: it.unitCtrl,
                                          decoration: const InputDecoration(labelText: 'Unit', border: OutlineInputBorder(), isDense: true),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 120,
                                        child: TextFormField(
                                          controller: it.rateCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(labelText: 'Rate (₹)', border: OutlineInputBorder(), isDense: true),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 90,
                                        child: TextFormField(
                                          controller: it.discCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(labelText: 'Disc %', border: OutlineInputBorder(), isDense: true),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                      SizedBox(
                                        width: w(118),
                                        child: DropdownButtonFormField<double>(
                                          initialValue: it.gstRate,
                                          isExpanded: true,
                                          decoration: const InputDecoration(labelText: 'GST %', border: OutlineInputBorder(), isDense: true),
                                          items: const [0.0, 5.0, 12.0, 18.0, 28.0]
                                              .map((r) => DropdownMenuItem(value: r, child: Text('${r.toInt()}%')))
                                              .toList(),
                                          onChanged: (v) => setState(() => it.gstRate = v ?? 18.0),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),
                          const Divider(),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Text(isInterState ? 'Tax Mode: IGST (Inter-State)' : 'Tax Mode: CGST + SGST (Intra-State)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('Taxable: ${IndianCurrencyFormatter.format(taxable)}'),
                                  Text('GST: ${IndianCurrencyFormatter.format(totalTax)}'),
                                  Text('Grand Total: ${IndianCurrencyFormatter.format(grandTotal)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Terms & Charges
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: w(180),
                            child: TextFormField(
                              controller: _otherChargesCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Other Charges (₹)', border: OutlineInputBorder(), isDense: true),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          SizedBox(
                            width: w(520),
                            child: TextFormField(
                              controller: _termsCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Terms & Conditions (Optional - defaults to Company Profile terms)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Submit Actions
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: _isSaving ? null : () => _save(issue: false),
                        child: const Text('Save Draft'),
                      ),
                      FilledButton.icon(
                        onPressed: _isSaving ? null : () => _save(issue: true),
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: Text(_isSaving ? 'Saving...' : 'Save & Issue Quotation'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
    );
  }
}

class _EditableQuoteItem {
  String? productId;
  String? productCode;
  final TextEditingController descriptionCtrl;
  final TextEditingController hsnCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController unitCtrl;
  final TextEditingController rateCtrl;
  final TextEditingController discCtrl;
  double gstRate;

  _EditableQuoteItem({
    this.productId,
    this.productCode,
    required String description,
    required String hsnSac,
    required double quantity,
    required String unit,
    required double rate,
    required double discountPercent,
    required this.gstRate,
  })  : descriptionCtrl = TextEditingController(text: description),
        hsnCtrl = TextEditingController(text: hsnSac),
        qtyCtrl = TextEditingController(text: quantity.toStringAsFixed(0)),
        unitCtrl = TextEditingController(text: unit),
        rateCtrl = TextEditingController(text: rate > 0 ? rate.toStringAsFixed(2) : ''),
        discCtrl = TextEditingController(text: discountPercent > 0 ? discountPercent.toStringAsFixed(1) : '');

  void dispose() {
    descriptionCtrl.dispose();
    hsnCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    rateCtrl.dispose();
    discCtrl.dispose();
  }
}
