import 'package:file_picker/file_picker.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/presentation/providers/billing_providers.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/services/jobwork_po_excel_service.dart';
import 'package:unity/features/production/data/services/jobwork_po_pdf_service.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import '../../data/models/jobwork_vendor.dart';
import '../../data/services/mg_pricing.dart';
import 'jobwork_vendor_editor.dart';
import 'jobwork_address.dart';
import 'mg_rate_field.dart';

/// Modal dialog for creating, managing, and exporting Jobwork Purchase Orders
/// for Step 4 (M&G: Milling & Grinding) and Step 9 (VMC: Vertical Machining Centre).
class JobworkPoDialog extends ConsumerStatefulWidget {
  final ProductionOrder order;
  final OrderProcessModel process;

  const JobworkPoDialog({
    super.key,
    required this.order,
    required this.process,
  });

  static Future<void> show(
    BuildContext context, {
    required ProductionOrder order,
    required OrderProcessModel process,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => JobworkPoDialog(order: order, process: process),
    );
  }

  @override
  ConsumerState<JobworkPoDialog> createState() => _JobworkPoDialogState();
}

class _JobworkPoDialogState extends ConsumerState<JobworkPoDialog> {
  bool _isCreating = false;
  bool _isSaving = false;
  JobworkPoModel? _editingPo;

  bool get isVmc => widget.process.name.toUpperCase().contains('VMC');
  bool get isWireCut {
    final u = widget.process.name.toUpperCase();
    return u.contains('W/C') || u.contains('WIRE CUT');
  }
  bool get isMaterialOrder =>
      widget.process.sequence == 2 ||
      widget.process.name.toUpperCase().contains('MATERIAL ORDER');

  String get _poType =>
      isVmc ? 'VMC' : (isWireCut ? 'W_C' : (isMaterialOrder ? 'MAT' : 'M_G'));
  String get _stageShortLabel =>
      isVmc ? 'VMC' : (isWireCut ? 'W/C' : (isMaterialOrder ? 'Material' : 'M/G'));

  // Header controllers
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _addressForm = GlobalKey<FormState>();
  String _companyAddress = '';
  bool _profileUnavailable = false;
  final _poNumberCtrl = TextEditingController();
  final _suppliersRefCtrl = TextEditingController();
  final _otherRefCtrl = TextEditingController();
  final _paymentTermsCtrl = TextEditingController();
  final _deliveryNoteCtrl = TextEditingController();
  final _dispatchedThroughCtrl = TextEditingController();
  final _destinationCtrl = TextEditingController();
  final _cityPortLoadingCtrl = TextEditingController();
  final _cityPortDischargeCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now();

  // Vendor controllers
  final _vendorNameCtrl = TextEditingController();
  final _vendorAddressCtrl = TextEditingController();
  final _vendorGstinCtrl = TextEditingController();
  final _tableHorizontalCtrl = ScrollController();


  String _vendorId = '';
  List<MgRate> _rates = MgRate.defaults;
  int _rowGeneration = 0;
  bool get _isMg => _poType == 'M_G';
  bool get _area => _isMg && _rates.isNotEmpty;
  MgPricing get _pricing => MgPricing(_rates);

  void _useVendor(JobworkVendor vendor) {
    _vendorId = vendor.id;
    _vendorNameCtrl.text = vendor.name;
    _vendorGstinCtrl.text = vendor.gstin;
    _vendorAddressCtrl.text = vendor.address;
    _paymentTermsCtrl.text = vendor.paymentTerms;
    if (_area) {
      _rates = vendor.rates.isEmpty ? MgRate.defaults : vendor.rates;
      _recalcItems();
    }
  }

  Future<void> _editVendor(String orgId, VendorDirectory directory, JobworkVendor? current) async {
    final initial = current ?? JobworkVendor(
      name: _vendorId.isEmpty ? _vendorNameCtrl.text : '',
      gstin: _vendorId.isEmpty ? _vendorGstinCtrl.text : '',
      address: _vendorId.isEmpty ? _vendorAddressCtrl.text : '',
      paymentTerms: _paymentTermsCtrl.text, process: _poType,
    );
    final repository = ref.read(productionRepositoryProvider);
    final vendor = await showDialog<JobworkVendor>(
      context: context, barrierDismissible: false,
      builder: (_) => JobworkVendorEditor(vendor: initial, vendors: directory.vendors,
        save: (vendor) => repository.saveJobworkVendor(orgId, vendor)),
    );
    if (mounted && vendor != null) setState(() => _useVendor(vendor));
  }

