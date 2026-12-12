import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/widgets/neumorphic_top_header.dart';
import 'package:apna_pos/features/inventory/inventory_screen.dart';
import 'package:apna_pos/features/inventory/models/inventory_movement_model.dart';
import 'package:apna_pos/features/inventory/models/inventory_receipt_model.dart';
import 'package:apna_pos/features/inventory/models/raw_material_model.dart';
import 'package:apna_pos/features/inventory/models/recipe_model.dart';
import 'package:apna_pos/features/inventory/screens/add_raw_material_screen.dart';
import 'package:apna_pos/features/inventory/screens/create_recipe_screen.dart';
import 'package:apna_pos/features/inventory/screens/inventory_report_views.dart';
import 'package:apna_pos/features/inventory/screens/inventory_suppliers_settings_screens.dart';
import 'package:apna_pos/features/inventory/screens/stock_operation_forms.dart';
import 'package:apna_pos/features/inventory/services/restaurant_inventory_service.dart';

class _FakeInventoryService extends RestaurantInventoryService {
  final List<RawMaterialModel> materials;
  final List<RecipeModel> recipes;
  final List<InventoryMovementModel> movements;
  final Map<String, dynamic> summary;

  _FakeInventoryService({
    required this.materials,
    required this.recipes,
    required this.movements,
    required this.summary,
  });

  @override
  Future<Map<String, dynamic>?> fetchDashboardSummary() async => summary;

  @override
  Future<List<RawMaterialModel>> fetchRawMaterials({
    String? category,
    String? search,
    bool? lowStock,
    String? mode,
  }) async =>
      materials;

  @override
  Future<List<RecipeModel>> fetchRecipes({String? search, String? productId}) async => recipes;

  @override
  Future<List<InventoryMovementModel>> fetchMovementsLedger({
    String? materialId,
    String? movementType,
    String? startDate,
    String? endDate,
    int page = 1,
    int limit = 100,
  }) async =>
      movements;

  @override
  Future<List<StockReceiptModel>> fetchStockReceipts({
    String? supplierName,
    String? startDate,
    String? endDate,
    int limit = 100,
  }) async =>
      const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late List<RawMaterialModel> sampleMaterials;
  late List<RecipeModel> sampleRecipes;
  late List<InventoryMovementModel> sampleMovements;
  late _FakeInventoryService fakeService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = DatabaseService();
    await db.init();
    db.menuItems.clear();
    db.categories.clear();

    db.currentUser = UserModel(
      id: 'owner_01',
      name: 'Kundan Lal',
      email: 'motimahal@gmail.com',
      phone: '9999999999',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_01',
    );

    db.restaurant = RestaurantModel(
      id: 'rest_01',
      name: 'Moti Mahal',
      tagline: 'Fresh Kitchen',
      phone: '9999999999',
      address: 'Main Market',
      cuisineType: 'Indian',
      currencySymbol: '₹',
      taxRate: 5.0,
      billingType: 'GST',
    );

    db.categories.addAll(['Food', 'Beverage']);
    db.menuItems.addAll([
      MenuItemModel(
        id: 'prod_pizza',
        productId: 'prod_pizza',
        name: 'Margherita Pizza',
        description: 'Classic cheese pizza',
        price: 249,
        category: 'Food',
      ),
      MenuItemModel(
        id: 'prod_coffee',
        productId: 'prod_coffee',
        name: 'Cold Coffee',
        description: 'Chilled coffee',
        price: 119,
        category: 'Beverage',
      ),
    ]);

    sampleMaterials = [
      RawMaterialModel(
        id: 'mat_paneer',
        sku: 'RM-0001',
        name: 'Fresh Paneer',
        category: 'Dairy',
        baseUnit: 'g',
        purchaseUnit: 'kg',
        conversionFactor: 1000,
        minimumStock: 10000,
        currentStock: 52000,
        averageUnitCost: 480,
        costPerBaseUnit: 0.48,
        preferredSupplier: 'Dairy Pure Farm',
        inventoryMode: 'automatic',
      ),
      RawMaterialModel(
        id: 'mat_tomato',
        sku: 'RM-0002',
        name: 'Tomato',
        category: 'Vegetables',
        baseUnit: 'g',
        purchaseUnit: 'kg',
        conversionFactor: 1000,
        minimumStock: 10000,
        currentStock: 8500,
        averageUnitCost: 30,
        costPerBaseUnit: 0.03,
        preferredSupplier: 'Fresh Mart Suppliers',
        inventoryMode: 'automatic',
      ),
      RawMaterialModel(
        id: 'mat_cheese',
        sku: 'RM-0003',
        name: 'Mozzarella Cheese',
        category: 'Dairy',
        baseUnit: 'g',
        purchaseUnit: 'kg',
        conversionFactor: 1000,
        minimumStock: 5000,
        currentStock: 0,
        averageUnitCost: 380,
        costPerBaseUnit: 0.38,
        preferredSupplier: 'Fresh Mart Suppliers',
        inventoryMode: 'manual',
      ),
    ];

