import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/coupon_model.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/services/coupon_service.dart';
import 'package:apna_pos/core/utils/order_calculator.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';

class _ConnectionErrorAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      message: 'Simulated offline connection error',
    );
  }
}

class _Offline503Adapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'success': false, 'message': 'Server offline'}),
      503,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

class _FeedbackOffersAdapter extends _Offline503Adapter {
  final phones = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body,
      Future<void>? cancel) async {
    if (!options.path.contains('/coupons')) return super.fetch(options, body, cancel);
    final coupon = {
      'id': 'feedback-id', 'code': 'FB-ABC123', 'discountType': 'flat',
      'discountValue': 25, 'isActive': true, 'feedbackOnly': true,
      'eligibleCustomerPhone': '919876543210', 'rewardSource': 'feedback',
    };
    final validate = options.path.endsWith('/validate');
    if (!validate) phones.add(options.queryParameters['posPhone']?.toString() ?? 'missing');
    // Intentionally return the same offer even for the wrong number to exercise the UI guard.
    return ResponseBody.fromString(jsonEncode({
      'success': true,
      'data': validate
          ? {'valid': options.data['customerPhone'] == '9876543210',
             'discountAmount': 25, 'coupon': coupon}
          : {'coupons': [coupon]},
    }), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }
}

class _ServerNotFoundAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    if (options.path.contains('/coupons/validate')) {
      return ResponseBody.fromString(
        jsonEncode({
          'success': false,
          'message': 'Coupon not found or inactive for this business.',
          'data': {
            'valid': false,
            'campaignManaged': false,
            'message': 'Coupon not found or inactive for this business.',
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {
          'coupons': <dynamic>[],
          'pagination': {'total': 0, 'page': 1, 'totalPages': 1},
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OrderCalculator & CouponService Created Coupon Application', () {
    test('OrderCalculator parses percentage & FLAT strings and respects allowHeuristicCouponFallback', () {
      expect(OrderCalculator.parsePromoDiscountPercent('10%'), 10.0);
      expect(OrderCalculator.parsePromoDiscountPercent('15.5 %'), 15.5);

      final item = MenuItemModel(
        id: 'm1',
        productId: 'p1',
        name: 'Paneer Tikka',
        description: 'Grilled cottage cheese',
        price: 500,
        category: 'Starters',
        itemType: 'veg',
      );
      final cart = [CartItemModel(item: item, quantity: 1)];

      final flatCalc = OrderCalculator.calculate(
        items: cart,
        defaultTaxRate: 0,
        appliedCoupon: 'FLAT200',
      );
      expect(flatCalc.orderDiscount, 200.0);

      final blockedCalc = OrderCalculator.calculate(
        items: cart,
        defaultTaxRate: 0,
        appliedCoupon: 'SAVE20',
        manualDiscountOverride: 0.0,
        allowHeuristicCouponFallback: false,
      );
      expect(blockedCalc.orderDiscount, 0.0);
    });

    test('CouponService saves created coupon offline on connection error and validates it locally', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _ConnectionErrorAdapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      final service = CouponService();
      final created = await service.createCoupon(
        CouponModel(
          id: '',
          code: 'DIWALI50',
          title: 'Diwali Flat 50',
          discountType: 'flat',
          discountValue: 50,
          minCartAmount: 200,
          startDate: DateTime.now().subtract(const Duration(hours: 1)),
          endDate: DateTime.now().add(const Duration(days: 10)),
        ),
      );

      expect(created.id, startsWith('local_'));
      expect(service.cachedCoupons.any((c) => c.code == 'DIWALI50'), isTrue);

      final res = await service.validateCoupon(
        code: 'DIWALI50',
        cartSubtotal: 400,
        orderType: 'dineIn',
        channel: 'pos',
      );
      expect(res.valid, isTrue);
      expect(res.code, 'DIWALI50');
      expect(res.discountAmount, 50.0);
    });

    test('CouponService validates and lists local created coupons even when online backend lacks them', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _ConnectionErrorAdapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      final service = CouponService();
      await service.createCoupon(
        CouponModel(
          id: '',
          code: 'LOCALBOGO',
          title: 'Local Special Flat 75',
          discountType: 'flat',
          discountValue: 75,
          minCartAmount: 0,
          startDate: DateTime.now().subtract(const Duration(hours: 1)),
          endDate: DateTime.now().add(const Duration(days: 5)),
        ),
      );

      // Simulate reconnecting to backend that doesn't yet have the local coupon
      dio.httpClientAdapter = _ServerNotFoundAdapter();

      final list = await service.getCoupons(status: 'active', limit: 20);
      expect(list.coupons.any((c) => c.code == 'LOCALBOGO'), isTrue);

      final valRes = await service.validateCoupon(
        code: 'LOCALBOGO',
        cartSubtotal: 300,
        orderType: 'dineIn',
        channel: 'pos',
      );
      expect(valRes.valid, isTrue);
      expect(valRes.discountAmount, 75.0);
    });
  });

  group('POS Extra Screen Coupon Application Widget Flow', () {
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
        name: 'Apna Kitchen',
        tagline: 'Fresh',
        phone: '9876543210',
        address: 'Shop 1',
        cuisineType: 'Indian',
        currencySymbol: '₹',
        billingType: 'Non-GST',
        posViewMode: 'with_image',
      );

      db.categories.add('Mains');
      db.menuItems.add(
        MenuItemModel(
          id: 'item_pizza',
          productId: 'prod_pizza',
          name: 'Farmhouse Pizza',
          description: 'Loaded vegetable pizza',
          price: 400.0,
          category: 'Mains',
          itemType: 'veg',
          isAvailable: true,
        ),
      );
    });

