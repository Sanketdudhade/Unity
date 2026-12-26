import 'package:flutter/material.dart';
import 'package:unity/app/theme/app_colors.dart';
import 'package:unity/app/theme/app_text_styles.dart';
import 'package:unity/core/utils/date_utils.dart';

/// Reusable Start Date and End Date selector row for stage operator allotment dialogs.
class StageDateRangeFields extends StatelessWidget {
  final DateTime? startDate;
  final DateTime? endDate;
  final bool enabled;
  final ValueChanged<DateTime?> onStartDateChanged;
  final ValueChanged<DateTime?> onEndDateChanged;

  const StageDateRangeFields({
    super.key,
    required this.startDate,
    required this.endDate,
    this.enabled = true,
    required this.onStartDateChanged,
    required this.onEndDateChanged,
  });

  Future<void> _pickStartDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: startDate ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Allotted Start Date',
    );
    if (picked == null) return;
    onStartDateChanged(picked);
    if (endDate != null && endDate!.isBefore(picked)) {
      onEndDateChanged(picked);
    }
  }

  Future<void> _pickEndDate(BuildContext context) async {
    final now = DateTime.now();
    final minDate = startDate ?? DateTime(2020);
    final initial = endDate != null && !endDate!.isBefore(minDate)
        ? endDate!
        : (startDate ?? now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: minDate,
      lastDate: DateTime(2100),
      helpText: 'Allotted End Date',
    );
    if (picked != null) {
      onEndDateChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DateBox(
            label: 'Start Date',
            value: startDate,
            enabled: enabled,
            onTap: () => _pickStartDate(context),
            onClear: startDate != null ? () => onStartDateChanged(null) : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _DateBox(
            label: 'End Date',
            value: endDate,
            enabled: enabled,
            onTap: () => _pickEndDate(context),
            onClear: endDate != null ? () => onEndDateChanged(null) : null,
          ),
        ),
      ],
    );
  }
}

class _DateBox extends StatelessWidget {
  final String label;
  final DateTime? value;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DateBox({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.calendar_today_rounded, size: 16),
          suffixIcon: (enabled && onClear != null)
              ? IconButton(
                  tooltip: 'Clear $label',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: onClear,
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
        child: Text(
          hasValue ? FactoryDateUtils.formatFactoryDate(value) : 'Select date',
          style: AppTextStyles.bodySmall.copyWith(
            color: hasValue
                ? theme.colorScheme.onSurface
                : (isDark ? const Color(0xFF94A3B8) : AppColors.textMuted),
            fontWeight: hasValue ? FontWeight.w600 : FontWeight.normal,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
