import 'package:unity/features/billing/data/models/invoice_item_model.dart';
import 'package:unity/features/billing/data/models/invoice_model.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/inventory/data/models/stock_movement_model.dart';
import 'package:unity/features/process_queries/data/models/process_query_model.dart';
import 'package:unity/features/production/data/models/jobwork_po_model.dart';
import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';

/// Selectable sections included in a Product-Wise report export.
enum ProductReportSection {
  summary('Summary'),
  workOrders('Work Orders'),
  stageTimeline('Stage Timeline'),
  bom('BOM'),
  materialUsage('Material Usage'),
  jobworkPos('Jobwork POs'),
  invoices('Invoices'),
  queriesAndRework('Queries & Rework');

  final String label;
  const ProductReportSection(this.label);
}

/// Complete aggregated report dataset for a single product.
class ProductReportData {
  final ProductModel product;
  final ProductBomModel? activeBom;
  final List<ProductionOrder> orders;
  final List<({ProductionOrder order, OrderProcessModel stage})> stageRows;
  final List<StockTransactionModel> materialTransactions;
  final List<JobworkPoModel> jobworkPos;
  final List<({InvoiceModel invoice, InvoiceItemModel item})> invoiceLines;
  final List<ProcessQuery> queries;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool includeModifications;

  const ProductReportData({
    required this.product,
    this.activeBom,
    this.orders = const [],
    this.stageRows = const [],
    this.materialTransactions = const [],
    this.jobworkPos = const [],
    this.invoiceLines = const [],
    this.queries = const [],
    this.startDate,
    this.endDate,
    this.includeModifications = true,
  });

  int get totalOrders => orders.length;
  int get modificationOrdersCount => orders.where(_isModificationOrder).length;
  int get completedOrdersCount => orders.where((o) => o.isCompleted).length;
  double get totalTargetQty => orders.fold(0.0, (sum, o) => sum + o.targetQuantity);
  double get totalCompletedQty => orders.fold(0.0, (sum, o) => sum + o.completedQuantity);
  int get overdueStagesCount => stageRows.where((r) => r.stage.isOverdue()).length;
  int get activeStagesCount => stageRows.where((r) => r.stage.isInProgress || r.stage.isPendingApproval).length;
  int get reworkStagesCount => stageRows.where((r) => r.stage.isReworkRequired || r.stage.reworkReason.trim().isNotEmpty).length;
  double get totalJobworkSpend => jobworkPos
      .where((po) => po.status.toUpperCase() != 'CANCELLED')
      .fold(0.0, (sum, po) => sum + po.grandTotal);
  double get totalBilledAmount => invoiceLines
      .where((l) => !l.invoice.isCancelled)
      .fold(0.0, (sum, l) => sum + l.item.totalAmount);
  int get openQueriesCount => queries.where((q) => !q.isResolved).length;

  static bool _isModificationOrder(ProductionOrder order) {
    return (order.modificationNumber != null && order.modificationNumber! > 0) ||
        (order.parentOrderId != null && order.parentOrderId!.trim().isNotEmpty) ||
        ProductionOrder.baseProductName(order.productName).toLowerCase() !=
            order.productName.trim().toLowerCase();
  }
}

/// Summary row for the All Products comparison export.
class ProductAllSummaryRow {
  final ProductModel product;
  final int ordersCount;
  final int modOrdersCount;
  final int completedOrdersCount;
  final double targetQty;
  final double completedQty;
  final int activeStagesCount;
  final int overdueStagesCount;
  final double jobworkSpend;
  final double billedAmount;
  final int openIssuesCount;

  const ProductAllSummaryRow({
    required this.product,
    required this.ordersCount,
    required this.modOrdersCount,
    required this.completedOrdersCount,
    required this.targetQty,
    required this.completedQty,
    required this.activeStagesCount,
    required this.overdueStagesCount,
    required this.jobworkSpend,
    required this.billedAmount,
    required this.openIssuesCount,
  });
}

/// Pure aggregator joining Unity ERP records into product-wise report models.
class ProductReportBuilder {
  ProductReportBuilder._();

  static String _norm(String value) => value.trim().toLowerCase();

  static DateTime? _dateOnlyStart(DateTime? d) =>
      d == null ? null : DateTime(d.year, d.month, d.day);

