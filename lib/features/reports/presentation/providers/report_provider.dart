import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/constants/firestore_paths.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/employees/presentation/providers/employee_providers.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:unity/features/process_queries/presentation/providers/query_providers.dart';
import 'package:unity/features/production/presentation/providers/production_providers.dart';
import 'package:unity/features/reports/data/audit_log_service.dart';
import 'package:unity/features/reports/data/employee_efficiency_calculator.dart';
import 'package:unity/features/reports/data/product_report_repository.dart';

/// Executive KPI summary model for live manufacturing operations dashboard.
class ExecutiveKpiSummary {
  final int totalEmployees;
  final int activeEmployees;
  final int totalInventoryItems;
  final int lowStockAlerts;
  final int activeOrders;
  final int completedOrders;
  final int openQueries;

  const ExecutiveKpiSummary({
    required this.totalEmployees,
    required this.activeEmployees,
    required this.totalInventoryItems,
    required this.lowStockAlerts,
    required this.activeOrders,
    required this.completedOrders,
    required this.openQueries,
  });
}

/// Provider aggregating real-time facility KPIs for executive dashboards.
final executiveKpiProvider = Provider<ExecutiveKpiSummary>((ref) {
  final employees = ref.watch(employeesStreamProvider).value ?? [];
  final balances = ref.watch(stockBalancesStreamProvider).value ?? [];
  final orders = ref.watch(productionOrdersStreamProvider).value ?? [];
  final queries = ref.watch(queriesStreamProvider).value ?? [];

  return ExecutiveKpiSummary(
    totalEmployees: employees.length,
    activeEmployees: employees.where((e) => e.isActive).length,
    totalInventoryItems: balances.length,
    lowStockAlerts: balances.where((b) => b.isLowStock).length,
    activeOrders: orders.where((o) => o.isInProduction).length,
    completedOrders: orders.where((o) => o.isCompleted).length,
    openQueries: queries.where((q) => !q.isResolved).length,
  );
});

/// Evaluates employee working efficiency and stage strengths across Cutting & Non-Cutting orders.
/// Filter parameter: 'ALL', 'CUTTING', or 'NON_CUTTING'.
final employeeEfficiencySummariesProvider =
    Provider.family<List<EmployeeEfficiencySummary>, String>((ref, workflowFilter) {
  final employees = ref.watch(employeesStreamProvider).value ?? [];
  final stages = ref.watch(allOrganizationProcessesStreamProvider).value ?? [];
  final orders = ref.watch(productionOrdersStreamProvider).value ?? [];

  return EmployeeEfficiencyCalculator.evaluate(
    employees: employees,
    stages: stages,
    orders: orders,
    workflowFilter: workflowFilter,
  );
});

/// Provider for on-demand Product-Wise report loading & audit logging.
final productReportRepositoryProvider = Provider<ProductReportRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  return ProductReportRepository(firestore: firestore);
});

/// Real-time stream of recent append-only admin/activity audit logs.
final auditLogsStreamProvider = StreamProvider<List<AuditLogEntry>>((ref) {
  final orgId = ref.watch(authStateProvider).user?.organizationId ?? '';
  if (orgId.isEmpty) return Stream.value(const []);

  final firestore = ref.watch(firestoreProvider);
  return firestore
      .collection(FirestorePaths.auditLogsCollection(orgId))
      .orderBy('timestamp', descending: true)
      .limit(200)
      .snapshots()
      .map((snap) => snap.docs.map(AuditLogEntry.fromDoc).toList());
});
