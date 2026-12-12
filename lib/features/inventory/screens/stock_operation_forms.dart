import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/raw_material_model.dart';
import '../services/restaurant_inventory_service.dart';
import '../widgets/inventory_ui_components.dart';

// =============================================================================
// 1. ADD PURCHASE (GRN) MULTI-ITEM SCREEN
// =============================================================================

class _PurchaseItemLine {
  RawMaterialModel material;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;
  String unit;

  _PurchaseItemLine({
    required this.material,
    double qty = 5,
  })  : qtyCtrl = TextEditingController(text: qty % 1 == 0 ? qty.toStringAsFixed(0) : qty.toString()),
        rateCtrl = TextEditingController(
          text: material.averageUnitCost > 0
              ? (material.averageUnitCost % 1 == 0
                  ? material.averageUnitCost.toStringAsFixed(0)
                  : material.averageUnitCost.toStringAsFixed(2))
              : '0',
        ),
        unit = material.purchaseUnit;

  void dispose() {
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }
}

class AddPurchaseGrnScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RawMaterialModel? preselectedMaterial;
  final String? initialSupplier;
  final List<String> knownSuppliers;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const AddPurchaseGrnScreen({
    super.key,
    required this.rawMaterials,
    this.preselectedMaterial,
    this.initialSupplier,
    this.knownSuppliers = const [],
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<AddPurchaseGrnScreen> createState() => _AddPurchaseGrnScreenState();
}

class _AddPurchaseGrnScreenState extends State<AddPurchaseGrnScreen> {
  final _supplierCtrl = TextEditingController();
  final _invoiceCtrl = TextEditingController();
  final _taxCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();
  DateTime _purchaseDate = DateTime.now();
  String _paymentStatus = 'paid';
  final List<_PurchaseItemLine> _lines = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initialMat = widget.preselectedMaterial ??
        (widget.rawMaterials.isNotEmpty ? widget.rawMaterials.first : null);
    _supplierCtrl.text = widget.initialSupplier?.trim().isNotEmpty == true
        ? widget.initialSupplier!.trim()
        : (initialMat?.preferredSupplier ?? '');
    if (initialMat != null) {
      _lines.add(_PurchaseItemLine(material: initialMat));
    }
  }

  @override
  void dispose() {
    _supplierCtrl.dispose();
    _invoiceCtrl.dispose();
    _taxCtrl.dispose();
    _notesCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  double _lineTotal(_PurchaseItemLine line) {
    final qty = double.tryParse(line.qtyCtrl.text.trim()) ?? 0.0;
    final rate = double.tryParse(line.rateCtrl.text.trim()) ?? 0.0;
    return qty * rate;
  }

  double _conversionFor(_PurchaseItemLine line) {
    if (line.unit.toLowerCase() == line.material.baseUnit.toLowerCase()) {
      return 1.0;
    }
    return line.material.conversionFactor;
  }

  void _addLine() {
    if (widget.rawMaterials.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add Raw Materials before creating a purchase.'),
          backgroundColor: InventoryUiPalette.amber,
        ),
      );
      return;
    }
    final used = _lines.map((l) => l.material.id).toSet();
    final nextMat = widget.rawMaterials.where((m) => !used.contains(m.id)).firstOrNull ?? widget.rawMaterials.first;
    setState(() => _lines.add(_PurchaseItemLine(material: nextMat)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => _purchaseDate = picked);
    }
  }

  Future<void> _save() async {
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one item to the purchase.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
      return;
    }

    for (final line in _lines) {
      final qty = double.tryParse(line.qtyCtrl.text.trim()) ?? 0.0;
      if (qty <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Enter quantity > 0 for ${line.material.name}.'),
            backgroundColor: InventoryUiPalette.rose,
          ),
        );
        return;
      }
    }

    final taxAmt = double.tryParse(_taxCtrl.text.trim()) ?? 0.0;
    final payload = {
      'supplierName': _supplierCtrl.text.trim(),
      'invoiceNumber': _invoiceCtrl.text.trim(),
      'purchaseDate': _purchaseDate.toIso8601String(),
      'paymentStatus': _paymentStatus,
      'taxAmount': taxAmt,
      'notes': _notesCtrl.text.trim(),
      'items': _lines.map((line) {
        final conv = _conversionFor(line);
        final qty = double.tryParse(line.qtyCtrl.text.trim()) ?? 0.0;
        final unitCost = double.tryParse(line.rateCtrl.text.trim()) ?? 0.0;
        return {
          'materialId': line.material.id,
          'purchaseQuantity': qty,
          'purchaseUnit': line.unit,
          'conversionFactor': conv,
          'unitCost': unitCost,
        };
      }).toList(),
    };

    setState(() => _isSaving = true);
    try {
      await widget.inventoryService.recordStockIn(payload);
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Purchase GRN saved (${_lines.length} item(s) added to stock)'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save purchase: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = _lines.fold(0.0, (s, l) => s + _lineTotal(l));
    final taxAmt = double.tryParse(_taxCtrl.text.trim()) ?? 0.0;
    final grandTotal = subtotal + taxAmt;

    return InventorySubScreenScaffold(
      title: 'Add Purchase (GRN)',
      isLoading: _isSaving,
      bottomBar: InventoryActionButton(
        label: 'Save Purchase (${formatInventoryCurrency(grandTotal, symbol: widget.currencySymbol)})',
        icon: Icons.check_circle_outline_rounded,
        expand: true,
        backgroundColor: InventoryUiPalette.brightBlue,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        fontSize: 14.5,
        onPressed: _isSaving ? null : _save,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Supplier & Invoice Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InventoryLabeledField(
                    label: 'Supplier *',
                    child: TextField(
                      controller: _supplierCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'e.g. Fresh Mart Suppliers'),
                    ),
                  ),
                  if (widget.knownSuppliers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.knownSuppliers.take(6).map((s) {
                        return InventoryFilterChip(
                          label: s,
                          isSelected: _supplierCtrl.text.trim().toLowerCase() == s.toLowerCase(),
                          onTap: () => setState(() => _supplierCtrl.text = s),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, c) {
                      final invoiceField = InventoryLabeledField(
                        label: 'Invoice No.',
                        child: TextField(
                          controller: _invoiceCtrl,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(hint: 'INV-7845'),
                        ),
                      );
                      final dateField = InventoryLabeledField(
                        label: 'Purchase Date',
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(11),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: InventoryUiPalette.inputBorder, width: 1.2),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    DateFormat('dd MMM yyyy').format(_purchaseDate),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                  ),
                                ),
                                const Icon(Icons.calendar_today_rounded, size: 17, color: InventoryUiPalette.primaryBlue),
                              ],
                            ),
                          ),
                        ),
                      );
                      if (c.maxWidth >= 480) {
                        return Row(
                          children: [
                            Expanded(child: invoiceField),
                            const SizedBox(width: 10),
                            Expanded(child: dateField),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [invoiceField, const SizedBox(height: 12), dateField],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  InventoryLabeledField(
                    label: 'Payment Status',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in [('paid', 'Paid'), ('pending', 'Pending Credit'), ('partial', 'Partial')])
                          InventoryFilterChip(
                            label: entry.$2,
                            isSelected: _paymentStatus == entry.$1,
                            onTap: () => setState(() => _paymentStatus = entry.$1),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Purchased Items Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Items',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: InventoryUiPalette.textDark,
                        ),
                      ),
                      InventoryActionButton(
                        label: 'Add Item',
                        icon: Icons.add_rounded,
                        backgroundColor: InventoryUiPalette.primaryBlue,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        onPressed: _addLine,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...List.generate(_lines.length, (i) {
                    final line = _lines[i];
                    final lineAmt = _lineTotal(line);
                    final units = <String>{line.material.purchaseUnit, line.material.baseUnit}.toList();

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: InventoryUiPalette.pillBorder, width: 1.2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<RawMaterialModel>(
                                  key: ValueKey(line.material.id),
                                  initialValue: widget.rawMaterials.where((m) => m.id == line.material.id).firstOrNull ??
                                      widget.rawMaterials.first,
                                  isExpanded: true,
                                  dropdownColor: Colors.white,
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                  decoration: inventoryInputDecoration(),
                                  items: widget.rawMaterials
                                      .map((m) => DropdownMenuItem(value: m, child: Text('${m.name} (${m.compactStock})')))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() {
                                        line.material = v;
                                        line.unit = v.purchaseUnit;
                                        line.rateCtrl.text = v.averageUnitCost > 0
                                            ? v.averageUnitCost.toStringAsFixed(0)
                                            : '0';
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Remove Item',
                                onPressed: () {
                                  setState(() {
                                    final removed = _lines.removeAt(i);
                                    removed.dispose();
                                  });
                                },
                                icon: const Icon(Icons.delete_outline_rounded, color: InventoryUiPalette.rose),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: InventoryLabeledField(
                                  label: 'Qty',
                                  child: TextField(
                                    controller: line.qtyCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                    decoration: inventoryInputDecoration(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: InventoryLabeledField(
                                  label: 'Unit',
                                  child: DropdownButtonFormField<String>(
                                    key: ValueKey('${line.material.id}_${line.unit}'),
                                    initialValue: units.contains(line.unit) ? line.unit : line.material.purchaseUnit,
                                    isExpanded: true,
                                    dropdownColor: Colors.white,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                    decoration: inventoryInputDecoration(),
                                    items: units.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() {
                                          line.unit = v;
                                          if (v == line.material.baseUnit) {
                                            line.rateCtrl.text = line.material.costPerBaseUnit.toStringAsFixed(2);
                                          } else {
                                            line.rateCtrl.text = line.material.averageUnitCost.toStringAsFixed(2);
                                          }
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                child: InventoryLabeledField(
                                  label: 'Rate (${widget.currencySymbol} / ${line.unit})',
                                  child: TextField(
                                    controller: line.rateCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                    decoration: inventoryInputDecoration(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              'Line Total: ${formatInventoryCurrency(lineAmt, symbol: widget.currencySymbol)}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: InventoryUiPalette.emerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Totals & Notes Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InventoryLabeledField(
                    label: 'Tax / GST Amount (${widget.currencySymbol}) (Optional)',
                    child: TextField(
                      controller: _taxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: '0'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  InventoryLabeledField(
                    label: 'Notes (Optional)',
                    child: TextField(
                      controller: _notesCtrl,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'Delivery vehicle, quality check notes...'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: InventoryUiPalette.sunkenSurface.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: InventoryUiPalette.pillBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            const Text('Subtotal', style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted, fontWeight: FontWeight.w600)),
                            Text(formatInventoryCurrency(subtotal, symbol: widget.currencySymbol), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            const Text('Tax (GST)', style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted, fontWeight: FontWeight.w600)),
                            Text(formatInventoryCurrency(taxAmt, symbol: widget.currencySymbol), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                          ],
                        ),
                        const Divider(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            const Text('Total', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: InventoryUiPalette.textDark)),
                            Text(formatInventoryCurrency(grandTotal, symbol: widget.currencySymbol), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: InventoryUiPalette.primaryBlue)),
                          ],
                        ),
                      ],
                    ),
                  ),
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
// 2. STOCK ISSUE / WASTAGE / TRANSFER SCREEN
// =============================================================================

class StockIssueWastageScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RawMaterialModel? preselectedMaterial;
  final String initialReasonCategory;
  final RestaurantInventoryService inventoryService;

  const StockIssueWastageScreen({
    super.key,
    required this.rawMaterials,
    this.preselectedMaterial,
    this.initialReasonCategory = 'Kitchen Issue',
    required this.inventoryService,
  });

  @override
  State<StockIssueWastageScreen> createState() => _StockIssueWastageScreenState();
}

class _StockIssueWastageScreenState extends State<StockIssueWastageScreen> {
  RawMaterialModel? _selectedMat;
  final _qtyCtrl = TextEditingController(text: '1');
  final _notesCtrl = TextEditingController();
  late String _issueCategory;
  String _selectedUnit = 'kg';
  bool _isSaving = false;

  static const _categories = [
    'Kitchen Issue',
    'Spoilage / Expiry',
    'Spillage / Damage',
    'Location Transfer (Kitchen / Bar)',
    'Staff Meal / Sampling',
  ];

  @override
  void initState() {
    super.initState();
    _issueCategory = _categories.contains(widget.initialReasonCategory)
        ? widget.initialReasonCategory
        : _categories.first;
    _selectedMat = widget.preselectedMaterial ??
        (widget.rawMaterials.isNotEmpty ? widget.rawMaterials.first : null);
    if (_selectedMat != null) {
      _selectedUnit = _selectedMat!.purchaseUnit;
    }
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _baseUnitsDeducted {
    if (_selectedMat == null) return 0;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (_selectedUnit.toLowerCase() == _selectedMat!.purchaseUnit.toLowerCase()) {
      return qty * _selectedMat!.conversionFactor;
    }
    return qty;
  }

  Future<void> _submit() async {
    if (_selectedMat == null) return;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Quantity must be greater than zero.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
      return;
    }

    final isWastage = _issueCategory.contains('Spoilage') || _issueCategory.contains('Spillage');
    final reasonText = _notesCtrl.text.trim().isNotEmpty
        ? '$_issueCategory — ${_notesCtrl.text.trim()}'
        : _issueCategory;

    setState(() => _isSaving = true);
    try {
      await widget.inventoryService.recordStockOut({
        'materialId': _selectedMat!.id,
        'quantity': qty,
        'unit': _selectedUnit,
        'movementType': isWastage ? 'wastage' : 'stock_out',
        'reason': reasonText,
      });
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Recorded $_issueCategory: $qty $_selectedUnit of ${_selectedMat!.name}'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to deduct stock: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mat = _selectedMat;
    final units = mat == null ? const ['kg', 'g'] : <String>{mat.purchaseUnit, mat.baseUnit}.toList();
    final deductBase = _baseUnitsDeducted;
    final afterBase = mat != null ? (mat.currentStock - deductBase) : 0.0;

    return InventorySubScreenScaffold(
      title: 'Stock Issue & Wastage',
      isLoading: _isSaving,
      bottomBar: InventoryActionButton(
        label: 'Confirm Stock Deduction',
        icon: Icons.check_circle_outline_rounded,
        expand: true,
        backgroundColor: InventoryUiPalette.rose,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        fontSize: 14.5,
        onPressed: (mat == null || _isSaving) ? null : _submit,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InventoryLabeledField(
                    label: 'Issue / Reason Type *',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _categories.map((cat) {
                        return InventoryFilterChip(
                          label: cat,
                          isSelected: _issueCategory == cat,
                          activeColor: cat.contains('Spoilage') || cat.contains('Spillage')
                              ? InventoryUiPalette.rose
                              : InventoryUiPalette.primaryBlue,
                          onTap: () => setState(() => _issueCategory = cat),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (mat == null)
                    const Text(
                      'No raw materials available. Add raw materials first.',
                      style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                    )
                  else ...[
                    InventoryLabeledField(
                      label: 'Select Raw Material *',
                      child: DropdownButtonFormField<RawMaterialModel>(
                        key: ValueKey(mat.id),
                        initialValue: widget.rawMaterials.where((m) => m.id == mat.id).firstOrNull ??
                            widget.rawMaterials.first,
                        isExpanded: true,
                        dropdownColor: Colors.white,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                        decoration: inventoryInputDecoration(),
                        items: widget.rawMaterials
                            .map((m) => DropdownMenuItem(value: m, child: Text('${m.name} (${m.formattedStock})')))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _selectedMat = v;
                              _selectedUnit = v.purchaseUnit;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: InventoryLabeledField(
                            label: 'Quantity to Deduct *',
                            child: TextField(
                              controller: _qtyCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                              decoration: inventoryInputDecoration(hint: '1'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: InventoryLabeledField(
                            label: 'Unit',
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('${mat.id}_$_selectedUnit'),
                              initialValue: units.contains(_selectedUnit) ? _selectedUnit : mat.baseUnit,
                              isExpanded: true,
                              dropdownColor: Colors.white,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                              decoration: inventoryInputDecoration(),
                              items: units.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedUnit = v);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InventoryLabeledField(
                      label: 'Additional Notes / Destination (Optional)',
                      child: TextField(
                        controller: _notesCtrl,
                        maxLines: 2,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                        decoration: inventoryInputDecoration(hint: 'e.g. Transferred to Bar Counter, Batch spoiled...'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: InventoryUiPalette.roseBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: InventoryUiPalette.roseBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              const Text('Current Stock', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textBody)),
                              Text(mat.formattedStock, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              const Text('Deducting', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.rose)),
                              Text('-${deductBase.toStringAsFixed(deductBase % 1 == 0 ? 0 : 1)} ${mat.baseUnit}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InventoryUiPalette.rose)),
                            ],
                          ),
                          const Divider(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              const Text('Remaining After Issue', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark)),
                              Text('${afterBase.toStringAsFixed(afterBase % 1 == 0 ? 0 : 1)} ${mat.baseUnit}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: InventoryUiPalette.textDark)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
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
// 3. STOCK ADJUSTMENT / PHYSICAL COUNT AUDIT SCREEN (MULTI-ITEM)
// =============================================================================

class _AuditDraftItem {
  final RawMaterialModel material;
  final TextEditingController actualCtrl;
  String unit;
  String reason;

  _AuditDraftItem({
    required this.material,
  })  : unit = material.baseUnit,
        reason = 'Physical stock audit adjustment',
        actualCtrl = TextEditingController(
          text: material.currentStock % 1 == 0
              ? material.currentStock.toStringAsFixed(0)
              : material.currentStock.toStringAsFixed(2),
        );

  void dispose() => actualCtrl.dispose();
}

class StockAdjustmentAuditScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RawMaterialModel? preselectedMaterial;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const StockAdjustmentAuditScreen({
    super.key,
    required this.rawMaterials,
    this.preselectedMaterial,
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<StockAdjustmentAuditScreen> createState() => _StockAdjustmentAuditScreenState();
}

class _StockAdjustmentAuditScreenState extends State<StockAdjustmentAuditScreen> {
  final List<_AuditDraftItem> _items = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.preselectedMaterial ??
        (widget.rawMaterials.isNotEmpty ? widget.rawMaterials.first : null);
    if (initial != null) {
      _items.add(_AuditDraftItem(material: initial));
    }
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  double _actualBaseUnits(_AuditDraftItem item) {
    final val = double.tryParse(item.actualCtrl.text.trim()) ?? 0.0;
    if (item.unit.toLowerCase() == item.material.purchaseUnit.toLowerCase()) {
      return val * item.material.conversionFactor;
    }
    return val;
  }

  void _addMaterialToAudit() {
    if (widget.rawMaterials.isEmpty) return;
    final existingIds = _items.map((e) => e.material.id).toSet();
    final candidate = widget.rawMaterials.where((m) => !existingIds.contains(m.id)).firstOrNull;
    if (candidate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All raw materials are already in this audit list.')),
      );
      return;
    }
    setState(() => _items.add(_AuditDraftItem(material: candidate)));
  }

  Future<void> _submit() async {
    if (_items.isEmpty) return;
    setState(() => _isSaving = true);
    try {
      await widget.inventoryService.recordPhysicalStockCount({
        'items': _items.map((item) {
          final qty = double.tryParse(item.actualCtrl.text.trim()) ?? item.material.currentStock;
          return {
            'materialId': item.material.id,
            'actualQuantity': qty,
            'unit': item.unit,
            'reason': item.reason,
          };
        }).toList(),
      });
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Physical count reconciled for ${_items.length} material(s)'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to reconcile audit: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalVarianceVal = _items.fold(0.0, (sum, item) {
      final variance = _actualBaseUnits(item) - item.material.currentStock;
      return sum + (variance * item.material.costPerBaseUnit);
    });

    return InventorySubScreenScaffold(
      title: 'Stock Adjustment & Audit',
      isLoading: _isSaving,
      trailing: InventoryActionButton(
        label: 'Add Item',
        icon: Icons.add_rounded,
        fontSize: 12,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        onPressed: _addMaterialToAudit,
      ),
      bottomBar: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Net Audit Variance Value',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
              ),
              Text(
                formatInventoryCurrency(totalVarianceVal, symbol: widget.currencySymbol),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: totalVarianceVal == 0
                      ? InventoryUiPalette.textDark
                      : (totalVarianceVal > 0 ? InventoryUiPalette.emerald : InventoryUiPalette.rose),
                ),
              ),
            ],
          ),
          InventoryActionButton(
            label: 'Save Audit (${_items.length})',
            icon: Icons.fact_check_outlined,
            backgroundColor: InventoryUiPalette.amber,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            fontSize: 14,
            onPressed: (_items.isEmpty || _isSaving) ? null : _submit,
          ),
        ],
      ),
      body: _items.isEmpty
          ? const Center(
              child: Text(
                'No raw materials found to audit.',
                style: TextStyle(fontSize: 13.5, color: InventoryUiPalette.textMuted),
              ),
            )
          : ListView.builder(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
              itemCount: _items.length + 1,
              itemBuilder: (context, idx) {
                if (idx == _items.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: InventoryActionButton(
                      label: 'Add Another Material to Audit',
                      icon: Icons.add_rounded,
                      isSecondary: true,
                      expand: true,
                      onPressed: _addMaterialToAudit,
                    ),
                  );
                }

                final item = _items[idx];
                final actualBase = _actualBaseUnits(item);
                final variance = actualBase - item.material.currentStock;
                final varianceColor = variance == 0
                    ? InventoryUiPalette.textMuted
                    : (variance > 0 ? InventoryUiPalette.emerald : InventoryUiPalette.rose);
                final units = <String>{item.material.baseUnit, item.material.purchaseUnit}.toList();

                return InventoryPorcelainCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          InventoryRawMaterialAvatar(material: item.material, size: 40, borderRadius: 10),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DropdownButton<RawMaterialModel>(
                                  value: widget.rawMaterials.where((m) => m.id == item.material.id).firstOrNull ??
                                      widget.rawMaterials.first,
                                  isExpanded: true,
                                  underline: const SizedBox.shrink(),
                                  dropdownColor: Colors.white,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                  items: widget.rawMaterials
                                      .map((m) => DropdownMenuItem(value: m, child: Text(m.name)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() {
                                        _items[idx].dispose();
                                        _items[idx] = _AuditDraftItem(material: v);
                                      });
                                    }
                                  },
                                ),
                                Text(
                                  'System Expected: ${item.material.formattedStock}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
                                ),
                              ],
                            ),
                          ),
                          if (_items.length > 1)
                            IconButton(
                              tooltip: 'Remove from Audit',
                              onPressed: () {
                                setState(() {
                                  final removed = _items.removeAt(idx);
                                  removed.dispose();
                                });
                              },
                              icon: const Icon(Icons.close_rounded, color: InventoryUiPalette.rose),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: InventoryLabeledField(
                              label: 'Actual Physical Count',
                              child: TextField(
                                controller: item.actualCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                decoration: inventoryInputDecoration(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: InventoryLabeledField(
                              label: 'Unit',
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('${item.material.id}_${item.unit}'),
                                initialValue: units.contains(item.unit) ? item.unit : item.material.baseUnit,
                                isExpanded: true,
                                dropdownColor: Colors.white,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                decoration: inventoryInputDecoration(),
                                items: units.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() {
                                      item.unit = v;
                                      final cur = item.material.currentStock;
                                      final display = v == item.material.purchaseUnit && item.material.conversionFactor > 0
                                          ? cur / item.material.conversionFactor
                                          : cur;
                                      item.actualCtrl.text = display % 1 == 0 ? display.toStringAsFixed(0) : display.toStringAsFixed(2);
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: varianceColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: varianceColor.withValues(alpha: 0.35)),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              const Text('Variance', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                              Text(
                                '${variance > 0 ? '+' : ''}${variance.toStringAsFixed(variance % 1 == 0 ? 0 : 1)} ${item.material.baseUnit}',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: varianceColor),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

// =============================================================================
// 4. OPENING STOCK BULK SETUP SCREEN
// =============================================================================

class _OpeningDraftRow {
  final RawMaterialModel material;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;
  String unit;
  bool dirty = false;

  _OpeningDraftRow(this.material)
      : unit = material.purchaseUnit,
        qtyCtrl = TextEditingController(
          text: material.conversionFactor > 0
              ? _fmt(material.currentStock / material.conversionFactor)
              : _fmt(material.currentStock),
        ),
        costCtrl = TextEditingController(text: _fmt(material.averageUnitCost));

  static String _fmt(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) return v.round().toString();
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
  }
}

class OpeningStockSetupScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const OpeningStockSetupScreen({
    super.key,
    required this.rawMaterials,
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<OpeningStockSetupScreen> createState() => _OpeningStockSetupScreenState();
}

class _OpeningStockSetupScreenState extends State<OpeningStockSetupScreen> {
  final _searchCtrl = TextEditingController();
  late final List<_OpeningDraftRow> _rows;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _rows = widget.rawMaterials.map(_OpeningDraftRow.new).toList();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _saveOpeningStock() async {
    final dirtyRows = _rows.where((r) => r.dirty).toList();
    final targetRows = dirtyRows.isNotEmpty ? dirtyRows : _rows;
    if (targetRows.isEmpty) return;

    final items = targetRows.map((r) {
      return {
        'materialId': r.material.id,
        'quantity': double.tryParse(r.qtyCtrl.text.trim()) ?? 0.0,
        'unit': r.unit,
        'unitCost': double.tryParse(r.costCtrl.text.trim()) ?? r.material.averageUnitCost,
        'reason': 'Opening stock setup',
      };
    }).toList();

    setState(() => _isSaving = true);
    try {
      await widget.inventoryService.recordOpeningStock(items);
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Opening stock saved for ${items.length} material(s)'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save opening stock: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final visible = _rows.where((r) {
      if (q.isEmpty) return true;
      return r.material.name.toLowerCase().contains(q) ||
          r.material.category.toLowerCase().contains(q) ||
          r.material.sku.toLowerCase().contains(q);
    }).toList();
    final dirtyCount = _rows.where((r) => r.dirty).length;

    return InventorySubScreenScaffold(
      title: 'Opening Stock Setup',
      isLoading: _isSaving,
      bottomBar: InventoryActionButton(
        label: dirtyCount > 0
            ? 'Save Opening Stock ($dirtyCount updated)'
            : 'Save All Opening Stock (${_rows.length})',
        icon: Icons.check_circle_outline_rounded,
        expand: true,
        backgroundColor: InventoryUiPalette.brightBlue,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        fontSize: 14,
        onPressed: (_rows.isEmpty || _isSaving) ? null : _saveOpeningStock,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter initial on-hand stock quantities and costs across materials in one batch.',
                  softWrap: true,
                  style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                  decoration: inventoryInputDecoration(
                    hint: 'Search raw material...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? const Center(
                    child: Text('No materials match your search.', style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted)),
                  )
                : ListView.builder(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: visible.length,
                    itemBuilder: (context, idx) {
                      final row = visible[idx];
                      final units = <String>{row.material.purchaseUnit, row.material.baseUnit}.toList();

                      return InventoryPorcelainCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        borderColor: row.dirty ? InventoryUiPalette.primaryBlue : Colors.white,
                        borderWidth: row.dirty ? 1.5 : 1.1,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                InventoryRawMaterialAvatar(material: row.material, size: 40, borderRadius: 10),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        row.material.name,
                                        softWrap: true,
                                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                      ),
                                      Text(
                                        'Current: ${row.material.formattedStock} • ${row.material.category}',
                                        softWrap: true,
                                        style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (row.dirty)
                                  const InventoryStatusBadge(
                                    label: 'Edited',
                                    color: InventoryUiPalette.primaryBlue,
                                    backgroundColor: Color(0xFFEFF6FF),
                                    borderColor: Color(0xFFBFDBFE),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: InventoryLabeledField(
                                    label: 'Opening Qty',
                                    child: TextField(
                                      controller: row.qtyCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (_) => setState(() => row.dirty = true),
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: InventoryLabeledField(
                                    label: 'Unit',
                                    child: DropdownButtonFormField<String>(
                                      key: ValueKey('${row.material.id}_${row.unit}'),
                                      initialValue: units.contains(row.unit) ? row.unit : row.material.baseUnit,
                                      isExpanded: true,
                                      dropdownColor: Colors.white,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(),
                                      items: units.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() {
                                            row.unit = v;
                                            row.dirty = true;
                                          });
                                        }
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: InventoryLabeledField(
                                    label: 'Cost (${widget.currencySymbol}/${row.material.purchaseUnit})',
                                    child: TextField(
                                      controller: row.costCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (_) => setState(() => row.dirty = true),
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(),
                                    ),
                                  ),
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
