import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/coupon/domain/coupon_engine.dart';
import '../database/database_service.dart';
import '../models/coupon_model.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import 'firestore_service.dart';

class CouponPaginatedResult {
  final List<CouponModel> coupons;
  final int total;
  final int page;
  final int totalPages;

  CouponPaginatedResult({
    required this.coupons,
    required this.total,
    required this.page,
    required this.totalPages,
  });
}

class CouponService {
  static final CouponService _instance = CouponService._internal();
  factory CouponService() => _instance;
  CouponService._internal();

  final _client = ApiClient();
  final _firestore = FirestoreService();
  final _db = DatabaseService();

  static const String _cacheKey = 'cached_coupons_list_v2';
  List<CouponModel> _cachedCoupons = [];
  bool _isCacheLoaded = false;

  /// In-memory cached coupons list for instantaneous 0ms display
  List<CouponModel> get cachedCoupons => List.unmodifiable(_cachedCoupons);

  /// Synchronize cached coupons with Cloud Firestore for multi-device sync
  Future<void> _syncToCloud() async {
    final restId = _db.restaurant?.id;
    if (restId != null && restId.isNotEmpty) {
      try {
        await _firestore.saveCoupons(restaurantId: restId, coupons: _cachedCoupons);
      } catch (e) {
        debugPrint('[CouponService] _syncToCloud notice: $e');
      }
    }
  }

  /// Merge remote Cloud Firestore coupons into local cache for multi-device sync
  Future<void> _mergeFromCloud() async {
    final restId = _db.restaurant?.id;
    if (restId != null && restId.isNotEmpty) {
      try {
        final cloudCoupons = await _firestore.getCoupons(restId);
        if (cloudCoupons.isNotEmpty) {
          for (final c in cloudCoupons) {
            final idx = _cachedCoupons.indexWhere((existing) => existing.id == c.id || existing.code == c.code);
            if (idx != -1) {
              _cachedCoupons[idx] = c;
            } else {
              _cachedCoupons.add(c);
            }
          }
          _saveCacheToPrefs();
        }
      } catch (e) {
        debugPrint('[CouponService] _mergeFromCloud notice: $e');
      }
    }
  }

  bool _isOfflineOrServerError(Object error) {
    if (error is! ApiException) return true;
    final status = error.statusCode;
    return status == null ||
        status >= 500 ||
        error.code == 'CONNECTION_ERROR' ||
        error.code == 'TIMEOUT' ||
        error.code == 'UNKNOWN_NETWORK_ERROR';
  }

  CouponModel? _findCachedCouponByCode(String code) {
    final upper = code.trim().toUpperCase();
    if (upper.isEmpty) return null;
    for (final c in _cachedCoupons) {
      if (c.code.trim().toUpperCase() == upper) {
        return c;
      }
    }
    return null;
  }

  List<CouponModel> _filterCouponList(
    List<CouponModel> source, {
    String? search,
    String? status,
  }) {
    var filtered = List<CouponModel>.from(source);
    if (search != null && search.trim().isNotEmpty) {
      final q = search.trim().toLowerCase();
      filtered = filtered
          .where((c) =>
              c.code.toLowerCase().contains(q) ||
              c.title.toLowerCase().contains(q) ||
              c.description.toLowerCase().contains(q))
          .toList();
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      filtered = filtered.where((c) {
        switch (status) {
          case 'active':
            return c.lifecycleStatus == CouponLifecycleStatus.active;
          case 'scheduled':
            return c.lifecycleStatus == CouponLifecycleStatus.scheduled;
          case 'expired':
            return c.lifecycleStatus == CouponLifecycleStatus.expired;
          case 'inactive':
          case 'paused':
            return c.lifecycleStatus == CouponLifecycleStatus.paused;
          default:
            return true;
        }
      }).toList();
    }
    return filtered;
  }

