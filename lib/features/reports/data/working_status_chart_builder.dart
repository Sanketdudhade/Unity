import 'package:unity/features/production/data/models/order_process_model.dart';
import 'package:unity/features/production/data/models/production_order_model.dart';
import 'package:unity/features/products/data/models/product_model.dart';
import 'product_report_builder.dart';

/// Column definition mirroring the shop-floor "WORKING STATUS CHART" whiteboard.
enum WorkingStatusColumn {
  bom('BOM', isDateColumn: false),
  matOrderDate('MAT. ORDER DATE', isDateColumn: true),
  rawMat('RAW MAT', isDateColumn: false),
  mg('M&G', isDateColumn: false),
  drg2d('2D DRG', isDateColumn: false),
  pillarBushButton('PILLAR / BUSH / BUTTON', isDateColumn: false),
  dro('DRO', isDateColumn: false),
  assly('ASSLY.', isDateColumn: false),
  op3d('3D', isDateColumn: false),
  vmc('VMC', isDateColumn: false),
  ht('H/T', isDateColumn: false),
  wc('W/C', isDateColumn: false),
  fAssly('F.ASSLY', isDateColumn: false),
  trial('TRIAL', isDateColumn: false),
  blankDev('BLANK DEV', isDateColumn: false),
  toolFinalDate('TOOL FINAL DATE', isDateColumn: true);

  final String label;
  final bool isDateColumn;
  const WorkingStatusColumn(this.label, {required this.isDateColumn});
}

/// Visual state rendered in each Working Status Chart cell.
enum WorkingCellState {
  completed,       // ✓ Done
  inProgress,      // ◐ Running
  pendingApproval, // ? Waiting supervisor approval
  blockedOrRework, // ! Blocked or Rework required
  assigned,        // • Assigned / pending start
  notStarted,      // blank / pending
  notApplicable,   // - Stage not part of this workflow
}

/// Single matrix cell value for a work order × whiteboard column.
class WorkingStatusCell {
  final WorkingStatusColumn column;
  final WorkingCellState state;
  final String symbol;
  final OrderProcessModel? stage;

  const WorkingStatusCell({
    required this.column,
    required this.state,
    required this.symbol,
    this.stage,
  });

  bool get isPending =>
      state == WorkingCellState.inProgress ||
      state == WorkingCellState.pendingApproval ||
      state == WorkingCellState.blockedOrRework ||
      state == WorkingCellState.assigned ||
      state == WorkingCellState.notStarted;
}

/// Flattened pending task row for the Pending Tasks view & Excel sheet.
class WorkingStatusPendingTask {
  final int srNo;
  final String utNo;
  final String partNo;
  final String toolName;
  final String productionType;
  final int sequence;
  final String stageName;
  final String assignedOperators;
  final String status;
  final DateTime? plannedEndDate;
  final bool isOverdue;
  final String remark;
  final ProductionOrder order;
  final OrderProcessModel stage;

  const WorkingStatusPendingTask({
    required this.srNo,
    required this.utNo,
    required this.partNo,
    required this.toolName,
    required this.productionType,
    required this.sequence,
    required this.stageName,
    required this.assignedOperators,
    required this.status,
    this.plannedEndDate,
    required this.isOverdue,
    required this.remark,
    required this.order,
    required this.stage,
  });

  bool get isBlockedOrRework =>
      status == 'BLOCKED' || status == 'REWORK_REQUIRED' || stage.showBlockerIndicator;
  bool get isPendingApproval => status == 'PENDING_APPROVAL';
  bool get isInProgress => status == 'IN_PROGRESS';
}

/// Single row in the Working Status Chart matrix (one production order / tool).
class WorkingStatusRow {
  final int srNo;
  final String utNo;
  final String partNo;
  final String toolName;
  final ProductionOrder order;
  final Map<WorkingStatusColumn, WorkingStatusCell> cells;
  final List<WorkingStatusPendingTask> pendingTasks;
  final String remark;

  const WorkingStatusRow({
    required this.srNo,
    required this.utNo,
    required this.partNo,
    required this.toolName,
    required this.order,
    required this.cells,
    required this.pendingTasks,
    required this.remark,
  });

  bool get isCompleted =>
      order.isCompleted || (cells.values.any((c) => c.stage != null) && pendingTasks.isEmpty);
  bool get hasBlockedOrRework => pendingTasks.any((t) => t.isBlockedOrRework);
  bool get hasInProgress => pendingTasks.any((t) => t.isInProgress || t.isPendingApproval);

