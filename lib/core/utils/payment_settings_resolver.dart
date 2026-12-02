import '../models/payment_settings_model.dart';
import '../models/restaurant_model.dart';

class UpiValidationResult {
  final bool isValid;
  final String normalizedVpa;
  final String providerLabel;
  final String message;

  const UpiValidationResult({
    required this.isValid,
    required this.normalizedVpa,
    required this.providerLabel,
    required this.message,
  });
}

class ResolvedPaymentOption {
  final String id;
  final String group; // 'pay_at_store' | 'online_payment' | 'cod'
  final String value;
  final String title;
  final String subtitle;
  final String upiId;
  final String gatewayType;
  final bool eligible;
  final double codLimit;
  final double codCharge;
  final String codPaymentMode; // 'full' | 'partial'
  final double advanceOnlineAmount;
  final double remainingCodAmount;
  final String? ineligibleReason;

  const ResolvedPaymentOption({
    required this.id,
    required this.group,
    required this.value,
    required this.title,
    required this.subtitle,
    this.upiId = '',
    this.gatewayType = 'upi',
    this.eligible = true,
    this.codLimit = 0,
    this.codCharge = 0,
    this.codPaymentMode = 'full',
    this.advanceOnlineAmount = 0,
    this.remainingCodAmount = 0,
    this.ineligibleReason,
  });
}

class ResolvedCheckoutPayments {
  final bool configured;
  final String channel;
  final String showOptionsMode;
  final String defaultMethod;
  final String defaultMethodValue;
  final String upiId;
  final List<ResolvedPaymentOption> options;
  final List<ResolvedPaymentOption> allConfiguredOptions;
  final double codLimit;
  final bool applyCodCharges;
  final double codChargeIfSelected;
  final String codPaymentMode;
  final double advanceOnlineAmount;
  final double remainingCodAmount;

  const ResolvedCheckoutPayments({
    required this.configured,
    required this.channel,
    required this.showOptionsMode,
    required this.defaultMethod,
    required this.defaultMethodValue,
    required this.upiId,
    required this.options,
    required this.allConfiguredOptions,
    required this.codLimit,
    required this.applyCodCharges,
    required this.codChargeIfSelected,
    this.codPaymentMode = 'full',
    this.advanceOnlineAmount = 0,
    this.remainingCodAmount = 0,
  });

  double codChargeFor(String? selectedValue) {
    final clean = (selectedValue ?? '').trim().toLowerCase();
    if (clean == 'cash on delivery' || clean == 'cod') {
      return codChargeIfSelected;
    }
    return 0.0;
  }

  ResolvedPaymentOption? findByValue(String? value) {
    final clean = (value ?? '').trim().toLowerCase();
    for (final opt in options) {
      if (opt.value.toLowerCase() == clean) return opt;
    }
    return null;
  }
}

/// Client-side payment settings validation and checkout options resolver
/// matching the backend `paymentSettingsService` algorithm.
class PaymentSettingsResolver {
  static final RegExp _upiRegex = RegExp(
    r'^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z]{2,64}$',
  );

  static const Map<String, String> _handleProviders = {
    'ybl': 'PhonePe / Yes Bank',
    'ibl': 'PhonePe / ICICI Bank',
    'axl': 'PhonePe / Axis Bank',
    'okicici': 'Google Pay / ICICI',
    'okhdfcbank': 'Google Pay / HDFC',
    'okaxis': 'Google Pay / Axis',
    'oksbi': 'Google Pay / SBI',
    'paytm': 'Paytm Payments',
    'pthdfc': 'Paytm / HDFC',
    'ptyes': 'Paytm / Yes Bank',
    'apl': 'Amazon Pay',
    'upi': 'BHIM UPI',
    'icici': 'ICICI iMobile',
    'hdfcbank': 'HDFC Bank',
    'sbi': 'SBI YONO',
  };

  static UpiValidationResult validateUpiVpa(String rawVpa) {
    final cleaned = rawVpa.trim().toLowerCase();
    if (cleaned.isEmpty) {
      return const UpiValidationResult(
        isValid: false,
        normalizedVpa: '',
        providerLabel: '',
        message: 'UPI VPA ID cannot be empty.',
      );
    }
    if (!_upiRegex.hasMatch(cleaned)) {
      return UpiValidationResult(
        isValid: false,
        normalizedVpa: cleaned,
        providerLabel: '',
        message: 'Enter a valid UPI ID (e.g. 9709593705@ybl or merchant@okicici).',
      );
    }
    final handle = cleaned.split('@').last;
    final provider = _handleProviders[handle] ?? '${handle.toUpperCase()} UPI';
    return UpiValidationResult(
      isValid: true,
      normalizedVpa: cleaned,
      providerLabel: provider,
      message: 'Valid UPI VPA ID',
    );
  }

