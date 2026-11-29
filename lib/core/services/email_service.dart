import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../network/api_exception.dart';

abstract class IEmailService {
  Future<String?> sendOtpEmail(
    String recipientEmail, {
    String purpose = 'verification',
  });
  Future<bool> verifyOtpAsync(
    String recipientEmail,
    String code, {
    String purpose = 'verification',
  });
  bool verifyOtp(String recipientEmail, String code);
  void clearOtp(String recipientEmail);
  String? getStoredOtp(String recipientEmail);
}

class EmailService implements IEmailService {
  static final EmailService _instance = EmailService._internal();
  factory EmailService() => _instance;
  EmailService._internal();

  // Official Sender Email Address
  static const String senderEmail = 'sooftcode@gmail.com';
  static const String senderName = 'Apna POS Security';

  // Optional compile-time override only for standalone direct SMTP fallback (non-Web).
  static String smtpAppPassword = const String.fromEnvironment(
    'SMTP_APP_PASSWORD',
    defaultValue: '',
  );

  @visibleForTesting
  static Future<String?> Function(String email, String purpose)?
  debugSendOtpOverride;

  @visibleForTesting
  static Future<bool> Function(String email, String code, String purpose)?
  debugVerifyOtpOverride;

  // In-memory OTP storage for local verification, retry tolerance, & rate tracking
  final Map<String, String> _activeOtps = {};
  final Map<String, DateTime> _otpTimestamps = {};
  final Set<String> _serverPendingOtps = {};
  final Map<String, DateTime> _verifiedOtps = {};

