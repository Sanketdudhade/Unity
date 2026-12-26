import 'package:flutter/material.dart';

/// Segment definition for proportional production breakdown charts.
class ProgressChartSegment {
  final String label;
  final int count;
  final Color color;
  final IconData? icon;

  const ProgressChartSegment({
    required this.label,
    required this.count,
    required this.color,
    this.icon,
  });
}

/// Truthful horizontal stacked distribution visualization derived strictly
/// from already-fetched Firestore counts. Never renders fabricated trends.
class ProductionProgressChart extends StatelessWidget {
  final List<ProgressChartSegment> segments;
  final String emptyMessage;
  final bool showZeroSegments;

  const ProductionProgressChart({
    super.key,
    required this.segments,
    this.emptyMessage = 'No operational records available yet.',
    this.showZeroSegments = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final total = segments.fold<int>(0, (sum, s) => sum + s.count);
    final visibleSegments = showZeroSegments
        ? segments
        : segments.where((s) => s.count > 0).toList();

    if (total <= 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 10,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            emptyMessage,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (visibleSegments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildLegend(context, total, visibleSegments),
          ],
        ],
      );
    }

    final nonZero = segments.where((s) => s.count > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              children: [
                for (int i = 0; i < nonZero.length; i++) ...[
                  Expanded(
                    flex: nonZero[i].count,
                    child: Tooltip(
                      message:
                          '${nonZero[i].label}: ${nonZero[i].count} (${((nonZero[i].count / total) * 100).toStringAsFixed(0)}%)',
                      child: Container(color: nonZero[i].color),
                    ),
                  ),
                  if (i < nonZero.length - 1)
                    const SizedBox(width: 2),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _buildLegend(context, total, visibleSegments),
      ],
    );
  }

  Widget _buildLegend(
    BuildContext context,
    int total,
    List<ProgressChartSegment> items,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: items.map((seg) {
        final pct = total > 0 ? ((seg.count / total) * 100).round() : 0;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: seg.count > 0
                ? seg.color.withValues(alpha: isDark ? 0.14 : 0.08)
                : (isDark
                    ? const Color(0xFF1C2B41).withValues(alpha: 0.35)
                    : const Color(0xFFF8FAFC)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: seg.count > 0
                  ? seg.color.withValues(alpha: 0.35)
                  : theme.colorScheme.outline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: seg.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  seg.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${seg.count}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: seg.count > 0
                      ? seg.color
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (total > 0 && seg.count > 0) ...[
                const SizedBox(width: 3),
                Text(
                  '($pct%)',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }
}
