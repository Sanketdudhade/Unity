import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/core/utils/csv_exporter.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/core/widgets/loading_widget.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/employees/presentation/screens/employee_details_screen.dart';
import 'package:unity/features/production/data/models/production_workflows.dart';
import 'package:unity/features/reports/data/employee_efficiency_calculator.dart';
import 'package:unity/features/reports/presentation/providers/report_provider.dart';
import 'package:unity/features/reports/presentation/widgets/csv_export_modal.dart';

/// Workforce Efficiency, Stage Strengths & Directory Audit Report with CSV Export.
class EmployeeReportScreen extends ConsumerStatefulWidget {
  const EmployeeReportScreen({super.key});

  @override
  ConsumerState<EmployeeReportScreen> createState() => _EmployeeReportScreenState();
}

class _EmployeeReportScreenState extends ConsumerState<EmployeeReportScreen> {
  String _workflowFilter = 'ALL';

  void _exportCsv(BuildContext context, List<EmployeeEfficiencySummary> summaries) {
    final headers = [
      'Full Name',
      'Email',
      'Role',
      'Status',
      'Completed Stages',
      'Cutting Stages',
      'Non-Cutting Stages',
      'In Progress',
      'Rework',
      'Avg Stage Time',
      'Efficiency %',
      'On-Time %',
      'Top Strength Stage',
    ];

    final rows = summaries.map((s) {
      final e = s.employee;
      final top = s.topStrength;
      return [
        e.fullName,
        e.email,
        e.role.value,
        e.isActive ? 'ACTIVE' : 'INACTIVE',
        s.completedStagesCount,
        s.cuttingCompletedCount,
        s.nonCuttingCompletedCount,
        s.inProgressCount,
        s.reworkCount,
        FactoryDateUtils.formatDuration(s.averageStageDuration),
        s.overallEfficiencyPercent != null
            ? '${s.overallEfficiencyPercent!.toStringAsFixed(0)}%'
            : 'N/A',
        s.onTimeRatePercent != null
            ? '${s.onTimeRatePercent!.toStringAsFixed(0)}%'
            : 'N/A',
        top != null
            ? '${top.stageName} (${top.completedCount} done, avg ${FactoryDateUtils.formatDuration(top.averageDuration)})'
            : 'N/A',
      ];
    }).toList();

    final csvString = CsvExporter.generateCsv(headers: headers, rows: rows);

    CsvExportModal.show(
      context,
      title: 'Employee Efficiency & Strengths Report',
      filename: 'employee_efficiency_${DateTime.now().millisecondsSinceEpoch}.csv',
      csvContent: csvString,
      recordCount: summaries.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final employeesAsync = ref.watch(employeesStreamProvider);
    final summaries = ref.watch(employeeEfficiencySummariesProvider(_workflowFilter));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Employee Efficiency & Strengths'),
        actions: [
          employeesAsync.maybeWhen(
            data: (_) => IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.download_rounded),
              onPressed: () => _exportCsv(context, summaries),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: employeesAsync.when(
        loading: () => const LoadingWidget(message: 'Loading workforce efficiency metrics...'),
        error: (err, _) => Center(
          child: Text('Failed to load report: $err', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.error)),
        ),
        data: (employees) {
          if (employees.isEmpty) {
            return Center(
              child: Text('No employees registered.', style: AppTextStyles.bodyMedium),
            );
          }

          final sorted = List<EmployeeEfficiencySummary>.from(summaries)
            ..sort((a, b) {
              final cmp = b.completedStagesCount.compareTo(a.completedStagesCount);
              if (cmp != 0) return cmp;
              return (b.overallEfficiencyPercent ?? 0).compareTo(a.overallEfficiencyPercent ?? 0);
            });

          final totalCompletedStages = sorted.fold<int>(0, (acc, s) => acc + s.completedStagesCount);
          final effValues = sorted
              .where((s) => s.overallEfficiencyPercent != null)
              .map((s) => s.overallEfficiencyPercent!)
              .toList();
          final avgOrgEff = effValues.isNotEmpty
              ? effValues.reduce((a, b) => a + b) / effValues.length
              : null;

          return Column(
            children: [
              // Summary bar
              Container(
                padding: const EdgeInsets.all(16),
                color: AppColors.surface,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text('Total Staff', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('${employees.length}', style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text('Stages Done', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('$totalCompletedStages', style: AppTextStyles.titleMedium.copyWith(color: AppColors.success, fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text('Avg Efficiency', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  avgOrgEff != null ? '${avgOrgEff.toStringAsFixed(0)}%' : '—',
                                  style: AppTextStyles.titleMedium.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final item in const [
                            ('ALL', 'All Workflows'),
                            (ProductionWorkflows.cutting, 'Cutting (14 Stages)'),
                            (ProductionWorkflows.nonCutting, 'Non-Cutting (15 Stages)'),
                          ]) ...[
                            ChoiceChip(
                              label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                              selected: _workflowFilter == item.$1,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setState(() => _workflowFilter = item.$1),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              // Employees Efficiency List
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: sorted.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final summary = sorted[index];
                    final emp = summary.employee;
                    final top = summary.topStrength;
                    final effStr = summary.overallEfficiencyPercent != null
                        ? '${summary.overallEfficiencyPercent!.toStringAsFixed(0)}% eff'
                        : 'No timed data';
                    final effColor = (summary.overallEfficiencyPercent ?? 0) >= 100
                        ? AppColors.success
                        : ((summary.overallEfficiencyPercent ?? 0) >= 75
                            ? AppColors.warning
                            : AppColors.textSecondary);

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: AppColors.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EmployeeDetailsScreen(
                                employee: emp,
                                initialWorkflowFilter: _workflowFilter,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: emp.role == UserRole.admin
                                        ? AppColors.primary.withValues(alpha: 0.2)
                                        : AppColors.secondary.withValues(alpha: 0.2),
                                    child: Icon(
                                      emp.role == UserRole.admin ? Icons.shield_rounded : Icons.person_rounded,
                                      color: emp.role == UserRole.admin ? AppColors.primary : AppColors.secondary,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(emp.fullName, style: AppTextStyles.titleSmall.copyWith(fontWeight: FontWeight.w700)),
                                        Text(emp.email, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: effColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      effStr,
                                      style: AppTextStyles.labelSmall.copyWith(
                                        color: effColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Done: ${summary.completedStagesCount} (${summary.cuttingCompletedCount} Cut, ${summary.nonCuttingCompletedCount} Non-Cut)',
                                    style: AppTextStyles.labelSmall.copyWith(color: AppColors.textPrimary),
                                  ),
                                  Text(
                                    'Avg Time: ${FactoryDateUtils.formatDuration(summary.averageStageDuration)}',
                                    style: AppTextStyles.labelSmall.copyWith(color: AppColors.info, fontWeight: FontWeight.w600),
                                  ),
                                  if (summary.inProgressCount > 0)
                                    Text(
                                      'Active: ${summary.inProgressCount}',
                                      style: AppTextStyles.labelSmall.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                                    ),
                                ],
                              ),
                              if (top != null) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppColors.success.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Top Strength: ${top.stageName} (${top.completedCount} done'
                                    '${top.timedCount > 0 ? ' • avg ${FactoryDateUtils.formatDuration(top.averageDuration)}' : ''})',
                                    style: AppTextStyles.labelSmall.copyWith(
                                      color: AppColors.success,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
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
