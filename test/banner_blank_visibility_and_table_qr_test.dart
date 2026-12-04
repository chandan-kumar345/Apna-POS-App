import 'dart:convert';
import 'dart:typed_data';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/coupon_model.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/features/coupon/screens/create_banner_wizard_screen.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/screens/table_qr_order_screen.dart';
import 'package:apna_pos/features/storefront/services/storefront_service.dart';
import 'package:apna_pos/features/storefront/widgets/storefront_menu_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _validPngBytes() {
  final image = img.Image(width: 4, height: 4);
  img.fill(image, color: img.ColorRgb8(29, 78, 216));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final restaurant = RestaurantModel(
    id: 'biz_qr_test',
    slug: 'test-kitchen',
    name: 'Test Kitchen',
    tagline: 'Fresh',
    phone: '9876543210',
    address: 'Main Street',
    cuisineType: 'Cafe',
  );
  final pizza = MenuItemModel(
    id: 'm1',
    name: 'Margherita Pizza',
    category: 'Pizza',
    price: 249,
    description: 'Classic cheese pizza',
  );
  final dessert = MenuItemModel(
    id: 'm2',
    name: 'Chocolate Brownie',
    category: 'Desserts',
    price: 149,
    description: 'Warm brownie',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('StorefrontBanner profile visibility model', () {
    test('defaults both Online Store and Table QR to true and round-trips JSON', () {
      const banner = StorefrontBanner(
        id: 'b_default',
        tag: 'OFFER',
        headline: 'Weekend Feast',
        subtitle: 'All outlets',
        ctaText: 'Order Now',
        imageUrl: '',
      );
      expect(banner.showInOnlineStore, isTrue);
      expect(banner.showInTableQr, isTrue);
      expect(banner.isVisibleForChannel(isTableQr: false), isTrue);
      expect(banner.isVisibleForChannel(isTableQr: true), isTrue);

      final tableOnly = banner.copyWith(showInOnlineStore: false, showInTableQr: true);
      final parsed = StorefrontBanner.fromJson(tableOnly.toJson());
      expect(parsed.showInOnlineStore, isFalse);
      expect(parsed.showInTableQr, isTrue);
      expect(parsed.isVisibleForChannel(isTableQr: false), isFalse);
      expect(parsed.isVisibleForChannel(isTableQr: true), isTrue);

      final viaProfiles = StorefrontBanner.fromJson({
        'id': 'b_profiles',
        'tag': 'OFFER',
        'headline': 'Web Only',
        'visibleProfiles': ['online_store'],
      });
      expect(viaProfiles.showInOnlineStore, isTrue);
      expect(viaProfiles.showInTableQr, isFalse);
    });

    test('StorefrontService preview isolates banners for Online Store vs Table QR', () async {
      final db = DatabaseService();
      final prevRestaurant = db.restaurant;
      addTearDown(() async {
        await db.deleteStorefrontBanner('online_b');
        await db.deleteStorefrontBanner('table_b');
        db.restaurant = prevRestaurant;
      });
      db.restaurant = restaurant;
      await db.saveStorefrontBanner(
        const StorefrontBanner(
          id: 'online_b',
          tag: 'WEB',
          headline: 'Online',
          subtitle: 'Web',
          ctaText: 'Order',
          imageUrl: '',
          showInOnlineStore: true,
          showInTableQr: false,
        ),
      );
      await db.saveStorefrontBanner(
        const StorefrontBanner(
          id: 'table_b',
          tag: 'QR',
          headline: 'Table',
          subtitle: 'QR',
          ctaText: 'Menu',
          imageUrl: '',
          showInOnlineStore: false,
          showInTableQr: true,
        ),
      );

      final service = StorefrontService();
      final onlineData = await service.loadStorefront('test-kitchen', preview: true);
      final tableData = await service.loadStorefront(
        'test-kitchen',
        tableCode: 'T01',
        preview: true,
      );

      expect(onlineData.banners.map((b) => b.id), contains('online_b'));
      expect(onlineData.banners.map((b) => b.id), isNot(contains('table_b')));
      expect(tableData.banners.map((b) => b.id), contains('table_b'));
      expect(tableData.banners.map((b) => b.id), isNot(contains('online_b')));
    });
  });

  group('CreateBannerWizardScreen Create from Blank & Visible In', () {
    testWidgets(
      'Create from Blank supports custom image upload and enforces Visible In selection',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(430, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        StorefrontBanner? savedBanner;
        final pngBytes = _validPngBytes();

        await tester.pumpWidget(
          MaterialApp(
            home: CreateBannerWizardScreen(
              availableCoupons: [
                CouponModel(
                  id: 'cp1',
                  code: 'TABLE20',
                  title: '20% Off',
                  discountType: 'percentage',
                  discountValue: 20,
                  startDate: DateTime(2024, 1, 1),
                  endDate: DateTime(2035, 1, 1),
                ),
              ],
              onPickImageOverride: () async => (
                bytes: pngBytes,
                fileName: 'custom_promo.png',
                path: null,
              ),
              onSave: (banner) => savedBanner = banner,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: tap "Create from Blank" -> opens Step 2 upload box
        await tester.tap(find.text('Create from Blank'));
        await tester.pumpAndSettle();

        expect(find.text('Banner Details'), findsOneWidget);
        expect(find.byKey(const ValueKey('blank_banner_upload_box')), findsOneWidget);
        expect(find.text('Add Your Own Banner Image'), findsOneWidget);
        expect(find.text('Visible In'), findsOneWidget);

        // Pick custom image via Create from Blank upload area
        await tester.tap(find.byKey(const ValueKey('blank_banner_upload_box')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('blank_banner_upload_box')), findsNothing);
        expect(find.text('Change Image'), findsOneWidget);
        expect(find.byKey(const ValueKey('remove_banner_image_btn')), findsOneWidget);

        // Turn OFF both visibility options and try to advance -> blocked with error
        final onlineTile = find.byKey(const ValueKey('visibility_online_store_tile'));
        final tableTile = find.byKey(const ValueKey('visibility_table_qr_tile'));
        await tester.ensureVisible(onlineTile);
        await tester.tap(onlineTile);
        await tester.pumpAndSettle();
        await tester.tap(tableTile);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Banner Details'), findsOneWidget);
        expect(
          find.text('Select at least one profile (Online Store or Table QR).'),
          findsOneWidget,
        );

        // Enable Table QR only, then advance and Publish
        await tester.ensureVisible(tableTile);
        await tester.tap(tableTile);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Profile Preview'), findsOneWidget);
        expect(find.text('Table QR'), findsOneWidget);
        expect(find.text('Online Store'), findsNothing);

        await tester.tap(find.text('Publish').last);
        await tester.pumpAndSettle();

        expect(savedBanner, isNotNull);
        expect(savedBanner!.templateId, 'blank');
        expect(savedBanner!.imageUrl, startsWith('data:image/png;base64,'));
        expect(savedBanner!.showInOnlineStore, isFalse);
        expect(savedBanner!.showInTableQr, isTrue);
      },
    );
  });

  group('TableQrOrderScreen and channel banner filtering', () {
    testWidgets(
      'Table QR home displays Table QR banners (including custom data-URI artwork) and supports tap navigation',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final customDataUrl = 'data:image/png;base64,${base64Encode(_validPngBytes())}';
        final banners = <StorefrontBanner>[
          const StorefrontBanner(
            id: 'online_only',
            tag: 'WEB DEAL',
            headline: 'Web Delivery Deal',
            subtitle: 'Free delivery above 499',
            ctaText: 'Order',
            imageUrl: '',
            showInOnlineStore: true,
            showInTableQr: false,
            displayOrder: 0,
          ),
          StorefrontBanner(
            id: 'table_1',
            tag: 'DINE IN',
            headline: 'Dine-In Dessert Deal',
            discountText: 'FLAT 20% OFF',
            subtitle: 'Fresh brownies at your table',
            ctaText: 'View Desserts',
            imageUrl: customDataUrl,
            templateId: 'blank',
            gradientStartHex: 0xFF0A4EE8,
            gradientEndHex: 0xFF0284C7,
            redirectType: 'category',
            redirectTarget: 'Desserts',
            showInOnlineStore: false,
            showInTableQr: true,
            displayOrder: 1,
          ),
          const StorefrontBanner(
            id: 'table_2',
            tag: 'COMBO',
            headline: 'Weekend Table Combo',
            discountText: 'SAVE ₹100',
            subtitle: 'Valid on dine-in orders',
            ctaText: 'Apply',
            imageUrl: '',
            redirectType: 'coupon',
            couponCode: 'DINE100',
            showInOnlineStore: true,
            showInTableQr: true,
            displayOrder: 2,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: TableQrOrderScreen(
              data: StorefrontData(
                restaurant: restaurant,
                menuItems: [pizza, dessert],
                categories: const ['All', 'Pizza', 'Desserts'],
                addOns: const [],
                banners: banners,
                isOnline: true,
                themeColorHex: 0xFF064CF5,
                tableInfo: const StorefrontTableInfo(
                  isValid: true,
                  tableCode: 'T01',
                  isTableOrdering: true,
                ),
              ),
              tableCode: 'T01',
              preview: true,
              onRefresh: () async {},
              avatar: (_, _, size) => SizedBox(width: size, height: size),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Shows Table QR banner properly and does NOT show online-only banner or hardcoded text
        expect(find.byKey(const ValueKey('table_qr_banner_carousel')), findsOneWidget);
        expect(find.text('Dine-In Dessert Deal'), findsOneWidget);
        expect(find.text('FLAT 20% OFF'), findsOneWidget);
        expect(find.text('Web Delivery Deal'), findsNothing);
        expect(find.text('Freshly made.\nMade for you.'), findsNothing);

        // Tap category-redirect banner -> navigates directly to Menu filtered to Desserts
        await tester.tap(find.text('Dine-In Dessert Deal'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Chocolate Brownie'), findsOneWidget);
        expect(find.text('Margherita Pizza'), findsNothing);
      },
    );

    testWidgets(
      'StorefrontMenuView filters out Table-QR-only banners on Online Store',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final bannerCtrl = PageController();
        final searchCtrl = TextEditingController();
        addTearDown(bannerCtrl.dispose);
        addTearDown(searchCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StorefrontMenuView(
                data: StorefrontData(
                  restaurant: restaurant,
                  menuItems: [pizza],
                  categories: const ['All', 'Pizza'],
                  addOns: const [],
                  banners: const [
                    StorefrontBanner(
                      id: 'qr_only',
                      tag: 'QR',
                      headline: 'QR Only Banner',
                      subtitle: 'Dine in only',
                      ctaText: 'Go',
                      imageUrl: '',
                      gradientStartHex: 0xFF0A4EE8,
                      showInOnlineStore: false,
                      showInTableQr: true,
                    ),
                    StorefrontBanner(
                      id: 'web_only',
                      tag: 'WEB',
                      headline: 'Online Store Promo',
                      subtitle: 'Delivery special',
                      ctaText: 'Order',
                      imageUrl: '',
                      gradientStartHex: 0xFFB91C1C,
                      showInOnlineStore: true,
                      showInTableQr: false,
                    ),
                  ],
                  isOnline: true,
                  themeColorHex: 0xFF064CF5,
                ),
                items: [pizza],
                orderType: OrderType.delivery,
                category: 'All',
                deliveryAddress: '',
                favorite: false,
                preview: true,
                tableSession: false,
                refreshing: false,
                searchController: searchCtrl,
                bannerController: bannerCtrl,
                bannerIndex: 0,
                cartCount: 0,
                cartTotal: 0,
                onRefresh: () async {},
                onOrderType: (_) {},
                onCategory: (_) {},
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
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Online Store Promo'), findsOneWidget);
        expect(find.text('QR Only Banner'), findsNothing);
      },
    );
  });
}
