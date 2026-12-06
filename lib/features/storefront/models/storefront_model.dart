import '../../../core/models/coupon_model.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/models/restaurant_model.dart';
import '../../../core/models/extra_model.dart';
import '../../../core/models/order_model.dart';

enum BannerLifecycleStatus {
  active,
  scheduled,
  expired,
  draft,
}

class StorefrontBanner {
  final String id;
  final String tag;
  final String headline;
  final String subtitle;
  final String ctaText;
  final String imageUrl;
  final int accentColorHex;
  final int? gradientStartHex;
  final int? gradientEndHex;
  final String templateId; // 'weekend_offer' | 'special_offer' | 'new_menu' | 'happy_hours' | 'festive_offer' | 'blank'
  final String category; // 'offer' | 'new_menu' | 'event' | 'festive'
  final String redirectType; // 'online_order' | 'table_qr' | 'coupon' | 'category' | 'none'
  final String? redirectTarget;
  final String? couponCode;
  final String? discountText;
  final bool isActive;
  final bool showInOnlineStore;
  final bool showInTableQr;
  final int displayOrder;
  final DateTime? startDate;
  final DateTime? endDate;
  final DateTime? createdAt;

  const StorefrontBanner({
    required this.id,
    required this.tag,
    required this.headline,
    required this.subtitle,
    required this.ctaText,
    required this.imageUrl,
    this.accentColorHex = 0xFFFF5722,
    this.gradientStartHex,
    this.gradientEndHex,
    this.templateId = 'weekend_offer',
    this.category = 'offer',
    this.redirectType = 'online_order',
    this.redirectTarget,
    this.couponCode,
    this.discountText,
    this.isActive = true,
    this.showInOnlineStore = true,
    this.showInTableQr = true,
    this.displayOrder = 0,
    this.startDate,
    this.endDate,
    this.createdAt,
  });

  static DateTime _effectiveStart(DateTime dt) =>
      (dt.hour == 0 && dt.minute == 0 && dt.second == 0)
          ? DateTime(dt.year, dt.month, dt.day)
          : dt;

