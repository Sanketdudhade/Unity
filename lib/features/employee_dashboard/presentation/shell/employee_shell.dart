import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/responsive/responsive.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employee_dashboard/presentation/providers/employee_dashboard_provider.dart';
import 'package:unity/features/notifications/data/models/app_notification_model.dart';
import 'package:unity/features/notifications/presentation/providers/notification_providers.dart';
import 'package:unity/features/notifications/presentation/screens/notifications_screen.dart';
import 'employee_sidebar.dart';
import 'employee_top_bar.dart';

/// Responsive enterprise application shell for the Employee Terminal.
/// Conforms to Section 4 & Responsive Guidelines:
/// - Android Mobile (< 600px): Scaffold + Drawer + TopBar + Bottom NavigationBar.
/// - Android Tablet (600px - 899px): Collapsed Rail + TopBar.
/// - Small Desktop (900px - 1199px): Compact Sidebar + TopBar.
/// - Windows Desktop (>= 1200px): Persistent Collapsible Sidebar + Desktop Header.
class EmployeeShell extends ConsumerStatefulWidget {
  final String currentPath;
  final Widget child;

  const EmployeeShell({
    super.key,
    this.currentPath = RouteNames.employeeDashboard,
    required this.child,
  });

  @override
  ConsumerState<EmployeeShell> createState() => _EmployeeShellState();
}

class _EmployeeShellState extends ConsumerState<EmployeeShell> {
  bool _isCollapsed = false;
  bool _notificationsSeeded = false;
  String _lastNotificationUserKey = '';
  final Set<String> _seenNotificationIds = <String>{};

  void _toggleCollapse() {
    setState(() {
      _isCollapsed = !_isCollapsed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).user;
    final activeTab = ref.watch(employeeSelectedTabProvider);
    final metrics = ref.watch(employeeSummaryMetricsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Safety fallback: If an admin user opens this directly, render child without constraints
    if (user != null && user.role.isAdmin) {
      return widget.child;
    }

    final userKey = '${user?.organizationId ?? ''}:${user?.uid ?? ''}';
    if (userKey != _lastNotificationUserKey) {
      _lastNotificationUserKey = userKey;
      _notificationsSeeded = false;
      _seenNotificationIds.clear();
    }

    // Show a live in-app banner whenever a new unread notification arrives while signed in.
    ref.listen<AsyncValue<List<AppNotificationModel>>>(
      employeeNotificationsStreamProvider,
      (previous, next) {
        final items = next.asData?.value;
        if (items == null) return;
        if (!_notificationsSeeded) {
          _notificationsSeeded = true;
          _seenNotificationIds.addAll(items.map((n) => n.id));
          return;
        }
        AppNotificationModel? newestUnread;
        for (final item in items) {
          if (_seenNotificationIds.add(item.id) &&
              !item.isRead &&
              newestUnread == null) {
            newestUnread = item;
          }
        }
        if (newestUnread != null && mounted) {
          final messenger = ScaffoldMessenger.maybeOf(context);
          if (messenger == null) return;
          final msg = newestUnread.body.isNotEmpty
              ? '${newestUnread.title}: ${newestUnread.body}'
              : newestUnread.title;
          messenger.showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              behavior: SnackBarBehavior.floating,
              content: Text(
                msg,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              action: SnackBarAction(
                label: 'View',
                onPressed: () {
                  if (mounted) NotificationsScreen.show(context);
                },
              ),
            ),
          );
        }
      },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isMobile = width < ResponsiveBreakpoints.mobileMax;
        final isTablet = width >= ResponsiveBreakpoints.mobileMax &&
            width < ResponsiveBreakpoints.tabletMax;
        final isSmallDesktop = width >= ResponsiveBreakpoints.tabletMax &&
            width < ResponsiveBreakpoints.smallDesktopMax;

        // 1. Mobile Layout (< 600px): Scaffold with Drawer, TopBar, and Bottom NavigationBar
        if (isMobile) {
          // Bottom bar maps Overview (0), Stages (1), Tasks (2), Materials (3), and History (tab 5).
          // If Tab 4 (Tickets) is active from drawer/shortcuts, highlight falls back to Overview.
          final bottomBarIndex = activeTab == 5 ? 4 : (activeTab <= 3 ? activeTab : 0);

          return Scaffold(
            appBar: EmployeeTopBar(
              currentPath: widget.currentPath,
              showDrawerButton: true,
            ),
            drawer: Drawer(
              child: EmployeeSidebar(
                currentPath: widget.currentPath,
                isCollapsed: false,
                isDrawer: true,
              ),
            ),
            body: SafeArea(child: widget.child),
            bottomNavigationBar: NavigationBar(
              selectedIndex: bottomBarIndex,
              onDestinationSelected: (index) {
                ref.read(employeeSelectedTabProvider.notifier).state =
                    index == 4 ? 5 : index;
                if (widget.currentPath != RouteNames.employeeDashboard) {
                  GoRouter.of(context).go(RouteNames.employeeDashboard);
                }
              },
              backgroundColor: isDark ? const Color(0xFF152235) : Colors.white,
              indicatorColor: const Color(0xFF0F766E).withValues(alpha: 0.18),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard_rounded, color: Color(0xFF0F766E)),
                  label: 'Overview',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: metrics.assignedStagesCount > 0,
                    label: Text('${metrics.assignedStagesCount}'),
                    child: const Icon(Icons.precision_manufacturing_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: metrics.assignedStagesCount > 0,
                    label: Text('${metrics.assignedStagesCount}'),
                    child: const Icon(Icons.precision_manufacturing_rounded, color: Color(0xFF0F766E)),
                  ),
                  label: 'Products',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: metrics.activeTasksCount > 0,
                    label: Text('${metrics.activeTasksCount}'),
                    child: const Icon(Icons.assignment_ind_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: metrics.activeTasksCount > 0,
                    label: Text('${metrics.activeTasksCount}'),
                    child: const Icon(Icons.assignment_ind_rounded, color: Color(0xFF0F766E)),
                  ),
                  label: 'Tasks',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.inventory_2_outlined),
                  selectedIcon: Icon(Icons.inventory_2_rounded, color: Color(0xFF0F766E)),
                  label: 'Materials',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history_outlined),
                  selectedIcon: Icon(Icons.history_rounded, color: Color(0xFF0F766E)),
                  label: 'History',
                ),
              ],
            ),
          );
        }

        // 2. Tablet Layout (600px - 899px): Collapsed Rail + TopBar
        if (isTablet) {
          return Scaffold(
            body: Row(
              children: [
                EmployeeSidebar(
                  currentPath: widget.currentPath,
                  isCollapsed: true,
                ),
                Expanded(
                  child: Column(
                    children: [
                      EmployeeTopBar(
                        currentPath: widget.currentPath,
                        showDrawerButton: false,
                      ),
                      Expanded(
                        child: widget.child,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // 3. Small Desktop (900px - 1199px) & Desktop (>= 1200px): Persistent Sidebar with collapse toggle
        final effectiveCollapsed = isSmallDesktop ? true : _isCollapsed;

        return Scaffold(
          body: Row(
            children: [
              EmployeeSidebar(
                currentPath: widget.currentPath,
                isCollapsed: effectiveCollapsed,
                onToggleCollapse: _toggleCollapse,
              ),
              Expanded(
                child: Column(
                  children: [
                    EmployeeTopBar(
                      currentPath: widget.currentPath,
                      showDrawerButton: false,
                    ),
                    Expanded(
                      child: widget.child,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
