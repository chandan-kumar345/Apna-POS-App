import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/coupon_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/features/coupon/screens/coupon_management_screen.dart';
import 'package:apna_pos/features/coupon/screens/create_banner_wizard_screen.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/services/storefront_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Promotional Banner Section & Storefront Dynamic Integration', () {
    final db = DatabaseService();

    setUp(() {
      db.restaurant = RestaurantModel(
        id: 'rest_test',
        name: 'Pizza Hub',
        companyName: 'Pizza Hub Ltd',
        slug: 'pizza-hub',
        tagline: 'Fresh & Crisp Pizzas',
        phone: '+91 98765 43210',
        address: 'Sector 62, Noida',
        cuisineType: 'Pizzas & Fast Food',
      );
    });

    test('StorefrontBanner lifecycle status handles active, scheduled, expired, and draft', () {
      final now = DateTime(2026, 11, 15, 12, 0);
      final active = StorefrontBanner(
        id: 'b1',
        tag: 'DEAL',
        headline: 'Weekend Offer',
        subtitle: 'On Online Orders',
        ctaText: 'ORDER',
        imageUrl: '',
        isActive: true,
        startDate: DateTime(2026, 11, 1),
        endDate: DateTime(2026, 11, 30),
      );
      final scheduled = active.copyWith(
        id: 'b2',
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 10),
      );
      final expired = active.copyWith(
        id: 'b3',
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 31),
      );
      final draft = active.copyWith(id: 'b4', isActive: false);

      expect(active.lifecycleAt(now), BannerLifecycleStatus.active);
      expect(scheduled.lifecycleAt(now), BannerLifecycleStatus.scheduled);
      expect(expired.lifecycleAt(now), BannerLifecycleStatus.expired);
      expect(draft.lifecycleAt(now), BannerLifecycleStatus.draft);
    });

    test('DatabaseService saves, toggles, and deletes promotional storefront banners', () async {
      const banner1 = StorefrontBanner(
        id: 'b_test_1',
        tag: 'HOT & SPICY',
        headline: 'Weekend Offer',
        subtitle: 'On Online Orders',
        ctaText: 'ORDER NOW ->',
        imageUrl: 'assets/images/banner_food_pizza_cutout.png',
        accentColorHex: 0xFFDC2626,
        gradientStartHex: 0xFFB91C1C,
        gradientEndHex: 0xFFDC2626,
        templateId: 'weekend_offer',
        couponCode: 'PERI50',
        discountText: 'Flat 20% OFF',
        isActive: true,
      );

      await db.saveStorefrontBanner(banner1);
      expect(db.storefrontBanners.any((b) => b.id == 'b_test_1'), isTrue);

      await db.toggleStorefrontBanner('b_test_1');
      expect(db.storefrontBanners.firstWhere((b) => b.id == 'b_test_1').isActive, isFalse);

      await db.toggleStorefrontBanner('b_test_1');
      expect(db.storefrontBanners.firstWhere((b) => b.id == 'b_test_1').isActive, isTrue);

      final storefrontData = await StorefrontService().loadStorefront('pizza-hub');
      expect(storefrontData.banners.any((b) => b.id == 'b_test_1'), isTrue);
      expect(storefrontData.banners.firstWhere((b) => b.id == 'b_test_1').couponCode, equals('PERI50'));

      await db.deleteStorefrontBanner('b_test_1');
      expect(db.storefrontBanners.any((b) => b.id == 'b_test_1'), isFalse);
    });

    testWidgets('CreateBannerWizardScreen walks Template -> Details -> Profile Preview & Publish', (tester) async {
      StorefrontBanner? savedBanner;

      final List<CouponModel> testCoupons = [
        const CouponModel(
          id: 'c_1',
          code: 'SAVE20',
          title: '20% OFF up to ₹200',
          discountType: 'percentage',
          discountValue: 20,
          maxDiscountAmount: 200,
          isActive: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: CreateBannerWizardScreen(
            availableCoupons: testCoupons,
            onSave: (b) => savedBanner = b,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: Choose Template
      expect(find.text('Choose Template'), findsOneWidget);
      expect(find.text('Create from Blank'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 2: Banner Details
      expect(find.text('Banner Details'), findsOneWidget);
      expect(find.text('Validity'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 3: Preview & Publish
      expect(find.text('Preview & Publish'), findsOneWidget);
      expect(find.text('Profile Preview'), findsOneWidget);
      expect(find.text('Offers for you'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Publish'));
      await tester.pumpAndSettle();

      expect(savedBanner, isNotNull);
      expect(savedBanner!.headline, 'Weekend Offer');
      expect(savedBanner!.isActive, isTrue);
    });

    testWidgets('CouponManagementScreen switches between Coupons & Offers and Profile Banners tabs', (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          const MaterialApp(
            home: CouponManagementScreen(),
          ),
        );

        await tester.pump();
        await Future.delayed(const Duration(milliseconds: 100));
        await tester.pump();

        expect(find.text('Coupons & Offers'), findsOneWidget);
        expect(find.text('Profile Banners'), findsOneWidget);

        await tester.tap(find.text('Profile Banners'));
        await tester.pumpAndSettle();

        expect(find.text('Coupons & Banners'), findsOneWidget);
        expect(find.text('Search banners by title or coupon...'), findsOneWidget);
      });
    });
  });
}
