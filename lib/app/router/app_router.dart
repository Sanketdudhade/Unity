import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:unity/app/router/route_names.dart';
import 'package:unity/core/constants/app_enums.dart';
import 'package:unity/features/admin_dashboard/presentation/screens/admin_dashboard_screen.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/auth/presentation/screens/login_screen.dart';
import 'package:unity/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:unity/features/auth/presentation/screens/splash_screen.dart';
import 'package:unity/features/employee_dashboard/presentation/screens/employee_dashboard_screen.dart';
import 'package:unity/features/employee_dashboard/presentation/views/employee_tasks_view.dart';
import 'package:unity/features/employees/presentation/screens/employee_list_screen.dart';
import 'package:unity/features/inventory/presentation/screens/inventory_screen.dart';
import 'package:unity/features/process_queries/presentation/screens/query_list_screen.dart';
import 'package:unity/features/production/presentation/screens/production_list_screen.dart';
import 'package:unity/features/products/presentation/screens/product_list_screen.dart';
import 'package:unity/features/profile/presentation/screens/profile_screen.dart';
import 'package:unity/features/reports/presentation/screens/reports_screen.dart';
import 'package:unity/features/admin_dashboard/presentation/shell/admin_shell.dart';
import 'package:unity/features/employee_dashboard/presentation/shell/employee_shell.dart';
import 'package:unity/features/billing/presentation/screens/billing_dashboard_screen.dart';
import 'package:unity/features/billing/presentation/screens/invoice_create_edit_screen.dart';
import 'package:unity/features/billing/presentation/screens/invoice_details_screen.dart';
import 'package:unity/features/billing/presentation/screens/quotation_list_screen.dart';
import 'package:unity/features/billing/presentation/screens/quotation_create_edit_screen.dart';
import 'package:unity/features/billing/presentation/screens/quotation_details_screen.dart';

/// Listenable bridge allowing GoRouter to respond reactively to Riverpod auth state updates.
class RouterNotifier extends ChangeNotifier {
  final Ref _ref;

  RouterNotifier(this._ref) {
    _ref.listen<AuthState>(
      authStateProvider,
      (previous, next) => notifyListeners(),
    );
  }
}

final routerNotifierProvider = Provider<RouterNotifier>((ref) {
  return RouterNotifier(ref);
});

/// Central GoRouter provider with strict role-based route protection.
final routerProvider = Provider<GoRouter>((ref) {
  final routerNotifier = ref.watch(routerNotifierProvider);

  return GoRouter(
    initialLocation: RouteNames.splash,
    refreshListenable: routerNotifier,
    redirect: (BuildContext context, GoRouterState state) {
      final authState = ref.read(authStateProvider);
      final status = authState.status;
      final user = authState.user;
      final location = state.matchedLocation;

      final isSplash = location == RouteNames.splash;
      final isLogin = location == RouteNames.login;
      final isForgotPassword = location == RouteNames.forgotPassword;

      // 1. Initializing: stay on splash
      if (status == AuthStatus.initial) {
        return isSplash ? null : RouteNames.splash;
      }

      // 2. Unauthenticated: allow login or forgot password
      if (status == AuthStatus.unauthenticated) {
        return (isLogin || isForgotPassword) ? null : RouteNames.login;
      }

      // 3. Inactive or Error state:
      if (status == AuthStatus.inactive || status == AuthStatus.error) {
        // Allow splash to show the error message card, or stay on login / forgot-password
        if (isSplash || isLogin || isForgotPassword) return null;
        return RouteNames.login;
      }

      // 4. Authenticated: navigate to role-specific dashboard
      if (authState.isAuthenticated && user != null) {
        if (isSplash || isLogin || isForgotPassword) {
          return user.role.isAdmin
              ? RouteNames.adminDashboard
              : RouteNames.employeeDashboard;
        }

        // 4. Role Guards:
        // Employee attempting to access Admin routes -> redirected to employee dashboard
        if (location.startsWith('/admin') && !user.role.isAdmin) {
          return RouteNames.employeeDashboard;
        }

        // Admin attempting to access Employee routes -> redirected to admin dashboard
        if (location.startsWith('/employee') && !user.role.isEmployee) {
          return RouteNames.adminDashboard;
        }

        // Allow navigation to legitimate target (e.g. /profile, /admin/dashboard, /employee/dashboard)
        return null;
      }

      // Default fallback: send unauthenticated users to login (or allow forgot password)
      return (isLogin || isForgotPassword) ? null : RouteNames.login;
    },
    routes: [
      GoRoute(
        path: RouteNames.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RouteNames.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RouteNames.forgotPassword,
        name: RouteNames.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: RouteNames.employeeDashboard,
        builder: (context, state) => const EmployeeDashboardScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return Consumer(
            builder: (context, ref, _) {
              final user = ref.watch(authStateProvider).user;
              if (user != null && !user.role.isAdmin) {
                return EmployeeShell(
                  currentPath: state.matchedLocation,
                  child: child,
                );
              }
              return AdminShell(
                currentPath: state.matchedLocation,
                child: child,
              );
            },
          );
        },
        routes: [
          GoRoute(
            path: RouteNames.adminDashboard,
            builder: (context, state) => const AdminDashboardScreen(),
          ),
          GoRoute(
            path: RouteNames.adminMyTasks,
            builder: (context, state) => const EmployeeTasksView(),
          ),
          GoRoute(
            path: RouteNames.adminEmployees,
            builder: (context, state) => const EmployeeListScreen(),
          ),
          GoRoute(
            path: RouteNames.adminProducts,
            builder: (context, state) => const ProductListScreen(),
          ),
          GoRoute(
            path: RouteNames.adminInventory,
            builder: (context, state) => const InventoryScreen(),
          ),
          GoRoute(
            path: RouteNames.adminProduction,
            builder: (context, state) => const ProductionListScreen(),
          ),
          GoRoute(
            path: RouteNames.adminQueries,
            builder: (context, state) => const QueryListScreen(),
          ),
          GoRoute(
            path: RouteNames.adminReports,
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: RouteNames.adminBilling,
            name: RouteNames.adminBilling,
            builder: (context, state) => const BillingDashboardScreen(),
          ),
          GoRoute(
            path: RouteNames.adminBillingCreate,
            name: RouteNames.adminBillingCreate,
            builder: (context, state) {
              final editId = state.uri.queryParameters['editId'];
              return InvoiceCreateEditScreen(invoiceId: editId);
            },
          ),
          GoRoute(
            path: RouteNames.adminBillingDetails,
            name: RouteNames.adminBillingDetails,
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return InvoiceDetailsScreen(invoiceId: id);
            },
          ),
          GoRoute(
            path: RouteNames.adminQuotations,
            name: RouteNames.adminQuotations,
            builder: (context, state) => const QuotationListScreen(),
          ),
          GoRoute(
            path: RouteNames.adminQuotationCreate,
            name: RouteNames.adminQuotationCreate,
            builder: (context, state) {
              final editId = state.uri.queryParameters['editId'];
              return QuotationCreateEditScreen(quotationId: editId);
            },
          ),
          GoRoute(
            path: RouteNames.adminQuotationDetails,
            name: RouteNames.adminQuotationDetails,
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return QuotationDetailsScreen(quotationId: id);
            },
          ),
          GoRoute(
            path: RouteNames.profile,
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
    ],
  );
});
