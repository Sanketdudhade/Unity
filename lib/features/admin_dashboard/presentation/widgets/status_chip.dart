import 'package:flutter/material.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';

enum StatusVariant {
  success,
  warning,
  error,
  info,
  neutral,
}

/// Reusable Modern Enterprise Status Chip with strong WCAG AA contrast
/// across Light and Dark themes, pairing color with text + icon.
class StatusChip extends StatelessWidget {
  final String label;
  final StatusVariant variant;
  final IconData? icon;

  const StatusChip({
    super.key,
    required this.label,
    required this.variant,
    this.icon,
  });

  factory StatusChip.fromStatus(String status) {
    final normalized = status.trim().toLowerCase();
    switch (normalized) {
      case 'completed':
      case 'active':
      case 'optimal':
      case 'resolved':
      case 'paid':
        return StatusChip(
          label: status.replaceAll('_', ' ').toUpperCase(),
          variant: StatusVariant.success,
          icon: Icons.check_circle_outline_rounded,
        );
      case 'in_production':
      case 'in_progress':
      case 'running':
      case 'in_review':
        return StatusChip(
          label: status.replaceAll('_', ' ').toUpperCase(),
          variant: StatusVariant.info,
          icon: Icons.precision_manufacturing_rounded,
        );
      case 'pending_approval':
        return const StatusChip(
          label: 'NEEDS APPROVAL',
          variant: StatusVariant.warning,
          icon: Icons.approval_rounded,
        );
      case 'scheduled':
      case 'pending':
      case 'assigned':
      case 'paused':
      case 'partial':
      case 'high':
      case 'open':
        return StatusChip(
          label: status.replaceAll('_', ' ').toUpperCase(),
          variant: StatusVariant.warning,
          icon: Icons.schedule_rounded,
        );
      case 'on_hold':
      case 'blocked':
      case 'rework_required':
      case 'error':
      case 'inactive':
      case 'low_stock':
      case 'out_of_stock':
      case 'overdue':
      case 'critical':
      case 'urgent':
      case 'cancelled':
        return StatusChip(
          label: status.replaceAll('_', ' ').toUpperCase(),
          variant: StatusVariant.error,
          icon: Icons.warning_amber_rounded,
        );
      case 'not_started':
      default:
        return StatusChip(
          label: status.replaceAll('_', ' ').toUpperCase(),
          variant: StatusVariant.neutral,
          icon: normalized == 'not_started' ? Icons.radio_button_unchecked_rounded : null,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = context.adminTokens;

    final (Color bg, Color fg) = switch (variant) {
      StatusVariant.success => isDark
          ? (tokens.success.withValues(alpha: 0.18), tokens.success)
          : (const Color(0xFFDCFCE7), tokens.success),
      StatusVariant.warning => isDark
          ? (tokens.warning.withValues(alpha: 0.18), tokens.warning)
          : (const Color(0xFFFEF3C7), tokens.warning),
      StatusVariant.error => isDark
          ? (tokens.danger.withValues(alpha: 0.18), tokens.danger)
          : (const Color(0xFFFEE2E2), tokens.danger),
      StatusVariant.info => isDark
          ? (tokens.info.withValues(alpha: 0.18), tokens.info)
          : (const Color(0xFFE0F2FE), tokens.info),
      StatusVariant.neutral => isDark
          ? (const Color(0xFF1E293B), const Color(0xFFA6B6CB))
          : (const Color(0xFFF1F5F9), const Color(0xFF475569)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