    for (final phone in ['9876543210', '9876543211', '']) {
      testWidgets('Extra isolates feedback reward for phone "$phone"', (tester) async {
        final dio = ApiClient().dio;
        final original = dio.httpClientAdapter;
        final adapter = _FeedbackOffersAdapter();
        dio.httpClientAdapter = adapter;
        addTearDown(() => dio.httpClientAdapter = original);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final table = phone.isEmpty ? 'T-93' : phone.endsWith('1') ? 'T-92' : 'T-91';
        db.setLiveCustomerInfo(table, name: 'Test', phone: phone);
        await tester.pumpWidget(MaterialApp(home: PosRegisterScreen(initialTable: table)));
        Future<void> advance() async {
          await tester.pump();
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
          await tester.pump(const Duration(seconds: 1));
        }
        await advance();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Add').first);
        await advance();
        await tester.tap(find.text('View Cart'));
        await advance();
        final extras = find.text("Extra's");
        await tester.ensureVisible(extras);
        await tester.tap(extras);
        await advance();
        await advance();
        expect(adapter.phones, contains(phone));
        final chip = find.textContaining('FB-ABC123');
        expect(CouponService().cachedCoupons.any((c) => c.code == 'FB-ABC123'), isFalse);
        if (phone != '9876543210') {
          expect(chip, findsNothing);
          return;
        }
        expect(chip, findsOneWidget);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await advance();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
        await advance();
        expect(find.text('- ₹25.00'), findsOneWidget);
        expect(find.text('₹375.00'), findsOneWidget);
      });
    }

