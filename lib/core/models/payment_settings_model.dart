/// Online payment sub-methods accepted when Online Payment is enabled.
class AcceptedOnlineMethods {
  final bool upi;
  final bool cards;
  final bool netBanking;
  final bool wallets;

  const AcceptedOnlineMethods({
    this.upi = true,
    this.cards = true,
    this.netBanking = true,
    this.wallets = true,
  });

  bool get hasAny => upi || cards || netBanking || wallets;

  AcceptedOnlineMethods copyWith({
    bool? upi,
    bool? cards,
    bool? netBanking,
    bool? wallets,
  }) {
    return AcceptedOnlineMethods(
      upi: upi ?? this.upi,
      cards: cards ?? this.cards,
      netBanking: netBanking ?? this.netBanking,
      wallets: wallets ?? this.wallets,
    );
  }

  Map<String, dynamic> toJson() => {
        'upi': upi,
        'cards': cards,
        'netBanking': netBanking,
        'wallets': wallets,
      };

  factory AcceptedOnlineMethods.fromJson(
    Map<String, dynamic>? json, {
    bool isTableQr = false,
  }) {
    if (json == null) {
      return AcceptedOnlineMethods(
        upi: true,
        cards: true,
        netBanking: !isTableQr,
        wallets: true,
      );
    }
    final upi = json['upi'] is bool ? json['upi'] as bool : true;
    final cards = json['cards'] is bool ? json['cards'] as bool : true;
    final netBanking = json['netBanking'] is bool
        ? json['netBanking'] as bool
        : !isTableQr;
    final wallets = json['wallets'] is bool ? json['wallets'] as bool : true;
    return AcceptedOnlineMethods(
      upi: (!upi && !cards && !netBanking && !wallets) ? true : upi,
      cards: cards,
      netBanking: netBanking,
      wallets: wallets,
    );
  }
}

/// Payment configuration for a single ordering channel (`profile` or `table_qr`).
class ChannelPaymentConfig {
  final bool payAtStoreEnabled;
  final bool onlinePaymentEnabled;
  final String gatewayType; // 'upi' | 'razorpay' | 'gateway'
  final String upiId;
  final AcceptedOnlineMethods acceptedMethods;
  final bool codEnabled;
  final double codLimit;
  final bool applyCodCharges;
  final double codChargeAmount;
  final String codPaymentMode; // 'full' | 'partial'
  final String minOnlinePaymentType; // 'percent' | 'fixed'
  final double minOnlinePaymentValue;
  final String defaultMethod; // 'pay_at_store' | 'online_payment' | 'cod'
  final String showOptionsMode; // 'all_enabled' | 'dropdown' | 'selected_only'

  const ChannelPaymentConfig({
    this.payAtStoreEnabled = true,
    this.onlinePaymentEnabled = true,
    this.gatewayType = 'upi',
    this.upiId = '',
    this.acceptedMethods = const AcceptedOnlineMethods(),
    this.codEnabled = true,
    this.codLimit = 2000,
    this.applyCodCharges = false,
    this.codChargeAmount = 0,
    this.codPaymentMode = 'full',
    this.minOnlinePaymentType = 'percent',
    this.minOnlinePaymentValue = 20,
    this.defaultMethod = 'online_payment',
    this.showOptionsMode = 'all_enabled',
  });

  factory ChannelPaymentConfig.defaultForChannel(
    String channel, {
    String legacyUpiId = '',
  }) {
    final isTableQr = channel == 'table_qr';
    return ChannelPaymentConfig(
      payAtStoreEnabled: true,
      onlinePaymentEnabled: !isTableQr,
      gatewayType: 'upi',
      upiId: legacyUpiId.trim(),
      acceptedMethods: AcceptedOnlineMethods(
        upi: true,
        cards: true,
        netBanking: !isTableQr,
        wallets: true,
      ),
      codEnabled: !isTableQr,
      codLimit: isTableQr ? 0 : 2000,
      applyCodCharges: false,
      codChargeAmount: 0,
      codPaymentMode: 'full',
      minOnlinePaymentType: 'percent',
      minOnlinePaymentValue: 20,
      defaultMethod: isTableQr ? 'pay_at_store' : 'online_payment',
      showOptionsMode: 'all_enabled',
    );
  }

