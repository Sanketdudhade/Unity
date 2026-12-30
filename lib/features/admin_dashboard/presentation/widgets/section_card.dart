import 'package:flutter/material.dart';

/// Modern Enterprise Section Container for grouping content and operational tables.
class SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool inlineHeader;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final IconData? icon;
  final Color? iconColor;
  final int? badgeCount;
  final Color? badgeColor;

  const SectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.inlineHeader = false,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.icon,
    this.iconColor,
    this.badgeCount,
    this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isNarrow = MediaQuery.sizeOf(context).width < 460;
    final effectiveIconColor = iconColor ?? theme.colorScheme.primary;
    final effectiveBadgeColor = badgeColor ?? theme.colorScheme.primary;

    final titleRow = Row(
      children: [
        if (icon != null) ...[
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: effectiveIconColor.withValues(alpha: isDark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 16, color: effectiveIconColor),
          ),
          const SizedBox(width: 10),
        ],
        Flexible(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
              letterSpacing: -0.1,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (badgeCount != null && badgeCount! > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: effectiveBadgeColor.withValues(alpha: isDark ? 0.24 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$badgeCount',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: effectiveBadgeColor,
              ),
            ),
          ),
        ],
      ],
    );

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        titleRow,
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    final headerContent = (isNarrow && !inlineHeader && trailing != null)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleColumn,
              const SizedBox(height: 8),
              trailing!,
            ],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleColumn),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          );

    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outline,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: inlineHeader
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 4)
                : const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: headerContent,
          ),
          Divider(
            color: theme.colorScheme.outline,
            height: 1,
          ),
          Padding(
            padding: padding,
            child: child,
          ),
        ],
      ),
    );
  }
}
