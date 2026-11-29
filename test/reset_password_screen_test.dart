import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/network/api_endpoints.dart';
import 'package:apna_pos/core/services/email_service.dart';
import 'package:apna_pos/features/auth/forgot_password_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Redesigned Reset Password screen & dialog tests', () {
    late InterceptorsWrapper mockInterceptor;
    late Future<void> Function(RequestOptions, RequestInterceptorHandler)
        onMockRequest;
    final List<RequestOptions> recordedRequests = [];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await ApiEndpoints.setCustomBaseUrl('http://localhost:5000');
      EmailService.debugSendOtpOverride = null;
      EmailService.debugVerifyOtpOverride = null;
      recordedRequests.clear();

      onMockRequest = (options, handler) async {
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: <String, dynamic>{
              'success': true,
              'data': <String, dynamic>{},
            },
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
      ApiClient().dio.interceptors.remove(mockInterceptor);
      EmailService.debugSendOtpOverride = null;
      EmailService.debugVerifyOtpOverride = null;
      EmailService().clearOtp('owner@example.com');
      await ApiEndpoints.resetBaseUrl();
    });

    testWidgets(
      'ForgotPasswordScreen renders mockup layout on compact mobile (360x780) and updates live password strength meter',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        await tester.pumpWidget(
          const MaterialApp(
            home: ForgotPasswordScreen(initialEmail: 'owner@example.com'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Reset Password'), findsNWidgets(3));
        expect(find.text('Registered Email Address'), findsOneWidget);
        expect(find.text('4-Digit OTP Code'), findsOneWidget);
        expect(find.text('New Password'), findsOneWidget);
        expect(find.text('Confirm New Password'), findsOneWidget);
        expect(find.text('Cancel & Back to Sign In'), findsOneWidget);

        final newPassField = find.widgetWithText(TextField, 'Enter new password');
        await tester.ensureVisible(newPassField);

        await tester.enterText(newPassField, 'abc');
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == 'Password strength: Weak',
          ),
          findsOneWidget,
        );

        await tester.enterText(newPassField, 'Abcdef12');
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == 'Password strength: Medium',
          ),
          findsOneWidget,
        );

        await tester.enterText(newPassField, 'StrongPass@1');
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == 'Password strength: Strong',
          ),
          findsOneWidget,
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ForgotPasswordScreen sends OTP, validates confirmation mismatch, and resets password',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        EmailService.debugSendOtpOverride = (String recipientEmail, String purpose) async => '4829';

        EmailService.debugVerifyOtpOverride = (String email, String otp, String purpose) async =>
            otp == '4829';

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const ForgotPasswordScreen(
                            initialEmail: 'owner@example.com',
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Reset'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Reset'));
        await tester.pumpAndSettle();

        // Tap refresh/send OTP button
        await tester.tap(find.byTooltip('Send OTP'));
        await tester.pumpAndSettle();

        expect(find.text('OTP code sent to owner@example.com'), findsOneWidget);
        expect(find.text('45s'), findsOneWidget);

        await tester.enterText(find.widgetWithText(TextField, '1 2 3 4'), '4829');
        await tester.enterText(
          find.widgetWithText(TextField, 'Enter new password'),
          'StrongPass@1',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Re-enter new password'),
          'Different@1',
        );

        final submitButton = find.widgetWithText(InkWell, 'Reset Password');
        await tester.ensureVisible(submitButton);
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        expect(
          find.text('Passwords do not match. Please re-enter confirm password.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.widgetWithText(TextField, 'Re-enter new password'),
          'StrongPass@1',
        );
        await tester.ensureVisible(submitButton);
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        expect(
          recordedRequests.any((r) => r.path.contains('/auth/reset-password')),
          isTrue,
        );
        expect(find.text('Open Reset'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ForgotPasswordDialog renders cleanly on desktop viewport (1280x800) with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        addTearDown(() => tester.view.resetDevicePixelRatio());

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Center(
                child: ForgotPasswordDialog(initialEmail: 'owner@example.com'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Close'), findsOneWidget);
        expect(find.text('Reset Password'), findsNWidgets(2));
        expect(find.text('Cancel & Back to Sign In'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