  static DateTime? _dateOnlyEnd(DateTime? d) =>
      d == null ? null : DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  static bool _inRange(DateTime? candidate, DateTime? start, DateTime? end) {
    if (start == null && end == null) return true;
    if (candidate == null) return false;
    if (start != null && candidate.isBefore(start)) return false;
    if (end != null && candidate.isAfter(end)) return false;
    return true;
  }

  /// Matches a [ProductionOrder] to a [ProductModel].
  /// Because orders currently reference products by name / BOM rather than productId,
  /// matching supports normalized base name (grouping `- Mod N` when enabled),
  /// part code, and active BOM ID.
  static bool matchesProductOrder(
    ProductModel product,
    ProductionOrder order, {
    bool includeModifications = true,
  }) {
    final prodName = _norm(product.name);
    final prodCode = _norm(product.partCode);
    final activeBomId = _norm(product.activeBomId ?? '');

    final rawOrderName = _norm(order.productName);
    final normalizedOrderName = includeModifications
        ? _norm(ProductionOrder.baseProductName(order.productName))
        : rawOrderName;

    if (prodName.isNotEmpty && normalizedOrderName == prodName) {
      return true;
    }
    if (prodCode.isNotEmpty && normalizedOrderName == prodCode) {
      return true;
    }
    if (activeBomId.isNotEmpty && _norm(order.bomId ?? '') == activeBomId) {
      if (includeModifications || !ProductReportData._isModificationOrder(order)) {
        return true;
      }
    }
    return false;
  }

  static bool _matchesOrderRef(String? ref, Set<String> orderIds, Set<String> orderNumbers) {
    final clean = _norm(ref ?? '');
    if (clean.isEmpty) return false;
    return orderIds.contains(clean) || orderNumbers.contains(clean);
  }

  static bool _matchesProductInvoiceItem(ProductModel product, InvoiceItemModel item) {
    final prodId = _norm(product.id);
    final prodCode = _norm(product.partCode);
    final prodName = _norm(product.name);

    final itemProdId = _norm(item.productId ?? '');
    final itemCode = _norm(item.productCode ?? '');
    final itemDesc = _norm(item.description);

    if (prodId.isNotEmpty && itemProdId == prodId) return true;
    if (prodCode.isNotEmpty && itemCode == prodCode) return true;
    if (prodName.isNotEmpty && itemDesc == prodName) return true;
    if (prodName.isNotEmpty && itemDesc.contains(prodName)) return true;
    if (prodCode.isNotEmpty && itemDesc.contains(prodCode)) return true;
    return false;
  }

  /// Builds a full report snapshot for a single [product].
  static ProductReportData buildSingleProductReport({
    required ProductModel product,
    ProductBomModel? activeBom,
    required List<ProductionOrder> allOrders,
    required List<OrderProcessModel> allStages,
    required List<StockTransactionModel> allTransactions,
    required List<JobworkPoModel> allJobworkPos,
    required List<InvoiceModel> allInvoices,
    required List<ProcessQuery> allQueries,
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) {
    final start = _dateOnlyStart(startDate);
    final end = _dateOnlyEnd(endDate);

    final matchedOrders = allOrders.where((o) {
      if (!matchesProductOrder(product, o, includeModifications: includeModifications)) {
        return false;
      }
      final refDate = o.startDate ?? o.dueDate ?? o.updatedAt;
      return _inRange(refDate, start, end);
    }).toList()
      ..sort((a, b) => (b.startDate ?? b.updatedAt ?? DateTime(2000))
          .compareTo(a.startDate ?? a.updatedAt ?? DateTime(2000)));

    final orderById = <String, ProductionOrder>{};
    final orderByNumber = <String, ProductionOrder>{};
    final orderIds = <String>{};
    final orderNumbers = <String>{};
    for (final o in matchedOrders) {
      final idKey = _norm(o.id);
      final numKey = _norm(o.orderNumber);
      if (idKey.isNotEmpty) {
        orderById[idKey] = o;
        orderIds.add(idKey);
      }
      if (numKey.isNotEmpty) {
        orderByNumber[numKey] = o;
        orderNumbers.add(numKey);
      }
    }

    final stageRows = <({ProductionOrder order, OrderProcessModel stage})>[];
    for (final s in allStages) {
      final order = orderById[_norm(s.orderId)] ?? orderByNumber[_norm(s.orderId)];
      if (order != null) {
        stageRows.add((order: order, stage: s));
      }
    }
    stageRows.sort((a, b) {
      final orderCmp = a.order.orderNumber.compareTo(b.order.orderNumber);
      if (orderCmp != 0) return orderCmp;
      return a.stage.sequence.compareTo(b.stage.sequence);
    });

    final matchedTransactions = allTransactions.where((tx) {
      if (!_matchesOrderRef(tx.orderId, orderIds, orderNumbers)) return false;
      return _inRange(tx.createdAt, start, end);
    }).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));

