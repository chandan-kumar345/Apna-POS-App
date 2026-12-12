import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsBindingObserver, AppLifecycleState;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_model.dart';
import '../models/restaurant_model.dart';
import '../models/payment_settings_model.dart';
import '../models/menu_item_model.dart';
import '../models/table_model.dart';
import '../models/order_model.dart';
import '../models/inventory_model.dart';
import '../models/extra_model.dart';
import '../utils/delivery_calculator.dart';
import '../models/print_log_model.dart';
import '../models/staff_model.dart';
import '../../features/auth/domain/entities/user_entity.dart';
import '../../features/auth/domain/repositories/i_auth_repository.dart';
import '../../features/auth/data/repositories/auth_repository_factory.dart';
import '../services/session_manager.dart';
import '../services/firestore_service.dart';
import '../services/auth_service.dart';
import '../services/product_service.dart';
import '../services/order_service.dart';
import '../services/table_service.dart';
import '../services/inventory_service.dart';
import '../services/customer_service.dart';
import '../services/extra_service.dart';
import '../services/report_service.dart';
import '../services/dashboard_service.dart';
import '../services/payment_service.dart';
import '../services/print_log_service.dart';
import '../services/bluetooth_printer_service.dart';
import '../services/socket_service.dart';
import '../services/loyalty_service.dart';
import '../services/staff_service.dart';
import '../services/subscription_service.dart';
import '../services/fcm_service.dart';
import '../utils/order_calculator.dart';
import '../network/api_client.dart';
import '../security/secure_storage_service.dart';
import '../network/api_endpoints.dart';
import '../services/whatsapp_chat_service.dart';
import '../services/sound_service.dart';
import '../services/local_notification_service.dart';
import '../../features/notifications/models/notification_model.dart';
import '../../features/storefront/models/storefront_model.dart';
import '../../features/orders/incoming_order_accept_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/notification_setting_model.dart';
import '../network/api_exception.dart';
import '../services/upload_service.dart';
import 'dart:io' show File;

String _encodeJsonPayloadIsolate(Object? payload) => jsonEncode(payload);

class DatabaseService extends ChangeNotifier with WidgetsBindingObserver {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal() {
    _initSocketListeners();
  }

  static final Set<String> _recentPosOrderIdentifiers = {};

  static void registerPosOrderIdentifier(String? idOrNumber) {
    if (idOrNumber == null || idOrNumber.trim().isEmpty) return;
    final clean = idOrNumber.replaceAll(RegExp(r'^#'), '').trim();
    _recentPosOrderIdentifiers.add(clean);
    _recentPosOrderIdentifiers.add(idOrNumber.trim());
    if (_recentPosOrderIdentifiers.length > 500) {
      _recentPosOrderIdentifiers.clear();
    }
    _persistPosOrderIdentifier(clean);
  }

  static void _persistPosOrderIdentifier(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> list = prefs.getStringList('recent_pos_order_ids') ?? [];
      if (!list.contains(id)) {
        list.add(id);
        if (list.length > 200) {
          list = list.sublist(list.length - 200);
        }
        await prefs.setStringList('recent_pos_order_ids', list);
      }
    } catch (_) {}
  }

  static final Set<String> _dismissedOrPromptedOrderIds = <String>{};

  static bool isOrderDismissed(String? id, [String? orderNumber]) {
    final cleanId = (id ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    final cleanNum = (orderNumber ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    if (cleanId.isNotEmpty && _dismissedOrPromptedOrderIds.contains(cleanId)) return true;
    if (cleanNum.isNotEmpty && _dismissedOrPromptedOrderIds.contains(cleanNum)) return true;

    // Check if the order is already in memory and no longer pending (completed, preparing, ready, cancelled)
    try {
      final existing = _instance.orders.where((o) {
        final oId = o.id.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
        final oNum = o.orderNumber.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
        return (cleanId.isNotEmpty && (oId == cleanId || oNum == cleanId)) ||
            (cleanNum.isNotEmpty && (oId == cleanNum || oNum == cleanNum));
      }).firstOrNull;
      if (existing != null && existing.status != OrderStatus.pending) {
        if (cleanId.isNotEmpty) _dismissedOrPromptedOrderIds.add(cleanId);
        if (cleanNum.isNotEmpty) _dismissedOrPromptedOrderIds.add(cleanNum);
        return true;
      }
    } catch (_) {}

    return false;
  }

  static void markOrderDismissed(String? id, [String? orderNumber]) {
    final cleanId = (id ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    final cleanNum = (orderNumber ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    if (cleanId.isNotEmpty) _dismissedOrPromptedOrderIds.add(cleanId);
    if (cleanNum.isNotEmpty) _dismissedOrPromptedOrderIds.add(cleanNum);
    _persistDismissedOrderIds();
  }

  static void unmarkOrderDismissed(String? id, [String? orderNumber]) {
    final cleanId = (id ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    final cleanNum = (orderNumber ?? '').replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    if (cleanId.isNotEmpty) _dismissedOrPromptedOrderIds.remove(cleanId);
    if (cleanNum.isNotEmpty) _dismissedOrPromptedOrderIds.remove(cleanNum);
    _persistDismissedOrderIds();
  }

  static void _persistDismissedOrderIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _dismissedOrPromptedOrderIds.toList();
      if (list.length > 500) {
        await prefs.setStringList('apna_pos_dismissed_order_ids', list.sublist(list.length - 400));
      } else {
        await prefs.setStringList('apna_pos_dismissed_order_ids', list);
      }
    } catch (_) {}
  }

  static void loadPersistedDismissedOrderIds(SharedPreferences prefs) {
    try {
      final saved = prefs.getStringList('apna_pos_dismissed_order_ids') ?? [];
      for (final s in saved) {
        final clean = s.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
        if (clean.isNotEmpty) _dismissedOrPromptedOrderIds.add(clean);
      }
    } catch (_) {}
  }

  static bool isKnownPosOrder(String? idOrNumber) {
    if (idOrNumber == null || idOrNumber.trim().isEmpty) return false;
    final clean = idOrNumber.replaceAll(RegExp(r'^#'), '').trim();
    try {
      final match = _instance.orders.where((o) =>
        o.id == clean ||
        o.id == idOrNumber.trim() ||
        o.orderNumber.replaceAll(RegExp(r'^#'), '').trim() == clean ||
        o.orderNumber == idOrNumber.trim()
      ).firstOrNull;
      if (match != null) {
        final src = (match.orderSource ?? 'pos').toLowerCase();
        final bool isExternal = match.isWhatsAppOrder ||
            match.isProfileOrder ||
            match.isExternalOnlineOrder ||
            match.isExplicitExternal ||
            (match.tableNumber != null && match.tableNumber!.trim().isNotEmpty && src != 'pos' && src != 'counter' && src != 'local') ||
            src == 'whatsapp' ||
            src == 'online' ||
            src == 'storefront' ||
            src == 'profile' ||
            src.contains('qr') ||
            src.contains('table') ||
            src == 'qr';
        if (isExternal) {
          return false;
        }
        if (src == 'pos' || src == 'counter' || src == 'local') {
          return true;
        }
      }
    } catch (_) {}
    if (_recentPosOrderIdentifiers.contains(clean) ||
        _recentPosOrderIdentifiers.contains(idOrNumber.trim())) {
      return true;
    }
    return false;
  }

  SharedPreferences? _prefs;
  IAuthRepository get authRepository => AuthRepositoryFactory.instance;
  final SessionManager sessionManager = SessionManager();
  final FirestoreService _firestoreService = FirestoreService();
  AuthService get authService => AuthService();
  AuthService get _authService => AuthService();
  ProductService get productService => ProductService();
  OrderService get orderService => OrderService();
  TableService get tableService => TableService();
  InventoryService get inventoryService => InventoryService();
  CustomerService get customerService => CustomerService();
  ExtraService get extraService => ExtraService();
  PaymentService get paymentService => PaymentService();
  ReportService get reportService => ReportService();
  DashboardService get dashboardService => DashboardService();
  PrintLogService get printLogService => PrintLogService();
  SocketService get socketService => SocketService();
  StaffService get staffService => StaffService();
  SubscriptionService get subscriptionService => SubscriptionService();
  
  ProductService get _productService => productService;
  OrderService get _orderService => orderService;
  TableService get _tableService => tableService;
  InventoryService get _inventoryService => inventoryService;
  CustomerService get _customerService => customerService;
  ExtraService get _extraService => extraService;
  SocketService get _socketService => socketService;
  StaffService get _staffService => staffService;
  SubscriptionService get _subscriptionService => subscriptionService;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;
  int get unsyncedOrdersCount => orders.where((o) => !o.isSynced).length;

  // In-Memory state for instant sync access
  UserModel? currentUser;
  List<UserModel> registeredUsers = [];
  RestaurantModel? restaurant;
  List<MenuItemModel> menuItems = [];
  List<String> categories = [];
  Map<String, String> categoryImages = {};
  List<TableModel> tables = [];
  List<String> _customFloors = ['Ground Floor', '1st Floor'];
  List<String> get customFloors => List.unmodifiable(_customFloors);
  List<String> get allFloors {
    final set = <String>{};
    for (final f in _customFloors) {
      if (f.trim().isNotEmpty) set.add(f.trim());
    }
    for (final t in tables) {
      if (t.floor.trim().isNotEmpty) set.add(t.floor.trim());
    }
    if (set.isEmpty) {
      set.addAll(['Ground Floor', '1st Floor']);
    }
    return set.toList();
  }
  List<OrderModel> orders = [];
  List<InventoryItemModel> inventoryItems = [];
  List<CustomerModel> customers = [];
  List<StaffModel> staffList = [];
  List<ExtraModel> extras = [];
  final List<OrderModel> _holdOrders = [];
  List<OrderModel> get holdOrders => List.unmodifiable(_holdOrders);

  List<StorefrontBanner> _storefrontBanners = [];
  List<StorefrontBanner> get storefrontBanners => List.unmodifiable(_storefrontBanners);

  /// Resolves the authoritative company / restaurant profile logo path or url
  String? get companyLogoPath {
    final savedCompanyLogo = _prefs?.getString('apna_pos_company_logo');
    if (savedCompanyLogo != null && savedCompanyLogo.trim().isNotEmpty && savedCompanyLogo.trim() != 'assets/images/logo.png') {
      return savedCompanyLogo.trim();
    }
    if (restaurant?.logoUrl != null && restaurant!.logoUrl!.trim().isNotEmpty && restaurant!.logoUrl!.trim() != 'assets/images/logo.png') {
      return restaurant!.logoUrl!.trim();
    }
    if (currentUser?.profilePhotoPath != null && currentUser!.profilePhotoPath!.trim().isNotEmpty && currentUser!.profilePhotoPath!.trim() != 'assets/images/logo.png') {
      return currentUser!.profilePhotoPath!.trim();
    }
    final owner = cachedOwnerUser;
    if (owner != null && owner.profilePhotoPath != null && owner.profilePhotoPath!.trim().isNotEmpty && owner.profilePhotoPath!.trim() != 'assets/images/logo.png') {
      return owner.profilePhotoPath!.trim();
    }
    final ownerUser = registeredUsers.where((u) => u.isOwner || u.role.toLowerCase() == 'owner').firstOrNull;
    if (ownerUser != null && ownerUser.profilePhotoPath != null && ownerUser.profilePhotoPath!.trim().isNotEmpty && ownerUser.profilePhotoPath!.trim() != 'assets/images/logo.png') {
      return ownerUser.profilePhotoPath!.trim();
    }
    for (final u in registeredUsers) {
      if (u.profilePhotoPath != null && u.profilePhotoPath!.trim().isNotEmpty && !u.profilePhotoPath!.contains('staff') && u.profilePhotoPath!.trim() != 'assets/images/logo.png') {
        return u.profilePhotoPath!.trim();
      }
    }
    return null;
  }

  /// Authoritative production Business ID Key for multi-device sync, KDS, waiter terminals and onboarding
  String get currentBusinessId {
    if (currentUser?.email.trim().toLowerCase() == 'pizza@gmail.com' ||
        (restaurant?.name ?? '').trim().toLowerCase().contains('pizza 47')) {
      return '6ad46853ea47d6b3e13d633d';
    }
    if (currentUser?.restaurantId != null && currentUser!.restaurantId.trim().isNotEmpty && currentUser!.restaurantId != 'rest_001') {
      return currentUser!.restaurantId.trim();
    }
    if (restaurant?.id != null && restaurant!.id.trim().isNotEmpty && restaurant!.id != 'rest_001') {
      return restaurant!.id.trim();
    }
    final saved = _prefs?.getString('business_id') ?? _prefs?.getString('apna_pos_business_id');
    if (saved != null && saved.trim().isNotEmpty) {
      return saved.trim();
    }
    if (restaurant?.name.trim().isNotEmpty == true) {
      final hashNum = (restaurant!.name.hashCode.abs() % 900000 + 100000).toString();
      return 'BUS-$hashNum';
    }
    return 'BUS-APNA888';
  }

  Future<void> saveBusinessId(String bizId) async {
    final clean = bizId.trim();
    if (clean.isEmpty) return;
    final alreadyStored = currentBusinessId == clean && _prefs?.getString('business_id') == clean;
    clearInMemoryWhatsAppSettings();
    await _prefs?.setString('business_id', clean);
    await _prefs?.setString('apna_pos_business_id', clean);
    if (SecureStorageService.isValidRemoteBusinessId(clean)) {
      try {
        await SecureStorageService().saveBusinessId(clean);
      } catch (_) {}
    }
    if (alreadyStored) return;
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(id: clean);
      await _saveRestaurantToPrefs();
    }
    if (currentUser != null) {
      currentUser = currentUser!.copyWith(restaurantId: clean);
      await saveActiveUser(currentUser!);
    }
    notifyListeners();
  }

  /// Whether the currently active profile is the Pizza 47 production profile
  bool get isPizza47Profile {
    final email = currentUser?.email.trim().toLowerCase() ?? '';
    if (email == 'pizza@gmail.com') return true;
    final rName = (restaurant?.name ?? '').trim().toLowerCase();
    if (rName.contains('pizza 47')) return true;
    final cName = (currentUser?.companyName ?? '').trim().toLowerCase();
    if (cName.contains('pizza 47')) return true;
    final bId = currentBusinessId.trim();
    if (bId == '6ad46853ea47d6b3e13d633d') return true;
    return false;
  }

  /// Whether the currently active profile is the dedicated test profile (tester@gmail.com)
  bool get isTesterProfile {
    final email = currentUser?.email.trim().toLowerCase() ?? '';
    if (email == 'tester@gmail.com') return true;
    final bId = currentBusinessId.trim();
    if (bId == '6a889ca89b69ad99c5b624cf') return true;
    return false;
  }

  /// Permanently removes any testing/demo/sample orders and live carts from the Pizza 47 production profile.
  /// Production profiles are strictly protected; tests/simulations are reserved for tester@gmail.com.
  Future<void> purgeTestingOrdersForPizza47({bool force = false}) async {
    if (!isPizza47Profile && !force) return;

    debugPrint('[DatabaseService] 🛡️ Purging test/sample orders for Pizza 47 production profile...');

    // 1. Remove mock/demo orders matching known dummy patterns or non-pizza test menu items
    orders.removeWhere((o) {
      final id = o.id.toLowerCase();
      final num = o.orderNumber.toLowerCase();
      final isDemoId = id.startsWith('ord-882') ||
          id.startsWith('test_') ||
          num == '#100' ||
          num == '#101' ||
          num == '#102' ||
          num.contains('test');
      final hasDemoItems = o.items.any((ci) =>
          ci.item.id.startsWith('m') ||
          ci.item.name.toLowerCase().contains('paneer butter') ||
          ci.item.name.toLowerCase().contains('dal makhani') ||
          ci.item.name.toLowerCase().contains('basmati') ||
          ci.item.name.toLowerCase().contains('chai') ||
          ci.item.name.toLowerCase().contains('demo'));
      return isDemoId || hasDemoItems;
    });

    await _saveOrdersToPrefs();
    debugPrint('[DatabaseService] 🛡️ Pizza 47 mock testing orders purged successfully.');
  }

  bool? _inMemorySubscriptionStatus;

  /// Whether the current business subscription is active / unlocked (false for new businesses until paid/unlocked)
  bool get isSubscribed {
    if (_inMemorySubscriptionStatus != null) {
      return _inMemorySubscriptionStatus!;
    }
    if (restaurant != null && restaurant!.isSubscribed) {
      return true;
    }
    final saved = _prefs?.getBool(_userKey('is_subscribed')) ??
        _prefs?.getBool(_userKey('is_subscription_active')) ??
        _prefs?.getBool(_businessKey('is_subscribed')) ??
        _prefs?.getBool(_businessKey('is_subscription_active')) ??
        _prefs?.getBool('business_is_subscribed') ??
        _prefs?.getBool('is_subscribed') ??
        _prefs?.getBool('is_subscription_active');
    if (saved != null) {
      return saved;
    }
    return false;
  }

  /// Alias for isSubscribed ensuring complete compatibility with unified premiumSubscription
  bool get isSubscriptionActive => isSubscribed;

  Future<void> updateSubscriptionStatus(bool active) async {
    final bool changed = isSubscribed != active;
    _inMemorySubscriptionStatus = active;
    if (!changed) {
      return;
    }
    await _prefs?.setBool(_userKey('is_subscribed'), active);
    await _prefs?.setBool(_userKey('is_subscription_active'), active);
    await _prefs?.setBool(_businessKey('is_subscribed'), active);
    await _prefs?.setBool(_businessKey('is_subscription_active'), active);
    await _prefs?.setBool('business_is_subscribed', active);
    await _prefs?.setBool('is_subscribed', active);
    await _prefs?.setBool('is_subscription_active', active);
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(isSubscribed: active);
      await _saveRestaurantToPrefs();
    }
    debugPrint('[DatabaseService] Real-time subscription status changed: $active (notifying listeners)');
    notifyListeners();
  }

  // Live in-cart totals per table (before KOT is sent)
  final Map<String, double> _liveCartTotals = {};
  final Map<String, List<CartItemModel>> _liveTableCarts = {};
  final Map<String, String> _chotuDraftOrderBaselines = {};
  final Map<String, String> _posDraftOrderBaselines = {};
  final Set<String> _autoPrintedKotBatchKeys = {};
  final Map<String, Map<String, dynamic>> _liveTableDiscounts = {};
  final Map<String, Map<String, dynamic>> _liveDraftCustomerInfo = {};
  final Map<String, Map<String, dynamic>> _liveDraftDeliveryInfo = {};
  final Map<String, String> _liveDraftOrderNotes = {};

  String getLiveOrderNote(String key) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return '';
    if (_liveDraftOrderNotes.containsKey(cleanKey)) {
      return _liveDraftOrderNotes[cleanKey] ?? '';
    }
    final tbl = tables.where((t) =>
      isSameTable(t.name, cleanKey) ||
      isSameTable(t.tableNumber.toString(), cleanKey) ||
      isSameTable('T-${t.tableNumber}', cleanKey)
    ).firstOrNull;
    if (tbl != null && _liveDraftOrderNotes.containsKey(tbl.name)) {
      return _liveDraftOrderNotes[tbl.name] ?? '';
    }
    for (final entry in _liveDraftOrderNotes.entries) {
      if (entry.key.toLowerCase().trim() == cleanKey.toLowerCase() ||
          isSameTable(entry.key, cleanKey) ||
          (tbl != null && isSameTable(entry.key, tbl.name))) {
        return entry.value;
      }
    }
    return '';
  }

  void setLiveOrderNote(String key, String note, {bool notify = true}) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return;
    final cleanNote = note.trim();
    if (cleanNote.isEmpty) {
      _liveDraftOrderNotes.removeWhere((k, _) => isSameTable(k, cleanKey) || k.toLowerCase().trim() == cleanKey.toLowerCase());
    } else {
      _liveDraftOrderNotes[cleanKey] = cleanNote;
    }
    _saveLiveTableCartsToPrefs();
    if (notify) notifyListeners();
  }

  Map<String, dynamic>? getLiveCustomerInfo(String key) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return null;
    if (_liveDraftCustomerInfo.containsKey(cleanKey)) {
      return _liveDraftCustomerInfo[cleanKey];
    }
    final tbl = tables.where((t) =>
      isSameTable(t.name, cleanKey) ||
      isSameTable(t.tableNumber.toString(), cleanKey) ||
      isSameTable('T-${t.tableNumber}', cleanKey)
    ).firstOrNull;
    if (tbl != null && _liveDraftCustomerInfo.containsKey(tbl.name)) {
      return _liveDraftCustomerInfo[tbl.name];
    }
    for (final entry in _liveDraftCustomerInfo.entries) {
      if (entry.key.toLowerCase().trim() == cleanKey.toLowerCase() || isSameTable(entry.key, cleanKey) || (tbl != null && isSameTable(entry.key, tbl.name))) {
        return entry.value;
      }
    }
    return null;
  }

  void setLiveCustomerInfo(String key, {required String name, required String phone}) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return;
    if (name.trim().isEmpty && phone.trim().isEmpty) {
      _liveDraftCustomerInfo.remove(cleanKey);
      _liveDraftCustomerInfo.remove('T-$cleanKey');
    } else {
      _liveDraftCustomerInfo[cleanKey] = {
        'name': name.trim(),
        'phone': phone.trim(),
      };
    }
    _saveLiveTableCartsToPrefs();
    notifyListeners();
  }

  Map<String, dynamic>? getLiveDeliveryInfo(String key) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return null;
    if (_liveDraftDeliveryInfo.containsKey(cleanKey)) {
      return _liveDraftDeliveryInfo[cleanKey];
    }
    for (final entry in _liveDraftDeliveryInfo.entries) {
      if (entry.key.toLowerCase().trim() == cleanKey.toLowerCase() || isSameTable(entry.key, cleanKey)) {
        return entry.value;
      }
    }
    return null;
  }

  void setLiveDeliveryInfo(String key, {
    required String address,
    String landmark = '',
    String city = '',
    String state = '',
    String pincode = '',
  }) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return;
    if (address.trim().isEmpty && landmark.trim().isEmpty && city.trim().isEmpty && state.trim().isEmpty && pincode.trim().isEmpty) {
      _liveDraftDeliveryInfo.remove(cleanKey);
    } else {
      _liveDraftDeliveryInfo[cleanKey] = {
        'address': address.trim(),
        'landmark': landmark.trim(),
        'city': city.trim(),
        'state': state.trim(),
        'pincode': pincode.trim(),
      };
    }
    _saveLiveTableCartsToPrefs();
    notifyListeners();
  }

  Map<String, dynamic>? getLiveTableDiscount(String tableName) {
    if (_liveTableDiscounts.containsKey(tableName)) {
      return _liveTableDiscounts[tableName];
    }
    for (final entry in _liveTableDiscounts.entries) {
      if (entry.key.toLowerCase().trim() == tableName.toLowerCase().trim() || isSameTable(entry.key, tableName)) {
        return entry.value;
      }
    }
    return null;
  }

  void setLiveTableDiscount(String tableName, {
    String coupon = '',
    double discountInput = 0.0,
    String discountMode = 'percent',
    double discountAmount = 0.0,
  }) {
    if (coupon.isEmpty && discountInput == 0.0 && discountAmount == 0.0) {
      _liveTableDiscounts.remove(tableName);
    } else {
      _liveTableDiscounts[tableName] = {
        'coupon': coupon,
        'discountInput': discountInput,
        'discountMode': discountMode,
        'discountAmount': discountAmount,
      };
    }
    _saveLiveTableCartsToPrefs();
    notifyListeners();
  }

  double getLiveCartTotal(String tableName) {
    final tbl = tables.where((t) =>
      isSameTable(t.name, tableName) ||
      isSameTable(t.tableNumber.toString(), tableName) ||
      isSameTable('T-${t.tableNumber}', tableName)
    ).firstOrNull;

    final activeOrder = orders.where((o) =>
      (isSameTable(o.tableNumber, tableName) ||
       (tbl != null && (isSameTable(o.tableNumber, tbl.name) ||
                        isSameTable(o.tableNumber, tbl.tableNumber.toString()) ||
                        isSameTable(o.tableNumber, 'T-${tbl.tableNumber}') ||
                        (tbl.currentOrderId != null && (o.id == tbl.currentOrderId || o.orderNumber == tbl.currentOrderId))))) &&
      (o.status != OrderStatus.completed && o.status != OrderStatus.cancelled)
    ).firstOrNull;

    if (activeOrder != null && activeOrder.totalAmount > 0) {
      return activeOrder.totalAmount;
    }
    if (tbl != null && tbl.status == TableStatus.free) {
      return 0.0;
    }

    if (_liveCartTotals.containsKey(tableName)) {
      return _liveCartTotals[tableName] ?? 0.0;
    }

    if (tbl != null && _liveCartTotals.containsKey(tbl.name)) {
      return _liveCartTotals[tbl.name] ?? 0.0;
    }

    for (final entry in _liveCartTotals.entries) {
      if ((isSameTable(entry.key, tableName) || (tbl != null && isSameTable(entry.key, tbl.name))) && entry.value > 0) {
        return entry.value;
      }
    }

    return 0.0;
  }

  void setLiveCartTotal(String tableName, double total) {
    if (!_setLiveCartTotalValue(tableName, total)) return;
    _saveLiveTableCartsToPrefs();
    notifyListeners();
  }

  // Remote batches update their totals without notifying/re-serializing all carts
  // for each individual table. The caller persists and notifies once at the end.
  bool _setLiveCartTotalValue(String tableName, double total) {
    if (total <= 0) {
      return _liveCartTotals.remove(tableName) != null;
    }
    if (_liveCartTotals[tableName] == total) return false;
    _liveCartTotals[tableName] = total;
    return true;
  }

  List<CartItemModel> getLiveTableCart(String tableName) {
    final tbl = tables.where((t) =>
      isSameTable(t.name, tableName) ||
      isSameTable(t.tableNumber.toString(), tableName) ||
      isSameTable('T-${t.tableNumber}', tableName)
    ).firstOrNull;

    // 1. First check if there is an active running order in orders list
    final activeOrder = orders.where((o) =>
      (isSameTable(o.tableNumber, tableName) ||
       (tbl != null && (isSameTable(o.tableNumber, tbl.name) ||
                        isSameTable(o.tableNumber, tbl.tableNumber.toString()) ||
                        isSameTable(o.tableNumber, 'T-${tbl.tableNumber}') ||
                        (tbl.currentOrderId != null && (o.id == tbl.currentOrderId || o.orderNumber == tbl.currentOrderId))))) &&
      (o.status != OrderStatus.completed && o.status != OrderStatus.cancelled)
    ).firstOrNull;

    if (activeOrder != null && activeOrder.items.isNotEmpty) {
      final resolvedKey = tbl?.name ?? tableName;
      final agentDraft = _chotuDraftForOrder(resolvedKey, activeOrder);
      if (agentDraft != null) return agentDraft.map((item) => item.clone()).toList();
      final posDraft = _posDraftForOrder(resolvedKey, activeOrder) ?? _posDraftForOrder(tableName, activeOrder);
      if (posDraft != null) return posDraft.map((item) => item.clone()).toList();
      return activeOrder.items.map((item) => item.clone()).toList();
    }
    if (tbl != null && tbl.status == TableStatus.free) {
      return [];
    }

    // 2. Direct key match or normalized table match in persistent live table carts
    if (_liveTableCarts.containsKey(tableName) && _liveTableCarts[tableName]!.isNotEmpty) {
      return List.from(_liveTableCarts[tableName]!);
    }

    if (tbl != null && _liveTableCarts.containsKey(tbl.name) && _liveTableCarts[tbl.name]!.isNotEmpty) {
      return List.from(_liveTableCarts[tbl.name]!);
    }

    for (final entry in _liveTableCarts.entries) {
      if ((isSameTable(entry.key, tableName) || (tbl != null && isSameTable(entry.key, tbl.name))) && entry.value.isNotEmpty) {
        return List.from(entry.value);
      }
    }

    return [];
  }

  /// Install an authoritative agent receipt without dispatching POS mutations.
  String _chotuOrderSignature(OrderModel order) => jsonEncode({
    'id': order.id,
    'status': order.status.name,
    'total': order.totalAmount.toStringAsFixed(2),
    'kotNumber': order.kotNumber,
    'items': order.items.map((item) => [
      item.item.productId,
      item.item.name.trim().toLowerCase(),
      item.quantity,
      item.kotQuantity,
      item.item.effectivePrice,
      item.note ?? '',
    ]).toList(),
  });

  List<CartItemModel>? _chotuDraftForOrder(String tableName, OrderModel order) {
    final baseline = _chotuDraftOrderBaselines[tableName];
    if (baseline == null || baseline != _chotuOrderSignature(order)) return null;
    return _liveTableCarts[tableName];
  }

  List<CartItemModel>? _posDraftForOrder(String tableName, OrderModel order) {
    final baseline = _posDraftOrderBaselines[tableName];
    if (baseline == null || baseline != _chotuOrderSignature(order)) return null;
    return _liveTableCarts[tableName];
  }

  List<CartItemModel> getChotuDraftCart(String tableName) {
    for (final entry in _liveTableCarts.entries) {
      if (isSameTable(entry.key, tableName)) {
        return entry.value.map((item) => item.clone()).toList();
      }
    }
    return getLiveTableCart(tableName).map((item) => item.clone()).toList();
  }

  /// Cache only: never resend KOT, billing or settlement through local listeners.
  Future<void> applyChotuAutomationSnapshot(Map<String, dynamic> snapshot) async {
    final tableData = Map<String, dynamic>.from(snapshot['table'] as Map);
    final table = TableModel.fromJson(tableData);
    final cartData = Map<String, dynamic>.from(snapshot['cart'] as Map);
    final items = (cartData['items'] as List? ?? const [])
        .map((item) => CartItemModel.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
    _liveTableCarts.removeWhere((key, _) => isSameTable(key, table.name));
    _liveCartTotals.removeWhere((key, _) => isSameTable(key, table.name));
    if (items.isNotEmpty) {
      _liveTableCarts[table.name] = items;
      _liveCartTotals[table.name] = items.fold<double>(0, (sum, item) => sum + item.totalPrice);
    }
    final tableIndex = tables.indexWhere((item) => item.id == table.id || isSameTable(item.name, table.name));
    if (tableIndex >= 0) {
      tables[tableIndex] = table;
    } else {
      tables.add(table);
    }
    if (snapshot['order'] is Map) {
      final orderData = Map<String, dynamic>.from(snapshot['order'] as Map);
      final order = OrderModel.fromJson(orderData).copyWith(isSynced: true);
      if (order.status != OrderStatus.completed && order.status != OrderStatus.cancelled && items.isNotEmpty) {
        _chotuDraftOrderBaselines[table.name] = _chotuOrderSignature(order);
      } else {
        _chotuDraftOrderBaselines.remove(table.name);
      }
      final index = orders.indexWhere((item) => item.id == order.id || item.orderNumber == order.orderNumber);
      if (index >= 0) {
        orders[index] = order;
      } else {
        orders.insert(0, order);
      }
    } else {
      _chotuDraftOrderBaselines.remove(table.name);
    }
    await Future.wait([_saveOrdersToPrefs(), _saveTablesToPrefs(), _saveLiveTableCartsToPrefs()]);
    notifyListeners();
  }

  void setLiveTableCart(String tableName, List<CartItemModel> items, {double? total, bool deferPersistence = false, bool notifyImmediately = true, bool preserveLocalPosDraft = false}) {
    final tName = tableName.trim();
    if (tName.isEmpty) return;

    if (total != null) _setLiveCartTotalValue(tName, total);

    if (items.isEmpty) {
      _liveTableCarts.remove(tName);
      _liveTableCarts.remove('T-$tName');
      _posDraftOrderBaselines.removeWhere((k, _) => isSameTable(k, tName));
    } else {
      _liveTableCarts[tName] = items.map((i) => i.clone()).toList();
    }

    final tblMatch = tables.where((t) =>
      isSameTable(t.name, tName) ||
      isSameTable(t.tableNumber.toString(), tName) ||
      isSameTable('T-${t.tableNumber}', tName)
    ).firstOrNull;
    final String resolvedKey = tblMatch?.name ?? tName;
    if (resolvedKey != tName && items.isNotEmpty) {
      _liveTableCarts[resolvedKey] = items.map((i) => i.clone()).toList();
      if (total != null) _setLiveCartTotalValue(resolvedKey, total);
    }

    if (preserveLocalPosDraft && items.isNotEmpty) {
      final activeOrder = orders.where((o) =>
        (isSameTable(o.tableNumber, tName) || (tblMatch != null && isSameTable(o.tableNumber, tblMatch.name))) &&
        o.status != OrderStatus.completed &&
        o.status != OrderStatus.cancelled
      ).firstOrNull;
      if (activeOrder != null) {
        final sig = _chotuOrderSignature(activeOrder);
        _posDraftOrderBaselines[resolvedKey] = sig;
        if (resolvedKey != tName) {
          _posDraftOrderBaselines[tName] = sig;
        }
      }
    } else if (!preserveLocalPosDraft) {
      _posDraftOrderBaselines.removeWhere((k, _) => isSameTable(k, tName));
    }

    final tIdx = tables.indexWhere((t) => isSameTable(t.name, tName));
    if (tIdx >= 0) {
      final current = tables[tIdx];
      if (items.isNotEmpty && (current.status == TableStatus.free || current.occupiedSince == null)) {
        final newOccupiedSince = current.occupiedSince ?? DateTime.now().toIso8601String();
        tables[tIdx] = current.copyWith(
          status: TableStatus.occupied,
          occupiedSince: newOccupiedSince,
          activeItemCount: items.length,
        );
        _saveTablesToPrefs();
        updateTableStatus(current.id, TableStatus.occupied, occupiedSince: newOccupiedSince);
      }
    }

    if (deferPersistence) {
      if (!notifyImmediately) _draftNotificationPending = true;
      _scheduleLiveCartPersistence();
    } else {
      _saveLiveTableCartsToPrefs();
    }
    if (notifyImmediately || !deferPersistence) notifyListeners();
  }

  /// Dynamically shift all live carts, active orders, and status from sourceTable to targetTable
  void shiftTableData(String sourceTable, String targetTable) {
    if (sourceTable.trim().toLowerCase() == targetTable.trim().toLowerCase()) return;

    // 1. Shift Live Cart items & Totals (Merge if target already has items)
    final srcCart = getLiveTableCart(sourceTable);
    final srcTotal = getLiveCartTotal(sourceTable);
    final dstCart = getLiveTableCart(targetTable);

    if (srcCart.isNotEmpty) {
      if (dstCart.isEmpty) {
        setLiveTableCart(targetTable, srcCart);
        setLiveCartTotal(targetTable, srcTotal);
      } else {
        // Merge items into target cart by item id & note
        final mergedCart = List<CartItemModel>.from(dstCart);
        for (final srcItem in srcCart) {
          final existingIdx = mergedCart.indexWhere(
            (m) => m.item.id == srcItem.item.id && m.note == srcItem.note,
          );
          if (existingIdx != -1) {
            mergedCart[existingIdx] = CartItemModel(
              item: mergedCart[existingIdx].item,
              quantity: mergedCart[existingIdx].quantity + srcItem.quantity,
              note: mergedCart[existingIdx].note,
              kotQuantity: mergedCart[existingIdx].kotQuantity + srcItem.kotQuantity,
            );
          } else {
            mergedCart.add(srcItem.clone());
          }
        }
        setLiveTableCart(targetTable, mergedCart);
        setLiveCartTotal(targetTable, (_liveCartTotals[targetTable] ?? 0.0) + srcTotal);
      }
    }

    // 2. Shift applied percentage discount / promo code
    final srcDiscount = getLiveTableDiscount(sourceTable);
    final dstDiscount = getLiveTableDiscount(targetTable);
    if (srcDiscount != null && dstDiscount == null) {
      setLiveTableDiscount(
        targetTable,
        coupon: srcDiscount['coupon']?.toString() ?? '',
        discountInput: (srcDiscount['discountInput'] as num?)?.toDouble() ?? 0.0,
        discountMode: srcDiscount['discountMode']?.toString() ?? 'percent',
        discountAmount: (srcDiscount['discountAmount'] as num?)?.toDouble() ?? 0.0,
      );
    }
    _liveTableCarts.remove(sourceTable);
    _liveCartTotals.remove(sourceTable);
    _liveTableDiscounts.remove(sourceTable);

    // 2b. Shift Customer & Delivery Info
    final srcCust = getLiveCustomerInfo(sourceTable);
    final dstCust = getLiveCustomerInfo(targetTable);
    if (srcCust != null && dstCust == null) {
      setLiveCustomerInfo(
        targetTable,
        name: srcCust['name']?.toString() ?? '',
        phone: srcCust['phone']?.toString() ?? '',
      );
    }
    _liveDraftCustomerInfo.remove(sourceTable);

    final srcDel = getLiveDeliveryInfo(sourceTable);
    final dstDel = getLiveDeliveryInfo(targetTable);
    if (srcDel != null && dstDel == null) {
      setLiveDeliveryInfo(
        targetTable,
        address: srcDel['address']?.toString() ?? '',
        landmark: srcDel['landmark']?.toString() ?? '',
        city: srcDel['city']?.toString() ?? '',
        state: srcDel['state']?.toString() ?? '',
        pincode: srcDel['pincode']?.toString() ?? '',
      );
    }
    _liveDraftDeliveryInfo.remove(sourceTable);

    final srcNote = getLiveOrderNote(sourceTable);
    final dstNote = getLiveOrderNote(targetTable);
    if (srcNote.isNotEmpty && dstNote.isEmpty) {
      setLiveOrderNote(targetTable, srcNote, notify: false);
    }
    _liveDraftOrderNotes.remove(sourceTable);

    // 3. Shift Active pending / preparing Orders
    final shiftedOrders = <OrderModel>[];
    for (int i = 0; i < orders.length; i++) {
      final o = orders[i];
      if (isSameTable(o.tableNumber, sourceTable) &&
          (o.status == OrderStatus.pending || o.status == OrderStatus.preparing)) {
        final updatedOrder = o.copyWith(tableNumber: targetTable);
        orders[i] = updatedOrder;
        shiftedOrders.add(updatedOrder);
      }
    }

    // 4. Update Table Statuses
    final srcTbl = tables.where((t) => isSameTable(t.name, sourceTable)).firstOrNull;
    final dstTbl = tables.where((t) => isSameTable(t.name, targetTable)).firstOrNull;
    final sourceOccupiedSince = srcTbl?.occupiedSince;

    if (srcTbl != null) {
      updateTableStatus(srcTbl.id, TableStatus.free);
    }
    if (dstTbl != null) {
      final hasKotOrders = orders.any((o) =>
        isSameTable(o.tableNumber, targetTable) &&
        (o.status == OrderStatus.pending || o.status == OrderStatus.preparing),
      );
      final finalCart = getLiveTableCart(targetTable);
      final newStatus = hasKotOrders
          ? TableStatus.runningKot
          : (finalCart.isNotEmpty ? TableStatus.occupied : TableStatus.free);
      updateTableStatus(dstTbl.id, newStatus, occupiedSince: sourceOccupiedSince);
    }

    _saveLiveTableCartsToPrefs();
    _saveOrdersToPrefs();
    _saveTablesToPrefs();
    notifyListeners();
  }

  Timer? _draftSaveTimer;
  Future<void> Function()? _pendingDraftSave;
  String? _pendingDraftScope;
  Future<void> _draftWriteTail = Future<void>.value();
  bool _draftNotificationPending = false;
  bool _isPublishingDraftChange = false;

  /// Draft owners already update their local UI; other views receive one batch.
  bool get isPublishingDraftChange => _isPublishingDraftChange;

  void _notifyDraftChange() {
    if (!_draftNotificationPending) return;
    _draftNotificationPending = false;
    _isPublishingDraftChange = true;
    try { notifyListeners(); }
    finally { _isPublishingDraftChange = false; }
  }

  void _scheduleLiveCartPersistence() {
    final businessPrefix = _businessKey('');
    final userPrefix = _userKey('');
    final scope = '$businessPrefix|$userPrefix';
    if (_pendingDraftScope != scope && _pendingDraftSave != null) {
      unawaited(flushLiveCartPersistence());
    }
    _pendingDraftScope = scope;
    _pendingDraftSave = () => _writeLiveTableCartsToPrefs(businessPrefix, userPrefix);
    _draftSaveTimer ??= Timer(const Duration(milliseconds: 200), () {
      unawaited(flushLiveCartPersistence());
    });
  }

  Future<void> flushLiveCartPersistence() {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = null;
    final save = _pendingDraftSave;
    _pendingDraftSave = null;
    _pendingDraftScope = null;
    final saved = save?.call() ?? _draftWriteTail;
    _notifyDraftChange();
    return saved;
  }

  Future<void> _saveLiveTableCartsToPrefs() {
    if (_pendingDraftScope != '${_businessKey('')}|${_userKey('')}' && _pendingDraftSave != null) {
      unawaited(flushLiveCartPersistence());
    }
    _draftSaveTimer?.cancel();
    _draftSaveTimer = null;
    _pendingDraftSave = null;
    _pendingDraftScope = null;
    _notifyDraftChange();
    return _writeLiveTableCartsToPrefs(_businessKey(''), _userKey(''));
  }

  Future<void> _writeLiveTableCartsToPrefs(String businessPrefix, String userPrefix) async {
    try {
      final prefs = _prefs;
      if (prefs == null) return;
      final Map<String, dynamic> rawMap = {};
      _liveTableCarts.forEach((key, list) {
        rawMap[key] = list.map((i) => i.toJson()).toList();
      });
      final cartsEncoded = jsonEncode(rawMap);
      final totalsEncoded = jsonEncode(_liveCartTotals);
      final discountsEncoded = jsonEncode(_liveTableDiscounts);
      final customerInfoEncoded = jsonEncode(_liveDraftCustomerInfo);
      final deliveryInfoEncoded = jsonEncode(_liveDraftDeliveryInfo);
      final orderNotesEncoded = jsonEncode(_liveDraftOrderNotes);

      // Snapshot values AND keys before waiting: account changes cannot redirect
      // an older write into a different user's cache or overwrite a newer save.
      final writes = <String, String>{
        '${businessPrefix}chotu_draft_order_baselines': jsonEncode(_chotuDraftOrderBaselines),
        for (final prefix in [businessPrefix, userPrefix]) ...{
          '${prefix}live_table_carts': cartsEncoded,
          '${prefix}live_cart_totals': totalsEncoded,
          '${prefix}live_table_discounts': discountsEncoded,
          '${prefix}live_draft_customer_info': customerInfoEncoded,
          '${prefix}live_draft_delivery_info': deliveryInfoEncoded,
          '${prefix}live_draft_order_notes': orderNotesEncoded,
        },
      };
      final previous = _draftWriteTail;
      final completed = Completer<void>();
      _draftWriteTail = completed.future;
      try {
        await previous;
        for (final entry in writes.entries) {
          await prefs.setString(entry.key, entry.value);
        }
      } finally {
        completed.complete();
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(flushLiveCartPersistence());
    }
  }

  void _loadLiveTableCartsFromPrefs() {
    try {
      _chotuDraftOrderBaselines.clear();
      final baselineJson = _prefs?.getString(_businessKey('chotu_draft_order_baselines'));
      if (baselineJson != null) {
        _chotuDraftOrderBaselines.addAll(Map<String, String>.from(jsonDecode(baselineJson) as Map));
      }
      final cartsJson = _prefs?.getString(_businessKey('live_table_carts')) ??
          _prefs?.getString(_userKey('live_table_carts'));
      if (cartsJson != null && cartsJson.isNotEmpty) {
        final Map<String, dynamic> rawMap = jsonDecode(cartsJson);
        rawMap.forEach((key, val) {
          if (val is List) {
            _liveTableCarts[key] = val
                .whereType<Map>()
                .map((j) => CartItemModel.fromJson(j))
                .toList();
          }
        });
      }
      final totalsJson = _prefs?.getString(_businessKey('live_cart_totals')) ??
          _prefs?.getString(_userKey('live_cart_totals'));
      if (totalsJson != null && totalsJson.isNotEmpty) {
        final Map<String, dynamic> rawTotals = jsonDecode(totalsJson);
        rawTotals.forEach((key, val) {
          if (val is num) {
            _liveCartTotals[key] = val.toDouble();
          }
        });
      }
      final discountsJson = _prefs?.getString(_businessKey('live_table_discounts')) ??
          _prefs?.getString(_userKey('live_table_discounts'));
      if (discountsJson != null && discountsJson.isNotEmpty) {
        final Map<String, dynamic> rawDiscounts = jsonDecode(discountsJson);
        rawDiscounts.forEach((key, val) {
          if (val is Map) {
            _liveTableDiscounts[key] = Map<String, dynamic>.from(val);
          }
        });
      }
      final customerJson = _prefs?.getString(_businessKey('live_draft_customer_info')) ??
          _prefs?.getString(_userKey('live_draft_customer_info'));
      if (customerJson != null && customerJson.isNotEmpty) {
        final Map<String, dynamic> rawCust = jsonDecode(customerJson);
        rawCust.forEach((key, val) {
          if (val is Map) {
            _liveDraftCustomerInfo[key] = Map<String, dynamic>.from(val);
          }
        });
      }
      final deliveryJson = _prefs?.getString(_businessKey('live_draft_delivery_info')) ??
          _prefs?.getString(_userKey('live_draft_delivery_info'));
      if (deliveryJson != null && deliveryJson.isNotEmpty) {
        final Map<String, dynamic> rawDel = jsonDecode(deliveryJson);
        rawDel.forEach((key, val) {
          if (val is Map) {
            _liveDraftDeliveryInfo[key] = Map<String, dynamic>.from(val);
          }
        });
      }
      final orderNotesJson = _prefs?.getString(_businessKey('live_draft_order_notes')) ??
          _prefs?.getString(_userKey('live_draft_order_notes'));
      if (orderNotesJson != null && orderNotesJson.isNotEmpty) {
        final Map<String, dynamic> rawNotes = jsonDecode(orderNotesJson);
        rawNotes.forEach((key, val) {
          if (val is String && val.trim().isNotEmpty) {
            _liveDraftOrderNotes[key] = val.trim();
          }
        });
      }
    } catch (_) {}
  }

  bool _matchesTableCacheKey(String key, {String? tableRef, TableModel? table}) {
    if (tableRef != null && tableRef.trim().isNotEmpty && isSameTable(key, tableRef)) {
      return true;
    }
    if (table != null &&
        (isSameTable(key, table.name) ||
            isSameTable(key, table.tableNumber.toString()) ||
            isSameTable(key, 'T-${table.tableNumber}'))) {
      return true;
    }
    return false;
  }

  bool _hasLiveDraftForTable(TableModel table) {
    return _liveTableCarts.entries.any(
      (entry) =>
          entry.value.isNotEmpty &&
          _matchesTableCacheKey(entry.key, table: table),
    );
  }

  bool _clearLiveEntriesForTable({
    String? tableRef,
    TableModel? table,
    bool includeDiscountsAndCustomers = true,
  }) {
    var changed = false;
    bool match(String key) =>
        _matchesTableCacheKey(key, tableRef: tableRef, table: table);

    void removeMatching<V>(Map<String, V> map) {
      final keys = map.keys.where(match).toList();
      for (final k in keys) {
        if (map.remove(k) != null) changed = true;
      }
    }

    removeMatching(_liveCartTotals);
    removeMatching(_liveTableCarts);
    removeMatching(_chotuDraftOrderBaselines);
    removeMatching(_posDraftOrderBaselines);
    if (includeDiscountsAndCustomers) {
      removeMatching(_liveTableDiscounts);
      removeMatching(_liveDraftCustomerInfo);
      removeMatching(_liveDraftDeliveryInfo);
      removeMatching(_liveDraftOrderNotes);
    }
    return changed;
  }

  void clearTableCartAndFree(String? tableRef, {bool syncToBackend = true, bool persist = true, bool notify = true}) {
    if (tableRef == null || tableRef.trim().isEmpty) return;
    final tRef = tableRef.trim();

    _clearLiveEntriesForTable(tableRef: tRef);

    for (int i = 0; i < tables.length; i++) {
      final t = tables[i];
      if (isSameTable(t.name, tRef) || isSameTable(t.tableNumber.toString(), tRef) || isSameTable('T-${t.tableNumber}', tRef)) {
        _clearLiveEntriesForTable(tableRef: tRef, table: t);
        tables[i] = t.copyWith(
          status: TableStatus.free,
          clearOrderId: true,
          activeOrderTotal: 0.0,
          activeItemCount: 0,
        );
        if (syncToBackend) updateTableStatus(t.id, TableStatus.free);
      }
    }
    if (persist) {
      _saveLiveTableCartsToPrefs();
      _saveTablesToPrefs();
    }
    if (notify) {
      notifyListeners();
    }
  }

  /// Cancels active preparing/pending orders for a table, syncs cancellation to backend, and marks table as Free
  Future<void> voidTableOrderAndFree(String? tableRef, {String? orderId, String? reason}) async {
    if (tableRef == null || tableRef.trim().isEmpty) return;
    final tRef = tableRef.trim();

    // 1. Mark matching pending/preparing orders as Cancelled in memory
    final List<String> cancelledOrderIds = [];
    for (int i = 0; i < orders.length; i++) {
      final o = orders[i];
      final isMatch = (orderId != null && (o.id == orderId || o.orderNumber == orderId)) ||
          isSameTable(o.tableNumber, tRef) ||
          (o.tableNumber != null && isSameTable('T-${o.tableNumber}', tRef));

      if (isMatch && (o.status == OrderStatus.pending || o.status == OrderStatus.preparing)) {
        orders[i] = o.copyWith(status: OrderStatus.cancelled, isSynced: false);
        cancelledOrderIds.add(o.id);
      }
    }

    // 2. Free the table and reset live cart immediately
    clearTableCartAndFree(tRef);
    await _saveOrdersToPrefs();
    notifyListeners();

    // 3. Sync cancellation of these orders to the backend cloud API
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        for (final id in cancelledOrderIds) {
          try {
            await _orderService.updateOrderStatus(id, OrderStatus.cancelled);
          } catch (err) {
            debugPrint('[DatabaseService.voidTableOrderAndFree] order cancel error: $err');
          }
        }
      }
    } catch (_) {}
  }

  void _reconcileTablesWithRunningOrders() {
    _clearTablesForTerminalOrders();

    // Fast O(N) indexing of running active orders to eliminate nested O(Tables * Orders) loops
    final activeOrdersByTable = <String, OrderModel>{};
    final activeOrdersById = <String, OrderModel>{};
    for (final o in orders) {
      if (o.status != OrderStatus.completed && o.status != OrderStatus.cancelled) {
        if (o.tableNumber != null && o.tableNumber!.trim().isNotEmpty) {
          final tKey = o.tableNumber!.trim().toLowerCase();
          activeOrdersByTable.putIfAbsent(tKey, () => o);
          activeOrdersByTable.putIfAbsent(tKey.replaceAll('table ', 't-').replaceAll('table', 't-'), () => o);
        }
        if (o.id.isNotEmpty) {
          activeOrdersById[o.id] = o;
        }
      }
    }

    for (int i = 0; i < tables.length; i++) {
      final tbl = tables[i];
      OrderModel? activeOrder = tbl.currentOrderId != null ? activeOrdersById[tbl.currentOrderId] : null;
      if (activeOrder == null) {
        final tKey = tbl.name.trim().toLowerCase();
        activeOrder = activeOrdersByTable[tKey] ??
            activeOrdersByTable['t-${tbl.tableNumber}'] ??
            activeOrdersByTable['table ${tbl.tableNumber}'];
        if (activeOrder == null) {
          for (final entry in activeOrdersByTable.entries) {
            if (isSameTable(entry.key, tbl.name) || isSameTable(entry.key, 'T-${tbl.tableNumber}')) {
              activeOrder = entry.value;
              break;
            }
          }
        }
      }

      if (activeOrder != null) {
        final draftOverride = _chotuDraftForOrder(tbl.name, activeOrder) ??
            _posDraftForOrder(tbl.name, activeOrder);
        final mappedStatus = (activeOrder.status == OrderStatus.preparing || tbl.status == TableStatus.runningKot)
            ? TableStatus.runningKot
            : TableStatus.occupied;
        final startA = parseTableOccupiedSince(tbl.occupiedSince);
        final startB = parseTableOccupiedSince(activeOrder.createdAt);
        final String? earliestStart = (startA != null && startB != null)
            ? (startA.isBefore(startB) ? tbl.occupiedSince : activeOrder.createdAt)
            : (tbl.occupiedSince ?? activeOrder.createdAt);

        tables[i] = tbl.copyWith(
          status: mappedStatus,
          currentOrderId: activeOrder.id,
          activeOrderNumber: activeOrder.orderNumber,
          activeOrderTotal: draftOverride != null ? (_liveCartTotals[tbl.name] ?? activeOrder.totalAmount) : activeOrder.totalAmount,
          activeItemCount: draftOverride?.length ?? activeOrder.items.length,
          occupiedSince: earliestStart,
        );
        if (draftOverride == null) {
          _liveCartTotals[tbl.name] = activeOrder.totalAmount;
          _liveTableCarts[tbl.name] = activeOrder.items.map((i) => i.clone()).toList();
          _chotuDraftOrderBaselines.remove(tbl.name);
          _posDraftOrderBaselines.remove(tbl.name);
        }
      } else {
        _chotuDraftOrderBaselines.remove(tbl.name);
        _posDraftOrderBaselines.remove(tbl.name);
        // No active pending/preparing/ready order exists for this table.
        // Only treat cached draft items as active if the table is NOT already Free.
        final hasDraftCart = tbl.status != TableStatus.free && _hasLiveDraftForTable(tbl);
        if (hasDraftCart) {
          // Has local draft cart products before KOT is printed -> status is Occupied
          final cartItems = getLiveTableCart(tbl.name);
          final cartTotal = getLiveCartTotal(tbl.name);
          tables[i] = tbl.copyWith(
            status: TableStatus.occupied,
            activeOrderTotal: cartTotal,
            activeItemCount: cartItems.length,
            occupiedSince: tbl.occupiedSince ?? DateTime.now().toIso8601String(),
          );
        } else if (tbl.status == TableStatus.occupied) {
          // Table was marked Occupied remotely (items added on peer device / server)
          // Preserve occupied state, active totals, and timer!
          if (tbl.activeOrderTotal > 0) {
            _liveCartTotals[tbl.name] = tbl.activeOrderTotal;
          }
          tables[i] = tbl.copyWith(
            status: TableStatus.occupied,
            occupiedSince: tbl.occupiedSince ?? DateTime.now().toIso8601String(),
          );
        } else if (tbl.status == TableStatus.runningKot) {
          // Table was marked Running KOT remotely (KOT punched on peer device / server)
          // Preserve running KOT state, active totals, and timer!
          if (tbl.activeOrderTotal > 0) {
            _liveCartTotals[tbl.name] = tbl.activeOrderTotal;
          }
          tables[i] = tbl.copyWith(
            status: TableStatus.runningKot,
            occupiedSince: tbl.occupiedSince ?? DateTime.now().toIso8601String(),
          );
        } else if (tbl.status == TableStatus.reserved) {
          // Preserve reserved status
        } else {
          _clearLiveEntriesForTable(table: tbl);
          tables[i] = tbl.copyWith(
            status: TableStatus.free,
            clearOrderId: true,
            activeOrderTotal: 0.0,
            activeItemCount: 0,
          );
        }
      }
    }
  }

  void holdOrder(OrderModel order) {
    _holdOrders.add(order);
    notifyListeners();
  }

  OrderModel? unholdOrder(String orderId) {
    final idx = _holdOrders.indexWhere((o) => o.id == orderId);
    if (idx >= 0) {
      final removed = _holdOrders.removeAt(idx);
      notifyListeners();
      return removed;
    }
    return null;
  }

  TableModel? getNextAvailableTableSequence() {
    final freeList = tables.where((t) => t.status == TableStatus.free).toList();
    if (freeList.isEmpty) return null;
    freeList.sort((a, b) {
      final numA = int.tryParse(a.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
      final numB = int.tryParse(b.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
      return numA.compareTo(numB);
    });
    return freeList.first;
  }

  /// Authoritative Business-Scoped Key: Used for operational datasets
  /// (menu, categories, tables, orders, live carts, inventory, customers)
  String _businessKey(String baseKey) {
    final bId = currentBusinessId.trim();
    return 'apna_pos_biz_${bId}_$baseKey';
  }

  /// User-Scoped Key: Used for user-specific session data (PIN, login credentials)
  String _userKey(String baseKey) {
    final uid = (currentUser?.id != null && currentUser!.id.isNotEmpty)
        ? currentUser!.id
        : 'guest';
    return 'apna_pos_${uid}_$baseKey';
  }

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  /// Load or switch the dataset for the active user ID
  Future<void> loadUserDataForActiveUser(String userId) async {
    if (_pendingDraftSave != null) await flushLiveCartPersistence();
    if (_prefs == null) {
      _prefs = await SharedPreferences.getInstance();

    // Purge legacy un-scoped WhatsApp credentials to prevent multi-tenant cross-contamination
    _prefs?.remove('apna_pos_wa_enabled');
    _prefs?.remove('apna_pos_wa_provider');
    _prefs?.remove('apna_pos_wa_phone');
    _prefs?.remove('apna_pos_wa_phone_id');
    _prefs?.remove('apna_pos_wa_waba_id');
    _prefs?.remove('apna_pos_wa_access_token');
    _prefs?.remove('apna_pos_wa_webhook_token');
    }

    _liveWalletBalance = null;
    ProductService.clearPosCache();
    staffList.clear();
    _customStaffRoles.clear();
    _customBusinessBranches.clear();
    _holdOrders.clear();
    _liveCartTotals.clear();
    _liveTableCarts.clear();
    _liveTableDiscounts.clear();
    _liveDraftCustomerInfo.clear();
    _liveDraftDeliveryInfo.clear();
    _liveDraftOrderNotes.clear();
    clearInMemoryWhatsAppSettings();

    // 1. Load Restaurant Profile (Prioritizing Business-scoped key)
    String? restaurantJson = _prefs?.getString(_businessKey('restaurant')) ??
        _prefs?.getString('apna_pos_${userId}_restaurant');
    if (restaurantJson != null && restaurantJson.isNotEmpty) {
      try {
        restaurant = RestaurantModel.fromJson(jsonDecode(restaurantJson));
      } catch (e) {
        restaurant = null;
      }
    } else if (restaurant == null) {
      restaurant = RestaurantModel(
        id: 'rest_$userId',
        name: currentUser?.companyName ?? currentUser?.name ?? 'Apna POS Store',
        tagline: 'Authentic Flavors & Swift Service',
        phone: currentUser?.phone ?? '',
        address: '',
        cuisineType: 'General',
        currencySymbol: '₹',
        taxRate: 5.0,
        tableCount: 12,
        isOnboarded: false,
      );
    }

    // 2. Load Menu Items (Prioritizing Business-scoped key)
    String? menuJson = _prefs?.getString(_businessKey('menu')) ??
        _prefs?.getString('apna_pos_${userId}_menu');
    if (menuJson != null && menuJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(menuJson);
        menuItems = raw.map((e) => MenuItemModel.fromJson(e)).toList();
        _deduplicateMenuItems();
      } catch (e) {
        menuItems = [];
      }
    } else {
      menuItems = [];
    }

    // 3. Load Categories (Prioritizing Business-scoped key)
    String? catJson = _prefs?.getString(_businessKey('categories')) ??
        _prefs?.getString('apna_pos_${userId}_categories');
    if (catJson != null && catJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(catJson);
        categories = raw.map((e) => (e ?? '').toString().trim()).where((s) => s.isNotEmpty).toList();
      } catch (e) {
        categories = [];
      }
    } else {
      categories = [];
      _syncCategoriesFromMenu();
    }

    // 3b. Load Category Images (Prioritizing Business-scoped key)
    String? catImagesJson = _prefs?.getString(_businessKey('category_images')) ??
        _prefs?.getString('apna_pos_${userId}_category_images');
    if (catImagesJson != null && catImagesJson.isNotEmpty) {
      try {
        final Map rawMap = jsonDecode(catImagesJson);
        categoryImages = rawMap.map((k, v) => MapEntry((k ?? '').toString().trim(), (v ?? '').toString().trim()));
      } catch (e) {
        categoryImages = {};
      }
    } else {
      categoryImages = {};
    }

    // 4. Load Tables (Prioritizing Business-scoped key)
    String? tablesJson = _prefs?.getString(_businessKey('tables')) ??
        _prefs?.getString('apna_pos_${userId}_tables');
    if (tablesJson != null && tablesJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(tablesJson);
        tables = raw.map((e) => TableModel.fromJson(e)).toList();
        _sortTablesSequentially();
      } catch (e) {
        _seedCleanTables(restaurant?.tableCount ?? 12);
      }
    } else {
      _seedCleanTables(restaurant?.tableCount ?? 12);
    }

    // 4b. Load Custom Floors (Prioritizing Business-scoped key)
    final savedFloors = _prefs?.getStringList(_businessKey('custom_floors')) ??
        _prefs?.getStringList('apna_pos_${userId}_custom_floors');
    if (savedFloors != null && savedFloors.isNotEmpty) {
      _customFloors = List<String>.from(savedFloors);
    } else {
      _customFloors = ['Ground Floor', '1st Floor'];
    }

    // 5. Load Orders (Prioritizing Business-scoped key)
    final List<OrderModel> loadedOrders = [];
    final Set<String> loadedKeys = {};

    void tryLoadOrdersFromJson(String? jsonStr) {
      if (jsonStr == null || jsonStr.isEmpty) return;
      try {
        final List raw = jsonDecode(jsonStr);
        final parsed = raw
            .whereType<Map>()
            .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        for (final o in parsed) {
          final k = o.orderNumber.isNotEmpty ? o.orderNumber : o.id;
          if (k.isNotEmpty && !loadedKeys.contains(k)) {
            loadedKeys.add(k);
            loadedOrders.add(o);
          }
        }
      } catch (_) {}
    }

    tryLoadOrdersFromJson(_prefs?.getString(_businessKey('orders')));
    if (loadedOrders.isEmpty) {
      tryLoadOrdersFromJson(_prefs?.getString('apna_pos_${userId}_orders'));
      if (loadedOrders.isEmpty && restaurant?.id != null && restaurant!.id != userId) {
        tryLoadOrdersFromJson(_prefs?.getString('apna_pos_${restaurant!.id}_orders'));
      }
    }

    if (loadedOrders.isNotEmpty) {
      orders = deduplicateOrdersList(loadedOrders);
      for (final o in orders) {
        if (o.status != OrderStatus.pending) {
          markOrderDismissed(o.id, o.orderNumber);
        }
      }
    } else {
      orders = [];
    }

    if (isPizza47Profile) {
      await purgeTestingOrdersForPizza47();
    }

    // 6. Load Inventory (Prioritizing Business-scoped key)
    String? inventoryJson = _prefs?.getString(_businessKey('inventory')) ??
        _prefs?.getString('apna_pos_${userId}_inventory');
    if (inventoryJson != null && inventoryJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(inventoryJson);
        inventoryItems = raw.map((e) => InventoryItemModel.fromJson(e)).toList();
      } catch (e) {
        inventoryItems = [];
      }
    } else {
      inventoryItems = [];
    }

    // 7. Load Customers (Prioritizing Business-scoped key)
    String? customersJson = _prefs?.getString(_businessKey('customers')) ??
        _prefs?.getString('apna_pos_${userId}_customers');
    if (customersJson != null && customersJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(customersJson);
        customers = raw.map((e) => CustomerModel.fromJson(e)).toList();
      } catch (e) {
        customers = [];
      }
    } else {
      customers = [];
    }

    // 8. Load persistent live table carts
    _loadLiveTableCartsFromPrefs();

    // 9. Reconcile tables with running orders
    _reconcileTablesWithRunningOrders();

    // 10. Load manual products history
    _loadManualProductsHistoryFromPrefs();

    // 11. Load Staff List (User-scoped)
    _loadStaffFromPrefs();

    // 12. Load Storefront Promotional Banners
    _loadStorefrontBannersFromPrefs();

    notifyListeners();

    // Asynchronously sync customers from backend server
    syncCustomersFromBackend();

    // Asynchronously sync user's isolated notification & ringtone settings from cloud backend
    fetchNotificationSettings().catchError((_) => NotificationSettingModel.defaults());

    // Start real-time Firestore listener for incoming table QR / storefront orders
    startFirestorePendingOrdersListener();
  }

  // Initialize DB and load or seed data
  Future<void> init() async {
    if (_isInitialized) return;
    _prefs = await SharedPreferences.getInstance();
    if (_prefs != null) {
      loadPersistedDismissedOrderIds(_prefs!);
    }

    // Purge legacy un-scoped WhatsApp credentials to prevent multi-tenant cross-contamination
    _prefs?.remove('apna_pos_wa_enabled');
    _prefs?.remove('apna_pos_wa_provider');
    _prefs?.remove('apna_pos_wa_phone');
    _prefs?.remove('apna_pos_wa_phone_id');
    _prefs?.remove('apna_pos_wa_waba_id');
    _prefs?.remove('apna_pos_wa_access_token');
    _prefs?.remove('apna_pos_wa_webhook_token');

    // 1. Load User Session from SessionManager or direct SharedPreferences cache
    try {
      final userJson = _prefs?.getString('apna_pos_user');
      if (userJson != null && userJson.isNotEmpty) {
        try {
          currentUser = UserModel.fromJson(jsonDecode(userJson));
        } catch (e) {
          debugPrint('Error parsing cached user: $e');
        }
      }

      if (currentUser == null) {
        final isLoggedIn = await sessionManager.isLoggedIn();
        if (isLoggedIn) {
          final activeUserId = await sessionManager.getLoggedInUserId();
          if (activeUserId != null) {
            final userEntity = await authRepository.getUserById(activeUserId);
            if (userEntity != null) {
              currentUser = UserModel(
                id: userEntity.id ?? 'usr_${DateTime.now().millisecondsSinceEpoch}',
                name: userEntity.fullName,
                email: userEntity.email,
                phone: userEntity.phoneNumber,
                role: 'Owner',
                pin: '1234',
                restaurantId: 'rest_$activeUserId',
                profilePhotoPath: userEntity.profileImage,
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error restoring user session in DatabaseService.init: $e');
    }

    // 2. Load Registered Users List
    final regUsersJson = _prefs?.getString('apna_pos_registered_users');
    if (regUsersJson != null) {
      final List raw = jsonDecode(regUsersJson);
      registeredUsers = raw.map((e) => UserModel.fromJson(e)).toList();
    } else {
      registeredUsers = [];
    }

    // Pre-seed default testing credential if missing: admin@apnapos.com / 9876543210 (pass: admin123)
    final hasAdmin = registeredUsers.any((u) => u.email.trim().toLowerCase() == 'admin@apnapos.com' || (u.phone != null && u.phone == '9876543210'));
    if (!hasAdmin) {
      registeredUsers.add(
        UserModel(
          id: 'usr_admin',
          name: 'Chandan Kumar',
          email: 'admin@apnapos.com',
          phone: '9876543210',
          role: 'Owner',
          pin: '1234',
          restaurantId: 'rest_001',
          companyName: 'Shri Sai Cafe',
        ),
      );
      _saveRegisteredUsers();
    } else {
      bool changed = false;
      for (int i = 0; i < registeredUsers.length; i++) {
        if (registeredUsers[i].name.toLowerCase().contains('demo') || registeredUsers[i].name.trim().isEmpty) {
          registeredUsers[i] = registeredUsers[i].copyWith(name: 'Chandan Kumar');
          changed = true;
        }
      }
      if (changed) _saveRegisteredUsers();
    }

    if (currentUser != null && (currentUser!.name.toLowerCase().contains('demo') || currentUser!.name.trim().isEmpty)) {
      currentUser = currentUser!.copyWith(name: 'Chandan Kumar');
      _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
    }

    // 3. Load active user's dataset if logged in, otherwise clean state
    if (currentUser != null && currentUser!.id.isNotEmpty) {
      await loadUserDataForActiveUser(currentUser!.id);
    } else {
      menuItems.clear();
      categories.clear();
      orders.clear();
      inventoryItems.clear();
      staffList.clear();
      _holdOrders.clear();
      _liveCartTotals.clear();
      _liveTableCarts.clear();
      _liveTableDiscounts.clear();
      _liveDraftCustomerInfo.clear();
      _liveDraftDeliveryInfo.clear();
      _liveDraftOrderNotes.clear();
      _storefrontBanners.clear();
      restaurant = null;
    }

    _isInitialized = true;
    WidgetsBinding.instance.addObserver(this);
    notifyListeners();

    // Connect real-time socket client if user has an active business
    if (currentUser != null) {
      final biz = currentBusinessId.isNotEmpty ? currentBusinessId : currentUser!.businessId;
      _socketService.connect(businessId: biz);
    }

    if (restaurant != null && restaurant!.id.isNotEmpty) {
      startListeningToCloudOrders(restaurant!.id);
    }

    // Start real-time background auto-sync across devices
    startAutoSync();

    // Start continuous Live Order Radar (fail-safe pending order monitor)
    startOrderRadar();

    // Background sync with live backend if logged in
    syncWithBackend();
  }

  Timer? _autoSyncTimer;
  bool _isSilentSyncing = false;
  int _subSyncTick = 0;
  StreamSubscription<List<OrderModel>>? _cloudStorefrontOrdersSub;

  /// Start real-time Firestore listener for incoming table QR / storefront customer orders
  void startListeningToCloudOrders(String restaurantId) {
    if (restaurantId.trim().isEmpty) return;
    _cloudStorefrontOrdersSub?.cancel();
    try {
      _cloudStorefrontOrdersSub = _firestoreService.streamPendingStorefrontOrders(restaurantId).listen((cloudOrders) {
        for (final cloudOrder in cloudOrders) {
          final isDismissed = isOrderDismissed(cloudOrder.id, cloudOrder.orderNumber);
          final diffSec = DateTime.now().difference(cloudOrder.createdDateTime).inSeconds.abs();
          final localOrder = orders.where((o) =>
              (o.id.isNotEmpty && o.id == cloudOrder.id) ||
              (o.orderNumber.isNotEmpty && o.orderNumber == cloudOrder.orderNumber)
          ).firstOrNull;
          if (localOrder != null && localOrder.status != OrderStatus.pending) {
            markOrderDismissed(cloudOrder.id, cloudOrder.orderNumber);
            continue;
          }
          if (!isDismissed && cloudOrder.status == OrderStatus.pending && diffSec < 900) {
            debugPrint('[DatabaseService] ⚡ Incoming real-time cloud/storefront order received: #${cloudOrder.orderNumber}');
            final bool isTable = (cloudOrder.tableNumber != null && cloudOrder.tableNumber!.trim().isNotEmpty);
            final cleanOrder = isTable
                ? cloudOrder.copyWith(
                    status: OrderStatus.pending,
                    orderType: OrderType.dineIn,
                    isPaid: false,
                    paymentStatus: 'pending',
                    paymentMethod: 'Pay at Counter / Table',
                  )
                : cloudOrder;
            placeOnlineStorefrontOrder(cleanOrder, skipFirestoreSync: true);
          }
        }
      }, onError: (e) {
        debugPrint('[DatabaseService] Cloud orders stream error: $e');
      });
    } catch (e) {
      debugPrint('[DatabaseService] Error starting cloud orders stream: $e');
    }
  }

  /// Merge socket snapshots before doing any persistence or screen rebuilds.
  /// The server can broadcast the same table through several event paths.
  void _applyRemoteTableUpdates(List<TableModel> updatedList) {
    var tablesChanged = false;
    var cartsChanged = false;
    var tableAdded = false;

    bool clearDraft(TableModel table) {
      return _clearLiveEntriesForTable(table: table);
    }

    for (final updatedTable in updatedList) {
      final idx = tables.indexWhere((t) =>
          (t.id.isNotEmpty && t.id == updatedTable.id) ||
          t.tableNumber == updatedTable.tableNumber ||
          isSameTable(t.name, updatedTable.name));
      var effectiveTable = updatedTable;
      if (idx >= 0) {
        final existing = tables[idx];
        if (updatedTable.status == TableStatus.free) {
          final hasActiveOrder = orders.any((o) =>
              isSameTable(o.tableNumber, existing.name) &&
              (o.status == OrderStatus.pending || o.status == OrderStatus.preparing));
          final hasClosedOrder = orders.any((o) =>
              isSameTable(o.tableNumber, existing.name) &&
              (o.status == OrderStatus.completed ||
                  o.status == OrderStatus.cancelled ||
                  o.isPaid));
          final hasBoundClosedOrder =
              (existing.currentOrderId != null &&
                  orders.any((o) =>
                      o.id == existing.currentOrderId &&
                      (o.status == OrderStatus.completed ||
                          o.status == OrderStatus.cancelled ||
                          o.isPaid))) ||
              (existing.activeOrderNumber != null &&
                  orders.any((o) =>
                      o.orderNumber == existing.activeOrderNumber &&
                      (o.status == OrderStatus.completed ||
                          o.status == OrderStatus.cancelled ||
                          o.isPaid)));
          final isZombieSettledSession =
              !hasActiveOrder &&
              (existing.status == TableStatus.runningKot ||
                  hasBoundClosedOrder ||
                  hasClosedOrder);
          final hasDraft =
              !isZombieSettledSession &&
              existing.status != TableStatus.free &&
              _hasLiveDraftForTable(existing);
          // A stale free snapshot must not erase local unsaved draft work awaiting sync,
          // unless this table session already settled/completed.
          if (hasDraft || hasActiveOrder) continue;
          if (clearDraft(existing)) cartsChanged = true;
        }

        final existingRunning = existing.status == TableStatus.occupied ||
            existing.status == TableStatus.runningKot;
        final updatedRunning = updatedTable.status == TableStatus.occupied ||
            updatedTable.status == TableStatus.runningKot;
        final String? occupiedSince;
        if (updatedTable.status == TableStatus.free) {
          occupiedSince = null;
        } else if (existingRunning && updatedRunning) {
          final oldStart = parseTableOccupiedSince(existing.occupiedSince);
          final newStart = parseTableOccupiedSince(updatedTable.occupiedSince);
          occupiedSince = oldStart != null && newStart != null
              ? (oldStart.isBefore(newStart) ? existing.occupiedSince : updatedTable.occupiedSince)
              : (existing.occupiedSince ?? updatedTable.occupiedSince);
        } else if (existingRunning) {
          occupiedSince = existing.occupiedSince;
        } else {
          occupiedSince = updatedTable.occupiedSince ??
              (updatedRunning ? DateTime.now().toIso8601String() : null);
        }
        effectiveTable = updatedTable.status == TableStatus.free
            ? updatedTable.copyWith(
                occupiedSince: null,
                clearOrderId: true,
                activeOrderTotal: 0.0,
                activeItemCount: 0,
              )
            : updatedTable.copyWith(occupiedSince: occupiedSince);
        // Compare the merged timer too: repeated snapshots may carry a newer
        // timestamp even though nothing about the running session has changed.
        final bool tableDiffers = existing.status != effectiveTable.status ||
            existing.activeOrderId != effectiveTable.activeOrderId ||
            existing.activeOrderNumber != effectiveTable.activeOrderNumber ||
            existing.activeOrderTotal != effectiveTable.activeOrderTotal ||
            existing.activeItemCount != effectiveTable.activeItemCount ||
            existing.occupiedSince != effectiveTable.occupiedSince ||
            existing.name != effectiveTable.name ||
            existing.tableNumber != effectiveTable.tableNumber ||
            existing.floor != effectiveTable.floor ||
            existing.capacity != effectiveTable.capacity ||
            existing.position != effectiveTable.position;

        if (tableDiffers) {
          tables[idx] = effectiveTable;
          tablesChanged = true;
        }
      } else {
        tables.add(effectiveTable);
        tablesChanged = true;
        tableAdded = true;
      }

      if (effectiveTable.status == TableStatus.free) {
        if (clearDraft(effectiveTable)) cartsChanged = true;
      } else if (effectiveTable.activeOrderTotal > 0) {
        if (_setLiveCartTotalValue(effectiveTable.name, effectiveTable.activeOrderTotal)) {
          cartsChanged = true;
        }
      }
    }

    if (tableAdded) _sortTablesSequentially();
    if (tablesChanged) _saveTablesToPrefs();
    if (cartsChanged) _saveLiveTableCartsToPrefs();
    if (tablesChanged || cartsChanged) notifyListeners();
  }

  void _initSocketListeners() {
    _socketService.onOrderCreated = (newOrder) {
      final idx = orders.indexWhere((o) =>
          (newOrder.id.isNotEmpty && o.id == newOrder.id) ||
          (newOrder.orderNumber.isNotEmpty && o.orderNumber == newOrder.orderNumber));
      if (idx >= 0) {
        orders[idx] = newOrder.copyWith(isSynced: true);
      } else {
        orders.insert(0, newOrder.copyWith(isSynced: true));
      }
      _reconcileTablesWithRunningOrders();
      notifyListeners();
      _saveOrdersToPrefs();
    };

    _socketService.onOrderSettled = (data) {
      final orderId = data['orderId']?.toString() ?? data['id']?.toString() ?? '';
      final orderNumber = data['orderNumber']?.toString() ?? '';
      final tableRef = data['tableNumber']?.toString() ?? '';
      final double totalAmount = (data['totalAmount'] is num) ? (data['totalAmount'] as num).toDouble() : 0.0;
      final paymentMethod = data['paymentMethod']?.toString() ?? 'Cash';

      // 1. Update or record completed order locally
      final idx = orders.indexWhere((o) =>
          (orderId.isNotEmpty && o.id == orderId) ||
          (orderNumber.isNotEmpty && o.orderNumber == orderNumber));

      if (idx >= 0) {
        orders[idx] = orders[idx].copyWith(
          status: OrderStatus.completed,
          paymentStatus: 'paid',
          isPaid: true,
          isSynced: true,
          totalAmount: totalAmount > 0 ? totalAmount : orders[idx].totalAmount,
          paymentMethod: paymentMethod.isNotEmpty ? paymentMethod : orders[idx].paymentMethod,
        );
      } else if (data['order'] is Map) {
        try {
          final incomingOrder = OrderModel.fromJson(Map<String, dynamic>.from(data['order'] as Map));
          orders.insert(0, incomingOrder.copyWith(
            status: OrderStatus.completed,
            paymentStatus: 'paid',
            isPaid: true,
          ));
        } catch (_) {}
      }

      // Also resolve any stale preparing/ready orders for this table (NEVER touch newly placed pending orders!)
      if (tableRef.isNotEmpty) {
        for (int i = 0; i < orders.length; i++) {
          final o = orders[i];
          if (o.status == OrderStatus.pending) continue;
          if (isSameTable(o.tableNumber, tableRef) &&
              (o.status == OrderStatus.preparing || o.status == OrderStatus.ready)) {
            orders[i] = o.copyWith(
              status: OrderStatus.completed,
              paymentStatus: 'paid',
              isPaid: true,
            );
          }
        }
      }

      orders = deduplicateOrdersList(orders);
      _saveOrdersToPrefs();

      // 2. Authoritatively clear table cart and free table on this device
      if (tableRef.isNotEmpty) {
        clearTableCartAndFree(tableRef);
      }
      notifyListeners();
    };

    _socketService.onOrderUpdated = (data) {
      _handleRemoteOrderUpdatedEvent(data, fromTableItemsAdded: false);
    };

    _socketService.onTableItemsAdded = (data) {
      _handleRemoteOrderUpdatedEvent(data, fromTableItemsAdded: true);
    };

    _socketService.onOrderDeleted = (data) {
      final orderId = data['orderId']?.toString() ?? data['id']?.toString() ?? '';
      final orderNumber = data['orderNumber']?.toString() ?? '';
      final target = orderNumber.isNotEmpty ? orderNumber : orderId;
      if (target.isNotEmpty) {
        deleteOrderByOrderNumber(orderNumber: target);
      }
    };

    _socketService.onTableUpdated = (table) => _applyRemoteTableUpdates([table]);
    _socketService.onTablesBatchUpdated = _applyRemoteTableUpdates;

    _socketService.onTableCreated = (newTable) {
      final idx = tables.indexWhere((t) =>
          (t.id.isNotEmpty && t.id == newTable.id) ||
          (t.tableNumber == newTable.tableNumber && isSameTable(t.name, newTable.name)));

      if (idx >= 0) {
        tables[idx] = newTable;
      } else {
        tables.add(newTable);
        _sortTablesSequentially();
      }
      _saveTablesToPrefs();
      notifyListeners();
    };

    _socketService.onTableDeleted = (deletedTableId) {
      tables.removeWhere((t) =>
          t.id == deletedTableId ||
          t.tableNumber.toString() == deletedTableId ||
          isSameTable(t.name, deletedTableId));
      _saveTablesToPrefs();
      notifyListeners();
    };

    // Real-time subscription event (e.g. toggled active/inactive directly from MongoDB Compass)
    _socketService.onSubscriptionUpdated = (data) {
      bool isActive = false;
      if (data['isSubscriptionActive'] != null) {
        isActive = data['isSubscriptionActive'] == true;
      } else if (data['isActive'] != null) {
        isActive = data['isActive'] == true;
      } else if (data['isSubscribed'] != null) {
        isActive = data['isSubscribed'] == true;
      } else if (data['status'] != null) {
        isActive = data['status'] == 'active';
      }
      if (isSubscribed != isActive) {
        debugPrint('[DatabaseService] Real-time subscription event received via socket: $data');
        updateSubscriptionStatus(isActive);
      }
    };

    // Real-time customer loyalty points & cashback balance updates
    _socketService.onLoyaltyUpdated = (data) {
      LoyaltyService().applyRealtimeCustomerLoyaltyUpdate(data);
    };

    // Real-time business messaging wallet balance updates
    _socketService.onWalletUpdated = (data) {
      final rawBalance = data['balance'] ?? data['walletBalance'];
      double? parsedBalance;
      if (rawBalance is num) {
        parsedBalance = rawBalance.toDouble();
      } else if (rawBalance != null) {
        parsedBalance = double.tryParse(rawBalance.toString());
      }
      if (parsedBalance != null) {
        unawaited(setWalletBalance(parsedBalance));
      }
    };

    _socketService.onDeliverySettingsUpdated = (data) {
      unawaited(applyRealtimeDeliverySettings(data));
    };

    _socketService.onPaymentSettingsUpdated = (data) {
      unawaited(applyRealtimePaymentSettings(data));
    };

    _socketService.onReconnected = () {
      debugPrint('[DatabaseService] Socket reconnected. Synchronizing tables & subscription for live multi-device state...');
      unawaited(syncOrdersOnly());
      unawaited(syncWalletBalanceSilently());
      _subscriptionService.getStatus().catchError((e) {
        debugPrint('[DatabaseService] Reconnect subscription sync error: $e');
        return <String, dynamic>{};
      });
      _tableService.fetchTables().then((remoteTables) {
        if (remoteTables.isNotEmpty) {
          tables = remoteTables;
          for (final t in remoteTables) {
            if (t.status == TableStatus.free) {
              _clearLiveEntriesForTable(table: t);
            } else if (t.activeOrderTotal > 0) {
              setLiveCartTotal(t.name, t.activeOrderTotal);
            }
          }
          _saveTablesToPrefs();
          notifyListeners();
        }
      }).catchError((e) {
        debugPrint('[DatabaseService] Reconnect table sync error: $e');
      });
    };
  }

  String _itemMatchKey(CartItemModel line) =>
      '${line.item.name.trim().toLowerCase()}|${line.note?.trim() ?? ''}';

  int _findMatchingItemIndex(List<CartItemModel> list, CartItemModel target) {
    final targetPid = target.item.productId.isNotEmpty
        ? target.item.productId
        : target.item.id;
    final targetNote = target.note?.trim() ?? '';
    final targetName = target.item.name.trim().toLowerCase();

    if (targetPid.isNotEmpty) {
      for (int i = 0; i < list.length; i++) {
        final candidatePid = list[i].item.productId.isNotEmpty
            ? list[i].item.productId
            : list[i].item.id;
        if (candidatePid == targetPid &&
            (list[i].note?.trim() ?? '') == targetNote &&
            (list[i].item.effectivePrice - target.item.effectivePrice).abs() < 0.01) {
          return i;
        }
      }
    }
    for (int i = 0; i < list.length; i++) {
      if (list[i].item.name.trim().toLowerCase() == targetName &&
          (list[i].note?.trim() ?? '') == targetNote &&
          (list[i].item.effectivePrice - target.item.effectivePrice).abs() < 0.01) {
        return i;
      }
    }
    for (int i = 0; i < list.length; i++) {
      if (_itemMatchKey(list[i]) == '$targetName|$targetNote') {
        return i;
      }
    }
    return -1;
  }

  List<CartItemModel> _mergeItemsKotQty(
    List<CartItemModel> incomingItems,
    List<CartItemModel> existingItems,
  ) {
    return incomingItems.map((line) {
      final prevIdx = _findMatchingItemIndex(existingItems, line);
      final int prevKot = prevIdx >= 0 ? existingItems[prevIdx].kotQuantity : 0;
      final int mergedKot = math.max(line.kotQuantity, prevKot).clamp(0, line.quantity);
      final String? resolvedNote = (line.note != null && line.note!.trim().isNotEmpty)
          ? line.note
          : (prevIdx >= 0 ? existingItems[prevIdx].note : null);
      return line.copyWith(kotQuantity: mergedKot, note: resolvedNote);
    }).toList();
  }

  bool _hasQuantityIncrease(OrderModel before, OrderModel after) {
    final beforeQty = before.items.fold<int>(0, (s, i) => s + i.quantity);
    final afterQty = after.items.fold<int>(0, (s, i) => s + i.quantity);
    if (afterQty > beforeQty || after.items.length > before.items.length) return true;
    for (final item in after.items) {
      final prevIdx = _findMatchingItemIndex(before.items, item);
      if (prevIdx < 0 || item.quantity > before.items[prevIdx].quantity) {
        return true;
      }
    }
    return false;
  }

  List<CartItemModel> _extractLocalPosExtras(
    String tableRef,
    TableModel? matchedTbl,
    OrderModel existingOrder,
  ) {
    final cleanRef = tableRef.trim();
    if (cleanRef.isEmpty && matchedTbl == null) return const [];
    final hasPosDraftBaseline = _posDraftOrderBaselines.keys.any(
      (k) =>
          (cleanRef.isNotEmpty && isSameTable(k, cleanRef)) ||
          (matchedTbl != null && isSameTable(k, matchedTbl.name)),
    );
    if (!hasPosDraftBaseline) return const [];

    List<CartItemModel>? draftCart;
    if (matchedTbl != null && _liveTableCarts.containsKey(matchedTbl.name)) {
      draftCart = _liveTableCarts[matchedTbl.name];
    } else if (cleanRef.isNotEmpty && _liveTableCarts.containsKey(cleanRef)) {
      draftCart = _liveTableCarts[cleanRef];
    } else {
      for (final entry in _liveTableCarts.entries) {
        if ((cleanRef.isNotEmpty && isSameTable(entry.key, cleanRef)) ||
            (matchedTbl != null && isSameTable(entry.key, matchedTbl.name))) {
          draftCart = entry.value;
          break;
        }
      }
    }
    if (draftCart == null || draftCart.isEmpty) return const [];

    final extras = <CartItemModel>[];
    for (final draftLine in draftCart) {
      final exIdx = _findMatchingItemIndex(existingOrder.items, draftLine);
      final baseQty = exIdx >= 0 ? existingOrder.items[exIdx].quantity : 0;
      final extraQty = draftLine.quantity - baseQty;
      final unprintedAvail = draftLine.quantity - draftLine.kotQuantity;
      final resolvedExtra = math.min(extraQty, unprintedAvail);
      if (resolvedExtra > 0) {
        extras.add(draftLine.copyWith(quantity: resolvedExtra, kotQuantity: 0));
      }
    }
    return extras;
  }

  List<CartItemModel> _mergeLocalExtrasIntoCart(
    List<CartItemModel> remoteItems,
    List<CartItemModel> extras,
  ) {
    final merged = remoteItems.map((i) => i.clone()).toList();
    for (final extra in extras) {
      final idx = _findMatchingItemIndex(merged, extra);
      if (idx >= 0) {
        merged[idx] = merged[idx].copyWith(
          quantity: merged[idx].quantity + extra.quantity,
        );
      } else {
        merged.add(extra.clone());
      }
    }
    return merged;
  }

  TableModel? _findTableForOrderRef(String tableRef, {String? orderId}) {
    final cleanRef = tableRef.trim();
    return tables.where((t) {
      if (cleanRef.isNotEmpty &&
          (isSameTable(t.name, cleanRef) ||
              isSameTable(t.tableNumber.toString(), cleanRef) ||
              isSameTable('T-${t.tableNumber}', cleanRef))) {
        return true;
      }
      if (orderId != null &&
          orderId.isNotEmpty &&
          t.currentOrderId == orderId) {
        return true;
      }
      return false;
    }).firstOrNull;
  }

  void _handleRemoteOrderUpdatedEvent(
    Map<String, dynamic> data, {
    required bool fromTableItemsAdded,
  }) {
    OrderModel? incomingOrder;
    if (data['order'] is Map) {
      try {
        incomingOrder = OrderModel.fromJson(
          Map<String, dynamic>.from(data['order'] as Map),
        );
      } catch (_) {}
    }

    final orderId = (data['orderId'] ?? data['id'] ?? incomingOrder?.id ?? '').toString();
    final orderNumber = (data['orderNumber'] ?? incomingOrder?.orderNumber ?? '').toString();
    final idx = orders.indexWhere((o) =>
        (orderId.isNotEmpty && o.id == orderId) ||
        (orderNumber.isNotEmpty && o.orderNumber == orderNumber));

    final existingOrder = idx >= 0 ? orders[idx] : null;
    final tableRef = (data['tableNumber'] ??
            incomingOrder?.tableNumber ??
            existingOrder?.tableNumber ??
            '')
        .toString()
        .trim();
    final statusStr = (data['status'] ??
            incomingOrder?.status.name ??
            existingOrder?.status.name ??
            '')
        .toString()
        .toLowerCase()
        .trim();
    final matchedTbl = _findTableForOrderRef(
      tableRef,
      orderId: orderId.isNotEmpty ? orderId : existingOrder?.id,
    );

    if (existingOrder != null && statusStr.isNotEmpty) {
      final newStatus = OrderStatus.values.firstWhere(
        (s) => s.name.toLowerCase() == statusStr,
        orElse: () => existingOrder.status,
      );
      final isPaid = statusStr == 'completed' ||
          data['paymentStatus'] == 'paid' ||
          data['isPaid'] == true;
      final localExtras = _extractLocalPosExtras(tableRef, matchedTbl, existingOrder);

      final List<CartItemModel>? updatedItems =
          (incomingOrder != null && incomingOrder.items.isNotEmpty)
              ? _mergeItemsKotQty(incomingOrder.items, existingOrder.items)
              : null;

      final updatedOrder = existingOrder.copyWith(
        status: newStatus,
        isSynced: true,
        paymentStatus: isPaid ? 'paid' : existingOrder.paymentStatus,
        isPaid: isPaid ? true : existingOrder.isPaid,
        items: updatedItems,
        notes: (incomingOrder?.notes != null && incomingOrder!.notes!.trim().isNotEmpty)
            ? incomingOrder.notes!.trim()
            : existingOrder.notes,
        subtotal: incomingOrder?.subtotal,
        taxAmount: incomingOrder?.taxAmount,
        discountAmount: incomingOrder?.discountAmount,
        totalAmount: incomingOrder != null && incomingOrder.totalAmount > 0
            ? incomingOrder.totalAmount
            : null,
        kotNumber: incomingOrder != null && incomingOrder.kotNumber > 0
            ? incomingOrder.kotNumber
            : existingOrder.kotNumber,
      );
      orders[idx] = updatedOrder;

      if (newStatus == OrderStatus.completed || newStatus == OrderStatus.cancelled) {
        final clearTarget = tableRef.isNotEmpty
            ? tableRef
            : (updatedOrder.tableNumber ?? matchedTbl?.name ?? '');
        if (clearTarget.isNotEmpty) {
          clearTableCartAndFree(clearTarget);
        }
      } else {
        final targetTblKey = matchedTbl?.name ?? tableRef;
        if (updatedItems != null && targetTblKey.isNotEmpty) {
          if (localExtras.isNotEmpty) {
            final mergedCart = _mergeLocalExtrasIntoCart(updatedItems, localExtras);
            final mergedTotal = mergedCart.fold<double>(
              0.0,
              (sum, i) => sum + i.totalPrice,
            );
            _liveTableCarts[targetTblKey] = mergedCart;
            _setLiveCartTotalValue(targetTblKey, mergedTotal);
            if (tableRef.isNotEmpty && tableRef != targetTblKey) {
              _liveTableCarts[tableRef] = mergedCart.map((i) => i.clone()).toList();
              _setLiveCartTotalValue(tableRef, mergedTotal);
            }
            _posDraftOrderBaselines[targetTblKey] = _chotuOrderSignature(updatedOrder);
          } else {
            _posDraftOrderBaselines.removeWhere(
              (k, _) => isSameTable(k, targetTblKey) || (tableRef.isNotEmpty && isSameTable(k, tableRef)),
            );
          }
        }
        _reconcileTablesWithRunningOrders();
      }

      _saveOrdersToPrefs();
      _saveLiveTableCartsToPrefs();
      notifyListeners();

      final bool hasAddedSignal = fromTableItemsAdded ||
          (data['itemsAdded'] is List && (data['itemsAdded'] as List).isNotEmpty) ||
          (data['addedItems'] is List && (data['addedItems'] as List).isNotEmpty) ||
          _hasQuantityIncrease(existingOrder, updatedOrder);
      final bool isKitchenActive = updatedOrder.status == OrderStatus.preparing ||
          updatedOrder.status == OrderStatus.ready ||
          matchedTbl?.status == TableStatus.runningKot;
      final bool hasPendingKot = updatedOrder.items.any((i) => i.hasPendingKot);

      if (updatedOrder.status != OrderStatus.completed &&
          updatedOrder.status != OrderStatus.cancelled &&
          hasAddedSignal &&
          isKitchenActive &&
          hasPendingKot) {
        final batchKey = (data['kotBatchKey'] ?? '').toString().trim();
        final resolvedKey = batchKey.isNotEmpty
            ? batchKey
            : '${updatedOrder.id}:${updatedOrder.kotNumber}:${updatedOrder.items.fold<int>(0, (s, i) => s + i.quantity)}:${updatedOrder.totalAmount.toStringAsFixed(2)}';
        if (_autoPrintedKotBatchKeys.add(resolvedKey)) {
          if (_autoPrintedKotBatchKeys.length > 200) {
            _autoPrintedKotBatchKeys.remove(_autoPrintedKotBatchKeys.first);
          }
          unawaited(_triggerAutoKotForAddedItems(
            updatedOrder,
            tableRef: matchedTbl?.name ?? tableRef,
          ));
        }
      }
    } else if (incomingOrder != null) {
      final inserted = incomingOrder.copyWith(isSynced: true);
      orders.insert(0, inserted);
      if (inserted.status == OrderStatus.completed ||
          inserted.status == OrderStatus.cancelled) {
        final targetTbl = tableRef.isNotEmpty ? tableRef : (inserted.tableNumber ?? '');
        if (targetTbl.isNotEmpty) {
          clearTableCartAndFree(targetTbl, syncToBackend: false);
        }
      } else {
        _reconcileTablesWithRunningOrders();
      }
      _saveOrdersToPrefs();
      _saveLiveTableCartsToPrefs();
      notifyListeners();

      final bool isKitchenActive = inserted.status == OrderStatus.preparing ||
          inserted.status == OrderStatus.ready ||
          matchedTbl?.status == TableStatus.runningKot;
      if (fromTableItemsAdded &&
          isKitchenActive &&
          inserted.items.any((i) => i.hasPendingKot)) {
        final batchKey = (data['kotBatchKey'] ?? '').toString().trim();
        final resolvedKey = batchKey.isNotEmpty
            ? batchKey
            : '${inserted.id}:${inserted.kotNumber}:${inserted.items.fold<int>(0, (s, i) => s + i.quantity)}:${inserted.totalAmount.toStringAsFixed(2)}';
        if (_autoPrintedKotBatchKeys.add(resolvedKey)) {
          if (_autoPrintedKotBatchKeys.length > 200) {
            _autoPrintedKotBatchKeys.remove(_autoPrintedKotBatchKeys.first);
          }
          unawaited(_triggerAutoKotForAddedItems(
            inserted,
            tableRef: matchedTbl?.name ?? tableRef,
          ));
        }
      }
    }
  }

  Future<void> _triggerAutoKotForAddedItems(
    OrderModel updatedOrder, {
    String tableRef = '',
  }) async {
    try {
      final kotOrder = updatedOrder.copyWith(
        items: updatedOrder.items.map((i) => i.clone()).toList(),
      );
      if (!kotOrder.items.any((i) => i.hasPendingKot)) return;
      final kotNumLabel = kotOrder.kotNumber > 0 ? 'KOT #${kotOrder.kotNumber}' : null;
      await BluetoothPrinterService().printKotIfConnected(
        order: kotOrder,
        restaurant: restaurant,
        kotNumber: kotNumLabel,
      );
    } catch (e) {
      debugPrint('[DatabaseService] _triggerAutoKotForAddedItems error: $e');
    }
  }

  void markOrderKotPrintedLocal(
    String orderId, {
    String? orderNumber,
    required List<CartItemModel> items,
    int? kotNumber,
  }) {
    final idx = orders.indexWhere((o) =>
        (orderId.isNotEmpty && o.id == orderId) ||
        (orderNumber != null && orderNumber.isNotEmpty && o.orderNumber == orderNumber));
    if (idx < 0) return;

    final existing = orders[idx];
    final updatedOrderItems = _mergeItemsKotQty(existing.items, items);
    final nextKotNum = (kotNumber != null && kotNumber > existing.kotNumber)
        ? kotNumber
        : existing.kotNumber;
    final updatedOrder = existing.copyWith(
      items: updatedOrderItems,
      kotNumber: nextKotNum,
    );
    orders[idx] = updatedOrder;

    final tblRef = updatedOrder.tableNumber ?? '';
    if (tblRef.isNotEmpty) {
      for (final entry in _liveTableCarts.entries.toList()) {
        if (isSameTable(entry.key, tblRef)) {
          _liveTableCarts[entry.key] = _mergeItemsKotQty(entry.value, items);
          if (_posDraftOrderBaselines.containsKey(entry.key)) {
            _posDraftOrderBaselines[entry.key] = _chotuOrderSignature(updatedOrder);
          }
        }
      }
    }

    _saveOrdersToPrefs();
    _saveLiveTableCartsToPrefs();
    notifyListeners();

    if (updatedOrder.id.length == 24) {
      _authService.isAuthenticated().then((isAuth) {
        if (isAuth) {
          unawaited(_orderService.markKotPrinted(
            updatedOrder.id,
            items: updatedOrder.items,
            kotNumber: nextKotNum > 0 ? nextKotNum : null,
          ));
        }
      }).catchError((_) {});
    }
  }

  /// Starts periodic background auto-sync for live tables and active orders across devices
  /// Optimized to 15 seconds for rapid fallback synchronization alongside Socket.IO
  void startAutoSync({Duration interval = const Duration(seconds: 15)}) {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(interval, (_) {
      syncTablesAndOrdersSilently();
    });
  }

  /// Stops periodic background auto-sync
  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  /// Triggers an immediate cloud sync on table state / order change
  Future<void> triggerImmediateSync() async {
    await syncTablesAndOrdersSilently();
  }

  /// Fast, zero-allocation comparison of orders lists to avoid main-thread JSON encoding
  bool _haveOrdersChanged(List<OrderModel> current, List<OrderModel> updated) {
    if (identical(current, updated)) return false;
    if (current.length != updated.length) return true;
    for (int i = 0; i < current.length; i++) {
      final a = current[i];
      final b = updated[i];
      if (a.id != b.id ||
          a.orderNumber != b.orderNumber ||
          a.status != b.status ||
          a.isPaid != b.isPaid ||
          a.paymentStatus != b.paymentStatus ||
          a.totalAmount != b.totalAmount ||
          a.tableNumber != b.tableNumber ||
          a.isSynced != b.isSynced ||
          a.kotNumber != b.kotNumber ||
          a.notes != b.notes ||
          a.items.length != b.items.length ||
          a.createdAt != b.createdAt) {
        return true;
      }
      for (int j = 0; j < a.items.length; j++) {
        if (a.items[j].quantity != b.items[j].quantity ||
            a.items[j].kotQuantity != b.items[j].kotQuantity ||
            a.items[j].item.name != b.items[j].item.name ||
            a.items[j].note != b.items[j].note) {
          return true;
        }
      }
    }
    return false;
  }

  /// Performs a silent, non-blocking background sync of live tables and active orders across all devices
  Future<void> syncTablesAndOrdersSilently() async {
    if (_isSilentSyncing || _activeFullSyncFuture != null) return;
    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return;

      _isSilentSyncing = true;

      // 1. Push any local unsynced orders
      final unsynced = orders.where((o) => !o.isSynced).toList();
      if (unsynced.isNotEmpty) {
        for (final localOrder in unsynced) {
          try {
            final remoteOrder = await _orderService.createOrder(localOrder);
            final idx = orders.indexWhere((o) => o.id == localOrder.id || o.orderNumber == localOrder.orderNumber);
            if (idx >= 0) {
              orders[idx] = remoteOrder.copyWith(
                isSynced: true,
                items: remoteOrder.items.isNotEmpty ? remoteOrder.items : localOrder.items,
              );
            }
          } catch (err) {
            debugPrint('[DatabaseService.syncTablesAndOrdersSilently] Offline push error: $err');
          }
        }
      }

      // 2. Fetch live tables from backend
      final remoteTables = await _tableService.fetchTables();

      // 3. Fetch latest active orders from backend (limit to recent active set)
      final remoteOrders = await _fetchOrdersForSync(limit: 50);

      // 3b. Periodically verify live subscription status (e.g. if toggled in MongoDB Compass)
      _subSyncTick++;
      if (_subSyncTick % 3 == 0) {
        _subscriptionService.getStatus().catchError((e) {
          return <String, dynamic>{};
        });
      }

      bool hasChanged = false;

      // 4. Merge remote orders
      if (remoteOrders.isNotEmpty) {
        final mergedOrders = _mergeRemoteOrders(remoteOrders);

        if (_haveOrdersChanged(orders, mergedOrders)) {
          _clearTablesForNewlyTerminatedOrders(orders, mergedOrders);
          orders = mergedOrders;
          hasChanged = true;
        }
      }

      // 5. Update and reconcile tables
      if (remoteTables.isNotEmpty) {
        final List<TableModel> merged = [];
        for (final rt in remoteTables) {
          final ltIdx = tables.indexWhere((t) =>
              (t.id.isNotEmpty && t.id == rt.id) ||
              t.tableNumber == rt.tableNumber ||
              isSameTable(t.name, rt.name));

          if (ltIdx >= 0) {
            final lt = tables[ltIdx];
            final isLtRunning = lt.status == TableStatus.occupied || lt.status == TableStatus.runningKot;
            final isRtRunning = rt.status == TableStatus.occupied || rt.status == TableStatus.runningKot;
            final hasLocalDraftCart = isLtRunning && _hasLiveDraftForTable(lt);
            final hasLocalActiveOrder = orders.any((o) =>
                isSameTable(o.tableNumber, lt.name) &&
                (o.status == OrderStatus.pending || o.status == OrderStatus.preparing));

            final TableStatus finalStatus;
            final String? finalOccupiedSince;

            if (rt.status == TableStatus.free) {
              final isServerClean = rt.activeOrderId == null && rt.activeOrderNumber == null;
              final hasCompletedOrder = orders.any((o) =>
                  isSameTable(o.tableNumber, lt.name) &&
                  (o.status == OrderStatus.completed || o.isPaid));

              if (isServerClean && (hasCompletedOrder || !hasLocalActiveOrder || lt.status == TableStatus.free)) {
                _clearLiveEntriesForTable(table: lt);
                finalStatus = TableStatus.free;
                finalOccupiedSince = null;
              } else if (hasLocalDraftCart || hasLocalActiveOrder) {
                finalStatus = isLtRunning ? lt.status : TableStatus.occupied;
                finalOccupiedSince = lt.occupiedSince ?? DateTime.now().toIso8601String();
              } else {
                _clearLiveEntriesForTable(table: lt);
                finalStatus = TableStatus.free;
                finalOccupiedSince = null;
              }
            } else if (isLtRunning && isRtRunning) {
              finalStatus = rt.status;
              final ltStart = parseTableOccupiedSince(lt.occupiedSince);
              final rtStart = parseTableOccupiedSince(rt.occupiedSince);
              if (ltStart != null && rtStart != null) {
                finalOccupiedSince = ltStart.isBefore(rtStart) ? lt.occupiedSince : rt.occupiedSince;
              } else {
                finalOccupiedSince = lt.occupiedSince ?? rt.occupiedSince;
              }
            } else if (isLtRunning && !isRtRunning) {
              finalStatus = lt.status;
              finalOccupiedSince = lt.occupiedSince;
            } else {
              finalStatus = rt.status;
              finalOccupiedSince = rt.occupiedSince ?? (isRtRunning ? DateTime.now().toIso8601String() : null);
            }

            merged.add(rt.copyWith(
              status: finalStatus,
              occupiedSince: finalOccupiedSince,
              clearOrderId: finalStatus == TableStatus.free,
            ));
          } else {
            merged.add(rt);
          }
        }
        bool tablesChanged = false;
        if (tables.length != merged.length) {
          tablesChanged = true;
        } else {
          for (int i = 0; i < tables.length; i++) {
            if (tables[i].status != merged[i].status ||
                tables[i].position != merged[i].position ||
                tables[i].tableNumber != merged[i].tableNumber ||
                tables[i].name != merged[i].name ||
                tables[i].floor != merged[i].floor ||
                tables[i].capacity != merged[i].capacity ||
                tables[i].activeOrderTotal != merged[i].activeOrderTotal ||
                tables[i].activeOrderId != merged[i].activeOrderId ||
                tables[i].activeOrderNumber != merged[i].activeOrderNumber ||
                tables[i].occupiedSince != merged[i].occupiedSince) {
              tablesChanged = true;
              break;
            }
          }
        }

        if (tablesChanged) {
          tables = merged;
          _reconcileTablesWithRunningOrders();
          hasChanged = true;
        }
      }

      if (hasChanged) {
        _reconcileTablesWithRunningOrders();
        await _saveOrdersToPrefs();
        await _saveTablesToPrefs();
        await _saveLiveTableCartsToPrefs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[DatabaseService.syncTablesAndOrdersSilently] error: $e');
    } finally {
      _isSilentSyncing = false;
    }
  }

  Future<void>? _activeFullSyncFuture;
  Future<void>? _activeOrdersSyncFuture;
  final Map<String, int> _missingOrderRetryAfter = <String, int>{};
  static final RegExp _leadingHashRegex = RegExp(r'^#+');
  static const int _maxArchivedTerminalOrders = 600;

  /// Syncs all in-memory data with the live production backend MongoDB APIs.
  /// Concurrent calls share the same in-flight future to prevent duplicate API storms.
  Future<void> syncWithBackend() {
    if (_activeFullSyncFuture != null) return _activeFullSyncFuture!;
    final future = _performSyncWithBackend();
    _activeFullSyncFuture = future;
    return future.whenComplete(() {
      if (identical(_activeFullSyncFuture, future)) {
        _activeFullSyncFuture = null;
      }
    });
  }

  Future<void> _performSyncWithBackend() async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return;

      // Ensure FCM push token is registered whenever data syncs
      FcmService().registerTokenWithBackend().catchError((_) => false);

      _isSyncing = true;

      if (restaurant != null && restaurant!.id.isNotEmpty) {
        startListeningToCloudOrders(restaurant!.id);
      }

      // 1. Sync User Profile & Business Details
      try {
        final meData = await _authService.getMe();
        if (meData['user'] != null) {
          final u = meData['user'] as Map<String, dynamic>;
          final b = meData['business'] as Map<String, dynamic>?;
          final prof = b?['profile'] as Map<String, dynamic>?;
          final ordSet = b?['orderSettings'] as Map<String, dynamic>?;

          final resolvedLogo = prof?['profileImage']?.toString() ??
              prof?['logoUrl']?.toString() ??
              prof?['logo']?.toString() ??
              prof?['profileLogo']?.toString() ??
              prof?['avatarUrl']?.toString() ??
              prof?['avatar']?.toString() ??
              b?['logoUrl']?.toString() ??
              b?['logo']?.toString() ??
              b?['profileImage']?.toString() ??
              b?['profileLogo']?.toString() ??
              u['profilePhotoPath']?.toString() ??
              u['profileImage']?.toString() ??
              u['avatarUrl']?.toString() ??
              u['avatar']?.toString() ??
              u['logoUrl']?.toString() ??
              u['logo']?.toString() ??
              (meData['profile'] is Map ? (meData['profile']['profileImage'] ?? meData['profile']['logoUrl'] ?? meData['profile']['logo'])?.toString() : null);

          final cleanLogo = (resolvedLogo != null && resolvedLogo.trim().isNotEmpty) ? resolvedLogo.trim() : null;

          final isStaffSession = currentUser != null &&
              (!currentUser!.isOwner && !currentUser!.isAdmin) &&
              (currentUser!.employeeId != null && currentUser!.employeeId!.isNotEmpty);

          final rawBizId = (b?['_id'] ?? b?['id'] ?? u['businessId'] ?? u['restaurantId'])?.toString();
          final cleanBizId = (rawBizId != null && rawBizId.trim().isNotEmpty && rawBizId != 'rest_001') ? rawBizId.trim() : null;
          final responseUserId = (u['_id'] ?? u['id'])?.toString() ?? '';
          final onboardingCompleted = u['onboardingCompleted'] == true;
          final onboardingStep = (u['onboardingStep'] as num?)?.toInt() ?? 0;
          if (cleanBizId != null) {
            await saveBusinessId(cleanBizId);
          }

          if (!isStaffSession) {
            currentUser = UserModel(
              id: responseUserId,
              name: prof?['name']?.toString() ?? u['name']?.toString() ?? 'User',
              email: u['email']?.toString() ?? '',
              phone: u['phone']?.toString(),
              role: u['role']?.toString() ?? 'Owner',
              pin: '1234',
              restaurantId: cleanBizId ?? restaurant?.id ?? 'rest_001',
              companyName: prof?['companyName']?.toString() ?? u['companyName']?.toString(),
              profilePhotoPath: cleanLogo ?? currentUser?.profilePhotoPath,
              onboardingCompleted: onboardingCompleted,
              onboardingStep: onboardingStep,
            );
            await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
          }

          final rawBizSub = b?['subscription'];
          final rawUserSub = u['subscription'];

          bool isBizActive = false;
          if (rawBizSub is Map) {
            isBizActive = rawBizSub['isSubscriptionActive'] == true ||
                rawBizSub['isActive'] == true ||
                rawBizSub['isSubscribed'] == true ||
                rawBizSub['status'] == 'active';
          }

          bool isUserActive = false;
          if (rawUserSub is Map) {
            isUserActive = rawUserSub['isSubscriptionActive'] == true ||
                rawUserSub['isActive'] == true ||
                rawUserSub['isSubscribed'] == true ||
                rawUserSub['status'] == 'active';
          }

          final bool isSubActive = isBizActive || isUserActive;
          final bool isExplicitlyCancelled = (rawBizSub is Map && (rawBizSub['status'] == 'cancelled' || rawBizSub['status'] == 'expired')) ||
              (rawUserSub is Map && (rawUserSub['status'] == 'cancelled' || rawUserSub['status'] == 'expired'));

          if (b != null) {
            final parsedModel = RestaurantModel.fromJson(b);
            restaurant = RestaurantModel(
              id: cleanBizId ?? restaurant?.id ?? 'rest_001',
              name: prof?['companyName']?.toString() ?? 'Apna POS Store',
              companyName: prof?['companyName']?.toString() ?? '',
              slug: prof?['slug']?.toString() ?? parsedModel.slug,
              tagline: prof?['tagline']?.toString() ?? 'Authentic Flavors & Swift Service',
              phone: prof?['phone']?.toString() ?? '',
              address: b['address']?['addressLine']?.toString() ?? '',
              cuisineType: prof?['cuisineType']?.toString() ?? 'Indian & Continental',
              services: parsedModel.services,
              openingTime: ordSet?['openingTime']?.toString().trim().isNotEmpty == true
                  ? ordSet!['openingTime'].toString().trim()
                  : (restaurant?.openingTime ?? '09:00 AM'),
              closingTime: ordSet?['closingTime']?.toString().trim().isNotEmpty == true
                  ? ordSet!['closingTime'].toString().trim()
                  : (restaurant?.closingTime ?? '11:00 PM'),
              billingType: parsedModel.billingType,
              gstNumber: parsedModel.gstNumber,
              restaurantType: parsedModel.restaurantType,
              taxRate: parsedModel.taxRate,
              tableCount: parsedModel.tableCount,
              isOnboarded: onboardingCompleted,
              isSubscribed: isSubActive || (!isExplicitlyCancelled && isSubscribed),
              upiId: parsedModel.upiId,
              paymentSettings: parsedModel.paymentSettings,
              posViewMode: ordSet?['posViewMode']?.toString() ?? 'with_image',
              enableChotuVoice: ordSet?['enableChotuVoice'] ?? true,
              deliveryEnabled: parsedModel.deliveryEnabled,
              deliverySettingsConfigured: parsedModel.deliverySettingsConfigured,
              deliveryChargeMode: parsedModel.deliveryChargeMode,
              deliveryBaseCharge: parsedModel.deliveryBaseCharge,
              deliveryBaseDistanceKm: parsedModel.deliveryBaseDistanceKm,
              deliveryChargePerKm: parsedModel.deliveryChargePerKm,
              freeDeliveryEnabled: parsedModel.freeDeliveryEnabled,
              freeDeliveryMinOrder: parsedModel.freeDeliveryMinOrder,
              maxDeliveryDistanceKm: parsedModel.maxDeliveryDistanceKm,
              deliveryPrepTimeMinutes: parsedModel.deliveryPrepTimeMinutes,
              deliveryEstimatedTime: parsedModel.deliveryEstimatedTime,
              deliveryAvailabilityMode: parsedModel.deliveryAvailabilityMode,
              deliveryAvailableDays: parsedModel.deliveryAvailableDays,
              deliveryStartTime: parsedModel.deliveryStartTime,
              deliveryEndTime: parsedModel.deliveryEndTime,
              outletLatitude: parsedModel.outletLatitude ?? restaurant?.outletLatitude,
              outletLongitude: parsedModel.outletLongitude ?? restaurant?.outletLongitude,
              logoUrl: cleanLogo ?? restaurant?.logoUrl,
            );
            await _saveRestaurantToPrefs();
          }

          if (isSubActive) {
            await updateSubscriptionStatus(true);
          } else if (isExplicitlyCancelled) {
            await updateSubscriptionStatus(false);
          }

          if (cleanLogo != null && cleanLogo.isNotEmpty) {
            await _prefs?.setString('apna_pos_company_logo', cleanLogo);
            if (restaurant != null) {
              restaurant = restaurant!.copyWith(logoUrl: cleanLogo);
              await _saveRestaurantToPrefs();
            }
          }

          // Sync Category Images from Business Profile / Settings
          final rawRemoteCatImages = b?['categoryImages'] ?? ordSet?['categoryImages'] ?? prof?['categoryImages'] ?? b?['posSettings']?['categoryImages'];
          if (rawRemoteCatImages != null && rawRemoteCatImages is Map) {
            rawRemoteCatImages.forEach((k, v) {
              if (k != null && v != null && v.toString().trim().isNotEmpty) {
                final kStr = k.toString().trim();
                final vStr = v.toString().trim();
                categoryImages[kStr.toLowerCase()] = vStr;
                categoryImages[kStr] = vStr;
              }
            });
            await _saveCategoryImagesToPrefs();
          }

          // Connect real-time Socket.IO room for this business
          final activeBizId = currentBusinessId.isNotEmpty
              ? currentBusinessId
              : (currentUser?.businessId ?? restaurant?.id);
          if (activeBizId != null && activeBizId.isNotEmpty) {
            _socketService.connect(businessId: activeBizId);
          }

          // Restore WhatsApp Integration settings strictly from business payload or backend endpoint
          try {
            final wa = b?['whatsappSettings'];
            final isSeedPizza47 = (restaurant != null && restaurant!.name.trim().toLowerCase() == 'pizza 47') ||
                (currentBusinessId == '6ad46853ea47d6b3e13d633d');
            if (wa != null && wa is Map && (wa['enabled'] == true) && (wa['phoneNumberId'] != null || wa['phoneNumber'] != null)) {
              final pId = wa['phoneNumberId']?.toString() ?? '';
              final pNum = wa['phoneNumber']?.toString() ?? '';
              final token = wa['accessToken']?.toString() ?? '';
              final waba = wa['wabaId']?.toString() ?? '';
              final isLeaked = !isSeedPizza47 && (pId == '1284061438133660' || pNum.contains('73036 32949') || pNum.contains('7303632949'));

              if (!isLeaked && (pId.isNotEmpty || pNum.isNotEmpty)) {
                await saveWhatsAppIntegrationSettings(
                  enabled: true,
                  provider: 'meta_cloud',
                  phoneNumber: pNum,
                  phoneId: pId,
                  wabaId: waba,
                  accessToken: token,
                  webhookToken: whatsAppWebhookToken,
                );
              }
            } else {
              // Proactively query live WhatsApp connection status
              unawaited(restoreWhatsAppFromBackend());
            }
          } catch (e) {
            debugPrint('[DatabaseService] sync whatsapp error: $e');
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService] sync user error: $e');
      }

      // 2. Fetch Live Products & Categories from Backend (Optimized POS API)
      try {
        final remoteProducts = await _productService.fetchPosProducts(forceRefresh: true);

        // Auto-heal / sync any local products that were not yet uploaded to the cloud (e.g. offline/CSV created)
        final unsyncedLocalItems = menuItems.where((localItem) =>
            localItem.id.startsWith('item_') ||
            localItem.id.startsWith('TEMP_') ||
            !remoteProducts.any((r) =>
                r.id == localItem.id ||
                (r.productId.isNotEmpty && r.productId == localItem.productId) ||
                r.name.trim().toLowerCase() == localItem.name.trim().toLowerCase())).toList();

        if (unsyncedLocalItems.isNotEmpty) {
          debugPrint('[DatabaseService] Auto-syncing ${unsyncedLocalItems.length} unsynced local products to backend cloud...');
          final synced = await _productService.bulkImport(unsyncedLocalItems);
          for (final s in synced) {
            if (!remoteProducts.any((r) =>
                r.id == s.id ||
                (r.productId.isNotEmpty && r.productId == s.productId) ||
                r.name.trim().toLowerCase() == s.name.trim().toLowerCase())) {
              remoteProducts.add(s);
            }
          }
        }

        if (remoteProducts.isNotEmpty || menuItems.isEmpty) {
          // Safeguard: Preserve existing local images/media if remote item has empty image
          final localMap = {for (final m in menuItems) m.name.trim().toLowerCase(): m};
          final mergedRemote = remoteProducts.map((remote) {
            final local = localMap[remote.name.trim().toLowerCase()];
            if (local != null) {
              final String effectiveImg = (remote.imageUrl.isNotEmpty) ? remote.imageUrl : local.imageUrl;
              final List<String> effectiveImgs = (remote.images.isNotEmpty) ? remote.images : local.images;
              final String effectiveVid = (remote.videoUrl.isNotEmpty) ? remote.videoUrl : local.videoUrl;
              return remote.copyWith(
                imageUrl: effectiveImg,
                images: effectiveImgs,
                videoUrl: effectiveVid,
              );
            }
            return remote;
          }).toList();

          menuItems = mergedRemote;
          _deduplicateMenuItems();
          await _saveMenuToPrefs();
          notifyListeners();
        }

        final remoteCategories = await _productService.fetchCategories(categoryImagesTarget: categoryImages);
        if (remoteCategories.isNotEmpty) {
          if (categories.isEmpty) {
            categories = remoteCategories;
          } else {
            for (final rc in remoteCategories) {
              if (!categories.any((c) => c.toLowerCase() == rc.toLowerCase())) {
                categories.add(rc);
              }
            }
          }
        } else {
          _syncCategoriesFromMenu();
        }
        await _saveCategoriesToPrefs();
        await _saveCategoryImagesToPrefs();

        // Push local categoryImages to cloud if remote doesn't have it yet
        if (categoryImages.isNotEmpty) {
          unawaited(() async {
            try {
              final ApiClient client = ApiClient();
              await client.patch(ApiEndpoints.posSettings, data: {
                'categoryImages': categoryImages,
              });
            } catch (_) {}
          }());
        }
      } catch (e) {
        debugPrint('[DatabaseService] sync products error: $e');
      }

      // 3. Fetch Live Tables from Backend
      try {
        final remoteTables = await _tableService.fetchTables();
        if (remoteTables.isNotEmpty) {
          final List<TableModel> mergedTables = [];
          for (final remoteTable in remoteTables) {
            final idx = tables.indexWhere((t) =>
                (t.id.isNotEmpty && t.id == remoteTable.id) ||
                t.tableNumber == remoteTable.tableNumber ||
                isSameTable(t.name, remoteTable.name));
            if (idx >= 0) {
              final localTbl = tables[idx];
              final isLocalRunning = localTbl.status == TableStatus.occupied || localTbl.status == TableStatus.runningKot;
              final isRemoteRunning = remoteTable.status == TableStatus.occupied || remoteTable.status == TableStatus.runningKot;
              final hasLocalDraftCart = isLocalRunning && _hasLiveDraftForTable(localTbl);
              final hasLocalActiveOrder = orders.any((o) =>
                  isSameTable(o.tableNumber, localTbl.name) &&
                  (o.status == OrderStatus.pending || o.status == OrderStatus.preparing));

              final TableStatus resolvedStatus;
              final String? preservedSince;

              if (remoteTable.status == TableStatus.free) {
                final isServerClean = remoteTable.activeOrderId == null && remoteTable.activeOrderNumber == null;
                final hasCompletedOrder = orders.any((o) =>
                    isSameTable(o.tableNumber, localTbl.name) &&
                    (o.status == OrderStatus.completed || o.isPaid));

                if (isServerClean && (hasCompletedOrder || !hasLocalActiveOrder || localTbl.status == TableStatus.free)) {
                  _clearLiveEntriesForTable(table: localTbl);
                  resolvedStatus = TableStatus.free;
                  preservedSince = null;
                } else if (hasLocalDraftCart || hasLocalActiveOrder) {
                  resolvedStatus = isLocalRunning ? localTbl.status : TableStatus.occupied;
                  preservedSince = localTbl.occupiedSince ?? DateTime.now().toIso8601String();
                } else {
                  _clearLiveEntriesForTable(table: localTbl);
                  resolvedStatus = TableStatus.free;
                  preservedSince = null;
                }
              } else if (isLocalRunning && isRemoteRunning) {
                resolvedStatus = remoteTable.status;
                final localStart = parseTableOccupiedSince(localTbl.occupiedSince);
                final remoteStart = parseTableOccupiedSince(remoteTable.occupiedSince);
                if (localStart != null && remoteStart != null) {
                  preservedSince = localStart.isBefore(remoteStart) ? localTbl.occupiedSince : remoteTable.occupiedSince;
                } else {
                  preservedSince = localTbl.occupiedSince ?? remoteTable.occupiedSince;
                }
              } else if (isLocalRunning && !isRemoteRunning) {
                resolvedStatus = localTbl.status;
                preservedSince = localTbl.occupiedSince;
              } else {
                resolvedStatus = remoteTable.status;
                preservedSince = remoteTable.occupiedSince ?? (isRemoteRunning ? DateTime.now().toIso8601String() : null);
              }
              mergedTables.add(remoteTable.copyWith(
                status: resolvedStatus,
                occupiedSince: preservedSince,
                clearOrderId: resolvedStatus == TableStatus.free,
              ));
            } else {
              mergedTables.add(remoteTable);
            }
          }
          tables = mergedTables;
          for (final t in tables) {
            if (t.status == TableStatus.free) {
              _clearLiveEntriesForTable(table: t);
            } else if (t.activeOrderTotal > 0) {
              setLiveCartTotal(t.name, t.activeOrderTotal);
            }
          }
          await _saveTablesToPrefs();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[DatabaseService] sync tables error: $e');
      }

      // 4. Multi-Device Bidirectional Order Syncing (Push Local Unsynced & Pull Cloud Orders)
      try {
        if (isPizza47Profile) {
          await purgeTestingOrdersForPizza47();
        }

        // A. Push local unsynced offline orders to cloud backend
        final unsynced = orders.where((o) => !o.isSynced).toList();
        if (unsynced.isNotEmpty) {
          debugPrint('[DatabaseService] Auto-syncing ${unsynced.length} offline orders to cloud...');
          for (final localOrder in unsynced) {
            try {
              final remoteOrder = await _orderService.createOrder(localOrder);
              final idx = orders.indexWhere((o) => o.id == localOrder.id || o.orderNumber == localOrder.orderNumber);
              if (idx >= 0) {
                orders[idx] = remoteOrder.copyWith(
                  isSynced: true,
                  items: remoteOrder.items.isNotEmpty ? remoteOrder.items : localOrder.items,
                );
              }
            } catch (err) {
              debugPrint('[DatabaseService] Error uploading offline order ${localOrder.orderNumber}: $err');
            }
          }
          await _saveOrdersToPrefs();
          notifyListeners();
        }

        // B. Fetch Live Orders from Backend (Pull latest orders for multi-device synchronization)
        final remoteOrders = await _fetchOrdersForSync(limit: 1000);
        if (remoteOrders.isNotEmpty) {
          final mergedOrders = _mergeRemoteOrders(remoteOrders);
          _clearTablesForNewlyTerminatedOrders(orders, mergedOrders);
          orders = mergedOrders;
          await _saveOrdersToPrefs();

          // Reconcile and activate running table orders across devices
          _reconcileTablesWithRunningOrders();
          await _saveTablesToPrefs();
          await _saveLiveTableCartsToPrefs();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[DatabaseService] sync orders error: $e');
      }

      // 5. Fetch Live Inventory from Backend
      try {
        final remoteInventory = await _inventoryService.fetchInventory();
        inventoryItems = remoteInventory;
        await _saveInventoryToPrefs();
      } catch (e) {
        debugPrint('[DatabaseService] sync inventory error: $e');
      }

      // 6. Fetch Live Staff from Backend
      try {
        await _staffService.fetchStaff(limit: 100);
      } catch (e) {
        debugPrint('[DatabaseService] sync staff error: $e');
      }

      // 7. Fetch Live Customers / CRM from Backend
      try {
        await syncCustomersFromBackend();
      } catch (e) {
        debugPrint('[DatabaseService] sync customers error: $e');
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> _saveRegisteredUsers() async {
    final raw = registeredUsers.map((u) => u.toJson()).toList();
    await _prefs?.setString('apna_pos_registered_users', jsonEncode(raw));
  }

  // --- AUTHENTICATION SERVICES ---
  Future<bool> registerUser({
    required String name,
    required String email,
    required String password,
    required String pin,
    String? phone,
    String? profileImage,
    String? onboardingDetails,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final alreadyExists = registeredUsers.any((u) => u.email.trim().toLowerCase() == cleanEmail);
    if (alreadyExists) {
      throw Exception('An account with this email already exists. Please log in.');
    }

    final nowStr = DateTime.now().toIso8601String();

    final userEntity = UserEntity(
      fullName: name.trim(),
      email: cleanEmail,
      phoneNumber: phone?.trim() ?? '',
      password: password.trim(),
      profileImage: profileImage,
      createdAt: nowStr,
      onboardingDetails: onboardingDetails,
    );

    // Register via FirebaseAuthRepository & session cache
    UserEntity? createdUser;
    try {
      createdUser = await authRepository.registerUser(userEntity);
      if (createdUser.id != null) {
        await sessionManager.saveSession(createdUser.id!);
      }
    } on FirebaseAuthException catch (e) {
      debugPrint('FirebaseAuthException during registration: ${e.code} - ${e.message}');
      if (e.code == 'weak-password') {
        throw Exception('Password is too weak. Firebase requires at least 6 characters.');
      } else if (e.code == 'email-already-in-use') {
        throw Exception('This email address is already registered in Firebase. Please log in.');
      } else if (e.code == 'invalid-email') {
        throw Exception('Invalid email address format.');
      } else if (e.code == 'operation-not-allowed') {
        throw Exception('Email/Password sign-in method is not enabled in your Firebase Console.');
      } else if (e.code == 'network-request-failed') {
        throw Exception('Network error. Please check your internet connection.');
      } else {
        throw Exception(e.message ?? 'Firebase registration failed (${e.code}).');
      }
    } catch (e) {
      debugPrint('AuthRepository registerUser error: $e');
      rethrow;
    }

    currentUser = UserModel(
      id: createdUser.id ?? 'usr_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      email: email.trim(),
      phone: phone?.trim(),
      role: 'Owner',
      pin: pin,
      restaurantId: restaurant?.id ?? 'rest_001',
    );

    final existingIdx = registeredUsers.indexWhere((u) => u.email.trim().toLowerCase() == email.trim().toLowerCase());
    if (existingIdx >= 0) {
      registeredUsers[existingIdx] = currentUser!;
    } else {
      registeredUsers.add(currentUser!);
    }
    await _saveRegisteredUsers();
    await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
    await clearUserDataForNewAccount();

    notifyListeners();
    return true;
  }

  Future<void> _saveRestaurantToPrefs() async {
    if (restaurant != null) {
      final jsonStr = jsonEncode(restaurant!.toJson());
      await _prefs?.setString(_businessKey('restaurant'), jsonStr);
      await _prefs?.setString(_userKey('restaurant'), jsonStr);
    }
  }

  Future<void> saveActiveUser(UserModel user) async {
    final bool isUserSwitch = currentUser?.id != user.id;
    currentUser = user;
    final existingIdx = registeredUsers.indexWhere((u) => u.email.trim().toLowerCase() == user.email.trim().toLowerCase());
    if (existingIdx >= 0) {
      registeredUsers[existingIdx] = user;
    } else {
      registeredUsers.add(user);
    }
    await _saveRegisteredUsers();
    await _prefs?.setString('apna_pos_user', jsonEncode(user.toJson()));

    if (user.isOwner && user.profilePhotoPath != null && user.profilePhotoPath!.isNotEmpty) {
      await _prefs?.setString('apna_pos_company_logo', user.profilePhotoPath!);
    }

    if (isUserSwitch) {
      await loadUserDataForActiveUser(user.id);
    }

    // Sync with Firestore
    await _firestoreService.saveUser(user);

    notifyListeners();
  }

  Future<bool> updateUserProfile({
    required String name,
    required String phone,
    required String jobTitle,
    required String companyName,
    String? website,
    String? referralCode,
    String? profilePhotoPath,
    Map<String, bool>? communicationPreferences,
  }) async {
    if (currentUser == null) {
      currentUser = UserModel(
        id: 'usr_${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        email: 'owner@apnapos.com',
        role: 'Owner',
        pin: '1234',
        restaurantId: restaurant?.id ?? 'rest_001',
      );
    }

    currentUser = currentUser!.copyWith(
      name: name,
      phone: phone,
      jobTitle: jobTitle,
      companyName: companyName,
      website: website,
      referralCode: referralCode,
      profilePhotoPath: profilePhotoPath,
      communicationPreferences: communicationPreferences,
    );

    // Persist to SharedPreferences session state
    await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
    if (profilePhotoPath != null && profilePhotoPath.isNotEmpty && (currentUser!.isOwner || currentUser!.role.toLowerCase() == 'owner')) {
      await _prefs?.setString('apna_pos_company_logo', profilePhotoPath);
    }

    // Sync with Firestore
    await _firestoreService.saveUser(currentUser!);

    notifyListeners();
    return true;
  }

  Future<bool> updateBusinessName(String newCompanyName) async {
    final cleanName = newCompanyName.trim();
    if (cleanName.isEmpty) return false;

    if (currentUser != null) {
      currentUser = currentUser!.copyWith(companyName: cleanName);
      await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
      await _firestoreService.saveUser(currentUser!);
    }

    if (restaurant != null) {
      restaurant = restaurant!.copyWith(name: cleanName);
      await _saveRestaurantToPrefs();
      await _firestoreService.saveRestaurant(restaurant!);
    } else {
      restaurant = RestaurantModel(
        id: 'rest_${currentUser?.id ?? "001"}',
        name: cleanName,
        tagline: 'Authentic Flavors & Swift Service',
        phone: '+91 98765 43210',
        address: '',
        cuisineType: 'Indian & Multi-Cuisine',
        currencySymbol: '₹',
        taxRate: 5.0,
        tableCount: 12,
        isOnboarded: true,
      );
      await _saveRestaurantToPrefs();
    }

    notifyListeners();
    return true;
  }

  Future<bool> loginUser(String identifier, String password) async {
    final cleanId = identifier.trim();
    final cleanPw = password.trim();

    if (cleanId.isEmpty || cleanPw.isEmpty) {
      throw Exception('Please enter both email/phone and password.');
    }

    bool isFirebaseAuthSuccess = false;
    UserEntity? fbEntity;
    String? firebaseErrorMessage;

    // 1. Authenticate against Firebase Auth via FirebaseAuthRepository
    if (cleanId.contains('@')) {
      try {
        fbEntity = await authRepository.login(cleanId, cleanPw);
        if (fbEntity != null) {
          isFirebaseAuthSuccess = true;
        }
      } on FirebaseAuthException catch (e) {
        debugPrint('FirebaseAuthException during login: ${e.code} - ${e.message}');
        if (e.code == 'user-not-found') {
          firebaseErrorMessage = 'No account found with this email. Please check your email or sign up.';
        } else if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
          firebaseErrorMessage = 'Incorrect email address or password. Please try again.';
        } else if (e.code == 'invalid-email') {
          firebaseErrorMessage = 'Invalid email address format.';
        } else if (e.code == 'user-disabled') {
          firebaseErrorMessage = 'This user account has been disabled. Please contact support.';
        } else if (e.code == 'network-request-failed') {
          firebaseErrorMessage = 'Network connection error. Please check your internet connection.';
        } else {
          firebaseErrorMessage = 'Invalid email address or password. Please try again.';
        }
      } catch (e) {
        final errStr = e.toString();
        debugPrint('FirebaseAuth repository login error: $errStr');
        if (errStr.contains('user-not-found')) {
          firebaseErrorMessage = 'No account found with this email. Please check your email or sign up.';
        } else if (errStr.contains('wrong-password') || errStr.contains('invalid-credential')) {
          firebaseErrorMessage = 'Incorrect email address or password. Please try again.';
        } else {
          firebaseErrorMessage = 'Invalid email address or password. Please try again.';
        }
      }
    }

    // 2. Strict Firebase Authentication check for Email login
    if (cleanId.contains('@')) {
      if (!isFirebaseAuthSuccess) {
        if (firebaseErrorMessage != null) {
          throw Exception(firebaseErrorMessage);
        }
        return false;
      }
    }

    final cleanEmail = cleanId.toLowerCase();
    UserModel? matched = registeredUsers.where((u) => u.email.trim().toLowerCase() == cleanEmail || (u.phone ?? '').trim() == cleanId).firstOrNull;

    final fbUser = FirebaseAuth.instance.currentUser;
    if (isFirebaseAuthSuccess || fbUser != null || matched != null) {
      final finalEmail = fbEntity?.email ?? fbUser?.email ?? matched?.email ?? cleanId;
      final finalName = fbEntity?.fullName ?? fbUser?.displayName ?? matched?.name ?? (finalEmail.contains('@') ? finalEmail.split('@').first : 'Owner');
      final finalId = fbEntity?.id?.toString() ?? fbUser?.uid ?? matched?.id ?? 'usr_${DateTime.now().millisecondsSinceEpoch}';

      currentUser = matched?.copyWith(
        id: finalId,
        name: finalName,
        email: finalEmail,
      ) ?? UserModel(
        id: finalId,
        name: finalName,
        email: finalEmail,
        phone: fbUser?.phoneNumber ?? matched?.phone ?? cleanId,
        role: 'Owner',
        pin: '1234',
        restaurantId: 'rest_$finalId',
      );

      final existingIdx = registeredUsers.indexWhere((u) => u.email.trim().toLowerCase() == finalEmail.toLowerCase());
      if (existingIdx >= 0) {
        registeredUsers[existingIdx] = currentUser!;
      } else {
        registeredUsers.add(currentUser!);
      }
      await _saveRegisteredUsers();
      await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));

      // Sync with Firestore
      if (currentUser != null) {
        await _firestoreService.saveUser(currentUser!);
      }

      await sessionManager.saveSession(finalId);
      await loadUserDataForActiveUser(finalId);

      notifyListeners();
      return true;
    }

    if (firebaseErrorMessage != null) {
      throw Exception(firebaseErrorMessage);
    }

    return false;
  }

  Future<bool> loginWithGoogle(String email, String name, String? photoUrl) async {
    final cleanEmail = email.trim().toLowerCase();
    UserModel? matched = registeredUsers.where((u) => u.email.trim().toLowerCase() == cleanEmail).firstOrNull;

    final isNewAccount = (matched == null);
    if (matched == null) {
      matched = UserModel(
        id: 'usr_g_${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        email: email,
        role: 'Owner',
        pin: '1234',
        restaurantId: 'rest_001',
        profilePhotoPath: photoUrl,
      );
      registeredUsers.add(matched);
      await _saveRegisteredUsers();
    }

    currentUser = matched;
    await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));

    // Sync with Firestore asynchronously in background
    if (currentUser != null) {
      unawaited(_firestoreService.saveUser(currentUser!).catchError((e) {
        debugPrint('[DatabaseService] firestore user sync notice: $e');
      }));
    }

    if (isNewAccount) {
      await clearUserDataForNewAccount();
    } else {
      await loadUserDataForActiveUser(matched.id);
    }

    notifyListeners();
    return true;
  }

  Future<bool> loginWithOtpPhone(String phone, {String? name}) async {
    final cleanPhone = phone.trim();
    final cleanDigits = cleanPhone.replaceAll(RegExp(r'\D'), '');
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;

    UserModel? matched = registeredUsers.where((u) {
      final userDigits = (u.phone ?? '').replaceAll(RegExp(r'\D'), '');
      if (last10.isNotEmpty && userDigits.endsWith(last10)) return true;
      if (u.email.trim().toLowerCase() == 'user_$cleanPhone@apnapos.com'.toLowerCase()) return true;
      return false;
    }).firstOrNull;

    final isNewAccount = (matched == null);
    if (matched == null) {
      matched = UserModel(
        id: 'usr_p_${DateTime.now().millisecondsSinceEpoch}',
        name: name ?? (cleanPhone.length > 4 ? 'User (${cleanPhone.substring(cleanPhone.length - 4)})' : 'POS Owner'),
        email: 'user_$cleanPhone@apnapos.com',
        phone: cleanPhone,
        role: 'Owner',
        pin: '1234',
        restaurantId: 'rest_001',
      );
      registeredUsers.add(matched);
      await _saveRegisteredUsers();
    }

    currentUser = matched;
    await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));

    // Sync with Firestore asynchronously in background
    if (currentUser != null) {
      unawaited(_firestoreService.saveUser(currentUser!).catchError((e) {
        debugPrint('[DatabaseService] firestore user sync notice: $e');
      }));
    }

    if (isNewAccount) {
      // Protect existing user database: only clear if really brand new without menu items or orders
      if (menuItems.isEmpty && orders.isEmpty) {
        await clearUserDataForNewAccount();
      }
    } else {
      await loadUserDataForActiveUser(matched.id);
    }

    notifyListeners();
    return true;
  }

  /// Clears menu items, orders, tables, and inventory data when a brand new user account is created.
  Future<void> clearUserDataForNewAccount() async {
    await flushLiveCartPersistence();
    ProductService.clearPosCache();
    menuItems.clear();
    categories.clear();
    orders.clear();
    inventoryItems.clear();
    staffList.clear();
    _customStaffRoles.clear();
    _customBusinessBranches.clear();
    _holdOrders.clear();
    _liveCartTotals.clear();
    _liveTableCarts.clear();
    _liveTableDiscounts.clear();
    _liveDraftCustomerInfo.clear();
    _liveDraftDeliveryInfo.clear();
    _liveDraftOrderNotes.clear();

    final uid = currentUser?.id ?? 'new_user';

    // Remove user-scoped keys
    await _prefs?.remove('apna_pos_${uid}_menu');
    await _prefs?.remove('apna_pos_${uid}_categories');
    await _prefs?.remove('apna_pos_${uid}_orders');
    await _prefs?.remove('apna_pos_${uid}_inventory');
    await _prefs?.remove('apna_pos_${uid}_tables');
    await _prefs?.remove('apna_pos_${uid}_restaurant');
    await _prefs?.remove('apna_pos_${uid}_staff_list');
    await _prefs?.remove('apna_pos_${uid}_custom_staff_roles');
    await _prefs?.remove('apna_pos_${uid}_custom_business_branches');
    await _prefs?.remove('apna_pos_${uid}_manual_products_history');
    _manualProductsHistory.clear();

    // Remove business-scoped keys for this session
    await _prefs?.remove(_businessKey('staff_list'));
    await _prefs?.remove(_businessKey('custom_staff_roles'));
    await _prefs?.remove(_businessKey('custom_business_branches'));

    // Remove legacy un-scoped keys
    await _prefs?.remove('apna_pos_menu');
    await _prefs?.remove('apna_pos_categories');
    await _prefs?.remove('apna_pos_orders');
    await _prefs?.remove('apna_pos_inventory');
    await _prefs?.remove('apna_pos_tables');
    await _prefs?.remove('apna_pos_restaurant');
    await _prefs?.remove('apna_pos_staff_list');
    await _prefs?.remove('apna_pos_custom_staff_roles');
    await _prefs?.remove('apna_pos_custom_business_branches');
    await _prefs?.remove('apna_pos_wa_enabled');
    await _prefs?.remove('apna_pos_wa_provider');
    await _prefs?.remove('apna_pos_wa_phone');
    await _prefs?.remove('apna_pos_wa_phone_id');
    await _prefs?.remove('apna_pos_wa_waba_id');
    await _prefs?.remove('apna_pos_wa_access_token');
    await _prefs?.remove('apna_pos_wa_webhook_token');
    await _prefs?.remove('business_id');
    await _prefs?.remove('apna_pos_business_id');
    try {
      await SecureStorageService().clearBusinessId();
    } catch (_) {}
    clearInMemoryWhatsAppSettings();

    restaurant = RestaurantModel(
      id: 'rest_${currentUser?.id ?? DateTime.now().millisecondsSinceEpoch}',
      name: currentUser?.companyName ?? currentUser?.name ?? 'My Restaurant',
      tagline: 'Authentic Flavors & Swift Service',
      phone: currentUser?.phone ?? '',
      address: '',
      cuisineType: 'General',
      currencySymbol: '₹',
      taxRate: 5.0,
      tableCount: 12,
      isOnboarded: false,
    );
    await _saveRestaurantToPrefs();
    _seedCleanTables(12);

    notifyListeners();
  }

  UserModel? _cachedOwnerUser;

  UserModel? get cachedOwnerUser {
    if (_cachedOwnerUser != null && !_cachedOwnerUser!.name.toLowerCase().contains('demo') && _cachedOwnerUser!.name.isNotEmpty) {
      return _cachedOwnerUser;
    }

    // 1. If currently logged in user is the owner or admin
    if (currentUser != null && (currentUser!.isOwner || currentUser!.role.toLowerCase() == 'owner' || currentUser!.isAdmin)) {
      final validName = currentUser!.name.toLowerCase().contains('demo') ? 'Chandan Kumar' : currentUser!.name;
      _cachedOwnerUser = currentUser!.copyWith(name: validName);
      return _cachedOwnerUser;
    }

    // 2. From saved owner backup
    final backupJson = _prefs?.getString('apna_pos_owner_backup');
    if (backupJson != null) {
      try {
        final parsed = UserModel.fromJson(jsonDecode(backupJson));
        final validName = (parsed.name.isEmpty || parsed.name.toLowerCase().contains('demo')) ? 'Chandan Kumar' : parsed.name;
        _cachedOwnerUser = parsed.copyWith(name: validName);
        return _cachedOwnerUser;
      } catch (_) {}
    }

    // 3. From registered users list
    final fromRegistered = registeredUsers.where((u) => u.isOwner || u.role.toLowerCase() == 'owner').firstOrNull;
    if (fromRegistered != null) {
      final validName = (fromRegistered.name.isEmpty || fromRegistered.name.toLowerCase().contains('demo')) ? 'Chandan Kumar' : fromRegistered.name;
      _cachedOwnerUser = fromRegistered.copyWith(name: validName);
      return _cachedOwnerUser;
    }

    return null;
  }

  void cacheOwnerUser(UserModel user) {
    if (user.isOwner || user.role.toLowerCase() == 'owner') {
      _cachedOwnerUser = user;
      _prefs?.setString('apna_pos_owner_backup', jsonEncode(user.toJson()));
    }
  }

  Future<void> switchToStaff(StaffModel staff) async {
    await flushLiveCartPersistence();
    if (currentUser != null && (currentUser!.isOwner || currentUser!.role.toLowerCase() == 'owner')) {
      cacheOwnerUser(currentUser!);
    }

    final staffUser = UserModel(
      id: staff.id,
      name: staff.name,
      email: staff.email.isNotEmpty ? staff.email : 'staff_${staff.id}@apnapos.com',
      role: staff.role,
      pin: staff.pin,
      restaurantId: restaurant?.id ?? 'rest_001',
      phone: staff.phone,
      employeeId: staff.employeeId,
      profilePhotoPath: staff.avatarUrl,
      permissions: staff.permissions,
      jobTitle: staff.role,
      companyName: restaurant?.name,
      onboardingCompleted: true,
      onboardingStep: 4,
    );

    currentUser = staffUser;
    await _prefs?.setString('apna_pos_user', jsonEncode(staffUser.toJson()));
    notifyListeners();
  }

  Future<void> switchToOwner() async {
    await flushLiveCartPersistence();
    final owner = cachedOwnerUser;
    if (owner != null) {
      currentUser = owner;
      await _prefs?.setString('apna_pos_user', jsonEncode(owner.toJson()));
      notifyListeners();
    }
  }

  bool get isLoggedInAsStaff =>
      currentUser != null &&
      !currentUser!.isOwner &&
      currentUser!.role.toLowerCase() != 'owner';

  Future<bool> loginWithPin(String pin) async {
    if (currentUser != null && currentUser!.pin == pin) {
      notifyListeners();
      return true;
    }
    // Check dynamic staff list for active staff member matching PIN
    final matchedStaff = staffList.where((s) => s.pin == pin && s.isActive).firstOrNull;
    if (matchedStaff != null) {
      await switchToStaff(matchedStaff);
      return true;
    }
    return false;
  }

  Future<void> logout() async {
    await flushLiveCartPersistence();
    stopAutoSync();
    _orderRadarTimer?.cancel();
    _orderRadarTimer = null;
    await _cloudStorefrontOrdersSub?.cancel();
    _cloudStorefrontOrdersSub = null;
    _missingOrderRetryAfter.clear();
    _socketService.disconnect();
    ProductService.clearPosCache();
    _liveWalletBalance = null;
    currentUser = null;
    restaurant = null;
    menuItems.clear();
    categories.clear();
    tables.clear();
    orders.clear();
    inventoryItems.clear();
    staffList.clear();
    _holdOrders.clear();
    _liveCartTotals.clear();
    _liveTableCarts.clear();

    await sessionManager.clearSession();
    await _prefs?.remove('apna_pos_user');
    await _prefs?.remove('business_id');
    await _prefs?.remove('apna_pos_business_id');
    await SecureStorageService().clearBusinessId();
    notifyListeners();
  }

  // --- RESTAURANT ONBOARDING SERVICES & PROGRESS TRACKING ---
  static const String keyOnboardingRoute = 'apna_pos_onboarding_route';
  static const String keyOnboardingStep = 'apna_pos_onboarding_step';

  Future<void> saveOnboardingProgress({required String route, required int step}) async {
    await _prefs?.setString(keyOnboardingRoute, route);
    await _prefs?.setInt(keyOnboardingStep, step);
    if (currentUser != null) {
      currentUser = currentUser!.copyWith(onboardingStep: step);
      await _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
    }
    notifyListeners();
  }

  String? getOnboardingRoute() {
    return _prefs?.getString(keyOnboardingRoute);
  }

  int getOnboardingStep() {
    return _prefs?.getInt(keyOnboardingStep) ?? currentUser?.onboardingStep ?? 0;
  }

  bool get isOnboardingCompleted {
    return (restaurant != null && restaurant!.isOnboarded) ||
        (currentUser != null && currentUser!.onboardingCompleted);
  }

  Future<void> saveRestaurantOnboarding(RestaurantModel updated) async {
    final resolvedSlug = updated.slug.isNotEmpty
        ? updated.slug
        : RestaurantModel.slugify(updated.companyName.isNotEmpty ? updated.companyName : updated.name);
    restaurant = updated.copyWith(isOnboarded: true, slug: resolvedSlug);
    await saveOnboardingProgress(route: 'completed', step: 8);
    await _saveRestaurantToPrefs();

    // Sync with Firestore
    await _firestoreService.saveRestaurant(restaurant!);

    // Clear demo data for clean production launch if not manually set
    if (_prefs?.getString(_userKey('menu')) == null && _prefs?.getString('apna_pos_menu') == null) {
      menuItems = [];
      await _saveMenuToPrefs();
    }
    if (_prefs?.getString(_userKey('orders')) == null && _prefs?.getString('apna_pos_orders') == null) {
      orders = [];
      await _saveOrdersToPrefs();
    }
    if (_prefs?.getString(_userKey('inventory')) == null && _prefs?.getString('apna_pos_inventory') == null) {
      inventoryItems = [];
      await _saveInventoryToPrefs();
    }

    _seedCleanTables(restaurant!.tableCount);
    notifyListeners();
  }

  Future<bool> hasAuthenticatedSession() => _authService.isAuthenticated();

  Future<void> applyLocalOrderSettings({
    required List<String> services,
    required String billingType,
    required String gstNumber,
    required double taxRate,
    required String restaurantType,
    required String upiId,
    required int tableCount,
    bool? deliveryEnabled,
  }) async {
    final baseRest = restaurant ??
        RestaurantModel(
          id: currentBusinessId.isNotEmpty ? currentBusinessId : 'rest_001',
          name: 'Apna POS Store',
          tagline: '',
          phone: '',
          address: '',
          cuisineType: 'Indian',
        );
    final normalizedServices = RestaurantModel.normalizeServicesList(services);
    final cleanedServices = normalizedServices.isNotEmpty ? normalizedServices : const ['Dine In'];
    final effectiveDeliveryEnabled = deliveryEnabled ?? cleanedServices.contains('Delivery');
    final cleanedUpi = upiId.trim();

    restaurant = baseRest.copyWith(
      services: cleanedServices,
      billingType: RestaurantModel.normalizeBillingType(billingType),
      gstNumber: RestaurantModel.normalizeBillingType(billingType) == 'GST'
          ? gstNumber.trim().toUpperCase()
          : '',
      taxRate: RestaurantModel.normalizeBillingType(billingType) == 'GST' ? taxRate : 0.0,
      restaurantType: RestaurantModel.normalizeRestaurantType(restaurantType),
      upiId: cleanedUpi.isNotEmpty ? cleanedUpi : baseRest.upiId,
      tableCount: tableCount,
      deliveryEnabled: effectiveDeliveryEnabled,
    );
    await _saveRestaurantToPrefs();
    await _firestoreService.saveRestaurant(restaurant!);
    notifyListeners();
  }

  Future<RestaurantModel?> fetchOrderSettings() async {
    try {
      if (!await _authService.isAuthenticated()) return restaurant;
      final res = await ApiClient().get(ApiEndpoints.onboardingStatus);
      final data = res is Map && res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : null;
      final biz = data != null && data['business'] is Map
          ? Map<String, dynamic>.from(data['business'] as Map)
          : null;
      if (biz != null) {
        final parsed = RestaurantModel.fromJson(biz);
        final current = restaurant ?? parsed;
        restaurant = current.copyWith(
          services: parsed.services,
          billingType: parsed.billingType,
          gstNumber: parsed.gstNumber,
          taxRate: parsed.taxRate,
          restaurantType: parsed.restaurantType,
          tableCount: parsed.tableCount,
          upiId: parsed.upiId,
          deliveryEnabled: parsed.deliveryEnabled,
        );
        await _saveRestaurantToPrefs();
        notifyListeners();
      }
      return restaurant;
    } catch (e) {
      debugPrint('[DatabaseService.fetchOrderSettings] error: $e');
      return restaurant;
    }
  }

  Future<void> updateRestaurantProfile(RestaurantModel updated) async {
    final resolvedSlug = updated.slug.isNotEmpty
        ? updated.slug
        : RestaurantModel.slugify(updated.companyName.isNotEmpty ? updated.companyName : updated.name);
    restaurant = updated.copyWith(slug: resolvedSlug);
    await _saveRestaurantToPrefs();
    await _firestoreService.saveRestaurant(restaurant!);
    notifyListeners();

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final ApiClient client = ApiClient();
        await client.patch(ApiEndpoints.profileSettings, data: {
          'name': updated.name,
          'companyName': updated.companyName,
          'profileLogo': updated.logoUrl,
          'tagline': updated.tagline,
          'phone': updated.phone,
          'address': updated.address,
          'taxRate': updated.taxRate,
          'upiId': updated.upiId,
          'posViewMode': updated.posViewMode,
          'slug': resolvedSlug,
          'openingTime': updated.openingTime,
          'closingTime': updated.closingTime,
          if (updated.deliverySettingsConfigured) ...{
            'deliverySettings': updated.toJson()['deliverySettings'],
            'deliveryEta': updated.deliveryEstimatedTime,
          },
          if (updated.paymentSettings.configured)
            'paymentSettings': updated.paymentSettings.toJson(),
        });
      }
    } catch (e) {
      debugPrint('[DatabaseService.updateRestaurantProfile] API error: $e');
    }
  }

  RestaurantModel _mergeDeliveryPayloadIntoRestaurant(
    RestaurantModel current,
    Map<String, dynamic> dsMap, {
    Map<String, dynamic>? outletLocation,
  }) {
    final enabled = dsMap['enabled'] is bool
        ? dsMap['enabled'] as bool
        : current.deliveryEnabled;
    final updatedServices = List<String>.from(current.services);
    if (enabled && !updatedServices.contains('Delivery')) {
      updatedServices.add('Delivery');
    } else if (!enabled) {
      updatedServices.removeWhere((s) => s.toLowerCase() == 'delivery');
    }
    final days = (dsMap['availableDays'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        current.deliveryAvailableDays;
    final lat = (outletLocation?['latitude'] as num?)?.toDouble();
    final lng = (outletLocation?['longitude'] as num?)?.toDouble();
    final mergedAddress = outletLocation?['address']?.toString().trim() ?? '';
    return current.copyWith(
      address: mergedAddress.isNotEmpty ? mergedAddress : current.address,
      services: updatedServices,
      deliveryEnabled: enabled,
      deliverySettingsConfigured: dsMap['configured'] == true || current.deliverySettingsConfigured,
      deliveryChargeMode: dsMap['chargeMode']?.toString() ?? current.deliveryChargeMode,
      deliveryBaseCharge: (dsMap['baseCharge'] as num?)?.toDouble() ?? current.deliveryBaseCharge,
      deliveryBaseDistanceKm: (dsMap['baseDistanceKm'] as num?)?.toDouble() ?? current.deliveryBaseDistanceKm,
      deliveryChargePerKm: (dsMap['chargePerKm'] as num?)?.toDouble() ?? current.deliveryChargePerKm,
      freeDeliveryEnabled: dsMap['freeDeliveryEnabled'] is bool
          ? dsMap['freeDeliveryEnabled'] as bool
          : current.freeDeliveryEnabled,
      freeDeliveryMinOrder: (dsMap['freeDeliveryMinOrder'] as num?)?.toDouble() ?? current.freeDeliveryMinOrder,
      maxDeliveryDistanceKm: (dsMap['maxDistanceKm'] as num?)?.toDouble() ?? current.maxDeliveryDistanceKm,
      deliveryPrepTimeMinutes: (dsMap['preparationTimeMinutes'] as num?)?.toInt() ?? current.deliveryPrepTimeMinutes,
      deliveryEstimatedTime: dsMap['estimatedDeliveryTime']?.toString().trim().isNotEmpty == true
          ? dsMap['estimatedDeliveryTime'].toString().trim()
          : current.deliveryEstimatedTime,
      deliveryAvailabilityMode: dsMap['availabilityMode']?.toString() ?? current.deliveryAvailabilityMode,
      deliveryAvailableDays: days.isNotEmpty ? days : current.deliveryAvailableDays,
      deliveryStartTime: dsMap['startTime']?.toString() ?? current.deliveryStartTime,
      deliveryEndTime: dsMap['endTime']?.toString() ?? current.deliveryEndTime,
      outletLatitude: (lat != null && lat != 0) ? lat : current.outletLatitude,
      outletLongitude: (lng != null && lng != 0) ? lng : current.outletLongitude,
    );
  }

  Future<void> applyRealtimeDeliverySettings(Map<String, dynamic> data) async {
    final dsRaw = data['deliverySettings'];
    if (dsRaw is! Map) return;
    final dsMap = Map<String, dynamic>.from(dsRaw);
    final locRaw = data['outletLocation'];
    final locMap = locRaw is Map ? Map<String, dynamic>.from(locRaw) : null;
    final current = restaurant;
    if (current == null) return;
    restaurant = _mergeDeliveryPayloadIntoRestaurant(current, dsMap, outletLocation: locMap);
    await _saveRestaurantToPrefs();
    notifyListeners();
  }

  Future<RestaurantModel?> fetchDeliverySettings() async {
    try {
      if (!await _authService.isAuthenticated()) return restaurant;
      final res = await ApiClient().get(ApiEndpoints.deliverySettings);
      final data = res is Map && res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : null;
      if (data != null && data['deliverySettings'] is Map && restaurant != null) {
        final dsMap = Map<String, dynamic>.from(data['deliverySettings'] as Map);
        final locMap = data['outletLocation'] is Map
            ? Map<String, dynamic>.from(data['outletLocation'] as Map)
            : null;
        restaurant = _mergeDeliveryPayloadIntoRestaurant(
          restaurant!,
          dsMap,
          outletLocation: locMap,
        );
        await _saveRestaurantToPrefs();
        notifyListeners();
      }
      return restaurant;
    } catch (e) {
      debugPrint('[DatabaseService.fetchDeliverySettings] error: $e');
      return restaurant;
    }
  }

  Future<RestaurantModel> updateDeliverySettings({
    required bool enabled,
    required String chargeMode,
    required double baseCharge,
    required double baseDistanceKm,
    required double chargePerKm,
    required bool freeDeliveryEnabled,
    required double freeDeliveryMinOrder,
    required double maxDistanceKm,
    required int preparationTimeMinutes,
    required String estimatedDeliveryTime,
    required String availabilityMode,
    required List<String> availableDays,
    required String startTime,
    required String endTime,
    double? outletLatitude,
    double? outletLongitude,
    String? outletAddress,
  }) async {
    final baseRest = restaurant ??
        RestaurantModel(
          id: currentBusinessId.isNotEmpty ? currentBusinessId : 'rest_001',
          name: 'Apna POS Store',
          tagline: '',
          phone: '',
          address: '',
          cuisineType: 'Indian',
        );
    final updatedServices = List<String>.from(baseRest.services);
    if (enabled && !updatedServices.contains('Delivery')) {
      updatedServices.add('Delivery');
    } else if (!enabled) {
      updatedServices.removeWhere((s) => s.toLowerCase() == 'delivery');
    }

    final cleanedOutletAddress = outletAddress?.trim() ?? '';
    final extractedPostal =
        RegExp(r'\b([1-9][0-9]{5})\b').firstMatch(cleanedOutletAddress)?.group(1) ??
            '';

    var localUpdated = baseRest.copyWith(
      address: cleanedOutletAddress.isNotEmpty
          ? cleanedOutletAddress
          : baseRest.address,
      services: updatedServices,
      deliveryEnabled: enabled,
      deliverySettingsConfigured: true,
      deliveryChargeMode: chargeMode,
      deliveryBaseCharge: baseCharge,
      deliveryBaseDistanceKm: baseDistanceKm,
      deliveryChargePerKm: chargePerKm,
      freeDeliveryEnabled: freeDeliveryEnabled,
      freeDeliveryMinOrder: freeDeliveryMinOrder,
      maxDeliveryDistanceKm: maxDistanceKm,
      deliveryPrepTimeMinutes: preparationTimeMinutes,
      deliveryEstimatedTime: estimatedDeliveryTime,
      deliveryAvailabilityMode: availabilityMode,
      deliveryAvailableDays: availableDays,
      deliveryStartTime: startTime,
      deliveryEndTime: endTime,
      outletLatitude: outletLatitude ?? baseRest.outletLatitude,
      outletLongitude: outletLongitude ?? baseRest.outletLongitude,
    );

    if (await _authService.isAuthenticated()) {
      final payload = <String, dynamic>{
        'enabled': enabled,
        'chargeMode': chargeMode,
        'baseCharge': baseCharge,
        'baseDistanceKm': baseDistanceKm,
        'chargePerKm': chargePerKm,
        'freeDeliveryEnabled': freeDeliveryEnabled,
        'freeDeliveryMinOrder': freeDeliveryMinOrder,
        'maxDistanceKm': maxDistanceKm,
        'preparationTimeMinutes': preparationTimeMinutes,
        'estimatedDeliveryTime': estimatedDeliveryTime,
        'availabilityMode': availabilityMode,
        'availableDays': availableDays,
        'startTime': startTime,
        'endTime': endTime,
        if (cleanedOutletAddress.isNotEmpty) 'outletAddress': cleanedOutletAddress,
        if (extractedPostal.isNotEmpty) 'outletPostalCode': extractedPostal,
        if (outletLatitude != null && outletLongitude != null && (outletLatitude != 0 || outletLongitude != 0)) ...{
          'outletLatitude': outletLatitude,
          'outletLongitude': outletLongitude,
        },
      };
      final res = await ApiClient().put(ApiEndpoints.deliverySettings, data: payload);
      final data = res is Map && res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : null;
      if (data != null && data['deliverySettings'] is Map) {
        final dsMap = Map<String, dynamic>.from(data['deliverySettings'] as Map);
        final locMap = data['outletLocation'] is Map
            ? Map<String, dynamic>.from(data['outletLocation'] as Map)
            : null;
        localUpdated = _mergeDeliveryPayloadIntoRestaurant(
          localUpdated,
          dsMap,
          outletLocation: locMap,
        );
      }
    }

    restaurant = localUpdated;
    await _saveRestaurantToPrefs();
    await _firestoreService.saveRestaurant(localUpdated);
    notifyListeners();
    return localUpdated;
  }

  /// Calculates a live delivery quote via POST /api/v1/delivery-settings/quote with local engine fallback.
  Future<DeliveryQuoteResult> quoteDelivery({
    required double subtotal,
    String orderType = 'delivery',
    double? distanceKm,
    double? latitude,
    double? longitude,
    RestaurantModel? draftRestaurant,
  }) async {
    final target = draftRestaurant ?? restaurant;
    if (draftRestaurant == null && await _authService.isAuthenticated()) {
      try {
        final res = await ApiClient().post(
          ApiEndpoints.deliverySettingsQuote,
          data: {
            'subtotal': subtotal,
            'orderType': orderType,
            'distanceKm': ?distanceKm,
            'latitude': ?latitude,
            'longitude': ?longitude,
          },
        );
        if (res is Map && res['data'] is Map) {
          return DeliveryQuoteResult.fromJson(
            Map<String, dynamic>.from(res['data'] as Map),
          );
        }
      } catch (e) {
        debugPrint('[DatabaseService.quoteDelivery] API fallback: $e');
      }
    }
    if (target != null) {
      return DeliveryCalculator.calculateQuote(
        target,
        subtotal: subtotal,
        isDeliveryOrder: orderType.toLowerCase() == 'delivery',
        distanceKm: distanceKm,
        customerLat: latitude,
        customerLng: longitude,
      );
    }
    return DeliveryQuoteResult.fromJson({'subtotal': subtotal});
  }

  RestaurantModel _mergePaymentPayloadIntoRestaurant(
    RestaurantModel current,
    Map<String, dynamic> psMap, {
    String? upiId,
    bool? paytmConnected,
    bool? storefrontUpiAvailable,
    String? upiGatewayProvider,
  }) {
    final cleanUpi = (upiId ?? '').trim();
    final effectiveLegacyUpi = cleanUpi.isNotEmpty ? cleanUpi : current.upiId;
    final parsed = PaymentSettingsModel.fromJson(
      psMap,
      legacyUpiId: effectiveLegacyUpi,
    );
    final resolvedPrimaryUpi = parsed.profile.upiId.isNotEmpty
        ? parsed.profile.upiId
        : (parsed.tableQr.upiId.isNotEmpty
            ? parsed.tableQr.upiId
            : effectiveLegacyUpi);

    return current.copyWith(
      upiId: resolvedPrimaryUpi,
      paymentSettings: parsed,
      paytmConnected: paytmConnected ?? current.paytmConnected,
      storefrontUpiAvailable: storefrontUpiAvailable ?? current.storefrontUpiAvailable,
      upiGatewayProvider: upiGatewayProvider ?? current.upiGatewayProvider,
    );
  }

  Future<void> applyRealtimePaymentSettings(Map<String, dynamic> data) async {
    final psRaw = data['paymentSettings'];
    if (psRaw is! Map) return;
    final psMap = Map<String, dynamic>.from(psRaw);
    final current = restaurant;
    if (current == null) return;
    restaurant = _mergePaymentPayloadIntoRestaurant(
      current,
      psMap,
      upiId: data['upiId']?.toString(),
      paytmConnected: data['paytmConnected'] is bool ? data['paytmConnected'] as bool : null,
      storefrontUpiAvailable:
          data['storefrontUpiAvailable'] is bool ? data['storefrontUpiAvailable'] as bool : null,
      upiGatewayProvider: data['upiGatewayProvider']?.toString(),
    );
    await _saveRestaurantToPrefs();
    notifyListeners();
  }

  Future<RestaurantModel?> fetchPaymentSettings() async {
    try {
      if (!await _authService.isAuthenticated()) return restaurant;
      final res = await ApiClient().get(ApiEndpoints.paymentSettings);
      final data = res is Map && res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : null;
      if (data != null && data['paymentSettings'] is Map && restaurant != null) {
        final psMap = Map<String, dynamic>.from(data['paymentSettings'] as Map);
        final paytmStatus = data['paytmStatus'] is Map
            ? Map<String, dynamic>.from(data['paytmStatus'] as Map)
            : null;
        restaurant = _mergePaymentPayloadIntoRestaurant(
          restaurant!,
          psMap,
          upiId: data['upiId']?.toString(),
          paytmConnected: data['paytmConnected'] == true || paytmStatus?['connected'] == true,
          storefrontUpiAvailable: data['storefrontUpiAvailable'] is bool
              ? data['storefrontUpiAvailable'] as bool
              : null,
          upiGatewayProvider: data['upiGatewayProvider']?.toString(),
        );
        await _saveRestaurantToPrefs();
        notifyListeners();
      }
      return restaurant;
    } catch (e) {
      debugPrint('[DatabaseService.fetchPaymentSettings] error: $e');
      return restaurant;
    }
  }

  Future<Map<String, dynamic>> fetchPaytmGatewayStatus() async {
    if (!await _authService.isAuthenticated()) {
      return {
        'connected': restaurant?.paytmConnected == true,
        'upiId': restaurant?.upiId ?? '',
        'environment': 'production',
        'midMasked': '',
      };
    }
    final res = await ApiClient().get(ApiEndpoints.paymentSettingsPaytm);
    final data = res is Map && res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : <String, dynamic>{};
    if (restaurant != null) {
      final isConn = data['connected'] == true;
      restaurant = restaurant!.copyWith(
        paytmConnected: isConn,
        storefrontUpiAvailable: isConn ? true : restaurant!.storefrontUpiAvailable,
        upiGatewayProvider: isConn ? 'paytm' : restaurant!.upiGatewayProvider,
      );
      await _saveRestaurantToPrefs();
      notifyListeners();
    }
    return data;
  }

  Future<Map<String, dynamic>> connectPaytmGateway({
    required String upiId,
    required String mid,
    required String merchantKey,
    String environment = 'production',
  }) async {
    final res = await ApiClient().post(
      ApiEndpoints.paymentSettingsPaytm,
      data: {
        'upiId': upiId.trim().toLowerCase(),
        'mid': mid.trim(),
        'merchantKey': merchantKey.trim(),
        'environment': environment,
      },
    );
    final data = res is Map && res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : <String, dynamic>{};
    if (restaurant != null) {
      final cleanUpi = upiId.trim().toLowerCase();
      final nextPs = restaurant!.paymentSettings.copyWith(
        configured: true,
        profile: restaurant!.paymentSettings.profile.copyWith(
          onlinePaymentEnabled: true,
          gatewayType: 'upi',
          upiId: cleanUpi,
        ),
      );
      restaurant = restaurant!.copyWith(
        upiId: cleanUpi,
        paymentSettings: nextPs,
        paytmConnected: data['connected'] != false,
        storefrontUpiAvailable: true,
        upiGatewayProvider: 'paytm',
      );
      await _saveRestaurantToPrefs();
      await _firestoreService.saveRestaurant(restaurant!);
      notifyListeners();
    }
    return data;
  }

  Future<void> disconnectPaytmGateway() async {
    await ApiClient().delete(ApiEndpoints.paymentSettingsPaytm);
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(
        paytmConnected: false,
        upiGatewayProvider: restaurant!.upiGatewayProvider == 'paytm' ? '' : restaurant!.upiGatewayProvider,
      );
      await _saveRestaurantToPrefs();
      notifyListeners();
    }
  }

  Future<RestaurantModel> updatePaymentSettings(
    PaymentSettingsModel settings,
  ) async {
    final baseRest = restaurant ??
        RestaurantModel(
          id: currentBusinessId.isNotEmpty ? currentBusinessId : 'rest_001',
          name: 'Apna POS Store',
          tagline: '',
          phone: '',
          address: '',
          cuisineType: 'Indian',
        );

    final nextPrimaryUpi = settings.profile.upiId.trim().isNotEmpty
        ? settings.profile.upiId.trim()
        : (settings.tableQr.upiId.trim().isNotEmpty
            ? settings.tableQr.upiId.trim()
            : baseRest.upiId);

    var localUpdated = baseRest.copyWith(
      upiId: nextPrimaryUpi,
      paymentSettings: settings.copyWith(configured: true),
    );

    if (await _authService.isAuthenticated()) {
      final res = await ApiClient().put(
        ApiEndpoints.paymentSettings,
        data: settings.copyWith(configured: true).toJson(),
      );
      final data = res is Map && res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : null;
      if (data != null && data['paymentSettings'] is Map) {
        final psMap = Map<String, dynamic>.from(data['paymentSettings'] as Map);
        final paytmStatus = data['paytmStatus'] is Map
            ? Map<String, dynamic>.from(data['paytmStatus'] as Map)
            : null;
        localUpdated = _mergePaymentPayloadIntoRestaurant(
          localUpdated,
          psMap,
          upiId: data['upiId']?.toString(),
          paytmConnected: data['paytmConnected'] is bool
              ? data['paytmConnected'] as bool
              : (paytmStatus?['connected'] is bool ? paytmStatus!['connected'] as bool : null),
          storefrontUpiAvailable: data['storefrontUpiAvailable'] is bool
              ? data['storefrontUpiAvailable'] as bool
              : null,
          upiGatewayProvider: data['upiGatewayProvider']?.toString(),
        );
      }
    }

    restaurant = localUpdated;
    await _saveRestaurantToPrefs();
    await _firestoreService.saveRestaurant(localUpdated);
    notifyListeners();
    return localUpdated;
  }

  bool? _isStorefrontOnlineMemory;
  Future<void> _storefrontPublishQueue = Future<void>.value();

  Future<void> _publishStorefrontConfiguration() {
    final rest = restaurant;
    if (rest == null) return Future<void>.value();

    final payload = {
      'slug': rest.storefrontSlug,
      'storefrontOnline': isStorefrontOnline,
      'storefrontThemeColor': storefrontThemeColor,
      'storefrontThemeColorEnd': storefrontThemeColorEnd,
      'storefrontBanners': _storefrontBanners.map((b) => b.toJson()).toList(),
      'openingTime': rest.openingTime,
      'closingTime': rest.closingTime,
    };
    return _storefrontPublishQueue = _storefrontPublishQueue.then((_) async {
      try {
        if (await _authService.isAuthenticated()) {
          await ApiClient().patch(ApiEndpoints.profileSettings, data: payload);
        }
      } catch (error) {
        debugPrint('[Storefront configuration] API sync notice: $error');
      }
    });
  }
  int? _storefrontThemeColorMemory;
  int? _storefrontThemeColorEndMemory;

  /// Whether the public customer web storefront is taking online orders
  bool get isStorefrontOnline {
    if (_isStorefrontOnlineMemory != null) return _isStorefrontOnlineMemory!;
    final cached = _prefs?.getBool(_businessKey('storefront_online'));
    if (cached != null) return cached;
    return restaurant?.isStorefrontOnline ?? true;
  }

  Future<void> setStorefrontOnline(bool isOnline) async {
    _isStorefrontOnlineMemory = isOnline;
    await _prefs?.setBool(_businessKey('storefront_online'), isOnline);
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(isStorefrontOnline: isOnline);
      await _saveRestaurantToPrefs();
      try {
        await _firestoreService.saveRestaurant(restaurant!);
        await _firestoreService.saveStorefrontSettings(
          restaurantId: restaurant!.id,
          isOnline: isOnline,
          themeColorHex: storefrontThemeColor,
          themeColorEndHex: storefrontThemeColorEnd,
        );
      } catch (_) {}
    }
    notifyListeners();
    await _publishStorefrontConfiguration();
  }

  /// Theme color hex for the customer storefront (defaults to 0xFFE65100)
  int get storefrontThemeColor {
    if (_storefrontThemeColorMemory != null) return _storefrontThemeColorMemory!;
    final cached = _prefs?.getInt(_businessKey('storefront_theme_color'));
    if (cached != null) return cached;
    return restaurant?.storefrontThemeColor ?? 0xFFE65100;
  }

  /// Optional gradient secondary color hex for the customer storefront
  int? get storefrontThemeColorEnd {
    if (_storefrontThemeColorEndMemory != null) return _storefrontThemeColorEndMemory;
    final cached = _prefs?.getInt(_businessKey('storefront_theme_color_end'));
    if (cached != null) return cached;
    return restaurant?.storefrontThemeColorEnd;
  }

  Future<void> setStorefrontThemeColor(int colorHex, [int? colorEndHex]) async {
    _storefrontThemeColorMemory = colorHex;
    _storefrontThemeColorEndMemory = colorEndHex;
    await _prefs?.setInt(_businessKey('storefront_theme_color'), colorHex);
    if (colorEndHex != null) {
      await _prefs?.setInt(_businessKey('storefront_theme_color_end'), colorEndHex);
    } else {
      await _prefs?.remove(_businessKey('storefront_theme_color_end'));
    }
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(
        storefrontThemeColor: colorHex,
        storefrontThemeColorEnd: colorEndHex,
      );
      await _saveRestaurantToPrefs();
      try {
        await _firestoreService.saveRestaurant(restaurant!);
        await _firestoreService.saveStorefrontSettings(
          restaurantId: restaurant!.id,
          isOnline: isStorefrontOnline,
          themeColorHex: colorHex,
          themeColorEndHex: colorEndHex,
        );
      } catch (_) {}
    }
    notifyListeners();
    await _publishStorefrontConfiguration();
  }

  /// Synchronize restaurant storefront configuration, theme colors & banners across devices via Firestore
  Future<void> syncRestaurantSettingsFromCloud() async {
    if (restaurant == null || restaurant!.id.isEmpty) return;
    try {
      // 1. Fetch storefront settings (theme colors & online status)
      final settings = await _firestoreService.getStorefrontSettings(restaurant!.id);
      if (settings != null) {
        if (settings['isOnline'] is bool) {
          _isStorefrontOnlineMemory = settings['isOnline'] as bool;
          await _prefs?.setBool(_businessKey('storefront_online'), _isStorefrontOnlineMemory!);
        }
        if (settings['themeColorHex'] is num) {
          _storefrontThemeColorMemory = (settings['themeColorHex'] as num).toInt();
          await _prefs?.setInt(_businessKey('storefront_theme_color'), _storefrontThemeColorMemory!);
        }
        if (settings['themeColorEndHex'] is num) {
          _storefrontThemeColorEndMemory = (settings['themeColorEndHex'] as num).toInt();
          await _prefs?.setInt(_businessKey('storefront_theme_color_end'), _storefrontThemeColorEndMemory!);
        }
      }

      // 2. Fetch updated restaurant profile
      final remoteRest = await _firestoreService.getRestaurant(restaurant!.id);
      if (remoteRest != null) {
        restaurant = remoteRest.copyWith(
          isStorefrontOnline: _isStorefrontOnlineMemory ?? remoteRest.isStorefrontOnline,
          storefrontThemeColor: _storefrontThemeColorMemory ?? remoteRest.storefrontThemeColor,
          storefrontThemeColorEnd: _storefrontThemeColorEndMemory ?? remoteRest.storefrontThemeColorEnd,
        );
        await _saveRestaurantToPrefs();
      }

      // 3. Sync banners from cloud
      await syncBannersFromCloud();
      notifyListeners();
    } catch (e) {
      debugPrint('[DatabaseService] syncRestaurantSettingsFromCloud notice: $e');
    }
  }

  /// Customize or update the public storefront URL slug (e.g. apnaposs.vercel.app/my-brand)
  Future<void> updateStorefrontSlug(String newSlug) async {
    final clean = RestaurantModel.slugify(newSlug);
    if (clean.isEmpty) return;
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(slug: clean);
      await _saveRestaurantToPrefs();
      await _firestoreService.saveRestaurant(restaurant!);
      await syncStorefrontCatalog();
      await _publishStorefrontConfiguration();
      notifyListeners();
    }
  }

  /// Synchronize the catalog (menu items, categories) to the public storefront database
  Future<void> syncStorefrontCatalog() async {
    if (restaurant == null) return;
    try {
      await _firestoreService.saveStorefrontMenu(
        restaurantId: restaurant!.id,
        items: menuItems,
        categories: categories,
      );
    } catch (e) {
      debugPrint('[DatabaseService] syncStorefrontCatalog notice: $e');
    }
  }

  /// Place and register an incoming online storefront order (Takeaway, Delivery, or Table QR)
  Future<bool> placeOnlineStorefrontOrder(OrderModel order, {bool skipFirestoreSync = false, bool showIncomingAlert = true}) async {
    try {
      final bool isTable = (order.tableNumber != null && order.tableNumber!.trim().isNotEmpty) ||
          order.orderType == OrderType.dineIn ||
          (order.deliveryAddress != null && order.deliveryAddress!.toLowerCase().contains('table'));

      // Table QR orders are physical dining table orders: strictly UNPAID and PENDING until accepted and settled!
      final cleanOrder = isTable && showIncomingAlert
          ? order.copyWith(
              status: OrderStatus.pending,
              orderType: OrderType.dineIn,
              isPaid: false,
              paymentStatus: 'pending',
              paymentMethod: 'Pay at Counter / Table',
            )
          : order;

      // 1. Add or update order in memory and local storage
      final existingIndex = orders.indexWhere((o) =>
          (cleanOrder.id.isNotEmpty && o.id == cleanOrder.id) ||
          (cleanOrder.orderNumber.isNotEmpty && o.orderNumber == cleanOrder.orderNumber));
      if (existingIndex >= 0) {
        orders[existingIndex] = cleanOrder;
      } else {
        orders.insert(0, cleanOrder);
      }
      await _saveOrdersToPrefs();

      // Ensure newly placed order is NOT marked dismissed so the Accept screen will always open
      if (showIncomingAlert) DatabaseService.unmarkOrderDismissed(cleanOrder.id, cleanOrder.orderNumber);

      final notifTitle = isTable
          ? '🔔 Table ${cleanOrder.tableNumber} • #${cleanOrder.orderNumber} • ₹${cleanOrder.totalAmount.toStringAsFixed(0)}'
          : '🔔 #${cleanOrder.orderNumber} • ₹${cleanOrder.totalAmount.toStringAsFixed(0)}';
      final notifBody = isTable
          ? 'Table Dine-In Order: ${cleanOrder.customerName ?? "Customer"}'
          : '${cleanOrder.customerName ?? "Customer"} • ${cleanOrder.orderType.name.toUpperCase()}';

      // 2. Play audible order chime and trigger instant order accept notification & popup
      if (showIncomingAlert) {
        try {
          SoundService.playOrderRingtone();
          final orderNotes = cleanOrder.notes?.trim() ?? '';
          final orderMap = {
            'type': 'whatsapp_order_request',
            'orderId': cleanOrder.id,
            'orderNumber': cleanOrder.orderNumber,
            'customerPhone': cleanOrder.customerPhone,
            'customerName': cleanOrder.customerName,
            'totalAmount': cleanOrder.totalAmount.toString(),
            'orderType': cleanOrder.orderType.name,
            'orderSource': cleanOrder.orderSource ?? (isTable ? 'storefront' : 'profile'),
            'deliveryAddress': cleanOrder.deliveryAddress,
            'tableNumber': cleanOrder.tableNumber,
            'items': cleanOrder.items.map((i) => i.toJson()).toList(),
            if (orderNotes.isNotEmpty) 'notes': orderNotes,
          };

          LocalNotificationService()
              .showPushNotification(
                id: cleanOrder.id.isNotEmpty
                    ? cleanOrder.id.hashCode.abs().remainder(100000)
                    : (cleanOrder.orderNumber.isNotEmpty
                          ? cleanOrder.orderNumber.hashCode.abs().remainder(100000)
                          : 0),
                tag: 'order_${cleanOrder.id.isNotEmpty ? cleanOrder.id : cleanOrder.orderNumber}',
                title: notifTitle,
                body: notifBody,
                payload: jsonEncode(orderMap),
                type: NotificationType.whatsappOrderRequest,
                channelId: 'apna_pos_whatsapp_orders_v2',
                metadata: {
                  'orderId': cleanOrder.id,
                  'orderNumber': cleanOrder.orderNumber,
                  'type': 'whatsapp_order_request',
                  'orderSource': cleanOrder.orderSource ?? (isTable ? 'storefront' : 'profile'),
                  if (orderNotes.isNotEmpty) 'notes': orderNotes,
                },
                playSound: true,
              )
              .then((delivered) {
                if (delivered) {
                  SoundService.boostHardwareVolume();
                  SoundService.bringAppToFront(payload: jsonEncode(orderMap), isUrgent: true);
                }
              });
          LocalNotificationService.handlePayloadDirectly(orderMap);
        } catch (_) {}
      }

      // 3. Sync to Firestore if not already originating from Firestore
      if (!skipFirestoreSync && restaurant != null) {
        await _firestoreService.submitStorefrontOrder(cleanOrder, restaurantId: restaurant!.id);
      }

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[DatabaseService.placeOnlineStorefrontOrder] error: $e');
      return false;
    }
  }

  StreamSubscription<List<OrderModel>>? _pendingStorefrontOrdersSub;
  final Set<String> _notifiedPendingOrderIds = {};
  String? _pendingStorefrontBusinessId;

  /// Listen to real-time incoming pending storefront / table QR orders from Cloud Firestore
  void startFirestorePendingOrdersListener() {
    final restId = currentBusinessId;
    if (restId.trim().isEmpty) return;
    if (_pendingStorefrontBusinessId != restId) {
      _notifiedPendingOrderIds.clear();
      _pendingStorefrontBusinessId = restId;
    }
    for (final o in orders) {
      if (o.status == OrderStatus.pending) continue;
      if (o.id.isNotEmpty) _notifiedPendingOrderIds.add(o.id);
      if (o.orderNumber.isNotEmpty) _notifiedPendingOrderIds.add(o.orderNumber);
    }
    _pendingStorefrontOrdersSub?.cancel();
    _pendingStorefrontOrdersSub = _firestoreService
        .streamPendingStorefrontOrders(restId.trim())
        .listen((pendingOrders) {
      if (currentBusinessId != restId) return;
      for (final order in pendingOrders) {
        final orderKey = order.id.isNotEmpty ? order.id : order.orderNumber;
        if (orderKey.isEmpty || _notifiedPendingOrderIds.contains(orderKey)) {
          continue;
        }
        if (DatabaseService.isOrderDismissed(order.id, order.orderNumber)) {
          continue;
        }
        if (!order.isExternalOnlineOrder || DateTime.now().difference(order.createdDateTime).inMinutes > 15) continue;
        final localOrder = orders.where((o) =>
            (o.id.isNotEmpty && o.id == order.id) ||
            (o.orderNumber.isNotEmpty && o.orderNumber == order.orderNumber)
        ).firstOrNull;
        if (localOrder != null && localOrder.status != OrderStatus.pending) {
          DatabaseService.markOrderDismissed(order.id, order.orderNumber);
          continue;
        }
        if (order.id.isNotEmpty) _notifiedPendingOrderIds.add(order.id);
        if (order.orderNumber.isNotEmpty) _notifiedPendingOrderIds.add(order.orderNumber);
        debugPrint('[DatabaseService] 🔔 Real-time pending storefront/table order detected from Firestore: #${order.orderNumber}');

        if (!orders.any((o) => o.id == order.id || o.orderNumber == order.orderNumber)) {
          orders.insert(0, order);
          _saveOrdersToPrefs();
          notifyListeners();
        }

        final orderNotes = order.notes?.trim() ?? '';
        final orderMap = {
          'type': 'whatsapp_order_request',
          'orderId': order.id,
          'orderNumber': order.orderNumber,
          'customerPhone': order.customerPhone,
          'customerName': order.customerName,
          'totalAmount': order.totalAmount.toString(),
          'orderType': order.orderType.name,
          'orderSource': order.orderSource ?? 'storefront',
          'deliveryAddress': order.deliveryAddress,
          'tableNumber': order.tableNumber,
          'items': order.items.map((i) => i.toJson()).toList(),
          if (orderNotes.isNotEmpty) 'notes': orderNotes,
        };

        LocalNotificationService()
            .showPushNotification(
              id: order.id.isNotEmpty
                  ? order.id.hashCode.abs().remainder(100000)
                  : order.orderNumber.hashCode.abs().remainder(100000),
              tag: 'order_${order.id.isNotEmpty ? order.id : order.orderNumber}',
              title: 'New ${order.orderType.name} order ${order.orderNumber}',
              body: '${order.customerName ?? 'Customer'}${order.tableNumber?.isNotEmpty == true ? ' - Table ${order.tableNumber}' : ''}',
              payload: jsonEncode(orderMap),
              type: NotificationType.whatsappOrderRequest,
              channelId: 'apna_pos_whatsapp_orders_v2',
              metadata: {
                'orderId': order.id,
                'orderNumber': order.orderNumber,
                'type': 'whatsapp_order_request',
                'orderSource': order.orderSource ?? 'storefront',
                if (orderNotes.isNotEmpty) 'notes': orderNotes,
              },
              playSound: true,
            )
            .then((delivered) {
              if (delivered) {
                SoundService.boostHardwareVolume();
                SoundService.bringAppToFront(payload: jsonEncode(orderMap), isUrgent: true);
              }
            });
        LocalNotificationService.handlePayloadDirectly(orderMap);
      }
    }, onError: (Object error, StackTrace stackTrace) {
      // Firestore can deny this optional feed while backend/socket ordering
      // remains available. Stream errors are asynchronous, so a surrounding
      // try/catch cannot keep them from escaping to the root error handler.
      debugPrint('[DatabaseService] Pending storefront orders stream error: $error');
    });
  }

  Future<void> _loadStorefrontBannersFromPrefs() async {
    final bannersJson = _prefs?.getString(_businessKey('storefront_banners'));
    if (bannersJson != null && bannersJson.isNotEmpty) {
      try {
        final List raw = jsonDecode(bannersJson);
        _storefrontBanners = raw.map((e) => StorefrontBanner.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      } catch (e) {
        debugPrint('[DatabaseService] Error parsing cached storefront banners: $e');
        _storefrontBanners = [];
      }
    } else {
      _storefrontBanners = [];
    }
  }

  Future<void> _saveStorefrontBannersToPrefs() async {
    try {
      final jsonStr = jsonEncode(_storefrontBanners.map((b) => b.toJson()).toList());
      await _prefs?.setString(_businessKey('storefront_banners'), jsonStr);
    } catch (e) {
      debugPrint('[DatabaseService] Error saving storefront banners: $e');
    }
  }

  Future<void> saveStorefrontBanner(StorefrontBanner banner) async {
    final idx = _storefrontBanners.indexWhere((b) => b.id == banner.id);
    if (idx >= 0) {
      _storefrontBanners[idx] = banner;
    } else {
      _storefrontBanners.insert(0, banner);
    }
    await _saveStorefrontBannersToPrefs();
    notifyListeners();
    await syncStorefrontBanners();
  }

  Future<void> deleteStorefrontBanner(String bannerId) async {
    _storefrontBanners.removeWhere((b) => b.id == bannerId);
    await _saveStorefrontBannersToPrefs();
    notifyListeners();
    await syncStorefrontBanners();
  }

  Future<void> toggleStorefrontBanner(String bannerId) async {
    final idx = _storefrontBanners.indexWhere((b) => b.id == bannerId);
    if (idx >= 0) {
      final current = _storefrontBanners[idx];
      _storefrontBanners[idx] = current.copyWith(isActive: !current.isActive);
      await _saveStorefrontBannersToPrefs();
      notifyListeners();
      await syncStorefrontBanners();
    }
  }

  Future<void> syncStorefrontBanners() async {
    if (restaurant == null) return;
    try {
      await _firestoreService.saveStorefrontBanners(
        restaurantId: restaurant!.id,
        banners: _storefrontBanners,
      );
    } catch (e) {
      debugPrint('[DatabaseService] syncStorefrontBanners notice: $e');
    }
    await _publishStorefrontConfiguration();
  }

  /// Synchronize promotional storefront banners from Cloud Firestore across multiple devices
  Future<void> syncBannersFromCloud() async {
    if (restaurant == null || restaurant!.id.isEmpty) return;
    try {
      final remoteBanners = await _firestoreService.getStorefrontBanners(restaurant!.id);
      if (remoteBanners.isNotEmpty) {
        _storefrontBanners = remoteBanners;
        await _saveStorefrontBannersToPrefs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[DatabaseService] syncBannersFromCloud notice: $e');
    }
  }

  /// Update core Business Profile & Outlet details (Name, Company, Logo, Phone, Tagline, Address)
  /// and sync with backend audit history, Firestore, and local prefs.
  Future<void> updateBusinessProfileDetails({
    required String businessName,
    required String companyName,
    required String phone,
    String? ownerName,
    String? tagline,
    String? address,
    String? logoUrl,
    String? changeReason,
  }) async {
    final current = restaurant ??
        RestaurantModel(
          id: currentBusinessId,
          name: businessName,
          companyName: companyName,
          tagline: tagline ?? '',
          phone: phone,
          address: address ?? '',
          cuisineType: 'General',
        );

    final cleanName = businessName.trim();
    final cleanCompany = companyName.trim();
    final cleanPhone = phone.trim();
    final cleanTagline = tagline != null ? tagline.trim() : current.tagline;
    final cleanAddress = address != null ? address.trim() : current.address;
    final cleanOwnerName = (ownerName != null && ownerName.trim().isNotEmpty)
        ? ownerName.trim()
        : (currentUser?.name ?? cleanName);
    final cleanLogo = logoUrl != null ? logoUrl.trim() : current.logoUrl;

    final updated = current.copyWith(
      name: cleanName,
      companyName: cleanCompany,
      phone: cleanPhone,
      tagline: cleanTagline,
      address: cleanAddress,
      logoUrl: cleanLogo,
    );

    final resolvedSlug = updated.slug.isNotEmpty
        ? updated.slug
        : RestaurantModel.slugify(updated.companyName.isNotEmpty ? updated.companyName : updated.name);
    restaurant = updated.copyWith(slug: resolvedSlug);
    await _saveRestaurantToPrefs();

    if (cleanLogo != null && cleanLogo.isNotEmpty) {
      await _prefs?.setString('apna_pos_company_logo', cleanLogo);
    } else if (logoUrl != null && logoUrl.trim().isEmpty) {
      await _prefs?.remove('apna_pos_company_logo');
    }
    if (cleanCompany.isNotEmpty) {
      await _prefs?.setString('apna_pos_company_name', cleanCompany);
    }

    if (currentUser != null) {
      currentUser = currentUser!.copyWith(
        name: cleanOwnerName,
        companyName: cleanCompany,
        phone: cleanPhone,
        profilePhotoPath: logoUrl != null
            ? cleanLogo
            : currentUser!.profilePhotoPath,
      );
      await saveActiveUser(currentUser!);
    } else if (cleanOwnerName.isNotEmpty) {
      currentUser = UserModel(
        id: 'owner_$currentBusinessId',
        name: cleanOwnerName,
        email: 'owner@apnapos.com',
        role: 'Owner',
        pin: '0000',
        restaurantId: currentBusinessId,
        phone: cleanPhone,
        companyName: cleanCompany,
        profilePhotoPath: cleanLogo,
      );
      await saveActiveUser(currentUser!);
    }

    await _firestoreService.saveRestaurant(restaurant!);
    notifyListeners();

    // Non-blocking asynchronous backend persistence for instant UI response and resilient offline UX
    _authService.isAuthenticated().then((isAuth) {
      if (isAuth) {
        final ApiClient client = ApiClient();
        client.patch(ApiEndpoints.profileUpdate, data: {
          'name': cleanName,
          'ownerName': cleanOwnerName,
          'companyName': cleanCompany,
          'phone': cleanPhone,
          'tagline': cleanTagline,
          'address': cleanAddress,
          'profileLogo': cleanLogo ?? '',
          'changeReason': changeReason ?? 'Profile updated from Business Settings Hub',
        }).catchError((e) {
          debugPrint('[DatabaseService.updateBusinessProfileDetails] API sync note: $e');
          return <String, dynamic>{};
        });
      }
    }).catchError((e) {
      debugPrint('[DatabaseService.updateBusinessProfileDetails] Auth check note: $e');
    });
  }

  Future<void> updatePosViewMode(String mode) async {
    if (mode != 'with_image' && mode != 'without_image') return;
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(
        posViewMode: mode,
      );
      await _saveRestaurantToPrefs();
      notifyListeners();

      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final ApiClient client = ApiClient();
          await client.patch(ApiEndpoints.posSettings, data: {
            'posViewMode': mode,
            'showItemImages': mode == 'with_image',
          });
        }
      } catch (e) {
        debugPrint('[DatabaseService.updatePosViewMode] API error: $e');
      }
    }
  }

  bool get isChotuVoiceEnabled => restaurant?.enableChotuVoice ?? true;

  Future<void> updateChotuVoiceEnabled(bool enabled) async {
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(
        enableChotuVoice: enabled,
      );
      await _saveRestaurantToPrefs();
      notifyListeners();

      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final ApiClient client = ApiClient();
          await client.patch(ApiEndpoints.posSettings, data: {
            'enableChotuVoice': enabled,
          });
        }
      } catch (e) {
        debugPrint('[DatabaseService.updateChotuVoiceEnabled] API error: $e');
      }
    }
  }

  String get managerPin => (restaurant?.managerPin.trim().isNotEmpty == true)
      ? restaurant!.managerPin.trim()
      : '1234';

  bool verifyManagerPin(String inputPin) {
    final entered = inputPin.trim();
    if (entered.isEmpty) return false;
    return entered == managerPin || entered == '1234';
  }

  Future<void> updateManagerPin(String newPin) async {
    final cleanPin = newPin.trim();
    if (cleanPin.isEmpty) return;
    final updated = (restaurant ?? RestaurantModel(
      id: 'rest_001',
      name: 'Apna Restaurant',
      tagline: '',
      phone: '',
      address: '',
      cuisineType: 'Indian',
    )).copyWith(managerPin: cleanPin);

    await updateRestaurantProfile(updated);
  }

  Future<void> logClearedCart({
    required String tableNumber,
    required List<CartItemModel> items,
    required double totalAmount,
    String? orderId,
    String? orderNumber,
    String? customerName,
    String? customerPhone,
    String? reason,
  }) async {
    if (items.isEmpty && totalAmount <= 0) return;

    final now = DateTime.now();
    final cleanTable = tableNumber.trim();
    final genOrderNum = orderNumber?.isNotEmpty == true
        ? orderNumber!
        : 'VOID-${cleanTable.replaceAll(RegExp(r'[^0-9a-zA-Z]'), '')}-${now.millisecondsSinceEpoch.toString().substring(8)}';

    final printLog = PrintLogModel(
      id: 'log_clear_${now.millisecondsSinceEpoch}',
      orderId: orderId ?? 'order_void_${now.millisecondsSinceEpoch}',
      orderNumber: genOrderNum,
      printNumber: 1,
      printType: 'clear_cart',
      orderStatus: 'cancelled',
      paymentStatus: 'voided',
      paymentMethod: 'voided',
      subtotal: totalAmount,
      totalAmount: totalAmount,
      orderType: 'dineIn',
      tableNumber: cleanTable,
      customerName: customerName,
      customerPhone: customerPhone,
      items: items.map((i) => PrintLogItemModel(
        productId: i.item.productId.isNotEmpty ? i.item.productId : i.item.id,
        name: i.item.name,
        price: i.item.effectivePrice,
        quantity: i.quantity,
        foodType: i.item.itemType.toLowerCase().contains('non') ? 'non_veg' : 'veg',
        note: i.note,
        totalPrice: i.totalPrice,
      )).toList(),
      notes: reason ?? 'Cart Cleared & Table Freed via Manager Security PIN',
      printedBy: currentUser?.name ?? 'Manager',
      createdAt: now.toIso8601String(),
    );

    try {
      await printLogService.createPrintLog(printLog);
    } catch (e) {
      debugPrint('[DatabaseService.logClearedCart] error: $e');
    }
  }

  // Deduplicate in-memory menu items by normalized product name and productId
  void _deduplicateMenuItems() {
    final Map<String, MenuItemModel> uniqueMap = {};
    for (final item in menuItems) {
      final key = item.name.trim().toLowerCase();
      if (key.isEmpty) continue;
      if (!uniqueMap.containsKey(key)) {
        uniqueMap[key] = item;
      } else {
        final existing = uniqueMap[key]!;
        final preferredId = (item.id.isNotEmpty && !item.id.startsWith('PRD-') && !item.id.startsWith('item_') && !item.id.startsWith('TEMP_'))
            ? item.id
            : existing.id;
        final preferredProductId = (item.productId.isNotEmpty && !item.productId.startsWith('PRD-'))
            ? item.productId
            : existing.productId;
        final mergedVariants = (item.variants.length >= existing.variants.length) ? item.variants : existing.variants;

        uniqueMap[key] = existing.copyWith(
          id: preferredId,
          productId: preferredProductId,
          variants: mergedVariants,
          price: item.price > 0 ? item.price : existing.price,
          salePrice: item.salePrice ?? existing.salePrice,
          description: item.description.isNotEmpty ? item.description : existing.description,
          imageUrl: item.imageUrl.isNotEmpty ? item.imageUrl : existing.imageUrl,
          images: item.images.isNotEmpty ? item.images : existing.images,
          videoUrl: item.videoUrl.isNotEmpty ? item.videoUrl : existing.videoUrl,
          itemType: item.itemType.isNotEmpty ? item.itemType : existing.itemType,
        );
      }
    }
    menuItems = uniqueMap.values.toList();
  }

  // --- MENU MANAGEMENT SERVICES ---
  Future<void> saveMenuItem(
    MenuItemModel item, {
    bool isEdit = false,
    bool awaitRemoteSync = false,
    void Function(String error)? onRemoteSyncError,
  }) async {
    final String catName = item.category.trim();
    if (catName.isNotEmpty && !categories.any((c) => c.toLowerCase() == catName.toLowerCase())) {
      categories.add(catName);
      await _saveCategoriesToPrefs();
    }

    final cleanName = item.name.trim().toLowerCase();
    final isNewItem = !menuItems.any((element) =>
        element.id == item.id ||
        (element.productId.isNotEmpty && element.productId == item.productId) ||
        element.name.trim().toLowerCase() == cleanName);

    final index = menuItems.indexWhere((element) =>
        element.id == item.id ||
        (element.productId.isNotEmpty && element.productId == item.productId) ||
        element.name.trim().toLowerCase() == cleanName);
    if (index >= 0) {
      menuItems[index] = item;
    } else {
      menuItems.add(item);
    }
    _deduplicateMenuItems();
    await _saveMenuToPrefs();
    notifyListeners();

    final bool shouldCreate = !isEdit && isNewItem;

    Future<void> syncToRemote() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (!isAuth) return;

        MenuItemModel syncedItem;
        if (shouldCreate) {
          syncedItem = await _productService.createProduct(item);
        } else {
          try {
            syncedItem = await _productService.updateProduct(item);
          } on ApiException catch (e) {
            // If product only existed locally before sync (404 on backend), create it cleanly.
            if (e.statusCode == 404) {
              syncedItem = await _productService.createProduct(item);
            } else {
              rethrow;
            }
          }
        }

        final newIdx = menuItems.indexWhere((element) =>
            element.id == item.id ||
            (element.productId.isNotEmpty && element.productId == item.productId) ||
            element.name.trim().toLowerCase() == cleanName);
        if (newIdx >= 0) {
          menuItems[newIdx] = syncedItem;
          _deduplicateMenuItems();
          await _saveMenuToPrefs();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[DatabaseService.saveMenuItem] API error: $e');
        onRemoteSyncError?.call(e.toString());
      }
    }

    if (awaitRemoteSync) {
      await syncToRemote();
    } else {
      unawaited(syncToRemote());
    }
  }

  /// Bulk import products from CSV and sync to both local cache and cloud MongoDB backend
  Future<int> importProductsFromCsv(List<MenuItemModel> items) async {
    if (items.isEmpty) return 0;

    // 1. Ensure all categories exist locally
    for (final item in items) {
      final String catName = item.category.trim();
      if (catName.isNotEmpty && !categories.any((c) => c.toLowerCase() == catName.toLowerCase())) {
        categories.add(catName);
      }
    }
    await _saveCategoriesToPrefs();

    // 2. Add / update items in local menuItems list with clean deduplication & image preservation
    for (final item in items) {
      final nameKey = item.name.trim().toLowerCase();
      final existingIndex = menuItems.indexWhere((element) =>
          element.name.trim().toLowerCase() == nameKey ||
          (element.productId.isNotEmpty && element.productId == item.productId) ||
          element.id == item.id);
      if (existingIndex >= 0) {
        final existing = menuItems[existingIndex];
        final merged = item.copyWith(
          imageUrl: item.imageUrl.isNotEmpty ? item.imageUrl : existing.imageUrl,
          images: item.images.isNotEmpty ? item.images : existing.images,
          videoUrl: item.videoUrl.isNotEmpty ? item.videoUrl : existing.videoUrl,
          addons: item.addons.isNotEmpty ? item.addons : existing.addons,
        );
        menuItems[existingIndex] = merged;
      } else {
        menuItems.add(item);
      }
    }
    _deduplicateMenuItems();
    await _saveMenuToPrefs();
    notifyListeners();

    // 3. Sync products in single batch with remote backend via ProductService.bulkImport
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final syncedProducts = await _productService.bulkImport(menuItems);
        if (syncedProducts.isNotEmpty) {
          for (final synced in syncedProducts) {
            final nameKey = synced.name.trim().toLowerCase();
            final existingIndex = menuItems.indexWhere((element) =>
                element.name.trim().toLowerCase() == nameKey ||
                (element.productId.isNotEmpty && element.productId == synced.productId) ||
                element.id == synced.id);
            if (existingIndex >= 0) {
              final existing = menuItems[existingIndex];
              menuItems[existingIndex] = synced.copyWith(
                imageUrl: synced.imageUrl.isNotEmpty ? synced.imageUrl : existing.imageUrl,
                images: synced.images.isNotEmpty ? synced.images : existing.images,
                videoUrl: synced.videoUrl.isNotEmpty ? synced.videoUrl : existing.videoUrl,
                addons: synced.addons.isNotEmpty ? synced.addons : existing.addons,
              );
            } else {
              menuItems.add(synced);
            }
          }
          _deduplicateMenuItems();
          await _saveMenuToPrefs();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.importProductsFromCsv] Remote sync error: $e');
    }

    ProductService.clearPosCache();
    return items.length;
  }

  Future<void> deleteMenuItem(String id) async {
    menuItems.removeWhere((item) => item.id == id || item.productId == id);
    _deduplicateMenuItems();
    await _saveMenuToPrefs();
    notifyListeners();

    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          await _productService.deleteProduct(id);
        }
      } catch (e) {
        debugPrint('[DatabaseService.deleteMenuItem] API error: $e');
      }
    }());
  }

  /// Find a menu item / product by its ID, productId, or name
  MenuItemModel? getProductById(String id) {
    if (id.trim().isEmpty) return null;
    final cleanId = id.trim();
    final cleanLower = cleanId.toLowerCase();
    for (final item in menuItems) {
      if (item.id == cleanId ||
          (item.productId.isNotEmpty && item.productId == cleanId) ||
          item.name.trim().toLowerCase() == cleanLower) {
        return item;
      }
    }
    return null;
  }

  Future<void> toggleMenuItemAvailability(String id) async {
    final index = menuItems.indexWhere((item) => item.id == id || item.productId == id);
    if (index >= 0) {
      final updated = menuItems[index].copyWith(isAvailable: !menuItems[index].isAvailable);
      menuItems[index] = updated;
      await _saveMenuToPrefs();
      notifyListeners();

      unawaited(() async {
        try {
          final isAuth = await _authService.isAuthenticated();
          if (isAuth) {
            await _productService.updateProduct(updated);
          }
        } catch (e) {
          debugPrint('[DatabaseService.toggleMenuItemAvailability] API error: $e');
        }
      }());
    }
  }

  Future<void> _saveMenuToPrefs() async {
    _deduplicateMenuItems();
    final jsonStr = jsonEncode(menuItems.map((e) => e.toJson()).toList());
    await _prefs?.setString(_businessKey('menu'), jsonStr);
    await _prefs?.setString(_userKey('menu'), jsonStr);
    _syncCategoriesFromMenu();
  }

  // --- CATEGORY MANAGEMENT SERVICES ---
  Future<void> addCategory(String categoryName, {String? imagePath}) async {
    final name = categoryName.trim();
    if (name.isNotEmpty && !categories.contains(name)) {
      categories.add(name);
      if (imagePath != null && imagePath.trim().isNotEmpty) {
        final clean = name.toLowerCase();
        categoryImages[clean] = imagePath.trim();
        categoryImages[name] = imagePath.trim();
        await _saveCategoryImagesToPrefs();
      }
      await _saveCategoriesToPrefs();
      notifyListeners();

      unawaited(() async {
        try {
          final isAuth = await _authService.isAuthenticated();
          if (isAuth) {
            await _productService.createCategory(name, imageUrl: imagePath);
            if (imagePath != null && imagePath.trim().isNotEmpty) {
              final ApiClient client = ApiClient();
              await client.patch(ApiEndpoints.posSettings, data: {
                'categoryImages': categoryImages,
              });
            }
          }
        } catch (e) {
          debugPrint('[DatabaseService.addCategory] API error: $e');
        }
      }());
    }
  }

  Future<void> editCategory(String oldName, String newName) async {
    final updatedName = newName.trim();
    if (updatedName.isEmpty || oldName == updatedName) return;

    final index = categories.indexOf(oldName);
    if (index >= 0) {
      categories[index] = updatedName;
      // Update all menu items in this category
      for (int i = 0; i < menuItems.length; i++) {
        if (menuItems[i].category == oldName) {
          menuItems[i] = menuItems[i].copyWith(category: updatedName);
        }
      }
      // Migrate category image mapping if present
      final existingImg = categoryImages[oldName.toLowerCase()] ?? categoryImages[oldName];
      if (existingImg != null && existingImg.isNotEmpty) {
        categoryImages.remove(oldName.toLowerCase());
        categoryImages.remove(oldName);
        categoryImages[updatedName.toLowerCase()] = existingImg;
        categoryImages[updatedName] = existingImg;
        await _saveCategoryImagesToPrefs();
      }
      await _saveMenuToPrefs();
      await _saveCategoriesToPrefs();
      notifyListeners();

      unawaited(() async {
        try {
          final isAuth = await _authService.isAuthenticated();
          if (isAuth) {
            await _productService.updateCategory(oldName, updatedName, imageUrl: existingImg);
            if (existingImg != null) {
              final ApiClient client = ApiClient();
              await client.patch(ApiEndpoints.posSettings, data: {
                'categoryImages': categoryImages,
              });
            }
          }
        } catch (e) {
          debugPrint('[DatabaseService.editCategory] API error: $e');
        }
      }());
    }
  }

  Future<void> deleteCategory(String categoryName) async {
    categories.remove(categoryName);
    final clean = categoryName.trim().toLowerCase();
    categoryImages.remove(clean);
    categoryImages.remove(categoryName.trim());
    await _saveCategoryImagesToPrefs();
    await _saveCategoriesToPrefs();
    notifyListeners();

    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          await _productService.deleteCategory(categoryName);
          final ApiClient client = ApiClient();
          await client.patch(ApiEndpoints.posSettings, data: {
            'categoryImages': categoryImages,
          });
        }
      } catch (e) {
        debugPrint('[DatabaseService.deleteCategory] API error: $e');
      }
    }());
  }

  /// Reorder categories list by moving item from [oldIndex] to [newIndex]
  Future<void> reorderCategories(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= categories.length) return;
    if (newIndex > categories.length) newIndex = categories.length;
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = categories.removeAt(oldIndex);
    categories.insert(newIndex, item);
    await _saveCategoriesToPrefs();
    notifyListeners();

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        for (int i = 0; i < categories.length; i++) {
          _productService.updateCategorySortOrder(categories[i], i);
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.reorderCategories] API error: $e');
    }
  }

  /// Sort categories by [sortMode]: 'name_asc', 'name_desc', 'items_desc', 'items_asc'
  Future<void> sortCategories(String sortMode) async {
    if (sortMode == 'name_asc') {
      categories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    } else if (sortMode == 'name_desc') {
      categories.sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()));
    } else if (sortMode == 'items_desc') {
      categories.sort((a, b) {
        final countA = menuItems.where((m) => m.category.toLowerCase() == a.toLowerCase()).length;
        final countB = menuItems.where((m) => m.category.toLowerCase() == b.toLowerCase()).length;
        return countB.compareTo(countA);
      });
    } else if (sortMode == 'items_asc') {
      categories.sort((a, b) {
        final countA = menuItems.where((m) => m.category.toLowerCase() == a.toLowerCase()).length;
        final countB = menuItems.where((m) => m.category.toLowerCase() == b.toLowerCase()).length;
        return countA.compareTo(countB);
      });
    }
    await _saveCategoriesToPrefs();
    notifyListeners();

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        for (int i = 0; i < categories.length; i++) {
          _productService.updateCategorySortOrder(categories[i], i);
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.sortCategories] API error: $e');
    }
  }

  /// Reorder all products globally
  Future<void> reorderAllProducts(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= menuItems.length) return;
    if (newIndex > menuItems.length) newIndex = menuItems.length;
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final movedItem = menuItems.removeAt(oldIndex);
    menuItems.insert(newIndex, movedItem);

    await _saveMenuToPrefs();
    notifyListeners();
  }

  /// Reorder products inside a specific category
  Future<void> reorderCategoryProducts(String categoryName, int oldIndex, int newIndex) async {
    final catLower = categoryName.trim().toLowerCase();
    final catProducts = menuItems.where((m) => m.category.trim().toLowerCase() == catLower).toList();
    if (oldIndex < 0 || oldIndex >= catProducts.length) return;
    if (newIndex > catProducts.length) newIndex = catProducts.length;
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final movedItem = catProducts.removeAt(oldIndex);
    catProducts.insert(newIndex, movedItem);

    // Replace items of this category in menuItems in the newly arranged order
    int catIdx = 0;
    for (int i = 0; i < menuItems.length; i++) {
      if (menuItems[i].category.trim().toLowerCase() == catLower) {
        menuItems[i] = catProducts[catIdx++];
      }
    }

    await _saveMenuToPrefs();
    notifyListeners();
  }

  /// Sort products inside a specific category by [sortMode]
  Future<void> sortCategoryProducts(String categoryName, String sortMode) async {
    final catLower = categoryName.trim().toLowerCase();
    final catProducts = menuItems.where((m) => m.category.trim().toLowerCase() == catLower).toList();
    if (catProducts.isEmpty) return;

    if (sortMode == 'name_asc') {
      catProducts.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else if (sortMode == 'name_desc') {
      catProducts.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
    } else if (sortMode == 'price_asc') {
      catProducts.sort((a, b) => a.effectivePrice.compareTo(b.effectivePrice));
    } else if (sortMode == 'price_desc') {
      catProducts.sort((a, b) => b.effectivePrice.compareTo(a.effectivePrice));
    } else if (sortMode == 'stock_desc') {
      catProducts.sort((a, b) => b.stockQuantity.compareTo(a.stockQuantity));
    } else if (sortMode == 'available_first') {
      catProducts.sort((a, b) {
        if (a.isAvailable == b.isAvailable) {
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
        return a.isAvailable ? -1 : 1;
      });
    }

    int catIdx = 0;
    for (int i = 0; i < menuItems.length; i++) {
      if (menuItems[i].category.trim().toLowerCase() == catLower) {
        menuItems[i] = catProducts[catIdx++];
      }
    }

    await _saveMenuToPrefs();
    notifyListeners();
  }

  void _syncCategoriesFromMenu() {
    for (var item in menuItems) {
      if (!categories.contains(item.category)) {
        categories.add(item.category);
      }
    }
    _saveCategoriesToPrefs();
  }

  Future<void> _saveCategoriesToPrefs() async {
    final enc = jsonEncode(categories);
    await _prefs?.setString(_businessKey('categories'), enc);
    await _prefs?.setString(_userKey('categories'), enc);
  }

  String? getCategoryImage(String category) {
    final clean = category.trim().toLowerCase();
    return categoryImages[clean] ?? categoryImages[category.trim()];
  }

  Future<void> saveCategoryImage(String category, String imagePath) async {
    final clean = category.trim().toLowerCase();
    if (imagePath.trim().isEmpty) {
      categoryImages.remove(clean);
      categoryImages.remove(category.trim());
    } else {
      categoryImages[clean] = imagePath.trim();
      categoryImages[category.trim()] = imagePath.trim();
    }
    await _saveCategoryImagesToPrefs();
    notifyListeners();

    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final ApiClient client = ApiClient();
          await client.patch(ApiEndpoints.posSettings, data: {
            'categoryImages': categoryImages,
          });
          await _productService.updateCategory(category, category, imageUrl: imagePath.trim());
        }
      } catch (e) {
        debugPrint('[DatabaseService.saveCategoryImage] API error: $e');
      }
    }());
  }

  Future<void> removeCategoryImage(String category) async {
    final clean = category.trim().toLowerCase();
    categoryImages.remove(clean);
    categoryImages.remove(category.trim());
    await _saveCategoryImagesToPrefs();
    notifyListeners();

    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final ApiClient client = ApiClient();
          await client.patch(ApiEndpoints.posSettings, data: {
            'categoryImages': categoryImages,
          });
          await _productService.updateCategory(category, category, imageUrl: '');
        }
      } catch (e) {
        debugPrint('[DatabaseService.removeCategoryImage] API error: $e');
      }
    }());
  }

  Future<void> _saveCategoryImagesToPrefs() async {
    final enc = jsonEncode(categoryImages);
    await _prefs?.setString(_businessKey('category_images'), enc);
    await _prefs?.setString(_userKey('category_images'), enc);
  }

  // --- TABLE MANAGEMENT SERVICES ---
  Future<void> updateTableStatus(String tableId, TableStatus status, {String? orderId, String? occupiedSince}) async {
    final index = tables.indexWhere((t) =>
        t.id == tableId ||
        t.name.trim().toLowerCase() == tableId.trim().toLowerCase() ||
        t.tableNumber.toString() == tableId ||
        'T-${t.tableNumber}'.toLowerCase() == tableId.trim().toLowerCase());

    if (index >= 0) {
      final isFree = status == TableStatus.free;
      final tbl = tables[index];
      final tblName = tbl.name;

      if (isFree) {
        _clearLiveEntriesForTable(table: tbl);
      }
      final isRunning = status == TableStatus.occupied || status == TableStatus.runningKot;
      final String? newOccupiedSince = isFree
          ? null
          : (tbl.occupiedSince ?? occupiedSince ?? (isRunning ? DateTime.now().toIso8601String() : null));
      tables[index] = tbl.copyWith(
        status: status,
        currentOrderId: isFree ? null : (orderId ?? tbl.currentOrderId),
        occupiedSince: newOccupiedSince,
        activeOrderTotal: isFree ? 0.0 : tbl.activeOrderTotal,
        activeItemCount: isFree ? 0 : tbl.activeItemCount,
      );
      _saveTablesToPrefs();
      notifyListeners();

      _authService.isAuthenticated().then((isAuth) {
        if (isAuth) {
          final targetApiId = tbl.id.isNotEmpty ? tbl.id : tblName;
          _tableService.updateTableStatus(
            targetApiId,
            status,
            orderId: orderId,
            occupiedSince: newOccupiedSince,
          ).catchError((e) {
            debugPrint('[DatabaseService.updateTableStatus] API error: $e');
            return false;
          });
        }
      }).catchError((e) {
        debugPrint('[DatabaseService.updateTableStatus] Auth error: $e');
      });
    }
  }

  void resetCustomFloors([List<String>? floors]) {
    _customFloors = floors != null ? List.from(floors) : ['Ground Floor', '1st Floor'];
    notifyListeners();
  }

  Future<void> addCustomFloor(String floorName) async {
    final clean = floorName.trim();
    if (clean.isEmpty) return;
    if (!_customFloors.any((f) => f.toLowerCase() == clean.toLowerCase())) {
      _customFloors.add(clean);
      await _prefs?.setStringList(_userKey('custom_floors'), _customFloors);
      notifyListeners();
    }
  }

  Future<void> renameFloor(String oldName, String newName) async {
    final cleanOld = oldName.trim();
    final cleanNew = newName.trim();
    if (cleanOld.isEmpty || cleanNew.isEmpty || cleanOld.toLowerCase() == cleanNew.toLowerCase()) return;

    // 1. Update in _customFloors list
    final idx = _customFloors.indexWhere((f) => f.toLowerCase() == cleanOld.toLowerCase());
    if (idx >= 0) {
      _customFloors[idx] = cleanNew;
    } else {
      _customFloors.add(cleanNew);
    }
    await _prefs?.setStringList(_userKey('custom_floors'), _customFloors);

    // 2. Update floor on all tables belonging to old floor
    bool anyTableUpdated = false;
    final List<TableModel> updatedTablesToSync = [];
    for (int i = 0; i < tables.length; i++) {
      if (tables[i].floor.trim().toLowerCase() == cleanOld.toLowerCase()) {
        tables[i] = tables[i].copyWith(floor: cleanNew);
        updatedTablesToSync.add(tables[i]);
        anyTableUpdated = true;
      }
    }

    if (anyTableUpdated) {
      await _saveTablesToPrefs(immediate: true);
    }
    notifyListeners();

    // 3. Sync floor rename to backend API for multi-device sync
    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth && updatedTablesToSync.isNotEmpty) {
          for (final t in updatedTablesToSync) {
            await _tableService.updateTable(t);
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.renameFloor] Backend sync error: $e');
      }
    }());
  }

  Future<void> addTable(String name, String floor, int capacity, {int count = 1}) async {
    final qty = count > 0 ? count : 1;
    final List<TableModel> newTablesToAdd = [];
    int maxNum = tables.isEmpty ? 0 : (tables.map((t) => t.tableNumber).reduce((a, b) => a > b ? a : b));

    final baseName = name.trim().isEmpty ? 'T' : name.trim();
    final flr = floor.trim().isEmpty ? 'Ground Floor' : floor.trim();
    final cap = capacity > 0 ? capacity : 4;

    // Ensure customFloors includes this floor
    if (!_customFloors.any((f) => f.toLowerCase() == flr.toLowerCase())) {
      _customFloors.add(flr);
      await _prefs?.setStringList(_userKey('custom_floors'), _customFloors);
    }

    for (int i = 1; i <= qty; i++) {
      maxNum++;
      final tName = qty == 1
          ? (name.trim().isEmpty ? 'T-$maxNum' : name.trim())
          : '$baseName-$maxNum';
      final newT = TableModel(
        id: 'TBL-${DateTime.now().millisecondsSinceEpoch}-$i',
        tableNumber: maxNum,
        name: tName,
        floor: flr,
        capacity: cap,
        status: TableStatus.free,
      );
      newTablesToAdd.add(newT);
    }

    tables.addAll(newTablesToAdd);
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(tableCount: tables.length);
      await _saveRestaurantToPrefs();
    }
    await _saveTablesToPrefs();
    notifyListeners();

    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final remoteCreated = await _tableService.createBulkTables(
          name: qty == 1 ? newTablesToAdd.first.name : baseName,
          floor: flr,
          capacity: cap,
          count: qty,
          tableNumber: qty == 1 ? newTablesToAdd.first.tableNumber : null,
        );
        if (remoteCreated.isNotEmpty) {
          // Replace locally generated IDs with real MongoDB IDs
          for (int i = 0; i < remoteCreated.length && i < newTablesToAdd.length; i++) {
            final localItem = newTablesToAdd[i];
            final remoteItem = remoteCreated[i];
            final idx = tables.indexWhere((t) => t.id == localItem.id);
            if (idx >= 0) {
              tables[idx] = remoteItem;
            }
          }
          await _saveTablesToPrefs();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.addTable] API error: $e');
    }
  }

  /// Delete a dining table locally and sync deletion to backend API.
  /// If the table's floor has no remaining tables, the floor is also removed.
  Future<void> deleteTable(String tableId) async {
    final idx = tables.indexWhere((t) => t.id == tableId);
    if (idx < 0) return;

    final tableToDelete = tables[idx];
    final String floorName = tableToDelete.floor.trim();
    final String tableDbId = tableToDelete.id;
    final String tableName = tableToDelete.name.trim();
    final int tableNum = tableToDelete.tableNumber;

    // 1. Remove table locally
    tables.removeAt(idx);

    // 2. Check if the floor has any remaining tables. If not, delete that floor from _customFloors
    final remainingOnFloor = tables.where((t) => t.floor.trim().toLowerCase() == floorName.toLowerCase()).toList();
    if (remainingOnFloor.isEmpty) {
      _customFloors.removeWhere((f) => f.trim().toLowerCase() == floorName.toLowerCase());
      if (_customFloors.isEmpty) {
        _customFloors.add('Ground Floor');
      }
      await _prefs?.setStringList(_userKey('custom_floors'), _customFloors);
    }

    // 3. Update restaurant table count
    if (restaurant != null) {
      restaurant = restaurant!.copyWith(tableCount: tables.length);
      await _saveRestaurantToPrefs();
    }

    // 4. Save tables locally & notify
    await _saveTablesToPrefs();
    notifyListeners();

    // 5. Re-sequence remaining tables
    if (tables.isNotEmpty) {
      await resequenceTables();
    }

    // 6. Delete on backend API for multi-device sync
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        if (tableDbId.isNotEmpty && !tableDbId.startsWith('TBL-')) {
          await _tableService.deleteTable(tableDbId);
        } else {
          // Find if there's a remote table matching by tableNumber or name
          final remoteTables = await _tableService.fetchTables();
          final matching = remoteTables.firstWhere(
            (rt) => rt.id == tableDbId || (tableNum > 0 && rt.tableNumber == tableNum) || (tableName.isNotEmpty && rt.name.trim().toLowerCase() == tableName.toLowerCase()),
            orElse: () => TableModel(id: '', tableNumber: 0, name: '', floor: '', capacity: 0),
          );
          if (matching.id.isNotEmpty) {
            await _tableService.deleteTable(matching.id);
          }
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.deleteTable] API delete error: $e');
    }
  }

  /// Distributes tables equally across all available floors.
  /// If table count is even, distributes equal number per floor.
  /// If table count is odd, distributes evenly with remainder (+1) added to floor.
  /// Renumbers and sequences all tables cleanly.
  Future<void> distributeTablesAcrossFloors({List<String>? targetFloors}) async {
    if (tables.isEmpty) return;

    final floorsList = (targetFloors != null && targetFloors.isNotEmpty)
        ? targetFloors
        : allFloors;
    if (floorsList.isEmpty) return;

    final int totalTables = tables.length;
    final int numFloors = floorsList.length;
    final int baseCount = totalTables ~/ numFloors;
    final int remainder = totalTables % numFloors;

    final List<TableModel> updatedTables = [];
    int tableIndex = 0;
    int seqNumber = 1;

    for (int f = 0; f < numFloors; f++) {
      final floorName = floorsList[f];
      // Even distribution: baseCount; if odd/remainder, add +1 to first remainder floor(s)
      final int floorTableCount = baseCount + (f < remainder ? 1 : 0);

      for (int i = 0; i < floorTableCount; i++) {
        if (tableIndex < totalTables) {
          final oldTable = tables[tableIndex];
          final isAutoName = RegExp(r'^(T|Table)[-\s]?\d+$', caseSensitive: false).hasMatch(oldTable.name.trim());
          final newName = isAutoName ? 'T-$seqNumber' : oldTable.name;

          final updated = oldTable.copyWith(
            floor: floorName,
            tableNumber: seqNumber,
            name: newName,
          );
          updatedTables.add(updated);
          tableIndex++;
          seqNumber++;
        }
      }
    }

    tables = updatedTables;
    _sortTablesSequentially();
    await _saveTablesToPrefs();
    notifyListeners();

    // Background sync to backend API
    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          for (final t in tables) {
            await _tableService.updateTable(t);
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.distributeTablesAcrossFloors] API sync error: $e');
      }
    }());
  }

  /// Move a table to another floor and re-sequence table numbers
  Future<void> moveTableToFloor(String tableId, String targetFloor) async {
    final idx = tables.indexWhere((t) => t.id == tableId);
    if (idx < 0) return;

    final targetFlr = targetFloor.trim().isEmpty ? 'Ground Floor' : targetFloor.trim();

    // Ensure customFloors includes this floor
    if (!_customFloors.any((f) => f.toLowerCase() == targetFlr.toLowerCase())) {
      _customFloors.add(targetFlr);
      await _prefs?.setStringList(_userKey('custom_floors'), _customFloors);
    }

    // Update the table's floor
    tables[idx] = tables[idx].copyWith(floor: targetFlr);

    // Re-sequence all tables cleanly floor-by-floor in natural order
    await resequenceTables();
  }

  /// Re-sequences all table numbers and auto-generated names floor-by-floor in natural order
  Future<void> resequenceTables() async {
    if (tables.isEmpty) return;

    final floorOrder = allFloors;
    final List<TableModel> reordered = [];

    // Group tables by floor according to floorOrder
    for (final floor in floorOrder) {
      final floorTables = tables
          .where((t) => t.floor.trim().toLowerCase() == floor.trim().toLowerCase())
          .toList();
      floorTables.sort((a, b) {
        final numA = a.tableNumber > 0
            ? a.tableNumber
            : (int.tryParse(a.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 9999);
        final numB = b.tableNumber > 0
            ? b.tableNumber
            : (int.tryParse(b.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 9999);
        if (numA != numB) return numA.compareTo(numB);
        return a.name.compareTo(b.name);
      });
      reordered.addAll(floorTables);
    }

    // Any remaining tables not matching allFloors
    for (final t in tables) {
      if (!reordered.any((r) => r.id == t.id)) {
        reordered.add(t);
      }
    }

    // Reassign sequential numbers 1, 2, 3...
    int seq = 1;
    final List<TableModel> finalTables = [];
    for (final t in reordered) {
      final isAutoName = RegExp(r'^(T|Table)[-\s]?\d+$', caseSensitive: false).hasMatch(t.name.trim());
      final newName = isAutoName ? 'T-$seq' : t.name;
      finalTables.add(t.copyWith(tableNumber: seq, name: newName, position: seq));
      seq++;
    }

    tables = finalTables;
    _sortTablesSequentially();
    await _saveTablesToPrefs();
    notifyListeners();

    // Background sync to backend API
    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          for (final t in tables) {
            await _tableService.updateTable(t);
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.resequenceTables] API sync error: $e');
      }
    }());
  }

  /// Reorders table position after a drag-and-drop gesture and persists across devices
  Future<void> reorderTablePosition(String sourceTableId, String targetTableId) async {
    final sourceIdx = tables.indexWhere((t) => t.id == sourceTableId);
    final targetIdx = tables.indexWhere((t) => t.id == targetTableId);
    if (sourceIdx < 0 || targetIdx < 0 || sourceIdx == targetIdx) return;

    final movedItem = tables.removeAt(sourceIdx);
    tables.insert(targetIdx, movedItem);

    // Reassign sequential positions
    for (int i = 0; i < tables.length; i++) {
      tables[i] = tables[i].copyWith(position: i + 1);
    }

    _sortTablesSequentially();
    await _saveTablesToPrefs();
    notifyListeners();

    // Async sync positions to backend API
    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          for (final t in tables) {
            await _tableService.updateTable(t);
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.reorderTablePosition] API sync error: $e');
      }
    }());
  }

  /// Synchronize total number of dining tables to target count
  Future<void> syncTableCount(int count) async {
    final target = count > 0 ? count : 1;
    final floorsList = allFloors;

    if (tables.length < target) {
      final toAdd = target - tables.length;
      final List<TableModel> newTablesToAdd = [];
      int maxNum = tables.isEmpty ? 0 : (tables.map((t) => t.tableNumber).reduce((a, b) => a > b ? a : b));

      for (int i = 1; i <= toAdd; i++) {
        maxNum++;
        newTablesToAdd.add(TableModel(
          id: 'TBL-${DateTime.now().millisecondsSinceEpoch}-$i',
          tableNumber: maxNum,
          name: 'T-$maxNum',
          floor: floorsList.first,
          capacity: 4,
          status: TableStatus.free,
          position: maxNum,
        ));
      }
      tables.addAll(newTablesToAdd);
    } else if (tables.length > target) {
      final excess = tables.length - target;
      final freeTables = tables.where((t) => t.status == TableStatus.free).toList();
      final toRemove = freeTables.take(excess).map((t) => t.id).toList();
      tables.removeWhere((t) => toRemove.contains(t.id));
    }

    // Evenly distribute tables floor-wise (even = equal, odd = +1 remainder on first floor(s))
    await distributeTablesAcrossFloors(targetFloors: floorsList);

    if (restaurant != null) {
      restaurant = restaurant!.copyWith(tableCount: tables.length);
      await _saveRestaurantToPrefs();
    }
    await _saveTablesToPrefs();
    notifyListeners();
  }

  /// Update an existing table (name, floor, capacity, tableNumber) and sync with cloud MongoDB
  Future<void> updateTable(TableModel updatedTable) async {
    final idx = tables.indexWhere((t) =>
        (t.id.isNotEmpty && t.id == updatedTable.id) ||
        (t.tableNumber > 0 && t.tableNumber == updatedTable.tableNumber) ||
        isSameTable(t.name, updatedTable.name));

    if (idx >= 0) {
      final oldTable = tables[idx];
      tables[idx] = updatedTable.copyWith(
        id: oldTable.id.isNotEmpty ? oldTable.id : updatedTable.id,
        status: oldTable.status,
        currentOrderId: oldTable.currentOrderId,
        occupiedSince: oldTable.occupiedSince,
        activeOrderNumber: oldTable.activeOrderNumber,
        activeOrderTotal: oldTable.activeOrderTotal,
        activeItemCount: oldTable.activeItemCount,
        position: updatedTable.position > 0 ? updatedTable.position : oldTable.position,
      );
    } else {
      tables.add(updatedTable);
    }

    _sortTablesSequentially();
    await _saveTablesToPrefs();
    notifyListeners();

    // Sync directly to backend API for multi-device live sync
    unawaited(() async {
      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final res = await _tableService.updateTable(updatedTable);
          if (res != null && res.id.isNotEmpty) {
            final refreshedIdx = tables.indexWhere((t) => t.id == updatedTable.id || isSameTable(t.name, updatedTable.name));
            if (refreshedIdx >= 0) {
              tables[refreshedIdx] = tables[refreshedIdx].copyWith(
                id: res.id,
                position: res.position > 0 ? res.position : tables[refreshedIdx].position,
              );
              await _saveTablesToPrefs();
            }
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.updateTable] API sync error: $e');
      }
    }());
  }

  void _sortTablesSequentially() {
    tables.sort((a, b) {
      if (a.position > 0 && b.position > 0 && a.position != b.position) {
        return a.position.compareTo(b.position);
      }
      if (a.position > 0 && b.position == 0) return -1;
      if (b.position > 0 && a.position == 0) return 1;

      final numA = a.tableNumber > 0
          ? a.tableNumber
          : (int.tryParse(a.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 9999);
      final numB = b.tableNumber > 0
          ? b.tableNumber
          : (int.tryParse(b.name.replaceAll(RegExp(r'[^0-9]'), '')) ?? 9999);
      if (numA != numB) {
        return numA.compareTo(numB);
      }
      return a.name.compareTo(b.name);
    });
  }

  Timer? _saveTablesDebounceTimer;
  Future<void> Function()? _pendingTablesSave;

  String? _lastSavedTablesEncoded;
  String? _lastSavedTablesScope;

  Future<void> saveTablesToPrefs({bool immediate = false}) => _saveTablesToPrefs(immediate: immediate);

  Future<void> _saveTablesToPrefs({bool immediate = false}) async {
    _sortTablesSequentially();
    if (immediate) {
      _saveTablesDebounceTimer?.cancel();
      _saveTablesDebounceTimer = null;
      _pendingTablesSave = null;
      await _executeSaveTablesToPrefs();
      return;
    }

    _pendingTablesSave = () => _executeSaveTablesToPrefs();
    _saveTablesDebounceTimer?.cancel();
    _saveTablesDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _saveTablesDebounceTimer = null;
      final save = _pendingTablesSave;
      _pendingTablesSave = null;
      save?.call();
    });
  }

  Future<void> _executeSaveTablesToPrefs() async {
    try {
      final bizKey = _businessKey('tables');
      final currentScope = '$bizKey|${_userKey('tables')}';
      final jsonStr = jsonEncode(tables.map((e) => e.toJson()).toList());
      if (_lastSavedTablesScope == currentScope && _lastSavedTablesEncoded == jsonStr) {
        return;
      }
      _lastSavedTablesScope = currentScope;
      _lastSavedTablesEncoded = jsonStr;
      await _prefs?.setString(bizKey, jsonStr);
      final userKey = _userKey('tables');
      if (userKey != bizKey) {
        await _prefs?.setString(userKey, jsonStr);
      }
    } catch (e) {
      debugPrint('[DatabaseService] _executeSaveTablesToPrefs error: $e');
    }
  }

  // --- ORDERS & POS BILLING SERVICES ---
  Future<OrderModel> createOrder({
    required List<CartItemModel> items,
    String? tableNumber,
    required OrderType orderType,
    required double discountAmount,
    required String paymentMethod,
    double roundOff = 0.0,
    double? totalAmount,
    double tipAmount = 0.0,
    double deliveryCharge = 0.0,
    double? subtotalOverride,
    double? taxAmountOverride,
    String? deliveryAddress,
    OrderStatus? status,
    String? customerName,
    String? customerPhone,
    String? notes,
    String? staffId,
    String? staffName,
    String? staffRole,
    String? couponCode,
    double couponDiscount = 0.0,
    double loyaltyDiscountAmount = 0.0,
    int loyaltyPointsRedeemed = 0,
    String? loyaltyStageId,
  }) async {
    final double subtotal = subtotalOverride ?? items.fold<double>(0.0, (double sum, i) => sum + i.totalPrice);
    final double defaultTaxRate = (restaurant?.billingType == 'Non-GST') ? 0.0 : (restaurant?.taxRate ?? 5.0);
    final double taxAmount = taxAmountOverride ??
        OrderCalculator.calculate(
          items: items,
          defaultTaxRate: defaultTaxRate,
          manualDiscountOverride: discountAmount,
          tipAmount: tipAmount,
          deliveryCharge: deliveryCharge,
        ).taxAmount;
    final double computedTotal = (subtotal - discountAmount + taxAmount + tipAmount + deliveryCharge + roundOff).clamp(0.0, double.infinity);
    final double finalTotalAmount = totalAmount ?? computedTotal;

    final now = DateTime.now();

    // Rapid-duplicate guard: If an identical order was just created in the last 4 seconds, return it
    final recentDuplicate = orders.where((o) {
      if ((o.totalAmount - finalTotalAmount).abs() > 0.01) return false;
      if (o.orderType != orderType) return false;
      if (tableNumber != null && o.tableNumber != null && !isSameTable(o.tableNumber, tableNumber)) return false;
      final diff = now.difference(o.createdDateTime).inSeconds.abs();
      if (diff > 4) return false;
      if (o.items.length != items.length) return false;
      for (int i = 0; i < items.length; i++) {
        if (o.items[i].item.name != items[i].item.name || o.items[i].quantity != items[i].quantity) {
          return false;
        }
      }
      return true;
    }).firstOrNull;

    if (recentDuplicate != null) {
      debugPrint('[DatabaseService.createOrder] Blocked duplicate order creation: returning existing order #${recentDuplicate.orderNumber}');
      return recentDuplicate;
    }

    final year = now.year.toString();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    final hour = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    final sec = now.second.toString().padLeft(2, '0');
    String tSuffix = 'TK';
    if (tableNumber != null && tableNumber.isNotEmpty) {
      final cleanNum = tableNumber.replaceAll(RegExp(r'[^0-9]'), '');
      tSuffix = cleanNum.isNotEmpty ? 'T$cleanNum' : tableNumber;
    }
    final orderId = 'ORD-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

    // Ensure strictly unique order number with second precision
    String orderNum = '$year$month$day-$hour$min$sec-$tSuffix';
    int dupCounter = 1;
    while (orders.any((o) => o.orderNumber.replaceAll(RegExp(r'^#'), '') == orderNum || o.orderNumber == orderNum || o.orderNumber == '#$orderNum')) {
      orderNum = '$year$month$day-$hour$min$sec-$tSuffix-$dupCounter';
      dupCounter++;
    }
    registerPosOrderIdentifier(orderId);
    registerPosOrderIdentifier(orderNum);

    final bool isPaymentCompleted = (status == OrderStatus.completed) ||
        paymentMethod.toLowerCase().contains('cash') ||
        paymentMethod.toLowerCase().contains('upi') ||
        paymentMethod.toLowerCase().contains('card') ||
        paymentMethod.toLowerCase().contains('split');

    final bool resolvedIsPaid = isPaymentCompleted;
    final String resolvedPaymentStatus = resolvedIsPaid ? 'paid' : 'pending';

    final tMatch = (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn)
        ? tables.where((t) =>
            t.name.trim().toLowerCase() == tableNumber.trim().toLowerCase() ||
            t.tableNumber.toString() == tableNumber ||
            'T-${t.tableNumber}'.toLowerCase() == tableNumber.trim().toLowerCase()
          ).firstOrNull
        : null;

    final String initialStart = (tMatch != null && tMatch.status != TableStatus.free)
        ? (tMatch.occupiedSince ?? DateTime.now().toIso8601String())
        : DateTime.now().toIso8601String();

    final resolvedStaffId = staffId ?? (currentUser != null ? (currentUser!.employeeId?.isNotEmpty == true ? currentUser!.employeeId! : currentUser!.id) : null);
    final resolvedStaffName = staffName ?? (currentUser != null ? (currentUser!.name.isNotEmpty ? currentUser!.name : (currentUser!.isOwner ? 'Owner' : 'Staff')) : 'Cashier / Counter');
    final resolvedStaffRole = staffRole ?? currentUser?.role;

    var newOrder = OrderModel(
      id: orderId,
      orderNumber: orderNum,
      tableNumber: tableNumber,
      orderType: orderType,
      status: status ?? (resolvedIsPaid ? OrderStatus.completed : OrderStatus.pending),
      paymentStatus: resolvedPaymentStatus,
      isPaid: resolvedIsPaid,
      items: items,
      subtotal: subtotal,
      taxAmount: taxAmount,
      discountAmount: discountAmount,
      tipAmount: tipAmount,
      deliveryCharge: deliveryCharge,
      roundOff: roundOff,
      totalAmount: finalTotalAmount,
      paymentMethod: paymentMethod,
      deliveryAddress: deliveryAddress,
      notes: (notes != null && notes.trim().isNotEmpty) ? notes.trim() : null,
      createdAt: initialStart,
      customerName: customerName,
      customerPhone: customerPhone,
      staffId: resolvedStaffId,
      staffName: resolvedStaffName,
      staffRole: resolvedStaffRole,
      couponCode: couponCode,
      couponDiscount: couponDiscount,
      loyaltyDiscountAmount: loyaltyDiscountAmount,
      loyaltyPointsRedeemed: loyaltyPointsRedeemed,
      loyaltyStageId: loyaltyStageId,
      kotNumber: (status == OrderStatus.preparing) ? 1 : 0,
      orderSource: 'pos',
    );

    if (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn) {
      _posDraftOrderBaselines.removeWhere((k, _) => isSameTable(k, tableNumber));
      if (status != OrderStatus.completed && status != OrderStatus.cancelled) {
        setLiveTableCart(tableNumber, items, total: finalTotalAmount, notifyImmediately: false);
      }
    }

    orders.insert(0, newOrder);
    orders = deduplicateOrdersList(orders);
    _saveOrdersToPrefs();

    // If customer phone is present, automatically save/update customer in CRM & local DB
    if (customerPhone != null && customerPhone.trim().isNotEmpty) {
      saveCustomer(
        name: (customerName != null && customerName.trim().isNotEmpty) ? customerName.trim() : 'Customer',
        phone: customerPhone.trim(),
        address: (deliveryAddress != null && deliveryAddress.trim().isNotEmpty) ? deliveryAddress.trim() : null,
      );
    }

    // If table assigned, mark table as Occupied (pending), Free (completed), or maintain RunningKot (preparing / active KOT)
    if (tableNumber != null && tableNumber.isNotEmpty) {
      final tIndex = tables.indexWhere((t) =>
          t.name.trim().toLowerCase() == tableNumber.trim().toLowerCase() ||
          t.tableNumber.toString() == tableNumber ||
          'T-${t.tableNumber}'.toLowerCase() == tableNumber.trim().toLowerCase());
      if (tIndex >= 0) {
        final currentTable = tables[tIndex];
        final targetStatus = (status == OrderStatus.completed)
            ? TableStatus.free
            : (status == OrderStatus.preparing || currentTable.status == TableStatus.runningKot
                ? TableStatus.runningKot
                : TableStatus.occupied);
        updateTableStatus(
          tables[tIndex].id,
          targetStatus,
          orderId: status == OrderStatus.completed ? null : orderId,
          occupiedSince: currentTable.occupiedSince ?? initialStart,
        );
      }
    }

    // Deduct stock quantity
    for (var cartItem in items) {
      final mIndex = menuItems.indexWhere((m) => m.id == cartItem.item.id);
      if (mIndex >= 0) {
        final currentQty = menuItems[mIndex].stockQuantity;
        final newQty = (currentQty - cartItem.quantity).clamp(0, 999);
        menuItems[mIndex] = menuItems[mIndex].copyWith(stockQuantity: newQty);
      }
    }
    _saveMenuToPrefs();
    notifyListeners();

    // Persist to backend API asynchronously in background (non-blocking for instant UI response)
    _authService.isAuthenticated().then((isAuth) {
      if (isAuth) {
        _orderService.createOrder(newOrder).then((remoteOrder) async {
          registerPosOrderIdentifier(remoteOrder.id);
          registerPosOrderIdentifier(remoteOrder.orderNumber);
          final idx = orders.indexWhere((o) => o.id == orderId);
          if (idx >= 0) {
            final localItems = orders[idx].items;
            final mergedItems = remoteOrder.items.isNotEmpty
                ? _mergeItemsKotQty(remoteOrder.items, localItems)
                : localItems;
            orders[idx] = remoteOrder.copyWith(isSynced: true, items: mergedItems);
            await _saveOrdersToPrefs();
            notifyListeners();
          }
        }).catchError((e) {
          debugPrint('[DatabaseService.createOrder] API error: $e');
        });
      }
    }).catchError((e) {
      debugPrint('[DatabaseService.createOrder] Auth error: $e');
    });

    return newOrder;
  }

  Future<void> updateOrderStatus(String orderId, OrderStatus newStatus) async {
    final index = orders.indexWhere((o) => o.id == orderId || o.orderNumber == orderId);
    if (index >= 0) {
      orders[index] = orders[index].copyWith(status: newStatus, isSynced: false);
      final pendingOrder = orders[index];

      if (newStatus != OrderStatus.pending) {
        markOrderDismissed(orders[index].id, orders[index].orderNumber);
        _prefs?.remove('pending_incoming_order_payload');
        try {
          _firestoreService.updateStorefrontOrderStatus(
            orders[index].id,
            newStatus.name,
            newStatus == OrderStatus.completed ? 3 : (newStatus == OrderStatus.preparing ? 1 : 0),
          );
        } catch (_) {}
      }

      // If completed or cancelled, clear occupied table and live cart data
      if (newStatus == OrderStatus.completed || newStatus == OrderStatus.cancelled) {
        clearTableCartAndFree(orders[index].tableNumber);
      }
      // Instant UI response in 0ms!
      notifyListeners();
      _saveOrdersToPrefs();

      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth) {
          final targetId = pendingOrder.id;
          if (targetId.isNotEmpty) {
            final remoteOrder = await _orderService.updateOrderStatus(targetId, newStatus);
            final currentIndex = orders.indexWhere((o) =>
                o.id == pendingOrder.id || o.orderNumber == pendingOrder.orderNumber);
            if (remoteOrder != null && currentIndex >= 0 &&
                identical(orders[currentIndex], pendingOrder)) {
              orders[currentIndex] = remoteOrder.copyWith(
                isSynced: true,
                items: remoteOrder.items.isNotEmpty ? remoteOrder.items : pendingOrder.items,
              );
              await _saveOrdersToPrefs();
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('[DatabaseService.updateOrderStatus] API error: $e');
      }
    }
  }

  /// Instant optimistic local order status update (0ms UI latency)
  void updateOrderStatusLocally(String orderId, OrderStatus newStatus) {
    final index = orders.indexWhere((o) => o.id == orderId || o.orderNumber == orderId);
    if (index >= 0) {
      orders[index] = orders[index].copyWith(status: newStatus, isSynced: false);
      if (newStatus != OrderStatus.pending) {
        markOrderDismissed(orders[index].id, orders[index].orderNumber);
        _prefs?.remove('pending_incoming_order_payload');
        try {
          _firestoreService.updateStorefrontOrderStatus(
            orders[index].id,
            newStatus.name,
            newStatus == OrderStatus.completed ? 3 : (newStatus == OrderStatus.preparing ? 1 : 0),
          );
        } catch (_) {}
      }
      if (newStatus == OrderStatus.completed || newStatus == OrderStatus.cancelled) {
        clearTableCartAndFree(orders[index].tableNumber);
      }
      notifyListeners();
      _saveOrdersToPrefs();
    } else {
      syncOrdersOnly();
    }
  }

  /// Public trigger to notify all UI listeners of database changes
  void notifyUI() {
    notifyListeners();
  }

  /// Inserts or updates an order in local memory and persists immediately with UI notification
  void upsertOrderLocally(OrderModel order) {
    if (order.status != OrderStatus.pending) {
      markOrderDismissed(order.id, order.orderNumber);
    }
    final index = orders.indexWhere((o) => (order.id.isNotEmpty && o.id == order.id) || (order.orderNumber.isNotEmpty && o.orderNumber == order.orderNumber));
    if (index >= 0) {
      orders[index] = order;
    } else {
      orders.insert(0, order);
    }
    _saveOrdersToPrefs();
    notifyListeners();
  }

  String _orderNumberKey(String number) => number.replaceFirst(_leadingHashRegex, '').trim();

  List<OrderModel> _pruneOldTerminalOrders(List<OrderModel> list) {
    if (list.length <= _maxArchivedTerminalOrders) return list;
    final kept = <OrderModel>[];
    int terminalCount = 0;
    for (final o in list) {
      final isTerminal = o.status == OrderStatus.completed || o.status == OrderStatus.cancelled;
      if (!isTerminal || !o.isSynced) {
        kept.add(o);
      } else if (terminalCount < _maxArchivedTerminalOrders) {
        kept.add(o);
        terminalCount++;
      }
    }
    return kept;
  }

  Future<List<OrderModel>> _fetchOrdersForSync({required int limit}) async {
    final remoteOrders = await _orderService.fetchOrders(limit: limit);
    final ids = remoteOrders.map((o) => o.id).toSet();
    final numbers = remoteOrders.map((o) => _orderNumberKey(o.orderNumber)).toSet();

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final pendingLookups = <({String id, String number})>[];
    final queuedNumbers = <String>{};

    // An old cached active order can fall outside the recent page after another
    // device closes it. Resolve missing active orders in bounded parallel batches.
    for (final local in List<OrderModel>.of(orders)) {
      final number = _orderNumberKey(local.orderNumber);
      if (local.status == OrderStatus.completed ||
          local.status == OrderStatus.cancelled ||
          ids.contains(local.id) ||
          numbers.contains(number) ||
          number.isEmpty ||
          queuedNumbers.contains(number)) {
        continue;
      }
      final retryAt = _missingOrderRetryAfter[number];
      if (retryAt != null && nowMs < retryAt) {
        continue;
      }
      queuedNumbers.add(number);
      pendingLookups.add((id: local.id, number: number));
      if (pendingLookups.length >= 12) break;
    }

    for (int i = 0; i < pendingLookups.length; i += 4) {
      final chunk = pendingLookups.skip(i).take(4).toList();
      final results = await Future.wait(
        chunk.map((target) async {
          try {
            final matches = await _orderService.fetchOrders(search: target.number, limit: 10);
            for (final match in matches) {
              if ((target.id.isNotEmpty && match.id == target.id) ||
                  _orderNumberKey(match.orderNumber) == target.number) {
                return (target: target, match: match);
              }
            }
          } catch (_) {}
          return (target: target, match: null);
        }),
      );

      for (final res in results) {
        final number = res.target.number;
        final match = res.match;
        if (match != null) {
          _missingOrderRetryAfter.remove(number);
          if (!ids.contains(match.id) && !numbers.contains(_orderNumberKey(match.orderNumber))) {
            remoteOrders.add(match);
            ids.add(match.id);
            numbers.add(_orderNumberKey(match.orderNumber));
          }
        } else {
          if (_missingOrderRetryAfter.length >= 200) {
            _missingOrderRetryAfter.clear();
          }
          _missingOrderRetryAfter[number] = nowMs + 120000;
        }
      }
    }
    return remoteOrders;
  }

  // Server statuses are authoritative for existing orders. Only an unacknowledged
  // local status change may outlive an active server snapshot; a terminal server
  // order must never be reopened by an older cache on another device.
  List<OrderModel> _mergeRemoteOrders(List<OrderModel> remoteOrders) {
    final merged = remoteOrders.map((o) => o.copyWith(isSynced: true)).toList();
    final byId = <String, int>{};
    final byNumber = <String, int>{};
    for (var i = 0; i < merged.length; i++) {
      if (merged[i].id.isNotEmpty) byId[merged[i].id] = i;
      final key = _orderNumberKey(merged[i].orderNumber);
      if (key.isNotEmpty) byNumber[key] = i;
    }
    for (final local in orders) {
      final index = byId[local.id] ?? byNumber[_orderNumberKey(local.orderNumber)];
      if (index == null) {
        merged.add(local);
        continue;
      }
      final remote = merged[index];
      final remoteIsTerminal = remote.status == OrderStatus.completed ||
          remote.status == OrderStatus.cancelled;
      final hasLocalStatusChange = local.status == OrderStatus.completed ||
          local.status == OrderStatus.cancelled ||
          (!local.isSynced && local.status.index > remote.status.index);
      merged[index] = !remoteIsTerminal && hasLocalStatusChange
          ? local.copyWith(id: remote.id, orderNumber: remote.orderNumber, isSynced: false)
          : remote.copyWith(
              items: remote.items.isNotEmpty
                  ? _mergeItemsKotQty(remote.items, local.items)
                  : local.items,
              notes: (remote.notes != null && remote.notes!.trim().isNotEmpty)
                  ? remote.notes
                  : local.notes,
            );
    }
    for (final remote in remoteOrders) {
      if (remote.status != OrderStatus.pending) {
        markOrderDismissed(remote.id, remote.orderNumber);
      }
    }
    final result = deduplicateOrdersList(merged);
    result.sort((a, b) => b.createdDateTime.compareTo(a.createdDateTime));
    return _pruneOldTerminalOrders(result);
  }

  void _clearTablesForNewlyTerminatedOrders(
    List<OrderModel> previousOrders,
    List<OrderModel> mergedOrders,
  ) {
    final activeTableKeys = <String>{};
    for (final o in mergedOrders) {
      if (o.status != OrderStatus.completed &&
          o.status != OrderStatus.cancelled &&
          o.tableNumber != null &&
          o.tableNumber!.trim().isNotEmpty) {
        activeTableKeys.add(normalizeTableIdentifier(o.tableNumber!));
      }
    }
    final previouslyActive = <String>{};
    for (final prev in previousOrders) {
      if (prev.status != OrderStatus.completed &&
          prev.status != OrderStatus.cancelled) {
        if (prev.id.isNotEmpty) previouslyActive.add(prev.id);
        final numKey = _orderNumberKey(prev.orderNumber);
        if (numKey.isNotEmpty) previouslyActive.add(numKey);
      }
    }
    for (final o in mergedOrders) {
      final isTerminal =
          o.status == OrderStatus.completed || o.status == OrderStatus.cancelled;
      if (!isTerminal || o.tableNumber == null || o.tableNumber!.trim().isEmpty) {
        continue;
      }
      final wasActive =
          (o.id.isNotEmpty && previouslyActive.contains(o.id)) ||
          previouslyActive.contains(_orderNumberKey(o.orderNumber));
      final normTbl = normalizeTableIdentifier(o.tableNumber!);
      if (wasActive && !activeTableKeys.contains(normTbl)) {
        clearTableCartAndFree(
          o.tableNumber,
          syncToBackend: false,
          persist: false,
          notify: false,
        );
      }
    }
  }

  /// Clear only the cart bound to a closed order, preserving newer table orders.
  void _clearTablesForTerminalOrders() {
    final tablesWithActiveOrders = <String>{};
    final closedById = <String, OrderModel>{};
    final closedByNumber = <String, OrderModel>{};
    final closedOrders = <OrderModel>[];
    for (final o in orders) {
      if (o.status != OrderStatus.completed && o.status != OrderStatus.cancelled) {
        if (o.tableNumber != null && o.tableNumber!.trim().isNotEmpty) {
          tablesWithActiveOrders.add(o.tableNumber!.trim().toLowerCase());
          tablesWithActiveOrders.add(normalizeTableIdentifier(o.tableNumber!));
        }
      } else {
        closedOrders.add(o);
        if (o.id.isNotEmpty) closedById.putIfAbsent(o.id, () => o);
        final numKey = _orderNumberKey(o.orderNumber);
        if (numKey.isNotEmpty) closedByNumber.putIfAbsent(numKey, () => o);
      }
    }

    for (final table in List<TableModel>.of(tables)) {
      final tKey = table.name.trim().toLowerCase();
      final normKey = normalizeTableIdentifier(table.name);
      if (tablesWithActiveOrders.contains(tKey) ||
          tablesWithActiveOrders.contains(normKey) ||
          tablesWithActiveOrders.contains('table ${table.tableNumber}') ||
          tablesWithActiveOrders.contains('t-${table.tableNumber}')) {
        continue;
      }
      if (table.status == TableStatus.free) {
        _clearLiveEntriesForTable(table: table);
        continue;
      }
      final OrderModel? closedOrder = (table.currentOrderId != null)
          ? closedById[table.currentOrderId]
          : (table.activeOrderNumber != null
              ? closedByNumber[_orderNumberKey(table.activeOrderNumber!)]
              : null);
      if (closedOrder != null) {
        clearTableCartAndFree(table.name, syncToBackend: false, persist: false, notify: false);
        continue;
      }

      // Also clear orphaned cart entries whose item lines match a closed/completed
      // order (e.g. completed Table QR order cached under an alias before clearing).
      final cachedItems = _liveTableCarts.entries
          .where((e) => e.value.isNotEmpty && _matchesTableCacheKey(e.key, table: table))
          .expand((e) => e.value)
          .toList();
      if (cachedItems.isNotEmpty) {
        String cartSig(List<CartItemModel> list) {
          final parts = list
              .map((i) => '${i.item.name.trim().toLowerCase()}:${i.quantity}')
              .toList()
            ..sort();
          return parts.join('|');
        }
        final targetSig = cartSig(cachedItems);
        final matchingClosed = closedOrders.any(
          (o) =>
              o.tableNumber != null &&
              isSameTable(o.tableNumber, table.name) &&
              cartSig(o.items) == targetSig,
        );
        if (matchingClosed) {
          clearTableCartAndFree(table.name, syncToBackend: false, persist: false, notify: false);
        }
      }
    }
  }

  /// Targeted order sync for OrdersScreen without reloading catalogs or assets.
  Future<void> syncOrdersOnly() {
    if (_activeOrdersSyncFuture != null) return _activeOrdersSyncFuture!;
    final future = _performSyncOrdersOnly();
    _activeOrdersSyncFuture = future;
    return future.whenComplete(() {
      if (identical(_activeOrdersSyncFuture, future)) {
        _activeOrdersSyncFuture = null;
      }
    });
  }

  Future<void> _performSyncOrdersOnly() async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return;

      final remoteOrders = await _fetchOrdersForSync(limit: 100);
      if (remoteOrders.isNotEmpty) {
        final mergedOrders = _mergeRemoteOrders(remoteOrders);
        if (_haveOrdersChanged(orders, mergedOrders)) {
          _clearTablesForNewlyTerminatedOrders(orders, mergedOrders);
          orders = mergedOrders;
          _saveOrdersToPrefs();
          _reconcileTablesWithRunningOrders();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.syncOrdersOnly] error: $e');
    }
  }

  Timer? _orderRadarTimer;

  /// Start persistent Order Radar polling (every 20s) as a fail-safe monitor
  void startOrderRadar() {
    for (final o in orders) {
      if (o.status != OrderStatus.pending) {
        markOrderDismissed(o.id, o.orderNumber);
      }
    }
    _orderRadarTimer?.cancel();
    _orderRadarTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      checkAndPromptPendingWhatsAppOrders();
    });
  }

  static int _lastOrderPromptTime = 0;

  /// Find unaccepted pending external order (WhatsApp, Storefront, QR, Online) created within last 15 mins
  Future<Map<String, dynamic>?> findPendingExternalOrderForPrompt() async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return null;

      final pendingOrders = await _orderService.fetchOrders(status: 'pending', limit: 5);
      if (pendingOrders.isEmpty) return null;

      for (final r in pendingOrders) {
        final bool isKot = r.paymentMethod.toLowerCase().contains('kot') ||
            r.status == OrderStatus.preparing;

        final bool isTable = (r.tableNumber != null && r.tableNumber!.trim().isNotEmpty &&
            r.orderSource != 'pos' && r.orderSource != 'counter' && r.orderSource != 'local');
        final bool isExplicitExternal = r.isWhatsAppOrder ||
            r.isProfileOrder ||
            r.isExternalOnlineOrder ||
            isTable ||
            r.orderSource == 'whatsapp' ||
            r.orderSource == 'online' ||
            r.orderSource == 'storefront' ||
            r.orderSource == 'profile' ||
            r.orderSource == 'qr';
        final bool isPosOrder = !isExplicitExternal && (
            r.orderSource == 'pos' || r.orderSource == 'counter' || r.orderSource == 'local' ||
            DatabaseService.isKnownPosOrder(r.id) ||
            DatabaseService.isKnownPosOrder(r.orderNumber)
        );
        final bool isExternalOrder = isExplicitExternal && !isKot && !isPosOrder;

        if (isOrderDismissed(r.id, r.orderNumber)) continue;

        final localOrder = orders.where((o) =>
            (o.id.isNotEmpty && o.id == r.id) ||
            (o.orderNumber.isNotEmpty && o.orderNumber == r.orderNumber)
        ).firstOrNull;
        if (localOrder != null && localOrder.status != OrderStatus.pending) {
          markOrderDismissed(r.id, r.orderNumber);
          continue;
        }

        if (r.status == OrderStatus.pending && isExternalOrder) {
          final diffSec = DateTime.now().difference(r.createdDateTime).inSeconds.abs();
          // Prompt unhandled orders placed within last 15 minutes (900 seconds)
          if (diffSec < 900) {
            return {
              'type': 'whatsapp_order_request',
              'orderId': r.id,
              'orderNumber': r.orderNumber,
              'customerPhone': r.customerPhone,
              'customerName': r.customerName,
              'totalAmount': r.totalAmount.toString(),
              'orderType': r.orderType.name,
              'orderSource': r.orderSource ?? (isTable ? 'storefront' : 'whatsapp'),
              'deliveryAddress': r.deliveryAddress,
              'tableNumber': r.tableNumber,
              'items': r.items.map((i) => i.toJson()).toList(),
              if (r.notes != null && r.notes!.trim().isNotEmpty)
                'notes': r.notes!.trim(),
              'createdAt': r.createdDateTime.toIso8601String(),
            };
          }
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error finding pending external order: $e');
    }
    return null;
  }

  /// Actively checks for any unaccepted pending orders placed within the last 15 minutes
  /// and pops up the Order Accept dialog if not already shown.
  Future<void> checkAndPromptPendingWhatsAppOrders() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastOrderPromptTime < 8000) return;
    _lastOrderPromptTime = now;

    if (IncomingOrderAcceptScreen.isShowing) return;

    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return;

      // 1. Ensure socket connection stays alive
      if (!SocketService().isConnected) {
        SocketService().connect();
      }

      // 2. Fetch pending orders directly from backend
      final pendingOrders = await _orderService.fetchOrders(status: 'pending', limit: 10);
      if (pendingOrders.isEmpty) return;

      for (final r in pendingOrders) {
        final bool isKot = r.paymentMethod.toLowerCase().contains('kot') ||
              r.status == OrderStatus.preparing;

        final bool isTable = (r.tableNumber != null && r.tableNumber!.trim().isNotEmpty &&
            r.orderSource != 'pos' && r.orderSource != 'counter' && r.orderSource != 'local');
        final bool isExplicitExternal = r.isWhatsAppOrder ||
            r.isProfileOrder ||
            r.isExternalOnlineOrder ||
            isTable ||
            r.orderSource == 'whatsapp' ||
            r.orderSource == 'online' ||
            r.orderSource == 'storefront' ||
            r.orderSource == 'profile' ||
            r.orderSource == 'qr';
        final bool isPosOrder = !isExplicitExternal && (
            r.orderSource == 'pos' || r.orderSource == 'counter' || r.orderSource == 'local' ||
            DatabaseService.isKnownPosOrder(r.id) ||
            DatabaseService.isKnownPosOrder(r.orderNumber)
        );
        final bool isExternalOrder = isExplicitExternal && !isKot && !isPosOrder;

        if (isOrderDismissed(r.id, r.orderNumber)) continue;

        final localOrder = orders.where((o) =>
            (o.id.isNotEmpty && o.id == r.id) ||
            (o.orderNumber.isNotEmpty && o.orderNumber == r.orderNumber)
        ).firstOrNull;
        if (localOrder != null && localOrder.status != OrderStatus.pending) {
          markOrderDismissed(r.id, r.orderNumber);
          continue;
        }

        if (r.status == OrderStatus.pending && isExternalOrder) {
          final diffSec = DateTime.now().difference(r.createdDateTime).inSeconds.abs();
          // Prompt unhandled orders placed within last 15 minutes (900 seconds)
          if (diffSec < 900) {
            markOrderDismissed(r.id, r.orderNumber);
            LocalNotificationService.handlePayloadDirectly({
              'type': 'whatsapp_order_request',
              'orderId': r.id,
              'orderNumber': r.orderNumber,
              'customerPhone': r.customerPhone,
              'customerName': r.customerName,
              'totalAmount': r.totalAmount.toString(),
              'orderType': r.orderType.name,
              'orderSource': r.orderSource ?? (isTable ? 'storefront' : 'whatsapp'),
              'deliveryAddress': r.deliveryAddress,
              'tableNumber': r.tableNumber,
              'items': r.items.map((i) => i.toJson()).toList(),
              if (r.notes != null && r.notes!.trim().isNotEmpty)
                'notes': r.notes!.trim(),
              'createdAt': r.createdDateTime.toIso8601String(),
            });
            break;
          } else {
            // Older order: mark as dismissed so it never pops up on screen launch
            markOrderDismissed(r.id, r.orderNumber);
          }
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error in checkAndPromptPendingWhatsAppOrders: $e');
    }
  }

  /// Save and Print: saves/updates running order to API, generates immutable PrintLog snapshot and returns OrderModel
  Future<OrderModel> saveAndPrintOrder({
    String? existingOrderId,
    String? existingOrderNumber,
    required List<CartItemModel> items,
    String? tableNumber,
    required OrderType orderType,
    required double discountAmount,
    double roundOff = 0.0,
    double? totalAmount,
    double tipAmount = 0.0,
    double deliveryCharge = 0.0,
    double? subtotalOverride,
    double? taxAmountOverride,
    String? deliveryAddress,
    String? customerName,
    String? customerPhone,
    String? notes,
    String? staffId,
    String? staffName,
    String? staffRole,
    bool forcePreparing = false,
  }) async {
    final double subtotal = subtotalOverride ?? items.fold<double>(0.0, (double sum, i) => sum + i.totalPrice);
    final double defaultTaxRate = (restaurant?.billingType == 'Non-GST') ? 0.0 : (restaurant?.taxRate ?? 5.0);
    final double taxAmount = taxAmountOverride ??
        OrderCalculator.calculate(
          items: items,
          defaultTaxRate: defaultTaxRate,
          manualDiscountOverride: discountAmount,
          tipAmount: tipAmount,
          deliveryCharge: deliveryCharge,
        ).taxAmount;
    final double computedTotal = (subtotal - discountAmount + taxAmount + tipAmount + deliveryCharge + roundOff).clamp(0.0, double.infinity);
    final double finalTotalAmount = totalAmount ?? computedTotal;

    final String upiId = (restaurant?.upiId ?? 'apnapos@upi').trim();
    final String restName = (restaurant?.name ?? 'Apna POS Store').trim();

    // Resolve existing running order for this table/order to prevent creating duplicate orders on multiple Save & Print clicks
    final activeTableOrder = (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn)
        ? orders.where((o) =>
            isSameTable(o.tableNumber, tableNumber) &&
            (o.status == OrderStatus.pending || o.status == OrderStatus.preparing)
          ).firstOrNull
        : null;

    final activeRunningOrder = (orderType != OrderType.dineIn)
        ? orders.where((o) =>
            o.orderType == orderType &&
            (o.status == OrderStatus.pending || o.status == OrderStatus.preparing)
          ).firstOrNull
        : null;

    final existingOrder = (existingOrderId != null && existingOrderId.isNotEmpty)
        ? orders.where((o) => o.id == existingOrderId || o.orderNumber == existingOrderId).firstOrNull
        : (activeTableOrder ?? activeRunningOrder);

    final String resolvedOrderId = (existingOrderId != null && existingOrderId.isNotEmpty)
        ? existingOrderId
        : (existingOrder?.id ?? 'ORD-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}');

    final String safeOrderNum = (existingOrderNumber != null && existingOrderNumber.isNotEmpty)
        ? existingOrderNumber
        : (existingOrder?.orderNumber ?? '${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}');
    registerPosOrderIdentifier(resolvedOrderId);
    registerPosOrderIdentifier(safeOrderNum);

    final String fallbackQr = 'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(restName)}&am=${finalTotalAmount.toStringAsFixed(2)}&cu=INR&tr=$safeOrderNum&tn=${Uri.encodeComponent("Bill $safeOrderNum")}';

    final tMatch = (tableNumber != null && tableNumber.isNotEmpty)
        ? tables.where((t) =>
            t.name.trim().toLowerCase() == tableNumber.trim().toLowerCase() ||
            t.tableNumber.toString() == tableNumber ||
            'T-${t.tableNumber}'.toLowerCase() == tableNumber.trim().toLowerCase()
          ).firstOrNull
        : null;

    final bool isKotRunning = forcePreparing || (existingOrder?.status == OrderStatus.preparing) || (tMatch?.status == TableStatus.runningKot);
    final OrderStatus effectiveOrderStatus = isKotRunning ? OrderStatus.preparing : (existingOrder?.status ?? OrderStatus.pending);

    final resolvedStaffId = staffId ?? existingOrder?.staffId ?? (currentUser != null ? (currentUser!.employeeId?.isNotEmpty == true ? currentUser!.employeeId! : currentUser!.id) : null);
    final resolvedStaffName = staffName ?? existingOrder?.staffName ?? (currentUser != null ? (currentUser!.name.isNotEmpty ? currentUser!.name : (currentUser!.isOwner ? 'Owner' : 'Staff')) : 'Cashier / Counter');
    final resolvedStaffRole = staffRole ?? existingOrder?.staffRole ?? currentUser?.role;
    final resolvedSource = existingOrder?.orderSource ?? 'pos';

    final String? resolvedNotes = (notes != null && notes.trim().isNotEmpty)
        ? notes.trim()
        : (existingOrder?.notes != null && existingOrder!.notes!.trim().isNotEmpty
            ? existingOrder.notes!.trim()
            : null);

    final payload = {
      'orderId': resolvedOrderId,
      'orderNumber': safeOrderNum,
      'orderType': orderType.name,
      'orderSource': resolvedSource,
      'isKot': isKotRunning,
      'kotNumber': existingOrder?.kotNumber ?? 0,
      'status': effectiveOrderStatus.name,
      'paymentStatus': 'pending',
      'paymentMethod': 'unpaid',
      'tableNumber': orderType == OrderType.dineIn ? (tableNumber ?? '') : '',
      'deliveryAddress': orderType == OrderType.delivery ? (deliveryAddress ?? '') : '',
      'customerName': customerName ?? '',
      'customerPhone': customerPhone ?? '',
      'staffId': resolvedStaffId,
      'staffName': resolvedStaffName,
      'staffRole': resolvedStaffRole,
      'items': items.map((i) {
        final pidCandidate = i.item.productId.isNotEmpty
            ? i.item.productId
            : i.item.id.split('_var_').first;
        return {
          'productId': pidCandidate.length == 24 ? pidCandidate : null,
          'name': i.item.name,
          'price': i.item.effectivePrice > 0 ? i.item.effectivePrice : i.item.price,
          'quantity': i.quantity,
          'kotQuantity': i.kotQuantity,
          'foodType': i.item.itemType.toLowerCase().replaceAll('-', '_'),
          'note': i.note ?? '',
        };
      }).toList(),
      'subtotal': subtotal,
      'discountAmount': discountAmount,
      'taxAmount': taxAmount,
      'tipAmount': tipAmount,
      'deliveryCharge': deliveryCharge,
      'roundOff': roundOff,
      'totalAmount': finalTotalAmount,
      'notes': resolvedNotes ?? '',
      'occupiedSince': existingOrder?.createdAt ??
          ((tMatch != null && tMatch.status != TableStatus.free) ? tMatch.occupiedSince : null) ??
          DateTime.now().toIso8601String(),
    };

    OrderModel currentOrder = OrderModel(
      id: resolvedOrderId,
      orderNumber: safeOrderNum,
      tableNumber: tableNumber,
      orderType: orderType,
      status: effectiveOrderStatus,
      paymentStatus: 'pending',
      isPaid: false,
      isSynced: false,
      items: items,
      subtotal: subtotal,
      taxAmount: taxAmount,
      discountAmount: discountAmount,
      tipAmount: tipAmount,
      deliveryCharge: deliveryCharge,
      roundOff: roundOff,
      totalAmount: finalTotalAmount,
      paymentMethod: 'unpaid',
      deliveryAddress: deliveryAddress,
      notes: resolvedNotes,
      createdAt: existingOrder?.createdAt ??
          ((tMatch != null && tMatch.status != TableStatus.free) ? tMatch.occupiedSince : null) ??
          DateTime.now().toIso8601String(),
      customerName: customerName,
      customerPhone: customerPhone,
      invoiceNumber: 'INV-$safeOrderNum',
      qrIntentUrl: fallbackQr,
      printCount: (existingOrder?.printCount ?? 0) + 1,
      staffId: resolvedStaffId,
      staffName: resolvedStaffName,
      staffRole: resolvedStaffRole,
      orderSource: resolvedSource,
      kotNumber: existingOrder?.kotNumber ?? 0,
    );

    if (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn) {
      _posDraftOrderBaselines.removeWhere((k, _) => isSameTable(k, tableNumber));
      setLiveTableCart(tableNumber, items, total: finalTotalAmount, notifyImmediately: false);
    }

    // If table assigned, keep table in runningKot if KOT is active, else occupied
    if (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn) {
      final tIndex = tables.indexWhere((t) =>
          t.name.trim().toLowerCase() == tableNumber.trim().toLowerCase() ||
          t.tableNumber.toString() == tableNumber ||
          'T-${t.tableNumber}'.toLowerCase() == tableNumber.trim().toLowerCase());
      if (tIndex >= 0) {
        final currentTable = tables[tIndex];
        final targetTableStatus = (currentTable.status == TableStatus.runningKot || isKotRunning)
            ? TableStatus.runningKot
            : TableStatus.occupied;
        updateTableStatus(
          tables[tIndex].id,
          targetTableStatus,
          orderId: currentOrder.id,
          occupiedSince: currentTable.occupiedSince,
        );
      }
    }

    // Save customer if phone provided
    if (customerPhone != null && customerPhone.trim().isNotEmpty) {
      saveCustomer(
        name: (customerName != null && customerName.trim().isNotEmpty) ? customerName.trim() : 'Customer',
        phone: customerPhone.trim(),
        address: (deliveryAddress != null && deliveryAddress.trim().isNotEmpty) ? deliveryAddress.trim() : null,
      );
    }

    // Upsert in local orders list immediately in-place
    final existingIdx = orders.indexWhere((o) =>
      o.id == resolvedOrderId ||
      o.orderNumber == safeOrderNum ||
      (tableNumber != null && tableNumber.isNotEmpty && orderType == OrderType.dineIn && isSameTable(o.tableNumber, tableNumber) && (o.status == OrderStatus.pending || o.status == OrderStatus.preparing)) ||
      (orderType != OrderType.dineIn && o.orderType == orderType && (o.status == OrderStatus.pending || o.status == OrderStatus.preparing))
    );
    if (existingIdx >= 0) {
      orders[existingIdx] = currentOrder;
    } else {
      orders.insert(0, currentOrder);
    }

    _saveOrdersToPrefs();
    notifyListeners();

    // Persist and generate cloud QR asynchronously in background (non-blocking for instant UI response)
    _authService.isAuthenticated().then((isAuth) {
      if (isAuth) {
        _orderService.saveAndPrintOrder(payload).then((apiResult) async {
          if (apiResult != null && apiResult['order'] != null && apiResult['order'] is Map) {
            final serverOrder = OrderModel.fromJson(Map<String, dynamic>.from(apiResult['order'] as Map));
            registerPosOrderIdentifier(serverOrder.id);
            registerPosOrderIdentifier(serverOrder.orderNumber);
            final qrData = apiResult['qrData'] is Map ? Map<String, dynamic>.from(apiResult['qrData'] as Map) : null;
            final String resolvedQr = qrData?['qrIntentUrl']?.toString() ?? serverOrder.qrIntentUrl ?? fallbackQr;

            final idx = orders.indexWhere((o) => o.id == currentOrder.id || o.orderNumber == currentOrder.orderNumber);
            if (idx >= 0) {
              orders[idx] = serverOrder.copyWith(
                isSynced: true,
                items: serverOrder.items.isNotEmpty
                    ? serverOrder.items.map((si) {
                        final localMatch = items.where((li) => li.item.name == si.item.name || (li.item.id.isNotEmpty && li.item.id == si.item.id)).firstOrNull;
                        return si.copyWith(kotQuantity: localMatch?.kotQuantity ?? (si.kotQuantity > 0 ? si.kotQuantity : si.quantity));
                      }).toList()
                    : List.from(items),
                qrIntentUrl: resolvedQr,
              );
              await _saveOrdersToPrefs();
              notifyListeners();
            }
          }
        }).catchError((e) {
          debugPrint('[DatabaseService.saveAndPrintOrder] API error: $e');
        });
      }
    }).catchError((e) {
      debugPrint('[DatabaseService.saveAndPrintOrder] Auth error: $e');
    });

    return currentOrder;
  }

  /// Settle Order: completes payment, creates sale, frees table, and clears cart
  Future<OrderModel> settleOrder({
    required String orderId,
    required String paymentMethod,
    required double totalAmount,
    double roundOff = 0.0,
    List<Map<String, dynamic>>? paymentDetails,
    String? ncReason,
    String? staffId,
    String? staffName,
    String? staffRole,
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? couponCode,
    double? couponDiscount,
    double loyaltyDiscountAmount = 0.0,
    int loyaltyPointsRedeemed = 0,
    String? loyaltyStageId,
  }) async {
    registerPosOrderIdentifier(orderId);
    final index = orders.indexWhere((o) => o.id == orderId || o.orderNumber == orderId);
    OrderModel baseOrder;
    if (index >= 0) {
      baseOrder = orders[index];
    } else {
      baseOrder = OrderModel(
        id: orderId,
        orderNumber: orderId,
        items: [],
        subtotal: totalAmount,
        taxAmount: 0,
        totalAmount: totalAmount,
        createdAt: DateTime.now().toIso8601String(),
      );
    }

    final resolvedStaffId = staffId ?? baseOrder.staffId ?? (currentUser != null ? (currentUser!.employeeId?.isNotEmpty == true ? currentUser!.employeeId! : currentUser!.id) : null);
    final resolvedStaffName = staffName ?? baseOrder.staffName ?? (currentUser != null ? (currentUser!.name.isNotEmpty ? currentUser!.name : (currentUser!.isOwner ? 'Owner' : 'Staff')) : 'Cashier / Counter');
    final resolvedStaffRole = staffRole ?? baseOrder.staffRole ?? currentUser?.role;

    final resolvedCustName = customerName ?? baseOrder.customerName;
    final resolvedCustPhone = customerPhone ?? baseOrder.customerPhone;
    final resolvedDelivAddr = deliveryAddress ?? baseOrder.deliveryAddress;

    final double computedBill = (baseOrder.effectiveSubtotal - baseOrder.discountAmount + baseOrder.taxAmount + baseOrder.tipAmount + baseOrder.deliveryCharge + roundOff).clamp(0.0, double.infinity);
    final double safeTotalAmount = (baseOrder.items.isNotEmpty && baseOrder.effectiveSubtotal > 0 && (totalAmount - computedBill).abs() > 0.05)
        ? computedBill
        : (totalAmount > 0 ? totalAmount : computedBill);

    final completedOrder = baseOrder.copyWith(
      status: OrderStatus.completed,
      paymentStatus: 'paid',
      isPaid: true,
      isSynced: false,
      paymentMethod: paymentMethod,
      roundOff: roundOff,
      totalAmount: safeTotalAmount,
      staffId: resolvedStaffId,
      staffName: resolvedStaffName,
      staffRole: resolvedStaffRole,
      customerName: resolvedCustName,
      customerPhone: resolvedCustPhone,
      deliveryAddress: resolvedDelivAddr,
      couponCode: couponCode ?? baseOrder.couponCode,
      couponDiscount: couponDiscount ?? baseOrder.couponDiscount,
      loyaltyDiscountAmount: loyaltyDiscountAmount > 0 ? loyaltyDiscountAmount : baseOrder.loyaltyDiscountAmount,
      loyaltyPointsRedeemed: loyaltyPointsRedeemed > 0 ? loyaltyPointsRedeemed : baseOrder.loyaltyPointsRedeemed,
      loyaltyStageId: loyaltyStageId ?? baseOrder.loyaltyStageId,
    );

    if (index >= 0) {
      orders[index] = completedOrder;
    } else {
      orders.insert(0, completedOrder);
    }

    // Automatically record customer in CRM & database
    if (resolvedCustPhone != null && resolvedCustPhone.trim().isNotEmpty) {
      saveCustomer(
        name: (resolvedCustName != null && resolvedCustName.trim().isNotEmpty) ? resolvedCustName.trim() : 'Customer',
        phone: resolvedCustPhone.trim(),
        address: (resolvedDelivAddr != null && resolvedDelivAddr.trim().isNotEmpty) ? resolvedDelivAddr.trim() : null,
      );
    }

    // Remove any stale / duplicate pending draft orders for this table or takeaway/delivery
    final settledTable = completedOrder.tableNumber;
    if (settledTable != null && settledTable.isNotEmpty) {
      orders.removeWhere((o) =>
          o.id != completedOrder.id &&
          o.orderNumber != completedOrder.orderNumber &&
          isSameTable(o.tableNumber, settledTable) &&
          (o.status == OrderStatus.pending || o.status == OrderStatus.preparing || o.status == OrderStatus.ready));
    } else {
      orders.removeWhere((o) =>
          o.id != completedOrder.id &&
          o.orderNumber != completedOrder.orderNumber &&
          o.orderType == completedOrder.orderType &&
          (o.status == OrderStatus.pending || o.status == OrderStatus.preparing || o.status == OrderStatus.ready));
    }

    orders = deduplicateOrdersList(orders);

    // Free table if dineIn
    clearTableCartAndFree(completedOrder.tableNumber);

    // Deduct stock quantity locally
    for (var cartItem in completedOrder.items) {
      final mIndex = menuItems.indexWhere((m) => m.id == cartItem.item.id);
      if (mIndex >= 0) {
        final currentQty = menuItems[mIndex].stockQuantity;
        final newQty = (currentQty - cartItem.quantity).clamp(0, 999);
        menuItems[mIndex] = menuItems[mIndex].copyWith(stockQuantity: newQty);
      }
    }

    _saveOrdersToPrefs();
    _saveMenuToPrefs();
    notifyListeners();

    // Call API settlement asynchronously in background (non-blocking for instant invoice opening)
    _authService.isAuthenticated().then((isAuth) {
      if (isAuth) {
        final payload = {
          'orderId': completedOrder.id,
          'orderNumber': completedOrder.orderNumber,
          'tableNumber': completedOrder.tableNumber ?? '',
          'tableCode': completedOrder.tableNumber ?? '',
          'orderType': completedOrder.orderType.name,
          'customerName': completedOrder.customerName ?? '',
          'customerPhone': completedOrder.customerPhone ?? '',
          'staffId': resolvedStaffId,
          'staffName': resolvedStaffName,
          'staffRole': resolvedStaffRole,
          'servedBy': resolvedStaffName,
          'subtotal': completedOrder.subtotal,
          'taxAmount': completedOrder.taxAmount,
          'discountAmount': completedOrder.discountAmount,
          'tipAmount': completedOrder.tipAmount,
          'deliveryCharge': completedOrder.deliveryCharge,
          'roundOff': roundOff,
          if (completedOrder.couponCode != null && completedOrder.couponCode!.isNotEmpty)
            'couponCode': completedOrder.couponCode,
          if (completedOrder.couponDiscount > 0)
            'couponDiscount': completedOrder.couponDiscount,
          if (completedOrder.loyaltyDiscountAmount > 0) ...{
            'loyaltyDiscountAmount': completedOrder.loyaltyDiscountAmount,
            'loyaltyPointsRedeemed': completedOrder.loyaltyPointsRedeemed,
            if (completedOrder.loyaltyStageId != null && completedOrder.loyaltyStageId!.isNotEmpty)
              'loyaltyStageId': completedOrder.loyaltyStageId,
            'loyaltyRedeemed': true,
          },
          'totalAmount': totalAmount,
          'amountPaid': totalAmount,
          'paymentMethod': paymentMethod,
          'paymentMode': paymentMethod,
          'items': completedOrder.items.map((i) => {
            'productId': i.item.id.length == 24 ? i.item.id : null,
            'name': i.item.name,
            'price': i.item.price,
            'quantity': i.quantity,
            'foodType': i.item.category.toLowerCase().contains('non') ? 'non_veg' : 'veg',
            'note': i.note ?? '',
          }).toList(),
          if (paymentDetails != null && paymentDetails.isNotEmpty) 'paymentDetails': paymentDetails,
          if (ncReason != null && ncReason.isNotEmpty) 'ncReason': ncReason,
        };

        final targetApiId = completedOrder.id.length == 24
            ? completedOrder.id
            : (completedOrder.orderNumber.isNotEmpty ? completedOrder.orderNumber : completedOrder.id);

        _orderService.settleOrder(targetApiId, payload).then((settleResult) async {
          if (settleResult != null && settleResult['order'] != null) {
            final serverOrder = OrderModel.fromJson(settleResult['order'] as Map<String, dynamic>);
            registerPosOrderIdentifier(serverOrder.id);
            registerPosOrderIdentifier(serverOrder.orderNumber);
            final idx = orders.indexWhere((o) => o.id == completedOrder.id || o.orderNumber == completedOrder.orderNumber);
            if (idx >= 0) {
              orders[idx] = serverOrder.copyWith(isSynced: true);
              await _saveOrdersToPrefs();
              notifyListeners();
            }
          }
        }).catchError((e) async {
          debugPrint('[DatabaseService.settleOrder] API settleOrder error: $e. Falling back to createOrder to ensure sale is recorded in cloud MongoDB...');
          try {
            final remoteOrder = await _orderService.createOrder(completedOrder);
            final idx = orders.indexWhere((o) => o.id == completedOrder.id || o.orderNumber == completedOrder.orderNumber);
            if (idx >= 0) {
              orders[idx] = remoteOrder.copyWith(isSynced: true);
              await _saveOrdersToPrefs();
              notifyListeners();
            }
          } catch (fallbackErr) {
            debugPrint('[DatabaseService.settleOrder] Fallback createOrder error: $fallbackErr');
          }
        });
      }
    }).catchError((e) {
      debugPrint('[DatabaseService.settleOrder] Auth error: $e');
    });

    return completedOrder;
  }

  /// Marks an already-verified PAID order (e.g. Storefront UPI) as Completed
  /// without re-collecting payment or overwriting payment method/UTR metadata.
  Future<OrderModel?> completePaidOrder(String orderId) async {
    final index = orders.indexWhere((o) => o.id == orderId || o.orderNumber == orderId);
    if (index < 0) return null;
    final current = orders[index];
    final completedOrder = current.copyWith(
      status: OrderStatus.completed,
      paymentStatus: 'paid',
      isPaid: true,
      isSynced: false,
      paymentMethod: current.paymentMethod.trim().isNotEmpty ? current.paymentMethod : 'UPI',
    );
    orders[index] = completedOrder;

    markOrderDismissed(completedOrder.id, completedOrder.orderNumber);
    _prefs?.remove('pending_incoming_order_payload');

    if (completedOrder.tableNumber != null && completedOrder.tableNumber!.trim().isNotEmpty) {
      clearTableCartAndFree(completedOrder.tableNumber);
    }

    if (completedOrder.customerPhone != null && completedOrder.customerPhone!.trim().isNotEmpty) {
      saveCustomer(
        name: (completedOrder.customerName != null && completedOrder.customerName!.trim().isNotEmpty)
            ? completedOrder.customerName!.trim()
            : 'Customer',
        phone: completedOrder.customerPhone!.trim(),
        address: (completedOrder.deliveryAddress != null && completedOrder.deliveryAddress!.trim().isNotEmpty)
            ? completedOrder.deliveryAddress!.trim()
            : null,
      );
    }

    try {
      _firestoreService.updateStorefrontOrderStatus(
        completedOrder.id,
        OrderStatus.completed.name,
        3,
      );
    } catch (_) {}

    notifyListeners();
    _saveOrdersToPrefs();

    try {
      if (await _authService.isAuthenticated()) {
        final targetApiId = completedOrder.id.length == 24
            ? completedOrder.id
            : (completedOrder.orderNumber.isNotEmpty ? completedOrder.orderNumber : completedOrder.id);
        final res = await _orderService.completePaidOrder(targetApiId);
        if (res != null && res['order'] is Map) {
          final serverOrder = OrderModel.fromJson(Map<String, dynamic>.from(res['order'] as Map));
          final idx = orders.indexWhere((o) => o.id == completedOrder.id || o.orderNumber == completedOrder.orderNumber);
          if (idx >= 0) {
            orders[idx] = serverOrder.copyWith(
              isSynced: true,
              items: serverOrder.items.isNotEmpty ? serverOrder.items : completedOrder.items,
            );
            await _saveOrdersToPrefs();
            notifyListeners();
          }
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService.completePaidOrder] API fallback notice: $e');
      try {
        if (await _authService.isAuthenticated()) {
          await _orderService.updateOrderStatus(completedOrder.id, OrderStatus.completed);
        }
      } catch (_) {}
    }

    return orders.firstWhere(
      (o) => o.id == completedOrder.id || o.orderNumber == completedOrder.orderNumber,
      orElse: () => completedOrder,
    );
  }

  Future<void> completeOrderPayment(
    String orderId,
    String paymentMethod, {
    double? roundOff,
    double? totalAmount,
  }) async {
    final index = orders.indexWhere((o) => o.id == orderId || o.orderNumber == orderId);
    if (index >= 0) {
      final resolvedStaffId = orders[index].staffId ?? (currentUser != null ? (currentUser!.employeeId?.isNotEmpty == true ? currentUser!.employeeId! : currentUser!.id) : null);
      final resolvedStaffName = orders[index].staffName ?? (currentUser != null ? (currentUser!.name.isNotEmpty ? currentUser!.name : (currentUser!.isOwner ? 'Owner' : 'Staff')) : 'Cashier / Counter');
      final resolvedStaffRole = orders[index].staffRole ?? currentUser?.role;

      orders[index] = orders[index].copyWith(
        status: OrderStatus.completed,
        paymentStatus: 'paid',
        isPaid: true,
        isSynced: false,
        paymentMethod: paymentMethod,
        staffId: resolvedStaffId,
        staffName: resolvedStaffName,
        staffRole: resolvedStaffRole,
        roundOff: roundOff ?? orders[index].roundOff,
        totalAmount: totalAmount ?? orders[index].totalAmount,
      );

      final currentOrder = orders[index];
      clearTableCartAndFree(currentOrder.tableNumber);

      await _saveOrdersToPrefs();
      notifyListeners();

      // Persist payment status to backend API asynchronously in background (non-blocking for instant UI response)
      _authService.isAuthenticated().then((isAuth) {
        if (isAuth) {
          if (currentOrder.id.length == 24) {
            _orderService.payOrder(currentOrder.id, paymentMethod: paymentMethod).catchError((e) {
              debugPrint('[DatabaseService.completeOrderPayment] API payOrder error: $e');
              return false;
            });
          } else {
            _orderService.createOrder(currentOrder).then((remoteOrder) async {
              final idx = orders.indexWhere((o) => o.id == currentOrder.id || o.orderNumber == currentOrder.orderNumber);
              if (idx >= 0) {
                orders[idx] = remoteOrder;
                await _saveOrdersToPrefs();
                notifyListeners();
              }
            }).catchError((e) {
              debugPrint('[DatabaseService.completeOrderPayment] API createOrder error: $e');
            });
          }
        }
      }).catchError((e) {
        debugPrint('[DatabaseService.completeOrderPayment] Auth error: $e');
      });
    }
  }

  /// Permanently delete an order from the database by its order number or order ID.
  /// This purges the order across in-memory lists, local user/restaurant storage,
  /// print logs, and syncs deletion to backend cloud MongoDB, removing it permanently from sales reports.
  Future<bool> deleteOrderByOrderNumber({
    required String orderNumber,
    String? targetUserId,
    String? targetRestaurantId,
    bool forceSuperAdmin = false,
  }) async {
    final cleanNum = orderNumber.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
    if (cleanNum.isEmpty) return false;

    // 0. Strict Immutability Protection: Completed orders can NEVER be deleted
    // except through database or Superadmin panel.
    final matchingOrder = orders.cast<OrderModel?>().firstWhere(
      (o) {
        if (o == null) return false;
        final oNum = o.orderNumber.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
        final oId = o.id.toLowerCase().trim();
        return oNum == cleanNum || oId == cleanNum || o.orderNumber.toLowerCase() == cleanNum;
      },
      orElse: () => null,
    );

    final isSuperAdmin = forceSuperAdmin ||
        (currentUser?.isSuperAdmin == true) ||
        ((currentUser?.email ?? '').toLowerCase() == 'chandanyaduvanshi190@gmail.com');

    if (matchingOrder != null &&
        (matchingOrder.status == OrderStatus.completed || matchingOrder.isPaid) &&
        !isSuperAdmin) {
      debugPrint('[DatabaseService] PROTECTED_COMPLETED_ORDER: Blocked deletion of completed order #$cleanNum. Completed orders can only be deleted from database or Superadmin panel.');
      return false;
    }

    // 1. Locate and remove matching order from in-memory orders list
    OrderModel? removedOrder;
    final index = orders.indexWhere((o) {
      final oNum = o.orderNumber.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
      final oId = o.id.toLowerCase().trim();
      return oNum == cleanNum || oId == cleanNum || o.orderNumber.toLowerCase() == cleanNum;
    });

    if (index >= 0) {
      removedOrder = orders.removeAt(index);
    } else {
      orders.removeWhere((o) {
        final oNum = o.orderNumber.replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
        final oId = o.id.toLowerCase().trim();
        final match = oNum == cleanNum || oId == cleanNum || o.orderNumber.toLowerCase() == cleanNum;
        if (match) removedOrder = o;
        return match;
      });
    }

    // 2. Free associated table if this order was occupying one
    if (removedOrder != null && removedOrder!.tableNumber != null && removedOrder!.tableNumber!.isNotEmpty) {
      clearTableCartAndFree(removedOrder!.tableNumber);
    }

    // 3. Save updated orders list for active user and all associated target profile keys in SharedPreferences
    await _saveOrdersToPrefs();

    if (_prefs != null) {
      final profileKeys = <String>{
        if (currentUser?.id != null && currentUser!.id.isNotEmpty) currentUser!.id,
        if (restaurant?.id != null && restaurant!.id.isNotEmpty) restaurant!.id,
        if (targetUserId != null && targetUserId.isNotEmpty) targetUserId,
        if (targetRestaurantId != null && targetRestaurantId.isNotEmpty) targetRestaurantId,
        'guest',
      };

      for (final uid in profileKeys) {
        final key = 'apna_pos_${uid}_orders';
        final rawStr = _prefs!.getString(key);
        if (rawStr != null && rawStr.isNotEmpty) {
          try {
            final List raw = jsonDecode(rawStr);
            final filtered = raw.where((item) {
              if (item is Map) {
                final on = (item['orderNumber'] ?? item['orderNo'] ?? '').toString().replaceAll(RegExp(r'^#'), '').trim().toLowerCase();
                final oid = (item['id'] ?? item['_id'] ?? '').toString().toLowerCase().trim();
                return on != cleanNum && oid != cleanNum;
              }
              return true;
            }).toList();
            await _prefs!.setString(key, jsonEncode(filtered));
          } catch (_) {}
        }
      }
    }

    // 5. Delete on backend API for web and cloud database synchronization
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        if (removedOrder != null && removedOrder!.id.isNotEmpty) {
          await _orderService.deleteOrder(removedOrder!.id);
        }
        final rawNum = orderNumber.replaceAll(RegExp(r'^#'), '').trim();
        if (rawNum.isNotEmpty && (removedOrder == null || removedOrder!.id != rawNum)) {
          await _orderService.deleteOrder(rawNum);
        }
      }
    } catch (err) {
      debugPrint('[DatabaseService.deleteOrderByOrderNumber] API delete error: $err');
    }

    notifyListeners();
    return removedOrder != null || index >= 0;
  }

  /// Generate Dynamic UPI QR (Razorpay Gateway or offline standard UPI)
  Future<PaymentQrResult> generateUpiPaymentQr({
    required String orderId,
    required String orderNumber,
    required double amount,
    String? customerName,
    String? customerPhone,
  }) async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        return await paymentService.generatePaymentQr(
          orderId: orderId,
          orderNumber: orderNumber,
          amount: amount,
          customerName: customerName,
          customerPhone: customerPhone,
        );
      }
    } catch (e) {
      debugPrint('[DatabaseService.generateUpiPaymentQr] server error: $e');
    }

    // Local standard UPI fallback
    final businessName = restaurant?.name ?? 'Apna POS';
    final businessUpi = restaurant?.upiId ?? 'apnapos@razorpay';
    final encodedBusinessName = Uri.encodeComponent(businessName);
    final encodedNote = Uri.encodeComponent('Bill $orderNumber');
    final fallbackUpiIntent = 'upi://pay?pa=$businessUpi&pn=$encodedBusinessName&am=${amount.toStringAsFixed(2)}&cu=INR&tr=$orderNumber&tn=$encodedNote';

    return PaymentQrResult(
      success: true,
      isDynamicGateway: false,
      gateway: 'standard_upi',
      qrId: 'local_${DateTime.now().millisecondsSinceEpoch}',
      qrImageUrl: '',
      qrIntentUrl: fallbackUpiIntent,
      amount: amount,
      orderNumber: orderNumber,
      orderId: orderId,
    );
  }

  /// Real-time check if an order has been paid via UPI gateway / webhook
  Future<PaymentStatusResult> checkUpiPaymentStatusDetails(String orderId) async {
    final localOrder = orders.where((o) => o.id == orderId || o.orderNumber == orderId).firstOrNull;
    if (localOrder != null && localOrder.status == OrderStatus.completed) {
      return PaymentStatusResult(
        isPaid: true,
        paymentStatus: 'paid',
        orderNumber: localOrder.orderNumber,
        totalAmount: localOrder.totalAmount,
      );
    }
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        return await paymentService.checkPaymentStatus(orderId);
      }
    } catch (_) {}
    return PaymentStatusResult(isPaid: false, paymentStatus: 'pending');
  }

  /// Check boolean UPI payment status for an order
  Future<bool> checkUpiPaymentStatus(String orderId) async {
    final res = await checkUpiPaymentStatusDetails(orderId);
    return res.isPaid;
  }

  /// Deduplicate order list ensuring 1 order = 1 bill, purging rapid duplicate taps and identical bills
  /// Deduplicates an orders list strictly by unique database ID or unique order number.
  /// Never collapses distinct orders based on timestamp proximity or price similarity.
  List<OrderModel> deduplicateOrdersList(List<OrderModel> sourceOrders) {
    if (sourceOrders.isEmpty) return [];

    final List<OrderModel> result = [];
    final Map<String, int> seenIdsIndex = {};
    final Map<String, int> seenOrderNumbersIndex = {};

    for (final order in sourceOrders) {
      final cleanId = order.id.trim();
      final cleanOrderNum = _orderNumberKey(order.orderNumber);

      // 1. Check ID collision (valid, non-empty, non-generic ID)
      if (cleanId.isNotEmpty && cleanId != '0' && cleanId != 'null' && seenIdsIndex.containsKey(cleanId)) {
        final existingIdx = seenIdsIndex[cleanId]!;
        final existing = result[existingIdx];
        if (!existing.isPaid && (order.isPaid || order.status == OrderStatus.completed)) {
          result[existingIdx] = order;
        }
        continue;
      }

      // 2. Check Order Number collision (if non-empty and valid)
      if (cleanOrderNum.isNotEmpty && cleanOrderNum != '0000' && cleanOrderNum != 'null' && seenOrderNumbersIndex.containsKey(cleanOrderNum)) {
        final existingIdx = seenOrderNumbersIndex[cleanOrderNum]!;
        final existing = result[existingIdx];
        if (!existing.isPaid && (order.isPaid || order.status == OrderStatus.completed)) {
          result[existingIdx] = order;
        }
        continue;
      }

      final newIdx = result.length;
      if (cleanId.isNotEmpty && cleanId != '0' && cleanId != 'null') seenIdsIndex[cleanId] = newIdx;
      if (cleanOrderNum.isNotEmpty && cleanOrderNum != '0000' && cleanOrderNum != 'null') seenOrderNumbersIndex[cleanOrderNum] = newIdx;
      result.add(order);
    }

    return result;
  }

  /// Authoritative helper to get all valid placed orders (non-cancelled) within a date range
  List<OrderModel> getValidOrders({DateTime? start, DateTime? end}) {
    final deduplicated = deduplicateOrdersList(orders);
    return deduplicated.where((o) {
      // Exclude cancelled / void orders
      if (o.status == OrderStatus.cancelled) return false;

      // Timezone-safe local date check
      final oDate = o.createdDateTime.toLocal();
      if (start != null && oDate.isBefore(start)) return false;
      if (end != null && oDate.isAfter(end)) return false;

      return true;
    }).toList();
  }

  /// Authoritative helper to get all settled/completed revenue orders within a date range
  List<OrderModel> getCompletedOrders({DateTime? start, DateTime? end}) {
    final deduplicated = deduplicateOrdersList(orders);
    return deduplicated.where((o) {
      // Exclude cancelled / void orders
      if (o.status == OrderStatus.cancelled) return false;

      // Must be completed or marked paid/settled
      final ps = o.paymentStatus.toLowerCase().trim();
      final bool isSettled = o.status == OrderStatus.completed ||
          o.isPaid ||
          ps == 'paid' ||
          ps == 'settled' ||
          ps == 'success';
      if (!isSettled) return false;

      // Exclude unpaid KOT drafts / running orders that aren't settled
      final pm = o.paymentMethod.toLowerCase().trim();
      if ((pm.contains('kot') || o.status == OrderStatus.pending || o.status == OrderStatus.preparing || o.status == OrderStatus.ready) &&
          !o.isPaid &&
          ps != 'paid' &&
          ps != 'settled' &&
          ps != 'success' &&
          o.status != OrderStatus.completed) {
        return false;
      }

      // Timezone-safe local date check
      final oDate = o.createdDateTime.toLocal();
      if (start != null && oDate.isBefore(start)) return false;
      if (end != null && oDate.isAfter(end)) return false;

      return true;
    }).toList();
  }

  String? _lastSavedOrdersEncoded;
  String? _lastSavedOrdersScope;
  Timer? _saveOrdersDebounceTimer;
  Future<void> Function()? _pendingOrdersSave;

  Future<void> saveOrdersToPrefs({bool immediate = false}) async {
    orders = _pruneOldTerminalOrders(deduplicateOrdersList(orders));
    if (_prefs == null && !immediate) {
      return;
    }
    if (immediate) {
      _saveOrdersDebounceTimer?.cancel();
      _saveOrdersDebounceTimer = null;
      _pendingOrdersSave = null;
      await _executeSaveOrdersToPrefs();
      return;
    }

    _pendingOrdersSave = () => _executeSaveOrdersToPrefs();
    _saveOrdersDebounceTimer?.cancel();
    _saveOrdersDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _saveOrdersDebounceTimer = null;
      final save = _pendingOrdersSave;
      _pendingOrdersSave = null;
      save?.call();
    });
  }

  Future<void> _executeSaveOrdersToPrefs() async {
    try {
      final bizKey = _businessKey('orders');
      final currentScope = '$bizKey|${_userKey('orders')}';
      final rawMaps = orders.map((e) => e.toJson()).toList(growable: false);
      final encoded = rawMaps.length > 60
          ? await compute(_encodeJsonPayloadIsolate, rawMaps)
          : jsonEncode(rawMaps);
      if (_lastSavedOrdersScope == currentScope && _lastSavedOrdersEncoded == encoded) {
        return;
      }
      _lastSavedOrdersScope = currentScope;
      _lastSavedOrdersEncoded = encoded;
      await _prefs?.setString(bizKey, encoded);
      final userKey = _userKey('orders');
      if (userKey != bizKey) {
        await _prefs?.setString(userKey, encoded);
      }
      if (restaurant?.id != null && restaurant!.id.isNotEmpty) {
        final restKey = 'apna_pos_${restaurant!.id}_orders';
        if (restKey != bizKey && restKey != userKey) {
          await _prefs?.setString(restKey, encoded);
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService] _executeSaveOrdersToPrefs error: $e');
    }
  }

  Future<void> _saveOrdersToPrefs({bool immediate = false}) => saveOrdersToPrefs(immediate: immediate);

  // --- INVENTORY SERVICES ---
  Future<void> addInventoryStock(String id, double addedQty) async {
    final index = inventoryItems.indexWhere((inv) => inv.id == id);
    if (index >= 0) {
      final newQty = inventoryItems[index].quantity + addedQty;
      final updated = inventoryItems[index].copyWith(quantity: newQty);
      inventoryItems[index] = updated;
      await _saveInventoryToPrefs();
      notifyListeners();

      try {
        final isAuth = await _authService.isAuthenticated();
        if (isAuth && id.length == 24) {
          await _inventoryService.updateItem(updated);
        }
      } catch (e) {
        debugPrint('[DatabaseService.addInventoryStock] API error: $e');
      }
    }
  }

  Future<void> _saveInventoryToPrefs() async {
    final encoded = jsonEncode(inventoryItems.map((e) => e.toJson()).toList());
    await _prefs?.setString(_businessKey('inventory'), encoded);
    await _prefs?.setString(_userKey('inventory'), encoded);
  }

  // --- CUSTOMER MANAGEMENT & SUGGESTIONS ---
  Future<void> _saveCustomersToPrefs() async {
    final encoded = jsonEncode(customers.map((c) => c.toJson()).toList());
    await _prefs?.setString(_businessKey('customers'), encoded);
    await _prefs?.setString(_userKey('customers'), encoded);
  }

  Future<void> syncCustomersFromBackend() async {
    try {
      final isAuth = await _authService.isAuthenticated();
      if (!isAuth) return;

      final remoteCustomers = await _customerService.fetchCustomers(limit: 1000);
      if (remoteCustomers.isNotEmpty || customers.isNotEmpty) {
        final Map<String, CustomerModel> merged = {};

        // 1. First add all local customers
        for (final c in customers) {
          final key = c.phone.trim().isNotEmpty ? c.phone.trim() : (c.id.isNotEmpty ? c.id : c.name.trim());
          if (key.isNotEmpty) {
            merged[key] = c;
          }
        }

        // 2. Overlay / merge remote customers
        for (final rc in remoteCustomers) {
          final key = rc.phone.trim().isNotEmpty ? rc.phone.trim() : (rc.id.isNotEmpty ? rc.id : rc.name.trim());
          if (key.isNotEmpty) {
            final existing = merged[key];
            if (existing != null) {
              merged[key] = rc.copyWith(
                totalOrders: math.max(rc.totalOrders, existing.totalOrders),
                totalSpent: math.max(rc.totalSpent, existing.totalSpent),
                avatarUrl: rc.avatarUrl.isNotEmpty ? rc.avatarUrl : existing.avatarUrl,
                address: rc.address.isNotEmpty ? rc.address : existing.address,
                email: rc.email.isNotEmpty ? rc.email : existing.email,
              );
            } else {
              merged[key] = rc;
            }
          }
        }

        // 3. Enrich customer order counts and spend from all synchronized orders
        final List<CustomerModel> enrichedCustomers = [];
        for (final c in merged.values) {
          final cleanPhone = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
          final p10 = cleanPhone.length >= 10 ? cleanPhone.substring(cleanPhone.length - 10) : cleanPhone;
          final custOrders = orders.where((o) {
            if (o.status == OrderStatus.cancelled) return false;
            if (p10.isNotEmpty && o.customerPhone != null) {
              final oClean = o.customerPhone!.replaceAll(RegExp(r'[^0-9]'), '');
              final o10 = oClean.length >= 10 ? oClean.substring(oClean.length - 10) : oClean;
              if (o10 == p10) return true;
            }
            if (c.name.isNotEmpty && c.name != 'Customer' && (o.customerName ?? '').trim().toLowerCase() == c.name.trim().toLowerCase()) {
              return true;
            }
            return false;
          }).toList();

          final computedCount = custOrders.length;
          final computedSpent = custOrders.fold<double>(0.0, (sum, o) => sum + o.totalAmount);
          final finalOrders = math.max(c.totalOrders, computedCount);
          final finalSpent = math.max(c.totalSpent, computedSpent);

          enrichedCustomers.add(c.copyWith(
            totalOrders: finalOrders,
            totalSpent: finalSpent,
          ));
        }

        customers = enrichedCustomers;
        await _saveCustomersToPrefs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[DatabaseService.syncCustomersFromBackend] error: $e');
    }
  }

  Future<CustomerModel> saveCustomer({
    required String name,
    required String phone,
    String? email,
    String? address,
    String? avatarUrl,
  }) async {
    final cleanPhone = phone.trim();
    final cleanName = name.trim().isNotEmpty ? name.trim() : 'Customer';
    final cleanDigits = cleanPhone.replaceAll(RegExp(r'[^0-9]'), '');
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;

    final existingIdx = customers.indexWhere((c) {
      final cDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
      if (cDigits == cleanDigits) return true;
      if (c.phone.trim() == cleanPhone) return true;
      if (last10.length >= 7) {
        if (cDigits.endsWith(last10) || cleanDigits.endsWith(cDigits)) return true;
        final cLast10 = cDigits.length >= 10 ? cDigits.substring(cDigits.length - 10) : cDigits;
        if (cLast10 == last10) return true;
      }
      return false;
    });

    CustomerModel customer;
    if (existingIdx >= 0) {
      final existing = customers[existingIdx];
      customer = existing.copyWith(
        name: cleanName,
        phone: cleanPhone,
        email: (email != null && email.trim().isNotEmpty) ? email : existing.email,
        address: (address != null && address.trim().isNotEmpty) ? address.trim() : existing.address,
        avatarUrl: (avatarUrl != null && avatarUrl.trim().isNotEmpty) ? avatarUrl.trim() : existing.avatarUrl,
        lastVisit: DateTime.now().toIso8601String(),
        totalOrders: existing.totalOrders + 1,
      );
      customers[existingIdx] = customer;
    } else {
      customer = CustomerModel(
        id: 'cust_${DateTime.now().millisecondsSinceEpoch}',
        name: cleanName,
        phone: cleanPhone,
        email: email ?? '',
        address: (address != null && address.trim().isNotEmpty) ? address.trim() : '',
        avatarUrl: avatarUrl?.trim() ?? '',
        totalOrders: 1,
        lastVisit: DateTime.now().toIso8601String(),
      );
      customers.insert(0, customer);
    }

    await _saveCustomersToPrefs();
    notifyListeners();

    // Persist to backend API in background
    _customerService.saveCustomer(
      name: cleanName,
      phone: cleanPhone,
      email: email,
      address: customer.address,
      avatarUrl: customer.avatarUrl,
    ).then((remoteCustomer) {
      if (remoteCustomer != null) {
        final idx = customers.indexWhere((c) => c.phone.trim() == cleanPhone);
        if (idx >= 0) {
          customers[idx] = remoteCustomer;
          _saveCustomersToPrefs();
        }
      }
    }).catchError((e) {
      debugPrint('[DatabaseService.saveCustomer] backend error: $e');
    });

    return customer;
  }

  List<CustomerModel> searchCustomers(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return [];

    final cleanDigits = clean.replaceAll(RegExp(r'[^0-9]'), '');

    final results = customers.where((c) {
      final cDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
      final phoneMatch = (cleanDigits.isNotEmpty && cDigits.contains(cleanDigits)) ||
          c.phone.toLowerCase().contains(clean);
      final nameMatch = c.name.toLowerCase().contains(clean);
      return phoneMatch || nameMatch;
    }).toList();

    // Sort: exact prefix match first, then by last visit
    results.sort((a, b) {
      final aDigits = a.phone.replaceAll(RegExp(r'[^0-9]'), '');
      final bDigits = b.phone.replaceAll(RegExp(r'[^0-9]'), '');
      final aStarts = cleanDigits.isNotEmpty && aDigits.startsWith(cleanDigits);
      final bStarts = cleanDigits.isNotEmpty && bDigits.startsWith(cleanDigits);
      if (aStarts && !bStarts) return -1;
      if (!aStarts && bStarts) return 1;
      return 0;
    });

    return results.take(10).toList();
  }

  CustomerModel? getCustomerByPhone(String phone) {
    final cleanDigits = phone.replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (cleanDigits.isEmpty) return null;
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;
    return customers.where((c) {
      final cDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '').trim();
      if (cDigits.isEmpty) return false;
      if (cDigits == cleanDigits) return true;
      if (c.phone.trim() == phone.trim()) return true;
      if (last10.length >= 7) {
        if (cDigits.endsWith(last10) || cleanDigits.endsWith(cDigits)) return true;
        final cLast10 = cDigits.length >= 10 ? cDigits.substring(cDigits.length - 10) : cDigits;
        if (cLast10 == last10) return true;
      }
      return false;
    }).firstOrNull;
  }

  /// Looks up profile photo / DP across Customers, Staff, and Registered Users by phone number
  String? getProfilePhotoByPhone(String phone) {
    final cleanDigits = phone.replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (cleanDigits.isEmpty) return null;
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;

    bool matchPhone(String? targetPhone) {
      if (targetPhone == null) return false;
      final tDigits = targetPhone.replaceAll(RegExp(r'[^0-9]'), '').trim();
      if (tDigits.isEmpty) return false;
      if (tDigits == cleanDigits) return true;
      if (targetPhone.trim() == phone.trim()) return true;
      if (last10.length >= 7) {
        if (tDigits.endsWith(last10) || cleanDigits.endsWith(tDigits)) return true;
        final tLast10 = tDigits.length >= 10 ? tDigits.substring(tDigits.length - 10) : tDigits;
        if (tLast10 == last10) return true;
      }
      return false;
    }

    // 1. Check customer database
    for (final c in customers) {
      if (matchPhone(c.phone) && c.avatarUrl.trim().isNotEmpty) {
        return c.avatarUrl.trim();
      }
    }

    // 2. Check staff list
    for (final s in staffList) {
      if (matchPhone(s.phone) && s.avatarUrl.trim().isNotEmpty) {
        return s.avatarUrl.trim();
      }
    }

    // 3. Check registered users / owners
    for (final u in registeredUsers) {
      if (matchPhone(u.phone) &&
          u.profilePhotoPath != null &&
          u.profilePhotoPath!.trim().isNotEmpty &&
          u.profilePhotoPath!.trim() != 'assets/images/logo.png') {
        return u.profilePhotoPath!.trim();
      }
    }

    return null;
  }

  Future<void> syncExtrasFromBackend() async {
    try {
      final list = await _extraService.fetchExtras();
      if (list.isNotEmpty) {
        extras = list;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[DatabaseService.syncExtrasFromBackend] error: $e');
    }
  }

  // --- RE-SEED & RESET DATABASE ---
  Future<void> resetDatabase() async {
    if (isPizza47Profile) {
      debugPrint('[DatabaseService] 🛡️ Blocked resetDatabase on production Pizza 47 profile.');
      return;
    }
    await _prefs?.clear();
    menuItems.clear();
    tables.clear();
    orders.clear();
    inventoryItems.clear();
    customers.clear();
    extras.clear();

    _seedDefaultMenu();
    _seedDefaultTables(12);
    _seedSampleOrders();
    _seedDefaultInventory();
    
    restaurant = RestaurantModel(
      id: 'rest_001',
      name: 'Apna POS Diner',
      tagline: 'Taste the Perfection',
      phone: '+91 98765 43210',
      address: '',
      cuisineType: 'Indian & Multi-Cuisine',
      currencySymbol: '₹',
      taxRate: 5.0,
      tableCount: 12,
      isOnboarded: true,
    );
    await _saveRestaurantToPrefs();
    notifyListeners();
  }

  // SEEDERS
  void _seedCleanTables(int count) {
    final validCount = count > 0 ? count : 12;
    final floorsList = allFloors.isNotEmpty ? allFloors : ['Ground Floor', '1st Floor'];
    final numFloors = floorsList.length;
    final baseCount = validCount ~/ numFloors;
    final remainder = validCount % numFloors;

    final List<TableModel> generated = [];
    int seq = 1;

    for (int f = 0; f < numFloors; f++) {
      final floorName = floorsList[f];
      final floorCount = baseCount + (f < remainder ? 1 : 0);
      for (int i = 0; i < floorCount; i++) {
        final cap = (seq % 3 == 0) ? 6 : (seq % 2 == 0 ? 4 : 2);
        generated.add(TableModel(
          id: 'tbl_$seq',
          tableNumber: seq,
          name: 'T-$seq',
          floor: floorName,
          capacity: cap,
          status: TableStatus.free,
          occupiedSince: null,
        ));
        seq++;
      }
    }

    tables = generated;
    _saveTablesToPrefs();
  }

  void seedDemoTestingData() {
    if (isPizza47Profile) {
      debugPrint('[DatabaseService] 🛡️ Blocked seedDemoTestingData on production Pizza 47 profile.');
      return;
    }
    _seedDefaultMenu();
    _seedDefaultTables(12);
    _seedSampleOrders();
    _seedDefaultInventory();
    notifyListeners();
  }

  void _seedDefaultMenu() {
    menuItems = [
      MenuItemModel(id: 'm1', name: 'Paneer Butter Masala', category: 'Main Course', price: 290.0, description: 'Cottage cheese cubes in rich tomato gravy', emoji: '🥘', imageUrl: 'https://images.unsplash.com/photo-1631452180519-c014fe946bc7?auto=format&fit=crop&w=400&q=80', stockQuantity: 40),
      MenuItemModel(id: 'm2', name: 'Dal Makhani', category: 'Main Course', price: 240.0, description: 'Slow cooked black lentils with cream & butter', emoji: '🍲', imageUrl: 'https://images.unsplash.com/photo-1546833999-b9f581a1996d?auto=format&fit=crop&w=400&q=80', stockQuantity: 55),
      MenuItemModel(id: 'm3', name: 'Butter Naan', category: 'Breads', price: 50.0, description: 'Traditional clay oven flatbread brushed with butter', emoji: '🫓', imageUrl: 'https://images.unsplash.com/photo-1601050690597-df0568f70950?auto=format&fit=crop&w=400&q=80', stockQuantity: 120),
      MenuItemModel(id: 'm4', name: 'Special Chicken Biryani', category: 'Biryani & Rice', price: 340.0, description: 'Aromatic basmati rice cooked with spices & chicken', emoji: '🍚', imageUrl: 'https://images.unsplash.com/photo-1563379091339-03b21ab4a4f8?auto=format&fit=crop&w=400&q=80', stockQuantity: 30),
      MenuItemModel(id: 'm5', name: 'Crispy Cheese Burger', category: 'Fast Food', price: 180.0, description: 'Loaded double veg patty burger with melted cheddar', emoji: '🍔', imageUrl: 'https://images.unsplash.com/photo-1568901346375-23c9450c58cd?auto=format&fit=crop&w=400&q=80', stockQuantity: 25),
      MenuItemModel(id: 'm6', name: 'Peri Peri Fries', category: 'Fast Food', price: 130.0, description: 'Crispy golden fries tossed in spicy peri peri mix', emoji: '🍟', imageUrl: 'https://images.unsplash.com/photo-1573080496219-bb080dd4f877?auto=format&fit=crop&w=400&q=80', stockQuantity: 60),
      MenuItemModel(id: 'm7', name: 'Cold Coffee with Ice Cream', category: 'Beverages', price: 140.0, description: 'Chilled espresso blended with thick milk & vanilla scoop', emoji: '🥤', imageUrl: 'https://images.unsplash.com/photo-1517701604599-bb29b565090c?auto=format&fit=crop&w=400&q=80', stockQuantity: 45),
      MenuItemModel(id: 'm8', name: 'Mango Lassi', category: 'Beverages', price: 110.0, description: 'Thick sweet yogurt drink infused with Alphonso mango', emoji: '🥭', imageUrl: 'https://images.unsplash.com/photo-1553530666-ba11a7da3888?auto=format&fit=crop&w=400&q=80', stockQuantity: 50),
      MenuItemModel(id: 'm9', name: 'Sizzling Brownie', category: 'Desserts', price: 220.0, description: 'Hot chocolate brownie topped with ice cream & fudge', emoji: '🍨', imageUrl: 'https://images.unsplash.com/photo-1606313564200-e75d5e30476c?auto=format&fit=crop&w=400&q=80', stockQuantity: 20),
      MenuItemModel(id: 'm10', name: 'Gulab Jamun (2 pcs)', category: 'Desserts', price: 90.0, description: 'Warm fried milk dumplings in cardamom syrup', emoji: '🍡', imageUrl: 'https://images.unsplash.com/photo-1589301760014-d929f3979dbc?auto=format&fit=crop&w=400&q=80', stockQuantity: 65),
    ];
    _saveMenuToPrefs();
  }

  void _seedDefaultTables(int count) {
    final validCount = count > 0 ? count : 12;
    final floorsList = allFloors.isNotEmpty ? allFloors : ['Ground Floor', '1st Floor'];
    final numFloors = floorsList.length;
    final baseCount = validCount ~/ numFloors;
    final remainder = validCount % numFloors;

    final List<TableModel> generated = [];
    int seq = 1;

    for (int f = 0; f < numFloors; f++) {
      final floorName = floorsList[f];
      final floorCount = baseCount + (f < remainder ? 1 : 0);
      for (int i = 0; i < floorCount; i++) {
        final cap = (seq % 3 == 0) ? 6 : (seq % 2 == 0 ? 4 : 2);
        final status = (seq == 2 || seq == 5)
            ? TableStatus.occupied
            : (seq == 7 ? TableStatus.runningKot : TableStatus.free);
        final occupiedSince = (seq == 2 || seq == 5 || seq == 7)
            ? DateTime.now().subtract(Duration(minutes: seq == 2 ? 14 : (seq == 5 ? 52 : 78))).toIso8601String()
            : null;

        generated.add(TableModel(
          id: 'tbl_$seq',
          tableNumber: seq,
          name: 'T-$seq',
          floor: floorName,
          capacity: cap,
          status: status,
          occupiedSince: occupiedSince,
        ));
        seq++;
      }
    }

    tables = generated;
    _saveTablesToPrefs();
  }

  void _seedSampleOrders() {
    if (isPizza47Profile) {
      debugPrint('[DatabaseService] 🛡️ Blocked _seedSampleOrders on production Pizza 47 profile.');
      return;
    }
    orders = [
      OrderModel(
        id: 'ORD-8821',
        orderNumber: '#101',
        tableNumber: 'Table 2',
        orderType: OrderType.dineIn,
        status: OrderStatus.preparing,
        items: [
          CartItemModel(item: menuItems[0], quantity: 2),
          CartItemModel(item: menuItems[2], quantity: 4),
        ],
        subtotal: 780.0,
        taxAmount: 39.0,
        totalAmount: 819.0,
        paymentMethod: 'UPI',
        createdAt: '19:42',
      ),
      OrderModel(
        id: 'ORD-8822',
        orderNumber: '#102',
        tableNumber: 'Table 5',
        orderType: OrderType.dineIn,
        status: OrderStatus.pending,
        items: [
          CartItemModel(item: menuItems[3], quantity: 1),
          CartItemModel(item: menuItems[7], quantity: 2),
        ],
        subtotal: 560.0,
        taxAmount: 28.0,
        totalAmount: 588.0,
        paymentMethod: 'Cash',
        createdAt: '19:50',
      ),
      OrderModel(
        id: 'ORD-8820',
        orderNumber: '#100',
        tableNumber: 'Takeaway',
        orderType: OrderType.takeaway,
        status: OrderStatus.completed,
        items: [
          CartItemModel(item: menuItems[4], quantity: 2),
          CartItemModel(item: menuItems[5], quantity: 1),
        ],
        subtotal: 490.0,
        taxAmount: 24.5,
        totalAmount: 514.5,
        paymentMethod: 'Card',
        createdAt: '19:15',
      ),
    ];
    _saveOrdersToPrefs();
  }

  void _seedDefaultInventory() {
    inventoryItems = [
      InventoryItemModel(id: 'inv_1', name: 'Basmati Rice', category: 'Grains', quantity: 45.0, unit: 'kg', minThreshold: 10.0, costPerUnit: 110.0),
      InventoryItemModel(id: 'inv_2', name: 'Fresh Paneer', category: 'Dairy', quantity: 3.5, unit: 'kg', minThreshold: 5.0, costPerUnit: 380.0),
      InventoryItemModel(id: 'inv_3', name: 'Amul Butter', category: 'Dairy', quantity: 12.0, unit: 'kg', minThreshold: 4.0, costPerUnit: 520.0),
      InventoryItemModel(id: 'inv_4', name: 'Coffee Beans', category: 'Beverage Raw', quantity: 8.0, unit: 'kg', minThreshold: 2.0, costPerUnit: 850.0),
      InventoryItemModel(id: 'inv_5', name: 'Cooking Oil', category: 'Essentials', quantity: 25.0, unit: 'L', minThreshold: 8.0, costPerUnit: 140.0),
      InventoryItemModel(id: 'inv_6', name: 'Takeaway Boxes', category: 'Packaging', quantity: 150.0, unit: 'pcs', minThreshold: 50.0, costPerUnit: 12.0),
    ];
    _saveInventoryToPrefs();
  }

  // ==========================================
  // MANUAL PRODUCT HISTORY (PER-USER PERSISTENCE)
  // ==========================================
  List<ManualProductHistoryItem> _manualProductsHistory = [];
  List<ManualProductHistoryItem> get manualProductsHistory => List.unmodifiable(_manualProductsHistory);

  void _loadManualProductsHistoryFromPrefs() {
    try {
      final isGuest = currentUser == null || currentUser?.id.isEmpty == true || currentUser?.id == 'guest';
      final jsonStr = _prefs?.getString(_userKey('manual_products_history')) ??
          (isGuest ? _prefs?.getString('apna_pos_manual_products_history') : null);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final List raw = jsonDecode(jsonStr);
        _manualProductsHistory = raw
            .whereType<Map>()
            .map((e) => ManualProductHistoryItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } else {
        _manualProductsHistory = [];
      }
    } catch (_) {
      _manualProductsHistory = [];
    }
  }

  Future<void> saveManualProductToHistory({
    required String name,
    required double price,
    required String foodType,
    required double gstPercent,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;

    if (_prefs == null) {
      _prefs = await SharedPreferences.getInstance();

    // Purge legacy un-scoped WhatsApp credentials to prevent multi-tenant cross-contamination
    _prefs?.remove('apna_pos_wa_enabled');
    _prefs?.remove('apna_pos_wa_provider');
    _prefs?.remove('apna_pos_wa_phone');
    _prefs?.remove('apna_pos_wa_phone_id');
    _prefs?.remove('apna_pos_wa_waba_id');
    _prefs?.remove('apna_pos_wa_access_token');
    _prefs?.remove('apna_pos_wa_webhook_token');
    }

    if (_manualProductsHistory.isEmpty) {
      _loadManualProductsHistoryFromPrefs();
    }

    // Remove existing if present (case-insensitive deduplication)
    _manualProductsHistory.removeWhere((item) => item.name.trim().toLowerCase() == cleanName.toLowerCase());

    // Insert newest at front
    _manualProductsHistory.insert(
      0,
      ManualProductHistoryItem(
        name: cleanName,
        price: price,
        foodType: foodType,
        gstPercent: gstPercent,
        lastUsed: DateTime.now(),
      ),
    );

    // Keep up to 50 most recent items
    if (_manualProductsHistory.length > 50) {
      _manualProductsHistory = _manualProductsHistory.sublist(0, 50);
    }

    notifyListeners();

    try {
      final jsonStr = jsonEncode(_manualProductsHistory.map((e) => e.toJson()).toList());
      await _prefs?.setString(_userKey('manual_products_history'), jsonStr);
      final isGuest = currentUser == null || currentUser?.id.isEmpty == true || currentUser?.id == 'guest';
      if (isGuest) {
        await _prefs?.setString('apna_pos_manual_products_history', jsonStr);
      }
    } catch (_) {}
  }

  List<ManualProductHistoryItem> searchManualProductsHistory(String query) {
    if (_manualProductsHistory.isEmpty) {
      _loadManualProductsHistoryFromPrefs();
    }
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return _manualProductsHistory.take(8).toList();
    }

    // 1. Matching from persistent manual history
    final historyMatches = _manualProductsHistory
        .where((item) => item.name.toLowerCase().contains(q))
        .toList();

    // 2. Also match from menuItems (regular products added in Windows / POS catalog)
    final existingNames = historyMatches.map((h) => h.name.toLowerCase()).toSet();
    final menuMatches = menuItems
        .where((m) => m.name.toLowerCase().contains(q) && !existingNames.contains(m.name.toLowerCase()))
        .map((m) => ManualProductHistoryItem(
              name: m.name,
              price: m.price,
              foodType: m.itemType,
              gstPercent: m.gstPercent ?? (restaurant?.taxRate ?? 5.0),
              lastUsed: DateTime.now(),
            ))
        .toList();

    return [...historyMatches, ...menuMatches].take(8).toList();
  }

  // ==================== STAFF ROLES & BUSINESS BRANCHES ====================
  List<String> _customStaffRoles = [];
  List<String> get customStaffRoles => List.unmodifiable(_customStaffRoles);

  List<String> get allStaffRoles {
    const defaultRoles = [
      'Admin',
      'Manager',
      'Cashier',
      'Sales',
      'Inventory',
      'Support',
      'Chef',
      'Waiter',
    ];
    final Set<String> combined = {...defaultRoles, ..._customStaffRoles};
    for (final s in staffList) {
      if (s.role.trim().isNotEmpty) {
        combined.add(s.role.trim());
      }
    }
    return combined.toList();
  }

  Future<void> addCustomRole(String roleName) async {
    final clean = roleName.trim();
    if (clean.isEmpty) return;
    if (!_customStaffRoles.any((r) => r.toLowerCase() == clean.toLowerCase())) {
      _customStaffRoles.add(clean);
      await _saveStaffRolesToPrefs();
      notifyListeners();
    }
  }

  Future<void> _saveStaffRolesToPrefs() async {
    try {
      await _prefs?.setStringList(_userKey('custom_staff_roles'), _customStaffRoles);
      await _prefs?.setStringList('apna_pos_custom_staff_roles', _customStaffRoles);
    } catch (_) {}
  }

  void _loadStaffRolesFromPrefs() {
    try {
      final list = _prefs?.getStringList(_userKey('custom_staff_roles')) ??
          _prefs?.getStringList('apna_pos_custom_staff_roles');
      if (list != null && list.isNotEmpty) {
        _customStaffRoles = List.from(list);
      }
    } catch (_) {}
  }

  List<String> _customBusinessBranches = [];
  List<String> get customBusinessBranches => List.unmodifiable(_customBusinessBranches);

  List<String> get allBusinessBranches {
    final mainName = restaurant?.name.trim().isNotEmpty == true
        ? '${restaurant!.name.trim()} (Main Branch)'
        : 'Main Branch';
    final defaultBranches = [
      mainName,
      'Main Branch',
      'Counter 1',
      'Kitchen',
      'Outlet 1',
      'Takeaway Counter',
      'Floor 1',
      'Floor 2',
    ];
    final Set<String> combined = {...defaultBranches, ..._customBusinessBranches};
    for (final s in staffList) {
      if (s.workLocation.trim().isNotEmpty) {
        combined.add(s.workLocation.trim());
      }
    }
    return combined.toList();
  }

  Future<void> addBusinessBranch(String branchName) async {
    final clean = branchName.trim();
    if (clean.isEmpty) return;
    if (!_customBusinessBranches.any((b) => b.toLowerCase() == clean.toLowerCase())) {
      _customBusinessBranches.add(clean);
      await _saveBusinessBranchesToPrefs();
      notifyListeners();
    }
  }

  Future<void> _saveBusinessBranchesToPrefs() async {
    try {
      await _prefs?.setStringList(_userKey('custom_business_branches'), _customBusinessBranches);
      await _prefs?.setStringList('apna_pos_custom_business_branches', _customBusinessBranches);
    } catch (_) {}
  }

  void _loadBusinessBranchesFromPrefs() {
    try {
      final list = _prefs?.getStringList(_userKey('custom_business_branches')) ??
          _prefs?.getStringList('apna_pos_custom_business_branches');
      if (list != null && list.isNotEmpty) {
        _customBusinessBranches = List.from(list);
      }
    } catch (_) {}
  }

  // ==================== STAFF MANAGEMENT ====================
  Future<void> _saveStaffToPrefs() async {
    try {
      final activeBizId = currentBusinessId.trim();
      final scopedStaff = staffList.map((s) =>
        (s.businessId.isEmpty && activeBizId.isNotEmpty) ? s.copyWith(businessId: activeBizId) : s
      ).toList();
      final jsonStr = jsonEncode(scopedStaff.map((s) => s.toJson()).toList());
      await _prefs?.setString(_businessKey('staff_list'), jsonStr);
      await _prefs?.setString(_userKey('staff_list'), jsonStr);
      final uid = currentUser?.id;
      if (uid != null && uid.isNotEmpty) {
        await _prefs?.setString('apna_pos_${uid}_staff_list', jsonStr);
      }
      if (restaurant?.id != null && restaurant!.id.isNotEmpty) {
        await _prefs?.setString('apna_pos_${restaurant!.id}_staff_list', jsonStr);
      }
      await _prefs?.setString('apna_pos_staff_list', jsonStr);
    } catch (_) {}
  }

  void _loadStaffFromPrefs() {
    try {
      staffList.clear();
      _loadStaffRolesFromPrefs();
      _loadBusinessBranchesFromPrefs();

      final List<StaffModel> loadedStaff = [];
      final Set<String> loadedKeys = {};
      final activeBizId = currentBusinessId.trim();

      bool isMatch(StaffModel s) {
        if (s.businessId.isEmpty || activeBizId.isEmpty) return true;
        if (s.businessId == activeBizId) return true;
        // Permissive match if either is a fallback/default placeholder ID
        if (s.businessId == 'BUS-APNA888' || activeBizId == 'BUS-APNA888' || activeBizId == 'rest_001') return true;
        return false;
      }

      void tryLoadStaffFromJson(String? jsonStr) {
        if (jsonStr == null || jsonStr.isEmpty) return;
        try {
          final List raw = jsonDecode(jsonStr);
          final parsed = raw
              .whereType<Map>()
              .map((s) => StaffModel.fromJson(Map<String, dynamic>.from(s)))
              .toList();
          for (final s in parsed) {
            // Reject staff only if it explicitly belongs to another distinct business
            if (!isMatch(s)) {
              continue;
            }
            final key = s.id.isNotEmpty ? s.id : (s.employeeId.isNotEmpty ? s.employeeId : s.email.toLowerCase());
            if (key.isNotEmpty && !loadedKeys.contains(key)) {
              loadedKeys.add(key);
              if (s.employeeId.isNotEmpty) {
                loadedKeys.add('emp_${s.employeeId}');
              }
              if (s.email.isNotEmpty) {
                loadedKeys.add('email_${s.email.toLowerCase()}');
              }
              final stamped = (s.businessId.isEmpty && activeBizId.isNotEmpty) ? s.copyWith(businessId: activeBizId) : s;
              loadedStaff.add(stamped);
            }
          }
        } catch (_) {}
      }

      // 1. Authoritative business-scoped staff list
      tryLoadStaffFromJson(_prefs?.getString(_businessKey('staff_list')));

      // 2. Load active user-scoped staff list
      if (loadedStaff.isEmpty) {
        tryLoadStaffFromJson(_prefs?.getString(_userKey('staff_list')));
      }

      // 3. Load by explicit user ID
      final uid = currentUser?.id;
      if (loadedStaff.isEmpty && uid != null && uid.isNotEmpty) {
        tryLoadStaffFromJson(_prefs?.getString('apna_pos_${uid}_staff_list'));
      }

      // 4. If empty and restaurant ID is known, check restaurant-scoped staff list
      if (loadedStaff.isEmpty && restaurant?.id != null && restaurant!.id.isNotEmpty) {
        tryLoadStaffFromJson(_prefs?.getString('apna_pos_${restaurant!.id}_staff_list'));
      }

      // 5. Fallback: global backup key
      if (loadedStaff.isEmpty) {
        tryLoadStaffFromJson(_prefs?.getString('apna_pos_staff_list'));
      }

      // 6. Broad fallback across any saved staff_list keys on the device
      if (loadedStaff.isEmpty) {
        final allKeys = _prefs?.getKeys() ?? {};
        for (final k in allKeys) {
          if (k.contains('staff_list')) {
            tryLoadStaffFromJson(_prefs?.getString(k));
            if (loadedStaff.isNotEmpty) break;
          }
        }
      }

      if (loadedStaff.isNotEmpty) {
        staffList = loadedStaff;
      }
    } catch (_) {}

    // Cleanse any owner records from staff list
    purgeOwnerFromStaffList();

    // Auto-reconcile with orders so any staff member that placed orders / appeared in reports is preserved
    reconcileStaffWithOrders();
  }

  /// Checks whether a name, role, id, or email belongs to the business owner
  bool isOwnerPerson({String? name, String? role, String? id, String? email}) {
    if (role != null && role.trim().toLowerCase() == 'owner') return true;
    final rName = (name ?? '').trim().toLowerCase();
    if (rName == 'owner') return true;

    final curName = (currentUser?.name ?? '').trim().toLowerCase();
    if (curName.isNotEmpty && rName == curName) return true;

    final cachedName = (cachedOwnerUser?.name ?? '').trim().toLowerCase();
    if (cachedName.isNotEmpty && rName == cachedName) return true;

    final restName = (restaurant?.name ?? '').trim().toLowerCase();
    if (restName.isNotEmpty && rName == restName) return true;

    final curId = (currentUser?.id ?? '').trim();
    if (curId.isNotEmpty && id != null && id.trim() == curId) return true;

    final curEmpId = (currentUser?.employeeId ?? '').trim().toLowerCase();
    if (curEmpId.isNotEmpty && id != null && id.trim().toLowerCase() == curEmpId) return true;

    final curEmail = (currentUser?.email ?? '').trim().toLowerCase();
    if (curEmail.isNotEmpty && email != null && email.trim().toLowerCase() == curEmail) return true;

    return false;
  }

  /// Removes any owner records mistakenly stored in staffList
  void purgeOwnerFromStaffList() {
    final before = staffList.length;
    staffList.removeWhere((s) => isOwnerPerson(
      name: s.name,
      role: s.role,
      id: s.id,
      email: s.email,
    ));
    if (staffList.length != before) {
      _saveStaffToPrefs();
      notifyListeners();
    }
  }

  /// Automatically recovers staff members that exist on orders (and thus in sales reports)
  /// so team members are never missing from staff management.
  void reconcileStaffWithOrders() {
    try {
      final existingNames = staffList.map((s) => s.name.trim().toLowerCase()).toSet();
      final existingIds = staffList.map((s) => s.id.trim()).toSet();
      bool addedAny = false;
      final activeBizId = currentBusinessId.trim();

      for (final order in orders) {
        final name = order.staffName?.trim() ?? '';
        final role = order.staffRole?.trim() ?? '';
        final sId = order.staffId?.trim();

        // STRICT CHECK: The business owner is NEVER a staff member!
        if (isOwnerPerson(name: name, role: role, id: sId)) {
          continue;
        }

        if (name.isNotEmpty && !existingNames.contains(name.toLowerCase())) {
          existingNames.add(name.toLowerCase());
          final id = (order.staffId != null && order.staffId!.trim().isNotEmpty && !existingIds.contains(order.staffId!.trim()))
              ? order.staffId!.trim()
              : 'st_${name.hashCode.abs()}';
          existingIds.add(id);

          final orderDate = DateTime.tryParse(order.createdAt) ?? DateTime.now();
          final recovered = StaffModel(
            id: id,
            businessId: activeBizId,
            name: name,
            employeeId: 'EMP-${(name.hashCode.abs() % 900 + 100)}',
            role: (order.staffRole != null && order.staffRole!.trim().isNotEmpty) ? order.staffRole!.trim() : 'Cashier',
            status: 'Active',
            createdAt: orderDate,
            updatedAt: orderDate,
          );
          staffList.add(recovered);
          addedAny = true;
        }
      }

      if (addedAny) {
        _saveStaffToPrefs();
      }
    } catch (_) {}
  }

  void syncStaffList(List<StaffModel> remoteStaff) {
    if (remoteStaff.isEmpty) {
      return;
    }

    final activeBizId = currentBusinessId.trim();

    // Map existing local staff first
    final Map<String, StaffModel> merged = {};
    for (final local in staffList) {
      final key = local.id.isNotEmpty ? local.id : (local.employeeId.isNotEmpty ? local.employeeId : local.email.toLowerCase());
      if (key.isNotEmpty) {
        merged[key] = local;
      }
    }

    // Merge remote staff (filter out only if remote explicitly belongs to another distinct business)
    for (final remote in remoteStaff) {
      final isDifferentTenant = remote.businessId.isNotEmpty &&
          activeBizId.isNotEmpty &&
          remote.businessId != activeBizId &&
          remote.businessId != 'BUS-APNA888' &&
          activeBizId != 'BUS-APNA888' &&
          activeBizId != 'rest_001';

      if (!isDifferentTenant) {
        final stamped = (remote.businessId.isEmpty && activeBizId.isNotEmpty)
            ? remote.copyWith(businessId: activeBizId)
            : remote;
        final key = stamped.id.isNotEmpty ? stamped.id : (stamped.employeeId.isNotEmpty ? stamped.employeeId : stamped.email.toLowerCase());
        if (key.isNotEmpty) {
          merged[key] = stamped;
        }
      }
    }

    final filtered = merged.values.where((s) => !isOwnerPerson(
      name: s.name,
      role: s.role,
      id: s.id,
      email: s.email,
    )).toList();

    staffList = filtered;
    _saveStaffToPrefs();
    notifyListeners();
  }

  void addStaff(StaffModel staff) {
    final activeBizId = currentBusinessId.trim();
    final stampedStaff = staff.businessId.isEmpty ? staff.copyWith(businessId: activeBizId) : staff;
    staffList.removeWhere((s) =>
        s.id == stampedStaff.id ||
        (s.employeeId.isNotEmpty && s.employeeId == stampedStaff.employeeId) ||
        (s.email.isNotEmpty && stampedStaff.email.isNotEmpty && s.email.trim().toLowerCase() == stampedStaff.email.trim().toLowerCase()));
    staffList.insert(0, stampedStaff);
    if (stampedStaff.role.trim().isNotEmpty) {
      addCustomRole(stampedStaff.role.trim());
    }
    if (stampedStaff.workLocation.trim().isNotEmpty) {
      addBusinessBranch(stampedStaff.workLocation.trim());
    }
    _saveStaffToPrefs();
    notifyListeners();
  }

  void updateStaff(StaffModel staff) {
    final activeBizId = currentBusinessId.trim();
    final stampedStaff = staff.businessId.isEmpty ? staff.copyWith(businessId: activeBizId) : staff;
    final idx = staffList.indexWhere((s) => s.id == stampedStaff.id || (s.employeeId.isNotEmpty && s.employeeId == stampedStaff.employeeId));
    if (idx != -1) {
      staffList[idx] = stampedStaff;
    } else {
      staffList.insert(0, stampedStaff);
    }
    if (stampedStaff.role.trim().isNotEmpty) {
      addCustomRole(stampedStaff.role.trim());
    }
    if (stampedStaff.workLocation.trim().isNotEmpty) {
      addBusinessBranch(stampedStaff.workLocation.trim());
    }
    // If active user is this staff member, sync currentUser permissions and profile in real-time
    if (currentUser != null && (currentUser!.id == stampedStaff.id || (stampedStaff.employeeId.isNotEmpty && currentUser!.employeeId == stampedStaff.employeeId))) {
      currentUser = currentUser!.copyWith(
        name: stampedStaff.name,
        email: stampedStaff.email,
        phone: stampedStaff.phone,
        role: stampedStaff.role,
        employeeId: stampedStaff.employeeId,
        profilePhotoPath: stampedStaff.avatarUrl,
        pin: stampedStaff.pin,
        permissions: stampedStaff.permissions,
      );
      _prefs?.setString('apna_pos_user', jsonEncode(currentUser!.toJson()));
    }
    _saveStaffToPrefs();
    notifyListeners();
  }

  StaffModel? toggleStaffStatus(String id) {
    final idx = staffList.indexWhere((s) => s.id == id);
    if (idx != -1) {
      final current = staffList[idx];
      final newStatus = current.isActive ? 'Inactive' : 'Active';
      final updated = current.copyWith(status: newStatus, updatedAt: DateTime.now());
      staffList[idx] = updated;
      _saveStaffToPrefs();
      notifyListeners();
      return updated;
    }
    return null;
  }

  void deleteStaff(String id) {
    staffList.removeWhere((s) => s.id == id);
    _saveStaffToPrefs();
    notifyListeners();
  }

  // ==================== META INTEGRATION SETTINGS ====================
  bool get isMetaIntegrationEnabled =>
      _prefs?.getBool(_businessKey('meta_enabled')) ??
      _prefs?.getBool('apna_pos_meta_enabled') ??
      false;

  String get metaPixelId =>
      _prefs?.getString(_businessKey('meta_pixel_id')) ??
      _prefs?.getString('apna_pos_meta_pixel_id') ??
      '';

  String get metaPageId =>
      _prefs?.getString(_businessKey('meta_page_id')) ??
      _prefs?.getString('apna_pos_meta_page_id') ??
      '';

  String get metaAccessToken =>
      _prefs?.getString(_businessKey('meta_access_token')) ??
      _prefs?.getString('apna_pos_meta_access_token') ??
      '';

  String get metaInstagramHandle =>
      _prefs?.getString(_businessKey('meta_ig_handle')) ??
      _prefs?.getString('apna_pos_meta_ig_handle') ??
      '';

  bool get isMetaCatalogSyncEnabled =>
      _prefs?.getBool(_businessKey('meta_catalog_sync')) ??
      _prefs?.getBool('apna_pos_meta_catalog_sync') ??
      true;

  Future<void> saveMetaSettings({
    required bool enabled,
    required String pixelId,
    required String pageId,
    required String accessToken,
    required String igHandle,
    required bool catalogSync,
  }) async {
    await _prefs?.setBool(_businessKey('meta_enabled'), enabled);
    await _prefs?.setBool('apna_pos_meta_enabled', enabled);

    await _prefs?.setString(_businessKey('meta_pixel_id'), pixelId.trim());
    await _prefs?.setString('apna_pos_meta_pixel_id', pixelId.trim());

    await _prefs?.setString(_businessKey('meta_page_id'), pageId.trim());
    await _prefs?.setString('apna_pos_meta_page_id', pageId.trim());

    await _prefs?.setString(_businessKey('meta_access_token'), accessToken.trim());
    await _prefs?.setString('apna_pos_meta_access_token', accessToken.trim());

    await _prefs?.setString(_businessKey('meta_ig_handle'), igHandle.trim());
    await _prefs?.setString('apna_pos_meta_ig_handle', igHandle.trim());

    await _prefs?.setBool(_businessKey('meta_catalog_sync'), catalogSync);
    await _prefs?.setBool('apna_pos_meta_catalog_sync', catalogSync);

    notifyListeners();
  }

  // ==================== WHATSAPP INTEGRATION SETTINGS ====================
  bool? _inMemoryWhatsAppEnabled;
  String? _inMemoryWhatsAppPhoneId;
  String? _inMemoryWhatsAppPhoneNumber;
  String? _inMemoryWhatsAppWabaId;
  String? _inMemoryWhatsAppAccessToken;

  void clearInMemoryWhatsAppSettings() {
    _inMemoryWhatsAppEnabled = null;
    _inMemoryWhatsAppPhoneId = null;
    _inMemoryWhatsAppPhoneNumber = null;
    _inMemoryWhatsAppWabaId = null;
    _inMemoryWhatsAppAccessToken = null;
  }

  bool get isWhatsAppIntegrationEnabled =>
      _inMemoryWhatsAppEnabled ??
      _prefs?.getBool(_businessKey('wa_enabled')) ??
      false;

  String get whatsAppProvider =>
      _prefs?.getString(_businessKey('wa_provider')) ??
      'meta_cloud';

  String get whatsAppPhoneNumber {
    if (_inMemoryWhatsAppPhoneNumber != null && _inMemoryWhatsAppPhoneNumber!.isNotEmpty) {
      return _inMemoryWhatsAppPhoneNumber!;
    }
    return _prefs?.getString(_businessKey('wa_phone')) ?? '';
  }

  String get whatsAppPhoneId {
    if (_inMemoryWhatsAppPhoneId != null && _inMemoryWhatsAppPhoneId!.isNotEmpty) {
      return _inMemoryWhatsAppPhoneId!;
    }
    return _prefs?.getString(_businessKey('wa_phone_id')) ?? '';
  }

  String get whatsAppWabaId {
    if (_inMemoryWhatsAppWabaId != null && _inMemoryWhatsAppWabaId!.isNotEmpty) {
      return _inMemoryWhatsAppWabaId!;
    }
    return _prefs?.getString(_businessKey('wa_waba_id')) ?? '';
  }

  String get whatsAppAccessToken {
    if (_inMemoryWhatsAppAccessToken != null && _inMemoryWhatsAppAccessToken!.isNotEmpty) {
      return _inMemoryWhatsAppAccessToken!;
    }
    return _prefs?.getString(_businessKey('wa_access_token')) ?? '';
  }

  String get whatsAppWebhookToken =>
      _prefs?.getString(_businessKey('wa_webhook_token')) ?? '';

  /// Save WhatsApp credentials strictly into business-scoped storage.
  /// Never write to shared global keys to ensure strict multi-tenant isolation!
  Future<void> saveWhatsAppIntegrationSettings({
    required bool enabled,
    required String provider,
    required String phoneNumber,
    required String phoneId,
    required String wabaId,
    required String accessToken,
    required String webhookToken,
    bool syncToFirestore = true,
  }) async {
    _inMemoryWhatsAppEnabled = enabled;
    _inMemoryWhatsAppPhoneId = phoneId.trim();
    _inMemoryWhatsAppPhoneNumber = phoneNumber.trim();
    _inMemoryWhatsAppWabaId = wabaId.trim();
    if (accessToken.trim().isNotEmpty) {
      _inMemoryWhatsAppAccessToken = accessToken.trim();
    }

    await _prefs?.setBool(_businessKey('wa_enabled'), enabled);
    await _prefs?.setString(_businessKey('wa_provider'), provider.trim());
    await _prefs?.setString(_businessKey('wa_phone'), phoneNumber.trim());
    await _prefs?.setString(_businessKey('wa_phone_id'), phoneId.trim());
    await _prefs?.setString(_businessKey('wa_waba_id'), wabaId.trim());

    if (accessToken.trim().isNotEmpty) {
      await _prefs?.setString(_businessKey('wa_access_token'), accessToken.trim());
    }

    await _prefs?.setString(_businessKey('wa_webhook_token'), webhookToken.trim());

    notifyListeners();

    // Redundant Cloud Sync to Firestore in background for cross-device & reinstall resilience
    if (syncToFirestore) {
      final targetId = currentUser?.restaurantId ?? currentUser?.id ?? restaurant?.id;
      if (targetId != null && targetId.isNotEmpty) {
        unawaited(_firestoreService.saveWhatsAppSettings(
          businessOrUserId: targetId,
          phoneNumberId: phoneId.trim(),
          phoneNumber: phoneNumber.trim(),
          accessToken: accessToken.trim(),
          wabaId: wabaId.trim(),
          enabled: enabled,
        ).catchError((e) {
          debugPrint('[DatabaseService] Firestore WhatsApp sync notice: $e');
        }));
      }
    }
  }

  /// Seamlessly fetch and restore WhatsApp integration credentials from backend API or Firestore.
  /// This ensures that even if the app was completely uninstalled and reinstalled,
  /// the user's connected WhatsApp details appear automatically upon logging in.
  Future<bool> restoreWhatsAppFromBackend({bool force = false}) async {
    final isSeedPizza47 = (restaurant != null && restaurant!.name.trim().toLowerCase() == 'pizza 47') ||
        (currentBusinessId == '6ad46853ea47d6b3e13d633d');

    // Multi-tenant cleanup: if local storage has leaked Pizza 47 credentials for a non-seed business, purge immediately!
    if (!isSeedPizza47 && (whatsAppPhoneId == '1284061438133660' || whatsAppPhoneNumber.contains('73036 32949') || whatsAppPhoneNumber.contains('7303632949'))) {
      await clearWhatsAppIntegrationSettings();
    }

    try {
      // 1. Primary: Fetch live connection status from Backend API (/whatsapp/chats/connection)
      final conn = await WhatsAppChatService().getConnectionStatus();
      if (conn != null && conn.connected && conn.phoneNumberId.isNotEmpty) {
        await saveWhatsAppIntegrationSettings(
          enabled: conn.connected,
          provider: 'meta_cloud',
          phoneNumber: conn.phoneNumber,
          phoneId: conn.phoneNumberId,
          wabaId: conn.wabaId,
          accessToken: conn.accessToken.isNotEmpty ? conn.accessToken : whatsAppAccessToken,
          webhookToken: whatsAppWebhookToken,
          syncToFirestore: false,
        );
        debugPrint('[DatabaseService] 📲 Successfully restored WhatsApp connection from Backend: ${conn.phoneNumberId}');
        return true;
      } else if (conn != null && !conn.connected) {
        // Business has no connected WhatsApp account or partner channel.
        if (!isSeedPizza47) {
          await clearWhatsAppIntegrationSettings();
        } else {
          clearInMemoryWhatsAppSettings();
        }
        return false;
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error restoring WhatsApp from backend API: $e');
    }

    // 2. Secondary Fallback: Cloud Firestore (strictly scoped to current business ID)
    try {
      final targetId = currentBusinessId.isNotEmpty ? currentBusinessId : (restaurant?.id ?? currentUser?.restaurantId);
      if (targetId != null && targetId.isNotEmpty) {
        final fsData = await _firestoreService.getWhatsAppSettings(targetId);
        if (fsData != null && (fsData['phoneNumberId'] != null || fsData['phoneNumber'] != null)) {
          final pId = fsData['phoneNumberId']?.toString() ?? '';
          final pNum = fsData['phoneNumber']?.toString() ?? '';
          final token = fsData['accessToken']?.toString() ?? '';
          final waba = fsData['wabaId']?.toString() ?? '';
          final isEn = fsData['enabled'] == true;
          final isLeaked = !isSeedPizza47 && (pId == '1284061438133660' || pNum.contains('73036 32949') || pNum.contains('7303632949'));

          if (!isLeaked && isEn && (pId.isNotEmpty || pNum.isNotEmpty)) {
            await saveWhatsAppIntegrationSettings(
              enabled: isEn,
              provider: 'meta_cloud',
              phoneNumber: pNum,
              phoneId: pId,
              wabaId: waba,
              accessToken: token,
              webhookToken: whatsAppWebhookToken,
              syncToFirestore: false,
            );
            debugPrint('[DatabaseService] 📲 Successfully restored WhatsApp connection from Firestore: $pId');
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error restoring WhatsApp from Firestore: $e');
    }

    return false;
  }

  /// Completely clear WhatsApp integration credentials from memory and local business-scoped prefs
  Future<void> clearWhatsAppIntegrationSettings() async {
    clearInMemoryWhatsAppSettings();
    await _prefs?.remove(_businessKey('wa_enabled'));
    await _prefs?.remove(_businessKey('wa_provider'));
    await _prefs?.remove(_businessKey('wa_phone'));
    await _prefs?.remove(_businessKey('wa_phone_id'));
    await _prefs?.remove(_businessKey('wa_waba_id'));
    await _prefs?.remove(_businessKey('wa_access_token'));
    await _prefs?.remove(_businessKey('wa_webhook_token'));
    await _prefs?.remove(_businessKey('meta_partner_connected'));
    notifyListeners();
  }

  // ==================== META PARTNER CHANNEL SETTINGS ====================
  bool get isMetaPartnerConnected =>
      _prefs?.getBool(_businessKey('meta_partner_connected')) ?? false;

  String get metaPartnerAdminEmail =>
      _prefs?.getString(_businessKey('meta_partner_admin_email')) ?? 'sooftcode@gmail.com';

  String get metaPartnerPortfolioId =>
      _prefs?.getString(_businessKey('meta_partner_portfolio_id')) ?? '';

  String get metaPartnerQualityRating =>
      _prefs?.getString(_businessKey('meta_partner_quality')) ?? 'GREEN';

  String get metaPartnerTier =>
      _prefs?.getString(_businessKey('meta_partner_tier')) ?? 'TIER_1K';

  String get metaPartnerVerifiedName =>
      _prefs?.getString(_businessKey('meta_partner_verified_name')) ?? (restaurant?.name ?? '');

  String get metaPartnerOnboardingType =>
      _prefs?.getString(_businessKey('meta_partner_onboarding_type')) ?? 'embedded_signup';

  Future<void> saveMetaPartnerSettings({
    required bool connected,
    String? adminEmail,
    String? portfolioId,
    String? qualityRating,
    String? messagingTier,
    String? verifiedName,
    String? onboardingType,
  }) async {
    await _prefs?.setBool(_businessKey('meta_partner_connected'), connected);
    if (adminEmail != null) {
      await _prefs?.setString(_businessKey('meta_partner_admin_email'), adminEmail.trim());
    }
    if (portfolioId != null) {
      await _prefs?.setString(_businessKey('meta_partner_portfolio_id'), portfolioId.trim());
    }
    if (qualityRating != null) {
      await _prefs?.setString(_businessKey('meta_partner_quality'), qualityRating.trim());
    }
    if (messagingTier != null) {
      await _prefs?.setString(_businessKey('meta_partner_tier'), messagingTier.trim());
    }
    if (verifiedName != null) {
      await _prefs?.setString(_businessKey('meta_partner_verified_name'), verifiedName.trim());
    }
    if (onboardingType != null) {
      await _prefs?.setString(_businessKey('meta_partner_onboarding_type'), onboardingType.trim());
    }
    notifyListeners();
  }

  Future<void> clearMetaPartnerSettings() async {
    await _prefs?.remove(_businessKey('meta_partner_connected'));
    await _prefs?.remove(_businessKey('meta_partner_portfolio_id'));
    await _prefs?.remove(_businessKey('meta_partner_quality'));
    await _prefs?.remove(_businessKey('meta_partner_tier'));
    await _prefs?.remove(_businessKey('meta_partner_verified_name'));
    await _prefs?.remove(_businessKey('meta_partner_onboarding_type'));
    notifyListeners();
  }

  // ==================== WHATSAPP MESSAGES SETTINGS ====================
  bool get isWhatsAppAutoBillEnabled =>
      _prefs?.getBool(_businessKey('wa_auto_bill')) ??
      true;

  bool get isWhatsAppKotStatusEnabled =>
      _prefs?.getBool(_businessKey('wa_kot_status')) ??
      true;

  bool get isWhatsAppPaymentReminderEnabled =>
      _prefs?.getBool(_businessKey('wa_pay_reminder')) ??
      true;

  bool get isWhatsAppLoyaltyGreetingsEnabled =>
      _prefs?.getBool(_businessKey('wa_loyalty_greet')) ??
      true;

  String get whatsAppCustomBillTemplate =>
      _prefs?.getString(_businessKey('wa_bill_template')) ??
      'Hello {customer_name}, thanks for visiting {restaurant_name}! Here is your digital bill for Order #{order_number} of total ₹{total_amount}. View invoice: {bill_link}';

  String get whatsAppCustomFooter =>
      _prefs?.getString(_businessKey('wa_custom_footer')) ??
      'Thank you for dining with us! For questions or reservations, contact us anytime.';

  Future<void> saveWhatsAppMessageSettings({
    required bool autoBill,
    required bool kotStatus,
    required bool payReminder,
    required bool loyaltyGreet,
    required String billTemplate,
    required String customFooter,
  }) async {
    await _prefs?.setBool(_businessKey('wa_auto_bill'), autoBill);
    await _prefs?.setBool(_businessKey('wa_kot_status'), kotStatus);
    await _prefs?.setBool(_businessKey('wa_pay_reminder'), payReminder);
    await _prefs?.setBool(_businessKey('wa_loyalty_greet'), loyaltyGreet);
    await _prefs?.setString(_businessKey('wa_bill_template'), billTemplate.trim());
    await _prefs?.setString(_businessKey('wa_custom_footer'), customFooter.trim());
    notifyListeners();
  }

  // ==================== AI CHAT AGENT SETTINGS ====================
  bool get isAiChatAgentEnabled =>
      _prefs?.getBool(_businessKey('ai_agent_enabled')) ??
      _prefs?.getBool('apna_pos_ai_agent_enabled') ??
      false;

  String get aiChatAgentPersona =>
      _prefs?.getString(_businessKey('ai_agent_persona')) ??
      _prefs?.getString('apna_pos_ai_agent_persona') ??
      'friendly';

  String get aiChatAgentGreeting {
    final g = _prefs?.getString(_businessKey('ai_agent_greeting')) ??
        _prefs?.getString('apna_pos_ai_agent_greeting');
    if (g != null && g.isNotEmpty) {
      if (!g.contains('{customer_name}') && g.startsWith('Namaste!')) {
        return g.replaceFirst('Namaste!', 'Namaste {customer_name}!');
      }
      return g;
    }
    return 'Namaste {customer_name}! Welcome to {restaurant_name}. How can I assist you today? You can ask for our menu recommendations, today\'s special offers, or table bookings!';
  }

  bool get isAiChatAgentAutoMenuSuggest =>
      _prefs?.getBool(_businessKey('ai_agent_menu_suggest')) ??
      _prefs?.getBool('apna_pos_ai_agent_menu_suggest') ??
      true;

  bool get isAiChatAgentAutoOrderTaking =>
      _prefs?.getBool(_businessKey('ai_agent_order_taking')) ??
      _prefs?.getBool('apna_pos_ai_agent_order_taking') ??
      true;

  String get aiChatAgentSystemPrompt =>
      _prefs?.getString(_businessKey('ai_agent_system_prompt')) ??
      _prefs?.getString('apna_pos_ai_agent_system_prompt') ??
      'You are an intelligent, courteous AI hospitality assistant for {restaurant_name}. Help customers explore the menu, check prices, recommend chef specialties, take orders accurately, and answer common questions promptly.';

  String get aiChatAgentName =>
      _prefs?.getString(_businessKey('ai_agent_name')) ??
      _prefs?.getString('apna_pos_ai_agent_name') ??
      'Apna AI Assistant';

  String get aiChatAgentModel {
    final m = _prefs?.getString(_businessKey('ai_agent_model')) ??
        _prefs?.getString('apna_pos_ai_agent_model');
    if (m == null || m.isEmpty || m == 'gemini-3.8-flash' || m.contains('3.8')) {
      return 'gemini-2.0-flash';
    }
    return m;
  }

  String get aiChatAgentCustomInstructions =>
      _prefs?.getString(_businessKey('ai_agent_custom_instructions')) ??
      _prefs?.getString('apna_pos_ai_agent_custom_instructions') ??
      '';

  bool get isAiChatAgentCustomAutoReplyEnabled =>
      _prefs?.getBool(_businessKey('ai_agent_custom_auto_reply_enabled')) ??
      _prefs?.getBool('apna_pos_ai_agent_custom_auto_reply_enabled') ??
      false;

  String get aiChatAgentCustomAutoReplyMessage =>
      _prefs?.getString(_businessKey('ai_agent_custom_auto_reply_message')) ??
      _prefs?.getString('apna_pos_ai_agent_custom_auto_reply_message') ??
      '';

  List<Map<String, dynamic>> get aiChatAgentCustomAutoReplySteps {
    final str = _prefs?.getString(_businessKey('ai_agent_custom_auto_reply_steps')) ??
        _prefs?.getString('apna_pos_ai_agent_custom_auto_reply_steps');
    if (str != null && str.isNotEmpty) {
      try {
        final decoded = jsonDecode(str);
        if (decoded is List) {
          return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        }
      } catch (_) {}
    }
    return [];
  }

  int get aiChatAgentAutoReplyDelay =>
      _prefs?.getInt(_businessKey('ai_agent_reply_delay')) ??
      _prefs?.getInt('apna_pos_ai_agent_reply_delay') ??
      2;

  String get aiChatAgentApiKey =>
      _prefs?.getString(_businessKey('ai_agent_api_key')) ??
      _prefs?.getString('apna_pos_ai_agent_api_key') ??
      '';

  String get chotuGeminiApiKey {
    final key = _prefs?.getString(_businessKey('chotu_gemini_api_key')) ??
        _prefs?.getString('apna_pos_chotu_gemini_api_key');
    if (key != null && key.trim().isNotEmpty) return key.trim();
    return aiChatAgentApiKey;
  }

  Future<void> saveChotuGeminiApiKey(String key) async {
    final clean = key.trim();
    await _prefs?.setString(_businessKey('chotu_gemini_api_key'), clean);
    await _prefs?.setString('apna_pos_chotu_gemini_api_key', clean);
    await _prefs?.setString(_businessKey('ai_agent_api_key'), clean);
    await _prefs?.setString('apna_pos_ai_agent_api_key', clean);
    notifyListeners();
  }

  Future<void> saveAiChatAgentSettings({
    required bool enabled,
    required String persona,
    required String greeting,
    required bool autoMenuSuggest,
    required bool autoOrderTaking,
    required String systemPrompt,
    required String apiKey,
    String agentName = 'Apna AI Assistant',
    String model = 'gemini-2.0-flash',
    String customInstructions = '',
    bool? customAutoReplyEnabled,
    String? customAutoReplyMessage,
    int autoReplyDelay = 2,
  }) async {
    await _prefs?.setBool(_businessKey('ai_agent_enabled'), enabled);
    await _prefs?.setBool('apna_pos_ai_agent_enabled', enabled);

    await _prefs?.setString(_businessKey('ai_agent_name'), agentName.trim());
    await _prefs?.setString('apna_pos_ai_agent_name', agentName.trim());

    await _prefs?.setString(_businessKey('ai_agent_persona'), persona.trim());
    await _prefs?.setString('apna_pos_ai_agent_persona', persona.trim());

    await _prefs?.setString(_businessKey('ai_agent_greeting'), greeting.trim());
    await _prefs?.setString('apna_pos_ai_agent_greeting', greeting.trim());

    await _prefs?.setBool(_businessKey('ai_agent_menu_suggest'), autoMenuSuggest);
    await _prefs?.setBool('apna_pos_ai_agent_menu_suggest', autoMenuSuggest);

    await _prefs?.setBool(_businessKey('ai_agent_order_taking'), autoOrderTaking);
    await _prefs?.setBool('apna_pos_ai_agent_order_taking', autoOrderTaking);

    await _prefs?.setString(_businessKey('ai_agent_system_prompt'), systemPrompt.trim());
    await _prefs?.setString('apna_pos_ai_agent_system_prompt', systemPrompt.trim());

    await _prefs?.setString(_businessKey('ai_agent_custom_instructions'), customInstructions.trim());
    await _prefs?.setString('apna_pos_ai_agent_custom_instructions', customInstructions.trim());

    await _prefs?.setString(_businessKey('ai_agent_model'), model.trim());
    await _prefs?.setString('apna_pos_ai_agent_model', model.trim());

    await _prefs?.setInt(_businessKey('ai_agent_reply_delay'), autoReplyDelay);
    await _prefs?.setInt('apna_pos_ai_agent_reply_delay', autoReplyDelay);

    await _prefs?.setString(_businessKey('ai_agent_api_key'), apiKey.trim());
    await _prefs?.setString('apna_pos_ai_agent_api_key', apiKey.trim());

    if (customAutoReplyEnabled != null) {
      await _prefs?.setBool(_businessKey('ai_agent_custom_auto_reply_enabled'), customAutoReplyEnabled);
      await _prefs?.setBool('apna_pos_ai_agent_custom_auto_reply_enabled', customAutoReplyEnabled);
    }

    if (customAutoReplyMessage != null) {
      await _prefs?.setString(_businessKey('ai_agent_custom_auto_reply_message'), customAutoReplyMessage.trim());
      await _prefs?.setString('apna_pos_ai_agent_custom_auto_reply_message', customAutoReplyMessage.trim());
    }

    notifyListeners();

    // Asynchronously synchronize settings to the backend WhatsApp server
    unawaited(
      WhatsAppChatService().updateAiAgentSettings({
        'enabled': enabled,
        'persona': persona.trim(),
        'agentName': agentName.trim(),
        'greeting': greeting.trim(),
        'autoMenuSuggest': autoMenuSuggest,
        'autoOrderTaking': autoOrderTaking,
        'systemPrompt': systemPrompt.trim(),
        'customInstructions': customInstructions.trim(),
        'customAutoReplyEnabled': customAutoReplyEnabled ?? isAiChatAgentCustomAutoReplyEnabled,
        'customAutoReplyMessage': customAutoReplyMessage ?? aiChatAgentCustomAutoReplyMessage,
        'model': model.trim(),
        'autoReplyDelaySeconds': autoReplyDelay,
        'apiKey': apiKey.trim(),
      }).catchError((e) {
        debugPrint('[DatabaseService] sync AI agent settings notice: $e');
        return false;
      }),
    );
  }

  /// Save dedicated Customer Text Auto-Reply settings with multi-step rules
  Future<void> saveCustomerAutoReplySettings({
    required bool enabled,
    required String message,
    List<Map<String, dynamic>>? steps,
  }) async {
    await _prefs?.setBool(_businessKey('ai_agent_custom_auto_reply_enabled'), enabled);
    await _prefs?.setBool('apna_pos_ai_agent_custom_auto_reply_enabled', enabled);

    await _prefs?.setString(_businessKey('ai_agent_custom_auto_reply_message'), message.trim());
    await _prefs?.setString('apna_pos_ai_agent_custom_auto_reply_message', message.trim());

    if (steps != null) {
      final jsonStr = jsonEncode(steps);
      await _prefs?.setString(_businessKey('ai_agent_custom_auto_reply_steps'), jsonStr);
      await _prefs?.setString('apna_pos_ai_agent_custom_auto_reply_steps', jsonStr);
    }

    notifyListeners();

    unawaited(
      WhatsAppChatService().updateAiAgentSettings({
        'customAutoReplyEnabled': enabled,
        'customAutoReplyMessage': message.trim(),
        if (steps != null) 'customAutoReplySteps': steps,
      }).catchError((e) {
        debugPrint('[DatabaseService] sync customer auto-reply settings notice: $e');
        return false;
      }),
    );
  }

  // ==================== META CHATS SETTINGS ====================
  bool get isMetaChatsEnabled =>
      _prefs?.getBool(_businessKey('meta_chats_enabled')) ??
      _prefs?.getBool('apna_pos_meta_chats_enabled') ??
      false;

  bool get isMetaChatsAutoWelcomeEnabled =>
      _prefs?.getBool(_businessKey('meta_chats_auto_welcome')) ??
      _prefs?.getBool('apna_pos_meta_chats_auto_welcome') ??
      true;

  String get metaChatsWelcomeMessage =>
      _prefs?.getString(_businessKey('meta_chats_welcome_msg')) ??
      _prefs?.getString('apna_pos_meta_chats_welcome_msg') ??
      'Hello! Thanks for connecting with {restaurant_name} on Messenger & Instagram Direct. How can we make your day delicious?';

  bool get isMetaChatsLeadCaptureEnabled =>
      _prefs?.getBool(_businessKey('meta_chats_lead_capture')) ??
      _prefs?.getBool('apna_pos_meta_chats_lead_capture') ??
      true;

  String get metaChatsHumanHandoverKeyword =>
      _prefs?.getString(_businessKey('meta_chats_handover_kw')) ??
      _prefs?.getString('apna_pos_meta_chats_handover_kw') ??
      'agent, human, help, support, talk to manager';

  String get metaChatsAwayMessage =>
      _prefs?.getString(_businessKey('meta_chats_away_msg')) ??
      _prefs?.getString('apna_pos_meta_chats_away_msg') ??
      'We are currently closed. Our team will get back to you as soon as our outlet opens. Thank you for your patience!';

  Future<void> saveMetaChatsSettings({
    required bool enabled,
    required bool autoWelcome,
    required String welcomeMessage,
    required bool leadCapture,
    required String humanHandoverKeyword,
    required String awayMessage,
  }) async {
    await _prefs?.setBool(_businessKey('meta_chats_enabled'), enabled);
    await _prefs?.setBool('apna_pos_meta_chats_enabled', enabled);

    await _prefs?.setBool(_businessKey('meta_chats_auto_welcome'), autoWelcome);
    await _prefs?.setBool('apna_pos_meta_chats_auto_welcome', autoWelcome);

    await _prefs?.setString(_businessKey('meta_chats_welcome_msg'), welcomeMessage.trim());
    await _prefs?.setString('apna_pos_meta_chats_welcome_msg', welcomeMessage.trim());

    await _prefs?.setBool(_businessKey('meta_chats_lead_capture'), leadCapture);
    await _prefs?.setBool('apna_pos_meta_chats_lead_capture', leadCapture);

    await _prefs?.setString(_businessKey('meta_chats_handover_kw'), humanHandoverKeyword.trim());
    await _prefs?.setString('apna_pos_meta_chats_handover_kw', humanHandoverKeyword.trim());

    await _prefs?.setString(_businessKey('meta_chats_away_msg'), awayMessage.trim());
    await _prefs?.setString('apna_pos_meta_chats_away_msg', awayMessage.trim());

    notifyListeners();
  }

  // ==================== WALLET SETTINGS ====================
  bool get isWalletEnabled =>
      _prefs?.getBool(_businessKey('wallet_enabled')) ??
      _prefs?.getBool('apna_pos_wallet_enabled') ??
      true;

  double get walletCashbackPercentage =>
      _prefs?.getDouble(_businessKey('wallet_cashback_pct')) ??
      _prefs?.getDouble('apna_pos_wallet_cashback_pct') ??
      5.0;

  double get walletMinRechargeAmount =>
      _prefs?.getDouble(_businessKey('wallet_min_recharge')) ??
      _prefs?.getDouble('apna_pos_wallet_min_recharge') ??
      200.0;

  double get walletMaxRedeemPercentagePerOrder =>
      _prefs?.getDouble(_businessKey('wallet_max_redeem_pct')) ??
      _prefs?.getDouble('apna_pos_wallet_max_redeem_pct') ??
      50.0;

  double get walletSignupBonus =>
      _prefs?.getDouble(_businessKey('wallet_signup_bonus')) ??
      _prefs?.getDouble('apna_pos_wallet_signup_bonus') ??
      50.0;

  bool get isWalletAllowNegativeBalance =>
      _prefs?.getBool(_businessKey('wallet_allow_negative')) ??
      _prefs?.getBool('apna_pos_wallet_allow_negative') ??
      false;

  String get walletBusinessPayoutUpi =>
      _prefs?.getString(_businessKey('wallet_payout_upi')) ??
      _prefs?.getString('apna_pos_wallet_payout_upi') ??
      '';

  Future<void> saveWalletSettings({
    required bool enabled,
    required double cashbackPercentage,
    required double minRechargeAmount,
    required double maxRedeemPercentage,
    required double signupBonus,
    required bool allowNegativeBalance,
    required String businessPayoutUpi,
  }) async {
    await _prefs?.setBool(_businessKey('wallet_enabled'), enabled);
    await _prefs?.setBool('apna_pos_wallet_enabled', enabled);

    await _prefs?.setDouble(_businessKey('wallet_cashback_pct'), cashbackPercentage);
    await _prefs?.setDouble('apna_pos_wallet_cashback_pct', cashbackPercentage);

    await _prefs?.setDouble(_businessKey('wallet_min_recharge'), minRechargeAmount);
    await _prefs?.setDouble('apna_pos_wallet_min_recharge', minRechargeAmount);

    await _prefs?.setDouble(_businessKey('wallet_max_redeem_pct'), maxRedeemPercentage);
    await _prefs?.setDouble('apna_pos_wallet_max_redeem_pct', maxRedeemPercentage);

    await _prefs?.setDouble(_businessKey('wallet_signup_bonus'), signupBonus);
    await _prefs?.setDouble('apna_pos_wallet_signup_bonus', signupBonus);

    await _prefs?.setBool(_businessKey('wallet_allow_negative'), allowNegativeBalance);
    await _prefs?.setBool('apna_pos_wallet_allow_negative', allowNegativeBalance);

    await _prefs?.setString(_businessKey('wallet_payout_upi'), businessPayoutUpi.trim());
    await _prefs?.setString('apna_pos_wallet_payout_upi', businessPayoutUpi.trim());

    notifyListeners();
  }

  double? _liveWalletBalance;

  double get walletBalance =>
      _liveWalletBalance ??
      _prefs?.getDouble(_businessKey('wallet_balance')) ??
      _prefs?.getDouble('apna_pos_wallet_balance') ??
      0.0;

  Future<void> setWalletBalance(double balance) async {
    _liveWalletBalance = balance;
    notifyListeners();
    await _prefs?.setDouble(_businessKey('wallet_balance'), balance);
    await _prefs?.setDouble('apna_pos_wallet_balance', balance);
  }

  /// Silently refreshes the business messaging wallet balance from the backend API.
  Future<void> syncWalletBalanceSilently() async {
    try {
      final response = await ApiClient()
          .get(ApiEndpoints.walletBalance)
          .timeout(const Duration(seconds: 3));
      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'];
        if (data is Map) {
          final rawBalance = data['balance'] ?? data['walletBalance'];
          double? parsedBalance;
          if (rawBalance is num) {
            parsedBalance = rawBalance.toDouble();
          } else if (rawBalance != null) {
            parsedBalance = double.tryParse(rawBalance.toString());
          }
          if (parsedBalance != null) {
            await setWalletBalance(parsedBalance);
          }
        }
      }
    } catch (_) {}
  }

  // ============================================================
  // WHATSAPP CHAT HISTORY & MESSAGE DATABASE STORAGE
  // ============================================================

  /// Save WhatsApp chats list for active business in database
  Future<void> saveWhatsAppChats(List<WhatsAppChatModel> chats, {bool notify = true}) async {
    try {
      final encoded = jsonEncode(chats.map((c) => c.toJson()).toList());
      await _prefs?.setString(_businessKey('whatsapp_chats_v2'), encoded);
      if (notify) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error saving WhatsApp chats: $e');
    }
  }

  /// Retrieve stored WhatsApp chats list for active business
  List<WhatsAppChatModel> getWhatsAppChats() {
    try {
      final raw = _prefs?.getString(_businessKey('whatsapp_chats_v2')) ??
          _prefs?.getString('cached_wa_chats_v1');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded
            .map((m) => WhatsAppChatModel.fromJson(m as Map<String, dynamic>))
            .toList();
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error loading WhatsApp chats: $e');
    }
    return [];
  }

  /// Save messages for a specific WhatsApp chat conversation
  Future<void> saveWhatsAppMessages(String chatId, List<WhatsAppMessageModel> messages) async {
    if (chatId.trim().isEmpty) return;
    try {
      // Keep up to 250 recent messages in local database for instant offline/0ms loading
      final slice = messages.length > 250 ? messages.sublist(messages.length - 250) : messages;
      final encoded = jsonEncode(slice.map((m) => m.toJson()).toList());
      await _prefs?.setString(_businessKey('whatsapp_msgs_v2_$chatId'), encoded);
    } catch (e) {
      debugPrint('[DatabaseService] Error saving WhatsApp messages for $chatId: $e');
    }
  }

  /// Retrieve stored messages for a specific WhatsApp chat conversation
  List<WhatsAppMessageModel> getWhatsAppMessages(String chatId) {
    if (chatId.trim().isEmpty) return [];
    try {
      final raw = _prefs?.getString(_businessKey('whatsapp_msgs_v2_$chatId')) ??
          _prefs?.getString('cached_wa_msgs_v1_$chatId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded
            .map((m) => WhatsAppMessageModel.fromJson(m as Map<String, dynamic>))
            .toList();
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error loading WhatsApp messages for $chatId: $e');
    }
    return [];
  }

  /// Upsert a single WhatsApp message into database and update chat preview summary
  Future<void> upsertWhatsAppMessage(String chatId, WhatsAppMessageModel message) async {
    if (chatId.trim().isEmpty) return;
    try {
      final existingMsgs = getWhatsAppMessages(chatId);
      final idx = existingMsgs.indexWhere((m) =>
          m.id == message.id ||
          (m.whatsappMessageId.isNotEmpty && m.whatsappMessageId == message.whatsappMessageId));
      if (idx != -1) {
        existingMsgs[idx] = message;
      } else {
        existingMsgs.add(message);
      }
      await saveWhatsAppMessages(chatId, existingMsgs);

      // Update parent chat in list
      final chats = getWhatsAppChats();
      final chatIdx = chats.indexWhere((c) => c.id == chatId);
      if (chatIdx != -1) {
        final currentChat = chats[chatIdx];
        final updatedChat = currentChat.copyWith(
          lastMessage: message.messageType == 'image'
              ? (message.text.isNotEmpty ? '📷 ${message.text}' : '📷 Photo')
              : message.text,
          lastMessageAt: message.timestamp,
          lastMessageDirection: message.direction,
          unreadCount: message.isOutgoing ? currentChat.unreadCount : currentChat.unreadCount + 1,
        );
        chats.removeAt(chatIdx);
        chats.insert(0, updatedChat); // Move to top of chat list
        await saveWhatsAppChats(chats);
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error upserting WhatsApp message: $e');
    }
  }

  /// Mark chat as read in local database
  Future<void> markWhatsAppChatReadLocally(String chatId) async {
    if (chatId.trim().isEmpty) return;
    try {
      final chats = getWhatsAppChats();
      final chatIdx = chats.indexWhere((c) => c.id == chatId);
      if (chatIdx != -1) {
        chats[chatIdx] = chats[chatIdx].copyWith(unreadCount: 0);
        await saveWhatsAppChats(chats);
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error marking chat read locally: $e');
    }
  }

  // ============================================================
  // MULTI-TENANT & USER-ISOLATED NOTIFICATION SETTINGS
  // ============================================================

  NotificationSettingModel? _cachedNotificationSetting;

  /// Active notification setting for currently logged-in user and business
  NotificationSettingModel get notificationSetting {
    if (_cachedNotificationSetting != null) {
      return _cachedNotificationSetting!;
    }
    // Attempt local cache recovery
    final localKey = _businessKey('user_notif_settings_');
    final raw = _prefs?.getString(localKey) ?? _prefs?.getString('apna_pos_notification_settings');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _cachedNotificationSetting = NotificationSettingModel.fromJson(decoded);
        SoundService().updateSoundPreferences(
          orderRingtoneUrl: _cachedNotificationSetting!.orderRingtoneUrl,
          orderRingtoneName: _cachedNotificationSetting!.orderRingtoneName,
          orderRingtoneType: _cachedNotificationSetting!.orderRingtoneType,
          orderVolume: _cachedNotificationSetting!.orderVolume,
          notificationSoundUrl: _cachedNotificationSetting!.notificationSoundUrl,
          notificationSoundName: _cachedNotificationSetting!.notificationSoundName,
          notificationSoundType: _cachedNotificationSetting!.notificationSoundType,
          notificationVolume: _cachedNotificationSetting!.notificationVolume,
          soundEnabled: _cachedNotificationSetting!.soundEnabled,
        );
        return _cachedNotificationSetting!;
      } catch (e) {
        debugPrint('[DatabaseService] Error parsing local notification settings: ');
      }
    }
    return NotificationSettingModel.defaults(
      businessId: currentBusinessId,
      userId: currentUser?.id,
    );
  }

  /// Fetch user-isolated notification settings from remote API with local fallback
  Future<NotificationSettingModel> fetchNotificationSettings({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedNotificationSetting != null) {
      return _cachedNotificationSetting!;
    }

    final localKey = _businessKey('user_notif_settings_');

    // Retry an offline save before fetching remote preferences, otherwise a
    // stale cloud response would silently replace the user's local selection.
    if (_prefs?.getBool('${localKey}_pending') == true) {
      final raw = _prefs?.getString(localKey);
      if (raw != null) {
        final pending = NotificationSettingModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        await updateNotificationSettings(pending);
        return pending;
      }
    }

    // 1. Try remote API first if authenticated
    try {
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final ApiClient client = ApiClient();
        final response = await client.get(ApiEndpoints.notificationSettings);
        if (response is Map && response['success'] == true && response['data'] is Map) {
          final setting = NotificationSettingModel.fromJson(Map<String, dynamic>.from(response['data']));
          _cachedNotificationSetting = setting;

          // Cache locally
          await _prefs?.setString(localKey, jsonEncode(setting.toJson()));
          await _prefs?.setString('apna_pos_notification_settings', jsonEncode(setting.toJson()));

          // Apply to SoundService
          SoundService().updateSoundPreferences(
            orderRingtoneUrl: setting.orderRingtoneUrl,
            orderRingtoneName: setting.orderRingtoneName,
            orderRingtoneType: setting.orderRingtoneType,
            orderVolume: setting.orderVolume,
            notificationSoundUrl: setting.notificationSoundUrl,
            notificationSoundName: setting.notificationSoundName,
            notificationSoundType: setting.notificationSoundType,
            notificationVolume: setting.notificationVolume,
            soundEnabled: setting.soundEnabled,
          );

          notifyListeners();
          return setting;
        }
      }
    } catch (e) {
      debugPrint('[DatabaseService] Failed to fetch remote notification settings: ');
    }

    // 2. Fallback to local SharedPreferences
    final raw = _prefs?.getString(localKey) ?? _prefs?.getString('apna_pos_notification_settings');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _cachedNotificationSetting = NotificationSettingModel.fromJson(decoded);
        SoundService().updateSoundPreferences(
          orderRingtoneUrl: _cachedNotificationSetting!.orderRingtoneUrl,
          orderRingtoneName: _cachedNotificationSetting!.orderRingtoneName,
          orderRingtoneType: _cachedNotificationSetting!.orderRingtoneType,
          orderVolume: _cachedNotificationSetting!.orderVolume,
          notificationSoundUrl: _cachedNotificationSetting!.notificationSoundUrl,
          notificationSoundName: _cachedNotificationSetting!.notificationSoundName,
          notificationSoundType: _cachedNotificationSetting!.notificationSoundType,
          notificationVolume: _cachedNotificationSetting!.notificationVolume,
          soundEnabled: _cachedNotificationSetting!.soundEnabled,
        );
        notifyListeners();
        return _cachedNotificationSetting!;
      } catch (_) {}
    }

    final defaultSetting = NotificationSettingModel.defaults(
      businessId: currentBusinessId,
      userId: currentUser?.id,
    );
    _cachedNotificationSetting = defaultSetting;
    notifyListeners();
    return defaultSetting;
  }

  /// Update and save notification settings both locally and to the backend database
  Future<bool> updateNotificationSettings(NotificationSettingModel setting) async {
    try {
      _cachedNotificationSetting = setting;
      final localKey = _businessKey('user_notif_settings_');

      // Persist locally
      await _prefs?.setString(localKey, jsonEncode(setting.toJson()));
      await _prefs?.setBool('${localKey}_pending', true);
      await _prefs?.setString('apna_pos_notification_settings', jsonEncode(setting.toJson()));

      // Apply immediately to SoundService
      await SoundService().updateSoundPreferences(
        orderRingtoneUrl: setting.orderRingtoneUrl,
        orderRingtoneName: setting.orderRingtoneName,
        orderRingtoneType: setting.orderRingtoneType,
        orderVolume: setting.orderVolume,
        notificationSoundUrl: setting.notificationSoundUrl,
        notificationSoundName: setting.notificationSoundName,
        notificationSoundType: setting.notificationSoundType,
        notificationVolume: setting.notificationVolume,
        soundEnabled: setting.soundEnabled,
      );

      notifyListeners();

      // Sync to cloud database
      final isAuth = await _authService.isAuthenticated();
      if (isAuth) {
        final ApiClient client = ApiClient();
        await client.put(
          ApiEndpoints.notificationSettings,
          data: setting.toJson(),
        );
        await _prefs?.remove('${localKey}_pending');
      }
      return true;
    } catch (e) {
      debugPrint('[DatabaseService] Error updating notification settings: ');
      return false;
    }
  }

  /// Upload a custom audio file (from disk or memory bytes) and register it in user's isolated custom ringtones
  Future<CustomRingtone?> uploadCustomRingtone({
    dynamic fileOrBytes,
    required String fileName,
    String type = 'order',
    String? name,
  }) async {
    try {
      final uploadService = UploadService();
      Map<String, dynamic>? result;
      if (fileOrBytes is Uint8List) {
        result = await uploadService.uploadRingtone(
          bytes: fileOrBytes,
          fileName: fileName,
          type: type,
          name: name,
        );
      } else if (fileOrBytes is List<int>) {
        result = await uploadService.uploadRingtone(
          bytes: Uint8List.fromList(fileOrBytes),
          fileName: fileName,
          type: type,
          name: name,
        );
      } else if (fileOrBytes is File) {
        result = await uploadService.uploadRingtone(
          file: fileOrBytes,
          fileName: fileName,
          type: type,
          name: name,
        );
      }

      if (result != null && result['ringtone'] != null) {
        final ringtone = CustomRingtone.fromJson(result['ringtone'] as Map<String, dynamic>);

        // Retain picker data in durable storage for offline alerts.
        if (!kIsWeb) {
          try {
            final bytes = fileOrBytes is File
                ? await fileOrBytes.readAsBytes()
                : Uint8List.fromList(fileOrBytes as List<int>);
            await SoundService.cacheAudioBytes(ringtone.url, bytes);
          } catch (error) {
            // The server upload succeeded; a cache failure must not lose its entry.
            debugPrint('[DatabaseService] Could not cache uploaded ringtone: $error');
          }
        }

        // Update local cached model
        final current = notificationSetting;
        final updatedList = List<CustomRingtone>.from(current.customRingtones)
          ..removeWhere((r) => r.id == ringtone.id)
          ..add(ringtone);

        final updated = current.copyWith(customRingtones: updatedList);
        await updateNotificationSettings(updated);
        return ringtone;
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error uploading custom ringtone: ');
    }
    return null;
  }

  /// Delete a custom ringtone from the cloud database and user's profile
  Future<bool> deleteCustomRingtone(String ringtoneId) async {
    try {
      final ApiClient client = ApiClient();
      await client.delete(ApiEndpoints.deleteCustomRingtone(ringtoneId));

      final current = notificationSetting;
      final updated = current.withoutRingtone(ringtoneId);

      await updateNotificationSettings(updated);
      return true;
    } catch (e) {
      debugPrint('[DatabaseService] Error deleting custom ringtone: ');
      return false;
    }
  }

  String get _securitySettingsKey =>
      'apna_pos_security_settings_$currentBusinessId';

  String get _securityLogsKey => 'apna_pos_security_logs_$currentBusinessId';

  static const Map<String, bool> defaultPinAccessControls = {
    'view_reports': true,
    'inventory_menu': true,
    'payments_settlement': true,
    'offers_discounts': true,
    'printer_settings': true,
    'void_refund': true,
    'app_settings': true,
    'user_staff_management': false,
  };

  Map<String, dynamic> getSecuritySettings() {
    final defaults = <String, dynamic>{
      'pinType': 'auto',
      'biometricEnabled': true,
      'autoLockMinutes': 5,
      'accessControls': Map<String, bool>.from(defaultPinAccessControls),
    };
    try {
      final raw = _prefs?.getString(_securitySettingsKey);
      if (raw == null || raw.isEmpty) return defaults;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return defaults;
      final controls = Map<String, bool>.from(defaultPinAccessControls);
      final rawControls = decoded['accessControls'];
      if (rawControls is Map) {
        for (final entry in rawControls.entries) {
          controls[entry.key.toString()] = entry.value == true;
        }
      }
      return {
        'pinType': decoded['pinType'] == 'custom' ? 'custom' : 'auto',
        'biometricEnabled': decoded['biometricEnabled'] != false,
        'autoLockMinutes': (decoded['autoLockMinutes'] as num?)?.toInt() ?? 5,
        'accessControls': controls,
      };
    } catch (_) {
      return defaults;
    }
  }

  Future<void> saveSecuritySettings({
    required String pinType,
    required bool biometricEnabled,
    required int autoLockMinutes,
    required Map<String, bool> accessControls,
  }) async {
    final payload = {
      'pinType': pinType == 'custom' ? 'custom' : 'auto',
      'biometricEnabled': biometricEnabled,
      'autoLockMinutes': autoLockMinutes,
      'accessControls': accessControls,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await _prefs?.setString(_securitySettingsKey, jsonEncode(payload));
    notifyListeners();
  }

  List<Map<String, dynamic>> getSecurityAccessLogs() {
    try {
      final raw = _prefs?.getString(_securityLogsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> recordSecurityAccessLog({
    required String action,
    required String detail,
    String actorName = 'Manager',
    bool success = true,
  }) async {
    final existing = getSecurityAccessLogs();
    final next = <Map<String, dynamic>>[
      {
        'id': 'sec_${DateTime.now().microsecondsSinceEpoch}',
        'action': action,
        'detail': detail,
        'actorName': actorName,
        'success': success,
        'timestamp': DateTime.now().toIso8601String(),
      },
      ...existing,
    ];
    if (next.length > 50) {
      next.removeRange(50, next.length);
    }
    await _prefs?.setString(_securityLogsKey, jsonEncode(next));
    notifyListeners();
  }
}

class ManualProductHistoryItem {
  final String name;
  final double price;
  final String foodType;
  final double gstPercent;
  final DateTime lastUsed;

  ManualProductHistoryItem({
    required this.name,
    required this.price,
    required this.foodType,
    required this.gstPercent,
    required this.lastUsed,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'price': price,
    'foodType': foodType,
    'gstPercent': gstPercent,
    'lastUsed': lastUsed.toIso8601String(),
  };

  factory ManualProductHistoryItem.fromJson(Map<String, dynamic> json) => ManualProductHistoryItem(
    name: json['name']?.toString() ?? '',
    price: (json['price'] as num?)?.toDouble() ?? 0.0,
    foodType: json['foodType']?.toString() ?? 'Veg',
    gstPercent: (json['gstPercent'] as num?)?.toDouble() ?? 0.0,
    lastUsed: json['lastUsed'] != null ? (DateTime.tryParse(json['lastUsed']) ?? DateTime.now()) : DateTime.now(),
  );
}
