import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unity/app/theme/admin_theme_extension.dart';
import 'package:unity/features/bom/data/models/product_bom_model.dart';
import 'package:unity/features/bom/data/services/bom_upgrade_analyzer.dart';
import 'package:unity/features/inventory/data/models/material_model.dart';
import 'package:unity/features/inventory/data/models/stock_balance_model.dart';
import 'package:unity/features/inventory/presentation/providers/inventory_providers.dart';

/// Interactive tab comparing an Original (Base) BOM vs Modified BOM and
/// analyzing stock availability and newly required materials.
class BomUpgradeAnalysisTab extends ConsumerStatefulWidget {
  final List<ProductBomModel> boms;
  final ProductBomModel currentBom;
  final VoidCallback onOpenModDialog;

  const BomUpgradeAnalysisTab({
    super.key,
    required this.boms,
    required this.currentBom,
    required this.onOpenModDialog,
  });

  @override
  ConsumerState<BomUpgradeAnalysisTab> createState() =>
      _BomUpgradeAnalysisTabState();
}

class _BomUpgradeAnalysisTabState extends ConsumerState<BomUpgradeAnalysisTab> {
  String? _baseBomId;
  late String _targetBomId;
  int _batchMultiplier = 1;
  String _filterMode = 'ALL'; // ALL | CHANGES | PROCUREMENT

  @override
  void initState() {
    super.initState();
    _syncDefaultSelection();
  }

