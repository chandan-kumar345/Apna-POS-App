import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/network/api_endpoints.dart';
import 'package:apna_pos/core/services/email_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EmailService OTP template & dispatch flow', () {
    late EmailService emailService;
    late InterceptorsWrapper mockInterceptor;
    late Future<void> Function(RequestOptions, RequestInterceptorHandler)
    onMockRequest;
    final List<RequestOptions> recordedRequests = [];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await ApiEndpoints.setCustomBaseUrl('http://localhost:5000');

      emailService = EmailService();
      EmailService.debugSendOtpOverride = null;
      EmailService.debugVerifyOtpOverride = null;
      recordedRequests.clear();

      onMockRequest = (options, handler) async {
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {'success': true},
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
      emailService.clearOtp('owner@example.com');
      emailService.clearOtp('reset@example.com');
      emailService.clearOtp('fail@example.com');
      await ApiEndpoints.resetBaseUrl();
    });

    test(
      'buildOtpEmailContent builds signup template with split digits and escaped recipient',
      () {
        final content = EmailService.buildOtpEmailContent(
          otp: '4829',
          recipientEmail: '<script>owner</script>@example.com',
          purpose: 'signup',
          logoSrc: 'cid:apna_pos_logo',
        );

        expect(content.subject, '4829 is your Apna POS verification OTP');
        expect(content.text, contains('4829'));
        expect(content.text, contains('sooftcode@gmail.com'));
        expect(content.html, contains('NEW ACCOUNT VERIFICATION'));
        expect(content.html, contains('Verify Your Email Address'));
        expect(content.html, contains('cid:apna_pos_logo'));
        expect(
          content.html,
          contains('&lt;script&gt;owner&lt;/script&gt;@example.com'),
        );
        expect(content.html, isNot(contains('<script>owner</script>')));
        expect(content.html, contains('>4<'));
        expect(content.html, contains('>8<'));
        expect(content.html, contains('>2<'));
        expect(content.html, contains('>9<'));
      },
    );

    test(
      'buildOtpEmailContent customizes password reset headings and copy',
      () {
        final content = EmailService.buildOtpEmailContent(
          otp: '7391',
          recipientEmail: 'reset@example.com',
          purpose: 'forgot_password',
        );

        expect(
          content.subject,
          '7391 is your Apna POS password reset OTP',
        );
        expect(content.html, contains('PASSWORD RESET VERIFICATION'));
        expect(content.html, contains('Reset Your Apna POS Password'));
        expect(
          content.html,
          contains('Create a strong new password to regain instant access'),
        );
      },
    );

    test(
      'sendOtpEmail dispatches via /auth/send-email-otp and verifyOtpAsync validates + caches verification',
      () async {
        onMockRequest = (options, handler) async {
          if (options.path == ApiEndpoints.sendEmailOtp) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'success': true,
                    'emailSent': true,
                    'email': 'owner@example.com',
                    'sender': 'sooftcode@gmail.com',
                  },
                },
              ),
            );
            return;
          }

          if (options.path == ApiEndpoints.verifyEmailOtp) {
            final body = Map<String, dynamic>.from(options.data as Map);
            if (body['otp'] == '5678') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'success': true,
                    'data': {
                      'success': true,
                      'verified': true,
                      'email': 'owner@example.com',
                    },
                  },
                ),
              );
              return;
            }

            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  statusCode: 401,
                  data: {
                    'success': false,
                    'error': {
                      'code': 'INVALID_OTP',
                      'message': 'The OTP you entered is incorrect.',
                    },
                  },
                ),
              ),
            );
            return;
          }

          handler.resolve(Response(requestOptions: options, statusCode: 200));
        };

        final sendResult = await emailService.sendOtpEmail(
          'Owner@Example.com',
          purpose: 'signup',
        );
        expect(sendResult, 'SENT_VIA_SERVER');
        expect(recordedRequests.length, 1);
        expect(recordedRequests.first.path, ApiEndpoints.sendEmailOtp);
        expect(recordedRequests.first.data, {
          'email': 'owner@example.com',
          'purpose': 'signup',
        });

        // Incorrect code returns false cleanly on HTTP 401
        final wrongValid = await emailService.verifyOtpAsync(
          'owner@example.com',
          '4444',
          purpose: 'signup',
        );
        expect(wrongValid, isFalse);

        // Correct code verifies on server
        final rightValid = await emailService.verifyOtpAsync(
          'owner@example.com',
          '5678',
          purpose: 'signup',
        );
        expect(rightValid, isTrue);
        expect(recordedRequests.length, 3);

        // Subsequent retry with verified code uses idempotent local verification cache
        final retryValid = await emailService.verifyOtpAsync(
          'owner@example.com',
          '5678',
          purpose: 'signup',
        );
        expect(retryValid, isTrue);
        expect(recordedRequests.length, 3);

        // clearOtp wipes the verification cache
        emailService.clearOtp('owner@example.com');
        expect(emailService.verifyOtp('owner@example.com', '5678'), isFalse);
      },
    );

    test(
      'sendOtpEmail throws real delivery error on HTTP 502 instead of faking success',
      () async {
        onMockRequest = (options, handler) async {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 502,
                data: {
                  'success': false,
                  'emailSent': false,
                  'message': 'SMTP Auth failed for sooftcode@gmail.com',
                  'error': {
                    'code': 'EMAIL_OTP_DISPATCH_FAILED',
                    'message': 'SMTP Auth failed for sooftcode@gmail.com',
                  },
                },
              ),
            ),
          );
        };

        await expectLater(
          () => emailService.sendOtpEmail(
            'fail@example.com',
            purpose: 'forgot_password',
          ),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('SMTP Auth failed for sooftcode@gmail.com'),
            ),
          ),
        );
      },
    );
  });
}
