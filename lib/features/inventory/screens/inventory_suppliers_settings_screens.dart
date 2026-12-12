import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/raw_material_model.dart';
import '../services/restaurant_inventory_service.dart';
import '../widgets/inventory_ui_components.dart';
import 'stock_operation_forms.dart';

// =============================================================================
// SUPPLIERS MANAGEMENT SCREEN (Mockup Screen 2 -> Suppliers)
// =============================================================================

class InventorySuppliersScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const InventorySuppliersScreen({
    super.key,
    required this.rawMaterials,
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<InventorySuppliersScreen> createState() => _InventorySuppliersScreenState();
}

class _InventorySuppliersScreenState extends State<InventorySuppliersScreen> {
  final _searchCtrl = TextEditingController();
  late List<RawMaterialModel> _materials;
  bool _hasUpdates = false;

  @override
  void initState() {
    super.initState();
    _materials = List.from(widget.rawMaterials);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _assignSupplierDialog() async {
    if (_materials.isEmpty) return;
    final supCtrl = TextEditingController();
    RawMaterialModel selected = _materials.first;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            'Assign Preferred Supplier',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InventoryLabeledField(
                label: 'Select Material',
                child: DropdownButtonFormField<RawMaterialModel>(
                  key: ValueKey(selected.id),
                  initialValue: selected,
                  isExpanded: true,
                  dropdownColor: Colors.white,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                  decoration: inventoryInputDecoration(),
                  items: _materials.map((m) => DropdownMenuItem(value: m, child: Text(m.name))).toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDlgState(() {
                        selected = v;
                        supCtrl.text = v.preferredSupplier;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(height: 12),
              InventoryLabeledField(
                label: 'Supplier Name *',
                child: TextField(
                  controller: supCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                  decoration: inventoryInputDecoration(hint: 'e.g. Fresh Mart Suppliers'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            InventoryActionButton(
              label: 'Save Supplier',
              fontSize: 12.5,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () async {
                final name = supCtrl.text.trim();
                if (name.isEmpty) return;
                await widget.inventoryService.updateRawMaterial(selected.id, {
                  'preferredSupplier': name,
                });
                if (!ctx.mounted) return;
                Navigator.pop(ctx, true);
              },
            ),
          ],
        ),
      ),
    );
    supCtrl.dispose();

    if (saved == true && mounted) {
      final fresh = await widget.inventoryService.fetchRawMaterials();
      if (!mounted) return;
      setState(() {
        _materials = fresh;
        _hasUpdates = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<RawMaterialModel>>{};
    final unassigned = <RawMaterialModel>[];
    for (final m in _materials) {
      final sup = m.preferredSupplier.trim();
      if (sup.isEmpty) {
        unassigned.add(m);
      } else {
        grouped.putIfAbsent(sup, () => []).add(m);
      }
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final suppliers = grouped.entries.where((e) {
      if (q.isEmpty) return true;
      return e.key.toLowerCase().contains(q) ||
          e.value.any((m) => m.name.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    final allSupplierNames = grouped.keys.toList();

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: InventorySubScreenScaffold(
        title: 'Suppliers',
        trailing: InventoryActionButton(
          label: 'Assign',
          icon: Icons.add_rounded,
          fontSize: 12,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          onPressed: _assignSupplierDialog,
        ),
        bottomBar: _hasUpdates
            ? InventoryActionButton(
                label: 'Done',
                expand: true,
                onPressed: () => Navigator.pop(context, true),
              )
            : null,
        body: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                decoration: inventoryInputDecoration(
                  hint: 'Search supplier or supplied ingredient...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                ),
              ),
              const SizedBox(height: 12),
              if (suppliers.isEmpty)
                InventoryPorcelainCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(Icons.local_shipping_outlined, size: 42, color: InventoryUiPalette.primaryBlue),
                      const SizedBox(height: 10),
                      const Text(
                        'No Suppliers Linked Yet',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Assign preferred suppliers on materials or record a Purchase (GRN) with a supplier name.',
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                      ),
                      const SizedBox(height: 12),
                      InventoryActionButton(
                        label: 'Assign Supplier to Material',
                        icon: Icons.person_add_alt_1_rounded,
                        onPressed: _assignSupplierDialog,
                      ),
                    ],
                  ),
                )
              else
                ...suppliers.map((entry) {
                  final mats = entry.value;
                  final totalVal = mats.fold(0.0, (s, m) => s + m.valuation);
                  final lowCount = mats.where((m) => m.isLowStock || m.isOutOfStock).length;
                  return InventoryPorcelainCard(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.local_shipping_rounded, color: InventoryUiPalette.primaryBlue, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.key,
                                    softWrap: true,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                                  ),
                                  Text(
                                    '${mats.length} material(s) • Stock Value: ${formatInventoryCurrency(totalVal, symbol: widget.currencySymbol)}',
                                    softWrap: true,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            if (lowCount > 0)
                              InventoryStatusBadge(
                                label: '$lowCount Low',
                                color: InventoryUiPalette.amber,
                                backgroundColor: InventoryUiPalette.amberBg,
                                borderColor: InventoryUiPalette.amberBorder,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: mats.map((m) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: InventoryUiPalette.pillBorder),
                              ),
                              child: Text(
                                '${m.name} (${m.compactStock})',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: InventoryUiPalette.textBody),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: InventoryActionButton(
                            label: 'Record Purchase (GRN)',
                            icon: Icons.add_shopping_cart_rounded,
                            backgroundColor: InventoryUiPalette.emerald,
                            fontSize: 12.5,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            onPressed: () async {
                              final res = await Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AddPurchaseGrnScreen(
                                    rawMaterials: _materials,
                                    preselectedMaterial: mats.first,
                                    initialSupplier: entry.key,
                                    knownSuppliers: allSupplierNames,
                                    inventoryService: widget.inventoryService,
                                    currencySymbol: widget.currencySymbol,
                                  ),
                                ),
                              );
                              if (res == true && mounted) {
                                final fresh = await widget.inventoryService.fetchRawMaterials();
                                if (!mounted) return;
                                setState(() {
                                  _materials = fresh;
                                  _hasUpdates = true;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              if (unassigned.isNotEmpty) ...[
                const SizedBox(height: 8),
                InventoryPorcelainCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Unassigned Materials (${unassigned.length})',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: unassigned.map((m) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: InventoryUiPalette.pillBorder),
                            ),
                            child: Text(m.name, style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted, fontWeight: FontWeight.w600)),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// INVENTORY SETTINGS SCREEN (Mockup Screen 2 -> Settings: Units, Categories, Alerts)
// =============================================================================

class InventorySettingsScreen extends StatefulWidget {
  final List<RawMaterialModel> rawMaterials;
  final RestaurantInventoryService inventoryService;

  const InventorySettingsScreen({
    super.key,
    required this.rawMaterials,
    required this.inventoryService,
  });

  @override
  State<InventorySettingsScreen> createState() => _InventorySettingsScreenState();
}

class _InventorySettingsScreenState extends State<InventorySettingsScreen> {
  static const _prefAutoMode = 'inv_pref_auto_deduct';
  static const _prefLowAlerts = 'inv_pref_low_stock_alerts';

  bool _defaultAutoDeduct = true;
  bool _lowStockAlertsEnabled = true;
  bool _isUpdatingMaterial = false;
  late List<RawMaterialModel> _materials;

  @override
  void initState() {
    super.initState();
    _materials = List.from(widget.rawMaterials);
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _defaultAutoDeduct = prefs.getBool(_prefAutoMode) ?? true;
      _lowStockAlertsEnabled = prefs.getBool(_prefLowAlerts) ?? true;
    });
  }

  Future<void> _savePref(String key, bool val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, val);
  }

  Future<void> _toggleMaterialMode(RawMaterialModel m, bool auto) async {
    setState(() => _isUpdatingMaterial = true);
    try {
      final newMode = auto ? 'automatic' : 'manual';
      final updated = await widget.inventoryService.updateRawMaterial(m.id, {
        'inventoryMode': newMode,
      });
      if (!mounted) return;
      setState(() {
        final idx = _materials.indexWhere((x) => x.id == m.id);
        if (idx != -1) {
          _materials[idx] = updated ?? m.copyWith(inventoryMode: newMode);
        }
        _isUpdatingMaterial = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingMaterial = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update mode: $e'), backgroundColor: InventoryUiPalette.rose),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoryCounts = <String, int>{};
    for (final m in _materials) {
      categoryCounts[m.category] = (categoryCounts[m.category] ?? 0) + 1;
    }

    return InventorySubScreenScaffold(
      title: 'Inventory Settings',
      isLoading: _isUpdatingMaterial,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // General Alert & Tracking Preferences
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Alerts & Deduction Rules',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Default to Automatic POS Deduction (Mode A)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                    ),
                    subtitle: const Text(
                      'New materials auto-deduct ingredients when linked menu recipes are billed at POS.',
                      style: TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                    ),
                    value: _defaultAutoDeduct,
                    activeTrackColor: InventoryUiPalette.brightBlue,
                    onChanged: (v) {
                      setState(() => _defaultAutoDeduct = v);
                      _savePref(_prefAutoMode, v);
                    },
                  ),
                  const Divider(),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Low Stock & Out-of-Stock Attention Alerts',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                    ),
                    subtitle: const Text(
                      'Highlight low and empty ingredients on Overview and Raw Materials screens.',
                      style: TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                    ),
                    value: _lowStockAlertsEnabled,
                    activeTrackColor: InventoryUiPalette.brightBlue,
                    onChanged: (v) {
                      setState(() => _lowStockAlertsEnabled = v);
                      _savePref(_prefLowAlerts, v);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Categories Overview
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Categories',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Active raw material categories in your inventory:',
                    style: TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final cat in {...InventoryUiPalette.defaultCategories, ...categoryCounts.keys})
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: InventoryUiPalette.pillBorder),
                          ),
                          child: Text(
                            '$cat (${categoryCounts[cat] ?? 0})',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Standard Unit Conversions Reference
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Standard Units & Conversions',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                  ),
                  const SizedBox(height: 10),
                  for (final rule in [
                    ('Mass', '1 Kilogram (kg) = 1,000 Grams (g)'),
                    ('Volume', '1 Litre (L) = 1,000 Millilitres (ml)'),
                    ('Count', '1 Piece (pcs) / Box / Pack = Custom multiplier'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(rule.$1, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              rule.$2,
                              softWrap: true,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textBody),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Per-Material Auto Deduction Switch List
            if (_materials.isNotEmpty)
              InventoryPorcelainCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Material Tracking Mode (Auto vs Manual)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Toggle which raw materials auto-deduct on POS billing.',
                      style: TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                    ),
                    const SizedBox(height: 10),
                    ..._materials.map((m) {
                      final isAuto = m.inventoryMode == 'automatic';
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.name, softWrap: true, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                                  Text('${m.category} • ${isAuto ? 'Mode A: Automatic' : 'Mode B: Manual'}', style: const TextStyle(fontSize: 11.5, color: InventoryUiPalette.textMuted)),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              value: isAuto,
                              activeTrackColor: InventoryUiPalette.brightBlue,
                              onChanged: (v) => _toggleMaterialMode(m, v),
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
