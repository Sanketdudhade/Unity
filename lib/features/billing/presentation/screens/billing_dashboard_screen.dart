import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/responsive/unity_date_range_dialog.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import '../../data/models/company_billing_config_model.dart';
import '../../data/models/invoice_model.dart';
import '../../data/services/indian_currency_formatter.dart';
import '../../data/services/invoice_pdf_service.dart';
import '../providers/billing_providers.dart';
import '../widgets/company_billing_config_dialog.dart';
import '../widgets/record_payment_dialog.dart';

class BillingDashboardScreen extends ConsumerStatefulWidget {
  const BillingDashboardScreen({super.key});

  @override
  ConsumerState<BillingDashboardScreen> createState() =>
      _BillingDashboardScreenState();
}

class _BillingDashboardScreenState extends ConsumerState<BillingDashboardScreen> {
  final _searchCtrl = TextEditingController();
  final _pdfService = InvoicePdfService();

  int _currentPage = 0;
  static const int _pageSize = 15;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kpis = ref.watch(billingKpiMetricsProvider);
    final filteredInvoices = ref.watch(filteredInvoicesProvider);
    final filterState = ref.watch(billingFilterProvider);
    final compConfigAsync = ref.watch(companyBillingConfigProvider);
    final authState = ref.watch(authStateProvider);
    final userId = authState.user?.id ?? 'admin';

