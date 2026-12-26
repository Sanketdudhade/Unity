import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/core/utils/date_utils.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/production/presentation/widgets/process_stage_actions_dialog.dart';
import 'package:unity/features/tasks/presentation/providers/task_providers.dart';

/// Displays completed manufacturing stages, sub-processes, and floor tasks
/// recorded for the signed-in employee.
class EmployeeHistoryView extends ConsumerStatefulWidget {
  const EmployeeHistoryView({super.key});

  @override
  ConsumerState<EmployeeHistoryView> createState() => _EmployeeHistoryViewState();
}

class _EmployeeHistoryViewState extends ConsumerState<EmployeeHistoryView> {
  final TextEditingController _searchController = TextEditingController();
  static const List<String> _filters = ['All', 'Stages', 'Sub-Processes', 'Floor Tasks'];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.adminTokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = ref.watch(filteredEmployeeHistoryProvider);
    final totalCount = ref.watch(employeeHistoryItemsProvider).length;
    final currentFilter = ref.watch(employeeHistoryFilterProvider);
    final allStagesAsync = ref.watch(employeeAllAssignedProcessesStreamProvider);
    final tasksAsync = ref.watch(tasksStreamProvider);
    final isLoading =
        (allStagesAsync.isLoading || tasksAsync.isLoading) && items.isEmpty;

    final cardBorderColor =
        isDark ? const Color(0xFF304155) : const Color(0xFFE2E8F0);
    final primaryTextColor =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final mutedTextColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final horizontalPad = isMobile ? 12.0 : 20.0;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontalPad, isMobile ? 14 : 20, horizontalPad, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.history_rounded,
                        color: tokens.success,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Work History',
                            style: TextStyle(
                              fontSize: isMobile ? 18 : 20,
                              fontWeight: FontWeight.w700,
                              color: primaryTextColor,
                            ),
                          ),
                          Text(
                            '$totalCount completed operation${totalCount == 1 ? '' : 's'} recorded for your account',
                            style: TextStyle(
                              fontSize: isMobile ? 12 : 13,
                              color: mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: tokens.success.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        '${items.length} shown',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.success,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    ref.read(employeeHistorySearchProvider.notifier).state =
                        value;
                  },
                  style: TextStyle(color: primaryTextColor, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search by stage, work order, product, or notes...',
                    hintStyle: TextStyle(color: mutedTextColor, fontSize: 14),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: mutedTextColor,
                      size: 20,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.clear_rounded,
                              color: mutedTextColor,
                              size: 18,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                  .read(employeeHistorySearchProvider.notifier)
                                  .state = '';
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: tokens.surfaceRaised,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: cardBorderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: cardBorderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF0F766E),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _filters.map((filter) {
                      final selected = currentFilter == filter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(filter),
                          selected: selected,
                          onSelected: (_) {
                            ref
                                .read(employeeHistoryFilterProvider.notifier)
                                .state = filter;
                          },
                          selectedColor: const Color(0xFF0F766E),
                          backgroundColor: tokens.surfaceRaised,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : primaryTextColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                          side: BorderSide(
                            color: selected
                                ? const Color(0xFF0F766E)
                                : cardBorderColor,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isLoading)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history_toggle_off_rounded,
                      size: 48,
                      color: mutedTextColor,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      totalCount == 0
                          ? 'No Completed History Yet'
                          : 'No Matching History Records',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: primaryTextColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      totalCount == 0
                          ? 'Completed stages, sub-processes, and floor tasks will be stored here automatically.'
                          : 'Try clearing the search query or switching category filters.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: mutedTextColor),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontalPad, 4, horizontalPad, 28),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final item = items[index];
                return _HistoryRecordCard(
                  item: item,
                  borderColor: cardBorderColor,
                  surfaceColor: tokens.surfaceRaised,
                  primaryTextColor: primaryTextColor,
                  mutedTextColor: mutedTextColor,
                  accentColor: _categoryAccent(item.category, tokens),
                  onTap: (item.stage != null && item.order != null)
                      ? () {
                          ProcessStageActionsDialog.show(
                            context,
                            order: item.order!,
                            process: item.stage!,
                            allStageStatuses: {
                              item.stage!.sequence: item.stage!.status,
                            },
                          );
                        }
                      : null,
                );
              },
            ),
          ),
      ],
    );
  }

  Color _categoryAccent(String category, AdminThemeExtension tokens) {
    switch (category) {
      case 'STAGE':
        return tokens.success;
      case 'SUB_PROCESS':
        return tokens.info;
      default:
        return const Color(0xFF0F766E);
    }
  }
}

class _HistoryRecordCard extends StatelessWidget {
  final EmployeeHistoryItem item;
  final Color borderColor;
  final Color surfaceColor;
  final Color primaryTextColor;
  final Color mutedTextColor;
  final Color accentColor;
  final VoidCallback? onTap;

  const _HistoryRecordCard({
    required this.item,
    required this.borderColor,
    required this.surfaceColor,
    required this.primaryTextColor,
    required this.mutedTextColor,
    required this.accentColor,
    this.onTap,
  });

  String get _categoryLabel {
    switch (item.category) {
      case 'STAGE':
        return 'STAGE';
      case 'SUB_PROCESS':
        return 'SUB-PROCESS';
      default:
        return 'FLOOR TASK';
    }
  }

  @override
  Widget build(BuildContext context) {
    final completedLabel = item.completedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(item.completedAt!)
        : 'Completed';

    return Material(
      color: surfaceColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _categoryLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: accentColor,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 12,
                                color: Colors.green,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'COMPLETED',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.green,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: mutedTextColor,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            completedLabel,
                            style: TextStyle(fontSize: 11.5, color: mutedTextColor),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                item.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: primaryTextColor,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _MetaChip(
                    icon: Icons.inventory_2_outlined,
                    text: '${item.workOrder} • ${item.subtitle}',
                    color: mutedTextColor,
                  ),
                  if (item.targetQty != null && item.targetQty! > 0)
                    _MetaChip(
                      icon: Icons.production_quantity_limits_rounded,
                      text:
                          'Output: ${item.completedQty ?? 0} / ${item.targetQty} ${item.unit}',
                      color: mutedTextColor,
                    ),
                  if (item.startedAt != null)
                    _MetaChip(
                      icon: Icons.play_circle_outline_rounded,
                      text: 'Started: ${FactoryDateUtils.formatFactoryDateTime(item.startedAt)}',
                      color: mutedTextColor,
                    ),
                  if (item.startedAt != null && item.completedAt != null)
                    _MetaChip(
                      icon: Icons.timer_outlined,
                      text:
                          'Time: ${FactoryDateUtils.formatDuration(item.completedAt!.difference(item.startedAt!).isNegative ? Duration.zero : item.completedAt!.difference(item.startedAt!))}',
                      color: accentColor,
                    ),
                ],
              ),
              if (item.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    item.notes,
                    style: TextStyle(fontSize: 12.5, color: mutedTextColor),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _MetaChip({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(text, style: TextStyle(fontSize: 12.5, color: color)),
        ),
      ],
    );
  }
}