  List<String> get enabledMethodKeys => [
        if (payAtStoreEnabled) 'pay_at_store',
        if (onlinePaymentEnabled) 'online_payment',
        if (codEnabled) 'cod',
      ];

  String get resolvedDefaultMethod {
    final enabled = enabledMethodKeys;
    if (enabled.contains(defaultMethod)) return defaultMethod;
    if (enabled.contains('online_payment')) return 'online_payment';
    if (enabled.contains('pay_at_store')) return 'pay_at_store';
    if (enabled.contains('cod')) return 'cod';
    return 'pay_at_store';
  }

  ChannelPaymentConfig copyWith({
    bool? payAtStoreEnabled,
    bool? onlinePaymentEnabled,
    String? gatewayType,
    String? upiId,
    AcceptedOnlineMethods? acceptedMethods,
    bool? codEnabled,
    double? codLimit,
    bool? applyCodCharges,
    double? codChargeAmount,
    String? codPaymentMode,
    String? minOnlinePaymentType,
    double? minOnlinePaymentValue,
    String? defaultMethod,
    String? showOptionsMode,
  }) {
    return ChannelPaymentConfig(
      payAtStoreEnabled: payAtStoreEnabled ?? this.payAtStoreEnabled,
      onlinePaymentEnabled: onlinePaymentEnabled ?? this.onlinePaymentEnabled,
      gatewayType: gatewayType ?? this.gatewayType,
      upiId: upiId ?? this.upiId,
      acceptedMethods: acceptedMethods ?? this.acceptedMethods,
      codEnabled: codEnabled ?? this.codEnabled,
      codLimit: codLimit ?? this.codLimit,
      applyCodCharges: applyCodCharges ?? this.applyCodCharges,
      codChargeAmount: codChargeAmount ?? this.codChargeAmount,
      codPaymentMode: codPaymentMode ?? this.codPaymentMode,
      minOnlinePaymentType: minOnlinePaymentType ?? this.minOnlinePaymentType,
      minOnlinePaymentValue:
          minOnlinePaymentValue ?? this.minOnlinePaymentValue,
      defaultMethod: defaultMethod ?? this.defaultMethod,
      showOptionsMode: showOptionsMode ?? this.showOptionsMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'payAtStore': {'enabled': payAtStoreEnabled},
        'onlinePayment': {
          'enabled': onlinePaymentEnabled,
          'gatewayType': gatewayType,
          'upiId': upiId.trim(),
          'acceptedMethods': acceptedMethods.toJson(),
        },
        'cod': {
          'enabled': codEnabled,
          'limit': codLimit,
          'applyCharges': applyCodCharges,
          'chargeAmount': codChargeAmount,
          'paymentMode': codPaymentMode,
          'minOnlinePaymentType': minOnlinePaymentType,
          'minOnlinePaymentValue': minOnlinePaymentValue,
        },
        'defaultMethod': resolvedDefaultMethod,
        'showOptionsMode': showOptionsMode,
      };

  factory ChannelPaymentConfig.fromJson(
    Map<String, dynamic>? json, {
    required String channel,
    String legacyUpiId = '',
  }) {
    final defaults = ChannelPaymentConfig.defaultForChannel(
      channel,
      legacyUpiId: legacyUpiId,
    );
    if (json == null) return defaults;

    final isTable = channel == 'table_qr';
    final payAtStoreMap = json['payAtStore'] is Map
        ? Map<String, dynamic>.from(json['payAtStore'] as Map)
        : const <String, dynamic>{};
    final onlineMap = json['onlinePayment'] is Map
        ? Map<String, dynamic>.from(json['onlinePayment'] as Map)
        : const <String, dynamic>{};
    final acceptedMap = onlineMap['acceptedMethods'] is Map
        ? Map<String, dynamic>.from(onlineMap['acceptedMethods'] as Map)
        : null;
    final codMap = json['cod'] is Map
        ? Map<String, dynamic>.from(json['cod'] as Map)
        : const <String, dynamic>{};

    var payAtStoreEnabled = payAtStoreMap['enabled'] is bool
        ? payAtStoreMap['enabled'] as bool
        : defaults.payAtStoreEnabled;
    final onlineEnabled = onlineMap['enabled'] is bool
        ? onlineMap['enabled'] as bool
        : defaults.onlinePaymentEnabled;
    final codEnabled = codMap['enabled'] is bool
        ? codMap['enabled'] as bool
        : defaults.codEnabled;

    if (!payAtStoreEnabled && !onlineEnabled && !codEnabled) {
      payAtStoreEnabled = true;
    }

    final rawGateway = onlineMap['gatewayType']?.toString() ?? defaults.gatewayType;
    final gatewayType = ['upi', 'razorpay', 'gateway'].contains(rawGateway)
        ? rawGateway
        : 'upi';

    final rawUpi = onlineMap['upiId']?.toString().trim() ?? '';
    final upiId = rawUpi.isNotEmpty ? rawUpi : legacyUpiId.trim();

    final rawMode = json['showOptionsMode']?.toString() ?? defaults.showOptionsMode;
    final showOptionsMode =
        (rawMode == 'selected_only' || rawMode == 'dropdown')
            ? rawMode
            : 'all_enabled';

    final rawCodMode = codMap['paymentMode']?.toString() ?? defaults.codPaymentMode;
    final codPaymentMode = rawCodMode == 'partial' ? 'partial' : 'full';
    final rawMinType = codMap['minOnlinePaymentType']?.toString() ??
        defaults.minOnlinePaymentType;
    final minOnlinePaymentType = rawMinType == 'fixed' ? 'fixed' : 'percent';
    final minOnlinePaymentValue = ((codMap['minOnlinePaymentValue'] as num?)
                ?.toDouble() ??
            defaults.minOnlinePaymentValue)
        .clamp(0.0, 100000.0);

    final candidateDefault =
        json['defaultMethod']?.toString() ?? defaults.defaultMethod;

    final prelim = ChannelPaymentConfig(
      payAtStoreEnabled: payAtStoreEnabled,
      onlinePaymentEnabled: onlineEnabled,
      gatewayType: gatewayType,
      upiId: upiId,
      acceptedMethods: AcceptedOnlineMethods.fromJson(
        acceptedMap,
        isTableQr: isTable,
      ),
      codEnabled: codEnabled,
      codLimit: ((codMap['limit'] as num?)?.toDouble() ?? defaults.codLimit)
          .clamp(0.0, 1000000.0),
      applyCodCharges: codMap['applyCharges'] is bool
          ? codMap['applyCharges'] as bool
          : defaults.applyCodCharges,
      codChargeAmount:
          ((codMap['chargeAmount'] as num?)?.toDouble() ??
                  defaults.codChargeAmount)
              .clamp(0.0, 5000.0),
      codPaymentMode: codPaymentMode,
      minOnlinePaymentType: minOnlinePaymentType,
      minOnlinePaymentValue: minOnlinePaymentValue,
      defaultMethod: candidateDefault,
      showOptionsMode: showOptionsMode,
    );

    return prelim.copyWith(defaultMethod: prelim.resolvedDefaultMethod);
  }
}

/// Complete multi-channel Payment Settings state synchronized with backend API.
class PaymentSettingsModel {
  final bool configured;
  final String activeScope; // 'profile' | 'table_qr'
  final List<String> upiOptions;
  final ChannelPaymentConfig profile;
  final ChannelPaymentConfig tableQr;