  String get pendingTasksSummary {
    if (pendingTasks.isEmpty) return 'All Done';
    final labels = pendingTasks.map((t) => _shortStageLabel(t.stageName)).toList();
    if (labels.length <= 4) return labels.join(', ');
    return '${labels.take(4).join(', ')} +${labels.length - 4} more';
  }

  static String _shortStageLabel(String name) {
    final lower = name.toLowerCase();
    if (lower.startsWith('bom')) return 'BOM';
    if (lower.contains('material order')) return 'Mat. Order';
    if (lower.contains('raw material')) return 'Raw Mat';
    if (lower.contains('m&g') || lower.contains('milling')) return 'M&G';
    if (lower.contains('dwg') || lower.contains('drawing')) return '2D DRG';
    if (lower.contains('pillar') || lower.contains('bush')) return 'Pillar/Bush';
    if (lower == 'dro' || lower.contains(' dro')) return 'DRO';
    if (lower.contains('f.asy') || lower.contains('final assembly')) return 'F.ASSLY';
    if (lower.contains('asy') || lower.contains('assembly')) return 'ASSLY';
    if (lower.contains('h/t') || lower.contains('heat treatment')) return 'H/T';
    if (lower.contains('vmc')) return 'VMC';
    if (lower.contains('w/c') || lower.contains('wire cut')) return 'W/C';
    if (lower.contains('trial')) return 'Trial';
    if (lower.contains('blank dev')) return 'Blank Dev';
    if (lower.contains('tool final')) return 'Tool Final';
    if (lower.contains('3d')) return '3D';
    return name;
  }
}

/// Complete aggregated dataset for the Working Status Chart screen and Excel workbook.
class WorkingStatusChartData {
  final List<WorkingStatusRow> rows;
  final List<WorkingStatusPendingTask> pendingTasks;

  const WorkingStatusChartData({
    required this.rows,
    required this.pendingTasks,
  });

  int get totalTools => rows.length;
  int get completedTools => rows.where((r) => r.isCompleted).length;
  int get pendingTools => rows.where((r) => !r.isCompleted).length;
  int get blockedOrReworkCount => pendingTasks.where((t) => t.isBlockedOrRework).length;
  int get totalPendingStages => pendingTasks.length;
}

/// Pure mapper converting Unity production orders + snapshotted stages into the whiteboard chart.
class WorkingStatusChartBuilder {
  WorkingStatusChartBuilder._();

  static String _shortDayMonth(DateTime d) => '${d.day}/${d.month}';

  static int _urgencyRank(WorkingStatusPendingTask task) {
    if (task.isBlockedOrRework) return 0;
    if (task.isPendingApproval) return 1;
    if (task.isOverdue) return 2;
    if (task.isInProgress) return 3;
    if (task.status == 'ASSIGNED') return 4;
    return 5;
  }

