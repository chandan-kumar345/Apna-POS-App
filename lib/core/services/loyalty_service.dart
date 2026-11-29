import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../models/loyalty_program_model.dart';
import '../database/database_service.dart';
import 'auth_service.dart';

class LoyaltyService {
  static final LoyaltyService _instance = LoyaltyService._internal();
  factory LoyaltyService() => _instance;
  LoyaltyService._internal();

  final ApiClient _apiClient = ApiClient();
  final AuthService _authService = AuthService();
  final DatabaseService _db = DatabaseService();

  LoyaltyBrandingModel? _cachedBranding;
  String? _cachedBrandingScope;

  String get _brandingScopeKey => _db.currentBusinessId;

  LoyaltyBrandingModel? get cachedBranding =>
      (_cachedBranding != null && _cachedBrandingScope == _brandingScopeKey)
          ? _cachedBranding
          : null;

  void clearBrandingCache() {
    _cachedBranding = null;
    _cachedBrandingScope = null;
    _performanceCache.clear();
  }

  // Fast in-memory & persistent customer loyalty cache + realtime broadcast stream
  final Map<String, CustomerLoyaltyModel> _customerLoyaltyCache = {};
  final Map<String, DateTime> _customerLoyaltyCacheTimes = {};
  final Map<String, Future<CustomerLoyaltyModel?>> _inFlightCustomerQueries = {};
  final StreamController<CustomerLoyaltyModel> _customerLoyaltyStreamController =
      StreamController<CustomerLoyaltyModel>.broadcast();
  static const String _customerCachePrefsKey = 'apna_pos_customer_loyalty_cache_v1';

  Stream<CustomerLoyaltyModel> get customerLoyaltyUpdates =>
      _customerLoyaltyStreamController.stream;

