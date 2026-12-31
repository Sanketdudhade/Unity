import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/core/utils/csv_exporter.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/reports/data/production_report_excel_service.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';
import 'package:unity/features/reports/presentation/widgets/csv_export_modal.dart';

/// Detailed Production Orders Status & Throughput Report with real-time completion %
/// and Excel (.xlsx) / CSV export options.
class ProductionReportScreen extends ConsumerStatefulWidget {
  const ProductionReportScreen({super.key});

  @override
  ConsumerState<ProductionReportScreen> createState() => _ProductionReportScreenState();
}

class _ProductionReportScreenState extends ConsumerState<ProductionReportScreen> {
  bool _isExportingAll = false;
  String? _exportingOrderId;

  Map<String, List<OrderProcessModel>> _groupStagesByOrder(List<OrderProcessModel> stages) {
    final map = <String, List<OrderProcessModel>>{};
    for (final stage in stages) {
      if (stage.orderId.isEmpty) continue;
      map.putIfAbsent(stage.orderId, () => []).add(stage);
    }
    return map;
  }

  void _exportCsv(
    BuildContext context,
    List<ProductionOrder> orders,
    Map<String, List<OrderProcessModel>> stagesByOrder,
  ) {
    final headers = [
      'Order Number',
      'Product Name',
      'Target Quantity',
      'Completed Quantity',
      'Unit',
      'Completed Stages',
      'Total Stages',
      'Progress %',
      'Status',
      'Priority',
      'Start Date',
      'Due Date',
      'Customer',
    ];

    final rows = orders.map((o) {
      final stats = ProductionReportExcelService.computeCompletion(
        o,
        stagesByOrder[o.id] ?? const [],
      );
      return [
        o.orderNumber,
        o.productName,
        o.targetQuantity,
        o.completedQuantity,
        o.unit,
        stats.completedStages,
        stats.totalStages,
        '${stats.percentRounded}%',
        o.status.toUpperCase(),
        o.priority.toUpperCase(),
        o.startDate != null ? FactoryDateUtils.formatFactoryDate(o.startDate!) : 'N/A',
        o.dueDate != null ? FactoryDateUtils.formatFactoryDate(o.dueDate!) : 'N/A',
        o.customerName,
      ];
    }).toList();

    final csvString = CsvExporter.generateCsv(headers: headers, rows: rows);

    CsvExportModal.show(
      context,
      title: 'Production Orders Report',
      filename: 'production_orders_${DateTime.now().millisecondsSinceEpoch}.csv',
      csvContent: csvString,
      recordCount: orders.length,
    );
  }

  Future<void> _exportAllExcel(
    List<ProductionOrder> orders,
    Map<String, List<OrderProcessModel>> stagesByOrder,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final user = ref.read(authStateProvider).user;
    setState(() => _isExportingAll = true);
    try {
      final bytes = ProductionReportExcelService.generateAllOrdersXlsx(
        orders: orders,
        stagesByOrder: stagesByOrder,
      );
      final fileName = ProductionReportExcelService.buildAllOrdersFilename();
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Production Orders Report (Excel)',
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
              reportScope: 'PRODUCTION_ORDERS_REPORT',
              format: 'XLSX',
              includeModifications: true,
              recordCount: orders.length,
            );
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text('Exported $fileName (${orders.length} work orders).'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to export Excel: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExportingAll = false);
    }
  }

  Future<void> _exportOrderExcel(
    ProductionOrder order,
    List<OrderProcessModel> stages,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final user = ref.read(authStateProvider).user;
    setState(() => _exportingOrderId = order.id);
    try {
      final bytes = ProductionReportExcelService.generateOrderXlsx(
        order: order,
        stages: stages,
      );
      final fileName = ProductionReportExcelService.buildOrderFilename(order.orderNumber);
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Work Order ${order.orderNumber} (Excel)',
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
              reportScope: 'WORK_ORDER_${order.orderNumber}',
              format: 'XLSX',
              includeModifications: true,
              recordCount: stages.length + 1,
            );
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text('Exported $fileName.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to export work order Excel: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingOrderId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ordersAsync = ref.watch(productionOrdersStreamProvider);
    final stagesAsync = ref.watch(allOrganizationProcessesStreamProvider);
    final stagesByOrder = _groupStagesByOrder(stagesAsync.value ?? const []);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Production Orders Report'),
        actions: [
          ordersAsync.maybeWhen(
            data: (orders) => orders.isEmpty
                ? const SizedBox.shrink()
                : PopupMenuButton<String>(
                    tooltip: 'Export Report',
                    enabled: !_isExportingAll,
                    icon: _isExportingAll
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded),
                    onSelected: (value) {
                      if (value == 'excel') {
                        _exportAllExcel(orders, stagesByOrder);
                      } else if (value == 'csv') {
                        _exportCsv(context, orders, stagesByOrder);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'excel',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.table_chart_outlined),
                          title: Text('Export Excel (.xlsx)'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'csv',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.description_outlined),
                          title: Text('Export CSV (.csv)'),
                        ),
                      ),
                    ],
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: ordersAsync.when(
        loading: () => const LoadingWidget(message: 'Generating production report...'),
        error: (err, _) => Center(
          child: Text('Failed to load report: $err', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.error)),
        ),
        data: (orders) {
          if (orders.isEmpty) {
            return Center(
              child: Text('No production orders recorded yet.', style: AppTextStyles.bodyMedium),
            );
          }

          final activeCount = orders.where((o) => o.isInProduction).length;
          final completedCount = orders.where((o) => o.isCompleted).length;

          return Column(
            children: [
              // Summary KPI header
              Container(
                padding: const EdgeInsets.all(16),
                color: AppColors.surface,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Text('Total Orders', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('${orders.length}', style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text('In Production', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('$activeCount', style: AppTextStyles.titleMedium.copyWith(color: AppColors.info, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text('Completed', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('$completedCount', style: AppTextStyles.titleMedium.copyWith(color: AppColors.success, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              // Orders List
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final o = orders[index];
                    final orderStages = stagesByOrder[o.id] ?? const [];
                    final stats = ProductionReportExcelService.computeCompletion(o, orderStages);
                    final isExportingThis = _exportingOrderId == o.id;
                    final subtitle = stats.totalStages > 0
                        ? 'Stages: ${stats.completedStages} / ${stats.totalStages} completed'
                        : 'Output: ${o.completedQuantity.toInt()} / ${o.targetQuantity.toInt()} ${o.unit}';

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: AppColors.border),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    o.orderNumber,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.titleSmall.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: o.isCompleted
                                          ? AppColors.success.withValues(alpha: 0.15)
                                          : AppColors.info.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      o.status.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.labelSmall.copyWith(
                                        color: o.isCompleted ? AppColors.success : AppColors.info,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(o.productName, style: AppTextStyles.bodyMedium),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${stats.percentRounded}%',
                                  style: AppTextStyles.labelSmall.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: stats.ratio,
                                minHeight: 6,
                                backgroundColor: AppColors.surfaceVariant,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  o.isCompleted || stats.ratio >= 1.0 ? AppColors.success : AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: isExportingThis
                                    ? null
                                    : () => _exportOrderExcel(o, orderStages),
                                icon: isExportingThis
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.download_rounded, size: 16),
                                label: const Text('Export Excel'),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