    testWidgets(
      'Applies typed coupon, chip coupon, Done auto-apply, dynamic re-evaluation, and shows inline error in Extra dialog',
      timeout: const Timeout(Duration(seconds: 20)),
      (tester) async {
      final dio = ApiClient().dio;
      final originalAdapter = dio.httpClientAdapter;
      dio.httpClientAdapter = _Offline503Adapter();
      addTearDown(() => dio.httpClientAdapter = originalAdapter);

      final service = CouponService();
      await tester.runAsync(() async {
        await service.createCoupon(
          CouponModel(
            id: '',
            code: 'DIWALIFLAT',
            title: 'Diwali 50 Off',
            discountType: 'flat',
            discountValue: 50,
            minCartAmount: 0,
            startDate: DateTime.now().subtract(const Duration(hours: 1)),
            endDate: DateTime.now().add(const Duration(days: 7)),
          ),
        );
        await service.createCoupon(
          CouponModel(
            id: '',
            code: 'MYCOUP',
            title: '20% up to 100',
            discountType: 'percentage',
            discountValue: 20,
            maxDiscountAmount: 100,
            minCartAmount: 0,
            startDate: DateTime.now().subtract(const Duration(hours: 1)),
            endDate: DateTime.now().add(const Duration(days: 7)),
          ),
        );
        await service.createCoupon(
          CouponModel(
            id: '',
            code: 'FIRST15',
            title: '15% Off Uncapped',
            discountType: 'percentage',
            discountValue: 15,
            minCartAmount: 0,
            startDate: DateTime.now().subtract(const Duration(hours: 1)),
            endDate: DateTime.now().add(const Duration(days: 7)),
          ),
        );
        await service.createCoupon(
          CouponModel(
            id: '',
            code: 'BIGORDER',
            title: 'Min 1000 Off 100',
            discountType: 'flat',
            discountValue: 100,
            minCartAmount: 1000,
            startDate: DateTime.now().subtract(const Duration(hours: 1)),
            endDate: DateTime.now().add(const Duration(days: 7)),
          ),
        );
      });

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: PosRegisterScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      Future<void> pumpAsyncAction([Duration wait = const Duration(milliseconds: 40)]) async {
        await tester.runAsync(() => Future<void>.delayed(wait));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      // Add Farmhouse Pizza (₹400) to cart
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('View Cart'), findsOneWidget);

      await tester.tap(find.text('View Cart'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await pumpAsyncAction();

      // 1. Open Extra's dialog -> type created coupon DIWALIFLAT -> click Apply -> click Done
      final extrasBtn = find.text("Extra's");
      await tester.ensureVisible(extrasBtn);
      await tester.tap(extrasBtn);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await pumpAsyncAction();
      expect(find.text('Have a Coupon?'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'SAVE50'), 'DIWALIFLAT');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply').last);
      await pumpAsyncAction();

      expect(find.text('Coupon: DIWALIFLAT'), findsOneWidget);
      expect(find.textContaining('applied!'), findsWidgets);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
      await pumpAsyncAction();

      expect(find.text('Discount (DIWALIFLAT):'), findsOneWidget);
      expect(find.text('- ₹50.00'), findsOneWidget);
      expect(find.text('₹350.00'), findsOneWidget);

      // 2. Re-open Extra's -> tap MYCOUP chip (20% of ₹400 = ₹80) -> Done
      await tester.tap(find.textContaining("Extra's"));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await pumpAsyncAction();

      final myCoupChip = find.textContaining('MYCOUP');
      await tester.ensureVisible(myCoupChip.first);
      await tester.tap(myCoupChip.first);
      await pumpAsyncAction();
      expect(find.text('Coupon: MYCOUP'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
      await pumpAsyncAction();

      expect(find.textContaining('Discount (MYCOUP'), findsOneWidget);
      expect(find.text('- ₹80.00'), findsOneWidget);
      expect(find.text('₹320.00'), findsOneWidget);

      // Increment quantity in cart (subtotal ₹400 -> ₹800), verify MYCOUP re-evaluates & caps at ₹100
      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('- ₹100.00'), findsOneWidget);
      expect(find.text('₹700.00'), findsOneWidget);

      // 3. Re-open Extra's -> test inline error on BIGORDER (min ₹1000) -> then type FIRST15 & tap Done directly
      await tester.tap(find.textContaining("Extra's"));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await pumpAsyncAction();

      await tester.enterText(find.widgetWithText(TextField, 'SAVE50'), 'BIGORDER');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Apply').last);
      await pumpAsyncAction();

      // Stays open with inline error banner and keeps previous MYCOUP
      expect(find.textContaining('unlock BIGORDER'), findsOneWidget);
      expect(find.text('Coupon: MYCOUP'), findsOneWidget);

      // Type pure-percentage code FIRST15 (15% of ₹800 = ₹120) and tap Done directly without clicking Apply
      await tester.enterText(find.widgetWithText(TextField, 'SAVE50'), 'FIRST15');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
      await pumpAsyncAction();

      expect(find.textContaining('FIRST15'), findsWidgets);
      expect(find.text('- ₹120.00'), findsOneWidget);
      expect(find.text('₹680.00'), findsOneWidget);
    });
  });
}