  /// Normalizes phone numbers so '+91 9709593705', '919709593705', and '9709593705' share one cache key.
  static String normalizePhoneKey(String phone) {
    final trimmed = phone.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length >= 10) {
      return digits.substring(digits.length - 10);
    }
    return digits.isNotEmpty ? digits : trimmed;
  }

  /// Synchronously peeks cached customer loyalty for instant 0ms UI rendering.
  static CustomerLoyaltyModel? peekCachedCustomerLoyalty(String phone) =>
      _instance.getCachedCustomerLoyalty(phone);

  CustomerLoyaltyModel? getCachedCustomerLoyalty(String phone) {
    final key = normalizePhoneKey(phone);
    if (key.isEmpty) return null;
    return _customerLoyaltyCache[key];
  }

  /// Applies a real-time socket or local balance update into cache and notifies Cart / Redeem listeners.
  void applyRealtimeCustomerLoyaltyUpdate(Map<String, dynamic> data) {
    final phone = data['customerPhone']?.toString() ?? data['phone']?.toString() ?? '';
    final key = normalizePhoneKey(phone);
    if (key.isEmpty) return;

    final existing = _customerLoyaltyCache[key];
    final cashbackBalance = (data['cashbackBalance'] as num?)?.toDouble() ??
        (data['newCashbackBalance'] as num?)?.toDouble() ??
        (data['remainingCashbackBalance'] as num?)?.toDouble() ??
        existing?.cashbackBalance ??
        0.0;

    final updated = CustomerLoyaltyModel(
      customerPhone: phone.trim().isNotEmpty ? phone.trim() : (existing?.customerPhone ?? key),
      customerName: (data['customerName']?.toString().trim().isNotEmpty ?? false)
          ? data['customerName'].toString().trim()
          : (existing?.customerName ?? ''),
      pointsBalance: 0,
      cashbackBalance: cashbackBalance < 0 ? 0.0 : cashbackBalance,
      totalCashbackEarned:
          (data['totalCashbackEarned'] as num?)?.toDouble() ?? existing?.totalCashbackEarned ?? 0.0,
      totalCashbackRedeemed:
          (data['totalCashbackRedeemed'] as num?)?.toDouble() ?? existing?.totalCashbackRedeemed ?? 0.0,
      totalVisits: (data['totalVisits'] as num?)?.toInt() ?? existing?.totalVisits ?? 0,
      totalPointsEarned: 0,
      totalPointsRedeemed: 0,
      pointsName: 'Cashback',
      programName: (data['programName']?.toString().trim().isNotEmpty ?? false)
          ? data['programName'].toString().trim()
          : (existing?.programName ?? 'Cashback Rewards'),
      isProgramActive: data.containsKey('isProgramActive')
          ? data['isProgramActive'] != false
          : (existing?.isProgramActive ?? true),
      hasActiveCashback: data.containsKey('hasActiveCashback')
          ? data['hasActiveCashback'] == true
          : (existing?.hasActiveCashback ?? (cashbackBalance > 0)),
      orderTypes: data['orderTypes'] is List
          ? (data['orderTypes'] as List).map((e) => e.toString()).toList()
          : (existing?.orderTypes ?? const ['DineIn', 'Takeaway']),
      unlockedStages: data['unlockedStages'] is List
          ? (data['unlockedStages'] as List).map((e) => e.toString()).toList()
          : (existing?.unlockedStages ?? const []),
      availableStages: existing?.availableStages ?? const [],
    );

    _cacheCustomerLoyalty(key, updated);
    if (!_customerLoyaltyStreamController.isClosed) {
      _customerLoyaltyStreamController.add(updated);
    }
  }

  void _cacheCustomerLoyalty(String key, CustomerLoyaltyModel model) {
    if (key.isEmpty) return;
    _customerLoyaltyCache[key] = model;
    _customerLoyaltyCacheTimes[key] = DateTime.now();
    unawaited(_persistCustomerLoyaltyToPrefs(key, model));
  }

  /// Default fallback programs if fresh offline or first launch
  LoyaltyBrandingModel getDefaultLoyaltyBranding() {
    final companyName = _db.restaurant?.name.trim().isNotEmpty == true
        ? _db.restaurant!.name.trim()
        : (_db.currentUser?.companyName?.trim().isNotEmpty == true
            ? _db.currentUser!.companyName!.trim()
            : (_db.currentUser?.name.trim().isNotEmpty == true ? _db.currentUser!.name.trim() : 'Pizza 47'));
    final companyLogo = _db.companyLogoPath ?? _db.currentUser?.profilePhotoPath ?? '';

    return LoyaltyBrandingModel(
      companyName: companyName,
      companyLogo: companyLogo,
      members: 0,
      totalCashback: 0.0,
      redemptions: 0,
      programs: const [],
    );
  }

  /// Local fallback Meta channels/headers derived from active business WhatsApp settings
  List<LoyaltyMetaChannelModel> buildLocalFallbackChannels() {
    final storeName = _db.restaurant?.name.trim().isNotEmpty == true
        ? _db.restaurant!.name.trim()
        : (_db.currentUser?.companyName?.trim().isNotEmpty == true
            ? _db.currentUser!.companyName!.trim()
            : 'My Business');
    final phoneId = _db.whatsAppPhoneId.trim();
    final token = _db.whatsAppAccessToken.trim();
    final isConnected = _db.isWhatsAppIntegrationEnabled &&
        phoneId.isNotEmpty &&
        token.isNotEmpty;

    return [
      LoyaltyMetaChannelModel(
        id: 'business_whatsapp',
        channelType: 'business_whatsapp',
        channelId: 'primary',
        headerName: storeName,
        name: storeName,
        description: isConnected
            ? 'Connected WhatsApp header ($storeName)'
            : 'Connect your Meta WhatsApp API in Settings',
        phoneNumber: _db.whatsAppPhoneNumber,
        phoneNumberId: isConnected ? phoneId : '',
        connected: isConnected,
        isCompanyChannel: false,
      ),
      const LoyaltyMetaChannelModel(
        id: 'softcode_shared',
        channelType: 'softcode_shared',
        channelId: 'apna_poss_company',
        headerName: 'Apna POSS',
        name: 'Apna POSS',
        description: 'Company WhatsApp API (Apna POSS)',
        phoneNumber: '+91 73036 32949',
        connected: true,
        isCompanyChannel: true,
      ),
    ];
  }

  /// Fetch selectable WhatsApp Meta channel headers for Loyalty programs
  Future<List<LoyaltyMetaChannelModel>> fetchLoyaltyChannels({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedBranding != null &&
        _cachedBranding!.channels.isNotEmpty) {
      return _cachedBranding!.channels;
    }

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final response = await _apiClient.get(ApiEndpoints.loyaltyChannels);
        final rawList = (response is Map<String, dynamic> && response['data'] is List)
            ? response['data'] as List
            : (response is List ? response : null);
        if (rawList != null) {
          final parsed = rawList
              .whereType<Map<String, dynamic>>()
              .map(LoyaltyMetaChannelModel.fromJson)
              .toList();
          if (parsed.isNotEmpty) {
            if (_cachedBranding != null) {
              _cachedBranding = _cachedBranding!.copyWith(channels: parsed);
              unawaited(_persistBrandingToPrefs(_cachedBranding!));
            }
            return parsed;
          }
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.fetchLoyaltyChannels] API notice: $e');
    }

    if (_cachedBranding != null && _cachedBranding!.channels.isNotEmpty) {
      return _cachedBranding!.channels;
    }
    return buildLocalFallbackChannels();
  }

  /// Hydrate loyalty dashboard branding quickly from memory or local storage
  /// for zero-delay screen entry while background refresh runs.
  Future<LoyaltyBrandingModel?> loadCachedBranding() async {
    final mem = cachedBranding;
    if (mem != null) return mem;
    final scope = _brandingScopeKey;
    final local = await _loadBrandingFromPrefs(scope: scope);
    if (local == null) return null;
    final cleanPrograms = local.programs
        .where((p) => p.id != 'prog_cashback_5' && p.id != 'prog_cashback_50')
        .toList();
    final cleaned = local.copyWith(programs: cleanPrograms);
    if (_brandingScopeKey == scope && _cachedBranding == null) {
      _cachedBranding = cleaned;
      _cachedBrandingScope = scope;
    }
    return cleaned;
  }

  /// Fetch all active loyalty programs with company branding from API (or local cache)
  Future<LoyaltyBrandingModel> fetchLoyaltyPrograms({bool forceRefresh = false}) async {
    final scope = _brandingScopeKey;
    if (_cachedBrandingScope != scope) {
      _cachedBranding = null;
      _performanceCache.clear();
    }
    if (!forceRefresh && _cachedBranding != null && _cachedBrandingScope == scope) {
      return _cachedBranding!;
    }

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final response = await _apiClient.get(ApiEndpoints.loyaltyPrograms);
        if (response != null) {
          final data = (response is Map<String, dynamic> && response.containsKey('data'))
              ? response['data']
              : response;
          if (data is Map<String, dynamic>) {
            final parsed = LoyaltyBrandingModel.fromJson(data);
            // Filter out any legacy mock demo programs
            final cleanPrograms = parsed.programs
                .where((p) => p.id != 'prog_cashback_5' && p.id != 'prog_cashback_50')
                .toList();
            final updated = parsed.copyWith(programs: cleanPrograms);
            _cachedBranding = updated;
            _cachedBrandingScope = scope;
            await _persistBrandingToPrefs(updated, scope: scope);
            return updated;
          }
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.fetchLoyaltyPrograms] API error: $e');
    }

    final local = await _loadBrandingFromPrefs(scope: scope);
    if (local != null) {
      final cleanPrograms = local.programs
          .where((p) => p.id != 'prog_cashback_5' && p.id != 'prog_cashback_50')
          .toList();
      final updated = local.copyWith(programs: cleanPrograms);
      _cachedBranding = updated;
      _cachedBrandingScope = scope;
      return updated;
    }

    final defaultData = getDefaultLoyaltyBranding();
    _cachedBranding = defaultData;
    _cachedBrandingScope = scope;
    return defaultData;
  }



  final Map<String, LoyaltyPerformanceModel> _performanceCache = {};

  String _performanceCacheKey(String dateRange, String? programId) =>
      '${_brandingScopeKey}_${dateRange}_${programId ?? 'all'}';

  LoyaltyPerformanceModel? peekProgramPerformance({
    String dateRange = 'Last 30 Days',
    String? programId,
  }) =>
      _performanceCache[_performanceCacheKey(dateRange, programId)];

  /// Fetch performance & transaction metrics for a program and date range
  Future<LoyaltyPerformanceModel?> fetchProgramPerformance({
    bool forceRefresh = false,
    String dateRange = 'Last 30 Days',
    String? programId,
  }) async {
    final cacheKey = _performanceCacheKey(dateRange, programId);
    if (!forceRefresh && _performanceCache.containsKey(cacheKey)) {
      return _performanceCache[cacheKey];
    }

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final queryParams = <String, dynamic>{
          'dateRange': dateRange,
          if (programId != null && programId.isNotEmpty && programId != 'all')
            'programId': programId,
        };
        final response = await _apiClient.get(
          ApiEndpoints.loyaltyPerformance,
          queryParameters: queryParams,
        );
        if (response != null) {
          final data = (response is Map<String, dynamic> && response.containsKey('data'))
              ? response['data']
              : response;
          if (data is Map<String, dynamic>) {
            final parsed = LoyaltyPerformanceModel.fromJson(data);
            _performanceCache[cacheKey] = parsed;
            return parsed;
          }
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.fetchProgramPerformance] API error: $e');
    }

    return _performanceCache[cacheKey];
  }

  /// Delete a loyalty program via API and update local cache
  Future<bool> deleteLoyaltyProgram(String programId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (programId == 'prog_visit_made' || programId.contains('visit')) {
        await prefs.remove('apna_pos_visit_reward_config');
      }

      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        await _apiClient.delete('${ApiEndpoints.loyaltyPrograms}/$programId');
      }

      if (_cachedBranding != null) {
        final updatedList = _cachedBranding!.programs.where((p) => p.id != programId).toList();
        _cachedBranding = _cachedBranding!.copyWith(programs: updatedList);
        await _persistBrandingToPrefs(_cachedBranding!);
      }
      return true;
    } catch (e) {
      debugPrint('[LoyaltyService.deleteLoyaltyProgram] Error: $e');
      return false;
    }
  }

  /// Update or save a specific loyalty program (e.g. Visit Made, Amount Spent, Cashback)
  Future<bool> updateLoyaltyProgram(LoyaltyProgramModel program) async {
    try {
      // 1. Try Cloud API
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final response = await _apiClient.put(
          '${ApiEndpoints.loyaltyPrograms}/${program.id}',
          data: program.toJson(),
        );
        if (response != null) {
          debugPrint('[LoyaltyService.updateLoyaltyProgram] Cloud program updated: ${program.id}');
        }
      }

      // 2. Update local cached branding
      if (_cachedBranding != null) {
        final updatedList = List<LoyaltyProgramModel>.from(_cachedBranding!.programs);
        final idx = updatedList.indexWhere((p) => p.id == program.id);
        if (idx >= 0) {
          updatedList[idx] = program;
        } else {
          updatedList.add(program);
        }
        _cachedBranding = _cachedBranding!.copyWith(programs: updatedList);
        await _persistBrandingToPrefs(_cachedBranding!);
      }

      return true;
    } catch (e) {
      debugPrint('[LoyaltyService.updateLoyaltyProgram] Error: $e');
      return true;
    }
  }

  /// Create a new loyalty program
  Future<bool> createLoyaltyProgram(LoyaltyProgramModel program) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        await _apiClient.post(
          ApiEndpoints.loyaltyPrograms,
          data: program.toJson(),
        );
      }
      if (_cachedBranding != null) {
        final updatedList = List<LoyaltyProgramModel>.from(_cachedBranding!.programs);
        updatedList.removeWhere((p) => p.id == program.id);
        updatedList.add(program);
        _cachedBranding = _cachedBranding!.copyWith(programs: updatedList);
        await _persistBrandingToPrefs(_cachedBranding!);
      }
      return true;
    } catch (e) {
      debugPrint('[LoyaltyService.createLoyaltyProgram] Error: $e');
      return true;
    }
  }

  /// Toggle / update status of a program in the program library
  Future<bool> updateProgramStatus(String programId, {required bool isActive, String? status}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configJsonStr = prefs.getString('apna_pos_visit_reward_config');
      if (configJsonStr != null && configJsonStr.isNotEmpty) {
        final configMap = jsonDecode(configJsonStr) as Map<String, dynamic>?;
        if (configMap != null) {
          configMap['isActive'] = isActive;
          configMap['status'] = status ?? (isActive ? 'active' : 'inactive');
          await prefs.setString('apna_pos_visit_reward_config', jsonEncode(configMap));
        }
      }

      if (_cachedBranding != null) {
        final updatedPrograms = _cachedBranding!.programs.map((p) {
          if (p.id == programId || (programId == 'prog_visit_made' && p.type == LoyaltyType.visitMade)) {
            return p.copyWith(isActive: isActive);
          }
          return p;
        }).toList();
        _cachedBranding = _cachedBranding!.copyWith(programs: updatedPrograms);
        await _persistBrandingToPrefs(_cachedBranding!);
      }

      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final payload = {
          'id': programId,
          'isActive': isActive,
          'status': status ?? (isActive ? 'active' : 'inactive'),
        };
        await _apiClient.put(
          '${ApiEndpoints.loyaltyPrograms}/$programId/toggle',
          data: payload,
        );
      }
      return true;
    } catch (e) {
      debugPrint('[LoyaltyService.updateProgramStatus] error: $e');
      return false;
    }
  }

  /// Save VisitRewardConfig (cached locally & synchronized with backend API)
  Future<bool> saveVisitRewardConfig(VisitRewardConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('apna_pos_visit_reward_config', jsonEncode(config.toJson()));

      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        try {
          final response = await _apiClient.post(
            ApiEndpoints.loyaltyConfig,
            data: config.toJson(),
          );
          if (response != null) {
            debugPrint('[LoyaltyService.saveVisitRewardConfig] Saved to cloud successfully!');
          }
        } catch (apiErr) {
          debugPrint('[LoyaltyService.saveVisitRewardConfig] API sync warning: $apiErr');
        }
      }
      return true;
    } catch (e) {
      debugPrint('[LoyaltyService.saveVisitRewardConfig] error: $e');
      return true;
    }
  }

  /// Retrieve VisitRewardConfig (from cloud API or local cache)
  Future<VisitRewardConfig> getVisitRewardConfig({String? companyName, String? companyLogo}) async {
    // 1. Try Cloud API
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final response = await _apiClient.get(ApiEndpoints.loyaltyConfig);
        if (response != null) {
          final data = (response is Map<String, dynamic> && response.containsKey('data'))
              ? response['data']
              : response;
          if (data is Map<String, dynamic>) {
            final config = VisitRewardConfig.fromJson(data);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('apna_pos_visit_reward_config', jsonEncode(config.toJson()));
            return config;
          }
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.getVisitRewardConfig] API check error: $e');
    }

    // 2. Try local cache
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('apna_pos_visit_reward_config');
      if (raw != null && raw.isNotEmpty) {
        return VisitRewardConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}

    // 3. Fallback defaults
    final defaultCompName = (companyName != null && companyName.trim().isNotEmpty)
        ? companyName.trim()
        : (_db.restaurant?.name ?? _db.currentUser?.companyName ?? 'THE ROYAL GARDENIA');

    return VisitRewardConfig(
      programName: defaultCompName,
      slogan: 'Get rewarded on every purchase',
      visitTrigger: 'Every Visit',
      triggerMinSpend: 100.0,
      visitCount: 300,
      rewardType: '₹ Discount',
      rewardValue: 100.0,
      minimumPurchase: 100.0,
      logoUrl: companyLogo ?? '',
      rewardStages: [
        RewardStageModel(
          id: 'stage_1',
          visitCount: 300,
          rewardType: '₹ Discount',
          rewardValue: 100.0,
          minimumPurchase: 100.0,
          freeItemName: 'Cheers ! Rs 100 off on your purchase.',
        ),
        RewardStageModel(
          id: 'stage_2',
          visitCount: 500,
          rewardType: '₹ Discount',
          rewardValue: 200.0,
          minimumPurchase: 100.0,
          freeItemName: 'Cheers ! Rs 200 off on your purchase.',
        ),
        RewardStageModel(
          id: 'stage_3',
          visitCount: 800,
          rewardType: '₹ Discount',
          rewardValue: 300.0,
          minimumPurchase: 100.0,
          freeItemName: 'Cheers ! Rs 300 off on your purchase.',
        ),
      ],
    );
  }

  /// Load cached Customer Loyalty Profile from memory or SharedPreferences
  Future<CustomerLoyaltyModel?> loadCachedCustomerLoyalty(String phone) async {
    final key = normalizePhoneKey(phone);
    if (key.isEmpty) return null;
    final inMem = _customerLoyaltyCache[key];
    if (inMem != null) return inMem;
    final fromPrefs = await _loadCustomerLoyaltyFromPrefs(key);
    if (fromPrefs != null) {
      _customerLoyaltyCache[key] = fromPrefs;
      _customerLoyaltyCacheTimes[key] = DateTime.now();
    }
    return fromPrefs;
  }

  /// Fetch Customer Loyalty Profile by Phone (deduplicated, cached, offline-resilient)
  Future<CustomerLoyaltyModel?> getCustomerLoyalty(String phone, {String name = ''}) async {
    return getCustomerLoyaltyFast(phone, name: name, forceRefresh: true);
  }

  Future<CustomerLoyaltyModel?> getCustomerLoyaltyFast(
    String phone, {
    String name = '',
    bool forceRefresh = false,
  }) async {
    final cleanPhone = phone.trim();
    if (cleanPhone.isEmpty) return null;

    final key = normalizePhoneKey(cleanPhone);
    if (!forceRefresh) {
      final cached = _customerLoyaltyCache[key];
      final cachedAt = _customerLoyaltyCacheTimes[key];
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt).inSeconds < 5) {
        return cached;
      }
    }

    if (_inFlightCustomerQueries.containsKey(key)) {
      return _inFlightCustomerQueries[key]!;
    }

    final future = _fetchCustomerLoyaltyFromServer(cleanPhone, key, name: name);
    _inFlightCustomerQueries[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCustomerQueries[key], future)) {
        _inFlightCustomerQueries.remove(key);
      }
    }
  }

  Future<CustomerLoyaltyModel?> _fetchCustomerLoyaltyFromServer(
    String cleanPhone,
    String cacheKey, {
    String name = '',
  }) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final uri =
            '${ApiEndpoints.loyaltyCustomer}/$cleanPhone${name.isNotEmpty ? '?name=${Uri.encodeComponent(name)}' : ''}';
        final response = await _apiClient.get(uri);
        if (response != null) {
          final data = (response is Map<String, dynamic> && response.containsKey('data'))
              ? response['data']
              : response;
          if (data is Map<String, dynamic>) {
            final model = CustomerLoyaltyModel.fromJson(data);
            _cacheCustomerLoyalty(cacheKey, model);
            if (!_customerLoyaltyStreamController.isClosed) {
              _customerLoyaltyStreamController.add(model);
            }
            return model;
          }
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.getCustomerLoyalty] API error: $e');
    }

    return _customerLoyaltyCache[cacheKey] ?? await _loadCustomerLoyaltyFromPrefs(cacheKey);
  }

  /// Request OTP for Stage Level or Custom Cashback Loyalty Redemption
  Future<Map<String, dynamic>> sendRedemptionOtp({
    required String phone,
    String? stageId,
    double? pointsToRedeem,
    double? amountToRedeem,
  }) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final payload = <String, dynamic>{
          'phone': phone.trim(),
          'stageId': stageId ?? 'cashback_custom',
        };
        if (pointsToRedeem != null) payload['pointsToRedeem'] = pointsToRedeem;
        if (amountToRedeem != null) payload['amountToRedeem'] = amountToRedeem;
        final response = await _apiClient.post(
          ApiEndpoints.loyaltySendOtp,
          data: payload,
        );
        if (response != null) {
          final resMap = response is Map
              ? Map<String, dynamic>.from(response)
              : <String, dynamic>{};
          final resData = (resMap.containsKey('data') && resMap['data'] is Map)
              ? Map<String, dynamic>.from(resMap['data'] as Map)
              : resMap;

          if (resMap['success'] == false ||
              resData['success'] == false ||
              resData['whatsappDispatched'] == false) {
            final errMsg = (resData['whatsappError'] ??
                    resData['message'] ??
                    resMap['message'] ??
                    'Failed to deliver WhatsApp OTP to customer number.')
                .toString()
                .trim();
            debugPrint('[LoyaltyService.sendRedemptionOtp] Dispatch failed: $errMsg (phone=${phone.trim()}, stageId=$stageId)');
            throw Exception(
              errMsg.isNotEmpty
                  ? errMsg
                  : 'Failed to deliver WhatsApp OTP to customer number.',
            );
          }

          final rawMsg = resData['message']?.toString().trim() ?? '';
          final safeMsg = (rawMsg.isEmpty || rawMsg.contains('OTP generated:'))
              ? 'OTP sent to customer WhatsApp'
              : rawMsg;
          debugPrint('[LoyaltyService.sendRedemptionOtp] $safeMsg (phone=${phone.trim()}, stageId=$stageId)');

          return resData;
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.sendRedemptionOtp] API error: $e');
      rethrow;
    }

    throw Exception('Failed to send OTP. Please check server connection.');
  }

  /// Verify Redemption OTP
  Future<Map<String, dynamic>> verifyRedemptionOtp({
    required String phone,
    required String otp,
  }) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      debugPrint('\n🔑 [LOYALTY REDEEM OTP VERIFY] Verifying OTP: $otp for Phone: ${phone.trim()}');
      if (isAuth) {
        final response = await _apiClient.post(
          ApiEndpoints.loyaltyVerifyOtp,
          data: {
            'phone': phone.trim(),
            'otp': otp.trim(),
          },
        );
        if (response != null) {
          final resData = (response is Map<String, dynamic> && response.containsKey('data'))
              ? (response['data'] as Map<String, dynamic>)
              : (response as Map<String, dynamic>);
          debugPrint('✅ [LOYALTY REDEEM OTP VERIFY] Verified successfully: $resData\n');
          return resData;
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.verifyRedemptionOtp] API error: $e');
      rethrow;
    }

    throw Exception('Invalid OTP verification request');
  }

  /// Settle Points Deduction after Order Completion
  Future<Map<String, dynamic>?> redeemLoyaltyPoints({
    required String phone,
    required String stageId,
    required double discountAmount,
    required int pointsToRedeem,
    String? orderId,
    String? orderNumber,
  }) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final response = await _apiClient.post(
          ApiEndpoints.loyaltyRedeem,
          data: {
            'phone': phone.trim(),
            'stageId': stageId,
            'discountAmount': discountAmount,
            'pointsToRedeem': pointsToRedeem,
            'orderId': orderId,
            'orderNumber': orderNumber,
          },
        );
        if (response != null) {
          final resData = (response is Map<String, dynamic> && response.containsKey('data'))
              ? (response['data'] as Map<String, dynamic>)
              : (response as Map<String, dynamic>);
          applyRealtimeCustomerLoyaltyUpdate({
            'customerPhone': phone.trim(),
            if (resData.containsKey('remainingCashbackBalance'))
              'cashbackBalance': resData['remainingCashbackBalance']
            else if (resData.containsKey('remainingBalance'))
              'cashbackBalance': resData['remainingBalance'],
          });
          return resData;
        }
      }
    } catch (e) {
      debugPrint('[LoyaltyService.redeemLoyaltyPoints] API error: $e');
    }
    return null;
  }

  /// Retry failed/untracked WhatsApp cashback notification without crediting the customer again
  Future<Map<String, dynamic>> retryCashbackNotification(
    String transactionId, {
    bool force = false,
  }) async {
    final isAuth = await _authService.isAuthenticated();
    if (!isAuth) {
      throw Exception('Authentication required to retry notification');
    }

    final response = await _apiClient.post(
      ApiEndpoints.loyaltyRetryNotification(transactionId),
      data: {'force': force},
    );

    _performanceCache.clear();

    if (response is Map<String, dynamic>) {
      return response;
    }
    return {'success': false, 'message': 'Unexpected server response'};
  }

  Future<void> _persistCustomerLoyaltyToPrefs(
    String cacheKey,
    CustomerLoyaltyModel model,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customerCachePrefsKey);
      final Map<String, dynamic> cacheMap = raw != null && raw.isNotEmpty
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};
      cacheMap[cacheKey] = model.toJson();
      if (cacheMap.length > 50) {
        final keysToRemove = cacheMap.keys.take(cacheMap.length - 50).toList();
        for (final k in keysToRemove) {
          cacheMap.remove(k);
        }
      }
      await prefs.setString(_customerCachePrefsKey, jsonEncode(cacheMap));
    } catch (_) {}
  }

  Future<CustomerLoyaltyModel?> _loadCustomerLoyaltyFromPrefs(String cacheKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customerCachePrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final cacheMap = jsonDecode(raw) as Map<String, dynamic>;
        final entry = cacheMap[cacheKey];
        if (entry is Map<String, dynamic>) {
          return CustomerLoyaltyModel.fromJson(entry);
        }
      }
    } catch (_) {}
    return null;
  }

  void clearCustomerLoyaltyCache() {
    _customerLoyaltyCache.clear();
    _customerLoyaltyCacheTimes.clear();
  }

  String _prefsBrandingKey(String scope) =>
      scope.isEmpty
          ? 'apna_pos_cached_loyalty_branding'
          : 'apna_pos_cached_loyalty_branding_$scope';

  Future<void> _persistBrandingToPrefs(
    LoyaltyBrandingModel branding, {
    String? scope,
  }) async {
    try {
      final resolvedScope = scope ?? _brandingScopeKey;
      final prefs = await SharedPreferences.getInstance();
      final map = {
        'companyName': branding.companyName,
        'companyLogo': branding.companyLogo,
        'members': branding.members,
        'totalCashback': branding.totalCashback,
        'redemptions': branding.redemptions,
        'revenue': branding.revenue,
        'revenueGrowthPercent': branding.revenueGrowthPercent,
        'programs': branding.programs.map((p) => p.toJson()).toList(),
        if (branding.channels.isNotEmpty)
          'channels': branding.channels.map((c) => c.toJson()).toList(),
      };
      await prefs.setString(_prefsBrandingKey(resolvedScope), jsonEncode(map));
    } catch (_) {}
  }

  Future<LoyaltyBrandingModel?> _loadBrandingFromPrefs({String? scope}) async {
    try {
      final resolvedScope = scope ?? _brandingScopeKey;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsBrandingKey(resolvedScope));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return LoyaltyBrandingModel.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }
}
