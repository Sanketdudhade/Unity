import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/empty_state.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/status_chip.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/screens/production_details_screen.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'package:unity/features/products/presentation/providers/product_providers.dart';
import 'package:unity/features/reports/data/working_status_chart_builder.dart';
import 'package:unity/features/reports/data/working_status_chart_excel_service.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';

/// Digital shop-floor "WORKING STATUS CHART" matrix with Pending Tasks queue and Excel export.
class WorkingStatusChartScreen extends ConsumerStatefulWidget {
  const WorkingStatusChartScreen({super.key});

  @override
  ConsumerState<WorkingStatusChartScreen> createState() =>
      _WorkingStatusChartScreenState();
}

class _WorkingStatusChartScreenState extends ConsumerState<WorkingStatusChartScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _horizontalScrollCtrl = ScrollController();

  String _statusFilter = 'ALL'; // 'ALL', 'PENDING', 'IN_PROGRESS', 'BLOCKED', 'COMPLETED'
  String _workflowFilter = 'ALL'; // 'ALL', 'CUTTING', 'NON_CUTTING'
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    _horizontalScrollCtrl.dispose();
    super.dispose();
  }

  WorkingStatusChartData _filterData(WorkingStatusChartData full) {
    final query = _searchCtrl.text.trim().toLowerCase();

    final rows = full.rows.where((row) {
      if (_workflowFilter != 'ALL' &&
          row.order.productionType.toUpperCase() != _workflowFilter) {
        return false;
      }
      switch (_statusFilter) {
        case 'PENDING':
          if (row.isCompleted) return false;
          break;
        case 'IN_PROGRESS':
          if (!row.hasInProgress) return false;
          break;
        case 'BLOCKED':
          if (!row.hasBlockedOrRework) return false;
          break;
        case 'COMPLETED':
          if (!row.isCompleted) return false;
          break;
      }
      if (query.isNotEmpty) {
        final match = row.utNo.toLowerCase().contains(query) ||
            row.partNo.toLowerCase().contains(query) ||
            row.toolName.toLowerCase().contains(query) ||
            row.pendingTasksSummary.toLowerCase().contains(query) ||
            row.remark.toLowerCase().contains(query);
        if (!match) return false;
      }
      return true;
    }).toList();

    final rowOrderIds = rows.map((r) => r.order.id).toSet();
    final pendingTasks = full.pendingTasks.where((task) {
      if (!rowOrderIds.contains(task.order.id)) return false;
      if (_statusFilter == 'BLOCKED' && !task.isBlockedOrRework) return false;
      if (_statusFilter == 'IN_PROGRESS' &&
          !task.isInProgress &&
          !task.isPendingApproval) {
        return false;
      }
      if (query.isNotEmpty) {
        final matchesTask = task.utNo.toLowerCase().contains(query) ||
            task.partNo.toLowerCase().contains(query) ||
            task.toolName.toLowerCase().contains(query) ||
            task.stageName.toLowerCase().contains(query) ||
            task.assignedOperators.toLowerCase().contains(query) ||
            task.remark.toLowerCase().contains(query);
        return matchesTask;
      }
      return true;
    }).toList();

    return WorkingStatusChartData(rows: rows, pendingTasks: pendingTasks);
  }

  Future<void> _exportExcel(WorkingStatusChartData chartData) async {
    final messenger = ScaffoldMessenger.of(context);
    final tokens = context.adminTokens;
    final user = ref.read(authStateProvider).user;

    setState(() => _isExporting = true);
    try {
      final bytes = WorkingStatusChartExcelService.generateXlsx(chartData);
      final fileName = WorkingStatusChartExcelService.buildFilename();

      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Working Status Chart (Excel)',
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );

      if (saved == null) return;

      if (user != null && user.organizationId.isNotEmpty) {
        await ref.read(productReportRepositoryProvider).logExportAudit(
              orgId: user.organizationId,
              actorUid: user.uid,
              actorName: user.fullName,
              reportScope: 'WORKING_STATUS_CHART',
              format: 'XLSX',
              includeModifications: true,
              recordCount: chartData.rows.length + chartData.pendingTasks.length,
            );
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Exported $fileName (${chartData.rows.length} tools, ${chartData.pendingTasks.length} pending tasks).',
          ),
          backgroundColor: tokens.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to export Excel: $e'),
          backgroundColor: tokens.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _openOrder(BuildContext context, WorkingStatusRow row) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductionDetailsScreen(order: row.order)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final ordersAsync = ref.watch(productionOrdersStreamProvider);
    final stagesAsync = ref.watch(allOrganizationProcessesStreamProvider);
    final products = ref.watch(productsStreamProvider).value ?? const <ProductModel>[];

    final isLoading =
        (ordersAsync.isLoading && !ordersAsync.hasValue) ||
        (stagesAsync.isLoading && !stagesAsync.hasValue);

    final fullData = WorkingStatusChartBuilder.build(
      orders: ordersAsync.value ?? const [],
      stages: stagesAsync.value ?? const [],
      products: products,
    );
    final filtered = _filterData(fullData);
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Working Status Chart'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(productionOrdersStreamProvider);
              ref.invalidate(allOrganizationProcessesStreamProvider);
            },
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ElevatedButton.icon(
                onPressed: (_isExporting || filtered.rows.isEmpty)
                    ? null
                    : () => _exportExcel(filtered),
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
            )
          else
            IconButton(
              tooltip: 'Export Excel',
              icon: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
              onPressed: (_isExporting || filtered.rows.isEmpty)
                  ? null
                  : () => _exportExcel(filtered),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: theme.colorScheme.primary,
          labelColor: theme.colorScheme.primary,
          unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
          isScrollable: false,
          tabs: [
            Tab(text: isWide ? 'Status Chart (${filtered.rows.length})' : 'Chart (${filtered.rows.length})'),
            Tab(text: isWide ? 'Pending Tasks (${filtered.pendingTasks.length})' : 'Pending (${filtered.pendingTasks.length})'),
          ],
        ),
      ),
      body: isLoading
          ? const LoadingWidget(message: 'Building Working Status Chart...')
          : ordersAsync.hasError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Failed to load work orders: ${ordersAsync.error}',
                      style: TextStyle(color: tokens.danger),
                    ),
                  ),
                )
              : NestedScrollView(
                  headerSliverBuilder: (context, _) => [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildKpiStrip(fullData, theme, tokens),
                            const SizedBox(height: 12),
                            _buildFilterBar(theme),
                          ],
                        ),
                      ),
                    ),
                  ],
                  body: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildMatrixTab(filtered, theme, tokens),
                      _buildPendingTasksTab(filtered, theme, tokens),
                    ],
                  ),
                ),
    );
  }

  Widget _buildKpiStrip(
    WorkingStatusChartData data,
    ThemeData theme,
    AdminThemeExtension tokens,
  ) {
    final items = [
      ('Total Tools', '${data.totalTools}', theme.colorScheme.primary),
      ('Pending Tools', '${data.pendingTools}', tokens.warning),
      ('Pending Tasks', '${data.totalPendingStages}', tokens.info),
      ('Blocked / Rework', '${data.blockedOrReworkCount}', data.blockedOrReworkCount > 0 ? tokens.danger : tokens.success),
      ('Completed', '${data.completedTools}', tokens.success),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 5
            : (constraints.maxWidth >= 520 ? 3 : 2);
        const spacing = 8.0;
        final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items.map((item) {
            return SizedBox(
              width: width,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.$2,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: item.$3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildFilterBar(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search UT No, Part No, Tool Name, stage, operator...',
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                  )
                : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in const [
                ('ALL', 'All Tools'),
                ('PENDING', 'Pending Only'),
                ('IN_PROGRESS', 'In Progress'),
                ('BLOCKED', 'Blocked / Rework'),
                ('COMPLETED', 'Completed'),
              ]) ...[
                ChoiceChip(
                  label: Text(entry.$2, style: const TextStyle(fontSize: 12)),
                  selected: _statusFilter == entry.$1,
                  onSelected: (_) => setState(() => _statusFilter = entry.$1),
                ),
                const SizedBox(width: 6),
              ],
              const SizedBox(width: 8),
              for (final entry in const [
                ('ALL', 'All Workflows'),
                (ProductionWorkflows.cutting, 'Cutting'),
                (ProductionWorkflows.nonCutting, 'Non-Cutting'),
              ]) ...[
                ChoiceChip(
                  label: Text(entry.$2, style: const TextStyle(fontSize: 12)),
                  selected: _workflowFilter == entry.$1,
                  onSelected: (_) => setState(() => _workflowFilter = entry.$1),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMatrixTab(
    WorkingStatusChartData data,
    ThemeData theme,
    AdminThemeExtension tokens,
  ) {
    if (data.rows.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.grid_off_rounded,
        title: 'No matching tools found',
        description: 'Adjust your filters or create a work order to populate the Working Status Chart.',
      );
    }

    final isDark = theme.brightness == Brightness.dark;

    Color cellBg(WorkingCellState state) => switch (state) {
          WorkingCellState.completed => isDark ? const Color(0xFF143524) : const Color(0xFFDCFCE7),
          WorkingCellState.inProgress => isDark ? const Color(0xFF172D4E) : const Color(0xFFDBEAFE),
          WorkingCellState.pendingApproval => isDark ? const Color(0xFF3E2D10) : const Color(0xFFFEF3C7),
          WorkingCellState.blockedOrRework => isDark ? const Color(0xFF451A1A) : const Color(0xFFFEE2E2),
          WorkingCellState.assigned => isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
          WorkingCellState.notApplicable => isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          WorkingCellState.notStarted => Colors.transparent,
        };

    Color cellFg(WorkingCellState state) => switch (state) {
          WorkingCellState.completed => isDark ? const Color(0xFF4ADE80) : const Color(0xFF166534),
          WorkingCellState.inProgress => isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
          WorkingCellState.pendingApproval => isDark ? const Color(0xFFFBBF24) : const Color(0xFF92400E),
          WorkingCellState.blockedOrRework => isDark ? const Color(0xFFF87171) : const Color(0xFF991B1B),
          WorkingCellState.assigned => theme.colorScheme.onSurfaceVariant,
          WorkingCellState.notApplicable => theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
          WorkingCellState.notStarted => theme.colorScheme.onSurfaceVariant,
        };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        // Legend strip (single slim horizontal row on narrow phones)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _LegendDot('✓ Done', cellBg(WorkingCellState.completed), cellFg(WorkingCellState.completed)),
              const SizedBox(width: 8),
              _LegendDot('◐ In Progress', cellBg(WorkingCellState.inProgress), cellFg(WorkingCellState.inProgress)),
              const SizedBox(width: 8),
              _LegendDot('? Approval', cellBg(WorkingCellState.pendingApproval), cellFg(WorkingCellState.pendingApproval)),
              const SizedBox(width: 8),
              _LegendDot('! Blocked/Rework', cellBg(WorkingCellState.blockedOrRework), cellFg(WorkingCellState.blockedOrRework)),
              const SizedBox(width: 8),
              _LegendDot('• Assigned', cellBg(WorkingCellState.assigned), cellFg(WorkingCellState.assigned)),
              const SizedBox(width: 8),
              _LegendDot('- N/A', cellBg(WorkingCellState.notApplicable), cellFg(WorkingCellState.notApplicable)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Scrollbar(
            controller: _horizontalScrollCtrl,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _horizontalScrollCtrl,
              scrollDirection: Axis.horizontal,
              child: DataTable(
                      headingRowHeight: 48,
                      dataRowMinHeight: 40,
                      dataRowMaxHeight: 54,
                      columnSpacing: 10,
                      horizontalMargin: 12,
                      border: TableBorder.all(
                        color: theme.colorScheme.outline.withValues(alpha: 0.55),
                        width: 0.8,
                      ),
                      headingRowColor: WidgetStateProperty.all(theme.colorScheme.primary),
                      headingTextStyle: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 10.5,
                      ),
                      columns: [
                        const DataColumn(label: Text('SR')),
                        const DataColumn(label: Text('UT NO')),
                        const DataColumn(label: Text('PART NO.')),
                        const DataColumn(label: Text('TOOL NAME')),
                        for (final col in WorkingStatusColumn.values)
                          DataColumn(
                            label: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 66),
                              child: Text(
                                col.label,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        const DataColumn(label: Text('PENDING TASKS')),
                        const DataColumn(label: Text('REMARK')),
                      ],
                      rows: data.rows.map((row) {
                        return DataRow(
                          onSelectChanged: (_) => _openOrder(context, row),
                          cells: [
                            DataCell(Text(row.srNo.toString().padLeft(2, '0'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                            DataCell(Text(row.utNo, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: theme.colorScheme.primary))),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 160),
                                child: Text(row.partNo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 180),
                                child: Text(row.toolName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              ),
                            ),
                            for (final col in WorkingStatusColumn.values)
                              DataCell(
                                Container(
                                  width: 54,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: cellBg(row.cells[col]!.state),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Tooltip(
                                    message: row.cells[col]!.stage != null
                                        ? '${row.cells[col]!.stage!.name}: ${row.cells[col]!.stage!.status}'
                                        : 'Not in workflow',
                                    child: Text(
                                      row.cells[col]!.symbol,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: row.cells[col]!.column.isDateColumn ? 10.5 : 13,
                                        color: cellFg(row.cells[col]!.state),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 200),
                                child: Text(
                                  row.pendingTasksSummary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: row.isCompleted ? tokens.success : (row.hasBlockedOrRework ? tokens.danger : tokens.warning),
                                  ),
                                ),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 180),
                                child: Text(
                                  row.remark.isEmpty ? '-' : row.remark,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
            ),
          ),
        ),
        ),
      ],
    );
  }

  Widget _buildPendingTasksTab(
    WorkingStatusChartData data,
    ThemeData theme,
    AdminThemeExtension tokens,
  ) {
    if (data.pendingTasks.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.task_alt_rounded,
        title: 'No pending tasks',
        description: 'Every stage under the current filter is completed.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: data.pendingTasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final task = data.pendingTasks[index];
        final variant = task.isBlockedOrRework
            ? StatusVariant.error
            : (task.isPendingApproval
                ? StatusVariant.warning
                : (task.isInProgress ? StatusVariant.info : StatusVariant.neutral));

        return Material(
          color: theme.colorScheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: task.isBlockedOrRework
                  ? tokens.danger.withValues(alpha: 0.6)
                  : theme.colorScheme.outline,
            ),
          ),
          child: InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ProductionDetailsScreen(order: task.order)),
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: tokens.primarySoft,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              task.utNo,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                          Text(
                            'Step ${task.sequence}',
                            style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                          ),
                          if (task.isOverdue)
                            const StatusChip(label: 'OVERDUE', variant: StatusVariant.error),
                        ],
                      ),
                      StatusChip(label: task.status.replaceAll('_', ' '), variant: variant),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    task.stageName,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${task.partNo} • ${task.toolName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Operator: ${task.assignedOperators}',
                        style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                      ),
                      Text(
                        'Due: ${task.plannedEndDate != null ? FactoryDateUtils.formatFactoryDate(task.plannedEndDate!) : '-'}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: task.isOverdue ? FontWeight.w700 : FontWeight.w400,
                          color: task.isOverdue ? tokens.danger : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (task.remark.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      task.remark,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: task.isBlockedOrRework ? tokens.danger : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LegendDot extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _LegendDot(this.label, this.bg, this.fg);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}
