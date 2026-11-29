import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/loyalty_program_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/services/loyalty_service.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/sound_service.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_dashboard.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_data.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_customers_screen.dart';
import 'package:apna_pos/features/campaign/screens/campaign_screen.dart';
import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/loyalty/screens/loyalty_landing_screen.dart';
import 'package:apna_pos/features/loyalty/screens/loyalty_program_details_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/campaign_test_fonts.dart';

class _DelayedHttpAdapter implements HttpClientAdapter {
  Completer<Map<String, dynamic>>? statusGate;
  Completer<Map<String, dynamic>>? loyaltyGate;
  var customerListRequests = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    dynamic payload = <String, dynamic>{};
    if (options.path.endsWith('/subscriptions/status')) {
      payload = statusGate != null
          ? await statusGate!.future
          : {'isActive': true, 'isSubscribed': true, 'status': 'active'};
    } else if (options.path.endsWith('/loyalty/programs')) {
      payload = loyaltyGate != null
          ? await loyaltyGate!.future
          : {
              'companyName': 'Pizza 47',
              'companyLogo': '',
              'dashboardMetrics': {
                'members': 2,
                'totalCashback': 250,
                'redemptions': 1,
                'revenue': 5000,
                'revenueGrowthPercent': 50,
              },
              'programs': <dynamic>[],
              'channels': <dynamic>[],
            };
    } else if (options.path.endsWith('/campaigns/mobile/options')) {
      payload = {
        'businessName': 'Pizza 47',
        'logoUrl': '',
        'products': <dynamic>[],
        'groups': <dynamic>[],
        'channels': <dynamic>[],
      };
    } else if (options.path.endsWith('/campaigns/mobile')) {
      payload = {
        'campaigns': <dynamic>[
          {
            '_id': 'camp_fast_1',
            'campaignId': 'camp_fast_1',
            'name': 'Weekend Instant Offer',
            'status': 'completed',
            'audience': {'recipientCount': 24},
            'channel': {'channelType': 'softcode_shared'},
            'template': {'category': 'MARKETING', 'body': 'Hi {{name}}'},
            'rewardDetails': {'rewardType': 'percentage', 'discountAmount': 10, 'campaignTitle': 'Weekend Instant Offer'},
            'couponSettings': {'couponCode': 'FAST10'},
            'stats': {'messagesSent': 24, 'read': 18},
            'createdAt': '2026-11-28T10:00:00Z',
          },
        ],
        'total': 1,
        'sent': 24,
        'read': 18,
      };
    } else if (options.path.contains('/customers')) {
      customerListRequests++;
      payload = {'customers': <dynamic>[], 'total': 0};
    } else if (options.path.contains('/groups')) {
      payload = <dynamic>[];
    }

    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': payload}),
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

  final db = DatabaseService();
  final dio = ApiClient().dio;
  late HttpClientAdapter previousAdapter;
  late List<Interceptor> previousInterceptors;
  late _DelayedHttpAdapter adapter;

  setUp(() async {
    SoundService.soundEnabled = false;
    LoyaltyService().clearBrandingCache();
    MobileCampaignApi.clearMemoryCache();
    SharedPreferences.setMockInitialValues({'auth_token': 'test_token_fast'});
    previousAdapter = dio.httpClientAdapter;
    previousInterceptors = List<Interceptor>.from(dio.interceptors);
    dio.interceptors.clear();
    adapter = _DelayedHttpAdapter();
    dio.httpClientAdapter = adapter;

    await db.init();
    db.currentUser = UserModel(
      id: 'owner_fast_01',
      name: 'Pizza Owner',
      email: 'owner@pizza47.in',
      phone: '9876543210',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'biz_fast_47',
    );
    db.restaurant = RestaurantModel(
      id: 'biz_fast_47',
      name: 'Speed Bistro',
      tagline: 'Fresh Bistro',
      phone: '9876543210',
      address: 'Main Road',
      cuisineType: 'Cafe',
      currencySymbol: '₹',
      taxRate: 5.0,
      billingType: 'GST',
    );
    await db.updateSubscriptionStatus(true);
  });

  tearDown(() async {
    dio.httpClientAdapter = previousAdapter;
    dio.interceptors
      ..clear()
      ..addAll(previousInterceptors);
    LoyaltyService().clearBrandingCache();
    MobileCampaignApi.clearMemoryCache();
    await db.updateSubscriptionStatus(false);
    db.currentUser = null;
    db.restaurant = null;
    NetworkService().dispose();
  });

