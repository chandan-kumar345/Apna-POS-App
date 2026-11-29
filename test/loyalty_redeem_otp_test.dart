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
  });
}