  static DateTime _effectiveEnd(DateTime dt) =>
      (dt.hour == 0 && dt.minute == 0 && dt.second == 0)
          ? DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999)
          : dt;

  BannerLifecycleStatus lifecycleAt([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    if (endDate != null && now.isAfter(_effectiveEnd(endDate!))) {
      return BannerLifecycleStatus.expired;
    }
    if (!isActive) return BannerLifecycleStatus.draft;
    if (startDate != null && now.isBefore(_effectiveStart(startDate!))) {
      return BannerLifecycleStatus.scheduled;
    }
    return BannerLifecycleStatus.active;
  }

  BannerLifecycleStatus get lifecycleStatus => lifecycleAt();
  bool get isLiveNow => lifecycleStatus == BannerLifecycleStatus.active;

  /// Returns true when the banner is currently active and enabled for the target storefront profile.
  bool isVisibleForChannel({required bool isTableQr}) {
    if (!isLiveNow) return false;
    return isTableQr ? showInTableQr : showInOnlineStore;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tag': tag,
      'headline': headline,
      'subtitle': subtitle,
      'ctaText': ctaText,
      'imageUrl': imageUrl,
      'accentColorHex': accentColorHex,
      if (gradientStartHex != null) 'gradientStartHex': gradientStartHex,
      if (gradientEndHex != null) 'gradientEndHex': gradientEndHex,
      'templateId': templateId,
      'category': category,
      'redirectType': redirectType,
      if (redirectTarget != null) 'redirectTarget': redirectTarget,
      'couponCode': couponCode,
      'discountText': discountText,
      'isActive': isActive,
      'showInOnlineStore': showInOnlineStore,
      'showInTableQr': showInTableQr,
      'displayOrder': displayOrder,
      if (startDate != null) 'startDate': startDate!.toIso8601String(),
      if (endDate != null) 'endDate': endDate!.toIso8601String(),
      'createdAt': createdAt?.toIso8601String(),
    };
  }

  factory StorefrontBanner.fromJson(Map<String, dynamic> json) {
    final visibleProfiles = (json['visibleProfiles'] as List?)
        ?.map((e) => e.toString().toLowerCase())
        .toList();
    return StorefrontBanner(
      id: json['id']?.toString() ?? '',
      tag: json['tag']?.toString() ?? '',
      headline: json['headline']?.toString() ?? '',
      subtitle: json['subtitle']?.toString() ?? '',
      ctaText: json['ctaText']?.toString() ?? '',
      imageUrl: json['imageUrl']?.toString() ?? '',
      accentColorHex: (json['accentColorHex'] as num?)?.toInt() ?? 0xFFFF5722,
      gradientStartHex: (json['gradientStartHex'] as num?)?.toInt(),
      gradientEndHex: (json['gradientEndHex'] as num?)?.toInt(),
      templateId: json['templateId']?.toString() ?? 'weekend_offer',
      category: json['category']?.toString() ?? 'offer',
      redirectType: json['redirectType']?.toString() ?? 'online_order',
      redirectTarget: json['redirectTarget']?.toString(),
      couponCode: json['couponCode']?.toString(),
      discountText: json['discountText']?.toString(),
      isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
      showInOnlineStore: json['showInOnlineStore'] is bool
          ? json['showInOnlineStore'] as bool
          : (visibleProfiles == null || visibleProfiles.contains('online_store')),
      showInTableQr: json['showInTableQr'] is bool
          ? json['showInTableQr'] as bool
          : (visibleProfiles == null || visibleProfiles.contains('table_qr')),
      displayOrder: (json['displayOrder'] as num?)?.toInt() ?? 0,
      startDate: json['startDate'] != null
          ? DateTime.tryParse(json['startDate'].toString())
          : null,
      endDate: json['endDate'] != null
          ? DateTime.tryParse(json['endDate'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }

  StorefrontBanner copyWith({
    String? id,
    String? tag,
    String? headline,
    String? subtitle,
    String? ctaText,
    String? imageUrl,
    int? accentColorHex,
    int? gradientStartHex,
    int? gradientEndHex,
    String? templateId,
    String? category,
    String? redirectType,
    String? redirectTarget,
    String? couponCode,
    String? discountText,
    bool? isActive,
    bool? showInOnlineStore,
    bool? showInTableQr,
    int? displayOrder,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    DateTime? createdAt,
  }) {
    return StorefrontBanner(
      id: id ?? this.id,
      tag: tag ?? this.tag,
      headline: headline ?? this.headline,
      subtitle: subtitle ?? this.subtitle,
      ctaText: ctaText ?? this.ctaText,
      imageUrl: imageUrl ?? this.imageUrl,
      accentColorHex: accentColorHex ?? this.accentColorHex,
      gradientStartHex: gradientStartHex ?? this.gradientStartHex,
      gradientEndHex: gradientEndHex ?? this.gradientEndHex,
      templateId: templateId ?? this.templateId,
      category: category ?? this.category,
      redirectType: redirectType ?? this.redirectType,
      redirectTarget: redirectTarget ?? this.redirectTarget,
      couponCode: couponCode ?? this.couponCode,
      discountText: discountText ?? this.discountText,
      isActive: isActive ?? this.isActive,
      showInOnlineStore: showInOnlineStore ?? this.showInOnlineStore,
      showInTableQr: showInTableQr ?? this.showInTableQr,
      displayOrder: displayOrder ?? this.displayOrder,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class ProductSizeOption {
  final String id;
  final String name; // e.g., 'Regular', 'Medium', 'Large'
  final String description; // e.g., '1-2 servings', '10% OFF'
  final double price;
  final double? originalPrice;
  final double? discountPercent;
  final int stock;

  const ProductSizeOption({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    this.originalPrice,
    this.discountPercent,
    this.stock = -1,
  });
}

class StorefrontAddonItem {
  final String id;
  final String name;
  final double price;
  final String imageUrl;
  bool isSelected;

  StorefrontAddonItem({
    required this.id,
    required this.name,
    required this.price,
    this.imageUrl = '',
    this.isSelected = false,
  });

  StorefrontAddonItem copyWith({bool? isSelected}) {
    return StorefrontAddonItem(
      id: id,
      name: name,
      price: price,
      imageUrl: imageUrl,
      isSelected: isSelected ?? this.isSelected,
    );
  }
}

class StorefrontCartItem {
  final String uid;
  final MenuItemModel item;
  ProductSizeOption? selectedSize;
  List<StorefrontAddonItem> selectedAddons;
  String instructions;
  int quantity;

  StorefrontCartItem({
    required this.uid,
    required this.item,
    this.selectedSize,
    List<StorefrontAddonItem>? selectedAddons,
    this.instructions = '',
    this.quantity = 1,
  }) : selectedAddons = selectedAddons ?? [];

  double get unitPrice {
    double base = selectedSize != null
        ? selectedSize!.price
        : item.effectivePrice;
    double addonsTotal = selectedAddons
        .where((a) => a.isSelected)
        .fold(0.0, (sum, a) => sum + a.price);
    return base + addonsTotal;
  }

  double get totalPrice => unitPrice * quantity;

  CartItemModel toCartItemModel() {
    final sizeStr = selectedSize != null ? ' (${selectedSize!.name})' : '';
    final addonsStr = selectedAddons.where((a) => a.isSelected).isNotEmpty
        ? ' + [${selectedAddons.where((a) => a.isSelected).map((a) => a.name).join(', ')}]'
        : '';
    final noteCombined = [
      if (sizeStr.isNotEmpty) sizeStr.trim(),
      if (addonsStr.isNotEmpty) addonsStr.trim(),
      if (instructions.trim().isNotEmpty) 'Note: ${instructions.trim()}',
    ].join(' • ');

    final adjustedItem = item.copyWith(
      variants: const [],
      price: unitPrice,
      salePrice: unitPrice,
      name: '${item.name}$sizeStr',
    );

    return CartItemModel(
      item: adjustedItem,
      quantity: quantity,
      note: noteCombined.isNotEmpty ? noteCombined : null,
    );
  }
}

class StorefrontTableInfo {
  final bool isValid;
  final String tableCode;
  final int? tableNumber;
  final String name;
  final String floor;
  final int capacity;
  final int totalTables;
  final String? error;
  final bool isTableOrdering;
  final String restaurantCode;

  const StorefrontTableInfo({
    this.isValid = true,
    required this.tableCode,
    this.tableNumber,
    this.name = '',
    this.floor = 'Ground Floor',
    this.capacity = 4,
    this.totalTables = 0,
    this.error,
    this.isTableOrdering = false,
    this.restaurantCode = '',
  });

  factory StorefrontTableInfo.fromJson(Map<String, dynamic> json) {
    return StorefrontTableInfo(
      isValid: json['isValid'] is bool ? json['isValid'] as bool : true,
      tableCode: json['tableCode']?.toString() ?? '',
      tableNumber: json['tableNumber'] is num
          ? (json['tableNumber'] as num).toInt()
          : int.tryParse(json['tableNumber']?.toString() ?? ''),
      name: json['name']?.toString() ?? '',
      floor: json['floor']?.toString() ?? 'Ground Floor',
      capacity: (json['capacity'] as num?)?.toInt() ?? 4,
      totalTables: (json['totalTables'] as num?)?.toInt() ?? 0,
      error: json['error']?.toString(),
      isTableOrdering: json['isTableOrdering'] == true,
      restaurantCode: json['restaurantCode']?.toString() ?? '',
    );
  }

  StorefrontTableInfo copyWith({
    bool? isValid,
    String? tableCode,
    int? tableNumber,
    String? name,
    String? floor,
    int? capacity,
    int? totalTables,
    String? error,
    bool? isTableOrdering,
    String? restaurantCode,
  }) {
    return StorefrontTableInfo(
      isValid: isValid ?? this.isValid,
      tableCode: tableCode ?? this.tableCode,
      tableNumber: tableNumber ?? this.tableNumber,
      name: name ?? this.name,
      floor: floor ?? this.floor,
      capacity: capacity ?? this.capacity,
      totalTables: totalTables ?? this.totalTables,
      error: error,
      isTableOrdering: isTableOrdering ?? this.isTableOrdering,
      restaurantCode: restaurantCode ?? this.restaurantCode,
    );
  }
}

class StorefrontData {
  final RestaurantModel restaurant;
  final List<String> categories;
  final List<MenuItemModel> menuItems;
  final List<ExtraModel> addOns;
  final List<StorefrontBanner> banners;
  final bool isOnline;
  final int themeColorHex;
  final int? themeColorEndHex;
  final StorefrontTableInfo? tableInfo;
  final double? rating;
  final String reviewCount;
  final String deliveryEta;
  final String pickupEta;
  final List<CouponModel>? coupons;

  const StorefrontData({
    required this.restaurant,
    required this.categories,
    required this.menuItems,
    required this.addOns,
    required this.banners,
    this.isOnline = true,
    this.themeColorHex = 0xFFE65100,
    this.themeColorEndHex,
    this.tableInfo,
    this.rating,
    this.reviewCount = '',
    this.deliveryEta = '',
    this.pickupEta = '',
    this.coupons,
  });

  bool get hasGradient =>
      themeColorEndHex != null && themeColorEndHex != themeColorHex;

  StorefrontData copyWith({
    RestaurantModel? restaurant,
    List<String>? categories,
    List<MenuItemModel>? menuItems,
    List<ExtraModel>? addOns,
    List<StorefrontBanner>? banners,
    bool? isOnline,
    int? themeColorHex,
    int? themeColorEndHex,
    StorefrontTableInfo? tableInfo,
    bool clearTable = false,
    List<CouponModel>? coupons,
  }) {
    return StorefrontData(
      restaurant: restaurant ?? this.restaurant,
      categories: categories ?? this.categories,
      menuItems: menuItems ?? this.menuItems,
      addOns: addOns ?? this.addOns,
      banners: banners ?? this.banners,
      isOnline: isOnline ?? this.isOnline,
      themeColorHex: themeColorHex ?? this.themeColorHex,
      themeColorEndHex: themeColorEndHex ?? this.themeColorEndHex,
      tableInfo: clearTable ? null : (tableInfo ?? this.tableInfo),
      rating: rating,
      reviewCount: reviewCount,
      deliveryEta: deliveryEta,
      pickupEta: pickupEta,
      coupons: coupons ?? this.coupons,
    );
  }
}