  Future<CouponValidationResult?> _evaluateLocalCoupon({
    required String code,
    required double cartSubtotal,
    String? orderType,
    String? channel,
    List<Map<String, dynamic>>? cartItems,
    bool mergeCloudIfMissing = true,
  }) async {
    var found = _findCachedCouponByCode(code);
    if (found == null && mergeCloudIfMissing) {
      await _mergeFromCloud();
      found = _findCachedCouponByCode(code);
    }
    if (found == null || found.isFeedbackExclusive) return null;
    if (found.campaignId != null) {
      return const CouponValidationResult(
        valid: false,
        campaignManaged: true,
        message: 'Reconnect to validate this campaign offer.',
      );
    }
    final offerChannel = channel == 'online'
        ? OfferChannel.online
        : (channel == 'table_qr' ? OfferChannel.tableQr : OfferChannel.pos);
    final lines = (cartItems ?? const <Map<String, dynamic>>[])
        .map(
          (m) => OfferCartLine(
            productId: (m['productId'] ?? m['id'] ?? '').toString(),
            name: (m['name'] ?? '').toString(),
            category: (m['category'] ?? '').toString(),
            unitPrice: (m['price'] as num?)?.toDouble() ?? 0.0,
            quantity: (m['quantity'] as num?)?.toInt() ?? 1,
          ),
        )
        .toList();
    final eval = CouponEngine.evaluate(
      found,
      OfferCartContext(
        subtotal: cartSubtotal,
        items: lines,
        orderType: orderType ?? 'dineIn',
        channel: offerChannel,
      ),
    );
    return CouponValidationResult(
      valid: eval.valid,
      code: found.code,
      discountAmount: eval.discountAmount,
      discountType: found.discountType,
      discountValue: found.discountValue,
      message: eval.message,
      freeGiftName: eval.freeGiftName,
      freeGiftQty: eval.freeGiftQuantity,
      coupon: found,
    );
  }

