import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/menu/add_product_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    db.stopAutoSync();
    SocketService().disconnect();
    NetworkService().dispose();
    db.categories = ['Pizza', 'Burgers', 'Beverages'];
    db.menuItems = [];
  });

  testWidgets(
    'AddProductScreen renders Light-Porcelain UI cleanly on mobile viewport without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AddProductScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Add Product'), findsOneWidget);
      expect(find.text('Basic Information'), findsOneWidget);
      expect(find.text('Food Type'), findsOneWidget);
      expect(find.text('Pricing & Discount'), findsOneWidget);
      expect(find.text('Images (0)'), findsOneWidget);
      expect(find.text('Product Video'), findsOneWidget);
      expect(find.text('Variants'), findsOneWidget);
      expect(find.text('GST Tax'), findsOneWidget);
      expect(find.text('Inventory Stock'), findsOneWidget);
      expect(find.text('Save Product'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    },
  );

  testWidgets(
    'AddProductScreen renders cleanly on wide desktop viewport without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AddProductScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Add Product'), findsOneWidget);
      expect(find.text('Save Product'), findsOneWidget);
    },
  );

  testWidgets(
    'Edit mode hydrates fields, Editing pill, variants, GST, and inventory badges',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final item = MenuItemModel(
        id: 'PRD-TEST-1',
        name: 'Truffle Pasta',
        description: 'Creamy mushroom truffle sauce',
        category: 'Pizza',
        itemType: 'Veg',
        price: 320,
        variants: [
          ProductVariant(name: 'Regular', price: 240),
          ProductVariant(
            name: 'Large',
            price: 380,
            hasDiscount: true,
            discountPercent: 10,
            salePrice: 342,
          ),
        ],
        gstPercent: 12,
        trackInventory: true,
        stockQuantity: 18,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AddProductScreen(editItem: item),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Edit Product'), findsOneWidget);
      expect(find.text('Editing'), findsOneWidget);
      expect(find.text('Update Product'), findsOneWidget);
      expect(find.text('Variant Priced'), findsOneWidget);
      expect(find.text('2 Variants'), findsOneWidget);
      expect(find.text('12% GST'), findsOneWidget);
      expect(find.text('Tracked'), findsOneWidget);
      expect(
        find.text('Base price is locked to 0 because variant prices are active.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Discount toggle synchronizes Discount (%) and Sale Price and displays savings summary',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AddProductScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final priceField = find.widgetWithText(TextField, '100');
      await tester.enterText(priceField, '200');
      await tester.pump();

      final discountSwitch = find.byType(Switch).first;
      await tester.ensureVisible(discountSwitch);
      await tester.tap(discountSwitch);
      await tester.pumpAndSettle();

      final discountField = find.widgetWithText(TextField, 'e.g. 15');
      await tester.ensureVisible(discountField);
      await tester.enterText(discountField, '25');
      await tester.pump();

      expect(find.text('25% OFF'), findsOneWidget);
      expect(find.text('Customer pays ₹150 (Save ₹50)'), findsOneWidget);

      final salePriceField = find.widgetWithText(TextField, 'Sale Price');
      await tester.enterText(salePriceField, '180');
      await tester.pump();

      expect(find.text('10% OFF'), findsOneWidget);
      expect(find.text('Customer pays ₹180 (Save ₹20)'), findsOneWidget);
    },
  );

  testWidgets(
    'Variants dialog adds, edits, and deletes variants while updating pricing lock',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 950);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AddProductScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Variants section is expanded by default; collapse & re-expand then add a variant
      final variantsHeader = find.text('Variants');
      await tester.ensureVisible(variantsHeader);
      await tester.tap(variantsHeader);
      await tester.pumpAndSettle();
      expect(find.text('Add Variant'), findsNothing);

      await tester.tap(variantsHeader);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add Variant'));
      await tester.tap(find.text('Add Variant'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'e.g. Half, Full, 500g, Regular'),
        'Half',
      );
      await tester.enterText(find.widgetWithText(TextField, '0.00'), '140');
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Variant'));
      await tester.pumpAndSettle();

      expect(find.text('Half'), findsOneWidget);
      expect(find.text('1 Variant'), findsOneWidget);
      expect(find.text('Variant Priced'), findsOneWidget);

      // Edit existing variant
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Edit Variant'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'e.g. Half, Full, 500g, Regular'),
        'Full Plate',
      );
      await tester.enterText(find.widgetWithText(TextField, '0.00'), '220');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Full Plate'), findsOneWidget);
      expect(find.text('₹220'), findsOneWidget);

      // Delete variant
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Full Plate'), findsNothing);
    },
  );

  testWidgets(
    'New category dialog and GST horizontal selector update state properly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 950);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: AddProductScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();

      expect(find.text('New Category'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'e.g. Desserts, Beverages, Starters'),
        'Sizzlers',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(DatabaseService().categories, contains('Sizzlers'));
      expect(find.text('Sizzlers'), findsOneWidget);

      // Open GST Tax accordion & tap 18% GST
      final gstHeader = find.text('GST Tax');
      await tester.ensureVisible(gstHeader);
      await tester.tap(gstHeader);
      await tester.pumpAndSettle();

      final gst18Chip = find.text('18% GST');
      await tester.ensureVisible(gst18Chip);
      await tester.tap(gst18Chip);
      await tester.pumpAndSettle();

      expect(find.text('18% GST'), findsNWidgets(2));
      expect(find.text('Applies 9% CGST + 9% SGST on tax bills'), findsOneWidget);
    },
  );
}
