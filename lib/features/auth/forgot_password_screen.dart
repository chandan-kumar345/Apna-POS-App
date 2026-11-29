import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/email_service.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/form_validators.dart';

/// Helper function to display the Forgot Password dialog as a responsive popup modal.
Future<void> showForgotPasswordDialog(
  BuildContext context, {
  String? initialEmail,
  ValueChanged<String>? onPasswordResetSuccess,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: const Color(0xFF0F172A).withValues(alpha: 0.45),
    builder: (ctx) => ForgotPasswordDialog(
      initialEmail: initialEmail,
      onPasswordResetSuccess: onPasswordResetSuccess,
    ),
  );
}

/// Responsive Modal Dialog for Reset Password.
class ForgotPasswordDialog extends StatelessWidget {
  final String? initialEmail;
  final ValueChanged<String>? onPasswordResetSuccess;

  const ForgotPasswordDialog({
    super.key,
    this.initialEmail,
    this.onPasswordResetSuccess,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 450),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: _ResetPasswordFormCard(
            initialEmail: initialEmail,
            showCloseButton: true,
            onPasswordResetSuccess: (email) {
              onPasswordResetSuccess?.call(email);
              Navigator.pop(context);
            },
          ),
        ),
      ),
    );
  }
}

/// Standalone Full-Screen Reset Password Page (responsive across mobile, tablet, web & desktop).
class ForgotPasswordScreen extends StatelessWidget {
  final String? initialEmail;

  const ForgotPasswordScreen({super.key, this.initialEmail});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FF),
      body: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ResetPasswordBackgroundPainter(),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Minimal top bar matching mockup: circular back button + bold title
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Material(
                        color: Colors.white.withValues(alpha: 0.92),
                        shape: const CircleBorder(),
                        elevation: 2,
                        shadowColor: const Color(0xFF4F46E5).withValues(alpha: 0.14),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFE2E8F0).withValues(alpha: 0.9),
                              ),
                            ),
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              size: 19,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Text(
                          'Reset Password',
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.w800,
                            fontSize: 20,
                            letterSpacing: -0.35,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),

                // Centered Hero Card
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 34).clamp(0.0, double.infinity),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 430),
                              child: _ResetPasswordFormCard(
                                initialEmail: initialEmail,
                                showCloseButton: false,
                                onPasswordResetSuccess: (email) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Password updated successfully! Please sign in.'),
                                      backgroundColor: Color(0xFF051C48),
                                    ),
                                  );
                                  Navigator.pop(context, email);
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResetPasswordFormCard extends StatefulWidget {
  final String? initialEmail;
  final bool showCloseButton;
  final ValueChanged<String> onPasswordResetSuccess;

  const _ResetPasswordFormCard({
    this.initialEmail,
    required this.showCloseButton,
    required this.onPasswordResetSuccess,
  });

  @override
  State<_ResetPasswordFormCard> createState() => _ResetPasswordFormCardState();
}