  const PaymentSettingsModel({
    this.configured = false,
    this.activeScope = 'profile',
    this.upiOptions = const [],
    this.profile = const ChannelPaymentConfig(
      payAtStoreEnabled: true,
      onlinePaymentEnabled: true,
      codEnabled: true,
      codLimit: 2000,
      defaultMethod: 'online_payment',
    ),
    this.tableQr = const ChannelPaymentConfig(
      payAtStoreEnabled: true,
      onlinePaymentEnabled: false,
      acceptedMethods: AcceptedOnlineMethods(
        upi: true,
        cards: true,
        netBanking: false,
        wallets: true,
      ),
      codEnabled: false,
      codLimit: 0,
      defaultMethod: 'pay_at_store',
    ),
  });

  ChannelPaymentConfig forScope(String scope) =>
      scope == 'table_qr' ? tableQr : profile;

  PaymentSettingsModel withChannelUpdated(
    String scope,
    ChannelPaymentConfig updated,
  ) {
    final normalizedUpi = updated.upiId.trim().toLowerCase();
    final nextOptions = List<String>.from(upiOptions);
    if (normalizedUpi.isNotEmpty && !nextOptions.contains(normalizedUpi)) {
      nextOptions.add(normalizedUpi);
    }
    return copyWith(
      activeScope: scope,
      upiOptions: nextOptions,
      profile: scope == 'table_qr' ? profile : updated,
      tableQr: scope == 'table_qr' ? updated : tableQr,
    );
  }