  /// Maps a single stage name to its corresponding whiteboard column (null if unmatched).
  static WorkingStatusColumn? mapStageToColumn(OrderProcessModel stage) {
    final lower = stage.name.trim().toLowerCase();
    final stepId = stage.templateStepId.trim().toLowerCase();

    if (lower.startsWith('bom') || lower.contains('bill of material')) {
      return WorkingStatusColumn.bom;
    }
    if (lower.contains('material order')) {
      return WorkingStatusColumn.matOrderDate;
    }
    if (lower.contains('raw material')) {
      return WorkingStatusColumn.rawMat;
    }
    if (lower.contains('m&g') || lower.contains('milling')) {
      return WorkingStatusColumn.mg;
    }
    if (lower.contains('blank dev')) {
      return WorkingStatusColumn.blankDev;
    }
    if (lower.contains('3d') || lower.contains('machine / drawing')) {
      return WorkingStatusColumn.op3d;
    }
    if (lower.contains('dwg') || lower.contains('2d') || lower.contains('drawing')) {
      return WorkingStatusColumn.drg2d;
    }
    if (lower.contains('pillar') || lower.contains('bush') || lower.contains('button')) {
      return WorkingStatusColumn.pillarBushButton;
    }
    if (lower == 'dro' || lower.startsWith('dro ') || lower.contains(' dro')) {
      return WorkingStatusColumn.dro;
    }
    if (lower.contains('f.asy') || lower.contains('final assembly')) {
      return WorkingStatusColumn.fAssly;
    }
    if (lower.contains('asy') || lower.contains('assembly')) {
      return WorkingStatusColumn.assly;
    }
    if (lower.contains('h/t') || lower.contains('heat treat')) {
      return WorkingStatusColumn.ht;
    }
    if (lower.contains('vmc')) {
      return WorkingStatusColumn.vmc;
    }
    if (lower.contains('w/c') || lower.contains('wire cut')) {
      return WorkingStatusColumn.wc;
    }
    if (lower.contains('trial')) {
      return WorkingStatusColumn.trial;
    }
    if (lower.contains('tool final') || lower.contains('dispatch')) {
      return WorkingStatusColumn.toolFinalDate;
    }

    // Fallback by standard CUTTING / NON_CUTTING step IDs
    return switch (stepId) {
      'cut_1' || 'ncut_1' => WorkingStatusColumn.bom,
      'cut_2' || 'ncut_2' => WorkingStatusColumn.matOrderDate,
      'cut_3' || 'ncut_3' => WorkingStatusColumn.rawMat,
      'cut_4' || 'ncut_4' => WorkingStatusColumn.mg,
      'cut_5' || 'ncut_5' => WorkingStatusColumn.drg2d,
      'cut_6' || 'ncut_6' => WorkingStatusColumn.pillarBushButton,
      'cut_7' || 'ncut_7' => WorkingStatusColumn.dro,
      'cut_8' || 'ncut_8' => WorkingStatusColumn.assly,
      'cut_9' || 'ncut_14' => WorkingStatusColumn.ht,
      'cut_10' || 'ncut_9' => WorkingStatusColumn.vmc,
      'ncut_10' => WorkingStatusColumn.op3d,
      'cut_11' || 'ncut_11' => WorkingStatusColumn.wc,
      'cut_12' || 'ncut_12' => WorkingStatusColumn.fAssly,
      'cut_13' || 'ncut_13' => WorkingStatusColumn.trial,
      'cut_14' || 'ncut_15' => WorkingStatusColumn.toolFinalDate,
      _ => null,
    };
  }

  static WorkingStatusCell _cellFromStage(
    WorkingStatusColumn column,
    OrderProcessModel? stage,
  ) {
    if (stage == null) {
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.notApplicable,
        symbol: '-',
      );
    }