    sampleRecipes = [
      RecipeModel(
        id: 'rec_pizza',
        productId: 'prod_pizza',
        productName: 'Margherita Pizza',
        recipeName: 'Standard 10-inch Pizza',
        servingSize: 1,
        sellingPrice: 249,
        totalFoodCost: 86.5,
        foodCostPercentage: 34.7,
        ingredients: [
          RecipeIngredientModel(
            materialId: 'mat_cheese',
            materialName: 'Mozzarella Cheese',
            quantity: 120,
            unit: 'g',
            quantityBaseUnits: 120,
            effectiveQuantityBaseUnits: 120,
            unitCost: 0.38,
            totalCost: 45.6,
          ),
          RecipeIngredientModel(
            materialId: 'mat_tomato',
            materialName: 'Tomato',
            quantity: 80,
            unit: 'g',
            quantityBaseUnits: 80,
            effectiveQuantityBaseUnits: 80,
            unitCost: 0.03,
            totalCost: 2.4,
          ),
        ],
      ),
    ];

    final now = DateTime.now();
    sampleMovements = [
      InventoryMovementModel(
        id: 'mov_1',
        materialId: 'mat_paneer',
        materialName: 'Fresh Paneer',
        movementType: 'purchase_receipt',
        quantityDeltaBaseUnits: 10000,
        balanceBeforeBaseUnits: 42000,
        balanceAfterBaseUnits: 52000,
        unitCost: 0.48,
        totalCost: 4800,
        reason: 'Purchase from Dairy Pure Farm',
        createdAt: now.subtract(const Duration(hours: 2)),
        baseUnit: 'g',
      ),
      InventoryMovementModel(
        id: 'mov_2',
        materialId: 'mat_tomato',
        materialName: 'Tomato',
        movementType: 'sale_consumption',
        quantityDeltaBaseUnits: -1500,
        balanceBeforeBaseUnits: 10000,
        balanceAfterBaseUnits: 8500,
        unitCost: 0.03,
        totalCost: 45,
        reason: 'POS Sale #101',
        createdAt: now.subtract(const Duration(hours: 1)),
        baseUnit: 'g',
      ),
    ];

