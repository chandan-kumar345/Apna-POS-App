import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/models/coupon_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/services/coupon_service.dart';
import 'package:apna_pos/features/coupon/domain/coupon_engine.dart';
import 'package:apna_pos/features/coupon/screens/coupon_management_screen.dart';
import 'package:apna_pos/features/coupon/screens/create_banner_wizard_screen.dart';
import 'package:apna_pos/features/coupon/screens/create_coupon_wizard_screen.dart';
import 'package:apna_pos/features/coupon/widgets/offer_graphics.dart';

class _EmptyCouponsAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    return ResponseBody.fromString(
      '{"success":true,"data":{"coupons":[],"pagination":{"total":0,"page":1,"totalPages":1}}}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CouponEngine Algorithms & Lifecycle Tests', () {
    test('Lifecycle state machine classifies active, scheduled, expired, paused', () {
      final now = DateTime(2026, 11, 15, 14, 0);
      final active = CouponModel(
        id: '1',
        code: 'ACT20',
        discountValue: 20,
        startDate: DateTime(2026, 11, 1),
        endDate: DateTime(2026, 11, 30),
        isActive: true,
      );
      final scheduled = CouponModel(
        id: '2',
        code: 'DEC10',
        discountValue: 10,
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 15),
        isActive: true,
      );
      final expired = CouponModel(
        id: '3',
        code: 'OCT50',
        discountValue: 50,
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 31),
        isActive: true,
      );
      final paused = CouponModel(
        id: '4',
        code: 'PAUSED',
        discountValue: 15,
        isActive: false,
      );

      expect(active.lifecycleAt(now), CouponLifecycleStatus.active);
      expect(scheduled.lifecycleAt(now), CouponLifecycleStatus.scheduled);
      expect(expired.lifecycleAt(now), CouponLifecycleStatus.expired);
      expect(paused.lifecycleAt(now), CouponLifecycleStatus.paused);

      final stats = CouponEngine.computeCouponStats(
        [active, scheduled, expired, paused],
        now: now,
      );
      expect(stats.total, 4);
      expect(stats.active, 1);
      expect(stats.scheduled, 1);
      expect(stats.expired, 1);
      expect(stats.paused, 1);
    });

    test('Evaluates percentage cap, BOGO cheapest-free, Free Gift, Tiered Custom, and channel gates', () {
      final now = DateTime(2026, 11, 15, 14, 0);
      final cart = OfferCartContext(
        subtotal: 700,
        orderType: 'delivery',
        channel: OfferChannel.online,
        items: const [
          OfferCartLine(productId: 'p1', name: 'Margherita', category: 'Pizza', unitPrice: 300, quantity: 1),
          OfferCartLine(productId: 'p2', name: 'Garlic Bread', category: 'Sides', unitPrice: 150, quantity: 2),
          OfferCartLine(productId: 'p3', name: 'Choco Lava', category: 'Dessert', unitPrice: 100, quantity: 1),
        ],
      );

      final pctCoupon = CouponModel(
        id: 'c1',
        code: 'SAVE20',
        discountType: 'percentage',
        discountValue: 20,
        maxDiscountAmount: 120,
      );
      final pctEval = CouponEngine.evaluate(pctCoupon, cart, now: now);
      expect(pctEval.valid, isTrue);
      expect(pctEval.discountAmount, 120.0); // 20% of 700 = 140, capped at 120

      final bogoCoupon = CouponModel(
        id: 'c2',
        code: 'BOGO',
        discountType: 'bogo',
        discountValue: 100,
        buyQuantity: 1,
        giftQuantity: 1,
        bogoDiscountPercent: 100,
      );
      // 4 items total -> 2 cheapest free (100 + 150 = 250)
      final bogoEval = CouponEngine.evaluate(bogoCoupon, cart, now: now);
      expect(bogoEval.valid, isTrue);
      expect(bogoEval.discountAmount, 250.0);

      final tieredCoupon = CouponModel(
        id: 'c3',
        code: 'TIER',
        discountType: 'custom',
        customRuleMode: 'tiered',
        discountValue: 0,
        tieredRules: const [
          CouponTierRule(minSpend: 500, discountType: 'flat', discountValue: 80),
          CouponTierRule(minSpend: 1000, discountType: 'flat', discountValue: 250),
        ],
      );
      final tierEval = CouponEngine.evaluate(tieredCoupon, cart, now: now);
      expect(tierEval.valid, isTrue);
      expect(tierEval.discountAmount, 80.0);

      final qrBlockedCoupon = CouponModel(
        id: 'c4',
        code: 'POSONLY',
        discountType: 'flat',
        discountValue: 200,
        allowOnlineOrders: false,
      );
      final blockedEval = CouponEngine.evaluate(qrBlockedCoupon, cart, now: now);
      expect(blockedEval.valid, isFalse);
      expect(blockedEval.reasonCode, 'channel_blocked');

      final minSpendCoupon = CouponModel(
        id: 'c5',
        code: 'MEGA300',
        discountType: 'flat',
        discountValue: 300,
        minCartAmount: 1000,
      );

      final rec = CouponEngine.recommendOffers(
        [pctCoupon, bogoCoupon, tieredCoupon, qrBlockedCoupon, minSpendCoupon],
        cart,
        now: now,
      );
      expect(rec.bestOffer?.coupon.code, 'BOGO');
      expect(rec.eligibleOffers.length, 3);
      expect(rec.unlockableOffers.single.coupon.code, 'MEGA300');
      expect(rec.unlockableOffers.single.evaluation.amountNeededToUnlock, 300.0);
    });

    test('smartGenerateCode avoids collisions', () {
      final code = CouponEngine.smartGenerateCode(
        offerType: 'percentage',
        discountValue: 20,
        existingCodes: {'SAVE20', 'SAVE201'},
      );
      expect(code, 'SAVE202');
    });
  });

  group('CouponService Offline Caching & Fallback Tests', () {
    test('CouponService provides cachedCoupons list without throwing', () {
      final service = CouponService();
      expect(service.cachedCoupons, isA<List<CouponModel>>());
    });

    test('CouponService validateCoupon falls back gracefully when offline', () async {
      final service = CouponService();
      final res = await service.validateCoupon(code: 'TESTCODE', cartSubtotal: 500);
      expect(res.valid, isFalse);
      expect(res.message, isNotEmpty);
    });
  });

  group('CreateCouponWizardScreen Layout & 3-Step Flow Tests', () {
    testWidgets('Scaffold uses resizeToAvoidBottomInset: false and hides bottom bar on keyboard open', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844), viewInsets: EdgeInsets.zero),
            child: CreateCouponWizardScreen(onSaved: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.resizeToAvoidBottomInset, isFalse);
      expect(find.text('Select Offer Type'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);

      // Advance to Step 2 Details
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Offer Details'), findsOneWidget);

      // Simulate keyboard open
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844), viewInsets: EdgeInsets.only(bottom: 320)),
            child: CreateCouponWizardScreen(onSaved: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Back'), findsNothing);
    });

    testWidgets('Wizard navigates Select -> Details -> Settings cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CreateCouponWizardScreen(onSaved: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select Offer Type'), findsOneWidget);
      await tester.tap(find.text('Free Gift'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Offer Details'), findsOneWidget);
      expect(find.text('Validity'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Show in Profile'), findsOneWidget);
      expect(find.text('Display Position'), findsOneWidget);
      expect(find.text('Additional Settings'), findsOneWidget);
      expect(find.text('Allow on Online Orders'), findsOneWidget);
      expect(find.text('Allow on Table QR Orders'), findsOneWidget);
      expect(find.text('Create Coupon'), findsNWidgets(2)); // header + CTA button
    });

    testWidgets('Step 1 Select Offer Type fits cleanly in single non-scrollable screen with cartoon graphics', (tester) async {
      for (final size in [const Size(360, 640), const Size(390, 844)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: CreateCouponWizardScreen(onSaved: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.byType(OfferCartoonStorefrontGraphic), findsOneWidget);
        expect(find.byType(OfferCartoonTypeIcon), findsNWidgets(6));
        expect(find.text('Select Offer Type'), findsOneWidget);
        expect(find.text('Custom\nOffer'), findsOneWidget);
        expect(tester.getBottomRight(find.text('Next')).dy, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull);
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('CouponManagementScreen Redesigned Dashboard Tests', () {
    testWidgets('CouponManagementScreen renders Boost Your Sales hero and KPI tiles', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _EmptyCouponsAdapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      await tester.pumpWidget(
        const MaterialApp(
          home: CouponManagementScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coupons & Banners'), findsOneWidget);
      expect(find.text('Coupons & Offers'), findsOneWidget);
      expect(find.text('Profile Banners'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Scheduled'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
    });

    testWidgets('Hub, CreateCoupon, and CreateBanner render cleanly on 360x780 mobile', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _EmptyCouponsAdapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const CouponManagementScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Profile Banners'));
      await tester.pumpAndSettle();
      expect(find.text('Coupons & Banners'), findsOneWidget);
      expect(find.byType(OfferHeroSalesBanner), findsOneWidget);
      expect(find.text('Search banners by title or coupon...'), findsOneWidget);
      expect(find.text('Profile Banners'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Status filter chips stay on a single line and Create First Coupon sits comfortably above bottom on 360x780', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _EmptyCouponsAdapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: CouponManagementScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final allChip = find.text('All (0)');
      final activeChip = find.text('Active (0)');
      final scheduledChip = find.text('Scheduled (0)');
      final expiredChip = find.text('Expired (0)');

      expect(allChip, findsOneWidget);
      expect(activeChip, findsOneWidget);
      expect(scheduledChip, findsOneWidget);
      expect(expiredChip, findsOneWidget);

      final allY = tester.getCenter(allChip).dy;
      expect(tester.getCenter(activeChip).dy, closeTo(allY, 1.0));
      expect(tester.getCenter(scheduledChip).dy, closeTo(allY, 1.0));
      expect(tester.getCenter(expiredChip).dy, closeTo(allY, 1.0));

      final createBtn = find.text('Create First Coupon');
      expect(createBtn, findsOneWidget);
      expect(tester.getBottomLeft(createBtn).dy, lessThan(740));
      expect(tester.takeException(), isNull);
    });

    testWidgets('OfferHeroSalesBanner and HD OfferListIconBadge render on 340x780 mobile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: OfferThemeScope(
            child: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  OfferHeroSalesBanner(),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      OfferListIconBadge(offerType: 'percentage', size: 52),
                      SizedBox(width: 12),
                      OfferListIconBadge(offerType: 'free_gift', size: 52),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OfferHeroSalesBanner), findsOneWidget);
      expect(find.byType(OfferListIconBadge), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('Dropdown Visibility, Curved Boxes & Native Back Pop Tests', () {
    testWidgets('OfferCurvedDropdown stays white and legible even inside dark theme', (tester) async {
      String selected = 'online_order';
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: OfferThemeScope(
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: OfferCurvedDropdown<String>(
                  value: selected,
                  options: const [
                    OfferDropdownOption(value: 'online_order', label: 'Online Order'),
                    OfferDropdownOption(value: 'table_qr', label: 'Table QR Menu'),
                  ],
                  onChanged: (v) => selected = v ?? selected,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.dropdownColor, Colors.white);
      expect(dropdown.borderRadius, BorderRadius.circular(20));

      await tester.tap(find.text('Online Order'));
      await tester.pumpAndSettle();
      final menuOptionText = tester.widget<Text>(find.text('Table QR Menu').last);
      expect(menuOptionText.style?.color, OfferUiTokens.inkDark);
    });

    testWidgets('CreateCouponWizardScreen system back steps 2 -> 1 -> 0 -> pops route', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CreateCouponWizardScreen(onSaved: () {}),
                      ),
                    );
                  },
                  child: const Text('Open Coupon'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Coupon'));
      await tester.pumpAndSettle();
      expect(find.text('Select Offer Type'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Offer Details'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Show in Profile'), findsOneWidget);

      // System native back: Step 2 (Settings) -> Step 1 (Details)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Offer Details'), findsOneWidget);

      // System native back: Step 1 (Details) -> Step 0 (Select)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Select Offer Type'), findsOneWidget);

      // System native back: Step 0 -> pops back to caller without closing app
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open Coupon'), findsOneWidget);
    });

    testWidgets('CreateBannerWizardScreen 3-step flow and system back work without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CreateBannerWizardScreen(
                          availableCoupons: const [],
                          onSave: (_) {},
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Banner'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Banner'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Template'), findsOneWidget);
      expect(find.text('Create from Blank'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Banner Details'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Profile Preview'), findsOneWidget);
      expect(find.text('Publish'), findsNWidgets(2)); // Stepper label + CTA

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Banner Details'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Choose Template'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open Banner'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
