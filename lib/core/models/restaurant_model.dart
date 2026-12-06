import '../navigation/storefront_route.dart';

import 'payment_settings_model.dart';

class RestaurantModel {
  final String id;
  final String name;
  final String tagline;
  final String phone;
  final String address;
  final String cuisineType;
  final String currencySymbol;
  final double taxRate; // e.g., 5.0 for 5% GST
  final double serviceCharge;
  final int tableCount;
  final bool isOnboarded;

  // New Business Settings fields
  final List<String> services; // e.g., ['Dine In', 'Takeaway', 'Delivery']
  final String billingType; // 'GST' or 'Non-GST'
  final String gstNumber; // e.g., '07AAAAA0000A1Z5'
  final String restaurantType; // 'Veg', 'Non-Veg', 'Both'
  final String openingTime; // '09:00 AM'
  final String closingTime; // '11:00 PM'
  final List<String> kitchenSections; // ['Main Kitchen', 'Beverages Bar']
  final String upiId; // Merchant UPI VPA ID e.g., 'merchant@upi' or '9876543210@paytm'
  final PaymentSettingsModel paymentSettings;
  final bool storefrontUpiAvailable;
  final String upiGatewayProvider; // 'paytm', 'razorpay', or ''
  final bool paytmConnected;
  final String posViewMode; // 'with_image' or 'without_image'
  final String managerPin; // Security / Manager PIN to clear running KOT carts & void orders (default: '1234')
  final bool enableChotuVoice; // Whether Chotu AI Voice assistant icon is enabled in POS

  // Delivery Settings fields
  final bool deliveryEnabled;
  final bool deliverySettingsConfigured;
  final String deliveryChargeMode; // 'standard' or 'free_all'
  final double deliveryBaseCharge; // Base charge for delivery (₹)
  final double deliveryBaseDistanceKm; // Distance covered by base fee (km)
  final double deliveryChargePerKm; // Additional charge per kilometer (₹/km)
  final bool freeDeliveryEnabled; // Whether free delivery above min order is enabled
  final double freeDeliveryMinOrder; // Minimum order value required for free delivery (₹)
  final double maxDeliveryDistanceKm; // Maximum serviceable delivery radius (km)
  final int deliveryPrepTimeMinutes; // Kitchen preparation time (mins)
  final String deliveryEstimatedTime; // Customer-facing delivery ETA label e.g. '30 – 45 mins'
  final String deliveryAvailabilityMode; // 'all_days' or 'custom'
  final List<String> deliveryAvailableDays; // ['Mon', 'Tue', ...]
  final String deliveryStartTime; // '09:00 AM'
  final String deliveryEndTime; // '11:00 PM'
  final double? outletLatitude;
  final double? outletLongitude;

  final String? logoUrl;
  final bool isSubscribed;
  final String companyName;
  final String slug;
  final bool isStorefrontOnline;
  final int storefrontThemeColor;
  final int? storefrontThemeColorEnd;
  final int likesCount;

  static String slugify(String text) {
    final clean = text.trim().toLowerCase();
    if (clean.isEmpty) return 'store';
    final replaced = clean.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return replaced.isNotEmpty ? replaced : 'store';
  }

  static List<String> normalizeServicesList(Iterable<dynamic> raw) {
    final normalized = <String>[];
    for (final entry in raw) {
      final token = entry.toString().trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
      String? canonical;
      if (token == 'dinein') {
        canonical = 'Dine In';
      } else if (token == 'takeaway') {
        canonical = 'Takeaway';
      } else if (token == 'delivery') {
        canonical = 'Delivery';
      }
      if (canonical != null && !normalized.contains(canonical)) {
        normalized.add(canonical);
      }
    }
    return normalized;
  }