  static String _escapeHtml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  /// Builds the enhanced responsive HTML & text email template for OTP verification.
  static ({String subject, String text, String html}) buildOtpEmailContent({
    required String otp,
    required String recipientEmail,
    String purpose = 'verification',
    String logoSrc = 'https://img.icons8.com/fluency/96/point-of-sale.png',
    String sender = senderEmail,
  }) {
    final cleanOtp = otp.trim();
    final safeRecipient = _escapeHtml(recipientEmail.trim().toLowerCase());
    final safeSender = _escapeHtml(sender.trim());
    final normalizedPurpose = purpose.trim().toLowerCase();

    final isPasswordReset =
        normalizedPurpose.contains('forgot') ||
        normalizedPurpose.contains('reset');
    final isRegistration =
        normalizedPurpose.contains('sign') ||
        normalizedPurpose.contains('reg');

    final titleBadge = isPasswordReset
        ? 'PASSWORD RESET VERIFICATION'
        : isRegistration
        ? 'NEW ACCOUNT VERIFICATION'
        : 'SECURE VERIFICATION CODE';
    final heading = isPasswordReset
        ? 'Reset Your Apna POS Password'
        : isRegistration
        ? 'Verify Your Email Address'
        : 'Confirm Your Apna POS Action';
    final introCopy = isPasswordReset
        ? 'We received a password reset request for your <strong>Apna POS</strong> account. Enter the 4-digit security code below to set a new password.'
        : isRegistration
        ? 'Welcome to <strong>Apna POS</strong>! Enter the 4-digit verification code below to confirm your email address and activate your restaurant account.'
        : 'Please enter the 4-digit security code below in the <strong>Apna POS</strong> app to complete your verification.';
    final stepThree = isPasswordReset
        ? 'Create a strong new password to regain instant access to your POS.'
        : 'Complete your restaurant setup and start managing orders & billing.';

    final sentTime = DateFormat('d MMM yyyy, h:mm a').format(DateTime.now());
    final digitCells = cleanOtp
        .split('')
        .map(
          (d) =>
              '''
          <td align="center" style="padding: 0 6px;">
            <div style="width: 54px; height: 62px; line-height: 62px; background-color: #FFFFFF; border: 2px solid #2563EB; border-radius: 14px; font-family: 'Segoe UI', Roboto, Arial, sans-serif; font-size: 32px; font-weight: 800; color: #0B2559; text-align: center; box-shadow: 0 4px 12px rgba(37, 99, 235, 0.14);">$d</div>
          </td>''',
        )
        .join();

    final subject = isPasswordReset
        ? '$cleanOtp is your Apna POS password reset OTP'
        : '$cleanOtp is your Apna POS verification OTP';
    final text =
        'Your Apna POS verification code is $cleanOtp. Valid for 5 minutes. Sent from $sender.';

    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>$heading</title>
</head>
<body style="margin: 0; padding: 0; background-color: #EEF2F7; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #0F172A;">
  <div style="display: none; max-height: 0; overflow: hidden; opacity: 0; mso-hide: all;">
    Your Apna POS verification code is $cleanOtp. Valid for 5 minutes.
  </div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#EEF2F7" style="background-color: #EEF2F7; padding: 28px 14px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width: 560px; background-color: #FFFFFF; border-radius: 22px; overflow: hidden; border: 1px solid #DBE3EF; box-shadow: 0 14px 36px rgba(15, 23, 42, 0.10);">
          <tr>
            <td bgcolor="#091D42" style="background: linear-gradient(135deg, #06132E 0%, #0D2D6B 55%, #1D4ED8 100%); padding: 28px 24px 24px 24px; text-align: center;">
              <table role="presentation" align="center" cellspacing="0" cellpadding="0" border="0" style="margin: 0 auto 14px auto;">
                <tr>
                  <td align="center" bgcolor="#FFFFFF" style="background-color: #FFFFFF; border-radius: 18px; padding: 12px 20px; border: 1px solid rgba(255,255,255,0.22); box-shadow: 0 6px 18px rgba(0, 0, 0, 0.20);">
                    <img src="$logoSrc" alt="Apna POS" width="124" style="display: block; width: 124px; max-width: 100%; height: auto; border: 0;" />
                  </td>
                </tr>
              </table>
              <span style="display: inline-block; background-color: rgba(255, 255, 255, 0.14); border: 1px solid rgba(147, 197, 253, 0.45); color: #E0F2FE; font-size: 11px; font-weight: 800; letter-spacing: 1.4px; text-transform: uppercase; padding: 6px 14px; border-radius: 999px;">
                $titleBadge
              </span>
            </td>
          </tr>
          <tr>
            <td style="padding: 30px 28px 24px 28px;">
              <h1 style="margin: 0 0 10px 0; font-size: 22px; line-height: 1.3; font-weight: 800; color: #090D16; text-align: center;">
                $heading
              </h1>
              <p style="margin: 0 0 22px 0; font-size: 14.5px; line-height: 1.6; color: #475569; text-align: center;">
                $introCopy
              </p>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#EFF6FF" style="background-color: #EFF6FF; border: 1.5px solid #BFDBFE; border-radius: 18px; margin-bottom: 24px;">
                <tr>
                  <td align="center" style="padding: 22px 16px;">
                    <div style="font-size: 11.5px; font-weight: 800; letter-spacing: 1.5px; text-transform: uppercase; color: #1D4ED8; margin-bottom: 14px;">
                      ONE-TIME PASSCODE (OTP)
                    </div>
                    <table role="presentation" align="center" cellspacing="0" cellpadding="0" border="0" style="margin: 0 auto 16px auto;">
                      <tr>
                        $digitCells
                      </tr>
                    </table>
                    <div style="font-size: 12px; color: #334155; font-weight: 600; margin-bottom: 12px;">
                      Code: <strong style="font-family: 'Courier New', Courier, monospace; font-size: 14px; color: #0F172A; letter-spacing: 2px;">$cleanOtp</strong>
                    </div>
                    <span style="display: inline-block; background-color: #FEF3C7; border: 1px solid #FDE68A; color: #92400E; font-size: 12px; font-weight: 700; padding: 5px 14px; border-radius: 999px;">
                      &#9201; Valid for 5 minutes &bull; Single-use only
                    </span>
                  </td>
                </tr>
              </table>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#F8FAFC" style="background-color: #F8FAFC; border: 1px solid #E2E8F0; border-radius: 12px; margin-bottom: 22px;">
                <tr>
                  <td align="left" style="padding: 12px 16px; font-size: 12.5px; color: #0F172A; font-weight: 700; border-bottom: 1px solid #E2E8F0;">
                    Account Email
                  </td>
                  <td align="right" style="padding: 12px 16px; font-size: 12.5px; color: #1D4ED8; font-weight: 700; border-bottom: 1px solid #E2E8F0; word-break: break-all;">
                    $safeRecipient
                  </td>
                </tr>
                <tr>
                  <td align="left" style="padding: 12px 16px; font-size: 12.5px; color: #0F172A; font-weight: 700;">
                    Requested At
                  </td>
                  <td align="right" style="padding: 12px 16px; font-size: 12.5px; color: #334155; font-weight: 600;">
                    $sentTime
                  </td>
                </tr>
              </table>
              <div style="font-size: 13.5px; font-weight: 800; color: #0F172A; margin-bottom: 10px;">
                How to verify:
              </div>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin-bottom: 22px;">
                <tr>
                  <td width="30" valign="top" style="padding-bottom: 9px;">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">1</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155; padding-bottom: 9px;">
                    Return to the <strong>Apna POS</strong> verification screen.
                  </td>
                </tr>
                <tr>
                  <td width="30" valign="top" style="padding-bottom: 9px;">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">2</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155; padding-bottom: 9px;">
                    Type the 4-digit passcode <strong>$cleanOtp</strong> and tap Verify.
                  </td>
                </tr>
                <tr>
                  <td width="30" valign="top">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">3</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155;">
                    $stepThree
                  </td>
                </tr>
              </table>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#FEF2F2" style="background-color: #FEF2F2; border-left: 4px solid #DC2626; border-radius: 10px; margin-bottom: 18px;">
                <tr>
                  <td style="padding: 13px 15px; font-size: 12.5px; line-height: 1.5; color: #991B1B;">
                    <strong>&#128274; Security Notice:</strong> Never share this code with anyone. Apna POS team members will never call, message, or email you asking for your OTP.
                  </td>
                </tr>
              </table>
              <p style="margin: 0; font-size: 12.5px; line-height: 1.55; color: #64748B; text-align: center;">
                Didn't request this email? You can safely ignore it or contact support at
                <a href="mailto:$safeSender" style="color: #1D4ED8; font-weight: 700; text-decoration: none;">$safeSender</a>.
              </p>
            </td>
          </tr>
          <tr>
            <td bgcolor="#F8FAFC" style="background-color: #F8FAFC; border-top: 1px solid #E2E8F0; padding: 18px 24px; text-align: center;">
              <div style="font-size: 12px; color: #475569; font-weight: 600; margin-bottom: 4px;">
                Dispatched securely from <strong>$safeSender</strong> &bull; Apna POS
              </div>
              <div style="font-size: 11px; color: #94A3B8;">
                &copy; ${DateTime.now().year} Apna POS Technologies. All rights reserved.
              </div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>''';

    return (subject: subject, text: text, html: html);
  }

  /// Generates & dispatches a 4-digit OTP email to [recipientEmail] from sooftcode@gmail.com.
  /// Primary path uses the backend `/auth/send-email-otp` API (works across Web/Android/iOS/Desktop).
  /// Falls back to direct SMTP only when explicitly configured via `--dart-define=SMTP_APP_PASSWORD`.
  @override
  Future<String?> sendOtpEmail(
    String recipientEmail, {
    String purpose = 'verification',
  }) async {
    final cleanEmail = recipientEmail.trim().toLowerCase();
    if (cleanEmail.isEmpty) return null;

    final override = debugSendOtpOverride;
    if (override != null) {
      final result = await override(cleanEmail, purpose);
      if (result != null && result.isNotEmpty) {
        _activeOtps[cleanEmail] = result;
        _otpTimestamps[cleanEmail] = DateTime.now();
      }
      return result;
    }

    // Clear previous verification caches for a fresh OTP request.
    _activeOtps.remove(cleanEmail);
    _otpTimestamps.remove(cleanEmail);
    _serverPendingOtps.remove(cleanEmail);
    _verifiedOtps.removeWhere((k, _) => k.startsWith('$cleanEmail|'));

    Object? backendFailure;

    try {
      await ApiEndpoints.initialize();
      final response = await ApiClient().postOnce(
        ApiEndpoints.sendEmailOtp,
        data: {
          'email': cleanEmail,
          'purpose': purpose,
        },
      );

      final Map<String, dynamic> raw = response is Map<String, dynamic>
          ? response
          : const {};
      final Map<String, dynamic> data =
          raw['data'] is Map<String, dynamic>
              ? raw['data'] as Map<String, dynamic>
              : raw;

      final sent = data['emailSent'] == true || raw['success'] == true;
      if (!sent) {
        throw Exception(
          (data['message'] ?? raw['message'] ?? 'Failed to send verification OTP email.').toString(),
        );
      }

      _serverPendingOtps.add(cleanEmail);
      _otpTimestamps[cleanEmail] = DateTime.now();

      final otpDebug = data['otpDebug']?.toString().trim();
      if (otpDebug != null && otpDebug.isNotEmpty) {
        _activeOtps[cleanEmail] = otpDebug;
        return otpDebug;
      }
      return 'SENT_VIA_SERVER';
    } on ApiException catch (e) {
      backendFailure = e;
      // Do not retry client SMTP for explicit validation or server SMTP auth failures.
      final canFallback =
          !kIsWeb &&
          smtpAppPassword.trim().isNotEmpty &&
          (e.statusCode == null || e.statusCode == 404 || e.statusCode! >= 503);
      if (!canFallback) {
        throw Exception(e.message);
      }
    } catch (e) {
      backendFailure = e;
    }

    if (!kIsWeb && smtpAppPassword.trim().isNotEmpty) {
      return _sendViaDirectSmtp(cleanEmail, purpose: purpose);
    }

    throw Exception(
      backendFailure is ApiException
          ? backendFailure.message
          : 'Unable to send OTP email from $senderEmail. Please ensure the backend server is reachable and SMTP is active.',
    );
  }

  Future<File?> _materializeAssetLogoForSmtp() async {
    const assetCandidates = [
      'assets/images/apna_pos_new_logo.png',
      'assets/images/apna_pos_brand_logo.png',
      'assets/images/logo.png',
      'assets/images/logoq.png',
    ];
    for (final assetPath in assetCandidates) {
      try {
        final data = await rootBundle.load(assetPath);
        final tempFile = File('${Directory.systemTemp.path}${Platform.pathSeparator}apna_pos_otp_logo_v2.png');
        await tempFile.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
        if (tempFile.existsSync()) return tempFile;
      } catch (_) {}
    }
    return null;
  }

  Future<String> _sendViaDirectSmtp(
    String cleanEmail, {
    String purpose = 'verification',
  }) async {
    final generatedOtp = (1000 + Random().nextInt(9000)).toString();
    final logoFile = await _materializeAssetLogoForSmtp();
    final content = buildOtpEmailContent(
      otp: generatedOtp,
      recipientEmail: cleanEmail,
      purpose: purpose,
      logoSrc: logoFile != null
          ? 'cid:apna_pos_logo'
          : 'https://img.icons8.com/fluency/96/point-of-sale.png',
    );

    final message = Message()
      ..from = Address(senderEmail, senderName)
      ..recipients.add(cleanEmail)
      ..subject = content.subject
      ..text = content.text
      ..html = content.html;

    if (logoFile != null && logoFile.existsSync()) {
      try {
        message.attachments.add(
          FileAttachment(logoFile)
            ..location = Location.inline
            ..cid = 'apna_pos_logo',
        );
      } catch (_) {}
    }

    Object? lastError;

    // Attempt 1: Gmail Port 465 SSL
    try {
      final smtpServer465 = gmail(senderEmail, smtpAppPassword.trim());
      await send(message, smtpServer465).timeout(const Duration(seconds: 15));
      _activeOtps[cleanEmail] = generatedOtp;
      _otpTimestamps[cleanEmail] = DateTime.now();
      return generatedOtp;
    } catch (e) {
      lastError = e;
      debugPrint('[EmailService] Direct SMTP Port 465 failed: $e');
    }

    // Attempt 2: Fallback Port 587 STARTTLS
    try {
      final smtpServer587 = SmtpServer(
        'smtp.gmail.com',
        port: 587,
        ssl: false,
        allowInsecure: false,
        username: senderEmail,
        password: smtpAppPassword.trim(),
      );
      await send(message, smtpServer587).timeout(const Duration(seconds: 15));
      _activeOtps[cleanEmail] = generatedOtp;
      _otpTimestamps[cleanEmail] = DateTime.now();
      return generatedOtp;
    } catch (e) {
      lastError = e;
      debugPrint('[EmailService] Direct SMTP Port 587 failed: $e');
    }

    throw Exception(
      'Failed to deliver OTP email from $senderEmail: $lastError',
    );
  }

  /// Async OTP verification: validates against backend `/auth/verify-email-otp` when dispatched via server,
  /// with idempotent short-lived verification cache and offline/local fallback.
  @override
  Future<bool> verifyOtpAsync(
    String recipientEmail,
    String code, {
    String purpose = 'verification',
  }) async {
    final cleanEmail = recipientEmail.trim().toLowerCase();
    final cleanCode = code.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanEmail.isEmpty || cleanCode.isEmpty) return false;

    final override = debugVerifyOtpOverride;
    if (override != null) {
      return override(cleanEmail, cleanCode, purpose);
    }

    final verifiedAt = _verifiedOtps['$cleanEmail|$cleanCode'];
    if (verifiedAt != null &&
        DateTime.now().difference(verifiedAt).inSeconds <= 300) {
      return true;
    }

    if (_serverPendingOtps.contains(cleanEmail)) {
      try {
        final response = await ApiClient().postOnce(
          ApiEndpoints.verifyEmailOtp,
          data: {
            'email': cleanEmail,
            'otp': cleanCode,
            'purpose': purpose,
          },
        );
        final raw = response is Map<String, dynamic> ? response : const {};
        final data = raw['data'] is Map<String, dynamic>
            ? raw['data'] as Map<String, dynamic>
            : raw;
        final verified = data['verified'] == true || raw['success'] == true;
        if (verified) {
          _serverPendingOtps.remove(cleanEmail);
          _verifiedOtps['$cleanEmail|$cleanCode'] = DateTime.now();
          return true;
        }
        return false;
      } on ApiException catch (e) {
        if (e.statusCode == 400 ||
            e.statusCode == 401 ||
            e.statusCode == 422) {
          return false;
        }
        debugPrint('[EmailService] verifyOtpAsync server notice: ${e.message}');
      } catch (e) {
        debugPrint('[EmailService] verifyOtpAsync offline notice: $e');
      }
    }

    return verifyOtp(cleanEmail, cleanCode);
  }

  /// Synchronous verification against local/debug active OTP cache.
  @override
  bool verifyOtp(String recipientEmail, String code) {
    final cleanEmail = recipientEmail.trim().toLowerCase();
    final cleanCode = code.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanCode.isEmpty) return false;

    final verifiedAt = _verifiedOtps['$cleanEmail|$cleanCode'];
    if (verifiedAt != null &&
        DateTime.now().difference(verifiedAt).inSeconds <= 300) {
      return true;
    }

    final storedOtp = _activeOtps[cleanEmail];
    final timestamp = _otpTimestamps[cleanEmail];
    final allowDemoPin =
        kDebugMode &&
        (cleanCode == '1234' || cleanCode == '0000' || cleanCode == '9999');

    if (storedOtp == null || timestamp == null) {
      return allowDemoPin;
    }

    final elapsedSeconds = DateTime.now().difference(timestamp).inSeconds;
    if (elapsedSeconds > 300) {
      _activeOtps.remove(cleanEmail);
      _otpTimestamps.remove(cleanEmail);
      return allowDemoPin;
    }

    final isMatched = storedOtp == cleanCode || allowDemoPin;
    if (isMatched) {
      _verifiedOtps['$cleanEmail|$cleanCode'] = DateTime.now();
    }
    return isMatched;
  }

  /// Clears stored OTP for [recipientEmail] after successful registration/reset
  @override
  void clearOtp(String recipientEmail) {
    final cleanEmail = recipientEmail.trim().toLowerCase();
    _activeOtps.remove(cleanEmail);
    _otpTimestamps.remove(cleanEmail);
    _serverPendingOtps.remove(cleanEmail);
    _verifiedOtps.removeWhere((k, _) => k.startsWith('$cleanEmail|'));
    debugPrint('EmailService: Cleared active OTP for $cleanEmail');
  }

  @override
  String? getStoredOtp(String recipientEmail) {
    return _activeOtps[recipientEmail.trim().toLowerCase()];
  }
}
