import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/core/firebase/firebase_providers.dart';
import 'package:unity/features/auth/presentation/providers/auth_provider.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/bom_document_status.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/jobwork_vendor.dart';
import 'package:unity/features/production/data/models/process_update_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/production/data/repositories/production_repository.dart';

final productionRepositoryProvider = Provider<ProductionRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  return ProductionRepository(firestore: firestore);
});

/// Filter state for bounding production order queries (supports date range and history limit).
class ProductionOrderFilterState {
  final DateTime? startDate;
  final DateTime? endDate;
  final int limit;

  const ProductionOrderFilterState({
    this.startDate,
    this.endDate,
    this.limit = 100,
  });

  ProductionOrderFilterState copyWith({
    DateTime? startDate,
    DateTime? endDate,
    int? limit,
    bool clearDates = false,
  }) {
    return ProductionOrderFilterState(
      startDate: clearDates ? null : (startDate ?? this.startDate),
      endDate: clearDates ? null : (endDate ?? this.endDate),
      limit: limit ?? this.limit,
    );
  }
}

class ProductionOrderFilterNotifier extends Notifier<ProductionOrderFilterState> {
  @override
  ProductionOrderFilterState build() => const ProductionOrderFilterState();

  void update(ProductionOrderFilterState Function(ProductionOrderFilterState) updater) {
    state = updater(state);
  }

  void reset() {
    state = const ProductionOrderFilterState();
  }
}

final productionOrderFilterProvider =
    NotifierProvider<ProductionOrderFilterNotifier, ProductionOrderFilterState>(
  ProductionOrderFilterNotifier.new,
);

/// Real-time stream of recent production orders in the organization, bounded by [productionOrderFilterProvider].
final productionOrdersStreamProvider = StreamProvider<List<ProductionOrder>>((ref) {
  final authState = ref.watch(authStateProvider);
  final orgId = authState.user?.organizationId;

  if (orgId == null || orgId.isEmpty) {
    return Stream.value([]);
  }

  final filter = ref.watch(productionOrderFilterProvider);
  final repository = ref.watch(productionRepositoryProvider);
  return repository.getOrdersStream(
    orgId,
    limit: filter.limit,
    startDate: filter.startDate,
    endDate: filter.endDate,
  );
});

/// Count of active (in production or scheduled) work orders.
final activeProductionOrdersCountProvider = Provider<int>((ref) {
  final ordersAsync = ref.watch(productionOrdersStreamProvider);
  return ordersAsync.maybeWhen(
    data: (orders) => orders.where((o) => !o.isCompleted).length,
    orElse: () => 0,
  );
});

/// Count of completed work orders.
final completedProductionOrdersCountProvider = Provider<int>((ref) {
  final ordersAsync = ref.watch(productionOrdersStreamProvider);
  return ordersAsync.maybeWhen(
    data: (orders) => orders.where((o) => o.isCompleted).length,
    orElse: () => 0,
  );
});

// A stage can be opened from employee tasks even when its order is outside
// the date range or limit of the main production list.
final bomDocumentsProvider = StreamProvider.autoDispose.family<BomDocumentStatus, String>((ref, orderId) {
  final orgId = ref.watch(authStateProvider).user?.organizationId;
  if (orgId == null || orgId.isEmpty || orderId.isEmpty) {
    return Stream.error(StateError('Work order unavailable.'));
  }
  return ref.watch(productionRepositoryProvider).streamBomDocuments(orgId, orderId);
});

/// Work orders where the signed-in employee is specifically assigned to
/// `Quotation issued` or `Customer PO received`.
final assignedBomDocumentOrdersProvider = StreamProvider.autoDispose<List<ProductionOrder>>((ref) {
  final user = ref.watch(authStateProvider).user;
  if (user == null || user.organizationId.isEmpty || user.uid.isEmpty) {
    return Stream.value(const []);
  }
  return ref
      .watch(productionRepositoryProvider)
      .streamAssignedBomDocumentOrders(user.organizationId, user.uid);
});

/// Real-time stream of all snapshotted processes for a single order.
final orderProcessesStreamProvider = StreamProvider.family<List<OrderProcessModel>, String>((ref, orderId) {
  final authState = ref.watch(authStateProvider);
  final orgId = authState.user?.organizationId;

  if (orgId == null || orgId.isEmpty || orderId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getOrderProcessesStream(orgId, orderId);
});

/// Real-time stream of daily update logs for an order stage.
final processUpdatesStreamProvider = StreamProvider.family<List<ProcessUpdateModel>, ({String orderId, String processId})>((ref, arg) {
  final authState = ref.watch(authStateProvider);
  final orgId = authState.user?.organizationId;

  if (orgId == null || orgId.isEmpty || arg.orderId.isEmpty || arg.processId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getProcessUpdatesStream(orgId, arg.orderId, arg.processId);
});

/// Real-time stream of all processes assigned to the currently logged-in employee across active orders.
final employeeAssignedProcessesStreamProvider = StreamProvider<List<OrderProcessModel>>((ref) {
  final authState = ref.watch(authStateProvider);
  final user = authState.user;
  final orgId = user?.organizationId;
  final uid = user?.uid;

  if (orgId == null || orgId.isEmpty || uid == null || uid.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getAssignedProcessesForEmployee(orgId, uid, user?.fullName);
});

/// Real-time stream of all processes (including completed orders) assigned to the logged-in employee.
final employeeAllAssignedProcessesStreamProvider = StreamProvider<List<OrderProcessModel>>((ref) {
  final authState = ref.watch(authStateProvider);
  final user = authState.user;
  final orgId = user?.organizationId;
  final uid = user?.uid;

  if (orgId == null || orgId.isEmpty || uid == null || uid.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getAssignedProcessesForEmployee(orgId, uid, user?.fullName, 50, true);
});

/// Real-time stream of all process stages across all active orders in the organization.
final allActiveProcessesStreamProvider = StreamProvider<List<OrderProcessModel>>((ref) {
  final authState = ref.watch(authStateProvider);
  final user = authState.user;
  final orgId = user?.organizationId;

  if (orgId == null || orgId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getAllActiveProcessesStream(orgId);
});

/// Real-time stream of all process stages across active and completed orders for efficiency evaluation.
final allOrganizationProcessesStreamProvider = StreamProvider<List<OrderProcessModel>>((ref) {
  final authState = ref.watch(authStateProvider);
  final user = authState.user;
  final orgId = user?.organizationId;

  if (orgId == null || orgId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.getAllProcessesStream(orgId);
});

/// Real-time stream of all Jobwork Purchase Orders for an order.
final jobworkVendorsProvider = StreamProvider.autoDispose<VendorDirectory>((ref) {
  final user = ref.watch(authStateProvider).user;
  if (user == null || !user.role.isAdmin || user.organizationId.isEmpty) {
    return Stream.value(const VendorDirectory([], {}));
  }
  return ref.watch(productionRepositoryProvider).streamJobworkVendors(user.organizationId);
});

final jobworkPosStreamProvider = StreamProvider.family<List<JobworkPoModel>, String>((ref, orderId) {
  final authState = ref.watch(authStateProvider);
  final orgId = authState.user?.organizationId;

  if (orgId == null || orgId.isEmpty || orderId.isEmpty) {
    return Stream.value([]);
  }

  final repository = ref.watch(productionRepositoryProvider);
  return repository.streamJobworkPos(orgId, orderId);
});