  static String inferUpiProvider(String rawVpa) {
    final clean = rawVpa.trim().toLowerCase();
    if (!clean.contains('@')) return 'UPI';
    final handle = clean.split('@').last;
    return _handleProviders[handle] ?? 'UPI ID';
  }

  static String methodLabel(String methodKey) {
    return switch (methodKey) {
      'pay_at_store' => 'Pay at Store',
      'cod' => 'Cash on Delivery (COD)',
      _ => 'Online Payment',
    };
  }

  static ResolvedCheckoutPayments resolveCheckoutOptions(
    RestaurantModel? restaurant, {
    required String channel,
    required String orderType,
    required double subtotal,
  }) {
    final ps = restaurant?.paymentSettings ?? const PaymentSettingsModel();
    final isTable = channel == 'table_qr' ||
        orderType.toLowerCase().contains('dine');
    final channelKey = isTable ? 'table_qr' : 'profile';
    final cfg = ps.forScope(channelKey);
    final cleanSubtotal = subtotal < 0 ? 0.0 : subtotal;
    final fallbackUpi = (cfg.upiId.isNotEmpty
            ? cfg.upiId
            : (restaurant?.upiId ?? ''))
        .trim();

    if (!ps.configured) {
      final legacyOptions = isTable
          ? const <ResolvedPaymentOption>[
              ResolvedPaymentOption(
                id: 'pay_at_store',
                group: 'pay_at_store',
                value: 'Pay at Counter / Table',
                title: 'Pay at counter',
                subtitle: 'Pay the restaurant directly at the counter.',
              ),
            ]
          : <ResolvedPaymentOption>[
              const ResolvedPaymentOption(
                id: 'cod',
                group: 'cod',
                value: 'Cash on Delivery',
                title: 'Cash on Delivery',
                subtitle: 'Pay when you receive your order',
              ),
              ResolvedPaymentOption(
                id: 'upi',
                group: 'online_payment',
                value: 'UPI',
                title: 'UPI (Google Pay, PhonePe, etc.)',
                subtitle: 'Pay directly via UPI apps',
                upiId: fallbackUpi,
              ),
              const ResolvedPaymentOption(
                id: 'cards',
                group: 'online_payment',
                value: 'Credit / Debit Card',
                title: 'Credit / Debit Card',
                subtitle: 'Visa, MasterCard, RuPay',
              ),
              const ResolvedPaymentOption(
                id: 'wallets',
                group: 'online_payment',
                value: 'Wallets',
                title: 'Wallets',
                subtitle: 'Paytm, Amazon Pay, etc.',
              ),
            ];
      return ResolvedCheckoutPayments(
        configured: false,
        channel: channelKey,
        showOptionsMode: 'all_enabled',
        defaultMethod: isTable ? 'pay_at_store' : 'cod',
        defaultMethodValue: legacyOptions.first.value,
        upiId: fallbackUpi,
        options: legacyOptions,
        allConfiguredOptions: legacyOptions,
        codLimit: 0,
        applyCodCharges: false,
        codChargeIfSelected: 0,
      );
    }

    final allConfigured = <ResolvedPaymentOption>[];
    if (cfg.payAtStoreEnabled) {
      allConfigured.add(
        ResolvedPaymentOption(
          id: 'pay_at_store',
          group: 'pay_at_store',
          value: isTable ? 'Pay at Counter / Table' : 'Pay at Store',
          title: isTable ? 'Pay at counter' : 'Pay at Store',
          subtitle: 'Customer will pay at the outlet (Cash, Card, UPI).',
        ),
      );
    }

    if (cfg.onlinePaymentEnabled) {
      final acc = cfg.acceptedMethods;
      if (acc.upi) {
        allConfigured.add(
          ResolvedPaymentOption(
            id: 'upi',
            group: 'online_payment',
            value: 'UPI',
            title: 'UPI (Google Pay, PhonePe, etc.)',
            subtitle: fallbackUpi.isNotEmpty
                ? 'Pay directly via UPI ($fallbackUpi)'
                : 'Pay directly via UPI apps',
            upiId: fallbackUpi,
            gatewayType: cfg.gatewayType,
          ),
        );
      }
      if (acc.cards) {
        allConfigured.add(
          ResolvedPaymentOption(
            id: 'cards',
            group: 'online_payment',
            value: 'Credit / Debit Card',
            title: 'Credit / Debit Card',
            subtitle: 'Visa, MasterCard, RuPay',
            gatewayType: cfg.gatewayType,
          ),
        );
      }
      if (acc.netBanking) {
        allConfigured.add(
          ResolvedPaymentOption(
            id: 'net_banking',
            group: 'online_payment',
            value: 'Net Banking',
            title: 'Net Banking',
            subtitle: 'Pay securely via internet banking',
            gatewayType: cfg.gatewayType,
          ),
        );
      }
      if (acc.wallets) {
        allConfigured.add(
          ResolvedPaymentOption(
            id: 'wallets',
            group: 'online_payment',
            value: 'Wallets',
            title: 'Wallets',
            subtitle: 'Paytm, Amazon Pay, etc.',
            gatewayType: cfg.gatewayType,
          ),
        );
      }
    }

    final codSurcharge =
        cfg.codEnabled && cfg.applyCodCharges && cfg.codChargeAmount > 0
            ? cfg.codChargeAmount
            : 0.0;
    final codPaymentMode =
        cfg.codPaymentMode == 'partial' ? 'partial' : 'full';
    final minOnlineType =
        cfg.minOnlinePaymentType == 'fixed' ? 'fixed' : 'percent';
    final minOnlineVal = cfg.minOnlinePaymentValue.clamp(0.0, 100000.0);
    final codPayableTotal =
        double.parse((cleanSubtotal + codSurcharge).toStringAsFixed(2));
    var advanceOnlineAmount = 0.0;
    var remainingCodAmount = codPayableTotal;

    if (cfg.codEnabled &&
        codPaymentMode == 'partial' &&
        minOnlineVal > 0 &&
        codPayableTotal > 0) {
      final rawAdv = minOnlineType == 'percent'
          ? (codPayableTotal * minOnlineVal.clamp(0.0, 100.0)) / 100.0
          : minOnlineVal.clamp(0.0, codPayableTotal);
      advanceOnlineAmount =
          double.parse(rawAdv.clamp(0.0, codPayableTotal).toStringAsFixed(2));
      remainingCodAmount = double.parse(
        (codPayableTotal - advanceOnlineAmount)
            .clamp(0.0, codPayableTotal)
            .toStringAsFixed(2),
      );
    }

    final limitBasis =
        codPaymentMode == 'partial' ? remainingCodAmount : cleanSubtotal;
    final codWithinLimit = cfg.codLimit <= 0 || limitBasis <= cfg.codLimit;

    if (cfg.codEnabled) {
      final limitStr = cfg.codLimit.toStringAsFixed(0);
      final feeStr = codSurcharge.toStringAsFixed(0);
      final advStr = advanceOnlineAmount.toStringAsFixed(0);
      final remStr = remainingCodAmount.toStringAsFixed(0);
      final codSubtitle = !codWithinLimit
          ? 'Available only for orders up to ₹$limitStr'
          : (codPaymentMode == 'partial' && advanceOnlineAmount > 0)
              ? 'Pay ₹$advStr online now • ₹$remStr on delivery'
              : codSurcharge > 0
                  ? 'Pay when delivered (+₹$feeStr COD fee)'
                  : 'Pay when you receive your order';

      allConfigured.add(
        ResolvedPaymentOption(
          id: 'cod',
          group: 'cod',
          value: 'Cash on Delivery',
          title: 'Cash on Delivery',
          subtitle: codSubtitle,
          eligible: codWithinLimit,
          codLimit: cfg.codLimit,
          codCharge: codSurcharge,
          codPaymentMode: codPaymentMode,
          advanceOnlineAmount: advanceOnlineAmount,
          remainingCodAmount: remainingCodAmount,
          ineligibleReason: codWithinLimit
              ? null
              : 'Cash on Delivery is limited to orders up to ₹$limitStr.',
        ),
      );
    }

    var displayed = allConfigured;
    if (cfg.showOptionsMode == 'selected_only') {
      final filtered =
          allConfigured.where((o) => o.group == cfg.resolvedDefaultMethod).toList();
      if (filtered.isNotEmpty) {
        displayed = filtered;
      }
    }

    final defaultOpt = displayed.firstWhere(
      (o) => o.group == cfg.resolvedDefaultMethod && o.eligible,
      orElse: () => displayed.firstWhere(
        (o) => o.eligible,
        orElse: () => displayed.isNotEmpty
            ? displayed.first
            : const ResolvedPaymentOption(
                id: 'pay_at_store',
                group: 'pay_at_store',
                value: 'Pay at Store',
                title: 'Pay at Store',
                subtitle: 'Pay directly at the outlet.',
              ),
      ),
    );

    return ResolvedCheckoutPayments(
      configured: true,
      channel: channelKey,
      showOptionsMode: cfg.showOptionsMode,
      defaultMethod: cfg.resolvedDefaultMethod,
      defaultMethodValue: defaultOpt.value,
      upiId: fallbackUpi,
      options: displayed,
      allConfiguredOptions: allConfigured,
      codLimit: cfg.codLimit,
      applyCodCharges: cfg.codEnabled && cfg.applyCodCharges,
      codChargeIfSelected: codSurcharge,
      codPaymentMode: codPaymentMode,
      advanceOnlineAmount: advanceOnlineAmount,
      remainingCodAmount: remainingCodAmount,
    );
  }
}
