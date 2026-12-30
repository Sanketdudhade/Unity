import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:unity/core/constants/firestore_paths.dart';
import 'package:unity/features/billing/data/models/invoice_model.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/inventory/data/models/stock_movement_model.dart';
import 'package:unity/features/process_queries/data/models/process_query_model.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'product_report_builder.dart';

/// On-demand unbounded Firestore loader for Product-Wise reports & exports.
/// Queries are executed only when the user taps Preview/Export, keeping everyday read costs zero.
class ProductReportRepository {
  final FirebaseFirestore firestore;

  ProductReportRepository({required this.firestore});

  Future<ProductBomModel?> _fetchActiveBom(String orgId, String productId) async {
    final snap = await firestore
        .collection(FirestorePaths.productBomsCollection(orgId, productId))
        .where('isActive', isEqualTo: true)
        .limit(1)
        .get();
    if (snap.docs.isEmpty) return null;
    return ProductBomModel.fromFirestore(snap.docs.first);
  }

  Future<List<OrderProcessModel>> _fetchStagesForOrders(
    String orgId,
    List<ProductionOrder> orders,
  ) async {
    if (orders.isEmpty) return const [];
    final snaps = await Future.wait(
      orders.map(
        (order) => firestore
            .collection(FirestorePaths.orderProcessesCollection(orgId, order.id))
            .get(),
      ),
    );

    final result = <OrderProcessModel>[];
    for (int i = 0; i < orders.length; i++) {
      final orderId = orders[i].id;
      for (final doc in snaps[i].docs) {
        final stage = OrderProcessModel.fromFirestore(doc);
        result.add(stage.orderId.isNotEmpty ? stage : stage.copyWith(orderId: orderId));
      }
    }
    return result;
  }

  Future<ProductReportData> loadSingleProductReport({
    required String orgId,
    required ProductModel product,
    required bool isAdmin,
    required Set<ProductReportSection> sections,
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) async {
    final ordersSnap = await firestore
        .collection(FirestorePaths.productionOrdersCollection(orgId))
        .get();
    final allOrders = ordersSnap.docs.map(ProductionOrder.fromFirestore).toList();

    final matchingOrders = allOrders
        .where((o) => ProductReportBuilder.matchesProductOrder(
              product,
              o,
              includeModifications: includeModifications,
            ))
        .toList();

    final needStages = sections.contains(ProductReportSection.summary) ||
        sections.contains(ProductReportSection.stageTimeline) ||
        sections.contains(ProductReportSection.queriesAndRework);
    final needBom = sections.contains(ProductReportSection.summary) ||
        sections.contains(ProductReportSection.bom);
    final needTx = sections.contains(ProductReportSection.summary) ||
        sections.contains(ProductReportSection.materialUsage);
    final needPos = isAdmin &&
        (sections.contains(ProductReportSection.summary) ||
            sections.contains(ProductReportSection.jobworkPos));
    final needInvoices = isAdmin &&
        (sections.contains(ProductReportSection.summary) ||
            sections.contains(ProductReportSection.invoices));
    final needQueries = sections.contains(ProductReportSection.summary) ||
        sections.contains(ProductReportSection.queriesAndRework);

    final results = await Future.wait([
      needBom ? _fetchActiveBom(orgId, product.id) : Future<ProductBomModel?>.value(null),
      needStages
          ? _fetchStagesForOrders(orgId, matchingOrders)
          : Future<List<OrderProcessModel>>.value(const []),
      needTx
          ? firestore
              .collection(FirestorePaths.inventoryTransactionsCollection(orgId))
              .get()
              .then((s) => s.docs.map(StockTransactionModel.fromFirestore).toList())
          : Future<List<StockTransactionModel>>.value(const []),
      needPos
          ? firestore
              .collection(FirestorePaths.jobworkPosCollection(orgId))
              .get()
              .then((s) => s.docs.map((d) => JobworkPoModel.fromMap(d.data(), d.id)).toList())
          : Future<List<JobworkPoModel>>.value(const []),
      needInvoices
          ? firestore
              .collection(FirestorePaths.invoicesCollection(orgId))
              .get()
              .then((s) => s.docs.map((d) => InvoiceModel.fromMap(d.data(), d.id)).toList())
          : Future<List<InvoiceModel>>.value(const []),
      needQueries
          ? firestore
              .collection(FirestorePaths.processQueriesCollection(orgId))
              .get()
              .then((s) => s.docs.map(ProcessQuery.fromFirestore).toList())
          : Future<List<ProcessQuery>>.value(const []),
    ]);

    return ProductReportBuilder.buildSingleProductReport(
      product: product,
      activeBom: results[0] as ProductBomModel?,
      allOrders: allOrders,
      allStages: results[1] as List<OrderProcessModel>,
      allTransactions: results[2] as List<StockTransactionModel>,
      allJobworkPos: results[3] as List<JobworkPoModel>,
      allInvoices: results[4] as List<InvoiceModel>,
      allQueries: results[5] as List<ProcessQuery>,
      startDate: startDate,
      endDate: endDate,
      includeModifications: includeModifications,
    );
  }

  Future<List<ProductAllSummaryRow>> loadAllProductsSummary({
    required String orgId,
    required List<ProductModel> products,
    required bool isAdmin,
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) async {
    final ordersSnap = await firestore
        .collection(FirestorePaths.productionOrdersCollection(orgId))
        .get();
    final allOrders = ordersSnap.docs.map(ProductionOrder.fromFirestore).toList();

    final results = await Future.wait([
      _fetchStagesForOrders(orgId, allOrders),
      isAdmin
          ? firestore
              .collection(FirestorePaths.jobworkPosCollection(orgId))
              .get()
              .then((s) => s.docs.map((d) => JobworkPoModel.fromMap(d.data(), d.id)).toList())
          : Future<List<JobworkPoModel>>.value(const []),
      isAdmin
          ? firestore
              .collection(FirestorePaths.invoicesCollection(orgId))
              .get()
              .then((s) => s.docs.map((d) => InvoiceModel.fromMap(d.data(), d.id)).toList())
          : Future<List<InvoiceModel>>.value(const []),
      firestore
          .collection(FirestorePaths.processQueriesCollection(orgId))
          .get()
          .then((s) => s.docs.map(ProcessQuery.fromFirestore).toList()),
    ]);

    return ProductReportBuilder.buildAllProductsSummary(
      products: products,
      allOrders: allOrders,
      allStages: results[0] as List<OrderProcessModel>,
      allJobworkPos: results[1] as List<JobworkPoModel>,
      allInvoices: results[2] as List<InvoiceModel>,
      allQueries: results[3] as List<ProcessQuery>,
      startDate: startDate,
      endDate: endDate,
      includeModifications: includeModifications,
    );
  }

  /// Appends an immutable audit entry for bulk product report exports (best-effort).
  Future<void> logExportAudit({
    required String orgId,
    required String actorUid,
    required String actorName,
    required String reportScope,
    required String format,
    DateTime? startDate,
    DateTime? endDate,
    required bool includeModifications,
    required int recordCount,
  }) async {
    try {
      await firestore.collection(FirestorePaths.auditLogsCollection(orgId)).add({
        'actorUid': actorUid,
        'actorName': actorName,
        'action': 'PRODUCT_REPORT_EXPORT',
        'entityType': 'PRODUCT_REPORT',
        'entityId': reportScope,
        'details': {
          'format': format,
          'startDate': startDate?.toIso8601String(),
          'endDate': endDate?.toIso8601String(),
          'includeModifications': includeModifications,
          'recordCount': recordCount,
        },
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Audit logging should never block the user from receiving their saved file.
    }
  }
}
