import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/network/api_endpoints.dart';
import 'package:apna_pos/core/security/secure_storage_service.dart';
import 'package:apna_pos/core/services/loyalty_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/loyalty/widgets/loyalty_redemption_dialog.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LoyaltyRedemptionDialog OTP delivery failure & success handling', () {
    late InterceptorsWrapper mockInterceptor;
    late Future<void> Function(RequestOptions, RequestInterceptorHandler)
        onMockRequest;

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

      onMockRequest = (options, handler) async {
        if (options.path.contains('/loyalty/customer/')) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'success': true,
                'data': {
                  'customerPhone': '7838000511',
                  'customerName': 'Chand',
                  'pointsBalance': 0,
                  'cashbackBalance': 53,
                  'pointsName': 'Cashback',
                  'isProgramActive': true,
                  'hasActiveCashback': true,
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

      mockInterceptor = InterceptorsWrapper(
        onRequest: (options, handler) async {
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

    testWidgets(
      'surfaces Meta error and blocks transition to OTP entry step when WhatsApp dispatch fails',
      (tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        final baseHandler = onMockRequest;
        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/send-otp')) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 400,
                  data: {
                    'success': false,
                    'error': {
                      'code': '131042',
                      'message':
                          'Meta Payment / Funds Issue (Code 131042): WhatsApp paid template delivery is blocked due to missing funds or a billing issue.',
                    },
                  },
                ),
              ),
            );
            return;
          }
          await baseHandler(options, handler);
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LoyaltyRedemptionDialog(
                  customerPhone: '7838000511',
                  customerName: 'Chand',
                  currentOrderTotal: 300,
                  onDiscountApplied: (_, _, _) {},
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply Cashback'));
        await tester.pumpAndSettle();

        expect(find.text('Enter 4-Digit OTP'), findsNothing);
        expect(find.textContaining('Code 131042'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'guards legacy HTTP 200 responses where whatsappDispatched is false',
      (tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        final baseHandler = onMockRequest;
        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/send-otp')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'success': true,
                    'whatsappDispatched': false,
                    'whatsappError': 'Meta Rate Limit (Code 130429): Too many messages sent.',
                    'message': 'Verification OTP sent to customer mobile/WhatsApp',
                  },
                },
              ),
            );
            return;
          }
          await baseHandler(options, handler);
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LoyaltyRedemptionDialog(
                  customerPhone: '7838000511',
                  customerName: 'Chand',
                  currentOrderTotal: 300,
                  onDiscountApplied: (_, _, _) {},
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply Cashback'));
        await tester.pumpAndSettle();

        expect(find.text('Enter 4-Digit OTP'), findsNothing);
        expect(find.textContaining('Code 130429'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'advances to OTP entry step only when WhatsApp OTP dispatch succeeds',
      (tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        final baseHandler = onMockRequest;
        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/send-otp')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'success': true,
                    'whatsappDispatched': true,
                    'message': 'OTP sent to customer WhatsApp',
                  },
                },
              ),
            );
            return;
          }
          await baseHandler(options, handler);
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LoyaltyRedemptionDialog(
                  customerPhone: '7838000511',
                  customerName: 'Chand',
                  currentOrderTotal: 300,
                  onDiscountApplied: (_, _, _) {},
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply Cashback'));
        await tester.pumpAndSettle();

        expect(find.text('Enter 4-Digit OTP'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'opens instantly with initialLoyalty, supports 1-tap quick preset ₹50, and auto-verifies on 4th OTP digit',
      (tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        int customerLookupCount = 0;
        dynamic sentAmountToRedeem;
        int verifyCallCount = 0;
        String? verifiedOtp;
        double? appliedDiscount;
        String? appliedStageId;

        final baseHandler = onMockRequest;
        onMockRequest = (options, handler) async {
          if (options.path.contains('/loyalty/customer/')) {
            customerLookupCount++;
          }
          if (options.path.contains('/loyalty/send-otp')) {
            final body = options.data is Map
                ? options.data as Map
                : <String, dynamic>{};
            sentAmountToRedeem = body['amountToRedeem'];
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'success': true,
                    'whatsappDispatched': true,
                    'message': 'OTP sent to customer WhatsApp',
                  },
                },
              ),
            );
            return;
          }
          if (options.path.contains('/loyalty/verify-otp')) {
            verifyCallCount++;
            final body = options.data is Map
                ? options.data as Map
                : <String, dynamic>{};
            verifiedOtp = body['otp']?.toString();
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'verified': true,
                    'isCashback': true,
                    'discountAmount': 50.0,
                    'stageId': 'cashback_custom',
                  },
                },
              ),
            );
            return;
          }
          await baseHandler(options, handler);
        };

        LoyaltyService().applyRealtimeCustomerLoyaltyUpdate({
          'customerPhone': '7838000511',
          'customerName': 'Chand',
          'pointsBalance': 0,
          'cashbackBalance': 53,
          'pointsName': 'Cashback',
          'isProgramActive': true,
          'hasActiveCashback': true,
        });
        final seeded = LoyaltyService().getCachedCustomerLoyalty('7838000511');
        expect(seeded, isNotNull);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () {
                      LoyaltyRedemptionDialog.show(
                        ctx,
                        customerPhone: '7838000511',
                        customerName: 'Chand',
                        currentOrderTotal: 300,
                        initialLoyalty: seeded,
                        onDiscountApplied: (discount, stageId, _) {
                          appliedDiscount = discount;
                          appliedStageId = stageId;
                        },
                      );
                    },
                    child: const Text('Open Redeem'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Redeem'));
        await tester.pump();
        // initialLoyalty shows cached balance & presets immediately with no loading spinner or blocking lookup
        expect(find.text('Loading balance...'), findsNothing);
        final chip50 = find.text('₹50');
        expect(chip50, findsOneWidget);
        expect(find.text('Max (₹53)'), findsOneWidget);
        expect(customerLookupCount, 0);

        // Wait for open animation + silent refresh; 1-tap quick preset chip selects ₹50 instead of default max ₹53
        await tester.pumpAndSettle();
        await tester.tap(chip50);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Apply Cashback'));
        await tester.pumpAndSettle();

        expect(sentAmountToRedeem, 50);
        expect(find.text('Enter 4-Digit OTP'), findsOneWidget);

        // Entering the 4th OTP digit triggers automatic verification and closes sheet
        await tester.enterText(find.byType(TextField).last, '4821');
        await tester.pumpAndSettle();

        expect(verifyCallCount, 1);
        expect(verifiedOtp, '4821');
        expect(appliedDiscount, 50.0);
        expect(appliedStageId, 'cashback_custom');
        expect(find.text('Enter 4-Digit OTP'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