class _ResetPasswordFormCardState extends State<_ResetPasswordFormCard> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController = TextEditingController();

  final FocusNode _emailFocus = FocusNode();
  final FocusNode _otpFocus = FocusNode();
  final FocusNode _newPasswordFocus = FocusNode();
  final FocusNode _confirmPasswordFocus = FocusNode();

  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  bool _isSendingOtp = false;
  bool _otpSent = false;
  String? _errorMessage;
  String? _successMessage;

  Timer? _resendTimer;
  int _resendCountdown = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialEmail != null && widget.initialEmail!.trim().isNotEmpty) {
      _emailController.text = widget.initialEmail!.trim();
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _emailFocus.dispose();
    _otpFocus.dispose();
    _newPasswordFocus.dispose();
    _confirmPasswordFocus.dispose();
    super.dispose();
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() {
      _resendCountdown = 45;
    });
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendCountdown <= 1) {
        timer.cancel();
        if (mounted) {
          setState(() => _resendCountdown = 0);
        }
      } else if (mounted) {
        setState(() => _resendCountdown--);
      }
    });
  }

  Future<void> _handleSendOtp() async {
    final email = _emailController.text.trim().toLowerCase();
    final emailErr = FormValidators.validateEmail(email);
    if (emailErr != null) {
      setState(() {
        _errorMessage = emailErr;
        _successMessage = null;
      });
      return;
    }

    setState(() {
      _isSendingOtp = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      await EmailService().sendOtpEmail(email, purpose: 'forgot_password');
      if (!mounted) return;

      setState(() {
        _isSendingOtp = false;
        _otpSent = true;
        _successMessage = 'OTP code sent to $email';
      });
      _startResendTimer();
      _otpFocus.requestFocus();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSendingOtp = false;
          _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        });
      }
    }
  }

  Future<void> _handleResetPassword() async {
    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });

    final email = _emailController.text.trim().toLowerCase();
    final otp = _otpController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final newPassword = _newPasswordController.text.trim();
    final confirmPassword = _confirmPasswordController.text.trim();

    final emailErr = FormValidators.validateEmail(email);
    if (emailErr != null) {
      setState(() => _errorMessage = emailErr);
      return;
    }

    if (otp.length < 4) {
      setState(() => _errorMessage = 'Please enter the complete 4-digit OTP code.');
      return;
    }

    final isOtpValid = await EmailService().verifyOtpAsync(
      email,
      otp,
      purpose: 'forgot_password',
    );
    if (!isOtpValid) {
      setState(() => _errorMessage = 'Invalid or expired OTP code. Please check your email or tap Resend.');
      return;
    }

    final passErr = FormValidators.validatePassword(newPassword);
    if (passErr != null) {
      setState(() => _errorMessage = passErr);
      return;
    }

    if (newPassword != confirmPassword) {
      setState(() => _errorMessage = 'Passwords do not match. Please re-enter confirm password.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      await AuthService().resetPassword(email, newPassword);
      EmailService().clearOtp(email);

      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _successMessage = 'Password updated successfully!';
      });

      widget.onPasswordResetSuccess(email);
    } catch (e) {
      final errStr = e.toString().replaceAll('Exception:', '').trim();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = errStr;
        });
      }
    }
  }

  _PasswordStrengthInfo _evaluatePasswordStrength(String password) {
    if (password.isEmpty) {
      return const _PasswordStrengthInfo(
        segments: 0,
        label: '—',
        color: Color(0xFF94A3B8),
      );
    }

    int score = 0;
    if (password.length >= 8) score++;
    if (password.contains(RegExp(r'[a-z]')) && password.contains(RegExp(r'[A-Z]'))) score++;
    if (password.contains(RegExp(r'[0-9]'))) score++;
    if (password.contains(RegExp(r'''[@$!%*?&#^()_+\-=\[\]{};:'",.<>\/|`~]'''))) score++;

    if (password.length < 6 || score <= 1) {
      return const _PasswordStrengthInfo(
        segments: 1,
        label: 'Weak',
        color: Color(0xFFEF4444),
      );
    }
    if (FormValidators.validatePassword(password) == null) {
      return const _PasswordStrengthInfo(
        segments: 4,
        label: 'Strong',
        color: Color(0xFF059669),
      );
    }
    if (score >= 3 || password.length >= 8) {
      return const _PasswordStrengthInfo(
        segments: 2,
        label: 'Medium',
        color: Color(0xFF7C3AED),
      );
    }
    return const _PasswordStrengthInfo(
      segments: 1,
      label: 'Weak',
      color: Color(0xFFEF4444),
    );
  }

  Widget _buildFieldLabel({required Widget icon, required String text}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
                letterSpacing: -0.1,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _buildInputDecoration({
    required String hintText,
    required Widget prefixIcon,
    Widget? suffixIcon,
    TextStyle? hintStyle,
  }) {
    const borderSide = BorderSide(color: Color(0xFFDCE4F7), width: 1.15);
    return InputDecoration(
      hintText: hintText,
      hintStyle: hintStyle ??
          const TextStyle(
            color: Color(0xFF8E9BB0),
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
          ),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xFFF6F8FE),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: borderSide,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: borderSide,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.6),
      ),
    );
  }

  Widget _buildStatusBanner({required bool isError, required String message}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isError ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: isError ? const Color(0xFFEF4444) : const Color(0xFF16A34A),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: isError ? const Color(0xFFB91C1C) : const Color(0xFF15803D),
                fontSize: 12,
                fontWeight: isError ? FontWeight.w500 : FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpPrefixPill() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        widthFactor: 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: const Color(0xFF334155), width: 1.3),
          ),
          child: const Text(
            '123',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF334155),
              height: 1.1,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Frosted Glassmorphic White Card
        Container(
          margin: const EdgeInsets.only(top: 46),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: const Color(0xFFE7EEFF),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.11),
                blurRadius: 34,
                spreadRadius: 0,
                offset: const Offset(0, 16),
              ),
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(22, 56, 22, 24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Centered Heading + Subtitle matching mockup
                const Center(
                  child: Text(
                    'Reset Password',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.45,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Center(
                  child: Text(
                    'Enter your email and OTP to create a new password\nfor your account.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                      height: 1.4,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                if (_errorMessage != null)
                  _buildStatusBanner(isError: true, message: _errorMessage!),
                if (_successMessage != null)
                  _buildStatusBanner(isError: false, message: _successMessage!),

                // 1. Registered Email Address + Square Refresh / Send OTP Button
                _buildFieldLabel(
                  icon: const Icon(Icons.mail_outline_rounded, size: 16, color: Color(0xFF1E293B)),
                  text: 'Registered Email Address',
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _emailController,
                        focusNode: _emailFocus,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: _buildInputDecoration(
                          hintText: 'youremail@example.com',
                          prefixIcon: const Icon(
                            Icons.mail_outline_rounded,
                            size: 18,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Semantics(
                      button: true,
                      label: _otpSent ? 'Resend OTP' : 'Send OTP',
                      child: Tooltip(
                        message: _resendCountdown > 0
                            ? 'Resend available in ${_resendCountdown}s'
                            : (_otpSent ? 'Resend OTP' : 'Send OTP'),
                        child: Material(
                          color: _resendCountdown > 0
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFFECE9FE),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _isSendingOtp || _resendCountdown > 0 ? null : _handleSendOtp,
                            child: Container(
                              width: 52,
                              height: 48,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _resendCountdown > 0
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFFDDD6FE),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: _isSendingOtp
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.1,
                                        color: Color(0xFF5B21B6),
                                      ),
                                    )
                                  : _resendCountdown > 0
                                      ? Text(
                                          '${_resendCountdown}s',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF475569),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.refresh_rounded,
                                          size: 21,
                                          color: Color(0xFF4338CA),
                                        ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 2. 4-Digit OTP Code
                _buildFieldLabel(
                  icon: const Icon(Icons.verified_user_outlined, size: 16, color: Color(0xFF1E293B)),
                  text: '4-Digit OTP Code',
                ),
                TextField(
                  controller: _otpController,
                  focusNode: _otpFocus,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 5,
                    color: Color(0xFF0F172A),
                  ),
                  decoration: _buildInputDecoration(
                    hintText: '1 2 3 4',
                    hintStyle: const TextStyle(
                      color: Color(0xFF8E9BB0),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 3.5,
                    ),
                    prefixIcon: _buildOtpPrefixPill(),
                  ).copyWith(counterText: ''),
                ),

                const SizedBox(height: 14),

                // 3. New Password + Live Segmented Strength Meter
                _buildFieldLabel(
                  icon: const Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFF1E293B)),
                  text: 'New Password',
                ),
                TextField(
                  controller: _newPasswordController,
                  focusNode: _newPasswordFocus,
                  obscureText: _obscureNewPassword,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: _buildInputDecoration(
                    hintText: 'Enter new password',
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: Color(0xFF334155),
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureNewPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                        color: const Color(0xFF475569),
                      ),
                      onPressed: () => setState(() => _obscureNewPassword = !_obscureNewPassword),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _newPasswordController,
                  builder: (context, value, _) {
                    final strength = _evaluatePasswordStrength(value.text.trim());
                    return Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: List.generate(4, (index) {
                              final isActive = index < strength.segments;
                              return Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  height: 4.5,
                                  margin: EdgeInsets.only(right: index < 3 ? 5 : 0),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    gradient: isActive
                                        ? LinearGradient(
                                            colors: strength.segments >= 4
                                                ? const [Color(0xFF10B981), Color(0xFF059669)]
                                                : strength.segments == 1
                                                    ? const [Color(0xFFF97316), Color(0xFFEF4444)]
                                                    : const [Color(0xFF9333EA), Color(0xFF3B82F6)],
                                          )
                                        : null,
                                    color: isActive ? null : const Color(0xFFE2E8F0),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: RichText(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                              children: [
                                const TextSpan(
                                  text: 'Password strength: ',
                                  style: TextStyle(color: Color(0xFF475569)),
                                ),
                                TextSpan(
                                  text: strength.label,
                                  style: TextStyle(
                                    color: strength.color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),

                const SizedBox(height: 14),

                // 4. Confirm New Password
                _buildFieldLabel(
                  icon: const Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFF1E293B)),
                  text: 'Confirm New Password',
                ),
                TextField(
                  controller: _confirmPasswordController,
                  focusNode: _confirmPasswordFocus,
                  obscureText: _obscureConfirmPassword,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: _buildInputDecoration(
                    hintText: 'Re-enter new password',
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: Color(0xFF334155),
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureConfirmPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                        color: const Color(0xFF475569),
                      ),
                      onPressed: () =>
                          setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                // 5. Gradient Pill Submit Button ("Reset Password")
                Container(
                  width: double.infinity,
                  height: 50,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(25),
                    gradient: _isLoading
                        ? null
                        : const LinearGradient(
                            colors: [
                              Color(0xFF9333EA),
                              Color(0xFF5B4BE7),
                              Color(0xFF0EA5E9),
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                    color: _isLoading ? const Color(0xFFCBD5E1) : null,
                    boxShadow: _isLoading
                        ? null
                        : [
                            BoxShadow(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.34),
                              blurRadius: 16,
                              offset: const Offset(0, 8),
                            ),
                          ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(25),
                      onTap: _isLoading ? null : _handleResetPassword,
                      child: Center(
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.3,
                                ),
                              )
                            : const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.refresh_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Reset Password',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // 6. Outlined Pill Secondary Button ("Cancel & Back to Sign In")
                Center(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0xFFF6F8FE),
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(color: Color(0xFFD6DFF3), width: 1.1),
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                      minimumSize: const Size(210, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: const Text(
                      'Cancel & Back to Sign In',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Floating 3D Padlock Hero overlapping the top card edge
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Center(
            child: _ResetPasswordPadlockHero(),
          ),
        ),

        // Desktop modal close button (only shown in dialog mode)
        if (widget.showCloseButton)
          Positioned(
            top: 56,
            right: 14,
            child: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF94A3B8)),
              onPressed: () => Navigator.pop(context),
            ),
          ),
      ],
    );
  }
}

class _PasswordStrengthInfo {
  final int segments;
  final String label;
  final Color color;

  const _PasswordStrengthInfo({
    required this.segments,
    required this.label,
    required this.color,
  });
}

/// Crisp 3D-shaded Padlock + Gradient Sync Badge hero graphic matching mockup.
class _ResetPasswordPadlockHero extends StatelessWidget {
  const _ResetPasswordPadlockHero();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 126,
      height: 94,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          const CustomPaint(
            size: Size(126, 94),
            painter: _Padlock3DPainter(),
          ),
          // Overlapping circular 3D gradient sync badge with white outer halo
          Positioned(
            right: 12,
            bottom: 2,
            child: Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF4F46E5).withValues(alpha: 0.28),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFFA855F7),
                      Color(0xFF6366F1),
                      Color(0xFF0EA5E9),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.autorenew_rounded,
                    size: 21,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Padlock3DPainter extends CustomPainter {
  const _Padlock3DPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width * 0.45;

    // 1. Soft shadow beneath padlock body
    final shadowPaint = Paint()
      ..color = const Color(0xFF4F46E5).withValues(alpha: 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(centerX, 85), width: 62, height: 12),
      shadowPaint,
    );

    // 2. Shackle (3D metallic-lavender arch)
    final shackleRect = Rect.fromLTWH(centerX - 18, 12, 36, 42);
    final shacklePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9.5
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        colors: [Color(0xFFC4B5FD), Color(0xFF818CF8), Color(0xFF4F46E5)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(shackleRect);
    canvas.drawPath(
      Path()
        ..moveTo(centerX - 17, 42)
        ..lineTo(centerX - 17, 29)
        ..arcToPoint(
          Offset(centerX + 17, 29),
          radius: const Radius.circular(17),
          clockwise: true,
        )
        ..lineTo(centerX + 17, 42),
      shacklePaint,
    );
    // Subtle specular highlight along top-left of shackle
    final shackleHighlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.48);
    canvas.drawPath(
      Path()
        ..moveTo(centerX - 14.5, 34)
        ..lineTo(centerX - 14.5, 29)
        ..arcToPoint(
          Offset(centerX + 6, 14.8),
          radius: const Radius.circular(15),
          clockwise: true,
        ),
      shackleHighlight,
    );

    // 3. Padlock 3D Body (glossy lavender-indigo rounded squircle)
    final bodyRect = Rect.fromCenter(center: Offset(centerX, 60), width: 70, height: 50);
    final bodyRRect = RRect.fromRectAndRadius(bodyRect, const Radius.circular(17));
    final bodyPaint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFFB3AAFF),
          Color(0xFF8B74FF),
          Color(0xFF6D28D9),
        ],
        stops: [0.0, 0.48, 1.0],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(bodyRect);
    canvas.drawRRect(bodyRRect, bodyPaint);

    // Inner top sheen highlight on padlock body
    final topRimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.72),
          Colors.white.withValues(alpha: 0.06),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(bodyRect);
    canvas.drawRRect(bodyRRect.deflate(1.2), topRimPaint);

    // 4. Keyhole silhouette in center of padlock
    final keyholePaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromCenter(center: Offset(centerX, 60), width: 14, height: 22));
    canvas.drawCircle(Offset(centerX, 55), 5.6, keyholePaint);
    final stemPath = Path()
      ..moveTo(centerX - 2.6, 58)
      ..lineTo(centerX + 2.6, 58)
      ..lineTo(centerX + 3.8, 69)
      ..lineTo(centerX - 3.8, 69)
      ..close();
    canvas.drawPath(stemPath, keyholePaint);

    // 5. Three diagonal motion/sparkle lines to top-right
    final tickPaint = Paint()
      ..color = const Color(0xFF4F46E5).withValues(alpha: 0.88)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(centerX + 29, 18), Offset(centerX + 34, 9), tickPaint);
    canvas.drawLine(Offset(centerX + 36, 25), Offset(centerX + 45, 19), tickPaint);
    canvas.drawLine(Offset(centerX + 39, 34), Offset(centerX + 47, 34), tickPaint);
  }

  @override
  bool shouldRepaint(covariant _Padlock3DPainter oldDelegate) => false;
}

