import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/utils/csv_exporter.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/admin_dashboard/presentation/widgets/status_chip.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';
import 'package:unity/features/reports/presentation/widgets/csv_export_modal.dart';

/// Displays append-only admin activity logs and per-admin work summaries.
class AdminActivityLogScreen extends ConsumerStatefulWidget {
  const AdminActivityLogScreen({super.key});

  @override
  ConsumerState<AdminActivityLogScreen> createState() => _AdminActivityLogScreenState();
}

class _AdminActivityLogScreenState extends ConsumerState<AdminActivityLogScreen> {
  String _selectedAdminUid = 'ALL';
  String _selectedCategory = 'ALL';
  String _searchQuery = '';

  static const _categories = ['ALL', 'PO', 'QUOTATION', 'INVOICE', 'STAGE', 'PRODUCT', 'ORDER', 'EXPORT', 'OTHER'];

  static String _categoryLabel(String category) => switch (category) {
        'PO' => 'POs',
        'QUOTATION' => 'Quotations',
        'INVOICE' => 'Invoices',
        'STAGE' => 'Stages',
        'PRODUCT' => 'Products',
        'ORDER' => 'Work Orders',
        'EXPORT' => 'Exports',
        'OTHER' => 'Other',
        _ => 'All',
      };

  static StatusVariant _categoryVariant(String category) => switch (category) {
        'PO' => StatusVariant.info,
        'QUOTATION' => StatusVariant.info,
        'INVOICE' => StatusVariant.success,
        'STAGE' => StatusVariant.success,
        'PRODUCT' => StatusVariant.info,
        'ORDER' => StatusVariant.success,
        'EXPORT' => StatusVariant.warning,
        _ => StatusVariant.neutral,
      };