  static String normalizeRestaurantType(String? raw) {
    final token = (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    if (token == 'veg' || token == 'pureveg') return 'Veg';
    if (token == 'nonveg') return 'Non-Veg';
    return 'Both';
  }

  static String normalizeBillingType(String? raw) {
    final token = (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    if (token == 'nogst' || token == 'nongst') return 'Non-GST';
    return 'GST';
  }

  String get storefrontSlug {
    if (slug.trim().isNotEmpty) return slug.trim();
    if (companyName.trim().isNotEmpty) return slugify(companyName);
    if (name.trim().isNotEmpty) return slugify(name);
    return id.isNotEmpty ? 'store-$id' : 'apna-store';
  }

  String get storefrontUrl => buildPublicStorefrontUri(storefrontSlug).toString();

  bool get showItemImages => posViewMode != 'without_image';

  RestaurantModel({
    required this.id,
    required this.name,
    this.companyName = '',
    this.slug = '',
    this.isStorefrontOnline = true,
    this.storefrontThemeColor = 0xFFE65100,
    this.storefrontThemeColorEnd,
    required this.tagline,
    required this.phone,
    required this.address,
    required this.cuisineType,
    this.currencySymbol = '₹',
    this.taxRate = 5.0,
    this.serviceCharge = 0.0,
    this.tableCount = 12,
    this.isOnboarded = false,
    this.isSubscribed = false,
    this.services = const ['Dine In'],
    this.billingType = 'GST',
    this.gstNumber = '',
    this.restaurantType = 'Both',
    this.openingTime = '09:00 AM',
    this.closingTime = '11:00 PM',
    this.kitchenSections = const ['Main Kitchen', 'Beverages Bar'],
    this.upiId = 'apnapos@upi',
    this.paymentSettings = const PaymentSettingsModel(),
    this.storefrontUpiAvailable = false,
    this.upiGatewayProvider = '',
    this.paytmConnected = false,
    this.posViewMode = 'with_image',
    this.managerPin = '1234',
    this.enableChotuVoice = true,
    this.deliveryEnabled = true,
    this.deliverySettingsConfigured = false,
    this.deliveryChargeMode = 'standard',
    this.deliveryBaseCharge = 0.0,
    this.deliveryBaseDistanceKm = 5.0,
    this.deliveryChargePerKm = 0.0,
    this.freeDeliveryEnabled = false,
    this.freeDeliveryMinOrder = 0.0,
    this.maxDeliveryDistanceKm = 10.0,
    this.deliveryPrepTimeMinutes = 20,
    this.deliveryEstimatedTime = '30 – 45 mins',
    this.deliveryAvailabilityMode = 'all_days',
    this.deliveryAvailableDays = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    this.deliveryStartTime = '09:00 AM',
    this.deliveryEndTime = '11:00 PM',
    this.outletLatitude,
    this.outletLongitude,
    this.likesCount = 1248,
    this.logoUrl,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'companyName': companyName,
        'slug': storefrontSlug,
        'isStorefrontOnline': isStorefrontOnline,
        'storefrontThemeColor': storefrontThemeColor,
        'storefrontThemeColorEnd': storefrontThemeColorEnd,
        'likesCount': likesCount,
        'tagline': tagline,
        'phone': phone,
        'address': address,
        'cuisineType': cuisineType,
        'currencySymbol': currencySymbol,
        'taxRate': taxRate,
        'serviceCharge': serviceCharge,
        'tableCount': tableCount,
        'isOnboarded': isOnboarded,
        'services': services,
        'billingType': billingType,
        'gstNumber': gstNumber,
        'restaurantType': restaurantType,
        'openingTime': openingTime,
        'closingTime': closingTime,
        'kitchenSections': kitchenSections,
        'upiId': upiId,
        'paymentSettings': paymentSettings.toJson(),
        'posViewMode': posViewMode,
        'managerPin': managerPin,
        'enableChotuVoice': enableChotuVoice,
        'deliveryEnabled': deliveryEnabled,
        'deliverySettingsConfigured': deliverySettingsConfigured,
        'deliveryChargeMode': deliveryChargeMode,
        'deliveryBaseCharge': deliveryBaseCharge,
        'deliveryBaseDistanceKm': deliveryBaseDistanceKm,
        'deliveryChargePerKm': deliveryChargePerKm,
        'freeDeliveryEnabled': freeDeliveryEnabled,
        'freeDeliveryMinOrder': freeDeliveryMinOrder,
        'maxDeliveryDistanceKm': maxDeliveryDistanceKm,
        'deliveryPrepTimeMinutes': deliveryPrepTimeMinutes,
        'deliveryEstimatedTime': deliveryEstimatedTime,
        'deliveryAvailabilityMode': deliveryAvailabilityMode,
        'deliveryAvailableDays': deliveryAvailableDays,
        'deliveryStartTime': deliveryStartTime,
        'deliveryEndTime': deliveryEndTime,
        if (outletLatitude != null) 'outletLatitude': outletLatitude,
        if (outletLongitude != null) 'outletLongitude': outletLongitude,
        'deliverySettings': {
          'enabled': deliveryEnabled,
          'configured': deliverySettingsConfigured,
          'chargeMode': deliveryChargeMode,
          'baseCharge': deliveryBaseCharge,
          'baseDistanceKm': deliveryBaseDistanceKm,
          'chargePerKm': deliveryChargePerKm,
          'freeDeliveryEnabled': freeDeliveryEnabled,
          'freeDeliveryMinOrder': freeDeliveryMinOrder,
          'maxDistanceKm': maxDeliveryDistanceKm,
          'preparationTimeMinutes': deliveryPrepTimeMinutes,
          'estimatedDeliveryTime': deliveryEstimatedTime,
          'availabilityMode': deliveryAvailabilityMode,
          'availableDays': deliveryAvailableDays,
          'startTime': deliveryStartTime,
          'endTime': deliveryEndTime,
        },
        'logoUrl': logoUrl,
        'isSubscribed': isSubscribed,
        'isSubscriptionActive': isSubscribed,
      };

  factory RestaurantModel.fromJson(Map<String, dynamic> json) {
    final ordSet = json['orderSettings'] is Map
        ? Map<String, dynamic>.from(json['orderSettings'] as Map)
        : null;
    final ordTax = ordSet != null && ordSet['tax'] is Map
        ? Map<String, dynamic>.from(ordSet['tax'] as Map)
        : null;
    final ds = (json['deliverySettings'] is Map ? json['deliverySettings'] : null) ??
        (ordSet != null && ordSet['deliverySettings'] is Map
            ? ordSet['deliverySettings']
            : null);
    final ordServicesMap = ordSet != null && ordSet['services'] is Map
        ? Map<String, dynamic>.from(ordSet['services'] as Map)
        : null;
    final List<String> resolvedServices;
    if (json['services'] is List) {
      final cleaned = normalizeServicesList(json['services'] as List);
      resolvedServices = cleaned.isNotEmpty ? cleaned : const ['Dine In'];
    } else if (ordServicesMap != null) {
      resolvedServices = <String>[
        if (ordServicesMap['dineIn'] == true) 'Dine In',
        if (ordServicesMap['takeaway'] == true) 'Takeaway',
        if (ordServicesMap['delivery'] == true) 'Delivery',
      ];
      if (resolvedServices.isEmpty) resolvedServices.add('Dine In');
    } else {
      resolvedServices = const ['Dine In'];
    }

    final resolvedBillingType = normalizeBillingType(
      (json['billingType'] ?? ordTax?['type'])?.toString(),
    );
    final resolvedGstNumber =
        (json['gstNumber'] ?? ordTax?['gstNumber'] ?? '').toString().trim();
    final double resolvedTaxRate = json['taxRate'] != null
        ? ((json['taxRate'] as num?)?.toDouble() ?? 5.0)
        : (resolvedBillingType == 'Non-GST'
            ? 0.0
            : ((ordTax?['percentage'] as num?)?.toDouble() ?? 5.0));
    final resolvedRestaurantType = normalizeRestaurantType(
      (json['restaurantType'] ?? ordSet?['restaurantType'])?.toString(),
    );
    final int resolvedTableCount = (json['tableCount'] as num?)?.toInt() ??
        (ordSet?['tableCount'] as num?)?.toInt() ??
        12;

    double? resolvedLat = (json['outletLatitude'] as num?)?.toDouble();
    double? resolvedLng = (json['outletLongitude'] as num?)?.toDouble();
    if ((resolvedLat == null || resolvedLng == null) &&
        json['address'] is Map &&
        json['address']['location'] is Map &&
        json['address']['location']['coordinates'] is List) {
      final coords = json['address']['location']['coordinates'] as List;
      if (coords.length >= 2) {
        final lng = (coords[0] as num?)?.toDouble();
        final lat = (coords[1] as num?)?.toDouble();
        if (lat != null && lng != null && (lat != 0 || lng != 0)) {
          resolvedLat = lat;
          resolvedLng = lng;
        }
      }
    }

    final bool resolvedDeliveryEnabled = json['deliveryEnabled'] is bool
        ? json['deliveryEnabled'] as bool
        : (ds != null && ds['enabled'] is bool
            ? ds['enabled'] as bool
            : (ordServicesMap != null && ds != null && ds['configured'] == true
                ? ordServicesMap['delivery'] == true
                : true));
    final bool resolvedConfigured = json['deliverySettingsConfigured'] == true ||
        (ds != null && ds['configured'] == true);
    final String rawEta = (json['deliveryEstimatedTime'] ??
            ds?['estimatedDeliveryTime'] ??
            json['deliveryEta'] ??
            (json['storefront'] is Map ? json['storefront']['deliveryEta'] : null) ??
            '')
        .toString()
        .trim();
    final List<String> resolvedDays = ((json['deliveryAvailableDays'] ?? ds?['availableDays']) as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    final resolvedUpiId = (json['upiId'] ??
            (json['orderSettings'] is Map ? json['orderSettings']['upiId'] : null) ??
            'apnapos@upi')
        .toString();
    final psRaw = (json['paymentSettings'] is Map ? json['paymentSettings'] : null) ??
        (json['orderSettings'] is Map && json['orderSettings']['paymentSettings'] is Map
            ? json['orderSettings']['paymentSettings']
            : null);
    final resolvedPaymentSettings = PaymentSettingsModel.fromJson(
      psRaw is Map ? Map<String, dynamic>.from(psRaw) : null,
      legacyUpiId: resolvedUpiId,
    );

    return RestaurantModel(
        id: json['id']?.toString() ?? json['_id']?.toString() ?? json['businessId']?.toString() ?? '',
        name: json['name'] ?? (json['profile'] is Map ? json['profile']['name'] : null) ?? 'Apna Restaurant',
        companyName: json['companyName']?.toString() ??
            (json['profile'] is Map ? json['profile']['companyName']?.toString() : null) ??
            '',
        tagline: json['tagline'] ?? 'Taste the Perfection',
        phone: json['phone'] ?? '+91 98765 43210',
        address: json['address'] ?? 'Connaught Place, New Delhi',
        cuisineType: json['cuisineType'] ?? 'Indian & Multi-Cuisine',
        currencySymbol: json['currencySymbol'] ?? '₹',
        taxRate: resolvedTaxRate,
        serviceCharge: (json['serviceCharge'] as num?)?.toDouble() ?? 0.0,
        tableCount: resolvedTableCount,
        isOnboarded: json['isOnboarded'] ?? false,
        isSubscribed: json['isSubscribed'] == true ||
            json['isSubscriptionActive'] == true ||
            json['isActive'] == true ||
            (json['subscription'] is Map &&
                (json['subscription']['isSubscriptionActive'] == true ||
                 json['subscription']['isActive'] == true ||
                 json['subscription']['isSubscribed'] == true ||
                 json['subscription']['status'] == 'active')) ||
            (json['premiumSubscription'] is Map &&
                (json['premiumSubscription']['isSubscriptionActive'] == true ||
                 json['premiumSubscription']['isActive'] == true ||
                 json['premiumSubscription']['isSubscribed'] == true ||
                 json['premiumSubscription']['status'] == 'active')),
        services: resolvedServices,
        billingType: resolvedBillingType,
        gstNumber: resolvedGstNumber,
        restaurantType: resolvedRestaurantType,
        openingTime: (json['openingTime'] ?? ordSet?['openingTime'] ?? '09:00 AM').toString(),
        closingTime: (json['closingTime'] ?? ordSet?['closingTime'] ?? '11:00 PM').toString(),
        kitchenSections:
            (json['kitchenSections'] as List?)?.map((e) => e.toString()).toList() ?? const ['Main Kitchen', 'Beverages Bar'],
        upiId: resolvedUpiId,
        paymentSettings: resolvedPaymentSettings,
        storefrontUpiAvailable: json['storefrontUpiAvailable'] == true,
        upiGatewayProvider: (json['upiGatewayProvider'] ?? '').toString(),
        paytmConnected: json['paytmConnected'] == true ||
            (json['paytmStatus'] is Map && json['paytmStatus']['connected'] == true),
        posViewMode: json['posViewMode'] ?? (json['orderSettings'] is Map ? json['orderSettings']['posViewMode'] : null) ?? 'with_image',
        managerPin: json['managerPin']?.toString().trim().isNotEmpty == true
            ? json['managerPin'].toString().trim()
            : (json['securityPin']?.toString().trim().isNotEmpty == true
                ? json['securityPin'].toString().trim()
                : '1234'),
        enableChotuVoice: json['enableChotuVoice'] ?? (json['orderSettings'] is Map ? json['orderSettings']['enableChotuVoice'] : null) ?? true,
        deliveryEnabled: resolvedDeliveryEnabled,
        deliverySettingsConfigured: resolvedConfigured,
        deliveryChargeMode: (json['deliveryChargeMode'] ?? ds?['chargeMode'] ?? 'standard').toString(),
        deliveryBaseCharge: (json['deliveryBaseCharge'] as num?)?.toDouble() ??
            (ds != null && ds['baseCharge'] != null ? (ds['baseCharge'] as num?)?.toDouble() : null) ??
            0.0,
        deliveryBaseDistanceKm: (json['deliveryBaseDistanceKm'] as num?)?.toDouble() ??
            (ds != null && ds['baseDistanceKm'] != null ? (ds['baseDistanceKm'] as num?)?.toDouble() : null) ??
            5.0,
        deliveryChargePerKm: (json['deliveryChargePerKm'] as num?)?.toDouble() ??
            (ds != null && ds['chargePerKm'] != null ? (ds['chargePerKm'] as num?)?.toDouble() : null) ??
            0.0,
        freeDeliveryEnabled: json['freeDeliveryEnabled'] == true || (ds != null && ds['freeDeliveryEnabled'] == true),
        freeDeliveryMinOrder: (json['freeDeliveryMinOrder'] as num?)?.toDouble() ??
            (ds != null && ds['freeDeliveryMinOrder'] != null ? (ds['freeDeliveryMinOrder'] as num?)?.toDouble() : null) ??
            0.0,
        maxDeliveryDistanceKm: (json['maxDeliveryDistanceKm'] as num?)?.toDouble() ??
            (ds != null && ds['maxDistanceKm'] != null ? (ds['maxDistanceKm'] as num?)?.toDouble() : null) ??
            10.0,
        deliveryPrepTimeMinutes: (json['deliveryPrepTimeMinutes'] as num?)?.toInt() ??
            (ds != null && ds['preparationTimeMinutes'] != null ? (ds['preparationTimeMinutes'] as num?)?.toInt() : null) ??
            20,
        deliveryEstimatedTime: rawEta.isNotEmpty ? rawEta : '30 – 45 mins',
        deliveryAvailabilityMode: (json['deliveryAvailabilityMode'] ?? ds?['availabilityMode'] ?? 'all_days').toString(),
        deliveryAvailableDays: resolvedDays.isNotEmpty ? resolvedDays : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
        deliveryStartTime: (json['deliveryStartTime'] ?? ds?['startTime'] ?? '09:00 AM').toString(),
        deliveryEndTime: (json['deliveryEndTime'] ?? ds?['endTime'] ?? '11:00 PM').toString(),
        outletLatitude: resolvedLat,
        outletLongitude: resolvedLng,
        logoUrl: json['logoUrl']?.toString() ??
            json['logo']?.toString() ??
            json['profileImage']?.toString() ??
            json['profileLogo']?.toString() ??
            json['profilePhotoPath']?.toString() ??
            (json['profile'] is Map ? (json['profile']['profileImage'] ?? json['profile']['logoUrl'] ?? json['profile']['logo'])?.toString() : null),
        slug: json['slug']?.toString() ??
            (json['profile'] is Map ? json['profile']['slug']?.toString() : null) ??
            '',
        isStorefrontOnline: json['isStorefrontOnline'] is bool
            ? json['isStorefrontOnline'] as bool
            : (json['isOnline'] is bool ? json['isOnline'] as bool : true),
        storefrontThemeColor: (json['storefrontThemeColor'] as num?)?.toInt() ?? 0xFFE65100,
        storefrontThemeColorEnd: (json['storefrontThemeColorEnd'] as num?)?.toInt(),
        likesCount: (json['likesCount'] as num?)?.toInt() ?? 1248,
      );
  }

  String? get businessId => id.isNotEmpty ? id : null;

  static const Object _sentinel = Object();

  RestaurantModel copyWith({
    String? id,
    String? name,
    String? companyName,
    String? slug,
    bool? isStorefrontOnline,
    int? storefrontThemeColor,
    Object? storefrontThemeColorEnd = _sentinel,
    int? likesCount,
    String? tagline,
    String? phone,
    String? address,
    String? cuisineType,
    String? currencySymbol,
    double? taxRate,
    double? serviceCharge,
    int? tableCount,
    bool? isOnboarded,
    bool? isSubscribed,
    List<String>? services,
    String? billingType,
    String? gstNumber,
    String? restaurantType,
    String? openingTime,
    String? closingTime,
    List<String>? kitchenSections,
    String? upiId,
    PaymentSettingsModel? paymentSettings,
    bool? storefrontUpiAvailable,
    String? upiGatewayProvider,
    bool? paytmConnected,
    String? posViewMode,
    String? managerPin,
    bool? enableChotuVoice,
    bool? deliveryEnabled,
    bool? deliverySettingsConfigured,
    String? deliveryChargeMode,
    double? deliveryBaseCharge,
    double? deliveryBaseDistanceKm,
    double? deliveryChargePerKm,
    bool? freeDeliveryEnabled,
    double? freeDeliveryMinOrder,
    double? maxDeliveryDistanceKm,
    int? deliveryPrepTimeMinutes,
    String? deliveryEstimatedTime,
    String? deliveryAvailabilityMode,
    List<String>? deliveryAvailableDays,
    String? deliveryStartTime,
    String? deliveryEndTime,
    Object? outletLatitude = _sentinel,
    Object? outletLongitude = _sentinel,
    String? logoUrl,
  }) {
    return RestaurantModel(
      id: id ?? this.id,
      name: name ?? this.name,
      companyName: companyName ?? this.companyName,
      slug: slug ?? this.slug,
      isStorefrontOnline: isStorefrontOnline ?? this.isStorefrontOnline,
      storefrontThemeColor: storefrontThemeColor ?? this.storefrontThemeColor,
      storefrontThemeColorEnd: identical(storefrontThemeColorEnd, _sentinel)
          ? this.storefrontThemeColorEnd
          : (storefrontThemeColorEnd as int?),
      tagline: tagline ?? this.tagline,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      cuisineType: cuisineType ?? this.cuisineType,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      taxRate: taxRate ?? this.taxRate,
      serviceCharge: serviceCharge ?? this.serviceCharge,
      tableCount: tableCount ?? this.tableCount,
      isOnboarded: isOnboarded ?? this.isOnboarded,
      isSubscribed: isSubscribed ?? this.isSubscribed,
      services: services ?? this.services,
      billingType: billingType ?? this.billingType,
      gstNumber: gstNumber ?? this.gstNumber,
      restaurantType: restaurantType ?? this.restaurantType,
      openingTime: openingTime ?? this.openingTime,
      closingTime: closingTime ?? this.closingTime,
      kitchenSections: kitchenSections ?? this.kitchenSections,
      upiId: upiId ?? this.upiId,
      paymentSettings: paymentSettings ?? this.paymentSettings,
      storefrontUpiAvailable: storefrontUpiAvailable ?? this.storefrontUpiAvailable,
      upiGatewayProvider: upiGatewayProvider ?? this.upiGatewayProvider,
      paytmConnected: paytmConnected ?? this.paytmConnected,
      posViewMode: posViewMode ?? this.posViewMode,
      managerPin: managerPin ?? this.managerPin,
      enableChotuVoice: enableChotuVoice ?? this.enableChotuVoice,
      deliveryEnabled: deliveryEnabled ?? this.deliveryEnabled,
      deliverySettingsConfigured: deliverySettingsConfigured ?? this.deliverySettingsConfigured,
      deliveryChargeMode: deliveryChargeMode ?? this.deliveryChargeMode,
      deliveryBaseCharge: deliveryBaseCharge ?? this.deliveryBaseCharge,
      deliveryBaseDistanceKm: deliveryBaseDistanceKm ?? this.deliveryBaseDistanceKm,
      deliveryChargePerKm: deliveryChargePerKm ?? this.deliveryChargePerKm,
      freeDeliveryEnabled: freeDeliveryEnabled ?? this.freeDeliveryEnabled,
      freeDeliveryMinOrder: freeDeliveryMinOrder ?? this.freeDeliveryMinOrder,
      maxDeliveryDistanceKm: maxDeliveryDistanceKm ?? this.maxDeliveryDistanceKm,
      deliveryPrepTimeMinutes: deliveryPrepTimeMinutes ?? this.deliveryPrepTimeMinutes,
      deliveryEstimatedTime: deliveryEstimatedTime ?? this.deliveryEstimatedTime,
      deliveryAvailabilityMode: deliveryAvailabilityMode ?? this.deliveryAvailabilityMode,
      deliveryAvailableDays: deliveryAvailableDays ?? this.deliveryAvailableDays,
      deliveryStartTime: deliveryStartTime ?? this.deliveryStartTime,
      deliveryEndTime: deliveryEndTime ?? this.deliveryEndTime,
      outletLatitude: identical(outletLatitude, _sentinel)
          ? this.outletLatitude
          : (outletLatitude as double?),
      outletLongitude: identical(outletLongitude, _sentinel)
          ? this.outletLongitude
          : (outletLongitude as double?),
      likesCount: likesCount ?? this.likesCount,
      logoUrl: logoUrl ?? this.logoUrl,
    );
  }
}
