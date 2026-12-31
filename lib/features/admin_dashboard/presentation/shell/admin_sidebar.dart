import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/app/theme/theme_mode_provider.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'admin_nav_destination.dart';

/// Modern Enterprise Admin Sidebar chrome conforming to Section A4.
class AdminSidebar extends ConsumerWidget {
  final String currentPath;
  final bool isCollapsed;
  final VoidCallback? onToggleCollapse;
  final bool isDrawer;

  const AdminSidebar({
    super.key,
    required this.currentPath,
    this.isCollapsed = false,
    this.onToggleCollapse,
    this.isDrawer = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.adminTokens;
    final user = ref.watch(authStateProvider).user;
    final lowStockCount = ref.watch(lowStockCountProvider);
    final myTasksCount = ref.watch(assignedTaskCountProvider);
    final themeMode = ref.watch(themeModeProvider);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sidebarBorderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFF1E2D4A);

    const groups = ['Overview', 'Operations', 'Management', 'Insights'];

    return AnimatedContainer(
      duration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: isDrawer ? 268 : (isCollapsed ? 74 : 256),
      decoration: BoxDecoration(
        color: tokens.sidebarBackground,
        border: Border(
          right: BorderSide(
            color: sidebarBorderColor,
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: isDrawer,
        bottom: isDrawer,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final effectiveCollapsed =
                isCollapsed || constraints.maxWidth < 220;

            return Column(
              children: [
                // 1. Sidebar Brand Header
                _buildBrandHeader(context, effectiveCollapsed),

                Divider(color: sidebarBorderColor, height: 1),

                // 2. Navigation Items (Grouped)
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    children: [
                      for (int g = 0; g < groups.length; g++) ...[
                        if (!effectiveCollapsed)
                          Padding(
                            padding:
                                EdgeInsets.fromLTRB(16, g == 0 ? 4 : 14, 16, 6),
                            child: Text(
                              groups[g].toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                              ),
                            ),
                          )
                        else if (g > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 6,
                            ),
                            child: Divider(
                              color: sidebarBorderColor,
                              height: 1,
                            ),
                          ),
                        ...AdminNavDestination.all
                            .where((d) => d.group == groups[g])
                            .map((dest) {
                          final isSelected = currentPath.startsWith(dest.route);
                          final badge = switch (dest.route) {
                            RouteNames.adminInventory when lowStockCount > 0 =>
                              lowStockCount,
                            RouteNames.adminMyTasks when myTasksCount > 0 =>
                              myTasksCount,
                            _ => null,
                          };

                          return _NavItemTile(
                            destination: dest,
                            isSelected: isSelected,
                            isCollapsed: effectiveCollapsed,
                            badgeCount: badge,
                            onTap: () {
                              final router = GoRouter.of(context);
                              if (isDrawer) Navigator.of(context).pop();
                              if (currentPath != dest.route) {
                                router.go(dest.route);
                              }
                            },
                          );
                        }),
                      ],
                    ],
                  ),
                ),

                Divider(color: sidebarBorderColor, height: 1),

                // 3. Bottom Footer (Inline Theme Switcher, Profile & Sign Out)
                _buildFooter(
                  context,
                  ref,
                  user,
                  themeMode,
                  effectiveCollapsed,
                  sidebarBorderColor,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBrandHeader(BuildContext context, bool isCollapsed) {
    return Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: isCollapsed ? 10 : 16),
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisAlignment:
            isCollapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2DD4BF).withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/icons/app_icon.png',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                color: const Color(0xFF0F766E),
                child: const Icon(
                  Icons.precision_manufacturing_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
            ),
          ),
          if (!isCollapsed) ...[
            const SizedBox(width: 11),
            const Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'UNITY',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  Text(
                    'Manufacturing ERP',
                    style: TextStyle(
                      color: Color(0xFF2DD4BF),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (onToggleCollapse != null && !isDrawer)
              IconButton(
                tooltip: 'Collapse Sidebar',
                icon: const Icon(
                  Icons.menu_open_rounded,
                  color: Color(0xFFA6B6CB),
                  size: 19,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: onToggleCollapse,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(
    BuildContext context,
    WidgetRef ref,
    dynamic user,
    ThemeMode themeMode,
    bool isCollapsed,
    Color borderColor,
  ) {
    final fullName = (user?.fullName as String?) ?? '';
    final initial =
        fullName.trim().isNotEmpty ? fullName.trim()[0].toUpperCase() : 'A';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isCollapsed ? 8 : 12,
        vertical: 10,
      ),
      color: Colors.black.withValues(alpha: 0.14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Expand sidebar button when collapsed
          if (onToggleCollapse != null && isCollapsed && !isDrawer) ...[
            IconButton(
              tooltip: 'Expand Sidebar',
              icon: const Icon(
                Icons.keyboard_double_arrow_right_rounded,
                color: Color(0xFFA6B6CB),
                size: 19,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: onToggleCollapse,
            ),
            const SizedBox(height: 4),
          ],

          // Theme Switcher: Inline Segmented Control (expanded) or PopupMenu (collapsed)
          if (!isCollapsed)
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1220).withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  _ThemeModeSegment(
                    icon: Icons.brightness_auto_rounded,
                    label: 'System',
                    isSelected: themeMode == ThemeMode.system,
                    onTap: () => ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(ThemeMode.system),
                  ),
                  _ThemeModeSegment(
                    icon: Icons.light_mode_rounded,
                    label: 'Light',
                    isSelected: themeMode == ThemeMode.light,
                    onTap: () => ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(ThemeMode.light),
                  ),
                  _ThemeModeSegment(
                    icon: Icons.dark_mode_rounded,
                    label: 'Dark',
                    isSelected: themeMode == ThemeMode.dark,
                    onTap: () => ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(ThemeMode.dark),
                  ),
                ],
              ),
            )
          else
            PopupMenuButton<ThemeMode>(
              tooltip: 'Theme Mode',
              icon: Icon(
                switch (themeMode) {
                  ThemeMode.light => Icons.light_mode_rounded,
                  ThemeMode.dark => Icons.dark_mode_rounded,
                  ThemeMode.system => Icons.brightness_auto_rounded,
                },
                size: 19,
                color: const Color(0xFFA6B6CB),
              ),
              onSelected: (mode) =>
                  ref.read(themeModeProvider.notifier).setThemeMode(mode),
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: ThemeMode.system,
                  child: _buildThemeMenuItem(
                    Icons.brightness_auto_rounded,
                    'Follow System',
                    themeMode == ThemeMode.system,
                  ),
                ),
                PopupMenuItem(
                  value: ThemeMode.light,
                  child: _buildThemeMenuItem(
                    Icons.light_mode_rounded,
                    'Light Mode',
                    themeMode == ThemeMode.light,
                  ),
                ),
                PopupMenuItem(
                  value: ThemeMode.dark,
                  child: _buildThemeMenuItem(
                    Icons.dark_mode_rounded,
                    'Dark Mode',
                    themeMode == ThemeMode.dark,
                  ),
                ),
              ],
            ),

          const SizedBox(height: 8),

          // User Profile & Sign Out Row
          if (isCollapsed) ...[
            Tooltip(
              message:
                  '${fullName.isNotEmpty ? fullName : "Administrator"} • Open Profile',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final router = GoRouter.of(context);
                  if (isDrawer) Navigator.of(context).pop();
                  router.push(RouteNames.profile);
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: CircleAvatar(
                    radius: 15,
                    backgroundColor: const Color(0xFF0F766E),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            IconButton(
              tooltip: 'Sign Out',
              icon: const Icon(
                Icons.logout_rounded,
                size: 18,
                color: Color(0xFFA6B6CB),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () => _confirmSignOut(context, ref),
            ),
          ] else
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final router = GoRouter.of(context);
                  if (isDrawer) Navigator.of(context).pop();
                  router.push(RouteNames.profile);
                },
                hoverColor: Colors.white.withValues(alpha: 0.06),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: const Color(0xFF0F766E),
                        child: Text(
                          initial,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fullName.isNotEmpty ? fullName : 'Administrator',
                              style: const TextStyle(
                                color: Color(0xFFE8EEF7),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const Text(
                              'ADMIN',
                              style: TextStyle(
                                color: Color(0xFF2DD4BF),
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sign Out',
                        icon: const Icon(
                          Icons.logout_rounded,
                          size: 17,
                          color: Color(0xFFA6B6CB),
                        ),
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 30, minHeight: 30),
                        onPressed: () => _confirmSignOut(context, ref),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildThemeMenuItem(IconData icon, String label, bool isSelected) {
    return Row(
      children: [
        Icon(icon, size: 17),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 13)),
        if (isSelected) ...[
          const Spacer(),
          const Icon(Icons.check_rounded, size: 16, color: Color(0xFF0F766E)),
        ],
      ],
    );
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Sign Out'),
        content: const Text(
            'Are you sure you want to end your administrative session?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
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

class _ThemeModeSegment extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ThemeModeSegment({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Tooltip(
        message: '$label theme',
        child: Material(
          color: isSelected
              ? const Color(0xFF0F766E).withValues(alpha: 0.35)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 13,
                    color: isSelected
                        ? const Color(0xFF2DD4BF)
                        : const Color(0xFFA6B6CB),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFFA6B6CB),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItemTile extends StatelessWidget {
  final AdminNavDestination destination;
  final bool isSelected;
  final bool isCollapsed;
  final int? badgeCount;
  final VoidCallback onTap;

  const _NavItemTile({
    required this.destination,
    required this.isSelected,
    required this.isCollapsed,
    this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeBg = const Color(0xFF0F766E).withValues(alpha: 0.24);
    const activeBorder = Color(0xFF2DD4BF);
    final textStyle = TextStyle(
      color: isSelected ? Colors.white : const Color(0xFFA6B6CB),
      fontSize: 13,
      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
    );

    final iconWidget = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(
          isSelected ? destination.selectedIcon : destination.icon,
          size: 19,
          color: isSelected ? activeBorder : const Color(0xFFA6B6CB),
        ),
        if (isCollapsed && badgeCount != null && badgeCount! > 0)
          Positioned(
            right: -5,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFB91C1C),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                badgeCount! > 99 ? '99+' : '$badgeCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );

    final tile = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCollapsed ? 8 : 10,
        vertical: 2,
      ),
      child: Material(
        color: isSelected ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          hoverColor: Colors.white.withValues(alpha: 0.06),
          focusColor: Colors.white.withValues(alpha: 0.1),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isCollapsed ? 0 : 12,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: isSelected && !isCollapsed
                  ? const Border(
                      left: BorderSide(color: activeBorder, width: 3),
                    )
                  : null,
            ),
            child: Row(
              mainAxisAlignment: isCollapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                iconWidget,
                if (!isCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      destination.title,
                      style: textStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (badgeCount != null && badgeCount! > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFB91C1C),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        badgeCount! > 99 ? '99+' : '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (isCollapsed) {
      return Tooltip(
        message: badgeCount != null && badgeCount! > 0
            ? '${destination.title} ($badgeCount)'
            : destination.title,
        waitDuration: const Duration(milliseconds: 250),
        child: tile,
      );
    }

    return tile;
  }
}