    fakeService = _FakeInventoryService(
      materials: sampleMaterials,
      recipes: sampleRecipes,
      movements: sampleMovements,
      summary: {
        'totalInventoryValue': 25215.0,
        'totalRawMaterials': 3,
        'lowStockCount': 1,
        'outOfStockCount': 1,
        'todayStockInValue': 4800.0,
        'todayStockOutValue': 45.0,
        'monthStockInValue': 4800.0,
      },
    );
  });

  Widget buildHarness(Widget child) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: child,
    );
  }

  testWidgets('InventoryScreen renders all tabs & texts clearly on mobile 360x780 without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildHarness(
        InventoryScreen(
          inventoryService: fakeService,
          initialMaterials: sampleMaterials,
          initialRecipes: sampleRecipes,
          initialMovements: sampleMovements,
          initialSummary: fakeService.summary,
          skipInitialSync: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Overview KPIs, Stock Health, Consumption Trend & Wrapped Navigation Tabs visible
    expect(find.text('Inventory Overview'), findsOneWidget);
    expect(find.text('Stock Value'), findsOneWidget);
    expect(find.text('Consumption'), findsOneWidget);
    expect(find.text('Purchase (MTD)'), findsOneWidget);
    expect(find.text('Low Stock Items'), findsOneWidget);
    expect(find.text('Stock Health'), findsOneWidget);
    expect(find.text('Consumption Trend'), findsOneWidget);

    // Every wrapped navigation tab option is visible
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Inventory Hub'), findsOneWidget);
    expect(find.text('Raw Materials'), findsOneWidget);
    expect(find.text('Recipes'), findsOneWidget);
    expect(find.text('Operations'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Inventory Hub tab -> verify all 6 modules are visible
    await tester.tap(find.text('Inventory Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Suppliers'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Stock Operations'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Raw Materials tab -> verify status counts and explicit action buttons
    await tester.tap(find.text('Raw Materials').first);
    await tester.pumpAndSettle();
    expect(find.text('All (3)'), findsOneWidget);
    expect(find.text('In Stock (1)'), findsOneWidget);
    expect(find.text('Low Stock (1)'), findsOneWidget);
    expect(find.text('Out of Stock (1)'), findsOneWidget);
    expect(find.text('Fresh Paneer'), findsWidgets);
    expect(find.text('Restock'), findsWidgets);
    expect(find.text('Edit'), findsWidgets);
    expect(find.text('Archive'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Switch to Recipes tab -> verify recipe card, Edit Recipe & Delete buttons visible
    await tester.tap(find.text('Recipes').first);
    await tester.pumpAndSettle();
    expect(find.text('Margherita Pizza'), findsOneWidget);
    expect(find.text('Edit Recipe'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Operations tab -> verify all 5 operations are visible
    await tester.tap(find.text('Operations'));
    await tester.pumpAndSettle();
    expect(find.text('Purchase (GRN)'), findsOneWidget);
    expect(find.text('Stock Issue & Transfer'), findsOneWidget);
    expect(find.text('Wastage & Spoilage'), findsOneWidget);
    expect(find.text('Stock Adjustment (Physical Audit)'), findsOneWidget);
    expect(find.text('Opening Stock Setup'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Reports tab -> verify all 6 reports are visible
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Stock Summary'), findsOneWidget);
    expect(find.text('Consumption Report'), findsOneWidget);
    expect(find.text('Purchase Report'), findsOneWidget);
    expect(find.text('Recipe Costing'), findsOneWidget);
    expect(find.text('Low Stock Report'), findsOneWidget);
    expect(find.text('Stock Movement Ledger'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop 1280x900 renders cleanly & standalone route shows NeumorphicSubScreenHeader', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => InventoryScreen(
                        inventoryService: fakeService,
                        initialMaterials: sampleMaterials,
                        initialRecipes: sampleRecipes,
                        initialMovements: sampleMovements,
                        initialSummary: fakeService.summary,
                        skipInitialSync: true,
                      ),
                    ),
                  );
                },
                child: const Text('Open Inventory'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Inventory'));
    await tester.pumpAndSettle();

    expect(find.byType(NeumorphicSubScreenHeader), findsOneWidget);
    expect(find.text('Inventory Overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sub-screens (Add Material, Create Recipe, Add Purchase GRN, Stock Summary, Suppliers, Settings) wrap cleanly on 360x780', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1. Add Raw Material Screen
    await tester.pumpWidget(
      buildHarness(
        AddRawMaterialScreen(
          availableCategories: const ['Dairy', 'Vegetables'],
          knownSuppliers: const ['Dairy Pure Farm'],
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add Raw Material'), findsOneWidget);
    expect(find.text('Save Material'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Create Recipe Screen
    await tester.pumpWidget(
      buildHarness(
        CreateRecipeScreen(
          rawMaterials: sampleMaterials,
          menuItems: db.menuItems,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create Recipe'), findsOneWidget);
    expect(find.text('Save Recipe'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 3. Add Purchase GRN Screen
    await tester.pumpWidget(
      buildHarness(
        AddPurchaseGrnScreen(
          rawMaterials: sampleMaterials,
          knownSuppliers: const ['Fresh Mart Suppliers'],
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add Purchase (GRN)'), findsOneWidget);
    expect(find.text('Add Item'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 4. Stock Summary Report Screen
    await tester.pumpWidget(
      buildHarness(StockSummaryReportScreen(rawMaterials: sampleMaterials)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stock Summary'), findsOneWidget);
    expect(find.text('Total Items'), findsOneWidget);
    expect(find.text('Total Stock Value'), findsOneWidget);
    expect(find.text('Export Excel (CSV)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 5. Suppliers & Settings Screens
    await tester.pumpWidget(
      buildHarness(
        InventorySuppliersScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Suppliers'), findsOneWidget);
    expect(find.text('Dairy Pure Farm'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        InventorySettingsScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Inventory Settings'), findsOneWidget);
    expect(find.text('Standard Units & Conversions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Remaining operations, audit, opening stock & all report screens wrap cleanly on 360x780', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildHarness(
        StockIssueWastageScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stock Issue & Wastage'), findsOneWidget);
    expect(find.text('Confirm Stock Deduction'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        StockAdjustmentAuditScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stock Adjustment & Audit'), findsOneWidget);
    expect(find.text('Net Audit Variance Value'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        OpeningStockSetupScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Opening Stock Setup'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        ConsumptionReportScreen(
          inventoryService: fakeService,
          rawMaterials: sampleMaterials,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Consumption Report'), findsOneWidget);
    expect(find.text('POS Sale Usage'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        PurchaseReportScreen(
          inventoryService: fakeService,
          fallbackMovements: sampleMovements,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Purchase Report'), findsOneWidget);
    expect(find.text('Total Purchase Spend'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        RecipeCostingReportScreen(
          recipes: sampleRecipes,
          menuItems: db.menuItems,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Recipe Costing & Margins'), findsOneWidget);
    expect(find.text('Avg Food Cost %'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        LowStockReportScreen(
          rawMaterials: sampleMaterials,
          inventoryService: fakeService,
          onStockUpdated: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Low Stock Report'), findsOneWidget);
    expect(find.text('Restock (GRN)'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildHarness(
        StockMovementLedgerScreen(
          inventoryService: fakeService,
          initialMovements: sampleMovements,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stock Movement Ledger'), findsOneWidget);
    expect(find.text('Fresh Paneer'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Edit existing recipe prefill check
    await tester.pumpWidget(
      buildHarness(
        CreateRecipeScreen(
          editingRecipe: sampleRecipes.first,
          rawMaterials: sampleMaterials,
          menuItems: db.menuItems,
          inventoryService: fakeService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit Recipe'), findsOneWidget);
    expect(find.text('Update Recipe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