  PaymentSettingsModel copyWith({
    bool? configured,
    String? activeScope,
    List<String>? upiOptions,
    ChannelPaymentConfig? profile,
    ChannelPaymentConfig? tableQr,
  }) {
    return PaymentSettingsModel(
      configured: configured ?? this.configured,
      activeScope: activeScope ?? this.activeScope,
      upiOptions: upiOptions ?? this.upiOptions,
      profile: profile ?? this.profile,
      tableQr: tableQr ?? this.tableQr,
    );
  }

  Map<String, dynamic> toJson() => {
        'configured': configured,
        'activeScope': activeScope,
        'upiOptions': upiOptions,
        'channels': {
          'profile': profile.toJson(),
          'table_qr': tableQr.toJson(),
        },
      };

  factory PaymentSettingsModel.fromJson(
    Map<String, dynamic>? json, {
    String legacyUpiId = '',
  }) {
    final cleanLegacyUpi =
        legacyUpiId.trim() == 'apnapos@upi' ? '' : legacyUpiId.trim();

    if (json == null) {
      return PaymentSettingsModel(
        configured: false,
        activeScope: 'profile',
        upiOptions: cleanLegacyUpi.isNotEmpty ? [cleanLegacyUpi] : const [],
        profile: ChannelPaymentConfig.defaultForChannel(
          'profile',
          legacyUpiId: cleanLegacyUpi,
        ),
        tableQr: ChannelPaymentConfig.defaultForChannel(
          'table_qr',
          legacyUpiId: cleanLegacyUpi,
        ),
      );
    }

    final channelsMap = json['channels'] is Map
        ? Map<String, dynamic>.from(json['channels'] as Map)
        : const <String, dynamic>{};

    final profileCfg = ChannelPaymentConfig.fromJson(
      channelsMap['profile'] is Map
          ? Map<String, dynamic>.from(channelsMap['profile'] as Map)
          : null,
      channel: 'profile',
      legacyUpiId: cleanLegacyUpi,
    );
    final tableQrCfg = ChannelPaymentConfig.fromJson(
      channelsMap['table_qr'] is Map
          ? Map<String, dynamic>.from(channelsMap['table_qr'] as Map)
          : null,
      channel: 'table_qr',
      legacyUpiId: cleanLegacyUpi,
    );

    final rawOptions = (json['upiOptions'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[];
    for (final vpa in [cleanLegacyUpi, profileCfg.upiId, tableQrCfg.upiId]) {
      final clean = vpa.trim();
      if (clean.isNotEmpty && !rawOptions.contains(clean)) {
        rawOptions.add(clean);
      }
    }

    final rawScope = json['activeScope']?.toString() ?? 'profile';
    return PaymentSettingsModel(
      configured: json['configured'] == true,
      activeScope: rawScope == 'table_qr' ? 'table_qr' : 'profile',
      upiOptions: rawOptions,
      profile: profileCfg,
      tableQr: tableQrCfg,
    );
  }
}
