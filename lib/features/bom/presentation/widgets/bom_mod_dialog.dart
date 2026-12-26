import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/bom/data/models/bom_component_item.dart';
import 'package:unity/features/bom/data/models/bom_mapping_status.dart';
import 'package:unity/features/bom/data/models/bom_standard_item.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Dialog for creating a new manual BOM or cloning & modifying an existing BOM
/// into a new Modified BOM version (preserving the original BOM for comparison).
class BomModDialog extends ConsumerStatefulWidget {
  final ProductModel product;
  final ProductBomModel? baseBom;
  final int nextVersion;

  const BomModDialog({
    super.key,
    required this.product,
    this.baseBom,
    this.nextVersion = 1,
  });

  @override
  ConsumerState<BomModDialog> createState() => _BomModDialogState();
}

class _BomModDialogState extends ConsumerState<BomModDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late TextEditingController _revisionController;
  late List<BomComponentItem> _components;
  late List<BomStandardItem> _standardItems;
  late Set<String> _baseCompIds;
  late Set<String> _baseStdIds;

  bool _makeActive = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    final base = widget.baseBom;
    _revisionController = TextEditingController(
      text: base == null ? 'Rev 1' : 'Mod V${widget.nextVersion}',
    );
    _components = <BomComponentItem>[];
    _standardItems = <BomStandardItem>[];
    _baseCompIds = (base?.mainComponents ?? const []).map((c) => c.id).toSet();
    _baseStdIds = (base?.standardItems ?? const []).map((s) => s.id).toSet();
  }

  Future<void> _openBaseBomPicker() async {
    final base = widget.baseBom;
    if (base == null) return;

    final selectedCompIds = _components.map((c) => c.id).toSet();
    final selectedStdIds = _standardItems.map((s) => s.id).toSet();
    String searchQuery = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final q = searchQuery.trim().toLowerCase();
          final comps = base.mainComponents.where((c) {
            if (q.isEmpty) return true;
            return c.detNo.toLowerCase().contains(q) ||
                c.nameOfPart.toLowerCase().contains(q) ||
                c.material.toLowerCase().contains(q) ||
                c.sectionName.toLowerCase().contains(q);
          }).toList();
          final stds = base.standardItems.where((s) {
            if (q.isEmpty) return true;
            return s.detNo.toLowerCase().contains(q) ||
                s.nameOfPart.toLowerCase().contains(q) ||
                s.partCode.toLowerCase().contains(q) ||
                s.vendor.toLowerCase().contains(q);
          }).toList();

          return AlertDialog(
            title: Text('Select Required Items from V${base.version} BOM'),
            content: SizedBox(
              width: min(640.0, MediaQuery.sizeOf(context).width - 48),
              height: min(520.0, MediaQuery.sizeOf(context).height - 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search by det no, part name, material or code...',
                            prefixIcon: Icon(Icons.search_rounded, size: 18),
                            isDense: true,
                          ),
                          onChanged: (v) => setLocal(() => searchQuery = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          setLocal(() {
                            selectedCompIds.addAll(comps.map((c) => c.id));
                            selectedStdIds.addAll(stds.map((s) => s.id));
                          });
                        },
                        child: const Text('Select All'),
                      ),
                      TextButton(
                        onPressed: () {
                          setLocal(() {
                            selectedCompIds.clear();
                            selectedStdIds.clear();
                          });
                        },
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        if (comps.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              'Main Components (${comps.length})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                          ...comps.map(
                            (c) => CheckboxListTile(
                              value: selectedCompIds.contains(c.id),
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                '${c.detNo}. ${c.nameOfPart}',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${c.sectionName} | Mat: ${c.material.isEmpty ? '-' : c.material} | Qty: ${c.qty}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onChanged: (checked) {
                                setLocal(() {
                                  if (checked == true) {
                                    selectedCompIds.add(c.id);
                                  } else {
                                    selectedCompIds.remove(c.id);
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                        if (stds.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 6),
                            child: Text(
                              'Standard Parts (${stds.length})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                          ...stds.map(
                            (s) => CheckboxListTile(
                              value: selectedStdIds.contains(s.id),
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                '${s.detNo}. ${s.nameOfPart}',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                              subtitle: Text(
                                'Code: ${s.partCode} | Vendor: ${s.vendor.isEmpty ? '-' : s.vendor} | Qty: ${s.qty}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onChanged: (checked) {
                                setLocal(() {
                                  if (checked == true) {
                                    selectedStdIds.add(s.id);
                                  } else {
                                    selectedStdIds.remove(s.id);
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ],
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
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  'Apply Selected (${selectedCompIds.length + selectedStdIds.length})',
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        final existingCompById = {for (final c in _components) c.id: c};
        final customComps =
            _components.where((c) => !_baseCompIds.contains(c.id)).toList();
        _components = [
          for (final c in base.mainComponents)
            if (selectedCompIds.contains(c.id)) existingCompById[c.id] ?? c,
          ...customComps,
        ];

        final existingStdById = {for (final s in _standardItems) s.id: s};
        final customStds =
            _standardItems.where((s) => !_baseStdIds.contains(s.id)).toList();
        _standardItems = [
          for (final s in base.standardItems)
            if (selectedStdIds.contains(s.id)) existingStdById[s.id] ?? s,
          ...customStds,
        ];
      });
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _revisionController.dispose();
    super.dispose();
  }

  bool _isComponentModified(BomComponentItem item) {
    final base = widget.baseBom;
    if (base == null || !_baseCompIds.contains(item.id)) return true;
    final orig = base.mainComponents.firstWhere((c) => c.id == item.id);
    return orig.nameOfPart != item.nameOfPart ||
        orig.material != item.material ||
        orig.qty != item.qty ||
        orig.rowLength != item.rowLength ||
        orig.rowWidth != item.rowWidth ||
        orig.rowHeight != item.rowHeight ||
        orig.hardening != item.hardening ||
        orig.inventoryMaterialId != item.inventoryMaterialId;
  }

  bool _isStandardModified(BomStandardItem item) {
    final base = widget.baseBom;
    if (base == null || !_baseStdIds.contains(item.id)) return true;
    final orig = base.standardItems.firstWhere((s) => s.id == item.id);
    return orig.nameOfPart != item.nameOfPart ||
        orig.partCode != item.partCode ||
        orig.vendor != item.vendor ||
        orig.qty != item.qty ||
        orig.inventoryMaterialId != item.inventoryMaterialId;
  }

  Future<void> _openComponentEditor({BomComponentItem? existing, int? index}) async {
    final materials = ref.read(materialsStreamProvider).asData?.value ?? const <MaterialModel>[];
    final detCtrl = TextEditingController(
      text: existing?.detNo ?? '${_components.length + 1}',
    );
    final nameCtrl = TextEditingController(text: existing?.nameOfPart ?? '');
    final sectionCtrl = TextEditingController(text: existing?.sectionName ?? 'GENERAL');
    final qtyCtrl = TextEditingController(text: '${existing?.qty ?? 1}');
    final matCtrl = TextEditingController(text: existing?.material ?? '');
    final rawLCtrl = TextEditingController(text: existing?.rowLength ?? '');
    final rawWCtrl = TextEditingController(text: existing?.rowWidth ?? '');
    final rawHCtrl = TextEditingController(text: existing?.rowHeight ?? '');
    final finLCtrl = TextEditingController(text: existing?.finishLength ?? '');
    final finWCtrl = TextEditingController(text: existing?.finishWidth ?? '');
    final finHCtrl = TextEditingController(text: existing?.finishHeight ?? '');
    final htCtrl = TextEditingController(text: existing?.hardening ?? '');
    final remarkCtrl = TextEditingController(text: existing?.remark ?? '');

    String? selectedMaterialId = existing?.inventoryMaterialId;
    if (selectedMaterialId != null && !materials.any((m) => m.id == selectedMaterialId)) {
      selectedMaterialId = null;
    }

    final saved = await showDialog<BomComponentItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          return AlertDialog(
            title: Text(existing == null ? 'Add Main Component' : 'Modify Component (${existing.detNo})'),
            content: SizedBox(
              width: min(560.0, MediaQuery.sizeOf(context).width - 48),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: detCtrl,
                            decoration: const InputDecoration(labelText: 'Det No.'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(labelText: 'Part Description *'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: sectionCtrl,
                            decoration: const InputDecoration(labelText: 'Section'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: matCtrl,
                            decoration: const InputDecoration(labelText: 'Material Grade *'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 85,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Qty *'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: rawLCtrl,
                            decoration: const InputDecoration(labelText: 'Raw L'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: rawWCtrl,
                            decoration: const InputDecoration(labelText: 'Raw W'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: rawHCtrl,
                            decoration: const InputDecoration(labelText: 'Raw T/H'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: finLCtrl,
                            decoration: const InputDecoration(labelText: 'Finish L'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: finWCtrl,
                            decoration: const InputDecoration(labelText: 'Finish W'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: finHCtrl,
                            decoration: const InputDecoration(labelText: 'Finish T/H'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: htCtrl,
                            decoration: const InputDecoration(labelText: 'Heat Treat'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: remarkCtrl,
                            decoration: const InputDecoration(labelText: 'Remark / Upgrade Note'),
                          ),
                        ),
                      ],
                    ),
                    if (materials.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        initialValue: selectedMaterialId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Link Inventory Material (for Stock Analysis)',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Unlinked (match by name/code or flag new)'),
                          ),
                          ...materials.map(
                            (m) => DropdownMenuItem<String?>(
                              value: m.id,
                              child: Text('${m.sku} - ${m.name} (${m.unit})', overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        ],
                        onChanged: (val) => setLocal(() => selectedMaterialId = val),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) return;
                  final qty = max(1, int.tryParse(qtyCtrl.text.trim()) ?? 1);
                  final linked = selectedMaterialId == null
                      ? null
                      : materials.where((m) => m.id == selectedMaterialId).firstOrNull;
                  Navigator.pop(
                    ctx,
                    (existing ??
                            BomComponentItem(
                              id: 'CMP_${widget.product.id}_${DateTime.now().microsecondsSinceEpoch}',
                              detNo: detCtrl.text.trim(),
                              nameOfPart: name,
                              qty: qty,
                              material: matCtrl.text.trim(),
                            ))
                        .copyWith(
                      detNo: detCtrl.text.trim(),
                      nameOfPart: name,
                      sectionName: sectionCtrl.text.trim().isEmpty ? 'GENERAL' : sectionCtrl.text.trim(),
                      qty: qty,
                      material: matCtrl.text.trim(),
                      rowLength: rawLCtrl.text.trim(),
                      rowWidth: rawWCtrl.text.trim(),
                      rowHeight: rawHCtrl.text.trim(),
                      finishLength: finLCtrl.text.trim(),
                      finishWidth: finWCtrl.text.trim(),
                      finishHeight: finHCtrl.text.trim(),
                      hardening: htCtrl.text.trim(),
                      remark: remarkCtrl.text.trim(),
                      inventoryMaterialId: linked?.id,
                      inventoryMaterialSku: linked?.sku,
                      inventoryMaterialName: linked?.name,
                      inventoryUnit: linked?.unit,
                      inventoryUnitScale: linked?.unitScale ?? 1,
                      mappingStatus: linked != null
                          ? BomMappingStatus.manuallyMapped
                          : BomMappingStatus.unmatched,
                    ),
                  );
                },
                child: Text(existing == null ? 'Add Component' : 'Apply Changes'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != null && mounted) {
      setState(() {
        if (index != null) {
          _components[index] = saved;
        } else {
          _components.add(saved);
        }
      });
    }
  }

  Future<void> _openStandardEditor({BomStandardItem? existing, int? index}) async {
    final materials = ref.read(materialsStreamProvider).asData?.value ?? const <MaterialModel>[];
    final detCtrl = TextEditingController(
      text: existing?.detNo ?? 'S${_standardItems.length + 1}',
    );
    final nameCtrl = TextEditingController(text: existing?.nameOfPart ?? '');
    final vendorCtrl = TextEditingController(text: existing?.vendor ?? '');
    final codeCtrl = TextEditingController(text: existing?.partCode ?? '');
    final qtyCtrl = TextEditingController(text: '${existing?.qty ?? 1}');

    String? selectedMaterialId = existing?.inventoryMaterialId;
    if (selectedMaterialId != null && !materials.any((m) => m.id == selectedMaterialId)) {
      selectedMaterialId = null;
    }

    final saved = await showDialog<BomStandardItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          return AlertDialog(
            title: Text(existing == null ? 'Add Standard Part' : 'Modify Standard Part (${existing.detNo})'),
            content: SizedBox(
              width: min(480.0, MediaQuery.sizeOf(context).width - 48),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: detCtrl,
                            decoration: const InputDecoration(labelText: 'Det #'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(labelText: 'Part Name *'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: vendorCtrl,
                            decoration: const InputDecoration(labelText: 'Vendor / Brand'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: codeCtrl,
                            decoration: const InputDecoration(labelText: 'Part Code *'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 80,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Qty *'),
                          ),
                        ),
                      ],
                    ),
                    if (materials.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        initialValue: selectedMaterialId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Link Inventory Material (for Stock Analysis)',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Unlinked (match by part code or flag new)'),
                          ),
                          ...materials.map(
                            (m) => DropdownMenuItem<String?>(
                              value: m.id,
                              child: Text('${m.sku} - ${m.name} (${m.unit})', overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        ],
                        onChanged: (val) => setLocal(() => selectedMaterialId = val),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) return;
                  final qty = max(1, int.tryParse(qtyCtrl.text.trim()) ?? 1);
                  final linked = selectedMaterialId == null
                      ? null
                      : materials.where((m) => m.id == selectedMaterialId).firstOrNull;
                  Navigator.pop(
                    ctx,
                    (existing ??
                            BomStandardItem(
                              id: 'STD_${widget.product.id}_${DateTime.now().microsecondsSinceEpoch}',
                              detNo: detCtrl.text.trim(),
                              nameOfPart: name,
                              vendor: vendorCtrl.text.trim(),
                              partCode: codeCtrl.text.trim(),
                              qty: qty,
                            ))
                        .copyWith(
                      detNo: detCtrl.text.trim(),
                      nameOfPart: name,
                      vendor: vendorCtrl.text.trim(),
                      partCode: codeCtrl.text.trim(),
                      qty: qty,
                      inventoryMaterialId: linked?.id,
                      inventoryMaterialSku: linked?.sku,
                      inventoryMaterialName: linked?.name,
                      inventoryUnit: linked?.unit,
                      inventoryUnitScale: linked?.unitScale ?? 1,
                      mappingStatus: linked != null
                          ? BomMappingStatus.manuallyMapped
                          : BomMappingStatus.unmatched,
                    ),
                  );
                },
                child: Text(existing == null ? 'Add Part' : 'Apply Changes'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != null && mounted) {
      setState(() {
        if (index != null) {
          _standardItems[index] = saved;
        } else {
          _standardItems.add(saved);
        }
      });
    }
  }

  Future<void> _saveModifiedBom() async {
    if (_components.isEmpty && _standardItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one component or standard part first.')),
      );
      return;
    }

    final user = ref.read(authStateProvider).user;
    final orgId = user?.organizationId ?? '';
    if (orgId.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final base = widget.baseBom;
      final newBom = (base ??
              ProductBomModel(
                id: '',
                productId: widget.product.id,
                productCode: widget.product.partCode,
                productName: widget.product.name,
              ))
          .copyWith(
        id: '', // Always save as a new version so Original & Modified BOM are both preserved.
        revision: _revisionController.text.trim().isEmpty
            ? 'Mod V${widget.nextVersion}'
            : _revisionController.text.trim(),
        uploadedByUid: user?.uid ?? '',
        uploadedByName: user?.fullName ?? 'Admin',
        uploadedFileName: base == null
            ? 'Manual_BOM_V${widget.nextVersion}'
            : 'Modified_from_V${base.version}',
        mainComponents: _components,
        standardItems: _standardItems,
      );

      final bomId = await ref.read(bomRepositoryProvider).saveBom(
            orgId: orgId,
            productId: widget.product.id,
            bom: newBom,
            makeActive: _makeActive,
          );

      if (mounted) {
        Navigator.pop(context, bomId);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              base == null
                  ? 'Manual BOM V${widget.nextVersion} saved!'
                  : 'Modified BOM V${widget.nextVersion} saved alongside Original V${base.version}.',
            ),
            backgroundColor: Colors.green[700],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save Modified BOM: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final base = widget.baseBom;

    final sz = MediaQuery.sizeOf(context);
    final isCompact = sz.width < 700;

    final isShort = sz.height < 760 || isCompact;

    final formControls = [
      if (isCompact) ...[
        TextField(
          controller: _revisionController,
          decoration: const InputDecoration(
            labelText: 'Revision / Mod Label',
            isDense: true,
          ),
        ),
        const SizedBox(height: 6),
        CheckboxListTile(
          value: _makeActive,
          onChanged: (v) => setState(() => _makeActive = v ?? true),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: const Text(
            'Activate Modified BOM immediately (uncheck to keep Original BOM active for comparison)',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ] else
        Row(
          children: [
            SizedBox(
              width: 220,
              child: TextField(
                controller: _revisionController,
                decoration: const InputDecoration(
                  labelText: 'Revision / Mod Label',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: CheckboxListTile(
                value: _makeActive,
                onChanged: (v) => setState(() => _makeActive = v ?? true),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: const Text(
                  'Activate Modified BOM immediately (uncheck to keep Original BOM active for comparison)',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      const SizedBox(height: 8),
      if (isCompact)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TabBar(
              controller: _tabController,
              labelColor: theme.colorScheme.primary,
              unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
              indicatorColor: theme.colorScheme.primary,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Main Components (${_components.length})'),
                Tab(text: 'Standard Parts (${_standardItems.length})'),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (base != null &&
                    (base.mainComponents.isNotEmpty || base.standardItems.isNotEmpty))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.checklist_rounded, size: 16),
                    label: Text('Select from V${base.version}'),
                    onPressed: _isSaving ? null : _openBaseBomPicker,
                  ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Component'),
                  onPressed: _isSaving
                      ? null
                      : () {
                          _tabController.animateTo(0);
                          _openComponentEditor();
                        },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                  label: const Text('Add Standard Part'),
                  onPressed: _isSaving
                      ? null
                      : () {
                          _tabController.animateTo(1);
                          _openStandardEditor();
                        },
                ),
              ],
            ),
          ],
        )
      else
        Row(
          children: [
            Expanded(
              child: TabBar(
                controller: _tabController,
                labelColor: theme.colorScheme.primary,
                unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                indicatorColor: theme.colorScheme.primary,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Main Components (${_components.length})'),
                  Tab(text: 'Standard Parts (${_standardItems.length})'),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (base != null &&
                (base.mainComponents.isNotEmpty || base.standardItems.isNotEmpty)) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.checklist_rounded, size: 16),
                label: Text('Select from V${base.version}'),
                onPressed: _isSaving ? null : _openBaseBomPicker,
              ),
              const SizedBox(width: 8),
            ],
            ElevatedButton.icon(
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add Component'),
              onPressed: _isSaving
                  ? null
                  : () {
                      _tabController.animateTo(0);
                      _openComponentEditor();
                    },
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
              label: const Text('Add Standard Part'),
              onPressed: _isSaving
                  ? null
                  : () {
                      _tabController.animateTo(1);
                      _openStandardEditor();
                    },
            ),
          ],
        ),
    ];

    final tabView = TabBarView(
      controller: _tabController,
      children: [
        _buildComponentsList(theme, tokens),
        _buildStandardList(theme, tokens),
      ],
    );

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 24, vertical: isCompact ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        width: min(980.0, sz.width - (isCompact ? 20 : 48)),
        height: min(740.0, sz.height - (isCompact ? 24 : 48)),
        padding: EdgeInsets.all(isCompact ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: tokens.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.edit_note_rounded, color: theme.colorScheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        base == null
                            ? 'Create Manual BOM — ${widget.product.partCode}'
                            : 'Modify / Add BOM — ${widget.product.partCode} (From V${base.version})',
                        style: TextStyle(fontSize: isCompact ? 15 : 17, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        base == null
                            ? 'Add components & standard parts directly to track materials.'
                            : 'Saved as a new BOM revision (V${widget.nextVersion}) so both Original and Modified BOM remain viewable.',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _isSaving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isShort)
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...formControls,
                      const SizedBox(height: 8),
                      SizedBox(
                        height: max(220.0, sz.height * 0.38),
                        child: tabView,
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              ...formControls,
              const SizedBox(height: 8),
              Expanded(child: tabView),
            ],
            const Divider(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: _isSaving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_rounded, size: 16),
                  label: Text(_isSaving ? 'Saving...' : 'Save as Modified BOM V${widget.nextVersion}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isSaving ? null : _saveModifiedBom,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComponentsList(ThemeData theme, dynamic tokens) {
    if (_components.isEmpty) {
      final base = widget.baseBom;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                base == null
                    ? 'No main components yet. Click "Add Component" above.'
                    : 'Starts empty so you only include required items. Pick from V${base.version} or add new components.',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              if (base != null && base.mainComponents.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.checklist_rounded, size: 16),
                  label: Text('Select Required Items from V${base.version}'),
                  onPressed: _isSaving ? null : _openBaseBomPicker,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: _components.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final c = _components[index];
        final isNew = !_baseCompIds.contains(c.id);
        final isChanged = !isNew && _isComponentModified(c);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isNew
                  ? Colors.green
                  : (isChanged ? Colors.orange : theme.colorScheme.outline),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(c.detNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(c.nameOfPart, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        if (isNew || isChanged) ...[
                          const SizedBox(width: 6),
                          _badge(isNew ? 'NEW' : 'MODIFIED', isNew ? Colors.green : Colors.orange),
                        ],
                      ],
                    ),
                    Text(
                      '${c.sectionName} | Mat: ${c.material.isEmpty ? '-' : c.material} | Raw: ${c.rowDimensions}',
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 72,
                child: Text('Qty: ${c.qty}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Edit / Upgrade',
                onPressed: () => _openComponentEditor(existing: c, index: index),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                tooltip: 'Remove',
                onPressed: () => setState(() => _components.removeAt(index)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStandardList(ThemeData theme, dynamic tokens) {
    if (_standardItems.isEmpty) {
      final base = widget.baseBom;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                base == null
                    ? 'No standard parts yet. Click "Add Standard Part" above.'
                    : 'No standard parts selected. Pick from V${base.version} or add a new standard part.',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              if (base != null && base.standardItems.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.checklist_rounded, size: 16),
                  label: Text('Select Standard Parts from V${base.version}'),
                  onPressed: _isSaving ? null : _openBaseBomPicker,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: _standardItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final s = _standardItems[index];
        final isNew = !_baseStdIds.contains(s.id);
        final isChanged = !isNew && _isStandardModified(s);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isNew
                  ? Colors.green
                  : (isChanged ? Colors.orange : theme.colorScheme.outline),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(s.detNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(s.nameOfPart, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        if (isNew || isChanged) ...[
                          const SizedBox(width: 6),
                          _badge(isNew ? 'NEW' : 'MODIFIED', isNew ? Colors.green : Colors.orange),
                        ],
                      ],
                    ),
                    Text(
                      'Vendor: ${s.vendor.isEmpty ? '-' : s.vendor} | Code: ${s.partCode}',
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 72,
                child: Text('Qty: ${s.qty}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Edit / Upgrade',
                onPressed: () => _openStandardEditor(existing: s, index: index),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                tooltip: 'Remove',
                onPressed: () => setState(() => _standardItems.removeAt(index)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}
