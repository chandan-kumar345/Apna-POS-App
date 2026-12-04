import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/widgets/field_tap_focus_wrapper.dart';
import 'package:apna_pos/core/widgets/sound_feedback_wrapper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = DatabaseService();
    await db.init();
    db.menuItems.clear();
    db.categories.clear();
    db.orders.clear();

    db.currentUser = UserModel(
      id: 'owner_01',
      name: 'Owner Name',
      email: 'owner@apnapos.com',
      phone: '9999999999',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_01',
    );

    db.restaurant = RestaurantModel(
      id: 'rest_01',
      name: 'Shri Sai Cafe',
      tagline: 'Fresh & Tasty',
      phone: '9876543210',
      address: 'Shop 4, Market',
      cuisineType: 'Cafe',
      currencySymbol: '₹',
      billingType: 'Non-GST',
      posViewMode: 'with_image',
    );

    db.categories.addAll(['Beverages', 'Snacks']);

    db.menuItems.addAll([
      MenuItemModel(
        id: 'item_1',
        productId: 'prod_1',
        name: 'Special Chai',
        description: 'Hot authentic masala tea',
        price: 25.0,
        category: 'Beverages',
        itemType: 'veg',
        isAvailable: true,
      ),
      MenuItemModel(
        id: 'item_2',
        productId: 'prod_2',
        name: 'Samosa Pav',
        description: 'Crispy samosa with soft pav',
        price: 35.0,
        category: 'Snacks',
        itemType: 'veg',
        isAvailable: true,
      ),
    ]);
  });

  Widget createWidgetUnderTest() {
    return const MaterialApp(
      home: PosRegisterScreen(),
    );
  }

  testWidgets('POS Register Screen renders neumorphic UI components correctly', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pump(const Duration(milliseconds: 300));

    // 1. Verify Top Action Bar elements
    expect(find.text('POS'), findsOneWidget);
    expect(find.text('Tables'), findsOneWidget);
    expect(find.text('Add Items'), findsOneWidget);

    const expectedButtonBlue = Color(0xFF205284);
    final tablesPill = tester.widget<Container>(
      find.ancestor(of: find.text('Tables'), matching: find.byType(Container)).first,
    );
    expect((tablesPill.decoration! as BoxDecoration).color, expectedButtonBlue);

    // 2. Verify Search Bar and Category Chips
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Beverages'), findsOneWidget);
    expect(find.text('Snacks'), findsOneWidget);

    final allCategoryPill = tester.widget<AnimatedContainer>(
      find.ancestor(of: find.text('All'), matching: find.byType(AnimatedContainer)).first,
    );
    expect((allCategoryPill.decoration! as BoxDecoration).color, expectedButtonBlue);

    // 3. Verify Product Cards rendered with correct names and prices
    expect(find.text('Special Chai'), findsOneWidget);
    expect(find.text('Samosa Pav'), findsOneWidget);
    expect(find.text('₹25'), findsOneWidget);
    expect(find.text('₹35'), findsOneWidget);
    expect(find.text('Add'), findsNWidgets(2));

    // 4. Tap "Add" on first item to test cart interaction & floating capsule
    final addButtons = find.widgetWithText(ElevatedButton, 'Add');
    expect(addButtons, findsNWidgets(2));
    final addButtonStyle = tester.widget<ElevatedButton>(addButtons.first).style;
    expect(addButtonStyle?.backgroundColor?.resolve({}), expectedButtonBlue);
    await tester.tap(addButtons.first);
    await tester.pump(const Duration(milliseconds: 300));

    // 5. Verify Floating Neumorphic View Cart Bar appears with crisp non-spreading border
    expect(find.text('1 Item Added'), findsOneWidget);
    expect(find.text('Total: ₹ 25.00'), findsOneWidget);
    expect(find.text('View Cart'), findsOneWidget);

    final viewCartBarContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('View Cart'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius ==
                      BorderRadius.circular(34),
            ),
          )
          .first,
    );
    final barDecor = viewCartBarContainer.decoration! as BoxDecoration;
    expect(barDecor.border, Border.all(color: const Color(0xFFD5E1F0), width: 1.2));
    expect(barDecor.boxShadow?.every((s) => s.color != Colors.white && s.spreadRadius == 0), isTrue);

    final viewCartBadgeContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(Icons.shopping_cart_rounded),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).shape == BoxShape.circle,
            ),
          )
          .first,
    );
    expect((viewCartBadgeContainer.decoration! as BoxDecoration).color, expectedButtonBlue);

    // 6. Tap increment inside stepper to test quantity update
    final plusButton = find.byIcon(Icons.add_rounded);
    expect(plusButton, findsOneWidget);
    await tester.tap(plusButton);
    await tester.pump(const Duration(milliseconds: 300));

    // Verify updated cart count in floating bar
    expect(find.text('2 Items Added'), findsOneWidget);
    expect(find.text('Total: ₹ 50.00'), findsOneWidget);

    // 7. Tap "View Cart" to open the Neumorphic Cart Bottom Sheet
    final viewCartBtn = find.text('View Cart');
    expect(viewCartBtn, findsOneWidget);
    await tester.tap(viewCartBtn);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Verify Cart Sheet header & item controls
    expect(find.text('Items (2)'), findsOneWidget);
    expect(find.text('Clear Cart'), findsOneWidget);
    expect(find.text('Change Table'), findsOneWidget);
    expect(find.byType(DropdownButtonHideUnderline), findsNothing);
    expect(find.text('Add Customer'), findsOneWidget);
    expect(find.text('Extra\'s'), findsOneWidget);
    expect(find.text('KOT'), findsOneWidget);
    expect(find.text('Save & Print'), findsOneWidget);
    expect(find.text('Settle'), findsOneWidget);

    final addCustomerPill = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Add Customer'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(22),
            ),
          )
          .first,
    );
    expect((addCustomerPill.decoration! as BoxDecoration).color, expectedButtonBlue);

    final extrasText = tester.widget<Text>(find.text('Extra\'s'));
    expect(extrasText.style?.color, expectedButtonBlue);

    final settlePill = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Settle'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(23),
            ),
          )
          .first,
    );
    expect((settlePill.decoration! as BoxDecoration).color, expectedButtonBlue);

    // 8. Tap "Add Customer" to open the Customer Details dialog
    final addCustomerBtn = find.text('Add Customer');
    expect(addCustomerBtn, findsOneWidget);
    await tester.tap(addCustomerBtn);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Verify Add Customer dialog renders with title, Indian Flag, and circular close button
    expect(find.text('Add Customer Details'), findsOneWidget);
    expect(find.text('🇮🇳'), findsOneWidget);
    expect(find.textContaining('Mobile Number'), findsOneWidget);
    expect(find.textContaining('Name'), findsOneWidget);
    expect(find.text('Save Customer'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsWidgets);

    final saveCustomerWrapper = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Save Customer'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(26),
            ),
          )
          .first,
    );
    expect((saveCustomerWrapper.decoration! as BoxDecoration).color, expectedButtonBlue);

    // Test saving customer details
    final phoneField = find.widgetWithText(TextField, 'Enter Mobile Number');
    expect(phoneField, findsOneWidget);
    await tester.enterText(phoneField, '9876543210');
    await tester.pump(const Duration(milliseconds: 200));

    final saveCustomerBtn = find.widgetWithText(ElevatedButton, 'Save Customer');
    expect(saveCustomerBtn, findsOneWidget);
    await tester.tap(saveCustomerBtn);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Dialog should be dismissed and customer name/phone reflected
    expect(find.text('Add Customer Details'), findsNothing);

    // 8b. Verify Extra's dialog inside button colors match POS screen
    await tester.tap(find.text('Extra\'s'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Done'), findsOneWidget);
    final extrasDoneWrapper = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Done'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(21),
            ),
          )
          .first,
    );
    expect((extrasDoneWrapper.decoration! as BoxDecoration).color, expectedButtonBlue);

    final applyButtons = find.widgetWithText(ElevatedButton, 'Apply');
    expect(applyButtons, findsWidgets);
    expect(
      tester.widget<ElevatedButton>(applyButtons.first).style?.backgroundColor?.resolve({}),
      expectedButtonBlue,
    );

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 9. Tap "Change Table" to open the Select / Change Table dialog
    final changeTableBtn = find.text('Change Table');
    expect(changeTableBtn, findsOneWidget);
    await tester.tap(changeTableBtn);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Verify Change Table dialog elements
    expect(find.text('Change Table'), findsWidgets);
    expect(find.text('All'), findsWidgets);
    expect(find.text('Free'), findsWidgets);

    // Allow background CouponService timeout (4s) to settle cleanly before teardown
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('POS Register Screen renders 6 products per row in tablet view and 3 in mobile view', (WidgetTester tester) async {
    // 1. Tablet View (768 x 1024) -> 6 columns in one row
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pump(const Duration(milliseconds: 300));

    final tabletGrid = tester.widget<GridView>(find.byType(GridView).first);
    final tabletDelegate = tabletGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(tabletDelegate.crossAxisCount, equals(6));

    // 2. Mobile Phone View (400 x 850) -> 3 columns in one row
    tester.view.physicalSize = const Size(400, 850);
    await tester.pump(const Duration(milliseconds: 300));

    final mobileGrid = tester.widget<GridView>(find.byType(GridView).first);
    final mobileDelegate = mobileGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(mobileDelegate.crossAxisCount, equals(3));
  });

  testWidgets(
    'Add Customer Details popup focuses immediately on tap and avoids keyboard inset animation stalls',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        tester.view.resetViewPadding();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              SoundFeedbackWrapper(child: child ?? const SizedBox.shrink()),
          home: const PosRegisterScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Add 1 item and open the mobile Cart sheet
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add').first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('View Cart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Cart sheet SafeArea preserves bottom viewPadding when keyboard opens later
      final cartSafeAreaFinder = find.ancestor(
        of: find.text('Add Customer'),
        matching: find.byType(SafeArea),
      );
      expect(cartSafeAreaFinder, findsWidgets);
      expect(
        tester.widget<SafeArea>(cartSafeAreaFinder.first).maintainBottomViewPadding,
        isTrue,
      );

      // Open Add Customer Details dialog
      await tester.tap(find.text('Add Customer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Add Customer Details'), findsOneWidget);

      // Dialog eliminates competing 100ms AnimatedPadding inset lag & extra M3 elevation layer
      final dialogFinder = find.ancestor(
        of: find.text('Add Customer Details'),
        matching: find.byType(Dialog),
      );
      final dialog = tester.widget<Dialog>(dialogFinder.first);
      expect(dialog.insetAnimationDuration, Duration.zero);
      expect(dialog.elevation, 0);

      final dialogSafeArea = tester.widget<SafeArea>(
        find.ancestor(of: dialogFinder, matching: find.byType(SafeArea)).first,
      );
      expect(dialogSafeArea.maintainBottomViewPadding, isTrue);

      // Both capsules are protected by FieldTapFocusWrapper
      final phoneFieldFinder =
          find.widgetWithText(TextField, 'Enter Mobile Number');
      final nameFieldFinder =
          find.widgetWithText(TextField, 'Enter Name (Optional)');
      expect(
        find.ancestor(
          of: phoneFieldFinder,
          matching: find.byType(FieldTapFocusWrapper),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: nameFieldFinder,
          matching: find.byType(FieldTapFocusWrapper),
        ),
        findsOneWidget,
      );

      // Tap flag prefix area inside Mobile Number capsule -> focuses immediately
      await tester.tap(find.text('🇮🇳'));
      await tester.pump();
      expect(
        tester.widget<TextField>(phoneFieldFinder).focusNode?.hasFocus,
        isTrue,
      );

      // Simulate progressive Android IME opening frames (adjustResize bottom inset)
      for (final bottom in [120.0, 240.0, 320.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: bottom);
        tester.view.padding = FakeViewPadding(
          bottom: (34.0 - bottom).clamp(0.0, 34.0),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);

      // Tapping Name prefix icon switches focus immediately as well
      await tester.tap(find.byIcon(Icons.person_outline_rounded));
      await tester.pump();
      expect(
        tester.widget<TextField>(nameFieldFinder).focusNode?.hasFocus,
        isTrue,
      );

      // Enter phone digits and save cleanly (cancels debounced remote lookup timer)
      await tester.enterText(phoneFieldFinder, '9876543210');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Customer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Add Customer Details'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
