import 'dart:convert';
import 'dart:typed_data';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/payment_settings_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/network/api_exception.dart';
import 'package:apna_pos/features/orders/order_detail_sheet.dart';
import 'package:apna_pos/features/orders/orders_screen.dart';
import 'package:apna_pos/features/settings/payment_settings_screen.dart';
import 'package:apna_pos/features/storefront/models/customer_storefront_flow_models.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/services/customer_storefront_api_service.dart';
import 'package:apna_pos/features/storefront/widgets/storefront_upi_dialog.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/campaign_test_fonts.dart';

class _UpiFlowMockAdapter implements HttpClientAdapter {
  int verifyAttempt = 0;
  final List<Map<String, dynamic>> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final path = options.uri.path;
    final raw = options.data;
    final parsed = raw is String && raw.isNotEmpty
        ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
        : (raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{});
    requests.add({'method': options.method, 'path': path, 'data': parsed});

    if (path.endsWith('/upi-checkout')) {
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'status': 'pending',
            'checkoutId': '65a123456789012345678901',
            'checkoutToken': List.filled(64, 'a').join(),
            'gateway': 'paytm',
            'amountPaise': 52500,
            'upiId': 'vendorstore@ybl',
            'gatewayVpa': 'paytmqr281005@paytm',
            'paymentUri':
                'upi://pay?pa=paytmqr281005@paytm&pn=Royal&tr=SF65a&am=525.00&cu=INR',
            'expiresAt': DateTime.now()
                .add(const Duration(minutes: 10))
                .toUtc()
                .toIso8601String(),
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    if (path.endsWith('/verify')) {
      verifyAttempt++;
      if (verifyAttempt == 1) {
        return ResponseBody.fromString(
          jsonEncode({
            'data': {'status': 'pending'},
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'status': 'paid',
            'receipt': {
              'orderId': '65a123456789012345678901',
              'orderNumber': 'ONL-VERIFIED-1',
              'businessId': '63b123456789012345678901',
              'status': 'pending',
              'subtotal': 500,
              'taxAmount': 25,
              'deliveryCharge': 0,
              'discountAmount': 0,
              'totalAmount': 525,
              'paymentMethod': 'UPI',
              'paymentStatus': 'paid',
              'isPaid': true,
              'createdAt': DateTime.now().toUtc().toIso8601String(),
            },
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    if (path.endsWith('/payment-settings/paytm') && options.method == 'POST') {
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'connected': true,
            'provider': 'paytm',
            'environment': parsed['environment'] ?? 'production',
            'midMasked': 'PAYT***456',
            'upiId': parsed['upiId'] ?? 'vendorstore@ybl',
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    return ResponseBody.fromString(
      jsonEncode({'data': {}}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadCampaignTestFonts);

  final dio = ApiClient().dio;
  final db = DatabaseService();
  late HttpClientAdapter originalAdapter;
  late List<Interceptor> originalInterceptors;
  late _UpiFlowMockAdapter mockAdapter;

  final restaurant = RestaurantModel(
    id: '63b123456789012345678901',
    name: 'Royal Biryani',
    slug: 'royal-biryani',
    tagline: 'Fresh',
    phone: '+91 9709593705',
    address: 'Sector 15',
    cuisineType: 'Indian',
    currencySymbol: '₹',
    upiId: 'vendorstore@ybl',
    paymentSettings: const PaymentSettingsModel(
      configured: true,
      activeScope: 'profile',
      profile: ChannelPaymentConfig(
        payAtStoreEnabled: false,
        onlinePaymentEnabled: true,
        gatewayType: 'upi',
        upiId: 'vendorstore@ybl',
      ),
    ),
  );

  final menuItem = MenuItemModel(
    id: '64a123456789012345678901',
    name: 'Dum Biryani',
    category: 'Main',
    price: 500,
    description: 'Rich biryani',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await db.init();
    await db.updateRestaurantProfile(restaurant);
    db.orders = [];
    db.currentUser = null;
    originalAdapter = dio.httpClientAdapter;
    originalInterceptors = List<Interceptor>.from(dio.interceptors);
    dio.interceptors.clear();
    mockAdapter = _UpiFlowMockAdapter();
    dio.httpClientAdapter = mockAdapter;
  });

  tearDown(() {
    dio.httpClientAdapter = originalAdapter;
    dio.interceptors
      ..clear()
      ..addAll(originalInterceptors);
  });

  group('Storefront UPI verification & My Orders Complete Paid flow', () {
    testWidgets(
      'payAndPlaceUpiOrder verifies UPI via StorefrontUpiDialog before saving PAID order and creates nothing when cancelled',
      (tester) async {
        final service = CustomerStorefrontApiService();
        late BuildContext capturedContext;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) {
                capturedContext = ctx;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );

        final cart = [
          StorefrontCartItem(uid: 'u1', item: menuItem, quantity: 1),
        ];
        const customer = CustomerProfileModel(
          id: 'cust1',
          phone: '9876543210',
          name: 'Aarav',
        );
        const addr = CustomerAddressModel(
          id: 'addr1',
          label: 'Home',
          fullAddress: 'B-12 Sector 15',
          isDefault: true,
        );

        // 1. Cancel dialog -> throws UPI_CANCELLED & creates zero orders
        final cancelFuture = service.payAndPlaceUpiOrder(
          restaurant: restaurant,
          customer: customer,
          selectedAddress: addr,
          cartItems: cart,
          subtotal: 500,
          deliveryFee: 0,
          tax: 25,
          grandTotal: 525,
          presentUpi: StorefrontUpiDialog.presenter(capturedContext),
        );
        final cancelExpectation = expectLater(
          cancelFuture,
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'UPI_CANCELLED'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Pay ₹525.00 via UPI'), findsOneWidget);
        expect(find.text('vendorstore@ybl'), findsOneWidget);
        expect(find.text('Open UPI App'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await cancelExpectation;
        expect(db.orders, isEmpty);

        // 2. Verify pending then paid -> saves PAID order
        mockAdapter.verifyAttempt = 0;
        final payFuture = service.payAndPlaceUpiOrder(
          restaurant: restaurant,
          customer: customer,
          selectedAddress: addr,
          cartItems: cart,
          subtotal: 500,
          deliveryFee: 0,
          tax: 25,
          grandTotal: 525,
          presentUpi: StorefrontUpiDialog.presenter(capturedContext),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Verify Payment'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Waiting for payment confirmation...'), findsOneWidget);
        expect(db.orders, isEmpty);

        await tester.tap(find.text('Verify Payment'));
        await tester.pumpAndSettle();

        final tracking = await payFuture;
        expect(tracking, isNotNull);
        expect(tracking!.paymentStatus, 'Paid');
        expect(tracking.orderNumber, 'ONL-VERIFIED-1');
        expect(db.orders.length, 1);
        expect(db.orders.first.isPaid, isTrue);
        expect(db.orders.first.paymentStatus, 'paid');
        expect(db.orders.first.paymentMethod, 'UPI');
      },
    );

    testWidgets(
      'OrdersScreen shows PAID badge + Complete Paid (without Settle) for paid orders, and keeps Settle for unpaid orders',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final nowIso = DateTime.now().toIso8601String();
        final paidOrder = OrderModel(
          id: 'ord_paid_1',
          orderNumber: 'ONL-PAID-101',
          items: [CartItemModel(item: menuItem, quantity: 1)],
          orderType: OrderType.delivery,
          status: OrderStatus.ready,
          subtotal: 500,
          taxAmount: 25,
          totalAmount: 525,
          paymentMethod: 'UPI',
          paymentStatus: 'paid',
          isPaid: true,
          customerName: 'Aarav',
          customerPhone: '9876543210',
          orderSource: 'storefront',
          createdAt: nowIso,
        );
        final unpaidOrder = OrderModel(
          id: 'ord_unpaid_2',
          orderNumber: 'ONL-COD-102',
          items: [CartItemModel(item: menuItem, quantity: 1)],
          orderType: OrderType.delivery,
          status: OrderStatus.ready,
          subtotal: 500,
          taxAmount: 25,
          totalAmount: 525,
          paymentMethod: 'Cash on Delivery',
          paymentStatus: 'pending',
          isPaid: false,
          customerName: 'Riya',
          customerPhone: '9811122233',
          orderSource: 'storefront',
          createdAt: nowIso,
        );
        db.orders = [paidOrder, unpaidOrder];

        await tester.pumpWidget(
          const MaterialApp(home: OrdersScreen()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Delivery').first);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Ready').first);
        await tester.pumpAndSettle();

        expect(find.text('PAID'), findsOneWidget);
        expect(find.text('UNPAID'), findsOneWidget);
        expect(find.text('Complete Paid'), findsOneWidget);
        expect(find.text('Settle'), findsOneWidget);

        // Tap Complete Paid -> marks paid order Completed directly with payment metadata preserved
        await tester.tap(find.text('Complete Paid'));
        await tester.pumpAndSettle();

        final completed = db.orders.firstWhere((o) => o.id == 'ord_paid_1');
        expect(completed.status, OrderStatus.completed);
        expect(completed.isPaid, isTrue);
        expect(completed.paymentStatus, 'paid');
        expect(completed.paymentMethod, 'UPI');
      },
    );

    testWidgets(
      'OrderDetailSheet shows Complete Paid instead of Settle / Pay when order isPaid == true',
      (tester) async {
        final nowIso = DateTime.now().toIso8601String();
        final paidReadyOrder = OrderModel(
          id: 'ord_sheet_paid',
          orderNumber: 'ONL-SHEET-1',
          items: [CartItemModel(item: menuItem, quantity: 1)],
          orderType: OrderType.delivery,
          status: OrderStatus.ready,
          subtotal: 500,
          taxAmount: 25,
          totalAmount: 525,
          paymentMethod: 'UPI',
          paymentStatus: 'paid',
          isPaid: true,
          createdAt: nowIso,
        );
        db.orders = [paidReadyOrder];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderDetailSheet(
                key: const ValueKey('paid-detail-sheet'),
                initialOrder: paidReadyOrder,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Complete Paid'), findsOneWidget);
        expect(find.text('Settle / Pay'), findsNothing);

        final unpaidReadyOrder = paidReadyOrder.copyWith(
          id: 'ord_sheet_unpaid',
          orderNumber: 'ONL-SHEET-2',
          isPaid: false,
          paymentStatus: 'pending',
          paymentMethod: 'Cash on Delivery',
        );
        db.orders = [unpaidReadyOrder];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderDetailSheet(
                key: const ValueKey('unpaid-detail-sheet'),
                initialOrder: unpaidReadyOrder,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Settle / Pay'), findsOneWidget);
        expect(find.text('Complete Paid'), findsNothing);
      },
    );

    testWidgets(
      'PaymentSettingsScreen Paytm dialog renders crisp light UI with zero overflow even under dark MaterialApp theme on 360x780',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: PaymentSettingsScreen(
              onFetchSettings: () async => db.restaurant!,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('payment_paytm_connect_pill')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('payment_paytm_connect_pill')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Connect Paytm UPI (0% MDR)'), findsOneWidget);
        expect(find.text('Vendor UPI ID *'), findsOneWidget);
        expect(find.text('Paytm MID *'), findsOneWidget);
        expect(find.text('16-char Merchant Key *'), findsOneWidget);
        expect(find.text('Gateway Environment'), findsOneWidget);
        expect(find.text('Production (Live)'), findsOneWidget);
        expect(find.text('Staging (Test)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Verify TextField text color is dark ink (#0F172A), never washed-out white
        final upiField = tester.widget<TextField>(
          find.byKey(const ValueKey('paytm_connect_upi_input')),
        );
        expect(upiField.style?.color, const Color(0xFF0F172A));

        await tester.tap(find.text('Staging (Test)'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byKey(const ValueKey('paytm_connect_upi_input')),
          'vendorstore@ybl',
        );
        await tester.enterText(
          find.byKey(const ValueKey('paytm_connect_mid_input')),
          'PAYTMMID123456',
        );
        await tester.enterText(
          find.byKey(const ValueKey('paytm_connect_key_input')),
          '0123456789abcdef',
        );
        await tester.tap(find.byKey(const ValueKey('paytm_connect_submit_btn')));
        await tester.pumpAndSettle();

        expect(
          mockAdapter.requests.any((r) => r['path'].toString().endsWith('/payment-settings/paytm')),
          isTrue,
        );
        expect(find.text('Paytm OK'), findsOneWidget);
      },
    );
  });
}
