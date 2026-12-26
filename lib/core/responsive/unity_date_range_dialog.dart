import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'responsive_dialog.dart';

/// Compact, theme-matched calendar range dialog using Unity's Modern Enterprise tokens.
class UnityDateRangeDialog extends StatefulWidget {
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final DateTime firstDate;
  final DateTime lastDate;

  const UnityDateRangeDialog({
    super.key,
    this.initialStart,
    this.initialEnd,
    required this.firstDate,
    required this.lastDate,
  });

  /// Opens the themed date-range dialog.
  /// Returns `({DateTimeRange? range, bool cleared})`, or `null` if cancelled.
  static Future<({DateTimeRange? range, bool cleared})?> show(
    BuildContext context, {
    DateTime? initialStart,
    DateTime? initialEnd,
    DateTime? firstDate,
    DateTime? lastDate,
  }) {
    final now = DateTime.now();
    return ResponsiveDialog.show<({DateTimeRange? range, bool cleared})>(
      context,
      builder: (_) => UnityDateRangeDialog(
        initialStart: initialStart,
        initialEnd: initialEnd,
        firstDate: firstDate ?? DateTime(2020),
        lastDate: lastDate ?? now.add(const Duration(days: 365)),
      ),
    );
  }

  @override
  State<UnityDateRangeDialog> createState() => _UnityDateRangeDialogState();
}

class _UnityDateRangeDialogState extends State<UnityDateRangeDialog> {
  static final DateFormat _fmt = DateFormat('dd MMM yyyy');

  late DateTime _start;
  late DateTime _end;
  bool _pickingStart = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _start = _clampDate(_dateOnly(widget.initialStart ?? today.subtract(const Duration(days: 6))));
    _end = _clampDate(_dateOnly(widget.initialEnd ?? today));
    if (_end.isBefore(_start)) {
      _end = _start;
    }
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _clampDate(DateTime d) {
    if (d.isBefore(widget.firstDate)) return widget.firstDate;
    if (d.isAfter(widget.lastDate)) return widget.lastDate;
    return d;
  }

  void _applyPreset(int days) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _end = _clampDate(today);
      _start = _clampDate(today.subtract(Duration(days: days - 1)));
      _pickingStart = true;
    });
  }

  void _applyThisMonth() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _start = _clampDate(DateTime(now.year, now.month, 1));
      _end = _clampDate(today);
      _pickingStart = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final activeDate = _clampDate(_pickingStart ? _start : _end);

    return ResponsiveDialog(
      maxWidth: 420,
      maxHeight: 620,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tokens.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.date_range_rounded,
              color: theme.colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('Select Date Range'),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Quick presets
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _PresetMiniChip(label: 'Today', onTap: () => _applyPreset(1)),
              _PresetMiniChip(label: '3 Days', onTap: () => _applyPreset(3)),
              _PresetMiniChip(label: '7 Days', onTap: () => _applyPreset(7)),
              _PresetMiniChip(label: '30 Days', onTap: () => _applyPreset(30)),
              _PresetMiniChip(label: 'This Month', onTap: _applyThisMonth),
            ],
          ),
          const SizedBox(height: 12),

          // From / To toggle pills
          Row(
            children: [
              Expanded(
                child: _DateEndpointPill(
                  label: 'From',
                  value: _fmt.format(_start),
                  isActive: _pickingStart,
                  onTap: () => setState(() => _pickingStart = true),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.arrow_forward_rounded, size: 16),
              ),
              Expanded(
                child: _DateEndpointPill(
                  label: 'To',
                  value: _fmt.format(_end),
                  isActive: !_pickingStart,
                  onTap: () => setState(() => _pickingStart = false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Compact themed calendar
          Container(
            decoration: BoxDecoration(
              color: tokens.surfaceRaised,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: CalendarDatePicker(
              key: ValueKey('unity_cal_$_pickingStart'),
              initialDate: activeDate,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              onDateChanged: (picked) {
                final clean = _dateOnly(picked);
                setState(() {
                  if (_pickingStart) {
                    _start = clean;
                    if (_end.isBefore(_start)) _end = _start;
                    _pickingStart = false;
                  } else {
                    _end = clean;
                    if (_start.isAfter(_end)) _start = _end;
                  }
                });
              },
            ),
          ),
        ],
      ),
      actions: [
        if (widget.initialStart != null || widget.initialEnd != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop((range: null, cleared: true)),
            child: const Text('Clear'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            (range: DateTimeRange(start: _start, end: _end), cleared: false),
          ),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _PresetMiniChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PresetMiniChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
      visualDensity: VisualDensity.compact,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      side: BorderSide(color: theme.colorScheme.outline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onPressed: onTap,
    );
  }
}

class _DateEndpointPill extends StatelessWidget {
  final String label;
  final String value;
  final bool isActive;
  final VoidCallback onTap;

  const _DateEndpointPill({
    required this.label,
    required this.value,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? tokens.primarySoft : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? theme.colorScheme.primary : theme.colorScheme.outline,
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isActive ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
