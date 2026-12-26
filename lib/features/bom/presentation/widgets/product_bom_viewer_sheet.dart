import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/bom/data/models/product_bom_file_model.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/data/services/bom_export_service.dart';
import 'package:unity/features/bom/presentation/providers/bom_providers.dart';
import 'package:unity/features/bom/presentation/widgets/bom_import_dialog.dart';
import 'package:unity/features/bom/presentation/widgets/bom_mod_dialog.dart';
import 'package:unity/features/bom/presentation/widgets/bom_upgrade_analysis_tab.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Comprehensive BOM viewer, document manager & export center for a product.
class ProductBomViewerSheet extends ConsumerStatefulWidget {
  final ProductModel product;
  final String? initialBomId;

  const ProductBomViewerSheet({
    super.key,
    required this.product,
    this.initialBomId,
  });

  @override
  ConsumerState<ProductBomViewerSheet> createState() => _ProductBomViewerSheetState();
}

class _ProductBomViewerSheetState extends ConsumerState<ProductBomViewerSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _selectedSection = 'ALL';
  String? _selectedBomId;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _selectedBomId = widget.initialBomId;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openImportDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => BomImportDialog(product: widget.product),
    );
  }

  Future<void> _openModDialog({
    ProductBomModel? baseBom,
    int nextVersion = 1,
  }) async {
    final createdBomId = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BomModDialog(
        product: widget.product,
        baseBom: baseBom,
        nextVersion: nextVersion,
      ),
    );
    if (createdBomId != null && createdBomId.isNotEmpty && mounted) {
      setState(() {
        _selectedBomId = createdBomId;
        _selectedSection = 'ALL';
      });
    }
  }

  Future<void> _setActiveBom(ProductBomModel bom) async {
    final orgId = ref.read(authStateProvider).user?.organizationId ?? '';
    if (orgId.isEmpty) return;
    await ref.read(bomRepositoryProvider).setActiveBom(
          orgId: orgId,
          productId: widget.product.id,
          bomId: bom.id,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('BOM V${bom.version} (${bom.revision}) is now active.'),
          backgroundColor: Colors.green[700],
        ),
      );
    }
  }

  Future<void> _exportBom(ProductBomModel bom, bool isExcel) async {
    setState(() => _isExporting = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final authState = ref.read(authStateProvider);
      final orgId = authState.user?.organizationId ?? '';
      final user = authState.user;

      final extension = isExcel ? 'xlsx' : 'csv';
      final fileName = '${widget.product.partCode}_${widget.product.name.replaceAll(' ', '_')}_BOM_V${bom.version}.$extension';

      final bytes = isExcel
          ? BomExportService.generateBomXlsx(product: widget.product, bom: bom)
          : BomExportService.generateBomCsv(product: widget.product, bom: bom);

      // 1. Let user save to disk / prompt file save location
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Save BOM Export ($extension)',
        fileName: fileName,
        bytes: bytes,
        mimeType: isExcel
            ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            : 'text/csv',
      );

      if (savedUri == null) {
        // User cancelled save
        return;
      }

      // 2. Register export in Firestore under product's bomFiles collection
      if (orgId.isNotEmpty) {
        final repo = ref.read(bomRepositoryProvider);
        await repo.recordBomFile(
          orgId: orgId,
          productId: widget.product.id,
          fileRecord: ProductBomFileModel(
            id: '',
            productId: widget.product.id,
            bomId: bom.id,
            fileName: fileName,
            fileType: isExcel ? 'EXCEL' : 'CSV',
            storagePath: 'organizations/$orgId/products/${widget.product.id}/bom/${bom.id}/exports/$fileName',
            downloadUrl: '',
            version: bom.version,
            generatedByUid: user?.uid ?? '',
            generatedByName: user?.fullName ?? 'Admin',
            generatedAt: DateTime.now(),
            fileSize: bytes.length,
          ),
        );
      }

      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Exported $fileName successfully!'),
            backgroundColor: Colors.green[700],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Failed to export BOM: $e'),
            backgroundColor: Colors.red[700],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _deleteBom(ProductBomModel bom) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete BOM'),
        content: Text('Are you sure you want to delete BOM V${bom.version} for ${widget.product.partCode}? Historical production orders will remain intact.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final authState = ref.read(authStateProvider);
      final orgId = authState.user?.organizationId ?? '';
      if (orgId.isNotEmpty) {
        await ref.read(bomRepositoryProvider).deleteBom(
              orgId: orgId,
              productId: widget.product.id,
              bomId: bom.id,
            );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('BOM deleted successfully.')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final bomsAsync = ref.watch(productBomsStreamProvider(widget.product.id));

    final sz = MediaQuery.sizeOf(context);
    final isCompact = sz.width < 700;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 24, vertical: isCompact ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        width: min(1100.0, sz.width - (isCompact ? 16 : 48)),
        height: min(780.0, sz.height - (isCompact ? 24 : 48)),
        padding: EdgeInsets.all(isCompact ? 12 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: tokens.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.account_tree_outlined, color: theme.colorScheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Bill of Materials (BOM) — ${widget.product.partCode}',
                            style: TextStyle(fontSize: isCompact ? 15 : 18, fontWeight: FontWeight.bold),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              widget.product.name,
                              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Full engineering component hierarchy, raw materials, manufacturing stages, and inventory links.',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (!isCompact) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_note_rounded, size: 16),
                    label: const Text('Add / Modify BOM'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    ),
                    onPressed: () {
                      final boms = ref.read(productBomsStreamProvider(widget.product.id)).asData?.value ?? const <ProductBomModel>[];
                      final baseBom = boms.isEmpty
                          ? null
                          : boms.firstWhere(
                              (b) => b.id == _selectedBomId,
                              orElse: () => boms.firstWhere((b) => b.isActive, orElse: () => boms.first),
                            );
                      final nextVer = boms.fold<int>(0, (m, b) => max(m, b.version)) + 1;
                      _openModDialog(baseBom: baseBom, nextVersion: nextVer);
                    },
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.upload_file_rounded, size: 16),
                    label: const Text('Import / Replace BOM'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    ),
                    onPressed: _openImportDialog,
                  ),
                ],
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (isCompact) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_note_rounded, size: 15),
                    label: const Text('Add / Modify BOM'),
                    onPressed: () {
                      final boms = ref.read(productBomsStreamProvider(widget.product.id)).asData?.value ?? const <ProductBomModel>[];
                      final baseBom = boms.isEmpty
                          ? null
                          : boms.firstWhere(
                              (b) => b.id == _selectedBomId,
                              orElse: () => boms.firstWhere((b) => b.isActive, orElse: () => boms.first),
                            );
                      final nextVer = boms.fold<int>(0, (m, b) => max(m, b.version)) + 1;
                      _openModDialog(baseBom: baseBom, nextVersion: nextVer);
                    },
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.upload_file_rounded, size: 15),
                    label: const Text('Import / Replace BOM'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _openImportDialog,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),

            // Content
            Expanded(
              child: bomsAsync.when(
                loading: () => const LoadingWidget(message: 'Loading Bill of Materials...'),
                error: (err, _) => Center(
                  child: Text('Error loading BOM: $err', style: TextStyle(color: tokens.danger)),
                ),
                data: (boms) {
                  if (boms.isEmpty) {
                    return Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.inventory_2_outlined, size: 60, color: theme.colorScheme.outline),
                            const SizedBox(height: 16),
                            const Text(
                              'No BOM Registered for this Product',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Upload the Tool/Die BOM Excel sheet to enable component inventory tracking.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                ElevatedButton.icon(
                                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                                  label: const Text('Upload BOM Excel'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: theme.colorScheme.primary,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _openImportDialog,
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                                  label: const Text('Create Manual / Mod BOM'),
                                  onPressed: () => _openModDialog(baseBom: null, nextVersion: 1),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final activeBom = boms.firstWhere((b) => b.isActive, orElse: () => boms.first);
                  final currentBom = _selectedBomId == null
                      ? activeBom
                      : boms.firstWhere((b) => b.id == _selectedBomId, orElse: () => activeBom);
                  final nextVersion = boms.fold<int>(0, (m, b) => max(m, b.version)) + 1;

                  final tabBar = TabBar(
                    controller: _tabController,
                    labelColor: theme.colorScheme.primary,
                    unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                    indicatorColor: theme.colorScheme.primary,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(text: 'Main Components (${currentBom.mainComponents.length})'),
                      Tab(text: 'Standard Parts & Off-The-Shelf (${currentBom.standardItems.length})'),
                      const Tab(text: 'Upgrade & Material Analysis'),
                      const Tab(text: 'Exported BOM Files'),
                    ],
                  );
                  final tabBarView = TabBarView(
                    controller: _tabController,
                    children: [
                      _buildComponentsTable(currentBom, theme, tokens),
                      _buildStandardItemsTable(currentBom, theme, tokens),
                      BomUpgradeAnalysisTab(
                        boms: boms,
                        currentBom: currentBom,
                        onOpenModDialog: () => _openModDialog(
                          baseBom: currentBom,
                          nextVersion: nextVersion,
                        ),
                      ),
                      _buildFilesTab(currentBom, theme, tokens),
                    ],
                  );

                  if (isCompact || sz.height < 760) {
                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeaderBanner(currentBom, boms, nextVersion, theme, tokens),
                          _buildColorLegendStrip(currentBom, theme),
                          const SizedBox(height: 8),
                          tabBar,
                          const SizedBox(height: 8),
                          SizedBox(
                            height: max(280.0, sz.height * 0.5),
                            child: tabBarView,
                          ),
                        ],
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Active / Selected BOM Banner & Version Switcher
                      _buildHeaderBanner(currentBom, boms, nextVersion, theme, tokens),
                      _buildColorLegendStrip(currentBom, theme),
                      const SizedBox(height: 8),
                      tabBar,
                      const SizedBox(height: 8),
                      Expanded(child: tabBarView),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBanner(
    ProductBomModel activeBom,
    List<ProductBomModel> allVersions,
    int nextVersion,
    ThemeData theme,
    dynamic tokens,
  ) {
    final isCompact = MediaQuery.sizeOf(context).width < 700;
    final infoBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: (activeBom.isActive ? Colors.green : Colors.orange).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                activeBom.isActive
                    ? 'ACTIVE V${activeBom.version}'
                    : 'MOD / VERSION V${activeBom.version}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: activeBom.isActive ? Colors.green[800] : Colors.orange[900],
                ),
              ),
            ),
            if (allVersions.length > 1)
              SizedBox(
                width: min(210.0, MediaQuery.sizeOf(context).width - 80),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: activeBom.id,
                    isDense: true,
                    isExpanded: true,
                    items: allVersions
                        .map(
                          (v) => DropdownMenuItem<String>(
                            value: v.id,
                            child: Text(
                              'V${v.version} (${v.revision})${v.isActive ? ' • Active' : ''}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          _selectedBomId = val;
                          _selectedSection = 'ALL';
                        });
                      }
                    },
                  ),
                ),
              ),
            if (!activeBom.isActive)
              TextButton(
                onPressed: () => _setActiveBom(activeBom),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Set Active', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            Text(
              'Tool: ${activeBom.toolName.isNotEmpty ? activeBom.toolName : activeBom.toolNo}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (activeBom.customer.isNotEmpty) 'Cust: ${activeBom.customer}',
            if (activeBom.project.isNotEmpty) 'Project: ${activeBom.project}',
            if (activeBom.toolSize.isNotEmpty) 'Tool Size: ${activeBom.toolSize}',
            if (activeBom.materialSheet.isNotEmpty) 'Sheet: ${activeBom.materialSheet} (${activeBom.materialThickness})',
            if (activeBom.designedBy.isNotEmpty) 'Designer: ${activeBom.designedBy}',
            if (activeBom.checkedBy.isNotEmpty) 'Checked: ${activeBom.checkedBy}',
            if (activeBom.dieMaker.isNotEmpty) 'Die Maker: ${activeBom.dieMaker}',
          ].join(' | '),
          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actionsWrap = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_note_rounded, size: 14),
          label: const Text('Modify / Add'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          onPressed: () => _openModDialog(baseBom: activeBom, nextVersion: nextVersion),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.table_view_rounded, size: 14),
          label: const Text('Export Excel (.xlsx)'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          onPressed: _isExporting ? null : () => _exportBom(activeBom, true),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.text_snippet_outlined, size: 14),
          label: const Text('Export CSV (.csv)'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          onPressed: _isExporting ? null : () => _exportBom(activeBom, false),
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 18),
          tooltip: 'Delete BOM Version',
          onPressed: () => _deleteBom(activeBom),
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 16, vertical: isCompact ? 10 : 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: isCompact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoBlock,
                const SizedBox(height: 8),
                actionsWrap,
              ],
            )
          : Row(
              children: [
                Expanded(child: infoBlock),
                const SizedBox(width: 12),
                actionsWrap,
              ],
            ),
    );
  }

  Widget _buildColorLegendStrip(ProductBomModel bom, ThemeData theme) {
    final legendEntries = <String, String>{...bom.colorLegend};
    for (final c in bom.mainComponents) {
      for (final hex in c.cellColors.values) {
        legendEntries.putIfAbsent(hex.toUpperCase(), () => bom.describeCellColor(hex));
      }
    }
    if (legendEntries.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Cell Finish / Color Legend:',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          ...legendEntries.entries.map((entry) {
            final bg = _parseHexColor(entry.key) ?? Colors.grey;
            return Tooltip(
              message: '${entry.value} (${entry.key})',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.black26),
                ),
                child: Text(
                  entry.value,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: _contrastTextColor(bg),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildComponentsTable(ProductBomModel bom, ThemeData theme, dynamic tokens) {
    // Collect distinct sections from mainComponents
    final mainSections = bom.mainComponents.map((c) => c.sectionName).toSet().toList();

    // Reorder sections: insert 'STD BOM' directly before 'OTHER ITEM' (or other non-casting/non-insert sections)
    final orderedSections = <String>[];
    bool stdBomInserted = false;

    for (final sec in mainSections) {
      if (!stdBomInserted && (sec.toUpperCase().contains('OTHER') || sec.toUpperCase().contains('MISC'))) {
        if (bom.standardItems.isNotEmpty) {
          orderedSections.add('STD BOM');
          stdBomInserted = true;
        }
      }
      orderedSections.add(sec);
    }
    if (!stdBomInserted && bom.standardItems.isNotEmpty) {
      orderedSections.add('STD BOM');
    }

    final sections = ['ALL', ...orderedSections];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sections.length > 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: sections.map((sec) {
                  final isSelected = _selectedSection == sec;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(
                        sec == 'STD BOM' ? 'STD BOM (${bom.standardItems.length})' : sec,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _selectedSection = sec),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        Expanded(
          child: _selectedSection == 'STD BOM'
              ? _buildStandardItemsTable(bom, theme, tokens)
              : _buildMainTableRows(bom, theme, tokens),
        ),
      ],
    );
  }

  Color? _parseHexColor(String? hex) {
    if (hex == null || hex.trim().isEmpty) return null;
    var clean = hex.trim().toUpperCase();
    if (clean.startsWith('#')) clean = clean.substring(1);
    if (clean.length == 6) clean = 'FF$clean';
    if (clean.length != 8) return null;
    final parsed = int.tryParse(clean, radix: 16);
    return parsed != null ? Color(parsed) : null;
  }

  Color _contrastTextColor(Color bg) {
    return bg.computeLuminance() > 0.42 ? Colors.black87 : Colors.white;
  }

  Widget _buildColoredCell({
    required ProductBomModel bom,
    required String text,
    required String? hexColor,
    TextStyle? style,
    Widget? subtitle,
  }) {
    final bg = _parseHexColor(hexColor);
    final content = subtitle == null
        ? Text(
            text,
            style: bg != null
                ? (style ?? const TextStyle(fontSize: 11)).copyWith(
                    color: _contrastTextColor(bg),
                    fontWeight: FontWeight.w700,
                  )
                : style,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                text,
                style: bg != null
                    ? (style ?? const TextStyle(fontSize: 12)).copyWith(
                        color: _contrastTextColor(bg),
                        fontWeight: FontWeight.w700,
                      )
                    : style,
              ),
              subtitle,
            ],
          );

    if (bg == null || hexColor == null) return content;

    final meaning = bom.describeCellColor(hexColor);
    return Tooltip(
      message: '$meaning ($text)',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.black26, width: 0.6),
        ),
        child: content,
      ),
    );
  }

  Widget _buildColoredDimensionsCell(
    ProductBomModel bom,
    List<({String axis, String val, String? hex})> dims,
  ) {
    final nonEmpty = dims.where((d) => d.val.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      return const Text('-', style: TextStyle(fontSize: 11));
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < nonEmpty.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: Text('×', style: TextStyle(fontSize: 11)),
            ),
          () {
            final d = nonEmpty[i];
            final bg = _parseHexColor(d.hex);
            if (bg == null || d.hex == null) {
              return Text(d.val, style: const TextStyle(fontSize: 11));
            }
            final meaning = bom.describeCellColor(d.hex!);
            return Tooltip(
              message: '$meaning (${d.axis}: ${d.val})',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.black26, width: 0.6),
                ),
                child: Text(
                  d.val,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _contrastTextColor(bg),
                  ),
                ),
              ),
            );
          }(),
        ],
      ],
    );
  }

  Widget _buildMainTableRows(ProductBomModel bom, ThemeData theme, dynamic tokens) {
    final filtered = _selectedSection == 'ALL'
        ? bom.mainComponents
        : bom.mainComponents.where((c) => c.sectionName == _selectedSection).toList();

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 36,
          dataRowMinHeight: 38,
          dataRowMaxHeight: 46,
          columnSpacing: 14,
          columns: const [
            DataColumn(label: Text('Detail No.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Description', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Material', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Heat Treat', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Raw Size (L×W×T)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Spare', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Weight', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Final Size (L×W×T)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Remark', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
          rows: filtered.map((c) {
            final List<String> procs = [];
            if (c.millingGrinding.isNotEmpty) procs.add('Mill');
            if (c.vmc.isNotEmpty) procs.add('VMC');
            if (c.wireCut.isNotEmpty) procs.add('WireCut');
            if (c.jigBoring.isNotEmpty) procs.add('Jig');
            final remarkDisplay = c.remark.isNotEmpty
                ? c.remark
                : (procs.isNotEmpty ? procs.join(', ') : '-');

            return DataRow(
              cells: [
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.detNo,
                    hexColor: c.cellColors['detNo'],
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.nameOfPart,
                    hexColor: c.cellColors['nameOfPart'],
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                    subtitle: c.sectionName.isNotEmpty
                        ? Text(c.sectionName, style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant))
                        : null,
                  ),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.material.isNotEmpty ? c.material : '-',
                    hexColor: c.cellColors['material'],
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.hardening.isNotEmpty ? c.hardening : '-',
                    hexColor: c.cellColors['hardening'],
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                DataCell(
                  _buildColoredDimensionsCell(bom, [
                    (axis: 'Raw L', val: c.rowLength, hex: c.cellColors['rowLength']),
                    (axis: 'Raw W', val: c.rowWidth, hex: c.cellColors['rowWidth']),
                    (axis: 'Raw T', val: c.rowHeight, hex: c.cellColors['rowHeight']),
                  ]),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.qty.toString(),
                    hexColor: c.cellColors['qty'],
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.spareQty.isNotEmpty ? c.spareQty : '-',
                    hexColor: c.cellColors['spareQty'],
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: c.weight.isNotEmpty ? c.weight : '-',
                    hexColor: c.cellColors['weight'],
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                DataCell(
                  _buildColoredDimensionsCell(bom, [
                    (axis: 'Final L', val: c.finishLength, hex: c.cellColors['finishLength']),
                    (axis: 'Final W', val: c.finishWidth, hex: c.cellColors['finishWidth']),
                    (axis: 'Final T', val: c.finishHeight, hex: c.cellColors['finishHeight']),
                  ]),
                ),
                DataCell(
                  _buildColoredCell(
                    bom: bom,
                    text: remarkDisplay,
                    hexColor: c.cellColors['remark'],
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildStandardItemsTable(ProductBomModel bom, ThemeData theme, dynamic tokens) {
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 36,
          dataRowMinHeight: 38,
          dataRowMaxHeight: 46,
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Det #', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Part Name', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Vendor / Brand', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Part Code', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            DataColumn(label: Text('Inventory Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ],
          rows: bom.standardItems.map((s) {
            return DataRow(
              cells: [
                DataCell(Text(s.detNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                DataCell(Text(s.nameOfPart, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                DataCell(Text(s.vendor.isNotEmpty ? s.vendor : '-', style: const TextStyle(fontSize: 12))),
                DataCell(Text(s.partCode, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
                DataCell(Text(s.qty.toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                DataCell(
                  s.isMapped
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_rounded, color: Colors.green[700], size: 14),
                            const SizedBox(width: 4),
                            Text(
                              s.inventoryMaterialSku ?? 'Mapped',
                              style: TextStyle(fontSize: 11, color: Colors.green[800], fontWeight: FontWeight.bold),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.warning_amber_rounded, color: Colors.orange[800], size: 14),
                            const SizedBox(width: 4),
                            Text('Unmapped', style: TextStyle(fontSize: 11, color: Colors.orange[800])),
                          ],
                        ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildFilesTab(ProductBomModel bom, ThemeData theme, dynamic tokens) {
    final filesAsync = ref.watch(productBomFilesStreamProvider(widget.product.id));

    return filesAsync.when(
      loading: () => const LoadingWidget(message: 'Loading exported BOM files...'),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (files) {
        if (files.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.folder_open_outlined, size: 48, color: theme.colorScheme.outline),
                const SizedBox(height: 12),
                const Text('No Exported BOM Files Yet', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('Export this BOM to Excel or CSV above to register and download historical files.',
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: files.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final f = files[index];
            final isXls = f.fileType == 'EXCEL';

            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.colorScheme.outline),
              ),
              child: Row(
                children: [
                  Icon(
                    isXls ? Icons.table_chart_rounded : Icons.text_snippet_rounded,
                    color: isXls ? Colors.green[700] : Colors.blue[700],
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.fileName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 2),
                        Text(
                          'Size: ${f.formattedFileSize} | Version: V${f.version} | Exported by ${f.generatedByName} on ${f.generatedAt.toString().split('.').first}',
                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.download_rounded, size: 18),
                    tooltip: 'Download Again',
                    onPressed: () => _exportBom(bom, isXls),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                    tooltip: 'Delete File Record',
                    onPressed: () async {
                      final authState = ref.read(authStateProvider);
                      final orgId = authState.user?.organizationId ?? '';
                      if (orgId.isNotEmpty) {
                        await ref.read(bomRepositoryProvider).deleteBomFile(
                              orgId: orgId,
                              productId: widget.product.id,
                              fileId: f.id,
                            );
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
