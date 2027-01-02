import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/admin_page_header.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/empty_state.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/status_chip.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/inventory/presentation/screens/add_material_screen.dart';
import 'package:unity/features/inventory/presentation/screens/low_stock_screen.dart';
import 'package:unity/features/inventory/presentation/screens/product_boms_tab.dart';
import 'package:unity/features/inventory/presentation/screens/stock_history_screen.dart';

/// Comprehensive Inventory & Stock Management Portal for Manufacturing.
/// Backed by real-time Stock Balances and Authoritative Immutable Transaction Ledger.
///
/// When [isEmployeeMode] is true (or the signed-in user is a delegated employee),
/// only the Materials & Stock workflow (Add/Edit, Issue, Receive) is exposed.
class InventoryScreen extends ConsumerStatefulWidget {
  final bool isEmployeeMode;

  const InventoryScreen({super.key, this.isEmployeeMode = false});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _selectedCategory = 'ALL';
  String _selectedHardwareSubCategory = 'ALL';

  final List<String> _categories = [
    'ALL',
    'RAW_MATERIAL',
    'SHEET_METAL',
    'HARDWARE',
    'FASTENER',
    'CONSUMABLE',
    'PACKAGING',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showQuickTransactionDialog(BuildContext context, StockBalanceModel balance, bool isReceipt) {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final user = ref.read(authStateProvider).user;
    final orgId = user?.organizationId;
    if (orgId == null || orgId.isEmpty) return;

    final qtyController = TextEditingController(text: isReceipt ? '50' : '10');
    final refController = TextEditingController();
    final notesController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.colorScheme.outline),
        ),
        title: Text(
          isReceipt ? 'Receive Stock (GRN)' : 'Issue Material to Floor',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: min(420.0, MediaQuery.sizeOf(context).width - 32),
          ),
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${balance.materialName} (${balance.materialSku})',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: theme.colorScheme.onSurface),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Available Stock: ${balance.formattedAvailable} ${balance.unit}',
                    style: TextStyle(
                      color: balance.availableQuantity > 0 ? tokens.success : tokens.danger,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: qtyController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Quantity (${balance.unit}) *',
                      prefixIcon: Icon(isReceipt ? Icons.add_box_outlined : Icons.indeterminate_check_box_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: refController,
                    decoration: InputDecoration(
                      labelText: isReceipt ? 'Supplier PO / Invoice Ref' : 'Work Order # / Job Ref',
                      prefixIcon: const Icon(Icons.tag_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesController,
                    decoration: const InputDecoration(
                      labelText: 'Reason / Department Notes',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isReceipt ? tokens.success : tokens.warning,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final rawQty = double.tryParse(qtyController.text.trim());
              if (rawQty == null || rawQty <= 0) return;

              final baseUnits = balance.unitScale > 1
                  ? (rawQty * balance.unitScale).round()
                  : rawQty.round();

              Navigator.pop(ctx);

              try {
                await ref.read(inventoryRepositoryProvider).recordTransaction(
                      orgId: orgId,
                      materialId: balance.materialId,
                      materialSku: balance.materialSku,
                      materialName: balance.materialName,
                      type: isReceipt ? 'RECEIPT' : 'ISSUE',
                      quantityDelta: isReceipt ? baseUnits : -baseUnits,
                      locationId: balance.locationId,
                      locationName: balance.locationName,
                      performedByUid: user?.uid ?? 'user',
                      performedByName: user?.fullName ?? 'Operator',
                      referenceNumber: refController.text.trim(),
                      notes: notesController.text.trim(),
                      orderId: !isReceipt && refController.text.trim().isNotEmpty ? refController.text.trim() : null,
                      unit: balance.unit,
                      unitScale: balance.unitScale,
                    );

                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      '${isReceipt ? "Received" : "Issued"} $rawQty ${balance.unit} of ${balance.materialName}.',
                    ),
                    backgroundColor: isReceipt ? tokens.success : theme.colorScheme.primary,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Transaction failed: $e'),
                    backgroundColor: tokens.danger,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: Text(isReceipt ? 'Confirm Receipt' : 'Confirm Issue'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteMaterial(BuildContext context, StockBalanceModel balance) {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final orgId = ref.read(authStateProvider).user?.organizationId;
    if (orgId == null || orgId.isEmpty) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.colorScheme.outline),
        ),
        title: const Text('Delete Material'),
        content: Text(
          'Are you sure you want to delete "${balance.materialName}" (${balance.materialSku})?\n\n'
          'Past ledger transactions will remain preserved.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ref.read(inventoryRepositoryProvider).deleteMaterial(
                      orgId,
                      balance.materialId,
                      balanceId: balance.id,
                    );
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Deleted material ${balance.materialSku}.'),
                    backgroundColor: tokens.success,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Failed to delete material: $e'),
                    backgroundColor: tokens.danger,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _openEditMaterial(BuildContext context, StockBalanceModel balance, List<MaterialModel> materials) {
    MaterialModel? matched;
    for (final m in materials) {
      if (m.id == balance.materialId) {
        matched = m;
        break;
      }
    }

    final materialToEdit = matched ??
        MaterialModel(
          id: balance.materialId,
          sku: balance.materialSku,
          name: balance.materialName,
          category: 'RAW_MATERIAL',
          unit: balance.unit,
          unitScale: balance.unitScale,
          minimumStock: balance.minimumStock,
          defaultLocation: balance.locationName,
        );

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddMaterialScreen(existingMaterial: materialToEdit)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final user = ref.watch(authStateProvider).user;
    final isAdmin = user?.role.isAdmin == true;
    final hasAccess = user?.hasInventoryAccess == true;

    if (!hasAccess) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: const EmptyStateWidget(
          icon: Icons.lock_outline_rounded,
          title: 'Access Restricted',
          description: 'Ask an administrator to grant Materials & Stock access for your account.',
        ),
      );
    }

    final showAdminTabs = isAdmin && !widget.isEmployeeMode;
    final balancesAsync = ref.watch(stockBalancesStreamProvider);
    final materials = ref.watch(materialsStreamProvider).value ?? const <MaterialModel>[];
    final lowStockCount = showAdminTabs
        ? (ref.watch(lowStockBalancesStreamProvider).value?.length ?? 0)
        : 0;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Column(
        children: [
          // 1. Page Header with Integrated TabBar (Admin only)
          AdminPageHeader(
            title: 'Inventory & Materials',
            subtitle: showAdminTabs
                ? 'Real-time stock balance ledger, material movement tracking, and safety thresholds'
                : 'Add or edit materials, receive stock (GRN), and issue materials to the floor',
            icon: Icons.inventory_2_rounded,
            trailing: ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddMaterialScreen()),
                );
              },
              icon: const Icon(Icons.add_box_rounded, size: 18),
              label: const Text('Add Material'),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            bottom: showAdminTabs
                ? TabBar(
                    controller: _tabController,
                    indicatorColor: theme.colorScheme.primary,
                    indicatorWeight: 2.5,
                    labelColor: theme.colorScheme.primary,
                    unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      const Tab(text: 'Materials & Stock'),
                      const Tab(text: 'Transaction Ledger'),
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Low Stock Alerts'),
                            if (lowStockCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: tokens.danger,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$lowStockCount',
                                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Tab(text: 'Product BOMs'),
                    ],
                  )
                : null,
          ),

          // 2. Content Views
          Expanded(
            child: showAdminTabs
                ? TabBarView(
                    controller: _tabController,
                    children: [
                      _buildMaterialsListTab(balancesAsync, materials, showLedgerButton: true, showDeleteButton: true),
                      _buildLedgerTab(),
                      const LowStockScreen(isEmbedded: true),
                      const ProductBomsTab(),
                    ],
                  )
                : _buildMaterialsListTab(balancesAsync, materials, showLedgerButton: false, showDeleteButton: false),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialsListTab(
    AsyncValue<List<StockBalanceModel>> balancesAsync,
    List<MaterialModel> materials, {
    required bool showLedgerButton,
    required bool showDeleteButton,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;

    return Column(
      children: [
        // Search & Category Filters
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF152235) : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 40,
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    hintText: 'Search SKU, material name, or location...',
                    hintStyle: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF0E1728) : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: theme.colorScheme.outline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: theme.colorScheme.outline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _categories.map((cat) {
                    final isSelected = _selectedCategory == cat;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: InkWell(
                        onTap: () => setState(() {
                          _selectedCategory = cat;
                          if (cat != MaterialModel.categoryHardware) {
                            _selectedHardwareSubCategory = 'ALL';
                          }
                        }),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? theme.colorScheme.primary
                                : (isDark ? const Color(0xFF0E1728) : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isSelected ? theme.colorScheme.primary : theme.colorScheme.outline,
                            ),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : (isDark ? const Color(0xFFA6B6CB) : const Color(0xFF475569)),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              if (_selectedCategory == MaterialModel.categoryHardware) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['ALL', ...MaterialModel.hardwareSubCategories].map((sub) {
                      final isSelected = _selectedHardwareSubCategory == sub;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: InkWell(
                          onTap: () => setState(() => _selectedHardwareSubCategory = sub),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? tokens.primarySoft
                                  : (isDark ? const Color(0xFF0E1728) : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isSelected ? theme.colorScheme.primary : theme.colorScheme.outline,
                              ),
                            ),
                            child: Text(
                              sub,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : (isDark ? const Color(0xFFA6B6CB) : const Color(0xFF475569)),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        ),

        // Balances List
        Expanded(
          child: balancesAsync.when(
            loading: () => const LoadingWidget(message: 'Loading inventory balances...'),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text('Failed to load inventory: $err', style: TextStyle(color: tokens.danger)),
              ),
            ),
            data: (balances) {
              final materialById = {for (final m in materials) m.id: m};
              final query = _searchController.text.toLowerCase().trim();
              final filtered = balances.where((b) {
                final material = materialById[b.materialId];
                final category = (material?.category ?? '').trim().toUpperCase();
                final matchesCategory =
                    _selectedCategory == 'ALL' || category == _selectedCategory;
                final matchesSubCategory =
                    _selectedCategory != MaterialModel.categoryHardware ||
                    _selectedHardwareSubCategory == 'ALL' ||
                    (material?.effectiveSubCategory.toLowerCase() ==
                        _selectedHardwareSubCategory.toLowerCase());
                final matchesQuery = query.isEmpty ||
                    b.materialName.toLowerCase().contains(query) ||
                    b.materialSku.toLowerCase().contains(query) ||
                    b.locationName.toLowerCase().contains(query);
                return matchesQuery && matchesCategory && matchesSubCategory;
              }).toList();

              if (filtered.isEmpty) {
                return EmptyStateWidget(
                  icon: Icons.inventory_2_outlined,
                  title: 'No matching materials found',
                  description: query.isNotEmpty
                      ? 'No inventory materials match "$query".'
                      : 'Inventory catalog is currently empty.',
                  action: TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add Material Master'),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AddMaterialScreen()),
                      );
                    },
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final b = filtered[index];
                  final isLow = b.isLowStock;
                  final subCategory = materialById[b.materialId]?.effectiveSubCategory ?? '';

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isLow ? tokens.danger.withValues(alpha: 0.6) : theme.colorScheme.outline,
                        width: isLow ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: tokens.primarySoft,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                b.materialSku,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            if (subCategory.isNotEmpty)
                              StatusChip(
                                label: subCategory,
                                variant: StatusVariant.info,
                              ),
                            if (isLow)
                              StatusChip(
                                label: 'LOW STOCK',
                                variant: StatusVariant.error,
                                icon: Icons.warning_amber_rounded,
                              ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.location_on_outlined, size: 14, color: theme.colorScheme.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Text(
                                  b.locationName,
                                  style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          b.materialName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Available',
                                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                  ),
                                  Text(
                                    '${b.formattedAvailable} ${b.unit}',
                                    style: TextStyle(
                                      color: b.availableQuantity > 0 ? tokens.success : tokens.danger,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Total Current',
                                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                  ),
                                  Text(
                                    '${b.formattedCurrent} ${b.unit}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Safety Min',
                                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                  ),
                                  Text(
                                    '${b.formattedMinimumStock} ${b.unit}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (showLedgerButton)
                                TextButton.icon(
                                  icon: const Icon(Icons.history_rounded, size: 16),
                                  label: const Text('Ledger'),
                                  onPressed: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => StockHistoryScreen(
                                          initialMaterialId: b.materialId,
                                          materialName: b.materialName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Edit'),
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                onPressed: () => _openEditMaterial(context, b, materials),
                              ),
                              if (showDeleteButton)
                                OutlinedButton.icon(
                                  icon: Icon(Icons.delete_outline_rounded, size: 16, color: tokens.danger),
                                  label: Text('Delete', style: TextStyle(color: tokens.danger)),
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: tokens.danger.withValues(alpha: 0.6)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                  ),
                                  onPressed: () => _confirmDeleteMaterial(context, b),
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.remove_circle_outline, size: 16),
                                label: const Text('Issue'),
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                onPressed: () => _showQuickTransactionDialog(context, b, false),
                              ),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.add_circle_outline, size: 16),
                                label: const Text('Receive'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                onPressed: () => _showQuickTransactionDialog(context, b, true),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLedgerTab() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;
    final transactionsAsync = ref.watch(stockTransactionsStreamProvider(null));

    return transactionsAsync.when(
      loading: () => const LoadingWidget(message: 'Loading ledger audit trail...'),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text('Failed to load ledger: $err', style: TextStyle(color: tokens.danger)),
        ),
      ),
      data: (txList) {
        if (txList.isEmpty) {
          return const EmptyStateWidget(
            icon: Icons.receipt_long_rounded,
            title: 'No transaction ledger records yet',
            description: 'Material issues, receipts, and adjustments will appear here with cryptographic immutability.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: txList.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final tx = txList[index];
            final isPositive = tx.isPositiveDelta;

            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      StatusChip(
                        label: tx.type,
                        variant: isPositive ? StatusVariant.success : StatusVariant.error,
                        icon: isPositive ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                      ),
                      Text(
                        tx.createdAt != null
                            ? FactoryDateUtils.formatFactoryDateTime(tx.createdAt!)
                            : 'Recent',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tx.materialName,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            Text(
                              'SKU: ${tx.materialSku}',
                              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            tx.formattedDelta,
                            style: TextStyle(
                              color: isPositive ? tokens.success : tokens.danger,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Balance: ${tx.formattedBalanceAfter}',
                            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (tx.orderId != null && tx.orderId!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Order: ${tx.orderId}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface),
                      ),
                    ),
                  ],
                  if (tx.notes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      tx.notes,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  const Divider(height: 20),
                  Row(
                    children: [
                      Icon(Icons.person_pin_circle_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'By ${tx.performedByName}',
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        tx.transactionNumber,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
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
