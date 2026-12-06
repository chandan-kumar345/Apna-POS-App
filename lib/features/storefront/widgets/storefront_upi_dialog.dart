import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';

typedef UpiStatusCheck = Future<Map<String, dynamic>> Function();
typedef PresentUpiPayment = Future<Map<String, dynamic>?> Function(
  Map<String, dynamic> checkout,
  UpiStatusCheck check,
);

class StorefrontUpiDialog extends StatefulWidget {
  const StorefrontUpiDialog({
    super.key,
    required this.checkout,
    required this.check,
  });

  final Map<String, dynamic> checkout;
  final UpiStatusCheck check;

  static PresentUpiPayment presenter(BuildContext context) =>
      (checkout, check) async {
        if (!context.mounted) return null;
        return showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => StorefrontUpiDialog(checkout: checkout, check: check),
        );
      };

  @override
  State<StorefrontUpiDialog> createState() => _StorefrontUpiDialogState();
}

class _StorefrontUpiDialogState extends State<StorefrontUpiDialog>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  Timer? _countdownTimer;
  bool _checking = false;
  bool _copied = false;
  String _message = 'Pay via UPI app or scan QR. We will verify automatically.';

  DateTime? get _expiresAt =>
      DateTime.tryParse(widget.checkout['expiresAt']?.toString() ?? '');

  bool get _expired {
    final exp = _expiresAt;
    if (exp == null) return false;
    return !DateTime.now().isBefore(exp);
  }

  String get _remainingLabel {
    final exp = _expiresAt;
    if (exp == null) return '';
    final diff = exp.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    final mins = diff.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) => _verify());
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_verify());
    }
  }

  Future<void> _verify() async {
    if (_checking || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() => _checking = true);
    try {
      final result = await widget.check();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final status = result['status']?.toString();
      if (status == 'paid' || status == 'failed' || status == 'expired') {
        _pollTimer?.cancel();
        _countdownTimer?.cancel();
        Navigator.pop(context, result);
        return;
      }
      _message = _expired
          ? 'Payment link expired. Checking if your transfer succeeded...'
          : 'Waiting for payment confirmation...';
    } on ApiException catch (error) {
      _message = error.message;
    } catch (_) {
      _message = 'Still checking payment status. Tap Verify Payment if already paid.';
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _openApp() async {
    final rawUri = widget.checkout['paymentUri']?.toString() ?? '';
    if (rawUri.isEmpty) return;
    try {
      final launched = await launchUrl(
        Uri.parse(rawUri),
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    } catch (_) {}
    if (mounted) {
      setState(
        () => _message =
            'Scan the QR code below using Google Pay, PhonePe, Paytm, or any UPI app.',
      );
    }
  }

  Future<void> _copyVpa(String vpa) async {
    if (vpa.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: vpa));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Widget _buildQrVisual(String paymentUri, String qrImageUrl) {
    if (qrImageUrl.startsWith('data:image/') && qrImageUrl.contains(',')) {
      try {
        final b64 = qrImageUrl.split(',').last;
        return Image.memory(
          base64Decode(b64),
          width: 196,
          height: 196,
          fit: BoxFit.contain,
        );
      } catch (_) {}
    }
    if (paymentUri.isNotEmpty) {
      return QrImageView(
        data: paymentUri,
        size: 196,
        backgroundColor: Colors.white,
      );
    }
    if (qrImageUrl.startsWith('http')) {
      return Image.network(
        qrImageUrl,
        width: 196,
        height: 196,
        fit: BoxFit.contain,
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final amount = ((widget.checkout['amountPaise'] as num?) ?? 0) / 100;
    final upiId = (widget.checkout['upiId'] ?? '').toString();
    final gatewayVpa = (widget.checkout['gatewayVpa'] ?? '').toString();
    final displayVpa = upiId.isNotEmpty ? upiId : gatewayVpa;
    final paymentUri = (widget.checkout['paymentUri'] ?? '').toString();
    final qrImageUrl = (widget.checkout['qrImageUrl'] ?? '').toString();
    final remaining = _remainingLabel;

    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F4BF5),
          brightness: Brightness.light,
          surface: Colors.white,
          onSurface: const Color(0xFF090D16),
        ),
      ),
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.qr_code_2_rounded,
                        color: Color(0xFF0F4BF5),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pay ₹${amount.toStringAsFixed(2)} via UPI',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF090D16),
                            ),
                          ),
                          if (remaining.isNotEmpty)
                            Text(
                              _expired ? 'Link expired' : 'Valid for $remaining',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _expired
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (displayVpa.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Vendor UPI ID',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              SelectableText(
                                displayVpa,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy UPI ID',
                          icon: Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 18,
                            color: _copied
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF0F4BF5),
                          ),
                          onPressed: () => _copyVpa(displayVpa),
                        ),
                      ],
                    ),
                  ),
                if (!_expired && (paymentUri.isNotEmpty || qrImageUrl.isNotEmpty)) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: _buildQrVisual(paymentUri, qrImageUrl),
                    ),
                  ),
                  if (paymentUri.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openApp,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F4BF5),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Open UPI App'),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_checking)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    Flexible(
                      child: Text(
                        _message,
                        textAlign: TextAlign.center,
                        semanticsLabel: _message,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _checking ? null : _verify,
                      child: const Text('Verify Payment'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}
