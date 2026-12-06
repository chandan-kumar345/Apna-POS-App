import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/screens/table_qr_order_screen.dart';
import 'package:apna_pos/features/storefront/widgets/storefront_home_categories_grid.dart';
import 'package:apna_pos/features/storefront/widgets/storefront_menu_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  final restaurant = RestaurantModel(
    id: 'cat-home-rest-1',
    slug: 'pizza-47',
    name: 'Pizza 47',
    tagline: 'Hot from the oven',
    phone: '9876543210',
    address: 'Sector 62, Noida',
    cuisineType: 'Pizza • Burgers • Beverages',
    services: const ['Delivery', 'Takeaway', 'Dine In'],
  );

  final sampleItems = [
    MenuItemModel(
      id: 'item-pizza',
      name: 'Farmhouse Pizza',
      category: 'Pizza',
      price: 299,
      description: 'Fresh bell peppers and mozzarella.',
    ),
    MenuItemModel(
      id: 'item-burger',
      name: 'Double Cheese Burger',
      category: 'Burgers',
      price: 179,
      description: 'Double patty with melted cheese.',
    ),
    MenuItemModel(
      id: 'item-snacks',
      name: 'Peri Peri Fries',
      category: 'Snacks',
      price: 119,
      description: 'Crispy salted fries.',
    ),
    MenuItemModel(
      id: 'item-pasta',
      name: 'Creamy Alfredo Pasta',
      category: 'Pasta',
      price: 229,
      description: 'Penne tossed in creamy sauce.',
    ),
    MenuItemModel(
      id: 'item-beverage',
      name: 'Peach Iced Tea',
      category: 'Beverages',
      price: 99,
      description: 'Chilled brewed tea.',
    ),
    MenuItemModel(
      id: 'item-dessert',
      name: 'Choco Brownie Fudge',
      category: 'Desserts',
      price: 149,
      description: 'Warm chocolate fudge slice.',
    ),
  ];

  final storefrontData = StorefrontData(
    restaurant: restaurant,
    menuItems: sampleItems,
    categories: const [
      'All',
      'Pizza',
      'Burgers',
      'Snacks',
      'Pasta',
      'Beverages',
      'Desserts',
    ],
    addOns: const [],
    banners: const [],
    isOnline: true,
    themeColorHex: 0xFF064CF5,
    tableInfo: StorefrontTableInfo(
      isValid: true,
      tableCode: 'T01',
      isTableOrdering: true,
    ),
  );

  group('StorefrontHomeCategoriesGrid helpers', () {
    test('strips All, keeps order, and maps cutout assets cleanly', () {
      final cats = resolveStorefrontHomeCategories(
        const ['All', 'Pizza', 'pizza', 'Burgers', ''],
        sampleItems,
      );
      expect(
        cats,
        ['Pizza', 'Burgers', 'Snacks', 'Pasta', 'Beverages', 'Desserts'],
      );

      expect(
        resolveStorefrontCategoryFallbackAsset('Pizza'),
        'assets/images/banner_food_pizza_cutout.png',
      );
      expect(
        resolveStorefrontCategoryFallbackAsset('Burgers'),
        'assets/images/banner_food_burger_cutout.png',
      );
      expect(
        resolveStorefrontCategoryFallbackAsset('Snacks'),
        'assets/images/category_food_snacks_cutout.png',
      );
      expect(
        resolveStorefrontCategoryFallbackAsset('Pasta'),
        'assets/images/category_food_pasta_cutout.png',
      );
      expect(
        resolveStorefrontCategoryFallbackAsset('Beverages'),
        'assets/images/banner_food_drink_cutout.png',
      );
      expect(
        resolveStorefrontCategoryFallbackAsset('Desserts'),
        'assets/images/category_food_dessert_cutout.png',
      );
    });

    test('prefers explicit product image from category items when present', () {
      final customItems = [
        MenuItemModel(
          id: 'p1',
          name: 'Classic Pizza',
          category: 'Pizza',
          price: 199,
          description: '',
          imageUrl: 'assets/images/storefront_promo_pizza_hd.jpg',
        ),
        MenuItemModel(
          id: 'p2',
          name: 'Empty Image Burger',
          category: 'Burgers',
          price: 149,
          description: '',
        ),
      ];

      expect(
        resolveStorefrontCategoryImageUrl('Pizza', customItems),
        'assets/images/storefront_promo_pizza_hd.jpg',
      );
      expect(
        resolveStorefrontCategoryImageUrl('Burgers', customItems),
        'assets/images/banner_food_burger_cutout.png',
      );
    });
  });

  group('Online Order & Table QR Home Categories UI', () {
    testWidgets(
      'Online Order Home hides Popular Picks, shows Categories grid with images, and filters Menu on tap',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String selectedCategory = 'All';
        final searchController = TextEditingController();
        final bannerController = PageController();
        addTearDown(() {
          searchController.dispose();
          bannerController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                final filteredItems = selectedCategory == 'All'
                    ? sampleItems
                    : sampleItems
                        .where((i) => i.category == selectedCategory)
                        .toList();
                return StorefrontMenuView(
                  data: storefrontData,
                  items: filteredItems,
                  orderType: OrderType.delivery,
                  category: selectedCategory,
                  deliveryAddress: '',
                  favorite: false,
                  preview: true,
                  tableSession: false,
                  refreshing: false,
                  searchController: searchController,
                  bannerController: bannerController,
                  bannerIndex: 0,
                  cartCount: 0,
                  cartTotal: 0,
                  onRefresh: () async {},
                  onOrderType: (_) {},
                  onCategory: (cat) => setState(() => selectedCategory = cat),
                  onSearch: (_) {},
                  onBannerChanged: (_) {},
                  onBanner: (_) {},
                  onProduct: (_) {},
                  onFavorite: () {},
                  onInfo: () {},
                  onLocation: () {},
                  onCart: () {},
                  onExitPreview: () {},
                  avatar: (_, _, size) => SizedBox(width: size, height: size),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Popular Picks'), findsNothing);
        expect(find.text('View All'), findsNothing);
        expect(find.text('Explore Menu'), findsOneWidget);
        expect(find.text('Categories'), findsOneWidget);

        for (final cat in [
          'Pizza',
          'Burgers',
          'Snacks',
          'Pasta',
          'Beverages',
          'Desserts',
        ]) {
          final cardFinder = find.byKey(ValueKey('home_category_card_$cat'));
          expect(cardFinder, findsOneWidget);
          expect(
            find.descendant(of: cardFinder, matching: find.byType(Image)),
            findsOneWidget,
          );
        }

        // Tap Burgers card -> switches to Menu filtered to Burgers
        final burgersCard = find.byKey(const ValueKey('home_category_card_Burgers'));
        await tester.ensureVisible(burgersCard);
        await tester.tap(burgersCard);
        await tester.pumpAndSettle();

        expect(selectedCategory, 'Burgers');
        expect(find.text('Our Menu'), findsOneWidget);
        expect(find.text('Double Cheese Burger'), findsOneWidget);
        expect(find.text('Farmhouse Pizza'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Table QR Order Home hides Popular picks, renders Categories with images, and navigates cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: TableQrOrderScreen(
              data: storefrontData,
              tableCode: 'T01',
              preview: false,
              onRefresh: () async {},
              avatar: (_, _, size) => SizedBox(width: size, height: size),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Popular picks'), findsNothing);
        expect(find.text('Explore menu'), findsOneWidget);
        expect(find.text('Categories'), findsOneWidget);

        for (final cat in [
          'Pizza',
          'Burgers',
          'Snacks',
          'Pasta',
          'Beverages',
          'Desserts',
        ]) {
          final cardFinder = find.byKey(ValueKey('home_category_card_$cat'));
          expect(cardFinder, findsOneWidget);
          expect(
            find.descendant(of: cardFinder, matching: find.byType(Image)),
            findsOneWidget,
          );
        }

        // Tap Desserts card -> navigates to Menu filtered to Desserts
        final dessertsCard = find.byKey(
          const ValueKey('home_category_card_Desserts'),
        );
        await tester.ensureVisible(dessertsCard);
        await tester.pumpAndSettle();
        await tester.tap(dessertsCard);
        await tester.pumpAndSettle();

        expect(find.text('Choco Brownie Fudge'), findsOneWidget);
        expect(find.text('Farmhouse Pizza'), findsNothing);

        // Return Home via bottom nav and tap Explore menu -> unfiltered menu
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Explore menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Explore menu'));
        await tester.pumpAndSettle();

        expect(find.text('Farmhouse Pizza'), findsOneWidget);
        expect(find.text('Double Cheese Burger'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'long multi-word category names display in full with smaller text and zero truncation or overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final longCats = const [
          'South Indian Special Dosa',
          'Tandoori Chaap & Platters',
          'Belgian Waffles & Shakes',
          'Wood Fired Thin Crust Pizza',
        ];
        final longItems = [
          MenuItemModel(
            id: 'l1',
            name: 'Mysore Masala Dosa',
            category: longCats[0],
            price: 169,
            description: 'Crispy dosa',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: StorefrontHomeCategoriesGrid(
                  categories: ['All', ...longCats],
                  selectedCategory: 'All',
                  menuItems: longItems,
                  accentColor: const Color(0xFF064CF5),
                  onSelectCategory: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final cat in longCats) {
          final labelFinder = find.text(cat);
          expect(labelFinder, findsOneWidget);
          final textWidget = tester.widget<Text>(labelFinder);
          expect(textWidget.maxLines, isNull);
          expect(textWidget.overflow, isNot(TextOverflow.ellipsis));
          expect(textWidget.softWrap, isTrue);
          expect(textWidget.style?.fontSize, lessThanOrEqualTo(11.5));
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
