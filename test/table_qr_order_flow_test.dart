import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/models/table_qr_bill.dart';
import 'package:apna_pos/features/storefront/screens/customer_my_orders_screen.dart';
import 'package:apna_pos/features/storefront/screens/table_qr_order_screen.dart';
import 'package:apna_pos/features/storefront/widgets/online_order_flow_widgets.dart';
import 'package:apna_pos/features/storefront/widgets/storefront_product_detail_sheet.dart';
import 'package:apna_pos/core/models/extra_model.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/storefront_order_adapter.dart';
import 'support/storefront_customer_auth_adapter.dart';

void main() {
  final captureKey = GlobalKey();
  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['STOREFRONT_CAPTURE_DIR'];
    if (directory == null) return;
    await tester.runAsync(() async {
      final boundary =
          captureKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final rendered = await boundary.toImage(pixelRatio: 1);
      final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
      Directory(directory).createSync(recursive: true);
      File('$directory/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      rendered.dispose();
    });
  }

  setUpAll(() async {
    final fontPath = Platform.environment['STOREFRONT_FONT'];
    if (fontPath != null) {
      final font = FontLoader('Roboto')
        ..addFont(
          Future.value(ByteData.sublistView(File(fontPath).readAsBytesSync())),
        );
      await font.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '${File(fontPath).parent.path}/materialicons-regular.otf',
              ).readAsBytesSync(),
            ),
          ),
        );
      await icons.load();
    }
  });
  final restaurant = RestaurantModel(
    id: StorefrontOrderAdapter.businessId,
    slug: 'pizza-47',
    name: 'Pizza 47',
    tagline: '',
    phone: '',
    address: '',
    cuisineType: 'Restaurant',
  );
  final pizza = MenuItemModel(
    id: 'pizza',
    name: 'Special Loaded Pizza',
    category: 'Pizza',
    price: 399,
    description: 'House-special pizza with vegetables and mozzarella.',
  );
  final side = MenuItemModel(
    id: 'side',
    name: 'Garlic Bread',
    category: 'Sides',
    price: 149,
    description: 'Oven-baked garlic bread.',
    itemType: 'Non-Veg',
  );

  Future<void> open(
    WidgetTester tester, {
    bool valid = true,
    bool preview = false,
    List<MenuItemModel>? products,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto'),
          home: TableQrOrderScreen(
            data: StorefrontData(
              restaurant: restaurant,
              menuItems: products ?? [pizza, side],
              categories: const ['All', 'Pizza', 'Sides'],
              addOns: [
                ExtraModel(
                  id: 'cheese',
                  name: 'Cheese',
                  price: 20,
                  type: 'addon',
                ),
              ],
              banners: const [],
              isOnline: true,
              themeColorHex: 0xFF064CF5,
              tableInfo: StorefrontTableInfo(
                isValid: valid,
                tableCode: 'T01',
                isTableOrdering: true,
              ),
            ),
            tableCode: 'T01',
            preview: preview,
            onRefresh: () async {},
            avatar: (_, _, size) => SizedBox(
              width: size,
              height: size,
              child: const Icon(Icons.local_pizza),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'WhatsApp login opens OTP/name sheet; wrong code stays and blank name defaults',
    (tester) async {
      final dio = ApiClient().dio;
      final old = dio.httpClientAdapter;
      final oldInterceptors = List.of(dio.interceptors);
      dio.interceptors.clear();
      final authApi = StorefrontCustomerAuthAdapter();
      dio.httpClientAdapter = authApi;
      addTearDown(() {
        dio.httpClientAdapter = old;
        dio.interceptors.addAll(oldInterceptors);
      });
      await open(tester);
      await tap(tester, find.text('Account'));
      await capture(tester, 'whatsapp-login');
      await tester.enterText(
        find.byKey(const ValueKey('table-phone')),
        '9876543210',
      );
      await tap(tester, find.text('Send OTP'));
      expect(find.text('Verify your number'), findsOneWidget);
      expect(find.byKey(const ValueKey('table-customer-name')), findsOneWidget);
      await capture(tester, 'whatsapp-otp');
      await tester.enterText(find.byKey(const ValueKey('table-otp')), '111111');
      await tap(tester, find.text('Continue'));
      expect(find.text('Code is incorrect or expired.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('table-otp')), '654321');
      await tap(tester, find.text('Continue'));
      expect(find.text('Verify your number'), findsNothing);
      expect(authApi.requests, isEmpty);
      await tap(tester, find.text('Account'));
      expect(find.textContaining('Valued Customer'), findsOneWidget);
      expect(find.text('My orders'), findsOneWidget);
    },
  );

  test(
    'table bill rounds to paise and does not charge tax for a non-GST outlet',
    () {
      final lines = [
        StorefrontCartItem(uid: '1', item: pizza),
        StorefrontCartItem(uid: '2', item: side),
      ];
      final bill = TableQrBill.calculate(lines, restaurant);
      expect((bill.subtotal, bill.tax, bill.total), (548, 27.4, 575.4));
      final nonGst = TableQrBill.calculate(
        lines,
        restaurant.copyWith(billingType: 'Non-GST'),
      );
      expect((nonGst.tax, nonGst.total), (0, 548));
    },
  );

  testWidgets(
    'QR home, filters, cart, OTP validation and guest order share one table and bill',
    (tester) async {
      final dio = ApiClient().dio;
      final original = dio.httpClientAdapter;
      final interceptors = List.of(dio.interceptors);
      final api = StorefrontOrderAdapter();
      dio.interceptors.clear();
      dio.httpClientAdapter = api;
      addTearDown(() {
        dio.httpClientAdapter = original;
        dio.interceptors.addAll(interceptors);
      });
      await open(tester);
      expect(find.text('Welcome to Table T01'), findsOneWidget);
      await tap(tester, find.text('Explore menu'));
      expect(find.text('Our menu'), findsNothing);
      expect(find.text('Search pizzas, sides & drinks'), findsOneWidget);
      await tap(tester, find.byType(Switch));
      expect(find.text(side.name), findsNothing);
      await tap(tester, find.byType(Switch));
      await tester.enterText(find.byType(TextField), 'garlic');
      await tester.pumpAndSettle();
      expect(find.text(pizza.name), findsNothing);
      await tap(tester, find.text('+ ADD'));
      await tester.enterText(find.byType(TextField), 'loaded');
      await tester.pumpAndSettle();
      await tap(tester, find.text('+ ADD'));
      await tap(tester, find.text('View cart'));
      expect(find.text('Table T01 • Dine-in'), findsOneWidget);
      expect(find.text('₹27.40'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Less spicy');
      await tap(tester, find.text('Place order • ₹575.40'));
      expect(find.text('Welcome to Pizza 47'), findsOneWidget);
      await tap(tester, find.text('Send OTP'));
      expect(
        find.text('Enter a valid 10-digit Indian mobile number.'),
        findsOneWidget,
      );
      expect(api.requests, isEmpty);
      await tap(tester, find.text('Continue as guest'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        Theme.of(
          tester.element(find.byKey(const ValueKey('qr-guest-name'))),
        ).brightness,
        Brightness.light,
      );
      await capture(tester, 'guest-details');
      expect(api.requests, isEmpty);
      await tap(tester, find.text('Continue'));
      expect(find.text('Enter your name'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('qr-guest-name')),
        'Aman',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-guest-phone')),
        '9876543210',
      );
      await tap(tester, find.text('Continue'));
      expect(api.requests, hasLength(1));
      final order = api.requests.single;
      expect(order, containsPair('tableNumber', 'T01'));
      expect(order, containsPair('orderType', 'dineIn'));
      expect(order, containsPair('subtotal', 548.0));
      expect(order, containsPair('taxAmount', 27.40));
      expect(order, containsPair('totalAmount', 575.40));
      expect(order, containsPair('deliveryCharge', 0));
      expect(order, containsPair('notes', 'Less spicy'));
      expect(order, containsPair('paymentMethod', 'Pay at Counter / Table'));
      expect(order, containsPair('customerPhone', '9876543210'));
      expect(order, containsPair('customerName', 'Aman'));
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('qr_guest_${restaurant.id}')!)['name'],
        'Aman',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an invalid QR can browse but cannot add food', (tester) async {
    await open(tester, valid: false);
    expect(find.text('Check your table QR'), findsOneWidget);
    await tap(tester, find.text('Explore menu'));
    expect(find.text('Scan a valid table QR to order.'), findsOneWidget);
    final add = tester.widgetList<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '+ ADD'),
    );
    expect(add, isNotEmpty);
    expect(add.every((button) => button.onPressed == null), isTrue);
    expect(find.text('View cart'), findsNothing);
  });

  testWidgets(
    'product tap opens details and ADD skips customization without variants',
    (tester) async {
      await open(tester);
      await tap(tester, find.text('Explore menu'));
      await tap(tester, find.text(pizza.name));
      expect(find.byType(StorefrontProductDetailSheet), findsOneWidget);
      await capture(tester, 'product-details');
      final sheet = tester.getSize(find.byType(StorefrontProductDetailSheet));
      expect(
        sheet.height,
        closeTo(
          tester.view.physicalSize.height / tester.view.devicePixelRatio * 0.6,
          1,
        ),
      );
      Navigator.of(
        tester.element(find.byType(StorefrontProductDetailSheet)),
      ).pop();
      await tester.pumpAndSettle();
      await tap(tester, find.text('+ ADD').first);
      expect(find.byType(StorefrontProductDetailSheet), findsNothing);
      expect(find.text('View cart'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == 'Back',
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'home hides popular picks, renders categories with images, and search keyboard keeps menu size',
    (tester) async {
      await open(
        tester,
        products: [
          MenuItemModel(
            id: 'cat-pizza',
            name: 'Margherita Pizza',
            description: '',
            category: 'Pizza',
            price: 299,
          ),
          MenuItemModel(
            id: 'cat-burger',
            name: 'Crispy Burger',
            description: '',
            category: 'Burgers',
            price: 159,
          ),
          MenuItemModel(
            id: 'cat-snack',
            name: 'Loaded Fries',
            description: '',
            category: 'Snacks',
            price: 119,
          ),
        ],
      );
      expect(find.text('Popular picks'), findsNothing);
      expect(find.text('Explore menu'), findsOneWidget);
      expect(find.text('Categories'), findsOneWidget);
      expect(find.text('Burgers'), findsOneWidget);
      expect(find.text('Snacks'), findsOneWidget);
      await tap(tester, find.text('Burgers'));
      expect(find.text('Crispy Burger'), findsOneWidget);
      expect(find.text('Margherita Pizza'), findsNothing);
      final before = tester.getSize(find.byType(Scaffold).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getSize(find.byType(Scaffold).first), before);
    },
  );

  testWidgets(
    'a returning guest is restored without a login or details popup',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'qr_guest_${restaurant.id}',
        jsonEncode({'id': 'guest', 'name': 'Aman', 'phone': '9876543210'}),
      );
      await open(tester);
      await tap(tester, find.text('Account'));
      expect(find.text('Aman • 9876543210'), findsOneWidget);
      expect(find.text('Send OTP'), findsNothing);
      expect(find.text('Your details'), findsNothing);
    },
  );

  test(
    'remote decisions are remembered even before an alert is showing',
    () async {
      await Future.wait([
        SocketService.recordHandledOrder('remote-1', 'ORD-1'),
        SocketService.recordHandledOrder('remote-2', 'ORD-2'),
      ]);
      expect(DatabaseService.isOrderDismissed('remote-1'), isTrue);
      expect(DatabaseService.isOrderDismissed('remote-2'), isTrue);
      final prefs = await SharedPreferences.getInstance();
      final keys =
          jsonDecode(prefs.getString('apna_handled_order_keys')!) as Map;
      expect(
        keys.keys,
        containsAll(['remote-1', 'remote-2', 'ORD-1', 'ORD-2']),
      );
    },
  );

  testWidgets(
    'table menu card hides description and shows compact variants count badge only',
    (tester) async {
      final biryani = MenuItemModel(
        id: 'biryani',
        name: 'Chicken Biryani',
        category: 'Main Course',
        price: 160,
        description:
            'Aromatic basmati rice layered with marinated chicken and herbs.',
        itemType: 'Non-Veg',
        variants: const [
          ProductVariant(name: 'Half', price: 160),
          ProductVariant(name: 'Full', price: 280),
        ],
      );
      final singleVarItem = MenuItemModel(
        id: 'curry',
        name: 'Chicken Curry',
        category: 'Main Course',
        price: 205,
        description: 'Tender chicken in a traditional Indian onion tomato curry.',
        itemType: 'Non-Veg',
        variants: const [ProductVariant(name: 'Regular', price: 205)],
      );

      await open(tester, products: [biryani, singleVarItem, pizza]);
      await tap(tester, find.text('Explore menu'));

      expect(find.text('Chicken Biryani'), findsOneWidget);
      expect(find.text('Chicken Curry'), findsOneWidget);

      // Descriptions are removed from table menu cards.
      expect(find.textContaining('Aromatic basmati rice'), findsNothing);
      expect(find.textContaining('Tender chicken'), findsNothing);
      expect(find.textContaining('House-special pizza'), findsNothing);

      // Variant names & "Variants:" label are replaced by a single badge.
      expect(find.text('2 Variants'), findsOneWidget);
      expect(find.text('1 Variant'), findsOneWidget);
      expect(find.text('Variants:'), findsNothing);
      expect(find.text('Variant:'), findsNothing);
      expect(find.text('Half'), findsNothing);
      expect(find.text('Full'), findsNothing);
      expect(find.text('Regular'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'table QR screen uses online storefront bottom navigation bar with Orders tab',
    (tester) async {
      await open(tester);

      final barFinder = find.byType(OnlineStorefrontBottomBar);
      expect(barFinder, findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Menu'), findsOneWidget);
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);

      // Switch to Menu via bottom bar and add an item so cart badge updates.
      await tap(tester, find.text('Menu'));
      expect(find.text('Our menu'), findsNothing);
      expect(find.text('Search pizzas, sides & drinks'), findsOneWidget);
      await tap(tester, find.text('+ ADD').first);
      expect(
        find.descendant(of: barFinder, matching: find.text('1')),
        findsOneWidget,
      );

      // Switch to Orders tab and confirm persistent bottom bar without header.
      await tap(tester, find.text('Orders'));
      expect(find.text('My orders'), findsNothing);
      expect(find.text('No orders yet'), findsOneWidget);
      expect(barFinder, findsOneWidget);

      // Tap Explore menu button inside empty Orders state to return to Menu.
      await tap(tester, find.text('Explore menu'));
      expect(find.text('Search pizzas, sides & drinks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'customer can tap Add New Item on active table tracking screen and append items onto same table order',
    (tester) async {
      DatabaseService().orders.clear();
      final dio = ApiClient().dio;
      final original = dio.httpClientAdapter;
      final interceptors = List.of(dio.interceptors);
      final api = StorefrontOrderAdapter();
      dio.interceptors.clear();
      dio.httpClientAdapter = api;
      addTearDown(() {
        dio.httpClientAdapter = original;
        dio.interceptors.addAll(interceptors);
      });

      await open(tester);
      await tap(tester, find.text('Explore menu'));
      await tap(tester, find.text('+ ADD').first); // Pizza ₹399 + 5% tax = ₹418.95
      await tap(tester, find.text('View cart'));
      await tap(tester, find.text('Place order • ₹418.95'));

      // Guest checkout on first order
      await tap(tester, find.text('Continue as guest'));
      await tester.enterText(
        find.byKey(const ValueKey('qr-guest-name')),
        'Aman',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-guest-phone')),
        '9876543210',
      );
      await tap(tester, find.text('Continue'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(api.requests, hasLength(1));
      final firstOrderNumber = api.requests.first['orderNumber'] as String;

      // Print / verify tracking screen opened cleanly without order error
      expect(
        find.textContaining('could not', findRichText: true),
        findsNothing,
      );
      expect(find.byType(CustomerMyOrdersScreen), findsOneWidget);
      expect(find.text('My Orders'), findsOneWidget);
      expect(find.text('Add New Item'), findsOneWidget);
      expect(find.text(pizza.name), findsOneWidget);

      // Tap Add New Item -> returns to menu with active table banner
      await tap(tester, find.text('Add New Item'));
      expect(
        find.text('Adding items to Table T01 • $firstOrderNumber'),
        findsOneWidget,
      );

      // Add Garlic Bread (₹149 + 5% tax = ₹156.45) and place order again
      await tap(tester, find.text('+ ADD').last);
      await tap(tester, find.text('View cart'));
      expect(
        find.text('Items will be added to Table T01 order $firstOrderNumber'),
        findsOneWidget,
      );
      await tap(tester, find.text('Place order • ₹156.45'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();

      // Second order submits directly (no re-login) with existingOrderId/Number
      expect(api.requests, hasLength(2));
      expect(
        api.requests.last,
        containsPair('existingOrderId', StorefrontOrderAdapter.orderId),
      );
      expect(
        api.requests.last,
        containsPair('existingOrderNumber', firstOrderNumber),
      );

      // Merged tracking screen displays both items together
      expect(find.text('My Orders'), findsOneWidget);
      expect(find.text(pizza.name), findsOneWidget);
      expect(find.text(side.name), findsOneWidget);
      expect(find.text(firstOrderNumber), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Navigate back to Orders tab on Table QR screen -> direct "Add New Item" button is shown on active card
      await Navigator.of(
        tester.element(find.byType(CustomerMyOrdersScreen)),
      ).maybePop();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Orders'));
      expect(find.text(firstOrderNumber), findsWidgets);
      expect(find.widgetWithText(FilledButton, 'Add New Item'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Add New Item'));
      expect(
        find.text('Adding items to Table T01 • $firstOrderNumber'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