  /// Initialize local memory cache from persistent SharedPreferences
  Future<void> initCache() async {
    if (_isCacheLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_cacheKey);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr);
        if (decoded is List) {
          _cachedCoupons = decoded
              .map((e) => CouponModel.fromJson(e as Map<String, dynamic>))
              .toList();
        }
      }
      _isCacheLoaded = true;
    } catch (e) {
      debugPrint('[CouponService] initCache error: $e');
      _isCacheLoaded = true;
    }
  }

  Future<void> _saveCacheToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawList = _cachedCoupons.map((c) {
        final m = c.toJson();
        m['id'] = c.id;
        return m;
      }).toList();
      await prefs.setString(_cacheKey, jsonEncode(rawList));
    } catch (e) {
      debugPrint('[CouponService] _saveCacheToPrefs error: $e');
    }
  }

  /// Fetch list of coupons with local caching and short network timeout
  Future<CouponPaginatedResult> getCoupons({
    String? posPhone,
    String? search,
    String? status,
    int page = 1,
    int limit = 50,
  }) async {
    if (!_isCacheLoaded) {
      await initCache();
    }

    // Merge any remote Firestore coupons from other logged-in devices
    await _mergeFromCloud();

    try {
      final query = <String, dynamic>{
        if (posPhone != null) 'posPhone': posPhone.trim(),
        'page': page,
        'limit': limit,
      };
      if (search != null && search.trim().isNotEmpty) {
        query['search'] = search.trim();
      }
      if (status != null && status.isNotEmpty && status != 'all') {
        query['status'] = status;
      }

      // Add 4-second timeout to prevent app from getting stuck or lagging
      final res = await _client
          .get('/coupons', queryParameters: query)
          .timeout(const Duration(seconds: 4));

      if (res != null && res['success'] == true) {
        List<dynamic> list = [];
        Map<String, dynamic> pagination = {};

        if (res['data'] is List) {
          list = res['data'] as List<dynamic>;
        } else if (res['data'] is Map<String, dynamic>) {
          final dataMap = res['data'] as Map<String, dynamic>;
          if (dataMap['coupons'] is List) {
            list = dataMap['coupons'] as List<dynamic>;
          }
          if (dataMap['pagination'] is Map<String, dynamic>) {
            pagination = dataMap['pagination'] as Map<String, dynamic>;
          }
        } else if (res['coupons'] is List) {
          list = res['coupons'] as List<dynamic>;
        }

        if (pagination.isEmpty && res['pagination'] is Map<String, dynamic>) {
          pagination = res['pagination'] as Map<String, dynamic>;
        }

        final coupons = list.map((e) => CouponModel.fromJson(e as Map<String, dynamic>)).toList();
        // Customer-specific offers must never enter the shared device or cloud cache.
        if (posPhone != null) {
          final visible = [
            ..._filterCouponList(_cachedCoupons.where((c) =>
                !c.isFeedbackExclusive && (c.id.isEmpty || c.id.startsWith('local_')) &&
                !coupons.any((remote) => remote.code == c.code)).toList(),
                search: search, status: status),
            ...coupons.where((c) => c.matchesFeedbackPhone(posPhone)),
          ];
          return CouponPaginatedResult(coupons: visible, total: visible.length,
              page: page, totalPages: 1);
        }
        final serverCodes = coupons.map((c) => c.code.toUpperCase()).toSet();
        final localOnlyCoupons = _cachedCoupons
            .where((c) =>
                (c.id.isEmpty || c.id.startsWith('local_')) &&
                !serverCodes.contains(c.code.toUpperCase()))
            .toList();

        // Update local cache for default list queries while preserving unsynced local coupons
        if (page == 1 && (search == null || search.trim().isEmpty) && (status == null || status == 'all')) {
          _cachedCoupons = [...localOnlyCoupons, ...coupons];
          _saveCacheToPrefs();
          _syncToCloud();
        } else {
          // Merge newly fetched coupons into cache
          for (final c in coupons) {
            final idx = _cachedCoupons.indexWhere(
              (existing) => existing.id == c.id || existing.code.toUpperCase() == c.code.toUpperCase(),
            );
            if (idx != -1) {
              _cachedCoupons[idx] = c;
            } else {
              _cachedCoupons.add(c);
            }
          }
          _saveCacheToPrefs();
          _syncToCloud();
        }

        final matchingLocal = page == 1
            ? _filterCouponList(localOnlyCoupons, search: search, status: status)
            : const <CouponModel>[];
        final combinedCoupons = [...matchingLocal, ...coupons];
        final baseTotal = (pagination['total'] as num?)?.toInt() ?? coupons.length;

        return CouponPaginatedResult(
          coupons: combinedCoupons,
          total: baseTotal + matchingLocal.length,
          page: (pagination['page'] as num?)?.toInt() ?? page,
          totalPages: (pagination['totalPages'] as num?)?.toInt() ?? 1,
        );
      }
      return CouponPaginatedResult(coupons: [], total: 0, page: 1, totalPages: 1);
    } catch (e) {
      debugPrint('[CouponService] getCoupons network fetch failed or timed out: $e');
      // If we have cached coupons, fallback immediately to offline cache instead of failing or getting stuck
      if (_cachedCoupons.isNotEmpty) {
        final filtered = _filterCouponList(
          _cachedCoupons.where((c) => posPhone == null || !c.isFeedbackExclusive).toList(),
          search: search,
          status: status,
        );
        return CouponPaginatedResult(
          coupons: filtered,
          total: filtered.length,
          page: page,
          totalPages: 1,
        );
      }
      // If no cache, return empty result gracefully so UI does not get stuck
      return CouponPaginatedResult(coupons: [], total: 0, page: 1, totalPages: 1);
    }
  }

  /// Create a new coupon
  Future<CouponModel> createCoupon(CouponModel coupon) async {
    await initCache();
    try {
      final res = await _client
          .post('/coupons', data: coupon.toJson())
          .timeout(const Duration(seconds: 5));
      if (res != null && res['success'] == true && res['data'] != null) {
        final created = CouponModel.fromJson(res['data'] as Map<String, dynamic>);
        _cachedCoupons.removeWhere(
          (c) => c.id == created.id || c.code.toUpperCase() == created.code.toUpperCase(),
        );
        _cachedCoupons.insert(0, created);
        _saveCacheToPrefs();
        _syncToCloud();
        return created;
      }
      throw ApiException(message: res?['message'] ?? 'Failed to create coupon');
    } catch (e) {
      debugPrint('[CouponService] createCoupon error: $e');
      if (_isOfflineOrServerError(e)) {
        final localCoupon = coupon.copyWith(
          id: coupon.id.isNotEmpty ? coupon.id : 'local_${DateTime.now().millisecondsSinceEpoch}',
        );
        _cachedCoupons.removeWhere(
          (c) => c.code.toUpperCase() == localCoupon.code.toUpperCase(),
        );
        _cachedCoupons.insert(0, localCoupon);
        _saveCacheToPrefs();
        _syncToCloud();
        return localCoupon;
      }
      rethrow;
    }
  }

  /// Update an existing coupon
  Future<CouponModel> updateCoupon(String id, CouponModel coupon) async {
    try {
      final res = await _client
          .put('/coupons/$id', data: coupon.toJson())
          .timeout(const Duration(seconds: 5));
      if (res != null && res['success'] == true && res['data'] != null) {
        final updated = CouponModel.fromJson(res['data'] as Map<String, dynamic>);
        final idx = _cachedCoupons.indexWhere((c) => c.id == id || c.id == updated.id);
        if (idx != -1) {
          _cachedCoupons[idx] = updated;
        } else {
          _cachedCoupons.insert(0, updated);
        }
        _saveCacheToPrefs();
        _syncToCloud();
        return updated;
      }
      throw ApiException(message: res?['message'] ?? 'Failed to update coupon');
    } catch (e) {
      debugPrint('[CouponService] updateCoupon error: $e');
      if (e is! ApiException) {
        final idx = _cachedCoupons.indexWhere((c) => c.id == id);
        if (idx != -1) {
          _cachedCoupons[idx] = coupon;
          _saveCacheToPrefs();
          _syncToCloud();
          return coupon;
        }
      }
      rethrow;
    }
  }

  /// Toggle active/inactive status
  Future<CouponModel> toggleCoupon(String id) async {
    try {
      final res = await _client
          .patch('/coupons/$id/toggle')
          .timeout(const Duration(seconds: 4));
      if (res != null && res['success'] == true && res['data'] != null) {
        final updated = CouponModel.fromJson(res['data'] as Map<String, dynamic>);
        final idx = _cachedCoupons.indexWhere((c) => c.id == id);
        if (idx != -1) {
          _cachedCoupons[idx] = updated;
          _saveCacheToPrefs();
          _syncToCloud();
        }
        return updated;
      }
      throw ApiException(message: res?['message'] ?? 'Failed to toggle coupon status');
    } catch (e) {
      debugPrint('[CouponService] toggleCoupon error: $e');
      final idx = _cachedCoupons.indexWhere((c) => c.id == id);
      if (idx != -1) {
        final toggled = _cachedCoupons[idx].copyWith(isActive: !_cachedCoupons[idx].isActive);
        _cachedCoupons[idx] = toggled;
        _saveCacheToPrefs();
        _syncToCloud();
        return toggled;
      }
      rethrow;
    }
  }

  /// Soft delete or remove coupon
  Future<bool> deleteCoupon(String id) async {
    _cachedCoupons.removeWhere((c) => c.id == id);
    _saveCacheToPrefs();
    _syncToCloud();
    try {
      final res = await _client
          .delete('/coupons/$id')
          .timeout(const Duration(seconds: 4));
      return res != null && res['success'] == true;
    } catch (e) {
      debugPrint('[CouponService] deleteCoupon error: $e');
      return true;
    }
  }

  /// Validate coupon code against live cart items & rules
  Future<CouponValidationResult> validateCoupon({
    required String code,
    required double cartSubtotal,
    String? orderType,
    String? channel, // 'pos' | 'online' | 'table_qr'
    String? customerId,
    List<Map<String, dynamic>>? cartItems,
  }) async {
    await initCache();
    try {
      final res = await _client.post('/coupons/validate', data: {
        'code': code.trim().toUpperCase(),
        'cartSubtotal': cartSubtotal,
        'orderType': ?orderType,
        'channel': ?channel,
        'customerId': ?customerId,
        if (channel == 'pos' && customerId != null) 'customerPhone': customerId,
        'cartItems': ?cartItems,
      }).timeout(const Duration(seconds: 4));

      if (res != null) {
        final parsed = CouponValidationResult.fromJson(res as Map<String, dynamic>);
        if (parsed.valid) {
          return parsed;
        }
        if (!parsed.campaignManaged) {
          final localCached = _findCachedCouponByCode(code);
          if (localCached != null &&
              (localCached.id.isEmpty || localCached.id.startsWith('local_'))) {
            final localResult = await _evaluateLocalCoupon(
              code: code,
              cartSubtotal: cartSubtotal,
              orderType: orderType,
              channel: channel,
              cartItems: cartItems,
              mergeCloudIfMissing: false,
            );
            if (localResult != null) return localResult;
          }
        }
        return parsed;
      }
      return const CouponValidationResult(valid: false, message: 'Invalid response from server');
    } on ApiException catch (e) {
      final localCached = _findCachedCouponByCode(code);
      final isLocalOnly = localCached != null &&
          (localCached.id.isEmpty || localCached.id.startsWith('local_'));
      if (_isOfflineOrServerError(e) || isLocalOnly) {
        debugPrint('[CouponService] validateCoupon fallback ($e), checking local cache');
        final localResult = await _evaluateLocalCoupon(
          code: code,
          cartSubtotal: cartSubtotal,
          orderType: orderType,
          channel: channel,
          cartItems: cartItems,
        );
        if (localResult != null) return localResult;
        if (_isOfflineOrServerError(e)) {
          return CouponValidationResult(valid: false, message: 'Coupon "$code" not found offline.');
        }
      }
      return CouponValidationResult(valid: false, message: e.message);
    } catch (e) {
      debugPrint('[CouponService] validateCoupon network error ($e), checking local cache');
      final localResult = await _evaluateLocalCoupon(
        code: code,
        cartSubtotal: cartSubtotal,
        orderType: orderType,
        channel: channel,
        cartItems: cartItems,
      );
      return localResult ??
          CouponValidationResult(valid: false, message: 'Coupon "$code" not found offline.');
    }
  }

  /// Recommend the best eligible offers for a live cart using CouponEngine
  OfferRecommendationResult recommendBestOffers({
    required double cartSubtotal,
    List<OfferCartLine> items = const [],
    String orderType = 'dineIn',
    OfferChannel channel = OfferChannel.pos,
    List<CouponModel>? couponsOverride,
  }) {
    final source = couponsOverride ?? _cachedCoupons;
    return CouponEngine.recommendOffers(
      source.where((c) => !c.isFeedbackExclusive).toList(),
      OfferCartContext(
        subtotal: cartSubtotal,
        items: items,
        orderType: orderType,
        channel: channel,
      ),
    );
  }

  /// Get redemptions for a specific coupon
  Future<List<CouponRedemptionModel>> getRedemptions(
    String couponId, {
    int page = 1,
    int limit = 50,
  }) async {
    try {
      final res = await _client.get(
        '/coupons/$couponId/redemptions',
        queryParameters: {'page': page, 'limit': limit},
      ).timeout(const Duration(seconds: 4));
      if (res != null && res['success'] == true) {
        List<dynamic> list = [];
        if (res['data'] is List) {
          list = res['data'] as List<dynamic>;
        } else if (res['data'] is Map<String, dynamic>) {
          final map = res['data'] as Map<String, dynamic>;
          if (map['redemptions'] is List) {
            list = map['redemptions'] as List<dynamic>;
          }
        } else if (res['redemptions'] is List) {
          list = res['redemptions'] as List<dynamic>;
        }
        return list.map((e) => CouponRedemptionModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      debugPrint('[CouponService] getRedemptions error: $e');
      return [];
    }
  }
}