  testWidgets('Loyalty and Campaign open immediately in MainLayout even when subscription status request is pending', (tester) async {
    adapter.statusGate = Completer<Map<String, dynamic>>();

    await tester.runAsync(() async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(const MaterialApp(home: MainLayout()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Click Loyalty in sidebar while subscription check never completes
      await tester.tap(find.byKey(const ValueKey('nav_item_8')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(LoyaltyLandingScreen), findsOneWidget);

      // Click Campaign immediately after
      await tester.tap(find.byKey(const ValueKey('nav_item_9')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CampaignScreen), findsOneWidget);
      expect(find.byType(MobileCampaignDashboard), findsOneWidget);
      // Customers tab stays deferred until explicitly opened
      expect(find.byType(MobileCustomersScreen), findsNothing);
      expect(adapter.customerListRequests, 0);
    });
  });

  testWidgets('LoyaltyLandingScreen hydrates persisted cached metrics immediately while fresh network call waits', (tester) async {
    LoyaltyService().clearBrandingCache();
    final cachedPayload = jsonEncode({
      'companyName': 'Speed Bistro',
      'companyLogo': '',
      'members': 2,
      'totalCashback': 310,
      'redemptions': 2,
      'revenue': 6400,
      'revenueGrowthPercent': 25,
      'programs': <dynamic>[],
    });
    SharedPreferences.setMockInitialValues({
      'auth_token': 'test_token_fast',
      'apna_pos_cached_loyalty_branding_${db.currentBusinessId}': cachedPayload,
    });
    adapter.loyaltyGate = Completer<Map<String, dynamic>>();

    await tester.runAsync(() async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      await tester.pumpWidget(
        const MaterialApp(home: LoyaltyLandingScreen(showHeader: false)),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.text('Loyalty Program'), findsOneWidget);
      expect(find.text('₹310'), findsOneWidget);
      expect(find.text('₹6,400'), findsOneWidget);
      expect(find.text('+25%'), findsOneWidget);
    });
  });

  testWidgets('LoyaltyProgramDetailsScreen renders dynamic cashback KPIs and opens customer name/number sheet on Total Customers tap', (tester) async {
    final program = LoyaltyProgramModel(
      id: 'prog_cb_dyn',
      type: LoyaltyType.cashback,
      title: 'Cashback on Every Order',
      description: 'Get 5% cashback on all orders',
      earningRule: 'Get 5% cashback on all orders',
      cashbackType: 'percentage',
      cashbackPercentage: 5,
      minimumOrder: 100,
      maximumCashback: 500,
      membersCount: 99,
      ordersCount: 99,
      cashbackGiven: 9999,
      isActive: true,
    );

    final dynamicPerformance = LoyaltyPerformanceModel(
      totalRevenue: 4500,
      cashbackMetrics: const CashbackMetricsModel(
        totalCustomers: 2,
        ordersCount: 3,
        cashbackGiven: 225,
        redemptionRate: 40.0,
        totalRevenue: 4500,
        revenueGrowthPercent: 50.0,
        avgRevenuePerRedemption: 2250,
        customers: [
          CashbackCustomerItemModel(
            name: 'Rahul Sharma',
            phone: '9911111111',
            cashbackEarned: 125,
            ordersCount: 2,
          ),
          CashbackCustomerItemModel(
            name: 'Priya Patel',
            phone: '+91 9922222222',
            cashbackEarned: 100,
            ordersCount: 1,
          ),
        ],
      ),
    );

    await tester.binding.setSurfaceSize(const Size(412, 915));
    await tester.pumpWidget(
      MaterialApp(
        home: LoyaltyProgramDetailsScreen(
          program: program,
          initialPerformance: dynamicPerformance,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('₹225'), findsOneWidget);
    expect(find.text('40.00%'), findsOneWidget);
    expect(find.text('₹4,500'), findsOneWidget);
    expect(find.text('↑ +50.0%'), findsOneWidget);
    expect(find.text('₹2,250'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cashback_kpi_total_customers')));
    await tester.pumpAndSettle();

    expect(find.text('Program Customers (2)'), findsOneWidget);
    expect(find.text('Rahul Sharma'), findsOneWidget);
    expect(find.text('9911111111'), findsOneWidget);
    expect(find.text('Priya Patel'), findsOneWidget);
    expect(find.text('+91 9922222222'), findsOneWidget);
    expect(find.text('2 orders'), findsOneWidget);
    expect(find.text('₹125 cashback'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LoyaltyProgramDetailsScreen displays exact zeros when selected period performance returns 0 (no stale fallback)', (tester) async {
    final program = LoyaltyProgramModel(
      id: 'prog_cb_zero',
      type: LoyaltyType.cashback,
      title: 'Cashback on Every Order',
      earningRule: 'Get 5% cashback on all orders',
      membersCount: 6,
      ordersCount: 19,
      cashbackGiven: 623,
      redemptionRate: 65.97,
      isActive: true,
    );

    const emptyPerformance = LoyaltyPerformanceModel(
      totalRevenue: 0,
      cashbackMetrics: CashbackMetricsModel(
        totalCustomers: 0,
        ordersCount: 0,
        cashbackGiven: 0,
        redemptionRate: 0,
        totalRevenue: 0,
        avgRevenuePerRedemption: 0,
        customers: [],
      ),
    );

    await tester.binding.setSurfaceSize(const Size(412, 915));
    await tester.pumpWidget(
      MaterialApp(
        home: LoyaltyProgramDetailsScreen(
          program: program,
          initialPerformance: emptyPerformance,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('19'), findsNothing);
    expect(find.text('₹623'), findsNothing);
    expect(find.text('65.97%'), findsNothing);
    expect(find.text('0.00%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cashback_kpi_total_customers')));
    await tester.pumpAndSettle();
    expect(find.text('Program Customers (0)'), findsOneWidget);
    expect(find.textContaining('No loyalty customers found'), findsOneWidget);
  });
}