  @override
  void didUpdateWidget(covariant BomUpgradeAnalysisTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boms.length != widget.boms.length ||
        oldWidget.currentBom.id != widget.currentBom.id) {
      _syncDefaultSelection();
    }
  }

  void _syncDefaultSelection() {
    _targetBomId = widget.currentBom.id;
    final sortedAsc = List<ProductBomModel>.from(widget.boms)
      ..sort((a, b) => a.version.compareTo(b.version));
    final others = sortedAsc.where((b) => b.id != _targetBomId).toList();
    if (others.isNotEmpty) {
      // Pick the oldest or immediate previous version as Original/Base comparison
      final older = others.where((b) => b.version < widget.currentBom.version).toList();
      _baseBomId = older.isNotEmpty ? older.last.id : others.first.id;
    } else {
      _baseBomId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.adminTokens;
    final materials =
        ref.watch(materialsStreamProvider).asData?.value ?? const <MaterialModel>[];
    final balances =
        ref.watch(stockBalancesStreamProvider).asData?.value ?? const <StockBalanceModel>[];

    final targetBom = widget.boms.firstWhere(
      (b) => b.id == _targetBomId,
      orElse: () => widget.currentBom,
    );
    final ProductBomModel? baseBom = _baseBomId == null
        ? null
        : widget.boms.where((b) => b.id == _baseBomId).firstOrNull;

    final analysis = BomUpgradeAnalyzer.analyze(
      baseBom: baseBom,
      targetBom: targetBom,
      catalogMaterials: materials,
      stockBalances: balances,
      batchMultiplier: _batchMultiplier,
    );

    final filteredItems = analysis.items.where((item) {
      if (_filterMode == 'CHANGES') {
        return item.changeType != BomChangeType.unchanged;
      }
      if (_filterMode == 'PROCUREMENT') {
        return item.needsNewPurchase;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Controls toolbar
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('base_${baseBom?.id ?? "none"}'),
                  initialValue: baseBom?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Original / Base BOM',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('None (Stock Check Only)', style: TextStyle(fontSize: 12)),
                    ),
                    ...widget.boms.map(
                      (b) => DropdownMenuItem<String?>(
                        value: b.id,
                        child: Text(
                          'V${b.version} (${b.revision})${b.isActive ? ' [Active]' : ''}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                  onChanged: (val) => setState(() => _baseBomId = val),
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('target_${targetBom.id}'),
                  initialValue: targetBom.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Modified / Target BOM',
                    isDense: true,
                  ),
                  items: widget.boms
                      .map(
                        (b) => DropdownMenuItem<String>(
                          value: b.id,
                          child: Text(
                            'V${b.version} (${b.revision})${b.isActive ? ' [Active]' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _targetBomId = val);
                  },
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Batch Qty:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 18),
                    onPressed: _batchMultiplier > 1
                        ? () => setState(() => _batchMultiplier--)
                        : null,
                  ),
                  Text(
                    '$_batchMultiplier',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                    onPressed: () => setState(() => _batchMultiplier = min(999, _batchMultiplier + 1)),
                  ),
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.edit_note_rounded, size: 16),
                label: const Text('Add / Modify BOM'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: widget.onOpenModDialog,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // KPIs + Filter Pills
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _kpiChip('New Added', '${analysis.addedCount}', Colors.green[700]!),
            _kpiChip('Upgraded / Changed', '${analysis.upgradedCount}', Colors.orange[800]!),
            _kpiChip('Removed', '${analysis.removedCount}', Colors.grey[700]!),
            _kpiChip(
              'New / Shortfall Needed',
              '${analysis.procurementAttentionCount}',
              analysis.procurementAttentionCount > 0 ? tokens.danger : tokens.success,
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text('All (${analysis.items.length})', style: const TextStyle(fontSize: 11)),
              selected: _filterMode == 'ALL',
              onSelected: (_) => setState(() => _filterMode = 'ALL'),
            ),
            ChoiceChip(
              label: Text(
                'Changes (${analysis.addedCount + analysis.upgradedCount + analysis.removedCount})',
                style: const TextStyle(fontSize: 11),
              ),
              selected: _filterMode == 'CHANGES',
              onSelected: (_) => setState(() => _filterMode = 'CHANGES'),
            ),
            ChoiceChip(
              label: Text(
                'Need Purchase (${analysis.procurementAttentionCount})',
                style: const TextStyle(fontSize: 11),
              ),
              selected: _filterMode == 'PROCUREMENT',
              onSelected: (_) => setState(() => _filterMode = 'PROCUREMENT'),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Diff + Stock Table
        Expanded(
          child: filteredItems.isEmpty
              ? Center(
                  child: Text(
                    _filterMode == 'CHANGES'
                        ? 'No differences between Original and Modified BOM. Select a different base/target version or click "Add / Modify BOM".'
                        : 'No items match the current filter.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowHeight: 36,
                      dataRowMinHeight: 44,
                      dataRowMaxHeight: 60,
                      columnSpacing: 14,
                      columns: const [
                        DataColumn(label: Text('Change', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('Part & Section', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('Original BOM', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('Modified BOM', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('Inventory Match', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('Req / Avail', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataColumn(label: Text('New Material / Shortfall', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                      ],
                      rows: filteredItems.map((item) {
                        return DataRow(
                          cells: [
                            DataCell(_changeBadge(item.changeType)),
                            DataCell(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${item.detNo}. ${item.nameOfPart}',
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                                  ),
                                  Text(
                                    '${item.kind == 'STANDARD' ? 'STD' : item.sectionOrVendor}${item.changeReasons.isNotEmpty ? ' • ${item.changeReasons.join(', ')}' : ''}',
                                    style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            DataCell(
                              Text(
                                baseBom == null
                                    ? '-'
                                    : '${item.oldMaterialSpec.isEmpty ? '-' : item.oldMaterialSpec} × ${item.oldQty}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            DataCell(
                              Text(
                                item.changeType == BomChangeType.removed
                                    ? '-'
                                    : '${item.newMaterialSpec.isEmpty ? '-' : item.newMaterialSpec} × ${item.newQty}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: item.changeType == BomChangeType.unchanged
                                      ? FontWeight.normal
                                      : FontWeight.bold,
                                ),
                              ),
                            ),
                            DataCell(
                              item.isMappedToCatalog
                                  ? Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          item.linkedMaterialSku ?? item.linkedMaterialName ?? 'Mapped',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                        ),
                                        if (item.matchedByHeuristic)
                                          Text(
                                            'Auto-matched by code/name',
                                            style: TextStyle(fontSize: 10, color: theme.colorScheme.primary),
                                          ),
                                      ],
                                    )
                                  : Text(
                                      'Not in Catalog',
                                      style: TextStyle(fontSize: 11, color: Colors.orange[800], fontWeight: FontWeight.w600),
                                    ),
                            ),
                            DataCell(
                              item.changeType == BomChangeType.removed
                                  ? const Text('-', style: TextStyle(fontSize: 11))
                                  : Text(
                                      '${item.formattedRequired} / ${item.formattedAvailable} ${item.unit}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                            ),
                            DataCell(_procurementCell(item, tokens)),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _kpiChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: color),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  Widget _changeBadge(BomChangeType type) {
    final (label, color) = switch (type) {
      BomChangeType.added => ('NEW', Colors.green[700]!),
      BomChangeType.upgraded => ('UPGRADED', Colors.orange[800]!),
      BomChangeType.removed => ('REMOVED', Colors.grey[700]!),
      BomChangeType.unchanged => ('SAME', Colors.blueGrey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _procurementCell(BomDiffItemAnalysis item, dynamic tokens) {
    if (item.changeType == BomChangeType.removed) {
      return Text('Removed', style: TextStyle(fontSize: 11, color: Colors.grey[600]));
    }
    if (!item.isMappedToCatalog) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.deepOrange.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          'NEW MATERIAL (${item.requiredForBatch} req)',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange[800]),
        ),
      );
    }
    if (item.shortfallBaseUnits > 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: (tokens.danger as Color).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          'SHORT BY ${item.formattedShortfall} ${item.unit}',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: tokens.danger),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: (tokens.success as Color).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'IN STOCK',
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: tokens.success),
      ),
    );
  }
}
