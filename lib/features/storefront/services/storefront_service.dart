import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/models/restaurant_model.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/models/extra_model.dart';
import '../../../core/models/order_model.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/services/firestore_service.dart';
import '../models/storefront_model.dart';
import 'storefront_order_service.dart';

class StorefrontService {
  static final StorefrontService _instance = StorefrontService._internal();
  factory StorefrontService() => _instance;
  StorefrontService._internal();

  final DatabaseService _db = DatabaseService();
  final ApiClient _apiClient = ApiClient();
  final Map<String, String> _categoryCache = {};

  String? getCachedCategory(String slug) =>
      _categoryCache[slug.trim().toLowerCase()];

  void cacheCategory(String slug, String category) {
    if (slug.isNotEmpty && category.isNotEmpty) {
      _categoryCache[slug.trim().toLowerCase()] = category.trim();
    }
  }

  final Map<String, StorefrontData> _brandCache = {};
  final Map<(String, String, String), StorefrontTableInfo> _verifiedTables = {};

  static const Duration _diskSnapshotTtl = Duration(hours: 24);
  static const int _maxDiskSnapshotChars = 512000;

  String _brandCacheKey(String slug, {required bool isTableQr}) =>
      '${slug.trim().toLowerCase()}::${isTableQr ? 'table_qr' : 'online'}';

  String _diskSnapshotKey(String slug, {required bool isTableQr}) =>
      'sf_snapshot_v1_${slug.trim().toLowerCase()}_${isTableQr ? 'table_qr' : 'online'}';

  StorefrontData? cachedStorefront(String slug, {bool isTableQr = false}) =>
      _brandCache[_brandCacheKey(slug, isTableQr: isTableQr)] ??
      _brandCache[_brandCacheKey(slug, isTableQr: !isTableQr)];

  /// Loads a cached storefront snapshot from local disk for instant warm-start rendering.
  /// Never restores stale table validation across scans.
  Future<StorefrontData?> loadPersistentSnapshot(
    String slug, {
    bool isTableQr = false,
  }) async {
    final cleanSlug = slug.trim().toLowerCase();
    if (cleanSlug.isEmpty || cleanSlug == 'preview') return null;

    final inMemory = cachedStorefront(cleanSlug, isTableQr: isTableQr);
    if (inMemory != null) return inMemory;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_diskSnapshotKey(cleanSlug, isTableQr: isTableQr)) ??
          prefs.getString(_diskSnapshotKey(cleanSlug, isTableQr: !isTableQr));
      if (raw == null || raw.isEmpty) return null;

      final wrapper = jsonDecode(raw);
      if (wrapper is! Map) return null;
      final savedAtMs = (wrapper['savedAtMs'] as num?)?.toInt() ?? 0;
      if (savedAtMs <= 0 ||
          DateTime.now().millisecondsSinceEpoch - savedAtMs >
              _diskSnapshotTtl.inMilliseconds) {
        return null;
      }
      final payload = wrapper['payload'];
      if (payload is! Map) return null;