    // Pagination
    final totalItems = filteredInvoices.length;
    final maxPages = (totalItems / _pageSize).ceil();
    final startIndex = _currentPage * _pageSize;
    final endIndex = (startIndex + _pageSize > totalItems)
        ? totalItems
        : startIndex + _pageSize;
    final currentSlice = (startIndex < totalItems)
        ? filteredInvoices.sublist(startIndex, endIndex)
        : <InvoiceModel>[];

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.all(isMobile ? 12 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Header Bar
            _buildHeader(compConfigAsync.value),
            const SizedBox(height: 20),

            // 2. KPI Summary Cards
            _buildKpiCards(kpis),
            const SizedBox(height: 24),

            // 3. Search & Filter Bar
            _buildFilterToolbar(filterState),
            const SizedBox(height: 16),

            // 4. Invoices Table Card
            _buildTableCard(
              currentSlice: currentSlice,
              totalItems: totalItems,
              maxPages: maxPages,
              userId: userId,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(CompanyBillingConfigModel? compConfig) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 780;

        final titleBlock = Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.receipt_long,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Billing & Invoices',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: isCompact ? 18 : 22,
                        ),
                  ),
                  Text(
                    'GST Invoices, customer billing, tax compliance & receipts',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: isCompact ? 11 : 13,
                        ),
                  ),
                ],
              ),
            ),
          ],
        );

        final actionsBlock = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () {
                CompanyBillingConfigDialog.show(
                  context,
                  compConfig ?? CompanyBillingConfigModel.defaultConfig(),
                );
              },
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Company Profile'),
            ),
            FilledButton.icon(
              onPressed: () => context.goNamed(RouteNames.adminBillingCreate),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New Invoice'),
            ),
          ],
        );

        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: 12),
              actionsBlock,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 16),
            actionsBlock,
          ],
        );
      },
    );
  }

  Widget _buildKpiCards(BillingKpiMetrics kpis) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final int crossAxisCount;

        if (width >= 1200) {
          crossAxisCount = 5;
        } else if (width >= 780) {
          crossAxisCount = 3;
        } else if (width >= 480) {
          crossAxisCount = 2;
        } else {
          crossAxisCount = 1;
        }

        final cards = [
          _kpiCard('Total Invoices', '${kpis.totalInvoices}', IndianCurrencyFormatter.format(kpis.totalAmount), Colors.blue, Icons.receipt),
          _kpiCard('Total Revenue', IndianCurrencyFormatter.format(kpis.totalAmount), 'All issued invoices', Colors.indigo, Icons.account_balance_wallet),
          _kpiCard('Paid Invoices', '${kpis.paidInvoices}', IndianCurrencyFormatter.format(kpis.paidAmount), Colors.green, Icons.check_circle_outline),
          _kpiCard('Pending', '${kpis.pendingInvoices}', IndianCurrencyFormatter.format(kpis.pendingAmount), Colors.amber[800]!, Icons.pending_actions),
          _kpiCard('Overdue', '${kpis.overdueInvoices}', IndianCurrencyFormatter.format(kpis.overdueAmount), Colors.red, Icons.warning_amber),
        ];

        const spacing = 12.0;
        final cardWidth = (width - (spacing * (crossAxisCount - 1))) / crossAxisCount;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map(
                (card) => SizedBox(
                  width: cardWidth,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 104),
                    child: card,
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _kpiCard(String title, String mainVal, String subVal, Color color, IconData icon) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                mainVal,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subVal,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _isPresetDays(BillingFilterState filter, int days) {
    if (filter.startDate == null || filter.endDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expectedStart = today.subtract(Duration(days: days - 1));
    return _sameDay(filter.startDate!, expectedStart) && _sameDay(filter.endDate!, today);
  }

  bool _isThisMonth(BillingFilterState filter) {
    if (filter.startDate == null || filter.endDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);
    return _sameDay(filter.startDate!, monthStart) && _sameDay(filter.endDate!, today);
  }

  void _applyDatePreset(int days) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() => _currentPage = 0);
    ref.read(billingFilterProvider.notifier).update(
          (s) => s.copyWith(
            startDate: today.subtract(Duration(days: days - 1)),
            endDate: today,
          ),
        );
  }

  void _applyThisMonthPreset() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() => _currentPage = 0);
    ref.read(billingFilterProvider.notifier).update(
          (s) => s.copyWith(
            startDate: DateTime(now.year, now.month, 1),
            endDate: today,
          ),
        );
  }

  void _clearDateFilter() {
    setState(() => _currentPage = 0);
    ref.read(billingFilterProvider.notifier).update(
          (s) => s.copyWith(clearDates: true),
        );
  }

  Widget _dateChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterToolbar(BillingFilterState filter) {
    final hasAnyDate = filter.startDate != null && filter.endDate != null;
    final is3d = _isPresetDays(filter, 3);
    final is7d = _isPresetDays(filter, 7);
    final is30d = _isPresetDays(filter, 30);
    final isMonth = _isThisMonth(filter);
    final isCustom = hasAnyDate && !is3d && !is7d && !is30d && !isMonth;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final searchWidth = isNarrow ? constraints.maxWidth : 260.0;

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isNarrow ? 12 : 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Search Input
                    SizedBox(
                      width: searchWidth,
                      child: TextField(
                        controller: _searchCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search invoice #, customer, GSTIN...',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _currentPage = 0);
                                    ref.read(billingFilterProvider.notifier).update((s) =>
                                        s.copyWith(searchQuery: ''));
                                  },
                                )
                              : null,
                          isDense: true,
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        ),
                        onChanged: (val) {
                          setState(() => _currentPage = 0);
                          ref.read(billingFilterProvider.notifier).update((s) =>
                              s.copyWith(searchQuery: val));
                        },
                      ),
                    ),

                    // Status Filter Dropdown
                    SizedBox(
                      width: isNarrow ? searchWidth : null,
                      child: DropdownButton<String>(
                        value: filter.paymentStatusFilter,
                        isDense: true,
                        isExpanded: isNarrow,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'ALL', child: Text('Status: All', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 'PAID', child: Text('Status: Paid', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 'PENDING', child: Text('Status: Pending', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 'PARTIAL', child: Text('Status: Partial', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 'OVERDUE', child: Text('Status: Overdue', overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _currentPage = 0);
                            ref.read(billingFilterProvider.notifier).update((s) =>
                                s.copyWith(paymentStatusFilter: val));
                          }
                        },
                      ),
                    ),

                    // FY Filter Dropdown
                    SizedBox(
                      width: isNarrow ? searchWidth : null,
                      child: DropdownButton<String>(
                        value: filter.financialYearFilter,
                        isDense: true,
                        isExpanded: isNarrow,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'ALL', child: Text('FY: All', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: '2026-27', child: Text('FY 2026-27', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: '2025-26', child: Text('FY 2025-26', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: '2024-25', child: Text('FY 2024-25', overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _currentPage = 0);
                            ref.read(billingFilterProvider.notifier).update((s) =>
                                s.copyWith(financialYearFilter: val));
                          }
                        },
                      ),
                    ),

                    if (hasAnyDate ||
                        filter.paymentStatusFilter != 'ALL' ||
                        filter.financialYearFilter != 'ALL' ||
                        filter.searchQuery.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _currentPage = 0);
                          ref.read(billingFilterProvider.notifier).reset();
                        },
                        icon: const Icon(Icons.filter_alt_off, size: 16),
                        label: const Text('Reset Filters'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _dateChip(
                      label: 'All Dates',
                      selected: !hasAnyDate,
                      onTap: _clearDateFilter,
                    ),
                    _dateChip(
                      label: '3 Days',
                      selected: is3d,
                      onTap: () => _applyDatePreset(3),
                    ),
                    _dateChip(
                      label: '7 Days',
                      selected: is7d,
                      onTap: () => _applyDatePreset(7),
                    ),
                    _dateChip(
                      label: '30 Days',
                      selected: is30d,
                      onTap: () => _applyDatePreset(30),
                    ),
                    _dateChip(
                      label: 'This Month',
                      selected: isMonth,
                      onTap: _applyThisMonthPreset,
                    ),
                    _dateChip(
                      label: isCustom
                          ? '${filter.startDate!.day}/${filter.startDate!.month} - ${filter.endDate!.day}/${filter.endDate!.month}'
                          : 'Custom',
                      icon: Icons.date_range_rounded,
                      selected: isCustom,
                      onTap: () async {
                        final res = await UnityDateRangeDialog.show(
                          context,
                          initialStart: filter.startDate,
                          initialEnd: filter.endDate,
                        );
                        if (res == null) return;
                        setState(() => _currentPage = 0);
                        if (res.cleared) {
                          ref.read(billingFilterProvider.notifier).update(
                                (s) => s.copyWith(clearDates: true),
                              );
                        } else if (res.range != null) {
                          ref.read(billingFilterProvider.notifier).update(
                                (s) => s.copyWith(
                                  startDate: res.range!.start,
                                  endDate: res.range!.end,
                                ),
                              );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTableCard({
    required List<InvoiceModel> currentSlice,
    required int totalItems,
    required int maxPages,
    required String userId,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Invoice History ($totalItems)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (currentSlice.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.receipt_outlined, size: 48, color: Colors.grey[400]),
                    const SizedBox(height: 12),
                    const Text(
                      'No invoices found matching criteria.',
                      style: TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => context.goNamed(RouteNames.adminBillingCreate),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Create First Invoice'),
                    ),
                  ],
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(
                  Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                ),
                columns: const [
                  DataColumn(label: Text('Invoice No.')),
                  DataColumn(label: Text('Date')),
                  DataColumn(label: Text('Customer Name')),
                  DataColumn(label: Text('Customer GSTIN')),
                  DataColumn(label: Text('Total Amount')),
                  DataColumn(label: Text('Outstanding')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: currentSlice.map((inv) {
                  return DataRow(
                    cells: [
                      DataCell(
                        InkWell(
                          onTap: () => context.goNamed(
                            RouteNames.adminBillingDetails,
                            pathParameters: {'id': inv.id},
                          ),
                          child: Text(
                            inv.invoiceNumber,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.blue,
                            ),
                          ),
                        ),
                      ),
                      DataCell(Text('${inv.invoiceDate.day}/${inv.invoiceDate.month}/${inv.invoiceDate.year}')),
                      DataCell(Text(inv.customerSnapshot.customerName)),
                      DataCell(Text(inv.customerSnapshot.gstin)),
                      DataCell(Text(IndianCurrencyFormatter.format(inv.grandTotal))),
                      DataCell(
                        Text(
                          IndianCurrencyFormatter.format(inv.outstandingAmount),
                          style: TextStyle(
                            color: inv.outstandingAmount > 0 ? Colors.red : Colors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(_buildStatusBadge(inv)),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.visibility_outlined, size: 18),
                              tooltip: 'View Invoice',
                              onPressed: () => context.goNamed(
                                RouteNames.adminBillingDetails,
                                pathParameters: {'id': inv.id},
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.print_outlined, size: 18),
                              tooltip: 'Print Invoice',
                              onPressed: () => _pdfService.printInvoice(inv),
                            ),
                            if (inv.outstandingAmount > 0.01 &&
                                inv.invoiceStatus != InvoiceRecordStatus.cancelled)
                              IconButton(
                                icon: const Icon(Icons.payment, size: 18, color: Colors.green),
                                tooltip: 'Record Payment',
                                onPressed: () => RecordPaymentDialog.show(
                                  context,
                                  invoice: inv,
                                  userId: userId,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          // Pagination Controls
          if (maxPages > 1) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    'Page ${_currentPage + 1} of $maxPages',
                    style: const TextStyle(fontSize: 12),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _currentPage > 0
                        ? () => setState(() => _currentPage--)
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _currentPage < maxPages - 1
                        ? () => setState(() => _currentPage++)
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(InvoiceModel inv) {
    if (inv.invoiceStatus == InvoiceRecordStatus.cancelled) {
      return _badge('CANCELLED', Colors.red);
    }
    if (inv.invoiceStatus == InvoiceRecordStatus.draft) {
      return _badge('DRAFT', Colors.grey);
    }

    final isOverdue = inv.paymentStatusEnum != InvoicePaymentStatus.paid &&
        inv.dueDate != null &&
        inv.dueDate!.isBefore(DateTime.now());

    if (inv.paymentStatusEnum == InvoicePaymentStatus.paid) {
      return _badge('PAID', Colors.green);
    } else if (isOverdue) {
      return _badge('OVERDUE', Colors.deepOrange);
    } else if (inv.paymentStatusEnum == InvoicePaymentStatus.partial) {
      return _badge('PARTIAL', Colors.orange);
    } else {
      return _badge('PENDING', Colors.blue);
    }
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
