import 'package:flutter/material.dart';
import '../../../core/models/menu_item_model.dart';
import '../models/raw_material_model.dart';
import '../models/recipe_model.dart';
import '../services/restaurant_inventory_service.dart';
import '../widgets/inventory_ui_components.dart';

class _IngredientDraftRow {
  RawMaterialModel material;
  final TextEditingController qtyCtrl;
  final TextEditingController lossCtrl;
  String unit;

  _IngredientDraftRow({
    required this.material,
    required double quantity,
    required this.unit,
    double lossPercent = 0.0,
  })  : qtyCtrl = TextEditingController(text: _fmt(quantity)),
        lossCtrl = TextEditingController(text: _fmt(lossPercent));

  static String _fmt(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) return v.round().toString();
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void dispose() {
    qtyCtrl.dispose();
    lossCtrl.dispose();
  }
}

class CreateRecipeScreen extends StatefulWidget {
  final RecipeModel? editingRecipe;
  final List<RawMaterialModel> rawMaterials;
  final List<MenuItemModel> menuItems;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const CreateRecipeScreen({
    super.key,
    this.editingRecipe,
    required this.rawMaterials,
    required this.menuItems,
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<CreateRecipeScreen> createState() => _CreateRecipeScreenState();
}

class _CreateRecipeScreenState extends State<CreateRecipeScreen> {
  MenuItemModel? _selectedMenuItem;
  final _recipeNameCtrl = TextEditingController();
  final _servingCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();
  final List<_IngredientDraftRow> _rows = [];
  bool _isSaving = false;

  bool get _isEdit => widget.editingRecipe != null;

  @override
  void initState() {
    super.initState();
    final edit = widget.editingRecipe;
    if (edit != null) {
      for (final item in widget.menuItems) {
        if (item.id == edit.productId || item.productId == edit.productId) {
          _selectedMenuItem = item;
          break;
        }
      }
      _recipeNameCtrl.text = edit.recipeName.isNotEmpty ? edit.recipeName : '${edit.productName} Recipe';
      _servingCtrl.text = edit.servingSize % 1 == 0
          ? edit.servingSize.toStringAsFixed(0)
          : edit.servingSize.toStringAsFixed(1);
      _instructionsCtrl.text = edit.instructions;

      for (final ing in edit.ingredients) {
        final matchedMat = widget.rawMaterials.where((m) => m.id == ing.materialId).firstOrNull;
        if (matchedMat != null) {
          _rows.add(
            _IngredientDraftRow(
              material: matchedMat,
              quantity: ing.quantity,
              unit: ing.unit.isNotEmpty ? ing.unit : matchedMat.baseUnit,
              lossPercent: ing.preparationLossPercent,
            ),
          );
        }
      }
    } else {
      _selectedMenuItem = widget.menuItems.isNotEmpty ? widget.menuItems.first : null;
      _recipeNameCtrl.text = _selectedMenuItem != null ? '${_selectedMenuItem!.name} Recipe' : '';
      _servingCtrl.text = '1';
      if (widget.rawMaterials.isNotEmpty) {
        final firstMat = widget.rawMaterials.first;
        _rows.add(
          _IngredientDraftRow(
            material: firstMat,
            quantity: firstMat.baseUnit == 'pcs' ? 1 : 100,
            unit: firstMat.baseUnit,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _recipeNameCtrl.dispose();
    _servingCtrl.dispose();
    _instructionsCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  List<String> _unitOptionsFor(RawMaterialModel m) {
    final set = <String>{m.baseUnit};
    if (m.baseUnit == 'g') set.add('kg');
    if (m.baseUnit == 'ml') set.add('L');
    if (m.purchaseUnit.trim().isNotEmpty) set.add(m.purchaseUnit.trim());
    return set.toList();
  }

  double _ingredientCost(_IngredientDraftRow row) {
    final m = row.material;
    final qty = double.tryParse(row.qtyCtrl.text.trim()) ?? 0.0;
    final loss = double.tryParse(row.lossCtrl.text.trim()) ?? 0.0;
    final unitLower = row.unit.trim().toLowerCase();

    double baseUnits = qty;
    if (unitLower == 'kg' && m.baseUnit == 'g') {
      baseUnits = qty * 1000;
    } else if (unitLower == 'l' && m.baseUnit == 'ml') {
      baseUnits = qty * 1000;
    } else if (unitLower == m.purchaseUnit.trim().toLowerCase()) {
      baseUnits = qty * m.conversionFactor;
    }

    final effective = baseUnits * (1.0 + (loss / 100.0));
    return effective * m.costPerBaseUnit;
  }

  double get _sellingPrice {
    if (_selectedMenuItem != null) {
      final sale = _selectedMenuItem!.salePrice;
      if (sale != null && sale > 0) return sale;
      return _selectedMenuItem!.price;
    }
    return widget.editingRecipe?.sellingPrice ?? 0.0;
  }

  void _addIngredientRow() {
    if (widget.rawMaterials.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please create at least one Raw Material first.'),
          backgroundColor: InventoryUiPalette.amber,
        ),
      );
      return;
    }
    final usedIds = _rows.map((r) => r.material.id).toSet();
    final nextMat = widget.rawMaterials.where((m) => !usedIds.contains(m.id)).firstOrNull ?? widget.rawMaterials.first;
    setState(() {
      _rows.add(
        _IngredientDraftRow(
          material: nextMat,
          quantity: nextMat.baseUnit == 'pcs' ? 1 : 50,
          unit: nextMat.baseUnit,
        ),
      );
    });
  }

  Future<void> _openMenuItemPicker() async {
    if (widget.menuItems.isEmpty) return;
    final searchCtrl = TextEditingController();
    final picked = await showModalBottomSheet<MenuItemModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = widget.menuItems.where((m) {
            if (q.isEmpty) return true;
            return m.name.toLowerCase().contains(q) || m.category.toLowerCase().contains(q);
          }).toList();

          return DraggableScrollableSheet(
            initialChildSize: 0.78,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            builder: (ctx, scrollCtrl) => Container(
              decoration: const BoxDecoration(
                color: InventoryUiPalette.pageBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: InventoryUiPalette.pillBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Select POS Menu Item',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: InventoryUiPalette.textDark,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, color: InventoryUiPalette.textDark),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setModalState(() {}),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                    decoration: inventoryInputDecoration(
                      hint: 'Search menu item or category...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'No menu items matched your search.',
                              style: TextStyle(fontSize: 13, color: InventoryUiPalette.textMuted),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final item = filtered[idx];
                              final price = (item.salePrice != null && item.salePrice! > 0)
                                  ? item.salePrice!
                                  : item.price;
                              final isCurrent = _selectedMenuItem?.id == item.id;
                              return InventoryPorcelainCard(
                                onTap: () => Navigator.pop(ctx, item),
                                padding: const EdgeInsets.all(10),
                                radius: 14,
                                borderColor: isCurrent ? InventoryUiPalette.primaryBlue : Colors.white,
                                borderWidth: isCurrent ? 1.6 : 1.1,
                                child: Row(
                                  children: [
                                    InventoryMenuProductAvatar(menuItem: item, size: 44, borderRadius: 10),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            softWrap: true,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: InventoryUiPalette.textDark,
                                            ),
                                          ),
                                          Text(
                                            item.category,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: InventoryUiPalette.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      formatInventoryCurrency(price, symbol: widget.currencySymbol),
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: InventoryUiPalette.primaryBlue,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _selectedMenuItem = picked;
        if (!_isEdit) {
          _recipeNameCtrl.text = '${picked.name} Recipe';
        }
      });
    }
  }

  Future<void> _save() async {
    final productId = _selectedMenuItem?.id ?? widget.editingRecipe?.productId ?? '';
    final productName = _selectedMenuItem?.name ?? widget.editingRecipe?.productName ?? '';
    if (productId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a POS menu item to link this recipe.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
      return;
    }
    if (_rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one raw material ingredient.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
      return;
    }

    for (final row in _rows) {
      final q = double.tryParse(row.qtyCtrl.text.trim()) ?? 0.0;
      if (q <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Quantity for "${row.material.name}" must be greater than zero.'),
            backgroundColor: InventoryUiPalette.rose,
          ),
        );
        return;
      }
    }

    final payload = {
      'productId': productId,
      'productName': productName,
      'recipeName': _recipeNameCtrl.text.trim().isNotEmpty
          ? _recipeNameCtrl.text.trim()
          : '$productName Recipe',
      'servingSize': (double.tryParse(_servingCtrl.text.trim()) ?? 1.0).clamp(0.1, 1000.0),
      'sellingPrice': _sellingPrice,
      'instructions': _instructionsCtrl.text.trim(),
      'ingredients': _rows.map((r) {
        return {
          'materialId': r.material.id,
          'materialName': r.material.name,
          'quantity': double.tryParse(r.qtyCtrl.text.trim()) ?? 0.0,
          'unit': r.unit,
          'preparationLossPercent': double.tryParse(r.lossCtrl.text.trim()) ?? 0.0,
        };
      }).toList(),
    };

    setState(() => _isSaving = true);
    try {
      RecipeModel? saved;
      if (_isEdit) {
        saved = await widget.inventoryService.updateRecipe(widget.editingRecipe!.id, payload);
      } else {
        saved = await widget.inventoryService.createRecipe(payload);
      }
      if (!mounted) return;
      Navigator.pop(context, saved ?? true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEdit ? 'Recipe updated successfully!' : 'Recipe created successfully!'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save recipe: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalCost = _rows.fold(0.0, (sum, r) => sum + _ingredientCost(r));
    final serving = (double.tryParse(_servingCtrl.text.trim()) ?? 1.0).clamp(0.1, 1000.0);
    final perPortionCost = totalCost / serving;
    final sellingPrice = _sellingPrice;
    final foodCostPct = sellingPrice > 0 ? (perPortionCost / sellingPrice) * 100 : 0.0;
    final healthColor = foodCostPct <= 30
        ? InventoryUiPalette.emerald
        : (foodCostPct <= 40 ? InventoryUiPalette.amber : InventoryUiPalette.rose);

    final linkedName = _selectedMenuItem?.name ?? widget.editingRecipe?.productName ?? 'Select Menu Item';
    final linkedCategory = _selectedMenuItem?.category ?? 'POS Menu Item';

    return InventorySubScreenScaffold(
      title: _isEdit ? 'Edit Recipe' : 'Create Recipe',
      isLoading: _isSaving,
      bottomBar: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Recipe Cost: ${formatInventoryCurrency(perPortionCost, symbol: widget.currencySymbol)} / portion',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: InventoryUiPalette.textDark,
                ),
              ),
              Text(
                'Selling: ${formatInventoryCurrency(sellingPrice, symbol: widget.currencySymbol)}  •  Food Cost: ${foodCostPct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: healthColor,
                ),
              ),
            ],
          ),
          InventoryActionButton(
            label: _isEdit ? 'Update Recipe' : 'Save Recipe',
            icon: Icons.check_rounded,
            backgroundColor: InventoryUiPalette.brightBlue,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            fontSize: 14,
            onPressed: _isSaving ? null : _save,
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Dish Header / Linked Menu Item Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              onTap: _isEdit ? null : _openMenuItemPicker,
              child: Row(
                children: [
                  InventoryMenuProductAvatar(
                    menuItem: _selectedMenuItem,
                    fallbackName: linkedName,
                    size: 62,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          linkedName,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: InventoryUiPalette.textDark,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$linkedCategory  •  Selling: ${formatInventoryCurrency(sellingPrice, symbol: widget.currencySymbol)}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: InventoryUiPalette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_isEdit && widget.menuItems.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    InventoryActionButton(
                      label: 'Change',
                      isSecondary: true,
                      fontSize: 12,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      onPressed: _openMenuItemPicker,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Recipe Metadata Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, c) {
                  final nameField = InventoryLabeledField(
                    label: 'Recipe Name *',
                    child: TextField(
                      controller: _recipeNameCtrl,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'e.g. Standard Portion Recipe'),
                    ),
                  );
                  final yieldField = InventoryLabeledField(
                    label: 'Serving / Yield',
                    child: TextField(
                      controller: _servingCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(suffixText: 'Portion'),
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (c.maxWidth >= 520)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: nameField),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: yieldField),
                          ],
                        )
                      else ...[
                        nameField,
                        const SizedBox(height: 12),
                        yieldField,
                      ],
                      const SizedBox(height: 12),
                      InventoryLabeledField(
                        label: 'Preparation Instructions (Optional)',
                        child: TextField(
                          controller: _instructionsCtrl,
                          maxLines: 2,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(hint: 'Kitchen prep notes, plating steps...'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Ingredients Card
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
                        'Ingredients (Raw Materials)',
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
                        onPressed: _addIngredientRow,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_rows.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: InventoryUiPalette.sunkenSurface.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: InventoryUiPalette.pillBorder),
                      ),
                      child: const Text(
                        'No ingredients added yet. Tap "Add Item" above to link raw materials.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                      ),
                    )
                  else
                    ...List.generate(_rows.length, (i) {
                      final row = _rows[i];
                      final lineCost = _ingredientCost(row);
                      final unitOptions = _unitOptionsFor(row.material);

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
                                    key: ValueKey(row.material.id),
                                    initialValue: widget.rawMaterials.where((m) => m.id == row.material.id).firstOrNull ??
                                        widget.rawMaterials.first,
                                    isExpanded: true,
                                    dropdownColor: Colors.white,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: InventoryUiPalette.textDark,
                                    ),
                                    decoration: inventoryInputDecoration(),
                                    items: widget.rawMaterials
                                        .map(
                                          (m) => DropdownMenuItem(
                                            value: m,
                                            child: Text('${m.name} (${m.compactStock})'),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() {
                                          row.material = v;
                                          row.unit = v.baseUnit;
                                        });
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: 'Remove Ingredient',
                                  onPressed: () {
                                    setState(() {
                                      final removed = _rows.removeAt(i);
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
                                  flex: 3,
                                  child: InventoryLabeledField(
                                    label: 'Quantity',
                                    child: TextField(
                                      controller: row.qtyCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (_) => setState(() {}),
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(hint: '100'),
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
                                      initialValue: unitOptions.contains(row.unit) ? row.unit : row.material.baseUnit,
                                      isExpanded: true,
                                      dropdownColor: Colors.white,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(),
                                      items: unitOptions
                                          .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) setState(() => row.unit = v);
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: InventoryLabeledField(
                                    label: 'Loss %',
                                    child: TextField(
                                      controller: row.lossCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (_) => setState(() {}),
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                      decoration: inventoryInputDecoration(suffixText: '%'),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Unit Cost: ${widget.currencySymbol}${row.material.costPerBaseUnit.toStringAsFixed(3)} / ${row.material.baseUnit}',
                                  style: const TextStyle(fontSize: 11.5, color: InventoryUiPalette.textMuted),
                                ),
                                Text(
                                  'Ingredient Cost: ${formatInventoryCurrency(lineCost, symbol: widget.currencySymbol)}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: InventoryUiPalette.primaryBlue,
                                  ),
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
          ],
        ),
      ),
    );
  }
}
