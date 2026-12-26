import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/app/theme/theme_mode_provider.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'admin_nav_destination.dart';

/// Modern Enterprise Admin Top Bar chrome conforming to Section A4.
class AdminTopBar extends ConsumerWidget implements PreferredSizeWidget {
  final String currentPath;
  final bool showDrawerButton;

  const AdminTopBar({
    super.key,
    required this.currentPath,
    this.showDrawerButton = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final user = ref.watch(authStateProvider).user;
    final themeMode = ref.watch(themeModeProvider);
    final lowStockAsync = ref.watch(lowStockBalancesStreamProvider);
    final lowStockItems = lowStockAsync.value ?? const <StockBalanceModel>[];
    final isDark = theme.brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 600;
    final showProfileName = screenWidth >= 760;

    final title = AdminNavDestination.getPageTitle(currentPath);
    final subtitle = AdminNavDestination.getPageSubtitle(currentPath);
    final fullName = user?.fullName ?? 'Administrator';
    final initial =
        fullName.trim().isNotEmpty ? fullName.trim()[0].toUpperCase() : 'A';

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outline,
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: preferredSize.height,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 18),
            child: Row(
              children: [
                // 1. Mobile Drawer Hamburger
                if (showDrawerButton) ...[
                  IconButton(
                    icon: const Icon(Icons.menu_rounded),
                    tooltip: 'Open Navigation Drawer',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                  const SizedBox(width: 4),
                ],

                // 2. Page Title & Contextual Subtitle
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isCompact ? 16 : 18,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (!isCompact)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),

                // 3. Organization Context Badge
                if (user?.organizationId.isNotEmpty == true) ...[
                  Tooltip(
                    message: 'Organization: ${user!.organizationId}',
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 7 : 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? tokens.surfaceRaised
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.business_rounded,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          if (!isCompact) ...[
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 140),
                              child: Text(
                                user.organizationId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],

                // 4. Real Low-Stock Alerts Menu (wired to live inventory stream)
                PopupMenuButton<String>(
                  tooltip: lowStockItems.isEmpty
                      ? 'Inventory Alerts (All Optimal)'
                      : 'Low Stock Alerts (${lowStockItems.length})',
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onSelected: (value) {
                    if (value == 'inventory' &&
                        currentPath != RouteNames.adminInventory) {
                      context.go(RouteNames.adminInventory);
                    }
                  },
                  icon: Badge(
                    isLabelVisible: lowStockItems.isNotEmpty,
                    backgroundColor: tokens.danger,
                    label: Text(
                      lowStockItems.length > 99
                          ? '99+'
                          : '${lowStockItems.length}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Icon(
                      lowStockItems.isEmpty
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_active_outlined,
                      size: 20,
                      color: lowStockItems.isEmpty
                          ? theme.colorScheme.onSurfaceVariant
                          : tokens.danger,
                    ),
                  ),
                  itemBuilder: (ctx) {
                    if (lowStockItems.isEmpty) {
                      return [
                        const PopupMenuItem<String>(
                          value: 'inventory',
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                size: 18,
                                color: Color(0xFF15803D),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'All material stock levels optimal',
                                  style: TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ];
                    }

                    return [
                      PopupMenuItem<String>(
                        enabled: false,
                        height: 32,
                        child: Text(
                          'LOW STOCK ALERTS (${lowStockItems.length})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.danger,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const PopupMenuDivider(height: 1),
                      ...lowStockItems.take(4).map(
                            (b) => PopupMenuItem<String>(
                              value: 'inventory',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 16,
                                    color: tokens.danger,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          b.materialName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${b.formattedAvailable} / min ${b.formattedMinimumStock} ${b.unit}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: tokens.danger,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      const PopupMenuDivider(height: 1),
                      PopupMenuItem<String>(
                        value: 'inventory',
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.warehouse_outlined,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Open Inventory Ledger',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ];
                  },
                ),

                // 5. Quick Theme Switcher Popup Menu
                PopupMenuButton<ThemeMode>(
                  tooltip: 'Select Theme Mode',
                  icon: Icon(
                    switch (themeMode) {
                      ThemeMode.light => Icons.light_mode_rounded,
                      ThemeMode.dark => Icons.dark_mode_rounded,
                      ThemeMode.system => Icons.brightness_auto_rounded,
                    },
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onSelected: (mode) {
                    ref.read(themeModeProvider.notifier).setThemeMode(mode);
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: ThemeMode.system,
                      child: Row(
                        children: [
                          const Icon(Icons.brightness_auto_rounded, size: 18),
                          const SizedBox(width: 10),
                          const Text('Follow System'),
                          if (themeMode == ThemeMode.system) ...[
                            const Spacer(),
                            Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: ThemeMode.light,
                      child: Row(
                        children: [
                          const Icon(Icons.light_mode_rounded, size: 18),
                          const SizedBox(width: 10),
                          const Text('Light Mode'),
                          if (themeMode == ThemeMode.light) ...[
                            const Spacer(),
                            Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: ThemeMode.dark,
                      child: Row(
                        children: [
                          const Icon(Icons.dark_mode_rounded, size: 18),
                          const SizedBox(width: 10),
                          const Text('Dark Mode'),
                          if (themeMode == ThemeMode.dark) ...[
                            const Spacer(),
                            Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(width: 4),

                // 6. Account & Session Menu (Profile + Sign Out accessible on all sizes)
                PopupMenuButton<String>(
                  tooltip: 'Account & Session',
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onSelected: (value) async {
                    if (value == 'profile') {
                      if (!currentPath.startsWith(RouteNames.profile)) {
                        context.push(RouteNames.profile);
                      }
                    } else if (value == 'signout') {
                      await _confirmSignOut(context, ref);
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            fullName,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          if (user?.email.isNotEmpty == true)
                            Text(
                              user!.email,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    const PopupMenuItem<String>(
                      value: 'profile',
                      child: Row(
                        children: [
                          Icon(Icons.manage_accounts_outlined, size: 18),
                          SizedBox(width: 10),
                          Text('Profile & Security'),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'signout',
                      child: Row(
                        children: [
                          Icon(
                            Icons.logout_rounded,
                            size: 18,
                            color: tokens.danger,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Sign Out',
                            style: TextStyle(
                              color: tokens.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: showProfileName ? 8 : 4,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: showProfileName
                          ? Border.all(color: theme.colorScheme.outline)
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: isDark
                              ? tokens.surfaceRaised
                              : const Color(0xFF0F766E),
                          child: Text(
                            initial,
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFF2DD4BF)
                                  : Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        if (showProfileName) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: Text(
                              fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final tokens = context.adminTokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Sign Out'),
        content: const Text(
          'Are you sure you want to end your administrative session?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }
}