  void _exportCsv(BuildContext context, List<AuditLogEntry> entries) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final csv = CsvExporter.generateCsv(
      headers: const ['Timestamp', 'Admin', 'Action', 'Category', 'Entity Type', 'Entity ID', 'Summary'],
      rows: [
        for (final e in entries)
          [
            e.timestamp == null ? '' : fmt.format(e.timestamp!),
            e.actorName,
            e.actionLabel,
            e.category,
            e.entityType,
            e.entityId,
            e.summary,
          ],
      ],
    );
    CsvExportModal.show(
      context,
      title: 'Admin Activity & Work Log',
      filename: 'admin_activity_log_${DateTime.now().millisecondsSinceEpoch}.csv',
      csvContent: csv,
      recordCount: entries.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final logsAsync = ref.watch(auditLogsStreamProvider);
    final employees = ref.watch(employeesStreamProvider).value ?? [];
    final dateFmt = DateFormat('dd MMM yyyy, hh:mm a');

    final logs = logsAsync.value ?? const <AuditLogEntry>[];
    final filtered = [
      for (final e in logs)
        if ((_selectedAdminUid == 'ALL' || e.actorUid == _selectedAdminUid) &&
            (_selectedCategory == 'ALL' || e.category == _selectedCategory) &&
            e.matchesSearch(_searchQuery))
          e,
    ];

    // Build per-admin summary combining registered admins + any actor appearing in logs.
    final adminNames = <String, String>{
      for (final emp in employees.where((u) => u.role == UserRole.admin)) emp.uid: emp.fullName,
      for (final log in logs)
        if (log.actorUid.isNotEmpty) log.actorUid: log.actorName,
    };
    final summaries = [
      for (final entry in adminNames.entries)
        _AdminSummary.fromLogs(uid: entry.key, name: entry.value, logs: logs),
    ]..sort((a, b) => b.total.compareTo(a.total));

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Admin Logs & Work'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(auditLogsStreamProvider),
          ),
          if (filtered.isNotEmpty)
            IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.download_rounded),
              onPressed: () => _exportCsv(context, filtered),
            ),
        ],
      ),
      body: logsAsync.when(
        loading: () => const LoadingWidget(),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 42, color: theme.colorScheme.error),
                const SizedBox(height: 10),
                Text('Could not load admin logs:\n$err', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => ref.invalidate(auditLogsStreamProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (_) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (summaries.isNotEmpty) ...[
              Text(
                'Admin Work Summary',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final s in summaries)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() {
                        _selectedAdminUid = _selectedAdminUid == s.uid ? 'ALL' : s.uid;
                      }),
                      child: Container(
                        width: 250,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _selectedAdminUid == s.uid
                              ? tokens.primarySoft
                              : theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedAdminUid == s.uid
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 15,
                                  backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.14),
                                  child: Icon(Icons.admin_panel_settings_rounded,
                                      size: 16, color: theme.colorScheme.primary),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  ),
                                ),
                                Text(
                                  '${s.total}',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'POs: ${s.poCount}  •  Quotes: ${s.quotationCount}  •  Invoices: ${s.invoiceCount}\nOrders: ${s.orderCount}  •  Products: ${s.productCount}  •  Stages: ${s.stageCount}  •  Exports: ${s.exportCount}',
                              style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.lastActive == null
                                  ? 'No logged actions yet'
                                  : 'Last: ${dateFmt.format(s.lastActive!)}',
                              style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
            ],

            // Filters
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                hintText: 'Search admin, action, PO number, or order...',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final cat in _categories)
                  ChoiceChip(
                    label: Text(_categoryLabel(cat)),
                    selected: _selectedCategory == cat,
                    onSelected: (_) => setState(() => _selectedCategory = cat),
                  ),
                if (_selectedAdminUid != 'ALL')
                  ActionChip(
                    avatar: const Icon(Icons.close_rounded, size: 16),
                    label: Text('Admin: ${adminNames[_selectedAdminUid] ?? "Selected"}'),
                    onPressed: () => setState(() => _selectedAdminUid = 'ALL'),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            Text(
              'Activity Log (${filtered.length})',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),

            if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outline),
                ),
                child: Center(
                  child: Text(
                    logs.isEmpty
                        ? 'No admin actions logged yet.\nActions like PO creation, stage approvals, and report exports will appear here.'
                        : 'No log entries match the current filters.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              Material(
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: theme.colorScheme.outline),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: theme.colorScheme.outline),
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    return ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      leading: CircleAvatar(
                        backgroundColor: tokens.primarySoft,
                        child: Icon(Icons.history_rounded, size: 18, color: theme.colorScheme.primary),
                      ),
                      title: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            entry.actorName,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                          ),
                          StatusChip(
                            label: entry.actionLabel,
                            variant: _categoryVariant(entry.category),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          [
                            if (entry.summary.isNotEmpty) entry.summary,
                            if (entry.timestamp != null) dateFmt.format(entry.timestamp!),
                          ].join('  •  '),
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (entry.entityType.isNotEmpty || entry.entityId.isNotEmpty)
                                Text(
                                  'Target: ${entry.entityType} (${entry.entityId})',
                                  style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                                ),
                              for (final d in entry.details.entries)
                                if (d.value != null && '${d.value}'.trim().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '${d.key}: ${d.value}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                            ],
                          ),
                        ),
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
}

class _AdminSummary {
  final String uid;
  final String name;
  final int total;
  final int poCount;
  final int quotationCount;
  final int invoiceCount;
  final int orderCount;
  final int productCount;
  final int stageCount;
  final int exportCount;
  final DateTime? lastActive;

  const _AdminSummary({
    required this.uid,
    required this.name,
    required this.total,
    required this.poCount,
    required this.quotationCount,
    required this.invoiceCount,
    required this.orderCount,
    required this.productCount,
    required this.stageCount,
    required this.exportCount,
    required this.lastActive,
  });

  factory _AdminSummary.fromLogs({
    required String uid,
    required String name,
    required List<AuditLogEntry> logs,
  }) {
    final mine = logs.where((l) => l.actorUid == uid).toList();
    DateTime? last;
    for (final l in mine) {
      if (l.timestamp != null && (last == null || l.timestamp!.isAfter(last))) {
        last = l.timestamp;
      }
    }
    return _AdminSummary(
      uid: uid,
      name: name,
      total: mine.length,
      poCount: mine.where((l) => l.category == 'PO').length,
      quotationCount: mine.where((l) => l.category == 'QUOTATION').length,
      invoiceCount: mine.where((l) => l.category == 'INVOICE').length,
      orderCount: mine.where((l) => l.category == 'ORDER').length,
      productCount: mine.where((l) => l.category == 'PRODUCT').length,
      stageCount: mine.where((l) => l.category == 'STAGE').length,
      exportCount: mine.where((l) => l.category == 'EXPORT').length,
      lastActive: last,
    );
  }
}
