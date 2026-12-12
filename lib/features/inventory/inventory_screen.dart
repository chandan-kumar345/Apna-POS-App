import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/database/database_service.dart';
import '../../core/models/menu_item_model.dart';
import '../../core/services/subscription_service.dart';
import '../../core/widgets/neumorphic_top_header.dart';
import '../subscription/screens/subscription_screen.dart';
import 'models/inventory_movement_model.dart';
import 'models/raw_material_model.dart';
import 'models/recipe_model.dart';
import 'screens/add_raw_material_screen.dart';
import 'screens/create_recipe_screen.dart';
import 'screens/inventory_report_views.dart';
import 'screens/inventory_suppliers_settings_screens.dart';
import 'screens/stock_operation_forms.dart';
import 'services/restaurant_inventory_service.dart';
import 'widgets/inventory_ui_components.dart';

class InventoryScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final RestaurantInventoryService? inventoryService;
  final int initialTabIndex;
  final List<RawMaterialModel>? initialMaterials;
  final List<RecipeModel>? initialRecipes;
  final List<InventoryMovementModel>? initialMovements;
  final Map<String, dynamic>? initialSummary;
  final bool skipInitialSync;

  const InventoryScreen({
    super.key,
    this.onBack,
    this.inventoryService,
    this.initialTabIndex = 0,
    this.initialMaterials,
    this.initialRecipes,
    this.initialMovements,
    this.initialSummary,
    this.skipInitialSync = false,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final DatabaseService _db = DatabaseService();
  late final RestaurantInventoryService _inventoryService =
      widget.inventoryService ?? RestaurantInventoryService();

  // Tabs: 0 = Overview, 1 = Hub, 2 = Raw Materials, 3 = Recipes, 4 = Operations, 5 = Reports
  late int _selectedTabIndex;

  bool _isLoading = false;
  bool _showMaterialFilters = false;
  String _searchQuery = '';
  String _recipeSearchQuery = '';
  String _selectedCategory = 'All';
  String _selectedRecipeCategory = 'All';
  String _selectedStockStatus = 'All'; // All, In Stock, Low Stock, Out of Stock
  String _selectedMode = 'All'; // All, Automatic, Manual
  String _trendRange = '7d'; // 7d, 14d

  // Dynamic backend state
  List<RawMaterialModel> _rawMaterials = [];
  List<RecipeModel> _recipes = [];
  List<InventoryMovementModel> _movementsLedger = [];
  Map<String, dynamic>? _dashboardSummary;

  // In-memory cache across screen visits inside app session
  static Map<String, dynamic>? _cachedSummary;
  static List<RawMaterialModel>? _cachedMaterials;
  static List<RecipeModel>? _cachedRecipes;
  static List<InventoryMovementModel>? _cachedMovements;

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex.clamp(0, 5);
    _db.addListener(_onDbChange);

    if (widget.initialMaterials != null) {
      _rawMaterials = List.from(widget.initialMaterials!);
    } else if (_cachedMaterials != null) {
      _rawMaterials = _cachedMaterials!;
    }

    if (widget.initialRecipes != null) {
      _recipes = List.from(widget.initialRecipes!);
    } else if (_cachedRecipes != null) {
      _recipes = _cachedRecipes!;
    }

    if (widget.initialMovements != null) {
      _movementsLedger = List.from(widget.initialMovements!);
    } else if (_cachedMovements != null) {
      _movementsLedger = _cachedMovements!;
    }

    if (widget.initialSummary != null) {
      _dashboardSummary = Map<String, dynamic>.from(widget.initialSummary!);
    } else if (_cachedSummary != null) {
      _dashboardSummary = _cachedSummary;
    }

    if (!widget.skipInitialSync) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _db.removeListener(_onDbChange);
    super.dispose();
  }

  bool _needsRefreshWhenVisible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool isVisible = TickerMode.valuesOf(context).enabled;
    if (isVisible && _needsRefreshWhenVisible) {
      _needsRefreshWhenVisible = false;
      if (mounted) setState(() {});
    }
  }

  void _onDbChange() {
    if (!mounted) return;
    final bool isVisible = TickerMode.valuesOf(context).enabled;
    if (isVisible) {
      setState(() {});
    } else {
      _needsRefreshWhenVisible = true;
    }
  }

  String get _currency => _db.restaurant?.currencySymbol ?? '₹';

  Future<void> _openSubscription() async {
    if (await SubscriptionService().refreshAccess() || !mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const SubscriptionScreen(sourceFeature: 'inventory'),
      ),
    );
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    final bool hasCached = _rawMaterials.isNotEmpty || _dashboardSummary != null;
    if (!hasCached) {
      setState(() => _isLoading = true);
    }

    try {
      final primary = await Future.wait([
        _inventoryService.fetchDashboardSummary(),
        _inventoryService.fetchRawMaterials(),
        _inventoryService.fetchRecipes(),
      ]);

      if (!mounted) return;
      setState(() {
        if (primary[0] != null) {
          _dashboardSummary = primary[0] as Map<String, dynamic>;
          _cachedSummary = _dashboardSummary;
        }
        final materials = primary[1] as List<RawMaterialModel>;
        _rawMaterials = materials;
        _cachedMaterials = materials;

        final recipes = primary[2] as List<RecipeModel>;
        _recipes = recipes;
        _cachedRecipes = recipes;
        _isLoading = false;
      });

      final movements = await _inventoryService.fetchMovementsLedger(limit: 150);
      if (!mounted) return;
      setState(() {
        _movementsLedger = movements;
        _cachedMovements = movements;
      });
    } catch (e) {
      debugPrint('[InventoryScreen._loadData] Sync error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<String> get _dynamicCategories {
    final set = <String>{'All', ...InventoryUiPalette.defaultCategories};
    for (final m in _rawMaterials) {
      if (m.category.trim().isNotEmpty) set.add(m.category.trim());
    }
    return set.toList();
  }

  List<String> get _knownSuppliers {
    final set = <String>{};
    for (final m in _rawMaterials) {
      if (m.preferredSupplier.trim().isNotEmpty) {
        set.add(m.preferredSupplier.trim());
      }
    }
    return set.toList()..sort();
  }

  MenuItemModel? _menuItemForRecipe(RecipeModel recipe) {
    return _db.menuItems
        .where((m) => m.id == recipe.productId || m.productId == recipe.productId)
        .firstOrNull;
  }

  // ===========================================================================
  // NAVIGATION HELPERS TO DEDICATED SUB-SCREENS
  // ===========================================================================

  Future<void> _openAddOrEditMaterial([RawMaterialModel? editing]) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddRawMaterialScreen(
          editingMaterial: editing,
          availableCategories: _dynamicCategories,
          knownSuppliers: _knownSuppliers,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (result != null && mounted) {
      await _loadData();
    }
  }

  Future<void> _openCreateOrEditRecipe([RecipeModel? editing]) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateRecipeScreen(
          editingRecipe: editing,
          rawMaterials: _rawMaterials,
          menuItems: _db.menuItems,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (result != null && mounted) {
      await _loadData();
    }
  }

  Future<void> _openPurchaseGrn([RawMaterialModel? preselected]) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddPurchaseGrnScreen(
          rawMaterials: _rawMaterials,
          preselectedMaterial: preselected,
          knownSuppliers: _knownSuppliers,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (result == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openStockIssue({
    RawMaterialModel? preselected,
    String initialReason = 'Kitchen Issue',
  }) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockIssueWastageScreen(
          rawMaterials: _rawMaterials,
          preselectedMaterial: preselected,
          initialReasonCategory: initialReason,
          inventoryService: _inventoryService,
        ),
      ),
    );
    if (result == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openStockAudit([RawMaterialModel? preselected]) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockAdjustmentAuditScreen(
          rawMaterials: _rawMaterials,
          preselectedMaterial: preselected,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (result == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openOpeningStockSetup() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OpeningStockSetupScreen(
          rawMaterials: _rawMaterials,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (result == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openSuppliers() async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InventorySuppliersScreen(
          rawMaterials: _rawMaterials,
          inventoryService: _inventoryService,
          currencySymbol: _currency,
        ),
      ),
    );
    if (res == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InventorySettingsScreen(
          rawMaterials: _rawMaterials,
          inventoryService: _inventoryService,
        ),
      ),
    );
    if (mounted) await _loadData();
  }

  Future<void> _confirmArchiveMaterial(RawMaterialModel material) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Archive Raw Material?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
        ),
        content: Text(
          'Archive "${material.name}"? Historical movements will remain in the audit ledger, and the item will be hidden from active lists.',
          style: const TextStyle(fontSize: 13.5, color: InventoryUiPalette.textBody, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          InventoryActionButton(
            label: 'Archive',
            backgroundColor: InventoryUiPalette.rose,
            fontSize: 13,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final ok = await _inventoryService.archiveRawMaterial(material.id);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${material.name} archived'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
      await _loadData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not archive material. Please try again.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  Future<void> _confirmDeleteRecipe(RecipeModel recipe) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Remove Recipe?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
        ),
        content: Text(
          'Archive recipe for "${recipe.productName}"? Automatic ingredient deduction will stop for future orders of this item.',
          style: const TextStyle(fontSize: 13.5, color: InventoryUiPalette.textBody, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          InventoryActionButton(
            label: 'Remove Recipe',
            backgroundColor: InventoryUiPalette.rose,
            fontSize: 13,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final ok = await _inventoryService.deleteRecipe(recipe.id);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Recipe for ${recipe.productName} removed'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
      await _loadData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not remove recipe. Please try again.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  // ===========================================================================
  // BUILD SHELL
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final bool isStandaloneRoute = widget.onBack == null && Navigator.canPop(context);

    return Scaffold(
      backgroundColor: InventoryUiPalette.pageBg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: isStandaloneRoute,
        bottom: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isStandaloneRoute)
                  NeumorphicSubScreenHeader(
                    title: 'Inventory',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NeumorphicCircleActionButton(
                          icon: Icons.sync_rounded,
                          tooltip: 'Sync Inventory',
                          onPressed: _loadData,
                        ),
                      ],
                    ),
                  ),
                _buildTopWorkspaceHeader(showTitleRow: !isStandaloneRoute),
                Expanded(
                  child: _isLoading && _rawMaterials.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: InventoryUiPalette.primaryBlue,
                          ),
                        )
                      : _buildSelectedTabBody(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopWorkspaceHeader({required bool showTitleRow}) {
    final tabs = [
      (label: 'Overview', icon: Icons.dashboard_rounded),
      (label: 'Inventory Hub', icon: Icons.grid_view_rounded),
      (label: 'Raw Materials', icon: Icons.inventory_2_rounded),
      (label: 'Recipes', icon: Icons.menu_book_rounded),
      (label: 'Operations', icon: Icons.swap_horiz_rounded),
      (label: 'Reports', icon: Icons.analytics_rounded),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: InventoryPorcelainCard(
        padding: const EdgeInsets.all(12),
        radius: 18,
        softShadow: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showTitleRow) ...[
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [InventoryUiPalette.brightBlue, InventoryUiPalette.navyBrand],
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.inventory_2_rounded, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Inventory Management',
                              softWrap: true,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: InventoryUiPalette.textDark,
                                letterSpacing: -0.2,
                              ),
                            ),
                            Text(
                              '${_rawMaterials.length} raw materials • ${_recipes.length} recipes',
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: InventoryUiPalette.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      InventoryActionButton(
                        label: 'Plan',
                        icon: Icons.workspace_premium_rounded,
                        isSecondary: true,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        onPressed: _openSubscription,
                      ),
                      InventoryActionButton(
                        label: _isLoading ? 'Syncing...' : 'Sync',
                        icon: Icons.sync_rounded,
                        isSecondary: true,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        onPressed: _isLoading ? null : _loadData,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            // Wrapped navigation pills so EVERY tab label & icon is visible cleanly on mobile & desktop
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: List.generate(tabs.length, (idx) {
                final tab = tabs[idx];
                return InventoryFilterChip(
                  label: tab.label,
                  icon: tab.icon,
                  isSelected: _selectedTabIndex == idx,
                  activeColor: InventoryUiPalette.primaryBlue,
                  onTap: () => setState(() => _selectedTabIndex = idx),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedTabBody() {
    switch (_selectedTabIndex) {
      case 0:
        return _buildOverviewTab();
      case 1:
        return _buildInventoryHubTab();
      case 2:
        return _buildRawMaterialsTab();
      case 3:
        return _buildRecipesTab();
      case 4:
        return _buildOperationsTab();
      case 5:
        return _buildReportsTab();
      default:
        return _buildOverviewTab();
    }
  }

  // ===========================================================================
  // TAB 0: INVENTORY OVERVIEW DASHBOARD (Mockup Screen 1)
  // ===========================================================================

  List<ConsumptionTrendPoint> _buildConsumptionTrendPoints() {
    final days = _trendRange == '14d' ? 14 : 7;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    // Build day buckets
    final bucketKeys = <String>[];
    final map = <String, ({String label, double value, double qty})>{};
    for (int i = days - 1; i >= 0; i--) {
      final d = todayStart.subtract(Duration(days: i));
      final key = DateFormat('yyyy-MM-dd').format(d);
      final label = days <= 7 ? DateFormat('E').format(d) : DateFormat('dd/MM').format(d);
      bucketKeys.add(key);
      map[key] = (label: label, value: 0.0, qty: 0.0);
    }

    // Prefer movement ledger when available since it supports both 7d and 14d dynamically
    if (_movementsLedger.isNotEmpty) {
      for (final mov in _movementsLedger) {
        if (mov.movementType != 'sale_consumption' &&
            mov.movementType != 'stock_out' &&
            mov.movementType != 'wastage') {
          continue;
        }
        final localDate = mov.createdAt.toLocal();
        final key = DateFormat('yyyy-MM-dd').format(localDate);
        final prev = map[key];
        if (prev != null) {
          map[key] = (
            label: prev.label,
            value: prev.value + mov.totalCost.abs(),
            qty: prev.qty + mov.quantityDeltaBaseUnits.abs(),
          );
        }
      }
    } else if (_trendRange == '7d' && _dashboardSummary?['dailyConsumption'] is List) {
      final serverList = _dashboardSummary!['dailyConsumption'] as List<dynamic>;
      for (final raw in serverList) {
        if (raw is! Map) continue;
        final key = raw['date']?.toString() ?? '';
        final prev = map[key];
        if (prev != null) {
          map[key] = (
            label: prev.label,
            value: (raw['value'] as num?)?.toDouble() ?? 0.0,
            qty: (raw['quantity'] as num?)?.toDouble() ?? 0.0,
          );
        }
      }
    }

    return bucketKeys.map((k) {
      final e = map[k]!;
      return ConsumptionTrendPoint(label: e.label, value: e.value, quantity: e.qty);
    }).toList();
  }

  Widget _buildOverviewTab() {
    final double totalValuation = _dashboardSummary?['totalInventoryValue'] != null
        ? (_dashboardSummary!['totalInventoryValue'] as num).toDouble()
        : _rawMaterials.fold(0.0, (sum, m) => sum + m.valuation);
    final int inStockCount = _rawMaterials.where((m) => m.isInStock).length;
    final int lowStockCount = _rawMaterials.where((m) => m.isLowStock).length;
    final int outOfStockCount = _rawMaterials.where((m) => m.isOutOfStock).length;
    final int alertCount = lowStockCount + outOfStockCount;

    final double todayConsumptionVal = _dashboardSummary?['todayStockOutValue'] != null
        ? (_dashboardSummary!['todayStockOutValue'] as num).toDouble()
        : 0.0;

    final double mtdPurchaseVal = _dashboardSummary?['monthStockInValue'] != null
        ? (_dashboardSummary!['monthStockInValue'] as num).toDouble()
        : _movementsLedger
            .where((m) =>
                m.movementType == 'purchase_receipt' &&
                m.createdAt.year == DateTime.now().year &&
                m.createdAt.month == DateTime.now().month)
            .fold(0.0, (sum, m) => sum + m.totalCost.abs());

    final trendPoints = _buildConsumptionTrendPoints();

    return RefreshIndicator(
      onRefresh: _loadData,
      color: InventoryUiPalette.primaryBlue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Subheader Card ("Inventory Overview - Today's Performance")
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Inventory Overview',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: InventoryUiPalette.textDark,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        "Today's Performance & Stock Health",
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: InventoryUiPalette.textMuted,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      InventoryActionButton(
                        label: 'Add Material',
                        icon: Icons.add_rounded,
                        isSecondary: true,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openAddOrEditMaterial(),
                      ),
                      InventoryActionButton(
                        label: 'Purchase (GRN)',
                        icon: Icons.add_shopping_cart_rounded,
                        backgroundColor: InventoryUiPalette.brightBlue,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openPurchaseGrn(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 2x2 / 4-column Responsive KPI Cards (Mockup Screen 1)
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 860 ? 4 : 2;
                final cardW = (w - ((cols - 1) * 10)) / cols;

                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    InventoryKpiCard(
                      title: 'Stock Value',
                      value: formatInventoryCurrency(totalValuation, symbol: _currency),
                      subtitle: '${_rawMaterials.length} total items',
                      icon: Icons.account_balance_wallet_rounded,
                      accentColor: InventoryUiPalette.primaryBlue,
                      width: cardW,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => StockSummaryReportScreen(
                            rawMaterials: _rawMaterials,
                            currencySymbol: _currency,
                          ),
                        ),
                      ),
                    ),
                    InventoryKpiCard(
                      title: 'Consumption',
                      value: formatInventoryCurrency(todayConsumptionVal, symbol: _currency),
                      subtitle: "Today's kitchen usage",
                      icon: Icons.trending_up_rounded,
                      accentColor: InventoryUiPalette.emerald,
                      width: cardW,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ConsumptionReportScreen(
                            inventoryService: _inventoryService,
                            rawMaterials: _rawMaterials,
                            currencySymbol: _currency,
                          ),
                        ),
                      ),
                    ),
                    InventoryKpiCard(
                      title: 'Purchase (MTD)',
                      value: formatInventoryCurrency(mtdPurchaseVal, symbol: _currency),
                      subtitle: 'Month-to-date receipts',
                      icon: Icons.shopping_cart_checkout_rounded,
                      accentColor: InventoryUiPalette.skyBlue,
                      width: cardW,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PurchaseReportScreen(
                            inventoryService: _inventoryService,
                            fallbackMovements: _movementsLedger,
                            currencySymbol: _currency,
                          ),
                        ),
                      ),
                    ),
                    InventoryKpiCard(
                      title: 'Low Stock Items',
                      value: '$alertCount Items',
                      subtitle: '$outOfStockCount out • $lowStockCount low',
                      icon: Icons.warning_amber_rounded,
                      accentColor: outOfStockCount > 0
                          ? InventoryUiPalette.rose
                          : InventoryUiPalette.amber,
                      width: cardW,
                      highlightBorder: alertCount > 0,
                      onTap: () {
                        setState(() {
                          _selectedStockStatus = outOfStockCount > 0 && lowStockCount == 0
                              ? 'Out of Stock'
                              : 'Low Stock';
                          _selectedTabIndex = 2;
                        });
                      },
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),

            // Attention Banner when Low/Out stock exists
            if (alertCount > 0) ...[
              _buildAttentionBanner(lowStockCount + outOfStockCount),
              const SizedBox(height: 12),
            ],

            // Charts Row: Stock Health Donut + Consumption Trend Bar Chart
            LayoutBuilder(
              builder: (context, constraints) {
                final donut = StockHealthDonutCard(
                  inStockCount: inStockCount,
                  lowStockCount: lowStockCount,
                  outOfStockCount: outOfStockCount,
                  onSelectStatus: (st) {
                    setState(() {
                      _selectedStockStatus = st;
                      _selectedTabIndex = 2;
                    });
                  },
                );
                final trend = ConsumptionTrendChartCard(
                  points: trendPoints,
                  selectedRange: _trendRange,
                  currencySymbol: _currency,
                  onRangeChanged: (v) => setState(() => _trendRange = v),
                );

                if (constraints.maxWidth >= 760) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: donut),
                      const SizedBox(width: 12),
                      Expanded(child: trend),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [donut, const SizedBox(height: 12), trend],
                );
              },
            ),
            const SizedBox(height: 12),

            // Quick Actions Strip (All visible using Wrap)
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quick Operations',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: InventoryUiPalette.textDark,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      InventoryActionButton(
                        label: 'Add Material',
                        icon: Icons.add_box_outlined,
                        backgroundColor: InventoryUiPalette.primaryBlue,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openAddOrEditMaterial(),
                      ),
                      InventoryActionButton(
                        label: 'Purchase (GRN)',
                        icon: Icons.archive_outlined,
                        backgroundColor: InventoryUiPalette.emerald,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openPurchaseGrn(),
                      ),
                      InventoryActionButton(
                        label: 'Stock Issue / Wastage',
                        icon: Icons.unarchive_outlined,
                        backgroundColor: InventoryUiPalette.rose,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openStockIssue(),
                      ),
                      InventoryActionButton(
                        label: 'Create Recipe',
                        icon: Icons.restaurant_menu_rounded,
                        backgroundColor: InventoryUiPalette.purple,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openCreateOrEditRecipe(),
                      ),
                      InventoryActionButton(
                        label: 'Physical Audit',
                        icon: Icons.fact_check_outlined,
                        backgroundColor: InventoryUiPalette.amber,
                        fontSize: 12.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        onPressed: () => _openStockAudit(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Top Stocked / Consumed & Recent Transactions Split
            LayoutBuilder(
              builder: (context, constraints) {
                final left = _buildTopMaterialsSummaryCard();
                final right = _buildRecentTransactionsCard();
                if (constraints.maxWidth >= 740) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 12),
                      Expanded(child: right),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [left, const SizedBox(height: 12), right],
                );
              },
            ),
            const SizedBox(height: 12),

            // Recommended Flow Bottom Guide
            InventoryProcessFlowCard(
              onStepTap: (step) {
                switch (step) {
                  case 0:
                    setState(() => _selectedTabIndex = 2);
                    break;
                  case 1:
                    setState(() => _selectedTabIndex = 3);
                    break;
                  case 2:
                    _openPurchaseGrn();
                    break;
                  case 3:
                    _openStockIssue();
                    break;
                  case 4:
                    setState(() => _selectedTabIndex = 5);
                    break;
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttentionBanner(int totalAlerts) {
    final lowItems = _rawMaterials.where((m) => m.isLowStock || m.isOutOfStock).toList();
    final previewNames = lowItems.take(3).map((m) => '${m.name} (${m.compactStock})').join(', ');
    final moreText = lowItems.length > 3 ? ' + ${lowItems.length - 3} more' : '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: InventoryUiPalette.roseBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: InventoryUiPalette.roseBorder, width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: InventoryUiPalette.rose, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Attention Needed: $totalAlerts material(s) low or out of stock',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '$previewNames$moreText',
            softWrap: true,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFB91C1C),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InventoryActionButton(
                label: 'Restock Now',
                icon: Icons.add_shopping_cart_rounded,
                backgroundColor: InventoryUiPalette.rose,
                fontSize: 12.5,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                onPressed: () => _openPurchaseGrn(lowItems.isNotEmpty ? lowItems.first : null),
              ),
              InventoryActionButton(
                label: 'View Low Stock Report',
                icon: Icons.visibility_outlined,
                isSecondary: true,
                fontSize: 12.5,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LowStockReportScreen(
                      rawMaterials: _rawMaterials,
                      inventoryService: _inventoryService,
                      onStockUpdated: _loadData,
                      currencySymbol: _currency,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopMaterialsSummaryCard() {
    final topConsumedRaw = (_dashboardSummary?['topConsumed'] as List<dynamic>?) ?? const [];

    return InventoryPorcelainCard(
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
                topConsumedRaw.isNotEmpty ? 'Top Consumed (Last 7 Days)' : 'Top Valued Materials',
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
              ),
              InkWell(
                onTap: () => setState(() => _selectedTabIndex = 2),
                child: const Text(
                  'View All',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (topConsumedRaw.isNotEmpty)
            ...topConsumedRaw.take(4).map((raw) {
              final name = raw['materialName']?.toString() ?? 'Ingredient';
              final qty = (raw['totalConsumedBaseUnits'] as num?)?.toDouble() ?? 0.0;
              final cost = (raw['totalCost'] as num?)?.toDouble() ?? 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.kitchen_rounded, size: 17, color: InventoryUiPalette.primaryBlue),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, softWrap: true, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                          Text('Consumed: ${formatInventoryNumber(qty)} base units', style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted)),
                        ],
                      ),
                    ),
                    Text(
                      formatInventoryCurrency(cost, symbol: _currency),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue),
                    ),
                  ],
                ),
              );
            })
          else if (_rawMaterials.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'No raw materials recorded yet. Add ingredients to start tracking.',
                style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
              ),
            )
          else
            ...(_rawMaterials.toList()..sort((a, b) => b.valuation.compareTo(a.valuation)))
                .take(4)
                .map((m) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          InventoryRawMaterialAvatar(material: m, size: 38, borderRadius: 10),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.name, softWrap: true, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                                Text('Stock: ${m.formattedStock}', softWrap: true, style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted)),
                              ],
                            ),
                          ),
                          Text(
                            formatInventoryCurrency(m.valuation, symbol: _currency),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue),
                          ),
                        ],
                      ),
                    )),
        ],
      ),
    );
  }

  Widget _buildRecentTransactionsCard() {
    return InventoryPorcelainCard(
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
              const Text(
                'Recent Stock Activity',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
              ),
              InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StockMovementLedgerScreen(
                      inventoryService: _inventoryService,
                      initialMovements: _movementsLedger,
                      currencySymbol: _currency,
                    ),
                  ),
                ),
                child: const Text(
                  'Open Ledger',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: InventoryUiPalette.primaryBlue),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_movementsLedger.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'No recent stock movements recorded yet.',
                style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
              ),
            )
          else
            ..._movementsLedger.take(4).map((mov) {
              final isAdd = mov.isAddition;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isAdd ? InventoryUiPalette.emeraldBg : InventoryUiPalette.roseBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isAdd ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                        size: 16,
                        color: isAdd ? InventoryUiPalette.emerald : InventoryUiPalette.rose,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(mov.materialName, softWrap: true, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark)),
                          Text(
                            '${mov.typeLabel} • ${DateFormat('dd MMM, HH:mm').format(mov.timestamp)}',
                            softWrap: true,
                            style: const TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${isAdd ? '+' : ''}${formatInventoryNumber(mov.quantityDeltaBaseUnits)} ${mov.baseUnit}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isAdd ? InventoryUiPalette.emerald : InventoryUiPalette.rose,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: INVENTORY HUB (Mockup Screen 2: 2x3 Feature Grid)
  // ===========================================================================

  Widget _buildInventoryHubTab() {
    final modules = [
      (
        title: 'Raw Materials',
        subtitle: 'Add & manage ingredients (${_rawMaterials.length})',
        icon: Icons.inventory_2_rounded,
        color: InventoryUiPalette.amber,
        onTap: () => setState(() => _selectedTabIndex = 2),
      ),
      (
        title: 'Recipes',
        subtitle: 'Create recipes (BOM) & costing (${_recipes.length})',
        icon: Icons.menu_book_rounded,
        color: InventoryUiPalette.primaryBlue,
        onTap: () => setState(() => _selectedTabIndex = 3),
      ),
      (
        title: 'Stock Operations',
        subtitle: 'Purchase, Adjust, Issue, Opening Stock',
        icon: Icons.swap_horiz_rounded,
        color: InventoryUiPalette.emerald,
        onTap: () => setState(() => _selectedTabIndex = 4),
      ),
      (
        title: 'Reports',
        subtitle: 'Stock, Consumption, Costing & Ledger',
        icon: Icons.analytics_rounded,
        color: InventoryUiPalette.skyBlue,
        onTap: () => setState(() => _selectedTabIndex = 5),
      ),
      (
        title: 'Suppliers',
        subtitle: 'Manage vendors (${_knownSuppliers.length})',
        icon: Icons.local_shipping_rounded,
        color: InventoryUiPalette.purple,
        onTap: _openSuppliers,
      ),
      (
        title: 'Settings',
        subtitle: 'Units, Categories, Alerts & Modes',
        icon: Icons.settings_rounded,
        color: InventoryUiPalette.navyBrand,
        onTap: _openSettings,
      ),
    ];

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InventoryPorcelainCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Inventory Hub',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: InventoryUiPalette.textDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Manage your stock, recipes, purchases, suppliers, and costing analytics from one workspace.',
                        softWrap: true,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: InventoryUiPalette.textMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.22)),
                  ),
                  child: const Icon(Icons.assignment_turned_in_rounded, size: 32, color: InventoryUiPalette.primaryBlue),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 720 ? 3 : 2;
              final cardW = (w - ((cols - 1) * 12)) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: modules.map((mod) {
                  return SizedBox(
                    width: cardW,
                    child: InventoryPorcelainCard(
                      onTap: mod.onTap,
                      padding: const EdgeInsets.all(16),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: mod.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: mod.color.withValues(alpha: 0.25)),
                            ),
                            child: Icon(mod.icon, size: 24, color: mod.color),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            mod.title,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: InventoryUiPalette.textDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            mod.subtitle,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: InventoryUiPalette.textMuted,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 14),
          InventoryProcessFlowCard(
            onStepTap: (step) {
              if (step == 0) setState(() => _selectedTabIndex = 2);
              if (step == 1) setState(() => _selectedTabIndex = 3);
              if (step == 2) _openPurchaseGrn();
              if (step == 3) _openStockIssue();
              if (step == 4) setState(() => _selectedTabIndex = 5);
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: RAW MATERIALS (Mockup Screen 3 & 4)
  // ===========================================================================

  Widget _buildRawMaterialsTab() {
    final allCount = _rawMaterials.length;
    final inStockCount = _rawMaterials.where((m) => m.isInStock).length;
    final lowStockCount = _rawMaterials.where((m) => m.isLowStock).length;
    final outOfStockCount = _rawMaterials.where((m) => m.isOutOfStock).length;

    final filtered = _rawMaterials.where((m) {
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        if (!m.name.toLowerCase().contains(q) &&
            !m.sku.toLowerCase().contains(q) &&
            !m.category.toLowerCase().contains(q) &&
            !m.preferredSupplier.toLowerCase().contains(q)) {
          return false;
        }
      }
      if (_selectedCategory != 'All' && m.category != _selectedCategory) return false;
      if (_selectedMode != 'All' && m.inventoryMode.toLowerCase() != _selectedMode.toLowerCase()) {
        return false;
      }
      if (_selectedStockStatus == 'In Stock' && !m.isInStock) return false;
      if (_selectedStockStatus == 'Low Stock' && !m.isLowStock) return false;
      if (_selectedStockStatus == 'Out of Stock' && !m.isOutOfStock) return false;
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: InventoryPorcelainCard(
            padding: const EdgeInsets.all(12),
            softShadow: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search + Filter Toggle + Add Material CTA
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                        decoration: inventoryInputDecoration(
                          hint: 'Search raw material, SKU, supplier...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InventoryActionButton(
                      label: _showMaterialFilters ? 'Hide Filters' : 'Filters',
                      icon: Icons.filter_list_rounded,
                      isSecondary: !_showMaterialFilters && _selectedCategory == 'All' && _selectedMode == 'All',
                      backgroundColor: InventoryUiPalette.navyBrand,
                      fontSize: 12.5,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                      onPressed: () => setState(() => _showMaterialFilters = !_showMaterialFilters),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Status Filter Chips + Add Material CTA (ALL visible with Wrap)
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InventoryFilterChip(
                      label: 'All ($allCount)',
                      isSelected: _selectedStockStatus == 'All',
                      onTap: () => setState(() => _selectedStockStatus = 'All'),
                    ),
                    InventoryFilterChip(
                      label: 'In Stock ($inStockCount)',
                      dotColor: InventoryUiPalette.emerald,
                      isSelected: _selectedStockStatus == 'In Stock',
                      activeColor: InventoryUiPalette.emerald,
                      onTap: () => setState(() => _selectedStockStatus = 'In Stock'),
                    ),
                    InventoryFilterChip(
                      label: 'Low Stock ($lowStockCount)',
                      dotColor: InventoryUiPalette.amber,
                      isSelected: _selectedStockStatus == 'Low Stock',
                      activeColor: InventoryUiPalette.amber,
                      onTap: () => setState(() => _selectedStockStatus = 'Low Stock'),
                    ),
                    InventoryFilterChip(
                      label: 'Out of Stock ($outOfStockCount)',
                      dotColor: InventoryUiPalette.rose,
                      isSelected: _selectedStockStatus == 'Out of Stock',
                      activeColor: InventoryUiPalette.rose,
                      onTap: () => setState(() => _selectedStockStatus = 'Out of Stock'),
                    ),
                    InventoryActionButton(
                      label: 'Add Material',
                      icon: Icons.add_rounded,
                      backgroundColor: InventoryUiPalette.brightBlue,
                      fontSize: 12.5,
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8.5),
                      onPressed: () => _openAddOrEditMaterial(),
                    ),
                  ],
                ),

                // Expandable Category & Mode Filters (all wrapped so options never hide off-screen)
                if (_showMaterialFilters || _selectedCategory != 'All' || _selectedMode != 'All') ...[
                  const Divider(height: 18),
                  const Text(
                    'Category',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: InventoryUiPalette.textMuted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _dynamicCategories.map((cat) {
                      return InventoryFilterChip(
                        label: cat,
                        isSelected: _selectedCategory == cat,
                        activeColor: InventoryUiPalette.navyBrand,
                        onTap: () => setState(() => _selectedCategory = cat),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Tracking Mode',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: InventoryUiPalette.textMuted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['All', 'Automatic', 'Manual'].map((mode) {
                      return InventoryFilterChip(
                        label: mode == 'All' ? 'All Modes' : (mode == 'Automatic' ? 'Mode A: Auto Deduct' : 'Mode B: Manual'),
                        isSelected: _selectedMode == mode,
                        activeColor: InventoryUiPalette.primaryBlue,
                        onTap: () => setState(() => _selectedMode = mode),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),

        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: InventoryPorcelainCard(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 42, color: InventoryUiPalette.primaryBlue),
                          const SizedBox(height: 10),
                          const Text(
                            'No Raw Materials Found',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Add your kitchen ingredients or clear active filters to view materials.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (_selectedCategory != 'All' ||
                                  _selectedStockStatus != 'All' ||
                                  _selectedMode != 'All' ||
                                  _searchQuery.isNotEmpty)
                                InventoryActionButton(
                                  label: 'Reset Filters',
                                  isSecondary: true,
                                  onPressed: () => setState(() {
                                    _selectedCategory = 'All';
                                    _selectedStockStatus = 'All';
                                    _selectedMode = 'All';
                                    _searchQuery = '';
                                  }),
                                ),
                              InventoryActionButton(
                                label: 'Add Raw Material',
                                icon: Icons.add_rounded,
                                onPressed: () => _openAddOrEditMaterial(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) => _buildMaterialCard(filtered[idx]),
                ),
        ),
      ],
    );
  }

  Widget _buildMaterialCard(RawMaterialModel m) {
    final stockColor = m.isOutOfStock
        ? InventoryUiPalette.rose
        : (m.isLowStock ? InventoryUiPalette.amber : InventoryUiPalette.emerald);
    final borderColor = m.isOutOfStock
        ? InventoryUiPalette.roseBorder
        : (m.isLowStock ? InventoryUiPalette.amberBorder : Colors.white);

    return InventoryPorcelainCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      borderColor: borderColor,
      borderWidth: (m.isOutOfStock || m.isLowStock) ? 1.4 : 1.15,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Avatar + Title + Status Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InventoryRawMaterialAvatar(material: m, size: 48, borderRadius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: InventoryUiPalette.textDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: InventoryUiPalette.sunkenSurface,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            m.sku,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: InventoryUiPalette.navyBrand),
                          ),
                        ),
                        Text(
                          m.category,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: m.inventoryMode == 'automatic'
                                ? InventoryUiPalette.primaryBlue.withValues(alpha: 0.1)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            m.inventoryMode == 'automatic' ? 'Auto-Deduct' : 'Manual',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: m.inventoryMode == 'automatic'
                                  ? InventoryUiPalette.primaryBlue
                                  : InventoryUiPalette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InventoryStatusBadge.forMaterial(m),
            ],
          ),
          const SizedBox(height: 12),

          // Wrapped Metrics Row (Never overflows, every stat readable)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: InventoryUiPalette.pillBorder),
            ),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _metricCol('Current Stock', m.formattedStock, stockColor),
                _metricCol('Alert Level', m.formattedMinStock, InventoryUiPalette.textDark),
                _metricCol('Avg Cost', '${formatInventoryCurrency(m.averageUnitCost, symbol: _currency)} / ${m.purchaseUnit}', InventoryUiPalette.textDark),
                _metricCol('Valuation', formatInventoryCurrency(m.valuation, symbol: _currency), InventoryUiPalette.primaryBlue),
                if (m.preferredSupplier.isNotEmpty)
                  _metricCol('Supplier', m.preferredSupplier, InventoryUiPalette.textBody),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // All Action Options Explicitly Visible (Wrapped)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              InventoryActionButton(
                label: 'Restock',
                icon: Icons.add_shopping_cart_rounded,
                backgroundColor: InventoryUiPalette.emerald,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                onPressed: () => _openPurchaseGrn(m),
              ),
              InventoryActionButton(
                label: 'Adjust',
                icon: Icons.tune_rounded,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                onPressed: () => _openStockAudit(m),
              ),
              InventoryActionButton(
                label: 'Ledger',
                icon: Icons.history_rounded,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StockMovementLedgerScreen(
                      inventoryService: _inventoryService,
                      singleMaterial: m,
                      currencySymbol: _currency,
                    ),
                  ),
                ),
              ),
              InventoryActionButton(
                label: 'Edit',
                icon: Icons.edit_outlined,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                onPressed: () => _openAddOrEditMaterial(m),
              ),
              InventoryActionButton(
                label: 'Archive',
                icon: Icons.delete_outline_rounded,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                onPressed: () => _confirmArchiveMaterial(m),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricCol(String label, String value, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: InventoryUiPalette.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          softWrap: true,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: RECIPES (Mockup Screen 5 & 6)
  // ===========================================================================

  Widget _buildRecipesTab() {
    final categoryCounts = <String, int>{};
    for (final r in _recipes) {
      final menuItem = _menuItemForRecipe(r);
      final cat = (menuItem?.category.trim().isNotEmpty == true) ? menuItem!.category.trim() : 'General';
      categoryCounts[cat] = (categoryCounts[cat] ?? 0) + 1;
    }

    final categories = ['All', ...categoryCounts.keys.toList()..sort()];
    if (!categories.contains(_selectedRecipeCategory)) {
      _selectedRecipeCategory = 'All';
    }

    final filtered = _recipes.where((r) {
      final menuItem = _menuItemForRecipe(r);
      final cat = (menuItem?.category.trim().isNotEmpty == true) ? menuItem!.category.trim() : 'General';
      if (_selectedRecipeCategory != 'All' && cat != _selectedRecipeCategory) return false;
      if (_recipeSearchQuery.trim().isNotEmpty) {
        final q = _recipeSearchQuery.trim().toLowerCase();
        final matchIng = r.ingredients.any((i) => i.materialName.toLowerCase().contains(q));
        if (!r.productName.toLowerCase().contains(q) &&
            !r.recipeName.toLowerCase().contains(q) &&
            !matchIng) {
          return false;
        }
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: InventoryPorcelainCard(
            padding: const EdgeInsets.all(12),
            softShadow: true,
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
                      'Recipes (Bill of Materials)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                    ),
                    InventoryActionButton(
                      label: 'Create Recipe',
                      icon: Icons.add_rounded,
                      backgroundColor: InventoryUiPalette.brightBlue,
                      fontSize: 12.5,
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                      onPressed: () => _openCreateOrEditRecipe(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => setState(() => _recipeSearchQuery = v),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                  decoration: inventoryInputDecoration(
                    hint: 'Search recipe, dish name, or ingredient...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18, color: InventoryUiPalette.textMuted),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: categories.map((cat) {
                    final count = cat == 'All' ? _recipes.length : (categoryCounts[cat] ?? 0);
                    return InventoryFilterChip(
                      label: '$cat ($count)',
                      isSelected: _selectedRecipeCategory == cat,
                      onTap: () => setState(() => _selectedRecipeCategory = cat),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: InventoryPorcelainCard(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.menu_book_outlined, size: 42, color: InventoryUiPalette.primaryBlue),
                          const SizedBox(height: 10),
                          const Text(
                            'No Recipes Configured Yet',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InventoryUiPalette.textDark),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Link your POS menu items to raw materials for automatic stock deduction and live food costing.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                          ),
                          const SizedBox(height: 14),
                          InventoryActionButton(
                            label: 'Create First Recipe',
                            icon: Icons.add_rounded,
                            onPressed: () => _openCreateOrEditRecipe(),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) => _buildRecipeCard(filtered[idx]),
                ),
        ),
      ],
    );
  }

  Widget _buildRecipeCard(RecipeModel recipe) {
    final menuItem = _menuItemForRecipe(recipe);
    final pct = recipe.foodCostPercentage;
    final isOpt = pct <= 30.0;
    final isMod = pct > 30.0 && pct <= 40.0;
    final color = isOpt
        ? InventoryUiPalette.emerald
        : (isMod ? InventoryUiPalette.amber : InventoryUiPalette.rose);
    final bg = isOpt
        ? InventoryUiPalette.emeraldBg
        : (isMod ? InventoryUiPalette.amberBg : InventoryUiPalette.roseBg);
    final border = isOpt
        ? InventoryUiPalette.emeraldBorder
        : (isMod ? InventoryUiPalette.amberBorder : InventoryUiPalette.roseBorder);

    return InventoryPorcelainCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InventoryMenuProductAvatar(
                menuItem: menuItem,
                fallbackName: recipe.productName,
                size: 52,
                borderRadius: 12,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.productName,
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: InventoryUiPalette.textDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${recipe.recipeName.isNotEmpty ? recipe.recipeName : 'Standard Recipe'} • ${recipe.servingSize.toStringAsFixed(recipe.servingSize % 1 == 0 ? 0 : 1)} Portion',
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: InventoryUiPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InventoryStatusBadge(
                label: '${pct.toStringAsFixed(1)}% Cost',
                color: color,
                backgroundColor: bg,
                borderColor: border,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: InventoryUiPalette.pillBorder),
            ),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _metricCol('Cost', formatInventoryCurrency(recipe.totalFoodCost, symbol: _currency), InventoryUiPalette.textDark),
                _metricCol('Selling Price', formatInventoryCurrency(recipe.sellingPrice, symbol: _currency), InventoryUiPalette.primaryBlue),
                _metricCol(
                  'Gross Margin',
                  '${formatInventoryCurrency(recipe.grossMargin, symbol: _currency)} (${recipe.marginPercentage.toStringAsFixed(0)}%)',
                  InventoryUiPalette.emerald,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Ingredients:',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: InventoryUiPalette.textMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: recipe.ingredients.map((ing) {
              final q = ing.quantity % 1 == 0 ? ing.quantity.toStringAsFixed(0) : ing.quantity.toString();
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: InventoryUiPalette.pillBorder),
                ),
                child: Text(
                  '${ing.materialName}: $q ${ing.unit}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: InventoryUiPalette.textBody),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InventoryActionButton(
                label: 'Edit Recipe',
                icon: Icons.edit_outlined,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                onPressed: () => _openCreateOrEditRecipe(recipe),
              ),
              InventoryActionButton(
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                isSecondary: true,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                onPressed: () => _confirmDeleteRecipe(recipe),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 4: STOCK OPERATIONS (Mockup Screen 7 — ALL options clearly visible!)
  // ===========================================================================

  Widget _buildOperationsTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InventoryPorcelainCard(
            padding: const EdgeInsets.all(14),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stock Operations',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: InventoryUiPalette.textDark),
                ),
                SizedBox(height: 3),
                Text(
                  'Select any stock action below. All movements are logged automatically in the audit ledger.',
                  softWrap: true,
                  style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          InventoryOptionRowCard(
            title: 'Purchase (GRN)',
            subtitle: 'Add new multi-item stock invoice from supplier and update weighted average cost',
            icon: Icons.add_shopping_cart_rounded,
            iconColor: InventoryUiPalette.amber,
            tagLabel: 'Stock In',
            onTap: () => _openPurchaseGrn(),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Stock Issue & Transfer',
            subtitle: 'Deduct stock for kitchen prep, bar/station transfer, or staff meals',
            icon: Icons.outbox_rounded,
            iconColor: InventoryUiPalette.emerald,
            tagLabel: 'Issue',
            onTap: () => _openStockIssue(initialReason: 'Kitchen Issue'),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Wastage & Spoilage',
            subtitle: 'Record expired, spilled, or damaged inventory with loss tracking',
            icon: Icons.delete_sweep_rounded,
            iconColor: InventoryUiPalette.rose,
            tagLabel: 'Loss Log',
            onTap: () => _openStockIssue(initialReason: 'Spoilage / Expiry'),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Stock Adjustment (Physical Audit)',
            subtitle: 'Compare physical shelf count against system stock and reconcile variance',
            icon: Icons.tune_rounded,
            iconColor: InventoryUiPalette.primaryBlue,
            tagLabel: 'Audit',
            onTap: () => _openStockAudit(),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Opening Stock Setup',
            subtitle: 'Bulk-initialize opening stock quantities and costs across raw materials',
            icon: Icons.inventory_rounded,
            iconColor: InventoryUiPalette.purple,
            tagLabel: 'Bulk Setup',
            onTap: _openOpeningStockSetup,
          ),
          const SizedBox(height: 14),
          _buildRecentTransactionsCard(),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 5: REPORTS HUB (Mockup Screen 9 — ALL reports clearly visible!)
  // ===========================================================================

  Widget _buildReportsTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InventoryPorcelainCard(
            padding: const EdgeInsets.all(14),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reports & Analytics',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: InventoryUiPalette.textDark),
                ),
                SizedBox(height: 3),
                Text(
                  'Inspect real-time stock valuations, consumption, purchases, recipe margins, and audit logs.',
                  softWrap: true,
                  style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          InventoryOptionRowCard(
            title: 'Stock Summary',
            subtitle: 'Current stock on hand, valuation ($_currency) & item status breakdown',
            icon: Icons.assessment_rounded,
            iconColor: InventoryUiPalette.primaryBlue,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StockSummaryReportScreen(
                  rawMaterials: _rawMaterials,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Consumption Report',
            subtitle: 'Usage of raw materials across POS sales, kitchen issues & wastage',
            icon: Icons.bar_chart_rounded,
            iconColor: InventoryUiPalette.skyBlue,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ConsumptionReportScreen(
                  inventoryService: _inventoryService,
                  rawMaterials: _rawMaterials,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Purchase Report',
            subtitle: 'All stock receipts (GRN), supplier invoices & purchase spend',
            icon: Icons.receipt_long_rounded,
            iconColor: InventoryUiPalette.rose,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PurchaseReportScreen(
                  inventoryService: _inventoryService,
                  fallbackMovements: _movementsLedger,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Recipe Costing',
            subtitle: 'Food cost % per menu item, gross profit margin & high-cost alerts',
            icon: Icons.restaurant_rounded,
            iconColor: InventoryUiPalette.purple,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RecipeCostingReportScreen(
                  recipes: _recipes,
                  menuItems: _db.menuItems,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Low Stock Report',
            subtitle: 'Items below alert level or out of stock with quick restock option',
            icon: Icons.warning_amber_rounded,
            iconColor: InventoryUiPalette.amber,
            tagLabel: '${_rawMaterials.where((m) => m.isLowStock || m.isOutOfStock).length} alerts',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LowStockReportScreen(
                  rawMaterials: _rawMaterials,
                  inventoryService: _inventoryService,
                  onStockUpdated: _loadData,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          InventoryOptionRowCard(
            title: 'Stock Movement Ledger',
            subtitle: 'Complete immutable audit trail of receipts, sales, issues, & audits',
            icon: Icons.swap_horiz_rounded,
            iconColor: InventoryUiPalette.emerald,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StockMovementLedgerScreen(
                  inventoryService: _inventoryService,
                  initialMovements: _movementsLedger,
                  currencySymbol: _currency,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