  void _showNotice(String message, {bool isError = false}) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? Colors.red.shade700 : null,
        ),
      );
  }

  Future<void> _pinVendor(String orgId, String id) async {
    try {
      await ref.read(productionRepositoryProvider).setPreferredVendor(orgId, _poType, id);
    } catch (e) {
      if (mounted) _showNotice('Could not change default: $e', isError: true);
    }
  }

  Widget _vendorPicker(String orgId) {
    final data = ref.watch(jobworkVendorsProvider);
    if (data.hasError) {
      return TextButton.icon(
        icon: const Icon(Icons.refresh),
        label: const Text('Saved vendors unavailable. Retry or enter details below.'),
        onPressed: () => ref.invalidate(jobworkVendorsProvider),
      );
    }
    final directory = data.value;
    if (directory == null) return const LinearProgressIndicator();
    final selected = directory.vendors.where((v) => v.id == _vendorId).firstOrNull;
    final pinned = directory.defaults[_poType] == _vendorId && selected != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (directory.vendors.isNotEmpty)
        DropdownMenu<String>(
          key: ValueKey((_vendorId, selected?.name, selected?.gstin)),
          initialSelection: selected?.id,
          enableFilter: true, requestFocusOnTap: true, expandedInsets: EdgeInsets.zero,
          label: const Text('Find vendor by name or GSTIN'),
          menuHeight: 260,
          dropdownMenuEntries: [
            for (final v in directory.vendors)
              DropdownMenuEntry(value: v.id, label: [v.name, v.gstin].where((s) => s.isNotEmpty).join(' · ')),
          ],
          onSelected: (id) {
            if (id != null) setState(() => _useVendor(directory.vendors.firstWhere((v) => v.id == id)));
          },
        ),
      Wrap(spacing: 8, children: [
        TextButton.icon(icon: const Icon(Icons.person_add_alt), label: Text(selected == null ? 'Save as vendor' : 'New vendor'),
          onPressed: () => _editVendor(orgId, directory, null)),
        if (selected != null) ...[
          TextButton.icon(icon: const Icon(Icons.edit_outlined), label: const Text('Edit vendor'),
            onPressed: () => _editVendor(orgId, directory, selected)),
          TextButton.icon(icon: Icon(pinned ? Icons.star : Icons.star_border),
            label: Text(pinned ? 'Remove $_stageShortLabel default' : 'Set as $_stageShortLabel default'),
            onPressed: () => _pinVendor(orgId, pinned ? '' : selected.id)),
          TextButton(onPressed: () => setState(() {
            _useVendor(JobworkVendor(name: '', process: _poType));
          }), child: const Text('Clear')),
        ],
      ]),
      if (_area)
        Text('Milling / grinding per mm²: ${_rates.map((r) => "${r.grade}  ${r.milling} / ${r.grinding}").join("    •    ")}    •    Other  ${MgRate.otherDefault} / ${MgRate.otherDefault}',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
  // Items in active PO
  final List<JobworkPoItemModel> _items = [];

  @override
  void initState() {
    super.initState();
    _resetDefaults();
  }

  void _resetDefaults() {
    _vendorId = '';
    _rates = MgRate.defaults;
    _selectedDate = DateTime.now();

    _poNumberCtrl.text = JobworkPoModel.nextPoNumber(
      existing: const [],
      poType: _poType,
      date: _selectedDate,
    );
    _suppliersRefCtrl.text = widget.order.orderNumber;
    _otherRefCtrl.text = '';
    _paymentTermsCtrl.text = 'PAYMENT = 90 DAYS';
    _deliveryNoteCtrl.text = '';
    _dispatchedThroughCtrl.text = '';
    _cityPortLoadingCtrl.text = '';
    _cityPortDischargeCtrl.text = '';

    if (isVmc) {
      _destinationCtrl.text = 'Pune';
      _vendorNameCtrl.text = 'S.S Engineering';
      _vendorAddressCtrl.text =
          'Gat No.50, Dehu-Alandi Road, Talwade, Pune Maharashtra 411062, India.';
      _vendorGstinCtrl.text = '27AJKPI1882P1ZJ';
    } else {
      _destinationCtrl.text = 'Waluj MIDC, Aurangabad';
      _vendorNameCtrl.text = 'SANKET ENGINEERING';
      _vendorAddressCtrl.text = 'Plot No B-15/2/41, Waluj MIDC, Aurangabad';
      _vendorGstinCtrl.text = '27BAFPK2942H1ZQ';
    }
  }

  @override
  void dispose() {
    _poNumberCtrl.dispose();
    _suppliersRefCtrl.dispose();
    _otherRefCtrl.dispose();
    _paymentTermsCtrl.dispose();
    _deliveryNoteCtrl.dispose();
    _dispatchedThroughCtrl.dispose();
    _destinationCtrl.dispose();
    _cityPortLoadingCtrl.dispose();
    _cityPortDischargeCtrl.dispose();
    _vendorNameCtrl.dispose();
    _vendorAddressCtrl.dispose();
    _vendorGstinCtrl.dispose();
    _tableHorizontalCtrl.dispose();
    super.dispose();
  }

  Future<void> _startCreateNewPo([JobworkPoModel? existing]) async {
    JobworkVendor? preferred;
    var address = existing?.companyAddress ?? '';
    var unavailable = false;
    String? nextPoNumber;
    if (existing == null) {
      try {
        final profile = await ref.read(companyBillingConfigProvider.future);
        address = profile.registeredAddress.trim();
      } catch (_) {
        // A failed lookup must not silently print an unrelated address.
        unavailable = true;
      }
      if (!mounted || _isCreating) return;
      try {
        preferred = (await ref.read(jobworkVendorsProvider.future)).preferred(_poType);
      } catch (_) {
        // The vendor picker shows a retry action. Manual entry remains available.
      }
      if (!mounted || _isCreating) return;
      final orgId = ref.read(authStateProvider).user?.organizationId ?? '';
      if (orgId.isNotEmpty) {
        nextPoNumber = await ref
            .read(productionRepositoryProvider)
            .getNextJobworkPoNumber(orgId, _poType, date: DateTime.now());
        if (!mounted || _isCreating) return;
      }
    }
    setState(() {
      _isCreating = true;
      _editingPo = existing;
      _companyAddress = address;
      _profileUnavailable = unavailable;
      if (existing != null) {
        _vendorId = existing.vendorId;
        _rates = existing.mgRates;
        _poNumberCtrl.text = existing.poNumber;
        _suppliersRefCtrl.text = existing.suppliersRef;
        _otherRefCtrl.text = existing.otherReference;
        _paymentTermsCtrl.text = existing.paymentTerms;
        _deliveryNoteCtrl.text = existing.deliveryNote;
        _dispatchedThroughCtrl.text = existing.dispatchedThrough;
        _destinationCtrl.text = existing.destination;
        _cityPortLoadingCtrl.text = existing.cityPortLoading;
        _cityPortDischargeCtrl.text = existing.cityPortDischarge;
        _vendorNameCtrl.text = existing.vendorName;
        _vendorAddressCtrl.text = existing.vendorAddress;
        _vendorGstinCtrl.text = existing.vendorGstin;
        _selectedDate = existing.date;
        _items.clear();
        _items.addAll(existing.items);
      } else {
        _resetDefaults();
        if (nextPoNumber != null) _poNumberCtrl.text = nextPoNumber;
        _items.clear();
        if (preferred != null) _useVendor(preferred);
      }
    });
  }

  void _recalcItems() {
    final pricing = _pricing;
    for (int i = 0; i < _items.length; i++) {
      final it = _items[i].copyWith(srNo: i + 1);
      _items[i] = _area
          ? pricing.calculate(it)
          : it.copyWith(total: isMaterialOrder ? it.materialTotal : it.rate * it.nos);
    }
  }

  void _changeItem(int idx, JobworkPoItemModel item) {
    setState(() {
      _items[idx] = _area
          ? _pricing.calculate(item)
          : item.copyWith(total: isMaterialOrder ? item.materialTotal : item.rate * item.nos);
    });
  }

  String? get _pricingError {
    if (!_area) return null;
    final pricing = _pricing;
    for (final item in _items) {
      final error = pricing.error(item);
      if (error != null) return 'Item ${item.srNo}: $error';
    }
    return null;
  }

  MgTotals get _totals => MgTotals(_items);
  double get _subTotal => _area ? _totals.subtotal : _items.fold(0.0, (sum, it) => sum + it.total);
  int get _totalNos => _items.fold(0, (sum, it) => sum + it.nos);
  double get _cgst => _area ? _totals.cgst : _subTotal * 0.09;
  double get _sgst => _area ? _totals.sgst : _subTotal * 0.09;
  double get _grandTotal => _area ? _totals.total : _subTotal + _cgst + _sgst;

  Future<void> _showAddBomComponentsPicker(ProductModel product) async {
    final boms = await ref.read(productBomsStreamProvider(product.id).future).onError((error, _) {
      if (mounted) _showNotice('Could not load BOM: $error', isError: true);
      return [];
    });
    if (!mounted) return;
    if (boms.isEmpty) {
      _showNotice('No BOM imported for this product yet. Import BOM first.', isError: true);
      return;
    }

    final activeBom = boms.firstWhere((b) => b.isActive, orElse: () => boms.first);
    final components = activeBom.mainComponents;

    if (components.isEmpty) {
      _showNotice('Active BOM has no component items.', isError: true);
      return;
    }

    final Set<String> selectedIds = {};

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setPickerState) {
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            title: Row(
              children: [
                const Icon(Icons.playlist_add_check_rounded, color: Color(0xFF0F766E)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Select BOM Components (${components.length})', style: const TextStyle(fontSize: 16)),
                ),
              ],
            ),
            content: SizedBox(
              width: min(580.0, MediaQuery.sizeOf(context).width - 48),
              height: min(420.0, MediaQuery.sizeOf(context).height - 140),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Select components for $_stageShortLabel Jobwork PO:',
                          style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setPickerState(() {
                            if (selectedIds.length == components.length) {
                              selectedIds.clear();
                            } else {
                              selectedIds.addAll(components.map((c) => c.id));
                            }
                          });
                        },
                        child: Text(selectedIds.length == components.length ? 'Deselect All' : 'Select All'),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      itemCount: components.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final comp = components[idx];
                        final isSelected = selectedIds.contains(comp.id);
                        final thk = isMaterialOrder
                            ? (comp.rowHeight.isNotEmpty ? comp.rowHeight : comp.finishHeight)
                            : (comp.finishHeight.isNotEmpty ? comp.finishHeight : comp.rowHeight);
                        final w = isMaterialOrder
                            ? (comp.rowWidth.isNotEmpty ? comp.rowWidth : comp.finishWidth)
                            : (comp.finishWidth.isNotEmpty ? comp.finishWidth : comp.rowWidth);
                        final l = isMaterialOrder
                            ? (comp.rowLength.isNotEmpty ? comp.rowLength : comp.finishLength)
                            : (comp.finishLength.isNotEmpty ? comp.finishLength : comp.rowLength);

                        return CheckboxListTile(
                          value: isSelected,
                          dense: true,
                          title: Text(
                            comp.nameOfPart,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          subtitle: Text(
                            'Dims: ${thk.isEmpty ? "-" : thk} × ${w.isEmpty ? "-" : w} × ${l.isEmpty ? "-" : l} mm • Grade: ${comp.material.isEmpty ? (_area ? "missing" : "MS") : comp.material} • Qty: ${comp.qty}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onChanged: (val) {
                            setPickerState(() {
                              if (val == true) {
                                selectedIds.add(comp.id);
                              } else {
                                selectedIds.remove(comp.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Add Selected (${selectedIds.length})'),
              ),
            ],
          );
        },
      ),
    );

    if (mounted && confirmed == true && selectedIds.isNotEmpty) {
      setState(() {
        for (final comp in components.where((c) => selectedIds.contains(c.id))) {
          if (isVmc) {
            const defaultRate = 700.0;
            final total = defaultRate * comp.qty;
            _items.add(JobworkPoItemModel(
              srNo: _items.length + 1,
              bomComponentId: comp.id,
              description: comp.nameOfPart,
              hsnCode: '998898',
              nos: comp.qty,
              per: 'NOS',
              rate: defaultRate,
              total: total,
            ));
          } else {
            final thk = isMaterialOrder
                ? (comp.rowHeight.isNotEmpty ? comp.rowHeight : comp.finishHeight)
                : (comp.finishHeight.isNotEmpty ? comp.finishHeight : comp.rowHeight);
            final w = isMaterialOrder
                ? (comp.rowWidth.isNotEmpty ? comp.rowWidth : comp.finishWidth)
                : (comp.finishWidth.isNotEmpty ? comp.finishWidth : comp.rowWidth);
            final l = isMaterialOrder
                ? (comp.rowLength.isNotEmpty ? comp.rowLength : comp.finishLength)
                : (comp.finishLength.isNotEmpty ? comp.finishLength : comp.rowLength);
            final grade = comp.material.isNotEmpty || _area ? comp.material : 'MS';
            final defaultRate = _area ? 0.0 : (grade.toUpperCase().contains('D2') ? 180.0 : 170.0);
            final total = defaultRate * comp.qty;

            _items.add(JobworkPoItemModel(
              srNo: _items.length + 1,
              bomComponentId: comp.id,
              description: comp.nameOfPart,
              thk: thk,
              width: w,
              length: l,
              grade: grade,
              nos: comp.qty,
              milling: _area ? 0 : 20,
              grinding: _area ? 0 : 20,
              rate: defaultRate,
              total: total,
            ));
          }
        }
        _recalcItems();
      });
    }
  }

  void _addCustomItem() {
    setState(() {
      if (isVmc) {
        _items.add(JobworkPoItemModel(
          srNo: _items.length + 1,
          description: 'New Component',
          hsnCode: '998898',
          nos: 1,
          per: 'NOS',
          rate: 700.0,
          total: 700.0,
        ));
      } else {
        _items.add(JobworkPoItemModel(
          srNo: _items.length + 1,
          description: 'New Component',
          thk: _area ? '' : '25',
          width: _area ? '' : '50',
          length: _area ? '' : '100',
          grade: _area ? _rates.first.grade : 'MS',
          nos: 1,
          milling: _area ? 0 : 20,
          grinding: _area ? 0 : 20,
          rate: _area ? 0 : 170,
          total: _area ? 0 : 170,
        ));
      }
      _recalcItems();
    });
  }

  Future<void> _logPoAudit(
    String orgId,
    String action,
    JobworkPoModel po, {
    bool includeTotal = false,
  }) async {
    final actor = ref.read(authStateProvider).user;
    if (actor == null) return;
    try {
      await AuditLogService.log(
        firestore: ref.read(firestoreProvider),
        orgId: orgId,
        actorUid: actor.uid,
        actorName: actor.fullName,
        action: action,
        entityType: 'JOBWORK_PO',
        entityId: po.id,
        details: {
          'poNumber': po.poNumber,
          'poType': po.poType,
          'orderNumber': po.orderNumber,
          'vendorName': po.vendorName,
          if (includeTotal) 'grandTotal': po.grandTotal,
        },
      );
    } catch (_) {
      // Never block PO workflows if audit logging or Firebase is unavailable.
    }
  }

  Future<void> _handleSavePo(String orgId) async {
    if (_addressForm.currentState?.validate() != true) {
      final field = _addressForm.currentContext;
      if (field != null) await Scrollable.ensureVisible(field, alignment: .25);
      return;
    }
    final poNum = _poNumberCtrl.text.trim();
    if (poNum.isEmpty) {
      _showNotice('Please enter PO Number.', isError: true);
      return;
    }
    if (_vendorNameCtrl.text.trim().isEmpty) {
      _showNotice('Please enter Vendor Name.', isError: true);
      return;
    }
    if (_items.isEmpty) {
      _showNotice('Please add at least one component to PO.', isError: true);
      return;
    }
    final error = _pricingError;
    if (error != null) {
      _showNotice(error, isError: true);
      return;
    }

    setState(() => _isSaving = true);

    try {
      _recalcItems();
      final po = JobworkPoModel(
        id: _editingPo?.id ?? 'po_${DateTime.now().millisecondsSinceEpoch}',
        poNumber: poNum,
        orderId: widget.order.id,
        orderNumber: widget.order.orderNumber,
        productName: widget.order.productName,
        processId: widget.process.id,
        poType: _poType,
        date: _selectedDate,
        deliveryNote: _deliveryNoteCtrl.text.trim(),
        suppliersRef: _suppliersRefCtrl.text.trim(),
        otherReference: _otherRefCtrl.text.trim(),
        paymentTerms: _paymentTermsCtrl.text.trim(),
        dispatchedThrough: _dispatchedThroughCtrl.text.trim(),
        destination: _destinationCtrl.text.trim(),
        cityPortLoading: _cityPortLoadingCtrl.text.trim(),
        cityPortDischarge: _cityPortDischargeCtrl.text.trim(),
        vendorName: _vendorNameCtrl.text.trim(),
        vendorAddress: _vendorAddressCtrl.text.trim(),
        vendorGstin: _vendorGstinCtrl.text.trim(),
        vendorId: _vendorId,
        companyAddress: _companyAddress.trim(),
        mgRates: _area ? List.unmodifiable(_rates) : const [],
        items: List.from(_items),
        subTotal: _subTotal,
        taxRate: 18.0,
        cgstAmount: _cgst,
        sgstAmount: _sgst,
        grandTotal: _grandTotal,
        termsAndConditions: [
          _paymentTermsCtrl.text.trim(),
          'DELIVERY PERIOD AS PER DISCUSS',
          'TAXES - AS APPLICABLE 18% (C GST & S GST)',
        ],
        createdAt: _editingPo?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await ref.read(productionRepositoryProvider).saveJobworkPo(orgId, po);
      if (!mounted) return;
      await _logPoAudit(
        orgId,
        _editingPo == null ? 'JOBWORK_PO_CREATED' : 'JOBWORK_PO_UPDATED',
        po,
        includeTotal: true,
      );
      if (!mounted) return;
      ref.invalidate(jobworkPosStreamProvider(widget.order.id));

      setState(() {
        _isSaving = false;
        _isCreating = false;
        _editingPo = null;
      });

      _showNotice('$_stageShortLabel Jobwork PO "$poNum" saved successfully!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotice('Failed to save PO: $e', isError: true);
    }
  }

  Future<void> _editCompanyAddress(String orgId, JobworkPoModel po) async {
    final repository = ref.read(productionRepositoryProvider);
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => JobworkAddressDialog(
        poNumber: po.poNumber,
        address: po.companyAddress,
        save: (address) => repository.updateJobworkPoAddress(orgId, po.id, address),
      ),
    );
    if (!mounted || saved != true) return;
    await _logPoAudit(orgId, 'JOBWORK_PO_ADDRESS_UPDATED', po);
    if (!mounted) return;
    ref.invalidate(jobworkPosStreamProvider(widget.order.id));
    _showNotice('Company address updated for PO ${po.poNumber}.');
  }

  Future<void> _handleDownloadPdf(JobworkPoModel po) async {
    try {
      final bytes = await JobworkPoPdfService.generatePdf(po);
      final cleanNum = po.poNumber.replaceAll('/', '_');
      final prefix = po.isVmc
          ? 'VMC_PO'
          : (po.isWireCut
              ? 'WC_Jobwork_PO'
              : (po.isMaterialOrder ? 'Material_PO' : 'Jobwork_PO'));
      final fileName = '${prefix}_$cleanNum.pdf';

      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save PO PDF',
        fileName: fileName,
        bytes: bytes,
      );

      if (saved != null && mounted) {
        _showNotice('Saved $fileName successfully!');
      }
    } catch (e) {
      if (mounted) {
        _showNotice('Failed to download PDF: $e', isError: true);
      }
    }
  }

  Future<void> _showViewPoDialog(JobworkPoModel po) async {
    final dateFormat = DateFormat('yyyy-MM-dd');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Row(
          children: [
            const Icon(Icons.description_outlined, color: Color(0xFF0F766E)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('PO No: ${po.poNumber}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        content: SizedBox(
          width: min(820.0, MediaQuery.sizeOf(ctx).width - 48),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text('Dated: ${dateFormat.format(po.date)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    Text('Status: ${po.status}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.green)),
                    if (po.suppliersRef.isNotEmpty) Text("Ref: ${po.suppliersRef}", style: const TextStyle(fontSize: 12.5)),
                    if (po.paymentTerms.isNotEmpty) Text('Terms: ${po.paymentTerms}', style: const TextStyle(fontSize: 12.5)),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Vendor: ${po.vendorName}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      if (po.vendorGstin.isNotEmpty) Text('GSTIN: ${po.vendorGstin}', style: const TextStyle(fontSize: 12)),
                      if (po.vendorAddress.isNotEmpty) Text(po.vendorAddress, style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 34,
                    dataRowMaxHeight: 44,
                    columnSpacing: 12,
                    columns: po.isVmc
                        ? const [
                            DataColumn(label: Text('#')),
                            DataColumn(label: Text('Description')),
                            DataColumn(label: Text('HSN')),
                            DataColumn(label: Text('NOS')),
                            DataColumn(label: Text('Rate')),
                            DataColumn(label: Text('Amount')),
                          ]
                        : po.isMaterialOrder
                            ? const [
                                DataColumn(label: Text('#')),
                                DataColumn(label: Text('Description')),
                                DataColumn(label: Text('THK')),
                                DataColumn(label: Text('WIDTH')),
                                DataColumn(label: Text('LENGTH')),
                                DataColumn(label: Text('GRADE')),
                                DataColumn(label: Text('NOS')),
                                DataColumn(label: Text('WEIGHT(kg)')),
                                DataColumn(label: Text('Rate(Rs/kg)')),
                                DataColumn(label: Text('Total')),
                              ]
                            : const [
                                DataColumn(label: Text('#')),
                                DataColumn(label: Text('Description')),
                                DataColumn(label: Text('THK')),
                                DataColumn(label: Text('WIDTH')),
                                DataColumn(label: Text('LENGTH')),
                                DataColumn(label: Text('GRADE')),
                                DataColumn(label: Text('NOS')),
                                DataColumn(label: Text('Rate')),
                                DataColumn(label: Text('Total')),
                              ],
                    rows: po.items.map((it) {
                      return DataRow(
                        cells: po.isVmc
                            ? [
                                DataCell(Text('${it.srNo}')),
                                DataCell(Text(it.description)),
                                DataCell(Text(it.hsnCode)),
                                DataCell(Text('${it.nos}')),
                                DataCell(Text(it.rate.toStringAsFixed(2))),
                                DataCell(Text(it.total.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600))),
                              ]
                            : [
                                DataCell(Text('${it.srNo}')),
                                DataCell(Text(it.description)),
                                DataCell(Text(it.thk)),
                                DataCell(Text(it.width)),
                                DataCell(Text(it.length)),
                                DataCell(Text(it.grade)),
                                DataCell(Text('${it.nos}')),
                                if (po.isMaterialOrder) DataCell(Text(it.weightKg.toStringAsFixed(2))),
                                DataCell(Text(it.rate.toStringAsFixed(2))),
                                DataCell(Text(it.total.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600))),
                              ],
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Subtotal: Rs. ${po.subTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      Text('CGST 9%: Rs. ${po.cgstAmount.toStringAsFixed(2)}   SGST 9%: Rs. ${po.sgstAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                      Text('Grand Total: Rs. ${po.grandTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF0F766E))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit'),
            onPressed: () {
              Navigator.pop(ctx);
              _startCreateNewPo(po);
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.print_rounded, size: 16),
            label: const Text('Print'),
            onPressed: () => JobworkPoPdfService.printPo(po),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download PDF'),
            onPressed: () => _handleDownloadPdf(po),
          ),
        ],
      ),
    );
  }

  Future<void> _handleExportExcel(JobworkPoModel po) async {
    try {
      final bytes = JobworkPoExcelService.generateXlsx(po);
      final cleanNum = po.poNumber.replaceAll('/', '_');
      final prefix = po.isVmc
          ? 'VMC_PO'
          : (po.isWireCut
              ? 'WC_Jobwork_PO'
              : (po.isMaterialOrder ? 'Material_PO' : 'Jobwork_PO'));
      final fileName = '${prefix}_$cleanNum.xlsx';

      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save ${po.isVmc ? "VMC" : (po.isWireCut ? "W/C Jobwork" : "Jobwork")} PO Excel (.xlsx)',
        fileName: fileName,
        bytes: bytes,
      );

      if (saved != null && mounted) {
        _showNotice('Saved $fileName successfully!');
      }
    } catch (e) {
      if (mounted) {
        _showNotice('Failed to export Excel: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final user = ref.watch(authStateProvider).user;
    final orgId = user?.organizationId ?? '';
    final isAdmin = user?.role.isAdmin ?? false;
    if (isAdmin) ref.watch(jobworkVendorsProvider);

    final products = ref.watch(productsStreamProvider).value ?? [];
    final target = widget.order.productName.trim().toLowerCase();
    final baseTarget = ProductionOrder.baseProductName(widget.order.productName).toLowerCase();
    final matchingProduct = products.firstWhere(
      (p) {
        final n = p.name.trim().toLowerCase();
        final c = p.partCode.trim().toLowerCase();
        return n == target || c == target || n == baseTarget || c == baseTarget;
      },
      orElse: () => ProductModel(
        id: widget.order.productName.trim().replaceAll(RegExp(r'\s+'), '_'),
        partCode: widget.order.productName.trim(),
        name: widget.order.productName.trim(),
        unit: widget.order.unit,
      ),
    );

    final posAsync = ref.watch(jobworkPosStreamProvider(widget.order.id));
    final allPos = posAsync.value ?? [];
    // Filter to show POs matching this stage / type
    final pos = allPos
        .where((p) => p.processId == widget.process.id || p.poType == _poType)
        .toList();

    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isMobile = screenWidth < 700;

    final badgeColor = isVmc
        ? const Color(0xFF0F766E)
        : (isWireCut
            ? const Color(0xFF7C3AED)
            : (isMaterialOrder ? const Color(0xFF0284C7) : const Color(0xFFEA580C)));
    final titleText = isVmc
        ? 'VMC Jobwork Purchase Order (Vertical Machining Centre)'
        : (isWireCut
            ? 'W/C Jobwork Purchase Order (Wire Cutting)'
            : (isMaterialOrder
                ? 'Material Purchase Order (Raw Material)'
                : 'M/G Jobwork Purchase Order (Milling & Grinding)'));

    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 32, vertical: isMobile ? 16 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: theme.colorScheme.surface,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: min(1220.0, screenWidth - 24),
          maxHeight: min(850.0, screenHeight - 32),
        ),
        child: Column(
          children: [
            // Top Bar
            Container(
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: isMobile ? 10 : 14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('Step ${widget.process.sequence}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              titleText,
                              style: TextStyle(fontSize: isMobile ? 14 : 16, fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${widget.order.orderNumber} • ${widget.order.productName} • Jobwork Supplier Contract',
                              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (!isMobile && !_isCreating && isAdmin) ...[
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text('Create $_stageShortLabel PO'),
                          onPressed: () => _startCreateNewPo(),
                        ),
                        const SizedBox(width: 8),
                      ],
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  if (isMobile && !_isCreating && isAdmin) ...[
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text('Create $_stageShortLabel PO'),
                      onPressed: () => _startCreateNewPo(),
                    ),
                  ],
                ],
              ),
            ),

            // Content Body: List vs Create Form
            Expanded(
              child: _isCreating
                  ? _buildCreatePoForm(context, orgId, matchingProduct, isDark)
                  : (posAsync.hasError
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline_rounded, color: Colors.red, size: 42),
                                const SizedBox(height: 10),
                                Text('Could not load saved POs:\n${posAsync.error}', textAlign: TextAlign.center),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                  onPressed: () => ref.invalidate(jobworkPosStreamProvider(widget.order.id)),
                                ),
                              ],
                            ),
                          ),
                        )
                      : (posAsync.isLoading && allPos.isEmpty
                          ? const Center(child: CircularProgressIndicator())
                          : _buildPoListView(context, orgId, pos, isDark, isAdmin))),
            ),
          ],
        ),
      ),
    ),
    ),
    );
  }

  Widget _buildPoListView(
    BuildContext context,
    String orgId,
    List<JobworkPoModel> pos,
    bool isDark,
    bool isAdmin,
  ) {
    final theme = Theme.of(context);

    if (pos.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 54, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                'No $_stageShortLabel Jobwork Purchase Orders Created Yet',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Generate a jobwork PO for $_stageShortLabel by selecting components from product BOM.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              if (isAdmin)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('Create $_stageShortLabel Jobwork PO Now'),
                  onPressed: () => _startCreateNewPo(),
                ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: pos.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final po = pos[i];
        final dateFormat = DateFormat('yyyy-MM-dd');

        final isNarrow = MediaQuery.sizeOf(context).width < 700;
        final leadingIcon = Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E).withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.request_quote_rounded, color: Color(0xFF0F766E), size: 24),
        );
        final detailsColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('PO No: ${po.poNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(po.status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.green)),
                ),
                if (po.isVmc || po.isWireCut || po.isMaterialOrder)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (po.isWireCut
                              ? Colors.purple
                              : (po.isMaterialOrder ? const Color(0xFF0284C7) : Colors.blue))
                          .withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      po.isWireCut ? 'W/C' : (po.isMaterialOrder ? 'MAT' : 'VMC'),
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: po.isWireCut
                            ? Colors.purple
                            : (po.isMaterialOrder ? const Color(0xFF0284C7) : Colors.blue),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Vendor: ${po.vendorName} • Dated: ${dateFormat.format(po.date)} • Terms: ${po.paymentTerms}',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
            ),
            Text(
              '${po.items.length} Component Items • Total NOS: ${po.totalNos} • Amount: Rs. ${po.subTotal.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        );
        final poActions = Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: const Text('View'),
              onPressed: () => _showViewPoDialog(po),
            ),
            if (isAdmin)
              OutlinedButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
                onPressed: () => _startCreateNewPo(po),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.print_rounded, size: 16),
              label: const Text('Print'),
              onPressed: () => JobworkPoPdfService.printPo(po),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: const Text('Download PDF'),
              onPressed: () => _handleDownloadPdf(po),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.table_chart_rounded, size: 16),
              label: const Text('Excel'),
              onPressed: () => _handleExportExcel(po),
            ),
            if (isAdmin)
              IconButton(
                tooltip: 'Edit company address',
                icon: const Icon(Icons.edit_location_alt_outlined),
                onPressed: () => _editCompanyAddress(orgId, po),
              ),
            if (isAdmin)
              IconButton(
                tooltip: 'Delete PO',
                icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Delete Purchase Order?'),
                      content: Text('Are you sure you want to delete PO ${po.poNumber}?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Delete', style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await ref.read(productionRepositoryProvider).deleteJobworkPo(orgId, po.id);
                    await _logPoAudit(orgId, 'JOBWORK_PO_DELETED', po);
                    ref.invalidate(jobworkPosStreamProvider(widget.order.id));
                  }
                },
              ),
          ],
        );

        return Container(
          padding: EdgeInsets.all(isNarrow ? 12 : 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: isNarrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leadingIcon,
                        const SizedBox(width: 12),
                        Expanded(child: detailsColumn),
                      ],
                    ),
                    const SizedBox(height: 10),
                    poActions,
                  ],
                )
              : Row(
                  children: [
                    leadingIcon,
                    const SizedBox(width: 14),
                    Expanded(child: detailsColumn),
                    const SizedBox(width: 12),
                    poActions,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildCreatePoForm(
    BuildContext context,
    String orgId,
    ProductModel product,
    bool isDark,
  ) {
    final theme = Theme.of(context);
    final dateFormat = DateFormat('yyyy-MM-dd');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Controls (Back button & Save)
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Back to PO List'),
                onPressed: () => setState(() => _isCreating = false),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
                onPressed: _isSaving ? null : () => _handleSavePo(orgId),
                icon: _isSaving
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_rounded),
                label: Text(_isSaving ? 'Saving...' : 'Save & Issue $_stageShortLabel Jobwork PO'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Company & PO Info Header Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flex(
                  direction: MediaQuery.sizeOf(context).width < 700 ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Buyer details
                    Flexible(flex: MediaQuery.sizeOf(context).width < 700 ? 0 : 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('UNITY TECHNOLOGIES', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                          const SizedBox(height: 12),
                          Form(
                            key: _addressForm,
                            child: JobworkAddressField(
                              initialAddress: _companyAddress,
                              enabled: !_isSaving,
                              onChanged: (value) => _companyAddress = value,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _profileUnavailable
                                ? 'Company profile unavailable. Enter the address for this PO.'
                                : 'For this PO only. Change the default in Billing → Company Profile.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Text('E-mail: unitytech17@gmail.com', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                          Text('GSTIN/UIN: 27AXEPD7534P1Z1', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.colorScheme.primary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16, height: 16),
                    // PO Metadata Fields
                    Flexible(flex: MediaQuery.sizeOf(context).width < 700 ? 0 : 5,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _poNumberCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'PO Number *',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  onTap: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _selectedDate,
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2030),
                                    );
                                    if (picked != null) setState(() => _selectedDate = picked);
                                  },
                                  child: InputDecorator(
                                    decoration: const InputDecoration(labelText: 'Dated', isDense: true, border: OutlineInputBorder()),
                                    child: Text(dateFormat.format(_selectedDate), style: const TextStyle(fontSize: 13)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _suppliersRefCtrl,
                                  decoration: InputDecoration(
                                    labelText: isVmc ? "Supplier's Ref." : "Supplier's Ref.",
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _paymentTermsCtrl,
                                  decoration: const InputDecoration(labelText: 'Mode/Terms of Payment', isDense: true, border: OutlineInputBorder()),
                                ),
                              ),
                            ],
                          ),
                          if (isVmc) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _otherRefCtrl,
                                    decoration: const InputDecoration(labelText: 'Other Reference(s)', isDense: true, border: OutlineInputBorder()),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _destinationCtrl,
                                    decoration: const InputDecoration(labelText: 'Destination', isDense: true, border: OutlineInputBorder()),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Vendor ("To,") Information
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.business_rounded, size: 18, color: Color(0xFF0F766E)),
                    const SizedBox(width: 6),
                    Text(
                      'Jobwork vendor',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _vendorPicker(orgId),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final fieldWidth = constraints.maxWidth >= 620
                        ? 300.0
                        : (constraints.maxWidth >= 420
                            ? (constraints.maxWidth - 10) / 2
                            : constraints.maxWidth);
                    return Wrap(
                      spacing: 10,
                      runSpacing: 12,
                      children: [
                        for (final field in [
                          (_vendorNameCtrl, 'Party / Vendor Name *'),
                          (_vendorGstinCtrl, 'Vendor GSTIN'),
                          (_vendorAddressCtrl, 'Address & Location'),
                        ])
                          SizedBox(
                            width: fieldWidth,
                            child: TextField(
                              controller: field.$1,
                              readOnly: _vendorId.isNotEmpty,
                              maxLines: null,
                              decoration: InputDecoration(
                                labelText: field.$2,
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Line Items Section Header & Add Buttons
          Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 8, spacing: 12,
            children: [
              Row(mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.table_rows_rounded, size: 20, color: Color(0xFF0F766E)),
                  const SizedBox(width: 8),
                  Flexible(child: Text('Component Items (${_items.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text('Add Component from BOM'),
                    onPressed: () => _showAddBomComponentsPicker(product),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add Custom Item'),
                    onPressed: _addCustomItem,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_area && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Edit Rate (Rs) to set a unit price. Use the restore arrow to return to milling + grinding.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (_pricingError case final error?)
            Padding(padding: const EdgeInsets.only(bottom: 8),
              child: Text(error, style: TextStyle(color: theme.colorScheme.error))),

          // Line Items Table
          if (_items.isEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Column(
                children: [
                  Icon(Icons.inventory_2_outlined, size: 40, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 10),
                  const Text('No Components Added Yet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 4),
                  const Text('Click "Add Component from BOM" to populate parts from the engineering BOM.', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ] else ...[
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) => Scrollbar(
                  controller: _tableHorizontalCtrl,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _tableHorizontalCtrl,
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: constraints.maxWidth),
                      child: isVmc ? _buildVmcDataTable(isDark) : _buildMgDataTable(isDark),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Sub Total and Tax Summary Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 8, spacing: 16,
              children: [
                Wrap(crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.tag_rounded, size: 18, color: Color(0xFF0F766E)),
                    const SizedBox(width: 6),
                    Text('TOTAL NOS: $_totalNos NOS', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(width: 14),
                    const Text('E. & O.E', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('TOTAL AMOUNT: Rs. ${_subTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF0F766E))),
                    const SizedBox(height: 2),
                    Text('CGST 9%: Rs. ${_cgst.toStringAsFixed(2)}   SGST 9%: Rs. ${_sgst.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                    Text(
                      'GRAND TOTAL (incl. Tax): Rs. ${_grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Bottom Action Row
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => setState(() => _isCreating = false),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                onPressed: _isSaving ? null : () => _handleSavePo(orgId),
                icon: _isSaving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_circle_rounded),
                label: Text(_isSaving ? 'Saving...' : 'Save & Issue $_stageShortLabel Jobwork PO'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static const InputDecoration _cellInputDecoration = InputDecoration(
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
  );

  /// Builds the table for VMC Purchase Orders:
  /// SR NO | Description of Goods | HSN CODE | Quantity NOS | Rate | per | Amount | Actions
  Widget _buildVmcDataTable(bool isDark) {
    return DataTable(
      horizontalMargin: 12,
      columnSpacing: 10,
      headingRowHeight: 40,
      dataRowMinHeight: 50,
      dataRowMaxHeight: 58,
      headingRowColor: WidgetStateProperty.all(isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      columns: const [
        DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('Description of Goods (Part Name)', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('HSN CODE', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('Quantity (NOS)', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('Rate (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('per', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('Amount (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
        DataColumn(label: Text('')),
      ],
      rows: _items.asMap().entries.map((entry) {
        final idx = entry.key;
        final it = entry.value;

        return DataRow(
          cells: [
            DataCell(Text('${it.srNo}', style: const TextStyle(fontWeight: FontWeight.bold))),
            DataCell(
              SizedBox(
                width: 260,
                child: TextFormField(
                  initialValue: it.description,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  onChanged: (val) {
                    _items[idx] = it.copyWith(description: val);
                  },
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 96,
                child: TextFormField(
                  initialValue: it.hsnCode.isNotEmpty ? it.hsnCode : '998898',
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _items[idx] = it.copyWith(hsnCode: val),
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 82,
                child: TextFormField(
                  initialValue: it.nos.toString(),
                  keyboardType: TextInputType.number,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  onChanged: (val) {
                    final n = int.tryParse(val) ?? 1;
                    setState(() {
                      _items[idx] = it.copyWith(nos: n, total: it.rate * n);
                    });
                  },
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 92,
                child: TextFormField(
                  initialValue: it.rate > 0 ? it.rate.toStringAsFixed(0) : '0',
                  keyboardType: TextInputType.number,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  onChanged: (val) {
                    final r = double.tryParse(val) ?? 0.0;
                    setState(() {
                      _items[idx] = it.copyWith(rate: r, total: r * it.nos);
                    });
                  },
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 72,
                child: TextFormField(
                  initialValue: it.per.isNotEmpty ? it.per : 'NOS',
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _items[idx] = it.copyWith(per: val),
                ),
              ),
            ),
            DataCell(
              Text(
                it.total.toStringAsFixed(0),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F766E)),
              ),
            ),
            DataCell(
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                onPressed: () {
                  setState(() {
                    _items.removeAt(idx);
                    _recalcItems();
                  });
                },
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  /// Builds the table for M/G & W/C Purchase Orders:
  /// SR NO | DESCRIPTION | THK | WIDTH | LENGTH | GRADE | NOS | MILLING | GRINDING | RATE | TOTAL
  Widget _buildMgDataTable(bool isDark) {
    return DataTable(
      horizontalMargin: 10,
      columnSpacing: 8,
      headingRowHeight: 40,
      dataRowMinHeight: 48,
      dataRowMaxHeight: 56,
      headingRowColor: WidgetStateProperty.all(isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      columns: [
        const DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('DESCRIPTION', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('THK (mm)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('WIDTH', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('LENGTH', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('GRADE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('NOS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        if (!isMaterialOrder) ...const [
          DataColumn(label: Text('MILLING', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          DataColumn(label: Text('GRINDING', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        ],
        if (isMaterialOrder)
          const DataColumn(label: Text('WEIGHT(kg)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        DataColumn(label: Text(isMaterialOrder ? 'Rate(Rs/kg)' : 'RATE (Rs)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: Text('TOTAL (Rs)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        const DataColumn(label: SizedBox(width: 28)),
      ],
      rows: _items.asMap().entries.map((entry) {
        final idx = entry.key;
        final it = entry.value;

        return DataRow(
          key: ValueKey((_rowGeneration, idx)),
          cells: [
            DataCell(Text('${it.srNo}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
            DataCell(
              SizedBox(
                width: 170,
                child: TextFormField(
                  initialValue: it.description,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                  onChanged: (val) {
                    _items[idx] = _items[idx].copyWith(description: val);
                  },
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 58,
                child: TextFormField(
                  initialValue: it.thk,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _changeItem(idx, _items[idx].copyWith(thk: val)),
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 58,
                child: TextFormField(
                  initialValue: it.width,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _changeItem(idx, _items[idx].copyWith(width: val)),
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 58,
                child: TextFormField(
                  initialValue: it.length,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _changeItem(idx, _items[idx].copyWith(length: val)),
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 68,
                child: TextFormField(
                  initialValue: it.grade,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (val) => _changeItem(idx, _items[idx].copyWith(grade: val)),
                ),
              ),
            ),
            DataCell(
              SizedBox(
                width: 50,
                child: TextFormField(
                  initialValue: it.nos.toString(),
                  keyboardType: TextInputType.number,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  onChanged: (val) => _changeItem(idx, _items[idx].copyWith(
                      nos: int.tryParse(val) ?? (_area ? 0 : 1))),
                ),
              ),
            ),
            if (_area) ...[
              for (final value in [it.milling, it.grinding])
                DataCell(Text(value.toStringAsFixed(2), style: const TextStyle(fontSize: 12.5))),
              DataCell(
                MgRateField(
                  key: ValueKey('mg-rate-$idx'),
                  rate: it.rate,
                  overridden: it.rateOverridden,
                  enabled: !_isSaving,
                  onRateChanged: (rate) => _changeItem(
                    idx, _items[idx].copyWith(rate: rate, rateOverridden: true),
                  ),
                  onRestore: () => _changeItem(
                    idx, _items[idx].copyWith(rateOverridden: false),
                  ),
                ),
              ),
            ] else ...[
            if (!isMaterialOrder) ...[
              DataCell(
                SizedBox(
                  width: 64,
                  child: TextFormField(
                    initialValue: it.milling > 0 ? it.milling.toStringAsFixed(1) : '',
                    keyboardType: TextInputType.number,
                    decoration: _cellInputDecoration,
                    style: const TextStyle(fontSize: 12.5),
                    onChanged: (val) {
                      final m = double.tryParse(val) ?? 0.0;
                      _items[idx] = _items[idx].copyWith(milling: m);
                    },
                  ),
                ),
              ),
              DataCell(
                SizedBox(
                  width: 64,
                  child: TextFormField(
                    initialValue: it.grinding > 0 ? it.grinding.toStringAsFixed(1) : '',
                    keyboardType: TextInputType.number,
                    decoration: _cellInputDecoration,
                    style: const TextStyle(fontSize: 12.5),
                    onChanged: (val) {
                      final g = double.tryParse(val) ?? 0.0;
                      _items[idx] = _items[idx].copyWith(grinding: g);
                    },
                  ),
                ),
              ),
            ],
            if (isMaterialOrder)
              DataCell(
                Text(
                  it.weightKg.toStringAsFixed(2),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            DataCell(
              SizedBox(
                width: 74,
                child: TextFormField(
                  initialValue: it.rate > 0 ? it.rate.toStringAsFixed(1) : '',
                  keyboardType: TextInputType.number,
                  decoration: _cellInputDecoration,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  onChanged: (val) {
                    final r = double.tryParse(val) ?? 0.0;
                    _changeItem(idx, _items[idx].copyWith(rate: r));
                  },
                ),
              ),
            ),
            ],
            DataCell(
              Text(
                it.total.toStringAsFixed(_area || isMaterialOrder ? 2 : 1),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
              ),
            ),
            DataCell(
              SizedBox(
                width: 30,
                child: IconButton(
                  tooltip: 'Remove item',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                  onPressed: () {
                    setState(() {
                      _items.removeAt(idx);
                      _rowGeneration++;
                      _recalcItems();
                    });
                  },
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