/// Soft pastel blue-lavender atmospheric backdrop with subtle corner waves.
class _ResetPasswordBackgroundPainter extends CustomPainter {
  const _ResetPasswordBackgroundPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;

    // 1. Base pastel gradient
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFF3F6FF),
            Color(0xFFEAF0FF),
            Color(0xFFF2ECFF),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(fullRect),
    );

    // 2. Top-right soft periwinkle-sky wave
    final topRightPath = Path()
      ..moveTo(size.width * 0.62, 0)
      ..cubicTo(
        size.width * 0.68,
        size.height * 0.08,
        size.width * 0.78,
        size.height * 0.14,
        size.width,
        size.height * 0.18,
      )
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(
      topRightPath,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFBFDBFE).withValues(alpha: 0.72),
            const Color(0xFFC7D2FE).withValues(alpha: 0.55),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
        ).createShader(fullRect),
    );

    // 3. Secondary subtle top-right outer aura wave
    final topRightOuter = Path()
      ..moveTo(size.width * 0.44, 0)
      ..cubicTo(
        size.width * 0.56,
        size.height * 0.12,
        size.width * 0.76,
        size.height * 0.21,
        size.width,
        size.height * 0.27,
      )
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(
      topRightOuter,
      Paint()..color = const Color(0xFFDBEAFE).withValues(alpha: 0.42),
    );

    // 4. Bottom-left soft lavender wave
    final bottomLeftPath = Path()
      ..moveTo(0, size.height * 0.74)
      ..cubicTo(
        size.width * 0.18,
        size.height * 0.82,
        size.width * 0.34,
        size.height * 0.90,
        size.width * 0.55,
        size.height,
      )
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      bottomLeftPath,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFE0E7FF).withValues(alpha: 0.65),
            const Color(0xFFE9D5FF).withValues(alpha: 0.60),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(fullRect),
    );

    // 5. Soft bottom-right blue glow wave
    final bottomRightPath = Path()
      ..moveTo(size.width * 0.52, size.height)
      ..cubicTo(
        size.width * 0.74,
        size.height * 0.92,
        size.width * 0.88,
        size.height * 0.85,
        size.width,
        size.height * 0.78,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      bottomRightPath,
      Paint()..color = const Color(0xFFDBEAFE).withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _ResetPasswordBackgroundPainter oldDelegate) => false;
}