    final prodNameNorm = _norm(product.name);
    final prodCodeNorm = _norm(product.partCode);
    final matchedPos = allJobworkPos.where((po) {
      final matchesOrder = _matchesOrderRef(po.orderId, orderIds, orderNumbers) ||
          _matchesOrderRef(po.orderNumber, orderIds, orderNumbers);
      final poProdName = includeModifications
          ? _norm(ProductionOrder.baseProductName(po.productName))
          : _norm(po.productName);
      final matchesName = (prodNameNorm.isNotEmpty && poProdName == prodNameNorm) ||
          (prodCodeNorm.isNotEmpty && poProdName == prodCodeNorm);
      // When date filtering is active, filter POs by PO date; keep order-linked POs inside range.
      if (!matchesOrder && !matchesName) return false;
      return _inRange(po.date, start, end);
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final matchedInvoiceLines = <({InvoiceModel invoice, InvoiceItemModel item})>[];
    for (final inv in allInvoices) {
      if (!_inRange(inv.invoiceDate, start, end)) continue;
      for (final item in inv.items) {
        if (_matchesProductInvoiceItem(product, item)) {
          matchedInvoiceLines.add((invoice: inv, item: item));
        }
      }
    }
    matchedInvoiceLines.sort((a, b) => b.invoice.invoiceDate.compareTo(a.invoice.invoiceDate));

    final matchedQueries = allQueries.where((q) {
      if (!_matchesOrderRef(q.workOrder, orderIds, orderNumbers)) return false;
      return _inRange(q.createdAt ?? q.updatedAt, start, end);
    }).toList()
      ..sort((a, b) => (b.createdAt ?? b.updatedAt ?? DateTime(2000))
          .compareTo(a.createdAt ?? a.updatedAt ?? DateTime(2000)));

    return ProductReportData(
      product: product,
      activeBom: activeBom,
      orders: matchedOrders,
      stageRows: stageRows,
      materialTransactions: matchedTransactions,
      jobworkPos: matchedPos,
      invoiceLines: matchedInvoiceLines,
      queries: matchedQueries,
      startDate: start,
      endDate: end,
      includeModifications: includeModifications,
    );
  }

  /// Builds a one-row-per-product comparison summary across [products].
  static List<ProductAllSummaryRow> buildAllProductsSummary({
    required List<ProductModel> products,
    required List<ProductionOrder> allOrders,
    required List<OrderProcessModel> allStages,
    required List<JobworkPoModel> allJobworkPos,
    required List<InvoiceModel> allInvoices,
    required List<ProcessQuery> allQueries,
    DateTime? startDate,
    DateTime? endDate,
    bool includeModifications = true,
  }) {
    return products.map((product) {
      final report = buildSingleProductReport(
        product: product,
        allOrders: allOrders,
        allStages: allStages,
        allTransactions: const [],
        allJobworkPos: allJobworkPos,
        allInvoices: allInvoices,
        allQueries: allQueries,
        startDate: startDate,
        endDate: endDate,
        includeModifications: includeModifications,
      );

      return ProductAllSummaryRow(
        product: product,
        ordersCount: report.totalOrders,
        modOrdersCount: report.modificationOrdersCount,
        completedOrdersCount: report.completedOrdersCount,
        targetQty: report.totalTargetQty,
        completedQty: report.totalCompletedQty,
        activeStagesCount: report.activeStagesCount,
        overdueStagesCount: report.overdueStagesCount,
        jobworkSpend: report.totalJobworkSpend,
        billedAmount: report.totalBilledAmount,
        openIssuesCount: report.openQueriesCount,
      );
    }).toList()
      ..sort((a, b) => a.product.partCode.toLowerCase().compareTo(b.product.partCode.toLowerCase()));
  }
}
