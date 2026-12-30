import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/responsive/unity_date_range_dialog.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/empty_state.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/billing/data/services/invoice_number_service.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/product_report_builder.dart';
import 'package:unity/features/reports/data/product_report_export_service.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';

/// Product-Wise & All-Products Report Builder with multi-sheet Excel (.xlsx) and CSV export.
class ProductReportScreen extends ConsumerStatefulWidget {
  final ProductModel? initialProduct;

  const ProductReportScreen({super.key, this.initialProduct});

  @override
  ConsumerState<ProductReportScreen> createState() => _ProductReportScreenState();
}

class _ProductReportScreenState extends ConsumerState<ProductReportScreen> {
  bool _isAllProductsMode = false;
  ProductModel? _selectedProduct;
  bool _includeModifications = true;
  String _datePreset = 'ALL'; // 'ALL', 'THIS_MONTH', 'FY', 'CUSTOM'
  DateTime? _startDate;
  DateTime? _endDate;

  late Set<ProductReportSection> _selectedSections;

  bool _isLoadingPreview = false;
  bool _isExporting = false;
  String? _errorMessage;
  ProductReportData? _singlePreview;
  List<ProductAllSummaryRow>? _allPreview;

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.initialProduct;
    _selectedSections = Set<ProductReportSection>.from(ProductReportSection.values);

