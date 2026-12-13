enum CouponLifecycleStatus {
  active,
  scheduled,
  expired,
  paused,
}

class CouponTimeSlot {
  final String startTime;
  final String endTime;

  const CouponTimeSlot({required this.startTime, required this.endTime});

  factory CouponTimeSlot.fromJson(Map<String, dynamic> json) {
    return CouponTimeSlot(
      startTime: (json['startTime'] ?? '').toString(),
      endTime: (json['endTime'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'startTime': startTime,
        'endTime': endTime,
      };
}

/// Tiered spend slab for Custom Offers (e.g. Spend ₹500 -> 10% OFF, Spend ₹1000 -> 20% OFF)
class CouponTierRule {
  final double minSpend;
  final String discountType; // 'percentage' | 'flat'
  final double discountValue;
  final double? maxDiscountAmount;

  const CouponTierRule({
    required this.minSpend,
    this.discountType = 'percentage',
    required this.discountValue,
    this.maxDiscountAmount,
  });

  factory CouponTierRule.fromJson(Map<String, dynamic> json) {
    return CouponTierRule(
      minSpend: (json['minSpend'] as num?)?.toDouble() ?? 0.0,
      discountType: (json['discountType'] ?? 'percentage').toString(),
      discountValue: (json['discountValue'] as num?)?.toDouble() ?? 0.0,
      maxDiscountAmount: (json['maxDiscountAmount'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'minSpend': minSpend,
        'discountType': discountType,
        'discountValue': discountValue,
        if (maxDiscountAmount != null) 'maxDiscountAmount': maxDiscountAmount,
      };
}

class CouponModel {
  final String id;
  final String? campaignId;
  final String code;
  final String title;
  final String description;

  /// 'percentage' | 'flat' | 'free_gift' | 'bogo' | 'promotional' | 'custom' | 'cashback'
  final String discountType;

  /// 'whole_bill' | 'chosen_products' | 'chosen_categories'
  final String rewardScope;
  final double discountValue;
  final double? maxDiscountAmount;
  final double minCartAmount;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;
  final List<String> orderTypes;
  final List<String> applicableCategories;
  final List<String> applicableProducts;
  final List<String> excludedProducts;
  final String customerEligibility; // 'all' | 'new' | 'repeat' | 'min_orders'
  final int customerMinOrders;
  final int usageLimitPerCustomer;
  final int totalUsageLimit;
  final int totalTimesUsed;
  final List<int> validDays; // 0: Sunday, 1: Monday, ..., 6: Saturday
  final List<CouponTimeSlot> timeSlots;
  final List<String> termsAndConditions;

  // Profile & Channel Display Settings (Step 3)
  final bool showInProfile;
  final bool feedbackOnly;
  final String eligibleCustomerPhone;
  final String rewardSource; // 'manual' | 'campaign' | 'feedback' | 'google_review'
  final String displayPosition; // 'top_banner' | 'offers_section'
  final bool allowOnlineOrders;
  final bool allowTableQrOrders;
  final bool allowPosOrders;

  // Free Gift & BOGO & Promotional & Custom Rules
  final String freeGiftProductId;
  final String freeGiftProductName;
  final double freeGiftProductPrice;
  final int giftQuantity;
  final String buyProductId;
  final String buyProductName;
  final int buyQuantity;
  final double bogoDiscountPercent; // 100.0 = completely free
  final String promoMode; // 'percentage' | 'flat' | 'announcement'
  final String customRuleMode; // 'percentage' | 'flat' | 'tiered' | 'bogo' | 'free_gift'
  final List<CouponTierRule> tieredRules;
  final int priority;
  final bool stackable;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CouponModel({
    required this.id,
    this.campaignId,
    required this.code,
    this.title = '',
    this.description = '',
    this.discountType = 'percentage',
    this.rewardScope = 'whole_bill',
    required this.discountValue,
    this.maxDiscountAmount,
    this.minCartAmount = 0.0,
    this.startDate,
    this.endDate,
    this.isActive = true,
    this.orderTypes = const ['dineIn', 'takeaway', 'delivery'],
    this.applicableCategories = const [],
    this.applicableProducts = const [],
    this.excludedProducts = const [],
    this.customerEligibility = 'all',
    this.customerMinOrders = 0,
    this.usageLimitPerCustomer = 1,
    this.totalUsageLimit = 0,
    this.totalTimesUsed = 0,
    this.validDays = const [0, 1, 2, 3, 4, 5, 6],
    this.timeSlots = const [],
    this.termsAndConditions = const [],
    this.showInProfile = true,
    this.feedbackOnly = false,
    this.eligibleCustomerPhone = '',
    this.rewardSource = 'manual',
    this.displayPosition = 'offers_section',
    this.allowOnlineOrders = true,
    this.allowTableQrOrders = true,
    this.allowPosOrders = true,
    this.freeGiftProductId = '',
    this.freeGiftProductName = '',
    this.freeGiftProductPrice = 0.0,
    this.giftQuantity = 1,
    this.buyProductId = '',
    this.buyProductName = '',
    this.buyQuantity = 1,
    this.bogoDiscountPercent = 100.0,
    this.promoMode = 'percentage',
    this.customRuleMode = 'percentage',
    this.tieredRules = const [],
    this.priority = 0,
    this.stackable = false,
    this.createdAt,
    this.updatedAt,
  });

  String get normalizedType => discountType.trim().toLowerCase();

  bool get isPercentage =>
      normalizedType == 'percentage' ||
      normalizedType == 'percent' ||
      normalizedType == 'cashback' ||
      (normalizedType == 'promotional' && promoMode == 'percentage') ||
      (normalizedType == 'custom' && customRuleMode == 'percentage');

  bool get isFlat =>
      normalizedType == 'flat' ||
      (normalizedType == 'promotional' && promoMode == 'flat') ||
      (normalizedType == 'custom' && customRuleMode == 'flat');

  bool get isFreeGift =>
      normalizedType == 'free_gift' ||
      (normalizedType == 'custom' && customRuleMode == 'free_gift');

  bool get isBogo =>
      normalizedType == 'bogo' ||
      (normalizedType == 'custom' && customRuleMode == 'bogo');

  bool get isPromotional => normalizedType == 'promotional';
  bool get isCustom => normalizedType == 'custom';

  static DateTime _effectiveStart(DateTime dt) {
    if (dt.hour == 0 && dt.minute == 0 && dt.second == 0 && dt.millisecond == 0) {
      return DateTime(dt.year, dt.month, dt.day, 0, 0, 0);
    }
    return dt;
  }

  static DateTime _effectiveEnd(DateTime dt) {
    if (dt.hour == 0 && dt.minute == 0 && dt.second == 0 && dt.millisecond == 0) {
      return DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999);
    }
    return dt;
  }

  CouponLifecycleStatus lifecycleAt([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    if (endDate != null && now.isAfter(_effectiveEnd(endDate!))) {
      return CouponLifecycleStatus.expired;
    }
    if (!isActive) {
      return CouponLifecycleStatus.paused;
    }
    if (startDate != null && now.isBefore(_effectiveStart(startDate!))) {
      return CouponLifecycleStatus.scheduled;
    }
    return CouponLifecycleStatus.active;
  }

  CouponLifecycleStatus get lifecycleStatus => lifecycleAt();

  bool get isExpired => lifecycleStatus == CouponLifecycleStatus.expired;
  bool get isScheduled => lifecycleStatus == CouponLifecycleStatus.scheduled;
  bool get isCurrentlyActive => lifecycleStatus == CouponLifecycleStatus.active;

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  String get formattedDiscount {
    switch (normalizedType) {
      case 'free_gift':
        final giftLabel = freeGiftProductName.trim().isNotEmpty
            ? freeGiftProductName.trim()
            : (freeGiftProductPrice > 0
                ? 'Gift worth ₹${_fmtNum(freeGiftProductPrice)}'
                : 'Free Gift');
        return giftQuantity > 1 ? '$giftQuantity× $giftLabel FREE' : 'FREE $giftLabel';
      case 'bogo':
        final pct = bogoDiscountPercent >= 100
            ? 'FREE'
            : '${_fmtNum(bogoDiscountPercent)}% OFF';
        return 'Buy $buyQuantity Get $giftQuantity $pct';
      case 'promotional':
        if (promoMode == 'announcement' || discountValue <= 0) {
          return title.isNotEmpty ? title : 'Special Promo Offer';
        }
        if (promoMode == 'flat') {
          return '₹${_fmtNum(discountValue)} FLAT OFF';
        }
        final cap = maxDiscountAmount != null && maxDiscountAmount! > 0
            ? ' up to ₹${_fmtNum(maxDiscountAmount!)}'
            : '';
        return '${_fmtNum(discountValue)}% OFF$cap';
      case 'custom':
        if (customRuleMode == 'tiered' && tieredRules.isNotEmpty) {
          final sorted = [...tieredRules]..sort((a, b) => b.discountValue.compareTo(a.discountValue));
          final top = sorted.first;
          return top.discountType == 'flat'
              ? 'Up to ₹${_fmtNum(top.discountValue)} OFF'
              : 'Up to ${_fmtNum(top.discountValue)}% OFF';
        }
        if (customRuleMode == 'bogo') {
          return 'Buy $buyQuantity Get $giftQuantity FREE';
        }
        if (customRuleMode == 'free_gift') {
          return freeGiftProductName.isNotEmpty ? 'FREE $freeGiftProductName' : 'FREE Gift';
        }
        if (customRuleMode == 'flat') {
          return '₹${_fmtNum(discountValue)} OFF';
        }
        final cap = maxDiscountAmount != null && maxDiscountAmount! > 0
            ? ' up to ₹${_fmtNum(maxDiscountAmount!)}'
            : '';
        return '${_fmtNum(discountValue)}% OFF$cap';
      case 'flat':
        return '₹${_fmtNum(discountValue)} FLAT OFF';
      case 'percentage':
      case 'percent':
      case 'cashback':
      default:
        final cap = maxDiscountAmount != null && maxDiscountAmount! > 0
            ? ' up to ₹${_fmtNum(maxDiscountAmount!)}'
            : '';
        return '${_fmtNum(discountValue)}% OFF$cap';
    }
  }

  bool get isFeedbackExclusive =>
      feedbackOnly ||
      rewardSource == 'feedback' ||
      rewardSource == 'google_review';

  bool get isPublicProfileVisible => showInProfile && !isFeedbackExclusive;

  bool matchesFeedbackPhone(String phone) {
    if (!isFeedbackExclusive) return true;
    String normalize(String value) {
      var digits = value.replaceAll(RegExp(r'\D'), '');
      if (digits.startsWith('00')) digits = digits.substring(2);
      if (digits.length == 11 && digits.startsWith('0')) digits = digits.substring(1);
      return digits.length == 10 ? '91$digits' : digits;
    }
    final key = normalize(phone);
    return key.length >= 10 && key == normalize(eligibleCustomerPhone);
  }

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    final orderTypes = (json['orderTypes'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const ['dineIn', 'takeaway', 'delivery'];
    return CouponModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      campaignId: json['campaignId']?.toString(),
      code: (json['code'] ?? '').toString().toUpperCase(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      discountType: (json['discountType'] ?? 'percentage').toString(),
      rewardScope: (json['rewardScope'] ?? 'whole_bill').toString(),
      discountValue: (json['discountValue'] as num?)?.toDouble() ?? 0.0,
      maxDiscountAmount: (json['maxDiscountAmount'] as num?)?.toDouble(),
      minCartAmount: (json['minCartAmount'] as num?)?.toDouble() ?? 0.0,
      startDate: json['startDate'] != null ? DateTime.tryParse(json['startDate'].toString()) : null,
      endDate: json['endDate'] != null ? DateTime.tryParse(json['endDate'].toString()) : null,
      isActive: json['isActive'] ?? true,
      orderTypes: orderTypes,
      applicableCategories: (json['applicableCategories'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      applicableProducts: (json['applicableProducts'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      excludedProducts: (json['excludedProducts'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      customerEligibility: (json['customerEligibility'] ?? 'all').toString(),
      customerMinOrders: (json['customerMinOrders'] as num?)?.toInt() ?? 0,
      usageLimitPerCustomer: (json['usageLimitPerCustomer'] as num?)?.toInt() ?? 1,
      totalUsageLimit: (json['totalUsageLimit'] as num?)?.toInt() ?? 0,
      totalTimesUsed: (json['totalTimesUsed'] as num?)?.toInt() ?? 0,
      validDays: (json['validDays'] as List<dynamic>?)
              ?.map((e) => num.tryParse(e.toString())?.toInt() ?? 0)
              .toList() ??
          const [0, 1, 2, 3, 4, 5, 6],
      timeSlots: (json['timeSlots'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => CouponTimeSlot.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      termsAndConditions: (json['termsAndConditions'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      showInProfile: (json['feedbackOnly'] == true ||
              json['rewardSource'] == 'feedback' ||
              json['rewardSource'] == 'google_review')
          ? false
          : (json['showInProfile'] is bool ? json['showInProfile'] as bool : true),
      feedbackOnly: json['feedbackOnly'] == true ||
          json['rewardSource'] == 'feedback' ||
          json['rewardSource'] == 'google_review',
      rewardSource: (json['rewardSource'] ?? 'manual').toString(),
      eligibleCustomerPhone: (json['eligibleCustomerPhone'] ?? '').toString(),
      displayPosition: (json['displayPosition'] ?? 'offers_section').toString(),
      allowOnlineOrders: json['allowOnlineOrders'] is bool
          ? json['allowOnlineOrders'] as bool
          : (orderTypes.contains('delivery') || orderTypes.contains('takeaway')),
      allowTableQrOrders: json['allowTableQrOrders'] is bool
          ? json['allowTableQrOrders'] as bool
          : orderTypes.contains('dineIn'),
      allowPosOrders: json['allowPosOrders'] is bool ? json['allowPosOrders'] as bool : true,
      freeGiftProductId: (json['freeGiftProductId'] ?? '').toString(),
      freeGiftProductName: (json['freeGiftProductName'] ?? '').toString(),
      freeGiftProductPrice: (json['freeGiftProductPrice'] as num?)?.toDouble() ?? 0.0,
      giftQuantity: (json['giftQuantity'] as num?)?.toInt() ?? 1,
      buyProductId: (json['buyProductId'] ?? '').toString(),
      buyProductName: (json['buyProductName'] ?? '').toString(),
      buyQuantity: (json['buyQuantity'] as num?)?.toInt() ?? 1,
      bogoDiscountPercent: (json['bogoDiscountPercent'] as num?)?.toDouble() ?? 100.0,
      promoMode: (json['promoMode'] ?? 'percentage').toString(),
      customRuleMode: (json['customRuleMode'] ?? 'percentage').toString(),
      tieredRules: (json['tieredRules'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => CouponTierRule.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      stackable: json['stackable'] == true,
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null,
      updatedAt: json['updatedAt'] != null ? DateTime.tryParse(json['updatedAt'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (campaignId != null) 'campaignId': campaignId,
      'code': code.toUpperCase(),
      'title': title,
      'description': description,
      'discountType': discountType,
      'rewardScope': rewardScope,
      'discountValue': discountValue,
      if (maxDiscountAmount != null) 'maxDiscountAmount': maxDiscountAmount,
      'minCartAmount': minCartAmount,
      if (startDate != null) 'startDate': startDate!.toIso8601String(),
      if (endDate != null) 'endDate': endDate!.toIso8601String(),
      'isActive': isActive,
      'orderTypes': orderTypes,
      'applicableCategories': applicableCategories,
      'applicableProducts': applicableProducts,
      'excludedProducts': excludedProducts,
      'customerEligibility': customerEligibility,
      'customerMinOrders': customerMinOrders,
      'usageLimitPerCustomer': usageLimitPerCustomer,
      'totalUsageLimit': totalUsageLimit,
      'validDays': validDays,
      'timeSlots': timeSlots.map((e) => e.toJson()).toList(),
      'termsAndConditions': termsAndConditions,
      'showInProfile': feedbackOnly ? false : showInProfile,
      'feedbackOnly': feedbackOnly,
      'eligibleCustomerPhone': eligibleCustomerPhone,
      'rewardSource': feedbackOnly && rewardSource == 'manual' ? 'feedback' : rewardSource,
      'displayPosition': displayPosition,
      'allowOnlineOrders': allowOnlineOrders,
      'allowTableQrOrders': allowTableQrOrders,
      'allowPosOrders': allowPosOrders,
      if (freeGiftProductId.isNotEmpty) 'freeGiftProductId': freeGiftProductId,
      if (freeGiftProductName.isNotEmpty) 'freeGiftProductName': freeGiftProductName,
      if (freeGiftProductPrice > 0) 'freeGiftProductPrice': freeGiftProductPrice,
      'giftQuantity': giftQuantity,
      if (buyProductId.isNotEmpty) 'buyProductId': buyProductId,
      if (buyProductName.isNotEmpty) 'buyProductName': buyProductName,
      'buyQuantity': buyQuantity,
      'bogoDiscountPercent': bogoDiscountPercent,
      'promoMode': promoMode,
      'customRuleMode': customRuleMode,
      if (tieredRules.isNotEmpty)
        'tieredRules': tieredRules.map((e) => e.toJson()).toList(),
      'priority': priority,
      'stackable': stackable,
    };
  }

  CouponModel copyWith({
    String? id,
    String? campaignId,
    String? code,
    String? title,
    String? description,
    String? discountType,
    String? rewardScope,
    double? discountValue,
    double? maxDiscountAmount,
    bool clearMaxDiscount = false,
    double? minCartAmount,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    bool? isActive,
    List<String>? orderTypes,
    List<String>? applicableCategories,
    List<String>? applicableProducts,
    List<String>? excludedProducts,
    String? customerEligibility,
    int? customerMinOrders,
    int? usageLimitPerCustomer,
    int? totalUsageLimit,
    int? totalTimesUsed,
    List<int>? validDays,
    List<CouponTimeSlot>? timeSlots,
    List<String>? termsAndConditions,
    bool? showInProfile,
    bool? feedbackOnly,
    String? rewardSource,
    String? displayPosition,
    bool? allowOnlineOrders,
    bool? allowTableQrOrders,
    bool? allowPosOrders,
    String? freeGiftProductId,
    String? freeGiftProductName,
    double? freeGiftProductPrice,
    int? giftQuantity,
    String? buyProductId,
    String? buyProductName,
    int? buyQuantity,
    double? bogoDiscountPercent,
    String? promoMode,
    String? customRuleMode,
    List<CouponTierRule>? tieredRules,
    int? priority,
    bool? stackable,
  }) {
    return CouponModel(
      id: id ?? this.id,
      campaignId: campaignId ?? this.campaignId,
      code: code ?? this.code,
      title: title ?? this.title,
      description: description ?? this.description,
      discountType: discountType ?? this.discountType,
      rewardScope: rewardScope ?? this.rewardScope,
      discountValue: discountValue ?? this.discountValue,
      maxDiscountAmount: clearMaxDiscount ? null : (maxDiscountAmount ?? this.maxDiscountAmount),
      minCartAmount: minCartAmount ?? this.minCartAmount,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      isActive: isActive ?? this.isActive,
      orderTypes: orderTypes ?? this.orderTypes,
      applicableCategories: applicableCategories ?? this.applicableCategories,
      applicableProducts: applicableProducts ?? this.applicableProducts,
      excludedProducts: excludedProducts ?? this.excludedProducts,
      customerEligibility: customerEligibility ?? this.customerEligibility,
      customerMinOrders: customerMinOrders ?? this.customerMinOrders,
      usageLimitPerCustomer: usageLimitPerCustomer ?? this.usageLimitPerCustomer,
      totalUsageLimit: totalUsageLimit ?? this.totalUsageLimit,
      totalTimesUsed: totalTimesUsed ?? this.totalTimesUsed,
      validDays: validDays ?? this.validDays,
      timeSlots: timeSlots ?? this.timeSlots,
      termsAndConditions: termsAndConditions ?? this.termsAndConditions,
      showInProfile: (feedbackOnly ?? this.feedbackOnly)
          ? false
          : (showInProfile ?? this.showInProfile),
      feedbackOnly: feedbackOnly ?? this.feedbackOnly,
      eligibleCustomerPhone: eligibleCustomerPhone,
      rewardSource: rewardSource ?? this.rewardSource,
      displayPosition: displayPosition ?? this.displayPosition,
      allowOnlineOrders: allowOnlineOrders ?? this.allowOnlineOrders,
      allowTableQrOrders: allowTableQrOrders ?? this.allowTableQrOrders,
      allowPosOrders: allowPosOrders ?? this.allowPosOrders,
      freeGiftProductId: freeGiftProductId ?? this.freeGiftProductId,
      freeGiftProductName: freeGiftProductName ?? this.freeGiftProductName,
      freeGiftProductPrice: freeGiftProductPrice ?? this.freeGiftProductPrice,
      giftQuantity: giftQuantity ?? this.giftQuantity,
      buyProductId: buyProductId ?? this.buyProductId,
      buyProductName: buyProductName ?? this.buyProductName,
      buyQuantity: buyQuantity ?? this.buyQuantity,
      bogoDiscountPercent: bogoDiscountPercent ?? this.bogoDiscountPercent,
      promoMode: promoMode ?? this.promoMode,
      customRuleMode: customRuleMode ?? this.customRuleMode,
      tieredRules: tieredRules ?? this.tieredRules,
      priority: priority ?? this.priority,
      stackable: stackable ?? this.stackable,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

class CouponValidationResult {
  final bool valid;
  final bool campaignManaged;
  final String code;
  final double discountAmount;
  final String discountType;
  final double discountValue;
  final String message;
  final String? freeGiftName;
  final int freeGiftQty;
  final CouponModel? coupon;

  const CouponValidationResult({
    required this.valid,
    this.campaignManaged = false,
    this.code = '',
    this.discountAmount = 0.0,
    this.discountType = 'percentage',
    this.discountValue = 0.0,
    this.message = '',
    this.freeGiftName,
    this.freeGiftQty = 0,
    this.coupon,
  });

  factory CouponValidationResult.fromJson(Map<String, dynamic> json) {
    final data = json['data'] is Map<String, dynamic> ? json['data'] as Map<String, dynamic> : json;
    final details = data['coupon'] as Map<String, dynamic>?;
    return CouponValidationResult(
      valid: data['valid'] == true,
      campaignManaged: data['campaignManaged'] == true || details?['campaignId'] != null,
      code: (data['code'] ?? details?['code'] ?? '').toString(),
      discountAmount: (data['discountAmount'] as num?)?.toDouble() ?? 0.0,
      discountType: (data['discountType'] ?? details?['discountType'] ?? 'percentage').toString(),
      discountValue: ((data['discountValue'] ?? details?['discountValue']) as num?)?.toDouble() ?? 0.0,
      message: (data['message'] ?? json['message'] ?? '').toString(),
      freeGiftName: data['freeGiftName']?.toString() ?? details?['freeGiftProductName']?.toString(),
      freeGiftQty: (data['freeGiftQty'] as num?)?.toInt() ?? 0,
      coupon: details == null ? null : CouponModel.fromJson(details),
    );
  }
}

class CouponRedemptionModel {
  final String id;
  final String couponCode;
  final String? orderId;
  final String? customerPhone;
  final String? customerName;
  final double billAmount;
  final double discountAmount;
  final String cashierName;
  final DateTime? createdAt;

  const CouponRedemptionModel({
    required this.id,
    required this.couponCode,
    this.orderId,
    this.customerPhone,
    this.customerName,
    required this.billAmount,
    required this.discountAmount,
    this.cashierName = '',
    this.createdAt,
  });

  factory CouponRedemptionModel.fromJson(Map<String, dynamic> json) {
    return CouponRedemptionModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      couponCode: (json['couponCode'] ?? '').toString(),
      orderId: json['orderId']?.toString(),
      customerPhone: json['customerPhone']?.toString(),
      customerName: json['customerName']?.toString(),
      billAmount: (json['billAmount'] as num?)?.toDouble() ?? 0.0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0.0,
      cashierName: (json['cashierName'] ?? '').toString(),
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null,
    );
  }
}
