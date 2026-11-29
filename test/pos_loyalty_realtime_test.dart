import 'dart:async';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/loyalty_program_model.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/network/api_endpoints.dart';
import 'package:apna_pos/core/security/secure_storage_service.dart';
import 'package:apna_pos/core/services/loyalty_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/loyalty/screens/create_loyalty_program_screen.dart';
import 'package:apna_pos/features/loyalty/widgets/loyalty_redemption_dialog.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Loyalty fast load, caching, and realtime Cart L section tests', () {
    late InterceptorsWrapper mockInterceptor;
    late Future<void> Function(RequestOptions, RequestInterceptorHandler)
    onMockRequest;
    final List<RequestOptions> recordedRequests = [];

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({'SEC_KEY_AT_V1': 'test-token'});
      await SecureStorageService().saveAccessToken('test-token');
      await ApiEndpoints.setCustomBaseUrl('http://localhost:5000');
      await DatabaseService().init();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({'SEC_KEY_AT_V1': 'test-token'});
      await SecureStorageService().saveAccessToken('test-token');
      await ApiEndpoints.setCustomBaseUrl('http://localhost:5000');
      LoyaltyService().clearCustomerLoyaltyCache();
      recordedRequests.clear();

      onMockRequest = (options, handler) async {
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {'success': true, 'data': {}},
          ),
        );
      };

      mockInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) async {
          recordedRequests.add(options);
          await onMockRequest(options, handler);
        },
      );

      ApiClient().dio.interceptors.insert(0, mockInterceptor);
    });

    tearDown(() async {
      SocketService().disconnect();
      ApiClient().dio.interceptors.remove(mockInterceptor);
      LoyaltyService().clearCustomerLoyaltyCache();
      await ApiEndpoints.resetBaseUrl();
    });

    test(
      'LoyaltyService normalizes phones, deduplicates in-flight lookups, caches persistently, and broadcasts realtime updates',
      () async {
        final service = LoyaltyService();
        int customerFetchCount = 0;

        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/customer/')) {
            customerFetchCount++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'customerPhone': '9709593705',
                    'customerName': 'Chandan',
                    'pointsBalance': 140,
                    'cashbackBalance': 45,
                    'pointsName': 'Pts',
                    'isProgramActive': true,
                    'hasActiveCashback': true,
                  },
                },
              ),
            );
            return;
          }

          if (options.path == ApiEndpoints.loyaltyRedeem) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'success': true,
                    'remainingBalance': 110,
                    'remainingCashbackBalance': 15,
                  },
                },
              ),
            );
            return;
          }

          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'data': {}},
            ),
          );
        };

        final streamed = <CustomerLoyaltyModel>[];
        final sub = service.customerLoyaltyUpdates.listen(streamed.add);
        addTearDown(sub.cancel);

        // Concurrent calls with different phone formats share 1 network call
        final results = await Future.wait([
          service.getCustomerLoyaltyFast('+91 9709593705', forceRefresh: true),
          service.getCustomerLoyaltyFast('9709593705', forceRefresh: true),
        ]);

        expect(customerFetchCount, 1);
        expect(results[0]?.pointsBalance, 0);
        expect(results[1]?.cashbackBalance, 45);
        expect(
          service.getCachedCustomerLoyalty('919709593705')?.cashbackBalance,
          45,
        );

        // Persistent prefs fallback works even after clearing memory cache
        service.clearCustomerLoyaltyCache();
        final restored = await service.loadCachedCustomerLoyalty(
          '+919709593705',
        );
        expect(restored?.pointsBalance, 0);
        expect(restored?.cashbackBalance, 45);

        // Real-time socket update broadcasts instantaneously (cashback only; pointsBalance forced to 0)
        service.applyRealtimeCustomerLoyaltyUpdate({
          'customerPhone': '+91 9709593705',
          'pointsBalance': 210,
          'cashbackBalance': 60,
          'pointsName': 'Pts',
        });

        await Future<void>.delayed(Duration.zero);
        expect(streamed.last.pointsBalance, 0);
        expect(streamed.last.cashbackBalance, 60);

        // Redeem API updates cached & streamed cashback balances cleanly
        final redeemData = await service.redeemLoyaltyPoints(
          phone: '9709593705',
          stageId: 'cashback_custom',
          discountAmount: 30,
          pointsToRedeem: 30,
          orderNumber: 'ORD-101',
        );
        expect(redeemData?['remainingCashbackBalance'], 15);
        await Future<void>.delayed(Duration.zero);
        expect(
          service.getCachedCustomerLoyalty('9709593705')?.pointsBalance,
          0,
        );
        expect(streamed.last.cashbackBalance, 15);
      },
    );

    testWidgets(
      'LoyaltyRedemptionDialog opens instantaneously with cached balance without blocking spinner and updates when server sync completes',
      (tester) async {
        tester.view.physicalSize = const Size(480, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        final serverCompleter = Completer<Map<String, dynamic>>();
        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/customer/')) {
            final freshData = await serverCompleter.future;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': freshData},
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'data': {}},
            ),
          );
        };

        LoyaltyService().applyRealtimeCustomerLoyaltyUpdate({
          'customerPhone': '9709593705',
          'customerName': 'Riya',
          'pointsBalance': 140,
          'cashbackBalance': 55,
          'pointsName': 'Pts',
          'hasActiveCashback': true,
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LoyaltyRedemptionDialog(
                customerPhone: '9709593705',
                customerName: 'Riya',
                currentOrderTotal: 200,
                onDiscountApplied: (_, _, _) {},
              ),
            ),
          ),
        );

        // Immediately on frame 1 (BEFORE serverCompleter completes), cached cashback is shown with zero blocking skeleton or points!
        await tester.pump();
        expect(find.text('Loading balance...'), findsNothing);
        expect(find.text('₹55.00'), findsWidgets);
        expect(find.textContaining('Pts Balance'), findsNothing);
        expect(find.textContaining('pts'), findsNothing);
        expect(find.text('Apply Cashback'), findsOneWidget);

        // Complete background server refresh with updated cashback balances
        serverCompleter.complete({
          'customerPhone': '9709593705',
          'customerName': 'Riya',
          'pointsBalance': 165,
          'cashbackBalance': 75,
          'pointsName': 'Pts',
          'isProgramActive': true,
          'hasActiveCashback': true,
        });
        await tester.pumpAndSettle();

        expect(find.text('₹75.00'), findsWidgets);
        expect(find.textContaining('Pts Balance'), findsNothing);
      },
    );

    testWidgets(
      'PosRegisterScreen Desktop Cart L section shows customer loyalty points in real time',
      (tester) async {
        Map<String, dynamic> serverLoyalty = {
          'customerPhone': '9876543210',
          'customerName': 'Aarav',
          'pointsBalance': 120,
          'cashbackBalance': 40,
          'pointsName': 'Pts',
          'isProgramActive': true,
          'hasActiveCashback': true,
        };

        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/customer/')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': serverLoyalty},
              ),
            );
            return;
          }
          if (options.path == ApiEndpoints.loyaltyConfig) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'programName': 'Pizza 47',
                    'isActive': true,
                    'status': 'active',
                  },
                },
              ),
            );
            return;
          }
          if (options.path == ApiEndpoints.loyaltyPrograms) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'companyName': 'Pizza 47',
                    'programs': [],
                  },
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'data': {}},
            ),
          );
        };

        final db = DatabaseService();
        db.menuItems
          ..clear()
          ..add(
            MenuItemModel(
              id: 'item_chai',
              productId: 'prod_chai',
              name: 'Special Chai',
              description: 'Hot chai',
              price: 50.0,
              category: 'Beverages',
              itemType: 'veg',
              isAvailable: true,
            ),
          );
        db.categories
          ..clear()
          ..add('Beverages');
        db.orders.clear();
        db.currentUser = UserModel(
          id: 'owner_01',
          name: 'Owner',
          email: 'owner@apnapos.com',
          phone: '9999999999',
          role: 'Owner',
          pin: '1234',
          restaurantId: 'rest_01',
        );
        db.restaurant = RestaurantModel(
          id: 'rest_01',
          name: 'Pizza 47',
          tagline: 'Fresh',
          phone: '9876543210',
          address: 'Main Road',
          cuisineType: 'Pizza',
          currencySymbol: '₹',
          billingType: 'Non-GST',
          posViewMode: 'with_image',
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        try {
          await tester.pumpWidget(const MaterialApp(home: PosRegisterScreen()));
          await tester.pump(const Duration(milliseconds: 300));

          expect(find.text('Loyalty'), findsOneWidget);

          await tester.tap(find.text('Enter customer name'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          await tester.enterText(
            find.widgetWithText(TextField, 'Enter Mobile Number'),
            '9876543210',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Enter Name (Optional)'),
            'Aarav',
          );
          await tester.tap(find.text('Save Customer'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          // Shows only cashback balance cleanly in Desktop L section (no points/pts)
          expect(find.text('₹40'), findsOneWidget);
          expect(find.textContaining('pts'), findsNothing);

          // Realtime socket/service update pushes new cashback without closing cart
          serverLoyalty = {
            ...serverLoyalty,
            'pointsBalance': 185,
            'cashbackBalance': 0,
            'hasActiveCashback': false,
          };
          LoyaltyService().applyRealtimeCustomerLoyaltyUpdate(serverLoyalty);
          await tester.pump();

          expect(find.text('₹0'), findsOneWidget);
          expect(find.textContaining('pts'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'PosRegisterScreen Mobile Cart L section shows customer cashback in real time without points',
      (tester) async {
        Map<String, dynamic> serverLoyalty = {
          'customerPhone': '9876543210',
          'customerName': 'Aarav',
          'pointsBalance': 185,
          'cashbackBalance': 0,
          'pointsName': 'Pts',
          'isProgramActive': true,
          'hasActiveCashback': false,
        };

        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/customer/')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': serverLoyalty},
              ),
            );
            return;
          }
          if (options.path == ApiEndpoints.loyaltyConfig) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'programName': 'Pizza 47',
                    'isActive': true,
                    'status': 'active',
                  },
                },
              ),
            );
            return;
          }
          if (options.path == ApiEndpoints.loyaltyPrograms) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'companyName': 'Pizza 47',
                    'programs': [],
                  },
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'data': {}},
            ),
          );
        };

        final db = DatabaseService();
        db.menuItems
          ..clear()
          ..add(
            MenuItemModel(
              id: 'item_chai',
              productId: 'prod_chai',
              name: 'Special Chai',
              description: 'Hot chai',
              price: 50.0,
              category: 'Beverages',
              itemType: 'veg',
              isAvailable: true,
            ),
          );
        db.categories
          ..clear()
          ..add('Beverages');
        db.orders.clear();

        tester.view.physicalSize = const Size(400, 850);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        await tester.pumpWidget(const MaterialApp(home: PosRegisterScreen()));
        await tester.pump(const Duration(milliseconds: 300));

        // Add item and open mobile cart sheet
        await tester.tap(find.text('Special Chai').first);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byIcon(Icons.shopping_cart_rounded).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        await tester.tap(find.text('Add Customer'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.enterText(
          find.widgetWithText(TextField, 'Enter Mobile Number'),
          '9876543210',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Enter Name (Optional)'),
          'Aarav',
        );
        await tester.tap(find.text('Save Customer'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('₹0'), findsOneWidget);
        expect(find.textContaining('pts'), findsNothing);

        // Realtime update while Mobile Cart sheet is open refreshes open L badge with cashback only
        serverLoyalty = {
          ...serverLoyalty,
          'pointsBalance': 250,
          'cashbackBalance': 90,
          'hasActiveCashback': true,
        };
        LoyaltyService().applyRealtimeCustomerLoyaltyUpdate(serverLoyalty);
        await tester.pump();

        expect(find.text('₹90'), findsOneWidget);
        expect(find.textContaining('pts'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CreateLoyaltyProgramScreen excludes Points option and keeps Cashback creation intact',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(480, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        try {
          await tester.pumpWidget(
            const MaterialApp(home: CreateLoyaltyProgramScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Program type'), findsOneWidget);
          expect(find.text('Cashback'), findsOneWidget);
          expect(find.text('Discount'), findsOneWidget);
          expect(find.text('Rewards'), findsOneWidget);
          expect(find.text('Points'), findsNothing);
          expect(find.text('Percentage Cashback (%)'), findsOneWidget);
          expect(find.text('Fixed Cashback (₹)'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });
}