      final parsed = _parseStorefrontPayload(
        Map<String, dynamic>.from(payload),
        isTableQr: isTableQr,
        includeTableInfo: false,
      );
      _cacheStorefrontData(cleanSlug, parsed, isTableQr: isTableQr);
      return parsed;
    } catch (_) {
      return null;
    }
  }

  void _cacheStorefrontData(
    String cleanSlug,
    StorefrontData data, {
    required bool isTableQr,
  }) {
    final key = _brandCacheKey(cleanSlug, isTableQr: isTableQr);
    _brandCache[key] = data.copyWith(clearTable: true);
    if (_brandCache.length > 16) _brandCache.remove(_brandCache.keys.first);
  }

  Future<void> _persistDiskSnapshot(
    String cleanSlug,
    Map<String, dynamic> payload, {
    required bool isTableQr,
  }) async {
    if (cleanSlug.isEmpty || cleanSlug == 'preview') return;
    try {
      final sanitized = Map<String, dynamic>.from(payload)..remove('table');
      final encoded = jsonEncode({
        'savedAtMs': DateTime.now().millisecondsSinceEpoch,
        'payload': sanitized,
      });
      if (encoded.length > _maxDiskSnapshotChars) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _diskSnapshotKey(cleanSlug, isTableQr: isTableQr),
        encoded,
      );
    } catch (_) {}
  }

  StorefrontData _parseStorefrontPayload(
    Map<String, dynamic> json, {
    required bool isTableQr,
    bool includeTableInfo = true,
  }) {
    if (json['restaurant'] is! Map) {
      throw StateError('Restaurant profile is missing.');
    }
    final profile = Map<String, dynamic>.from(json['restaurant'] as Map);
    profile['openingTime'] ??= '';
    profile['closingTime'] ??= '';
    profile['likesCount'] ??= 0;
    final restaurant = RestaurantModel.fromJson(profile);
    final items = (json['products'] as List? ?? [])
        .whereType<Map>()
        .map(
          (item) => MenuItemModel.fromJson({
            ...Map<String, dynamic>.from(item),
            'rating': item['rating'] ?? 0,
          }),
        )
        .toList();
    final categories = (json['categories'] as List? ?? [])
        .map((c) => c.toString())
        .where((c) => c.trim().isNotEmpty && c != 'All')
        .toSet();
    categories.addAll(
      items.map((item) => item.category).where((c) => c.trim().isNotEmpty),
    );
    final List<CouponModel>? parsedCoupons = json['coupons'] is List
        ? (json['coupons'] as List)
            .whereType<Map>()
            .map((row) => CouponModel.fromJson(Map<String, dynamic>.from(row)))
            .where((c) => c.showInProfile && c.isCurrentlyActive)
            .toList()
        : null;
    return StorefrontData(
      restaurant: restaurant,
      categories: ['All', ...categories],
      menuItems: items,
      addOns: (json['addons'] as List? ?? [])
          .whereType<Map>()
          .map((a) => ExtraModel.fromJson(Map<String, dynamic>.from(a)))
          .toList(),
      banners: _filterBannersForChannel(
        (json['banners'] as List? ?? [])
            .whereType<Map>()
            .map((b) => StorefrontBanner.fromJson(Map<String, dynamic>.from(b))),
        isTableQr: isTableQr,
      ),
      isOnline: json['isOnline'] as bool? ?? restaurant.isStorefrontOnline,
      themeColorHex:
          (json['themeColorHex'] as num?)?.toInt() ??
          restaurant.storefrontThemeColor,
      themeColorEndHex:
          (json['themeColorEndHex'] as num?)?.toInt() ??
          restaurant.storefrontThemeColorEnd,
      tableInfo: includeTableInfo && json['table'] is Map
          ? StorefrontTableInfo.fromJson(
              Map<String, dynamic>.from(json['table'] as Map),
            )
          : null,
      rating: (profile['rating'] as num?)?.toDouble(),
      reviewCount: profile['reviewCount']?.toString() ?? '',
      deliveryEta: json['deliveryEta']?.toString() ?? '',
      pickupEta: json['pickupEta']?.toString() ?? '',
      coupons: parsedCoupons,
    );
  }

  List<StorefrontBanner> _filterBannersForChannel(
    Iterable<StorefrontBanner> banners, {
    required bool isTableQr,
  }) {
    final list = banners
        .where((b) => b.isVisibleForChannel(isTableQr: isTableQr))
        .toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return list;
  }
  Future<RestaurantModel> loadBranding(String slug) async {
    final response = await _apiClient.get(
      ApiEndpoints.storefront(slug.trim().toLowerCase()),
      queryParameters: {'brandingOnly': 'true'},
    );
    final json = Map<String, dynamic>.from(
      response['data']['restaurant'] as Map,
    );
    return RestaurantModel.fromJson({
      ...json,
      'openingTime': json['openingTime'] ?? '',
      'closingTime': json['closingTime'] ?? '',
      'likesCount': 0,
    });
  }

  StorefrontData _buildLocalStorefrontData({
    required RestaurantModel restaurant,
    required bool isTableQr,
    StorefrontTableInfo? tableInfo,
  }) {
    return StorefrontData(
      restaurant: restaurant,
      categories: ['All', ..._db.categories.where((c) => c != 'All')],
      menuItems: List.of(_db.menuItems),
      addOns: List.of(_db.extras),
      banners: _filterBannersForChannel(
        _db.storefrontBanners,
        isTableQr: isTableQr,
      ),
      isOnline: _db.isStorefrontOnline,
      themeColorHex: _db.storefrontThemeColor,
      themeColorEndHex: _db.storefrontThemeColorEnd,
      tableInfo: tableInfo,
    );
  }

  RestaurantModel? _buildPreviewFallbackRestaurant(String cleanSlug) {
    final user = _db.currentUser;
    final hasLocalPreviewData = user != null ||
        _db.menuItems.isNotEmpty ||
        cleanSlug.isEmpty ||
        cleanSlug == 'preview';
    if (!hasLocalPreviewData) return null;
    final displayName = (user?.companyName?.trim().isNotEmpty == true)
        ? user!.companyName!.trim()
        : (user?.name.trim().isNotEmpty == true
            ? user!.name.trim()
            : 'Apna POS Store');
    final resolvedSlug = (cleanSlug.isNotEmpty && cleanSlug != 'preview')
        ? cleanSlug
        : RestaurantModel.slugify(displayName);
    return RestaurantModel(
      id: user?.businessId ?? 'rest_${user?.id ?? 'preview'}',
      name: displayName,
      companyName: user?.companyName ?? displayName,
      tagline: 'Freshly prepared • Order online',
      phone: user?.phone ?? '',
      address: '',
      cuisineType: 'Multi-Cuisine',
      services: const ['Dine In', 'Takeaway', 'Delivery'],
      slug: resolvedSlug,
    );
  }

  /// Public storefronts always load from their own API. Local data is preview-only or offline backup.
  Future<StorefrontData> loadStorefront(
    String slug, {
    String? tableCode,
    String? restaurantCode,
    bool preview = false,
  }) async {
    final cleanSlug = slug.trim().toLowerCase();
    final requestedTable = tableCode?.trim().toUpperCase() ?? '';
    final tableKey = (
      cleanSlug,
      restaurantCode?.trim().toUpperCase() ?? '',
      requestedTable,
    );
    StorefrontTableInfo? fallbackTable() {
      if (requestedTable.isEmpty) return null;
      return _verifiedTables[tableKey] ??
          StorefrontTableInfo(
            isValid: false,
            tableCode: requestedTable,
            error: 'This table could not be verified. Pull down to retry.',
          );
    }
    final local = _db.restaurant;
    final bool isLocalMatch = local != null &&
        (preview ||
            cleanSlug == 'preview' ||
            cleanSlug == local.storefrontSlug.trim().toLowerCase() ||
            cleanSlug == local.id.trim().toLowerCase() ||
            cleanSlug ==
                local.name
                    .trim()
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9]+'), '-'));

    StorefrontTableInfo? buildPreviewTable() {
      if (tableCode == null || tableCode.trim().isEmpty) return null;
      final cleanTable = tableCode.trim().toUpperCase();
      final parsedNum =
          int.tryParse(cleanTable.replaceAll(RegExp(r'[^0-9]'), ''));
      final matched = _db.tables
          .where(
            (t) =>
                (parsedNum != null && t.tableNumber == parsedNum) ||
                cleanTable == 'T${t.tableNumber.toString().padLeft(2, '0')}' ||
                t.name.toUpperCase().replaceAll(' ', '') ==
                    cleanTable.replaceAll(' ', ''),
          )
          .firstOrNull;
      final totalTables = _db.tables.isNotEmpty ? _db.tables.length : 20;
      return StorefrontTableInfo(
        isValid: true,
        tableCode: cleanTable,
        tableNumber: matched?.tableNumber ?? parsedNum ?? 1,
        name: matched?.name ?? 'Table ${parsedNum ?? 1}',
        floor: matched?.floor ?? 'Ground Floor',
        capacity: matched?.capacity ?? 4,
        isTableOrdering: true,
        restaurantCode: restaurantCode ?? 'R1',
        totalTables: totalTables,
      );
    }

    // Fast local resolve for merchant in-app previews
    if (preview && local != null) {
      return _buildLocalStorefrontData(
        restaurant: local,
        isTableQr: requestedTable.isNotEmpty,
        tableInfo: buildPreviewTable(),
      );
    }
    if (preview && (cleanSlug.isEmpty || cleanSlug == 'preview')) {
      final fallbackRest = _buildPreviewFallbackRestaurant(cleanSlug);
      if (fallbackRest != null) {
        return _buildLocalStorefrontData(
          restaurant: fallbackRest,
          isTableQr: requestedTable.isNotEmpty,
          tableInfo: buildPreviewTable(),
        );
      }
    }

    // 1. Primary: Fetch live data from backend
    try {
      if (cleanSlug.isEmpty) {
        throw StateError('Storefront link slug is empty.');
      }
      final response = await _apiClient.get(
        ApiEndpoints.storefront(cleanSlug),
        queryParameters: {
          if (tableCode?.trim().isNotEmpty == true) 'T': tableCode!.trim(),
          if (restaurantCode?.trim().isNotEmpty == true)
            'R': restaurantCode!.trim(),
        },
      );
      if (response['data'] is! Map) {
        throw StateError('The restaurant menu is unavailable.');
      }
      final json = Map<String, dynamic>.from(response['data'] as Map);
      final data = _parseStorefrontPayload(
        json,
        isTableQr: requestedTable.isNotEmpty,
        includeTableInfo: true,
      );
      if (requestedTable.isNotEmpty) {
        _verifiedTables.remove(tableKey);
        if (data.tableInfo case final table?) {
          _verifiedTables[tableKey] = table;
          if (_verifiedTables.length > 32) {
            _verifiedTables.remove(_verifiedTables.keys.first);
          }
        }
      }
      _cacheStorefrontData(
        cleanSlug,
        data,
        isTableQr: requestedTable.isNotEmpty,
      );
      unawaited(
        _persistDiskSnapshot(
          cleanSlug,
          json,
          isTableQr: requestedTable.isNotEmpty,
        ),
      );
      cacheCategory(cleanSlug, data.restaurant.cuisineType);
      return data;
    } catch (apiError) {
      debugPrint('[StorefrontService] Primary API error: $apiError');
      final channelCacheKey = _brandCacheKey(
        cleanSlug,
        isTableQr: requestedTable.isNotEmpty,
      );
      final alternateCacheKey = _brandCacheKey(
        cleanSlug,
        isTableQr: requestedTable.isEmpty,
      );

      // Fallback 1: Memory cache (isolated per storefront channel; falls back to alternate channel brand cache with channel banner filtering)
      if (_brandCache.containsKey(channelCacheKey)) {
        debugPrint('[StorefrontService] Serving from memory brand cache for $channelCacheKey');
        return _brandCache[channelCacheKey]!.copyWith(tableInfo: fallbackTable());
      }
      if (_brandCache.containsKey(alternateCacheKey)) {
        final cached = _brandCache[alternateCacheKey]!;
        debugPrint('[StorefrontService] Serving brand cache from $alternateCacheKey filtered for $channelCacheKey');
        return StorefrontData(
          restaurant: cached.restaurant,
          categories: cached.categories,
          menuItems: cached.menuItems,
          addOns: cached.addOns,
          banners: _filterBannersForChannel(
            cached.banners,
            isTableQr: requestedTable.isNotEmpty,
          ),
          isOnline: cached.isOnline,
          themeColorHex: cached.themeColorHex,
          themeColorEndHex: cached.themeColorEndHex,
          tableInfo: fallbackTable(),
          rating: cached.rating,
          reviewCount: cached.reviewCount,
          deliveryEta: cached.deliveryEta,
          pickupEta: cached.pickupEta,
          coupons: cached.coupons,
        );
      }

      // Fallback 1b: Persistent disk snapshot when offline/transient network failure on repeat visit
      final diskSnapshot = await loadPersistentSnapshot(
        cleanSlug,
        isTableQr: requestedTable.isNotEmpty,
      );
      if (diskSnapshot != null) {
        debugPrint('[StorefrontService] Serving from disk snapshot for $cleanSlug');
        return diskSnapshot.copyWith(tableInfo: fallbackTable());
      }

      // Fallback 2: Local POS database
      if (isLocalMatch) {
        debugPrint('[StorefrontService] Serving from local POS database for $cleanSlug');
        return _buildLocalStorefrontData(
          restaurant: local,
          isTableQr: requestedTable.isNotEmpty,
          tableInfo: fallbackTable(),
        );
      }

      // Fallback 3: Cloud Firestore
      try {
        debugPrint('[StorefrontService] Attempting Firestore fallback for $cleanSlug');
        final firestoreRest =
            await FirestoreService().getRestaurantBySlug(cleanSlug);
        if (firestoreRest != null) {
          final menuData =
              await FirestoreService().getStorefrontMenu(firestoreRest.id);
          final rawItems = (menuData?['items'] as List? ?? []);
          final items = rawItems
              .whereType<Map>()
              .map((m) => MenuItemModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          final cats = (menuData?['categories'] as List? ?? [])
              .map((c) => c.toString())
              .where((c) => c.trim().isNotEmpty && c != 'All')
              .toSet();
          cats.addAll(items.map((i) => i.category).where((c) => c.trim().isNotEmpty));
          final rawBanners =
              await FirestoreService().getStorefrontBanners(firestoreRest.id);
          final banners = _filterBannersForChannel(
            rawBanners,
            isTableQr: requestedTable.isNotEmpty,
          );
          final settings =
              await FirestoreService().getStorefrontSettings(firestoreRest.id);

          final data = StorefrontData(
            restaurant: firestoreRest,
            categories: ['All', ...cats],
            menuItems: items,
            addOns: const [],
            banners: banners,
            isOnline:
                settings?['isStorefrontOnline'] as bool? ??
                firestoreRest.isStorefrontOnline,
            themeColorHex:
                (settings?['storefrontThemeColor'] as num?)?.toInt() ??
                firestoreRest.storefrontThemeColor,
            themeColorEndHex:
                (settings?['storefrontThemeColorEnd'] as num?)?.toInt() ??
                firestoreRest.storefrontThemeColorEnd,
            tableInfo: fallbackTable(),
          );
          _brandCache[channelCacheKey] = data.copyWith(clearTable: true);
          return data;
        }
      } catch (firestoreError) {
        debugPrint(
          '[StorefrontService] Firestore fallback error: $firestoreError',
        );
      }

      if (preview) {
        final previewRest = _buildPreviewFallbackRestaurant(cleanSlug);
        if (previewRest != null) {
          return _buildLocalStorefrontData(
            restaurant: previewRest,
            isTableQr: requestedTable.isNotEmpty,
            tableInfo: buildPreviewTable(),
          );
        }
      }

      rethrow;
    }
  }

  /// Submit customer online order
  Future<bool> submitOrder({
    required RestaurantModel restaurant,
    required OrderType orderType,
    required List<StorefrontCartItem> cartItems,
    required String customerName,
    required String customerPhone,
    required String deliveryAddress,
    required double subtotal,
    required double taxAmount,
    required double deliveryFee,
    required double totalAmount,
    required String paymentMethod,
    String specialNote = '',
    String? tableNumber,
  }) async {
    final orderNumber =
        'ONL-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final nowIso = DateTime.now().toIso8601String();
    final bool isDineIn =
        orderType == OrderType.dineIn ||
        (tableNumber != null && tableNumber.trim().isNotEmpty);
    const bool resolvedIsPaid = false;
    const String resolvedPaymentStatus = 'pending';
    final String resolvedPaymentMethod = isDineIn
        ? 'Pay at Counter / Table'
        : paymentMethod;

    final order = OrderModel(
      id: 'ord_onl_${DateTime.now().millisecondsSinceEpoch}',
      orderNumber: orderNumber,
      orderType: isDineIn ? OrderType.dineIn : orderType,
      tableNumber: tableNumber?.trim(),
      status: OrderStatus.pending,
      items: cartItems.map((c) => c.toCartItemModel()).toList(),
      subtotal: subtotal,
      taxAmount: taxAmount,
      deliveryCharge: isDineIn ? 0.0 : deliveryFee,
      totalAmount: totalAmount,
      paymentMethod: resolvedPaymentMethod,
      paymentStatus: resolvedPaymentStatus,
      isPaid: resolvedIsPaid,
      deliveryAddress: orderType == OrderType.delivery
          ? deliveryAddress
          : (isDineIn ? 'Table ${tableNumber?.trim() ?? "Dine-In"}' : null),
      createdAt: nowIso,
      customerName: customerName,
      customerPhone: customerPhone,
      orderSource: 'storefront',
      notes: specialNote.trim().isNotEmpty ? specialNote.trim() : null,
    );

    try {
      final savedOrder = await StorefrontOrderService().submit(order, restaurant, notes: specialNote);
      await _db.placeOnlineStorefrontOrder(savedOrder, skipFirestoreSync: true, showIncomingAlert: false);
      return true;
    } catch (error) {
      debugPrint('[StorefrontService] Restaurant order submission failed: $error');
      return false;
    }
  }
}
