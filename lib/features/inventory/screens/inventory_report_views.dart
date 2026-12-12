import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/utils/csv_download_helper.dart';
import '../models/inventory_movement_model.dart';
import '../models/inventory_receipt_model.dart';
import '../models/raw_material_model.dart';
import '../models/recipe_model.dart';
import '../services/restaurant_inventory_service.dart';
import '../widgets/inventory_ui_components.dart';
import 'stock_operation_forms.dart';

Future<void> _exportCsvRows({
  required BuildContext context,
  required String filename,
  required String title,
  required List<List<dynamic>> rows,
}) async {
  if (rows.length <= 1) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No records available to export for the selected filters.'),
          backgroundColor: InventoryUiPalette.amber,
        ),
      );
    }
    return;
  }

  final buf = StringBuffer('\uFEFF');
  for (final row in rows) {
    buf.writeln(row.map((f) => '"${f.toString().replaceAll('"', '""')}"').join(','));
  }

  try {
    final csvContent = buf.toString();
    final result = await CsvDownloadHelper.saveCsvFile(
      fileName: filename,
      content: csvContent,
      dialogTitle: 'Save $title',
      shareText: 'Apna POS $title',
    );
    if (!result.saved || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported $title:\n$filename'),
        backgroundColor: const Color(0xFF107C41),
        behavior: SnackBarBehavior.floating,
        action: result.usedShareFallback
            ? null
            : SnackBarAction(
                label: 'SHARE',
                textColor: Colors.white,
                onPressed: () => CsvDownloadHelper.shareCsvContent(
                  fileName: filename,
                  content: csvContent,
                  shareText: 'Apna POS $title',
                ),
              ),
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export error: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }
}

// =============================================================================
// 1. STOCK SUMMARY REPORT SCREEN (Mockup Screen 10)
// =============================================================================

class StockSummaryReportScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final String currencySymbol;

  const StockSummaryReportScreen({
    super.key,
    required this.rawMaterials,
    this.currencySymbol = '₹',
  });

  @override
  State<StockSummaryReportScreen> createState() => _StockSummaryReportScreenState();
}

class _StockSummaryReportScreenState extends State<StockSummaryReportScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';
  String _categoryFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> get _categories {
    final set = <String>{'All'};
    for (final m in widget.rawMaterials) {
      if (m.category.trim().isNotEmpty) set.add(m.category);
    }
    return set.toList();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.rawMaterials.where((m) {
      if (q.isNotEmpty &&
          !m.name.toLowerCase().contains(q) &&
          !m.sku.toLowerCase().contains(q) &&
          !m.category.toLowerCase().contains(q)) {
        return false;
      }
      if (_categoryFilter != 'All' && m.category != _categoryFilter) return false;
      if (_statusFilter == 'In Stock' && !m.isInStock) return false;
      if (_statusFilter == 'Low Stock' && !m.isLowStock) return false;
      if (_statusFilter == 'Out of Stock' && !m.isOutOfStock) return false;
      return true;
    }).toList();

    final totalValue = filtered.fold(0.0, (sum, m) => sum + m.valuation);

    return InventorySubScreenScaffold(
      title: 'Stock Summary',
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          final rows = <List<dynamic>>[
            ['Item Name', 'SKU', 'Category', 'Current Stock', 'Base Unit', 'Min Alert', 'Avg Cost', 'Valuation (${widget.currencySymbol})', 'Status'],
            ...filtered.map((m) => [
                  m.name,
                  m.sku,
                  m.category,
                  m.currentStock.toStringAsFixed(2),
                  m.baseUnit,
                  m.minimumStock.toStringAsFixed(2),
                  m.averageUnitCost.toStringAsFixed(2),
                  m.valuation.toStringAsFixed(2),
                  m.stockStatusLabel,
                ]),
          ];
          _exportCsvRows(
            context: context,
            filename: 'Stock_Summary_$dateTag.csv',
            title: 'Stock Summary Report',
            rows: rows,
          );
        },
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search & Filters
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                    decoration: inventoryInputDecoration(
                      hint: 'Search item name, SKU, or category...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['All', 'In Stock', 'Low Stock', 'Out of Stock'].map((st) {
                      return InventoryFilterChip(
                        label: st,
                        isSelected: _statusFilter == st,
                        onTap: () => setState(() => _statusFilter = st),
                      );
                    }).toList(),
                  ),
                  if (_categories.length > 2) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _categories.map((cat) {
                        return InventoryFilterChip(
                          label: cat,
                          isSelected: _categoryFilter == cat,
                          activeColor: InventoryUiPalette.navyBrand,
                          onTap: () => setState(() => _categoryFilter = cat),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 2 Summary Stat Cards
            LayoutBuilder(
              builder: (context, c) {
                final cardW = (c.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    InventoryKpiCard(
                      title: 'Total Items',
                      value: formatInventoryNumber(filtered.length.toDouble(), decimalsIfFraction: 0),
                      subtitle: 'Matching raw materials',
                      icon: Icons.inventory_2_rounded,
                      accentColor: InventoryUiPalette.purple,
                      width: cardW,
                    ),
                    InventoryKpiCard(
                      title: 'Total Stock Value',
                      value: formatInventoryCurrency(totalValue, symbol: widget.currencySymbol),
                      subtitle: 'On-hand asset valuation',
                      icon: Icons.account_balance_wallet_rounded,
                      accentColor: InventoryUiPalette.emerald,
                      width: cardW,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),

            // Stock List Table
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              child: filtered.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No materials match the selected filters.',
                          style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: InventoryUiPalette.sunkenSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: Text('Item', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                              ),
                              Expanded(
                                flex: 3,
                                child: Text('Stock', textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                              ),
                              Expanded(
                                flex: 3,
                                child: Text('Value (${'₹'})', textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...filtered.map((m) {
                          final statusColor = m.isOutOfStock
                              ? InventoryUiPalette.rose
                              : (m.isLowStock ? InventoryUiPalette.amber : InventoryUiPalette.emerald);

                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                            decoration: const BoxDecoration(
                              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Row(
                                    children: [
                                      InventoryRawMaterialAvatar(material: m, size: 36, borderRadius: 9),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              m.name,
                                              softWrap: true,
                                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                            ),
                                            Text(
                                              '${m.category} • ${m.sku}',
                                              softWrap: true,
                                              style: const TextStyle(fontSize: 11.5, color: InventoryUiPalette.textMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        m.compactStock,
                                        textAlign: TextAlign.end,
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: statusColor),
                                      ),
                                      Text(
                                        m.stockStatusLabel,
                                        textAlign: TextAlign.end,
                                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: statusColor),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    formatInventoryCurrency(m.valuation, symbol: widget.currencySymbol),
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: InventoryUiPalette.textDark),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 2. CONSUMPTION REPORT SCREEN
// =============================================================================

class ConsumptionReportScreen extends StatefulWidget {
  final RestaurantInventoryService inventoryService;
  final List<RawMaterialModel> rawMaterials;
  final String currencySymbol;

  const ConsumptionReportScreen({
    super.key,
    required this.inventoryService,
    required this.rawMaterials,
    this.currencySymbol = '₹',
  });

  @override
  State<ConsumptionReportScreen> createState() => _ConsumptionReportScreenState();
}

class _ConsumptionReportScreenState extends State<ConsumptionReportScreen> {
  String _preset = '7d';
  bool _isLoading = true;
  List<InventoryMovementModel> _movements = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime, DateTime) _rangeFor(String preset) {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (preset == 'today') {
      return (DateTime(now.year, now.month, now.day), end);
    }
    if (preset == '30d') {
      return (DateTime(now.year, now.month, now.day).subtract(const Duration(days: 29)), end);
    }
    if (preset == 'month') {
      return (DateTime(now.year, now.month, 1), end);
    }
    return (DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)), end);
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final (start, end) = _rangeFor(_preset);
    final all = await widget.inventoryService.fetchMovementsLedger(
      startDate: start.toUtc().toIso8601String(),
      endDate: end.toUtc().toIso8601String(),
      limit: 250,
    );
    if (!mounted) return;
    setState(() {
      _movements = all
          .where((m) =>
              m.movementType == 'sale_consumption' ||
              m.movementType == 'stock_out' ||
              m.movementType == 'wastage')
          .toList();
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final byMat = <String, ({String name, String unit, double qty, double cost, int entries})>{};
    double saleCost = 0;
    double manualCost = 0;

    for (final mov in _movements) {
      final qtyAbs = mov.quantityDeltaBaseUnits.abs();
      final costAbs = mov.totalCost.abs();
      if (mov.movementType == 'sale_consumption') {
        saleCost += costAbs;
      } else {
        manualCost += costAbs;
      }
      final prev = byMat[mov.materialId];
      final fallbackUnit = mov.baseUnit.isNotEmpty
          ? mov.baseUnit
          : (widget.rawMaterials.where((m) => m.id == mov.materialId).firstOrNull?.baseUnit ?? '');
      byMat[mov.materialId] = (
        name: mov.materialName,
        unit: prev?.unit.isNotEmpty == true ? prev!.unit : fallbackUnit,
        qty: (prev?.qty ?? 0) + qtyAbs,
        cost: (prev?.cost ?? 0) + costAbs,
        entries: (prev?.entries ?? 0) + 1,
      );
    }

    final rows = byMat.values.toList()..sort((a, b) => b.cost.compareTo(a.cost));
    final totalCost = saleCost + manualCost;

    return InventorySubScreenScaffold(
      title: 'Consumption Report',
      isLoading: _isLoading,
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          _exportCsvRows(
            context: context,
            filename: 'Consumption_Report_$dateTag.csv',
            title: 'Consumption Report',
            rows: [
              ['Material Name', 'Total Consumed Qty', 'Unit', 'Transactions', 'Cost Value (${widget.currencySymbol})'],
              ...rows.map((r) => [r.name, r.qty.toStringAsFixed(2), r.unit, r.entries, r.cost.toStringAsFixed(2)]),
            ],
          );
        },
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in [('today', 'Today'), ('7d', 'Last 7 Days'), ('30d', 'Last 30 Days'), ('month', 'This Month')])
                  InventoryFilterChip(
                    label: p.$2,
                    isSelected: _preset == p.$1,
                    onTap: () {
                      setState(() => _preset = p.$1);
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 600 ? 3 : 2;
                final cardW = (c.maxWidth - ((cols - 1) * 10)) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    InventoryKpiCard(
                      title: 'Total Consumption',
                      value: formatInventoryCurrency(totalCost, symbol: widget.currencySymbol),
                      subtitle: '${_movements.length} deductions',
                      icon: Icons.trending_down_rounded,
                      accentColor: InventoryUiPalette.primaryBlue,
                      width: cardW,
                    ),
                    InventoryKpiCard(
                      title: 'POS Sale Usage',
                      value: formatInventoryCurrency(saleCost, symbol: widget.currencySymbol),
                      subtitle: 'Auto recipe deductions',
                      icon: Icons.point_of_sale_rounded,
                      accentColor: InventoryUiPalette.emerald,
                      width: cardW,
                    ),
                    InventoryKpiCard(
                      title: 'Kitchen & Wastage',
                      value: formatInventoryCurrency(manualCost, symbol: widget.currencySymbol),
                      subtitle: 'Manual issues & loss',
                      icon: Icons.soup_kitchen_rounded,
                      accentColor: InventoryUiPalette.rose,
                      width: cardW,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            if (!_isLoading && rows.isEmpty)
              const InventoryPorcelainCard(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No raw material consumption recorded in this date range.',
                    style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                  ),
                ),
              )
            else
              ...rows.map((r) {
                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.name,
                            softWrap: true,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatInventoryNumber(r.qty)} ${r.unit} consumed  •  ${r.entries} event(s)',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
                          ),
                        ],
                      ),
                      Text(
                        formatInventoryCurrency(r.cost, symbol: widget.currencySymbol),
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: InventoryUiPalette.primaryBlue),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 3. PURCHASE REPORT SCREEN (GRN INVOICES + MOVEMENT FALLBACK)
// =============================================================================

class PurchaseReportScreen extends StatefulWidget {
  final RestaurantInventoryService inventoryService;
  final List<InventoryMovementModel> fallbackMovements;
  final String currencySymbol;

  const PurchaseReportScreen({
    super.key,
    required this.inventoryService,
    this.fallbackMovements = const [],
    this.currencySymbol = '₹',
  });

  @override
  State<PurchaseReportScreen> createState() => _PurchaseReportScreenState();
}

class _PurchaseReportScreenState extends State<PurchaseReportScreen> {
  String _preset = '30d';
  bool _isLoading = true;
  List<StockReceiptModel> _receipts = [];
  List<InventoryMovementModel> _purchaseMovements = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime, DateTime) _rangeFor(String preset) {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (preset == '7d') return (DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)), end);
    if (preset == 'month') return (DateTime(now.year, now.month, 1), end);
    if (preset == 'all') return (DateTime(2020, 1, 1), end);
    return (DateTime(now.year, now.month, now.day).subtract(const Duration(days: 29)), end);
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final (start, end) = _rangeFor(_preset);
    final results = await Future.wait([
      widget.inventoryService.fetchStockReceipts(
        startDate: start.toUtc().toIso8601String(),
        endDate: end.toUtc().toIso8601String(),
      ),
      widget.inventoryService.fetchMovementsLedger(
        movementType: 'purchase_receipt',
        startDate: start.toUtc().toIso8601String(),
        endDate: end.toUtc().toIso8601String(),
        limit: 150,
      ),
    ]);
    if (!mounted) return;
    setState(() {
      _receipts = results[0] as List<StockReceiptModel>;
      final fetchedMov = results[1] as List<InventoryMovementModel>;
      _purchaseMovements = fetchedMov.isNotEmpty
          ? fetchedMov
          : widget.fallbackMovements.where((m) => m.movementType == 'purchase_receipt').toList();
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final useReceipts = _receipts.isNotEmpty;
    final totalPurchaseSpend = useReceipts
        ? _receipts.fold(0.0, (s, r) => s + r.totalAmount)
        : _purchaseMovements.fold(0.0, (s, m) => s + m.totalCost.abs());
    final count = useReceipts ? _receipts.length : _purchaseMovements.length;

    return InventorySubScreenScaffold(
      title: 'Purchase Report',
      isLoading: _isLoading,
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          final rows = useReceipts
              ? <List<dynamic>>[
                  ['Date', 'GRN #', 'Invoice #', 'Supplier', 'Payment Status', 'Items Count', 'Total (${widget.currencySymbol})'],
                  ..._receipts.map((r) => [
                        DateFormat('yyyy-MM-dd').format(r.purchaseDate),
                        r.receiptNumber,
                        r.invoiceNumber,
                        r.supplierName,
                        r.paymentStatus,
                        r.items.length,
                        r.totalAmount.toStringAsFixed(2),
                      ]),
                ]
              : <List<dynamic>>[
                  ['Date', 'Material', 'Receipt / Ref', 'Qty (Base)', 'Reason / Supplier', 'Amount (${widget.currencySymbol})'],
                  ..._purchaseMovements.map((m) => [
                        DateFormat('yyyy-MM-dd HH:mm').format(m.createdAt),
                        m.materialName,
                        m.sourceId,
                        m.quantityDeltaBaseUnits.toStringAsFixed(2),
                        m.reason,
                        m.totalCost.toStringAsFixed(2),
                      ]),
                ];
          _exportCsvRows(
            context: context,
            filename: 'Purchase_Report_$dateTag.csv',
            title: 'Purchase Report',
            rows: rows,
          );
        },
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in [('7d', 'Last 7 Days'), ('30d', 'Last 30 Days'), ('month', 'This Month'), ('all', 'All Time')])
                  InventoryFilterChip(
                    label: p.$2,
                    isSelected: _preset == p.$1,
                    onTap: () {
                      setState(() => _preset = p.$1);
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, c) {
                final cardW = (c.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    InventoryKpiCard(
                      title: 'Purchase Entries',
                      value: formatInventoryNumber(count.toDouble(), decimalsIfFraction: 0),
                      subtitle: useReceipts ? 'GRN supplier invoices' : 'Purchase stock-in logs',
                      icon: Icons.receipt_long_rounded,
                      accentColor: InventoryUiPalette.primaryBlue,
                      width: cardW,
                    ),
                    InventoryKpiCard(
                      title: 'Total Purchase Spend',
                      value: formatInventoryCurrency(totalPurchaseSpend, symbol: widget.currencySymbol),
                      subtitle: 'Gross received value',
                      icon: Icons.currency_rupee_rounded,
                      accentColor: InventoryUiPalette.emerald,
                      width: cardW,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            if (!_isLoading && count == 0)
              const InventoryPorcelainCard(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No purchase records found in this date range.',
                    style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                  ),
                ),
              )
            else if (useReceipts)
              ..._receipts.map((r) {
                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            r.supplierName.isNotEmpty ? r.supplierName : 'Direct Supplier Purchase',
                            softWrap: true,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                          ),
                          InventoryStatusBadge(
                            label: r.paymentStatus.toUpperCase(),
                            color: r.paymentStatus == 'paid' ? InventoryUiPalette.emerald : InventoryUiPalette.amber,
                            backgroundColor: r.paymentStatus == 'paid' ? InventoryUiPalette.emeraldBg : InventoryUiPalette.amberBg,
                            borderColor: r.paymentStatus == 'paid' ? InventoryUiPalette.emeraldBorder : InventoryUiPalette.amberBorder,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${DateFormat('dd MMM yyyy').format(r.purchaseDate)}  •  GRN: ${r.receiptNumber}${r.invoiceNumber.isNotEmpty ? '  •  Inv: ${r.invoiceNumber}' : ''}',
                        softWrap: true,
                        style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted, fontWeight: FontWeight.w600),
                      ),
                      if (r.items.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ...r.items.map(
                          (it) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${it.materialName} (${formatInventoryNumber(it.purchaseQuantity)} ${it.purchaseUnit})',
                                    softWrap: true,
                                    style: const TextStyle(fontSize: 12.5, color: InventoryUiPalette.textBody, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Text(
                                  formatInventoryCurrency(it.totalCost, symbol: widget.currencySymbol),
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const Divider(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          const Text('Invoice Total', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textMuted)),
                          Text(
                            formatInventoryCurrency(r.totalAmount, symbol: widget.currencySymbol),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: InventoryUiPalette.primaryBlue),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              })
            else
              ..._purchaseMovements.map((m) {
                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.materialName,
                              softWrap: true,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${m.reason} • ${DateFormat('dd MMM yyyy, HH:mm').format(m.createdAt)}',
                              softWrap: true,
                              style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '+${formatInventoryNumber(m.quantityDeltaBaseUnits)} ${m.baseUnit}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InventoryUiPalette.emerald),
                          ),
                          Text(
                            formatInventoryCurrency(m.totalCost, symbol: widget.currencySymbol),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: InventoryUiPalette.primaryBlue),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 4. RECIPE COSTING & MARGIN REPORT SCREEN
// =============================================================================

class RecipeCostingReportScreen extends StatefulWidget {
  final List<RecipeModel> recipes;
  final List<MenuItemModel> menuItems;
  final String currencySymbol;

  const RecipeCostingReportScreen({
    super.key,
    required this.recipes,
    required this.menuItems,
    this.currencySymbol = '₹',
  });

  @override
  State<RecipeCostingReportScreen> createState() => _RecipeCostingReportScreenState();
}

class _RecipeCostingReportScreenState extends State<RecipeCostingReportScreen> {
  String _healthFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.recipes.where((r) {
      if (_healthFilter == 'Optimal') return r.foodCostPercentage <= 30;
      if (_healthFilter == 'Moderate') return r.foodCostPercentage > 30 && r.foodCostPercentage <= 40;
      if (_healthFilter == 'High Cost') return r.foodCostPercentage > 40;
      return true;
    }).toList();

    final avgFoodCostPct = filtered.isEmpty
        ? 0.0
        : filtered.fold(0.0, (s, r) => s + r.foodCostPercentage) / filtered.length;
    final highCostCount = widget.recipes.where((r) => r.foodCostPercentage > 40).length;

    return InventorySubScreenScaffold(
      title: 'Recipe Costing & Margins',
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          _exportCsvRows(
            context: context,
            filename: 'Recipe_Costing_$dateTag.csv',
            title: 'Recipe Costing Report',
            rows: [
              ['Product', 'Recipe', 'Selling Price', 'Food Cost', 'Food Cost %', 'Margin', 'Margin %'],
              ...filtered.map((r) => [
                    r.productName,
                    r.recipeName,
                    r.sellingPrice.toStringAsFixed(2),
                    r.totalFoodCost.toStringAsFixed(2),
                    '${r.foodCostPercentage.toStringAsFixed(1)}%',
                    r.grossMargin.toStringAsFixed(2),
                    '${r.marginPercentage.toStringAsFixed(1)}%',
                  ]),
            ],
          );
        },
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['All', 'Optimal', 'Moderate', 'High Cost'].map((f) {
                return InventoryFilterChip(
                  label: f == 'Optimal' ? 'Optimal (<=30%)' : (f == 'High Cost' ? 'High Cost (>40%)' : f),
                  isSelected: _healthFilter == f,
                  onTap: () => setState(() => _healthFilter = f),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, c) {
                final cardW = (c.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    InventoryKpiCard(
                      title: 'Avg Food Cost %',
                      value: '${avgFoodCostPct.toStringAsFixed(1)}%',
                      subtitle: '${filtered.length} recipes evaluated',
                      icon: Icons.pie_chart_outline_rounded,
                      accentColor: avgFoodCostPct <= 30 ? InventoryUiPalette.emerald : InventoryUiPalette.amber,
                      width: cardW,
                    ),
                    InventoryKpiCard(
                      title: 'High Cost Alerts',
                      value: '$highCostCount Recipes',
                      subtitle: 'Food cost above 40%',
                      icon: Icons.warning_amber_rounded,
                      accentColor: InventoryUiPalette.rose,
                      width: cardW,
                      highlightBorder: highCostCount > 0,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              const InventoryPorcelainCard(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No recipes match this cost tier.',
                    style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                  ),
                ),
              )
            else
              ...filtered.map((r) {
                final menuItem = widget.menuItems.where((m) => m.id == r.productId || m.productId == r.productId).firstOrNull;
                final isOpt = r.foodCostPercentage <= 30;
                final isMod = r.foodCostPercentage > 30 && r.foodCostPercentage <= 40;
                final color = isOpt ? InventoryUiPalette.emerald : (isMod ? InventoryUiPalette.amber : InventoryUiPalette.rose);
                final bg = isOpt ? InventoryUiPalette.emeraldBg : (isMod ? InventoryUiPalette.amberBg : InventoryUiPalette.roseBg);
                final bd = isOpt ? InventoryUiPalette.emeraldBorder : (isMod ? InventoryUiPalette.amberBorder : InventoryUiPalette.roseBorder);

                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          InventoryMenuProductAvatar(menuItem: menuItem, fallbackName: r.productName, size: 44, borderRadius: 10),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.productName, softWrap: true, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                                Text('${r.ingredients.length} ingredients • ${r.servingSize.toStringAsFixed(0)} portion', style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted)),
                              ],
                            ),
                          ),
                          InventoryStatusBadge(
                            label: '${r.foodCostPercentage.toStringAsFixed(1)}%',
                            color: color,
                            backgroundColor: bg,
                            borderColor: bd,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        children: [
                          Text('Food Cost: ${formatInventoryCurrency(r.totalFoodCost, symbol: widget.currencySymbol)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textBody)),
                          Text('Selling: ${formatInventoryCurrency(r.sellingPrice, symbol: widget.currencySymbol)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue)),
                          Text('Margin: ${formatInventoryCurrency(r.grossMargin, symbol: widget.currencySymbol)} (${r.marginPercentage.toStringAsFixed(0)}%)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.emerald)),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 5. LOW STOCK REPORT SCREEN
// =============================================================================

class LowStockReportScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RestaurantInventoryService inventoryService;
  final VoidCallback onStockUpdated;
  final String currencySymbol;

  const LowStockReportScreen({
    super.key,
    required this.rawMaterials,
    required this.inventoryService,
    required this.onStockUpdated,
    this.currencySymbol = '₹',
  });

  @override
  State<LowStockReportScreen> createState() => _LowStockReportScreenState();
}

class _LowStockReportScreenState extends State<LowStockReportScreen> {
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    final alerts = widget.rawMaterials.where((m) {
      if (_filter == 'Low Stock') return m.isLowStock;
      if (_filter == 'Out of Stock') return m.isOutOfStock;
      return m.isLowStock || m.isOutOfStock;
    }).toList();

    final knownSuppliers = widget.rawMaterials
        .map((m) => m.preferredSupplier.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();

    return InventorySubScreenScaffold(
      title: 'Low Stock Report',
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          _exportCsvRows(
            context: context,
            filename: 'Low_Stock_Report_$dateTag.csv',
            title: 'Low Stock Report',
            rows: [
              ['Material', 'SKU', 'Category', 'Current Stock', 'Min Alert', 'Base Unit', 'Status', 'Preferred Supplier'],
              ...alerts.map((m) => [
                    m.name,
                    m.sku,
                    m.category,
                    m.currentStock.toStringAsFixed(2),
                    m.minimumStock.toStringAsFixed(2),
                    m.baseUnit,
                    m.stockStatusLabel,
                    m.preferredSupplier,
                  ]),
            ],
          );
        },
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['All', 'Out of Stock', 'Low Stock'].map((st) {
                return InventoryFilterChip(
                  label: st,
                  isSelected: _filter == st,
                  onTap: () => setState(() => _filter = st),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            if (alerts.isEmpty)
              const InventoryPorcelainCard(
                padding: EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(Icons.check_circle_outline_rounded, size: 42, color: InventoryUiPalette.emerald),
                    SizedBox(height: 10),
                    Text(
                      'All raw materials are adequately stocked!',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                    ),
                  ],
                ),
              )
            else
              ...alerts.map((m) {
                final deficit = (m.minimumStock - m.currentStock).clamp(0.0, double.infinity);
                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  borderColor: m.isOutOfStock ? InventoryUiPalette.roseBorder : InventoryUiPalette.amberBorder,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          InventoryRawMaterialAvatar(material: m, size: 42, borderRadius: 10),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.name, softWrap: true, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                                Text('${m.category} • ${m.preferredSupplier.isNotEmpty ? m.preferredSupplier : 'No supplier set'}', softWrap: true, style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted)),
                              ],
                            ),
                          ),
                          InventoryStatusBadge.forMaterial(m),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('On Hand: ${m.formattedStock}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                              Text('Alert Level: ${m.formattedMinStock} (Deficit: ${formatInventoryNumber(deficit)} ${m.baseUnit})', style: const TextStyle(fontSize: 12, color: InventoryUiPalette.rose, fontWeight: FontWeight.w600)),
                            ],
                          ),
                          InventoryActionButton(
                            label: 'Restock (GRN)',
                            icon: Icons.add_shopping_cart_rounded,
                            backgroundColor: InventoryUiPalette.emerald,
                            fontSize: 12.5,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            onPressed: () async {
                              final res = await Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AddPurchaseGrnScreen(
                                    rawMaterials: widget.rawMaterials,
                                    preselectedMaterial: m,
                                    knownSuppliers: knownSuppliers,
                                    inventoryService: widget.inventoryService,
                                    currencySymbol: widget.currencySymbol,
                                  ),
                                ),
                              );
                              if (res == true && mounted) {
                                widget.onStockUpdated();
                                if (!context.mounted) return;
                                Navigator.pop(context, true);
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 6. STOCK MOVEMENT LEDGER REPORT SCREEN (ALL OR SINGLE MATERIAL)
// =============================================================================

class StockMovementLedgerScreen extends StatefulWidget {
  final RestaurantInventoryService inventoryService;
  final RawMaterialModel? singleMaterial;
  final List<InventoryMovementModel> initialMovements;
  final String currencySymbol;

  const StockMovementLedgerScreen({
    super.key,
    required this.inventoryService,
    this.singleMaterial,
    this.initialMovements = const [],
    this.currencySymbol = '₹',
  });

  @override
  State<StockMovementLedgerScreen> createState() => _StockMovementLedgerScreenState();
}

class _StockMovementLedgerScreenState extends State<StockMovementLedgerScreen> {
  String _movementType = 'All';
  bool _isLoading = true;
  List<InventoryMovementModel> _movements = [];

  @override
  void initState() {
    super.initState();
    _movements = widget.initialMovements;
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final list = widget.singleMaterial != null
        ? await widget.inventoryService.fetchMaterialMovements(widget.singleMaterial!.id)
        : await widget.inventoryService.fetchMovementsLedger(
            movementType: _movementType,
            limit: 150,
          );
    if (!mounted) return;
    setState(() {
      _movements = list;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final displayed = widget.singleMaterial == null || _movementType == 'All'
        ? _movements
        : _movements.where((m) => m.movementType == _movementType).toList();

    final typeChips = [
      ('All', 'All'),
      ('purchase_receipt', 'Purchases'),
      ('sale_consumption', 'POS Sales'),
      ('stock_out', 'Stock Issue'),
      ('wastage', 'Wastage'),
      ('inventory_adjustment', 'Audit Adj'),
      ('opening_stock', 'Opening'),
    ];

    return InventorySubScreenScaffold(
      title: widget.singleMaterial != null
          ? 'Ledger: ${widget.singleMaterial!.name}'
          : 'Stock Movement Ledger',
      isLoading: _isLoading,
      bottomBar: InventoryActionButton(
        label: 'Export Excel (CSV)',
        icon: Icons.file_download_outlined,
        expand: true,
        backgroundColor: const Color(0xFF107C41),
        onPressed: () {
          final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
          _exportCsvRows(
            context: context,
            filename: 'Stock_Movements_$dateTag.csv',
            title: 'Stock Movement Ledger',
            rows: [
              ['Date & Time', 'Material', 'Type', 'Delta Qty', 'Unit', 'Balance After', 'Cost', 'Reason', 'By'],
              ...displayed.map((m) => [
                    DateFormat('yyyy-MM-dd HH:mm').format(m.timestamp),
                    m.materialName,
                    m.typeLabel,
                    m.quantityDeltaBaseUnits.toStringAsFixed(2),
                    widget.singleMaterial?.baseUnit ?? m.baseUnit,
                    m.balanceAfterBaseUnits.toStringAsFixed(2),
                    m.totalCost.toStringAsFixed(2),
                    m.reason,
                    m.createdBy,
                  ]),
            ],
          );
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: typeChips.map((t) {
                return InventoryFilterChip(
                  label: t.$2,
                  isSelected: _movementType == t.$1,
                  onTap: () {
                    setState(() => _movementType = t.$1);
                    if (widget.singleMaterial == null) _load();
                  },
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: displayed.isEmpty && !_isLoading
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No movement transactions recorded for this filter.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13.5, color: InventoryUiPalette.textMuted),
                      ),
                    ),
                  )
                : ListView.builder(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: displayed.length,
                    itemBuilder: (context, idx) {
                      final mov = displayed[idx];
                      final isAdd = mov.isAddition;
                      final unit = widget.singleMaterial?.baseUnit ?? mov.baseUnit;
                      return InventoryPorcelainCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(13),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: isAdd ? InventoryUiPalette.emeraldBg : InventoryUiPalette.roseBg,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                isAdd ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                size: 18,
                                color: isAdd ? InventoryUiPalette.emerald : InventoryUiPalette.rose,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mov.materialName,
                                    softWrap: true,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${mov.typeLabel}  •  ${DateFormat('dd MMM yyyy, HH:mm').format(mov.timestamp)}',
                                    softWrap: true,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.primaryBlue),
                                  ),
                                  if (mov.reason.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      mov.reason,
                                      softWrap: true,
                                      style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted, height: 1.3),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${isAdd ? '+' : ''}${formatInventoryNumber(mov.quantityDeltaBaseUnits)} $unit',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                    color: isAdd ? InventoryUiPalette.emerald : InventoryUiPalette.rose,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Bal: ${formatInventoryNumber(mov.balanceAfterBaseUnits)} $unit',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textMuted),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