    final status = stage.status.toUpperCase();
    if (stage.isCompleted) {
      if (column.isDateColumn) {
        final date = stage.effectiveCompletedAt ?? stage.startedAt ?? stage.plannedEndDate ?? stage.dueAt;
        return WorkingStatusCell(
          column: column,
          state: WorkingCellState.completed,
          symbol: date != null ? _shortDayMonth(date) : '✓',
          stage: stage,
        );
      }
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.completed,
        symbol: '✓',
        stage: stage,
      );
    }

    if (stage.showBlockerIndicator || status == 'REWORK_REQUIRED') {
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.blockedOrRework,
        symbol: '!',
        stage: stage,
      );
    }

    if (stage.isPendingApproval) {
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.pendingApproval,
        symbol: '?',
        stage: stage,
      );
    }

    if (stage.isInProgress) {
      if (column.isDateColumn && stage.startedAt != null) {
        return WorkingStatusCell(
          column: column,
          state: WorkingCellState.inProgress,
          symbol: _shortDayMonth(stage.startedAt!),
          stage: stage,
        );
      }
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.inProgress,
        symbol: '◐',
        stage: stage,
      );
    }

    if (stage.isAssigned || stage.hasAssignedOperator) {
      final assignedDate = stage.plannedStartDate ?? stage.plannedEndDate ?? stage.dueAt;
      if (column.isDateColumn && assignedDate != null) {
        return WorkingStatusCell(
          column: column,
          state: WorkingCellState.assigned,
          symbol: _shortDayMonth(assignedDate),
          stage: stage,
        );
      }
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.assigned,
        symbol: '•',
        stage: stage,
      );
    }

    if (column.isDateColumn && (stage.plannedEndDate ?? stage.dueAt) != null) {
      return WorkingStatusCell(
        column: column,
        state: WorkingCellState.notStarted,
        symbol: _shortDayMonth((stage.plannedEndDate ?? stage.dueAt)!),
        stage: stage,
      );
    }

    return WorkingStatusCell(
      column: column,
      state: WorkingCellState.notStarted,
      symbol: '',
      stage: stage,
    );
  }

  /// Resolves the best PART NO. for an order from the product catalog or order metadata.
  static String _resolvePartNo(ProductionOrder order, List<ProductModel> products) {
    for (final p in products) {
      if (ProductReportBuilder.matchesProductOrder(p, order, includeModifications: true)) {
        if (p.partCode.trim().isNotEmpty) return p.partCode.trim();
      }
    }
    if (order.customerName.trim().isNotEmpty) return order.customerName.trim();
    return ProductionOrder.baseProductName(order.productName);
  }

  /// Builds the full Working Status Chart dataset.
  static WorkingStatusChartData build({
    required List<ProductionOrder> orders,
    required List<OrderProcessModel> stages,
    required List<ProductModel> products,
    DateTime? now,
  }) {
    final referenceNow = now ?? DateTime.now();

    final stagesByOrderId = <String, List<OrderProcessModel>>{};
    for (final s in stages) {
      if (s.orderId.isEmpty) continue;
      stagesByOrderId.putIfAbsent(s.orderId, () => []).add(s);
    }

    final sortedOrders = List<ProductionOrder>.from(orders)
      ..sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        return a.orderNumber.toLowerCase().compareTo(b.orderNumber.toLowerCase());
      });

    final rows = <WorkingStatusRow>[];
    final allPending = <WorkingStatusPendingTask>[];

    for (int idx = 0; idx < sortedOrders.length; idx++) {
      final order = sortedOrders[idx];
      final srNo = idx + 1;
      final orderStages = (stagesByOrderId[order.id] ??
              stagesByOrderId[order.orderNumber] ??
              const <OrderProcessModel>[])
          .toList()
        ..sort((a, b) => a.sequence.compareTo(b.sequence));

      final stageByCol = <WorkingStatusColumn, OrderProcessModel>{};
      for (final s in orderStages) {
        final col = mapStageToColumn(s);
        if (col != null && !stageByCol.containsKey(col)) {
          stageByCol[col] = s;
        }
      }

      final cells = <WorkingStatusColumn, WorkingStatusCell>{
        for (final col in WorkingStatusColumn.values)
          col: _cellFromStage(col, stageByCol[col]),
      };

      final partNo = _resolvePartNo(order, products);
      final orderPending = <WorkingStatusPendingTask>[];
      final remarks = <String>[];
      if (order.notes.trim().isNotEmpty) {
        remarks.add(order.notes.trim());
      }

      for (final s in orderStages) {
        if (s.isCompleted || s.isCancelled) continue;
        final stageRemark = s.reworkReason.trim().isNotEmpty
            ? s.reworkReason.trim()
            : s.notes.trim();
        if (s.reworkReason.trim().isNotEmpty) {
          remarks.add('${s.name}: ${s.reworkReason.trim()}');
        }
        final pending = WorkingStatusPendingTask(
          srNo: srNo,
          utNo: order.orderNumber,
          partNo: partNo,
          toolName: order.productName,
          productionType: order.productionType,
          sequence: s.sequence,
          stageName: s.name,
          assignedOperators: s.assignedOperatorsDisplay,
          status: s.status.toUpperCase(),
          plannedEndDate: s.plannedEndDate ?? s.dueAt,
          isOverdue: s.isOverdue(referenceNow),
          remark: stageRemark,
          order: order,
          stage: s,
        );
        orderPending.add(pending);
        allPending.add(pending);
      }

      rows.add(
        WorkingStatusRow(
          srNo: srNo,
          utNo: order.orderNumber,
          partNo: partNo,
          toolName: order.productName,
          order: order,
          cells: cells,
          pendingTasks: orderPending,
          remark: remarks.join(' | '),
        ),
      );
    }

    allPending.sort((a, b) {
      final rankCmp = _urgencyRank(a).compareTo(_urgencyRank(b));
      if (rankCmp != 0) return rankCmp;
      final aDue = a.plannedEndDate ?? DateTime(2099);
      final bDue = b.plannedEndDate ?? DateTime(2099);
      final dueCmp = aDue.compareTo(bDue);
      if (dueCmp != 0) return dueCmp;
      return a.utNo.compareTo(b.utNo);
    });

    return WorkingStatusChartData(rows: rows, pendingTasks: allPending);
  }
}