    if (widget.initialProduct != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPreview();
      });
    }
  }

  void _applyDatePreset(String preset) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (preset == 'ALL') {
      setState(() {
        _datePreset = 'ALL';
        _startDate = null;
        _endDate = null;
        _singlePreview = null;
        _allPreview = null;
      });
    } else if (preset == 'THIS_MONTH') {
      setState(() {
        _datePreset = 'THIS_MONTH';
        _startDate = DateTime(now.year, now.month, 1);
        _endDate = today;
        _singlePreview = null;
        _allPreview = null;
      });
    } else if (preset == 'FY') {
      final fyStartYear = now.month >= 4 ? now.year : now.year - 1;
      setState(() {
        _datePreset = 'FY';
        _startDate = DateTime(fyStartYear, 4, 1);
        _endDate = DateTime(fyStartYear + 1, 3, 31);
        _singlePreview = null;
        _allPreview = null;
      });
    } else if (preset == 'CUSTOM') {
      final result = await UnityDateRangeDialog.show(
        context,
        initialStart: _startDate,
        initialEnd: _endDate,
      );
      if (result == null || !mounted) return;
      setState(() {
        if (result.cleared || result.range == null) {
          _datePreset = 'ALL';
          _startDate = null;
          _endDate = null;
        } else {
          _datePreset = 'CUSTOM';
          _startDate = result.range!.start;
          _endDate = result.range!.end;
        }
        _singlePreview = null;
        _allPreview = null;
      });
    }
  }

  Set<ProductReportSection> _effectiveSections(bool isAdmin) {
    final filtered = Set<ProductReportSection>.from(_selectedSections);
    if (!isAdmin) {
      filtered.remove(ProductReportSection.jobworkPos);
      filtered.remove(ProductReportSection.invoices);
    }
    if (filtered.isEmpty) {
      filtered.add(ProductReportSection.summary);
    }
    return filtered;
  }

  Future<void> _pickProductDialog(List<ProductModel> products) async {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final searchCtrl = TextEditingController();

    final picked = await showDialog<ProductModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final query = searchCtrl.text.trim().toLowerCase();
          final matches = products.where((p) {
            if (query.isEmpty) return true;
            return p.partCode.toLowerCase().contains(query) ||
                p.name.toLowerCase().contains(query) ||
                p.drawingNumber.toLowerCase().contains(query) ||
                p.customerReference.toLowerCase().contains(query);
          }).toList();

          return AlertDialog(
            backgroundColor: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.outline),
            ),
            title: const Text('Select Product'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(ctx).width - 80).clamp(240.0, 460.0),
              height: (MediaQuery.sizeOf(ctx).height * 0.55).clamp(260.0, 420.0),
              child: Column(
                children: [
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Search part code, name, drawing #...',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: matches.isEmpty
                        ? Center(
                            child: Text(
                              'No matching products.',
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          )
                        : ListView.separated(
                            itemCount: matches.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (_, index) {
                              final p = matches[index];
                              final isSelected = _selectedProduct?.id == p.id;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                title: Text(
                                  p.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  '${p.partCode}${p.drawingNumber.isNotEmpty ? ' • DWG: ${p.drawingNumber}' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: p.hasBom
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: tokens.primarySoft,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'BOM V${p.bomVersion}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      )
                                    : null,
                                onTap: () => Navigator.pop(ctx, p),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );

    searchCtrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _selectedProduct = picked;
        _singlePreview = null;
        _errorMessage = null;
      });
      await _loadPreview();
    }
  }

  Future<void> _loadPreview() async {
    final user = ref.read(authStateProvider).user;
    final orgId = user?.organizationId ?? '';
    final isAdmin = user?.role.isAdmin == true;
    if (orgId.isEmpty) {
      setState(() => _errorMessage = 'Organization ID is missing.');
      return;
    }

    if (!_isAllProductsMode && _selectedProduct == null) {
      setState(() => _errorMessage = 'Please select a product first.');
      return;
    }

    final products = ref.read(productsStreamProvider).value ?? const <ProductModel>[];
    final repo = ref.read(productReportRepositoryProvider);

    setState(() {
      _isLoadingPreview = true;
      _errorMessage = null;
    });

    try {
      if (_isAllProductsMode) {
        final summaryRows = await repo.loadAllProductsSummary(
          orgId: orgId,
          products: products,
          isAdmin: isAdmin,
          startDate: _startDate,
          endDate: _endDate,
          includeModifications: _includeModifications,
        );
        if (!mounted) return;
        setState(() {
          _allPreview = summaryRows;
          _singlePreview = null;
        });
      } else {
        final data = await repo.loadSingleProductReport(
          orgId: orgId,
          product: _selectedProduct!,
          isAdmin: isAdmin,
          sections: _effectiveSections(isAdmin),
          startDate: _startDate,
          endDate: _endDate,
          includeModifications: _includeModifications,
        );
        if (!mounted) return;
        setState(() {
          _singlePreview = data;
          _allPreview = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Failed to load report data: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingPreview = false);
      }
    }
  }

  Future<void> _exportReport({required bool isExcel}) async {
    final messenger = ScaffoldMessenger.of(context);
    final tokens = context.adminTokens;
    final user = ref.read(authStateProvider).user;
    final orgId = user?.organizationId ?? '';
    final isAdmin = user?.role.isAdmin == true;
    final repo = ref.read(productReportRepositoryProvider);

    if (orgId.isEmpty) return;

    if (_isAllProductsMode && _allPreview == null) {
      await _loadPreview();
    } else if (!_isAllProductsMode && _singlePreview == null) {
      await _loadPreview();
    }

    if (!mounted) return;
    if (_errorMessage != null) return;

    final sections = _effectiveSections(isAdmin);

    setState(() => _isExporting = true);
    try {
      final bytes = _isAllProductsMode
          ? (isExcel
              ? ProductReportExportService.generateAllProductsXlsx(
                  _allPreview ?? const [],
                  startDate: _startDate,
                  endDate: _endDate,
                  includeModifications: _includeModifications,
                )
              : ProductReportExportService.generateAllProductsCsv(
                  _allPreview ?? const [],
                  startDate: _startDate,
                  endDate: _endDate,
                  includeModifications: _includeModifications,
                ))
          : (isExcel
              ? ProductReportExportService.generateSingleProductXlsx(
                  _singlePreview!,
                  sections,
                )
              : ProductReportExportService.generateSingleProductCsv(
                  _singlePreview!,
                  sections,
                ));

      final fileName = ProductReportExportService.buildFilename(
        partCode: _selectedProduct?.partCode,
        isExcel: isExcel,
        isAllProducts: _isAllProductsMode,
      );

      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Product Report (${isExcel ? 'Excel' : 'CSV'})',
        fileName: fileName,
        bytes: bytes,
        mimeType: isExcel
            ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            : 'text/csv',
      );

      if (saved == null) return;

      final recordCount = _isAllProductsMode
          ? (_allPreview?.length ?? 0)
          : (_singlePreview!.orders.length +
              _singlePreview!.stageRows.length +
              _singlePreview!.materialTransactions.length +
              _singlePreview!.jobworkPos.length +
              _singlePreview!.invoiceLines.length +
              _singlePreview!.queries.length);

      await repo.logExportAudit(
        orgId: orgId,
        actorUid: user?.uid ?? '',
        actorName: user?.fullName ?? 'Admin',
        reportScope: _isAllProductsMode
            ? 'ALL_PRODUCTS'
            : '${_selectedProduct!.partCode} (${_selectedProduct!.id})',
        format: isExcel ? 'XLSX' : 'CSV',
        startDate: _startDate,
        endDate: _endDate,
        includeModifications: _includeModifications,
        recordCount: recordCount,
      );

      messenger.showSnackBar(
        SnackBar(
          content: Text('Exported $fileName successfully!'),
          backgroundColor: tokens.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to export report: $e'),
          backgroundColor: tokens.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  String _dateRangeLabel() {
    if (_startDate == null && _endDate == null) return 'All Time';
    final s = _startDate != null ? FactoryDateUtils.formatFactoryDate(_startDate!) : 'Start';
    final e = _endDate != null ? FactoryDateUtils.formatFactoryDate(_endDate!) : 'Today';
    return '$s – $e';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final user = ref.watch(authStateProvider).user;
    final isAdmin = user?.role.isAdmin == true;
    final productsAsync = ref.watch(productsStreamProvider);
    final products = productsAsync.value ?? const <ProductModel>[];
    final fyLabel = 'FY ${InvoiceNumberService.getFinancialYear()}';

    final availableSections = ProductReportSection.values
        .where((s) => isAdmin || (s != ProductReportSection.jobworkPos && s != ProductReportSection.invoices))
        .toList();

    final canExport = !_isExporting &&
        !_isLoadingPreview &&
        (_isAllProductsMode ? products.isNotEmpty : _selectedProduct != null);

    final isWide = MediaQuery.sizeOf(context).width >= 680;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Product-Wise Report & Export'),
        actions: [
          if (canExport && isWide) ...[
            TextButton.icon(
              onPressed: () => _exportReport(isExcel: false),
              icon: const Icon(Icons.table_chart_outlined, size: 18),
              label: const Text('CSV'),
            ),
            const SizedBox(width: 4),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ElevatedButton.icon(
                onPressed: () => _exportReport(isExcel: true),
                icon: _isExporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export Excel'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ],
      ),
      body: productsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading product catalog...'),
        error: (err, _) => Center(
          child: Text('Failed to load products: $err', style: TextStyle(color: tokens.danger)),
        ),
        data: (_) {
          if (products.isEmpty && widget.initialProduct == null) {
            return const EmptyStateWidget(
              icon: Icons.category_outlined,
              title: 'No products found',
              description: 'Add products in the Product Catalog before generating product-wise reports.',
            );
          }

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // 1. Report Configuration Card
              Material(
                color: theme.colorScheme.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: theme.colorScheme.outline),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Report Configuration',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Mode Toggle
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(
                          value: false,
                          label: Text('Single Product'),
                          icon: Icon(Icons.inventory_2_outlined, size: 16),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: Text('All Products Summary'),
                          icon: Icon(Icons.grid_view_rounded, size: 16),
                        ),
                      ],
                      selected: {_isAllProductsMode},
                      onSelectionChanged: (selection) {
                        setState(() {
                          _isAllProductsMode = selection.first;
                          _errorMessage = null;
                          _singlePreview = null;
                          _allPreview = null;
                        });
                      },
                    ),
                    const SizedBox(height: 14),

                    // Product Selector (Single Product Mode)
                    if (!_isAllProductsMode) ...[
                      InkWell(
                        onTap: () => _pickProductDialog(products),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: theme.colorScheme.outline),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.category_rounded, color: theme.colorScheme.primary, size: 20),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _selectedProduct == null
                                    ? Text(
                                        'Choose a product to analyze & export...',
                                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                                      )
                                    : Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _selectedProduct!.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: theme.colorScheme.onSurface,
                                            ),
                                          ),
                                          Text(
                                            '${_selectedProduct!.partCode}'
                                            '${_selectedProduct!.drawingNumber.isNotEmpty ? ' • DWG: ${_selectedProduct!.drawingNumber}' : ''}'
                                            ' • ${_selectedProduct!.revision}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: theme.colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              const Icon(Icons.arrow_drop_down_rounded),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Date Range Presets
                    Text(
                      'Date Range: ${_dateRangeLabel()}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All Time'),
                          selected: _datePreset == 'ALL',
                          onSelected: (_) => _applyDatePreset('ALL'),
                        ),
                        ChoiceChip(
                          label: const Text('This Month'),
                          selected: _datePreset == 'THIS_MONTH',
                          onSelected: (_) => _applyDatePreset('THIS_MONTH'),
                        ),
                        ChoiceChip(
                          label: Text(fyLabel),
                          selected: _datePreset == 'FY',
                          onSelected: (_) => _applyDatePreset('FY'),
                        ),
                        ChoiceChip(
                          avatar: const Icon(Icons.calendar_today_rounded, size: 14),
                          label: const Text('Custom Range'),
                          selected: _datePreset == 'CUSTOM',
                          onSelected: (_) => _applyDatePreset('CUSTOM'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Modifications Toggle
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Include Modifications (- Mod N)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Group modification work orders (e.g. BRACKET1 - Mod 1) under the base product.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _includeModifications,
                      onChanged: (val) {
                        setState(() {
                          _includeModifications = val;
                          _singlePreview = null;
                          _allPreview = null;
                        });
                      },
                    ),

                    // Sections Selector (Single Product Mode)
                    if (!_isAllProductsMode) ...[
                      const Divider(height: 20),
                      Text(
                        'Sheets / Sections to Include',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: availableSections.map((section) {
                          final selected = _selectedSections.contains(section);
                          return FilterChip(
                            label: Text(section.label),
                            selected: selected,
                            onSelected: (isSelected) {
                              setState(() {
                                if (isSelected) {
                                  _selectedSections.add(section);
                                } else if (_selectedSections.length > 1) {
                                  _selectedSections.remove(section);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Action Buttons
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isLoadingPreview ? null : _loadPreview,
                          icon: _isLoadingPreview
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.analytics_outlined, size: 18),
                          label: Text(_isLoadingPreview ? 'Loading...' : 'Load Preview'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: canExport ? () => _exportReport(isExcel: true) : null,
                          icon: const Icon(Icons.grid_on_rounded, size: 18),
                          label: const Text('Download Excel (.xlsx)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: canExport ? () => _exportReport(isExcel: false) : null,
                          icon: const Icon(Icons.table_chart_outlined, size: 18),
                          label: const Text('Download CSV (.csv)'),
                        ),
                      ],
                    ),

                    if (_errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(_errorMessage!, style: TextStyle(color: tokens.danger, fontSize: 13)),
                    ],
                  ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // 2. Preview Section
              if (_isLoadingPreview)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: LoadingWidget(message: 'Gathering orders, stages, BOM, POs & invoices...'),
                )
              else if (!_isAllProductsMode && _singlePreview != null)
                _SingleProductPreview(data: _singlePreview!, isAdmin: isAdmin)
              else if (_isAllProductsMode && _allPreview != null)
                _AllProductsPreview(rows: _allPreview!, isAdmin: isAdmin)
              else
                Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.colorScheme.outline),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 40,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Select a product (or All Products) and tap Load Preview',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Export fetches fresh, unbounded records directly from Firestore.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SingleProductPreview extends StatelessWidget {
  final ProductReportData data;
  final bool isAdmin;

  const _SingleProductPreview({required this.data, required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

    final kpis = [
      ('Work Orders', '${data.totalOrders}', '${data.modificationOrdersCount} mods • ${data.completedOrdersCount} done', theme.colorScheme.primary),
      ('Output Qty', '${data.totalCompletedQty.toInt()} / ${data.totalTargetQty.toInt()}', data.product.unit, tokens.info),
      ('Stages', '${data.stageRows.length}', '${data.overdueStagesCount} overdue • ${data.reworkStagesCount} rework', data.overdueStagesCount > 0 ? tokens.danger : tokens.success),
      ('Materials Used', '${data.materialTransactions.length}', 'Ledger entries', tokens.warning),
      if (isAdmin) ('Jobwork Spend', '₹${data.totalJobworkSpend.toStringAsFixed(0)}', '${data.jobworkPos.length} POs', theme.colorScheme.primary),
      if (isAdmin) ('Billed Revenue', '₹${data.totalBilledAmount.toStringAsFixed(0)}', '${data.invoiceLines.length} lines', tokens.success),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Preview: ${data.product.partCode} — ${data.product.name}',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900 ? 3 : (constraints.maxWidth >= 520 ? 2 : 1);
            const spacing = 10.0;
            final cardWidth = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: kpis.map((k) {
                return SizedBox(
                  width: cardWidth,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 88),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: theme.colorScheme.outline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            k.$1,
                            style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              k.$2,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: k.$4,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                              maxLines: 1,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            k.$3,
                            style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              Text('BOM Items: ${data.activeBom?.totalItemsCount ?? 0}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Work Orders: ${data.orders.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Stage Rows: ${data.stageRows.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Material Entries: ${data.materialTransactions.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (isAdmin) Text('Jobwork POs: ${data.jobworkPos.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (isAdmin) Text('Invoice Lines: ${data.invoiceLines.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Open Tickets: ${data.openQueriesCount}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}

class _AllProductsPreview extends StatelessWidget {
  final List<ProductAllSummaryRow> rows;
  final bool isAdmin;

  const _AllProductsPreview({required this.rows, required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'All Products Preview (${rows.length} products)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: TextStyle(fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
              columns: [
                const DataColumn(label: Text('Part Code')),
                const DataColumn(label: Text('Product Name')),
                const DataColumn(label: Text('Orders'), numeric: true),
                const DataColumn(label: Text('Completed'), numeric: true),
                const DataColumn(label: Text('Overdue'), numeric: true),
                if (isAdmin) const DataColumn(label: Text('Jobwork (₹)'), numeric: true),
                if (isAdmin) const DataColumn(label: Text('Billed (₹)'), numeric: true),
                const DataColumn(label: Text('Issues'), numeric: true),
              ],
              rows: rows.map((r) {
                return DataRow(cells: [
                  DataCell(Text(r.product.partCode)),
                  DataCell(Text(r.product.name)),
                  DataCell(Text('${r.ordersCount}${r.modOrdersCount > 0 ? ' (${r.modOrdersCount} mod)' : ''}')),
                  DataCell(Text('${r.completedQty.toInt()} / ${r.targetQty.toInt()}')),
                  DataCell(
                    Text(
                      '${r.overdueStagesCount}',
                      style: TextStyle(color: r.overdueStagesCount > 0 ? tokens.danger : null),
                    ),
                  ),
                  if (isAdmin) DataCell(Text(r.jobworkSpend.toStringAsFixed(0))),
                  if (isAdmin) DataCell(Text(r.billedAmount.toStringAsFixed(0))),
                  DataCell(Text('${r.openIssuesCount}')),
                ]);
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
