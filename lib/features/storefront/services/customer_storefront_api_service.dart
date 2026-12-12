import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/models/order_model.dart';
import '../../../core/models/restaurant_model.dart';
import '../../../core/services/coupon_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/delivery_calculator.dart';
import '../models/customer_storefront_flow_models.dart';
import '../models/storefront_model.dart';
import 'storefront_order_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_exception.dart';
import 'package:dio/dio.dart';
import '../models/customer_order_status.dart';
import '../widgets/storefront_upi_dialog.dart';
import 'table_qr_phone_auth.dart';

class CustomerStorefrontApiService {
  static Future<void> _historyWrites = Future.value();
  static Zone? _historyZone;

  Future<List<CustomerOrderTrackingModel>> orderHistory(
    String restaurantId,
  ) async {
    final auth = TableQrPhoneAuth(restaurantId: restaurantId);
    if (await auth.token() != null) {
      try {
        return await auth.orders();
      } catch (_) {
        return [];
      }
    }
    final prefs = await SharedPreferences.getInstance();
    try {
      return (jsonDecode(
                prefs.getString('customer_orders_$restaurantId') ?? '[]',
              )
              as List)
          .map(
            (entry) => CustomerOrderTrackingModel.fromJson(
              Map<String, dynamic>.from(entry),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _rememberOrder(CustomerOrderTrackingModel order) {
    final previous = _historyZone == Zone.current ? _historyWrites : Future<void>.value();
    _historyZone = Zone.current;
    final save = previous.then((_) async {
      final history = await orderHistory(order.restaurantId);
      history.removeWhere((entry) => entry.orderId == order.orderId);
      history.insert(0, order);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'customer_orders_${order.restaurantId}',
        jsonEncode(history.take(50).map((entry) => entry.toJson()).toList()),
      );
    });
    return _historyWrites = save.catchError((Object _) {});
  }

  static final CustomerStorefrontApiService _instance =
      CustomerStorefrontApiService._internal();
  factory CustomerStorefrontApiService() => _instance;
  CustomerStorefrontApiService._internal();

  final DatabaseService _db = DatabaseService();
  final FirestoreService _firestore = FirestoreService();

  static const String _prefCustomerKey = 'customer_storefront_active_profile';
  static const String _prefActiveOrderKey = 'customer_storefront_active_order';

  final Map<String, ConfirmTablePhone> _verification = {};

  String _phoneKey(String restaurantId, String phone) {
    final digits = phone
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp(r'^91(?=\d{10}$)'), '');
    return '$restaurantId|$digits';
  }

  Future<String> sendOtp(String phone, {required String restaurantId}) async {
    final business = restaurantId;
    if (business.isEmpty) {
      throw StateError('Choose a restaurant before signing in.');
    }
    final challenge = await TableQrPhoneAuth(
      restaurantId: business,
    ).send(phone);
    final key = _phoneKey(business, phone);
    _verification[key] = (code, {name}) async {
      final customer = await challenge.confirm!(code, name: name);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('customer_auth_restaurant', business);
      await _saveProfileLocally(customer);
      return customer;
    };
    return 'whatsapp';
  }

  Future<CustomerProfileModel?> verifyOtp(
    String phone,
    String otp, {
    required String restaurantId,
    String? name,
  }) async {
    final key = _phoneKey(restaurantId, phone);
    final verify = _verification[key];
    if (verify == null) return null;
    try {
      final customer = await verify(otp, name: name);
      _verification.remove(key);
      return customer;
    } catch (_) {
      return null;
    }
  }

  /// Fetches dynamic server-side delivery fee & coverage quote with instant local fallback.
  Future<DeliveryQuoteResult> fetchDeliveryQuote({
    required RestaurantModel restaurant,
    required double subtotal,
    OrderType orderType = OrderType.delivery,
    double? customerLat,
    double? customerLng,
    double? distanceKm,
  }) async {
    final isDelivery = orderType == OrderType.delivery;
    final cleanSlug = restaurant.storefrontSlug.trim().toLowerCase();
    if (cleanSlug.isNotEmpty && cleanSlug != 'preview' && isDelivery) {
      try {
        final res = await ApiClient().post(
          ApiEndpoints.storefrontDeliveryQuote(cleanSlug),
          data: {
            'subtotal': subtotal,
            'orderType': 'delivery',
            'distanceKm': ?distanceKm,
            'latitude': ?customerLat,
            'longitude': ?customerLng,
          },
        );
        if (res is Map && res['data'] is Map) {
          return DeliveryQuoteResult.fromJson(
            Map<String, dynamic>.from(res['data'] as Map),
          );
        }
      } catch (_) {}
    }
    return DeliveryCalculator.calculateQuote(
      restaurant,
      subtotal: subtotal,
      isDeliveryOrder: isDelivery,
      distanceKm: distanceKm,
      customerLat: customerLat,
      customerLng: customerLng,
    );
  }

  /// Fetch active storefront coupons dynamically for a restaurant.
  Future<List<CouponModel>> fetchStorefrontCoupons(
    String restaurantId, {
    bool preview = false,
  }) async {
    final localCoupons = CouponService().cachedCoupons;
    if (preview && _db.restaurant?.id == restaurantId && localCoupons.isNotEmpty) {
      return localCoupons
          .where((c) => c.isPublicProfileVisible && c.isCurrentlyActive)
          .toList();
    }
    if (restaurantId.trim().isEmpty) return const [];
    try {
      final res = await ApiClient().get(
        '/storefront/${Uri.encodeComponent(restaurantId)}/coupons',
      );
      if (res is Map && res['data'] is List) {
        return (res['data'] as List)
            .whereType<Map>()
            .map((row) => CouponModel.fromJson(Map<String, dynamic>.from(row)))
            .where((c) => c.isPublicProfileVisible && c.isCurrentlyActive)
            .toList();
      }
    } catch (e) {
      debugPrint('[CustomerStorefrontApiService] fetchStorefrontCoupons: $e');
    }
    if (_db.restaurant?.id == restaurantId && localCoupons.isNotEmpty) {
      return localCoupons
          .where((c) => c.isPublicProfileVisible && c.isCurrentlyActive)
          .toList();
    }
    return const [];
  }

  /// Validate a coupon code and calculate discount quote against live backend.
  Future<Map<String, dynamic>?> quoteStorefrontCoupon({
    required String restaurantId,
    required String code,
    required double subtotal,
    required String orderType,
    required List<StorefrontCartItem> cartItems,
    String? customerPhone,
    String? channel,
  }) async {
    if (restaurantId.trim().isEmpty || code.trim().isEmpty) return null;
    final resolvedChannel = channel ??
        (orderType.toLowerCase().contains('dine') ? 'table_qr' : 'online');
    final response = await ApiClient().post(
      '/storefront/${Uri.encodeComponent(restaurantId)}/coupon-quote',
      data: {
        'code': code.trim().toUpperCase(),
        'subtotal': subtotal,
        'customerPhone': customerPhone,
        'orderType': orderType,
        'channel': resolvedChannel,
        'cartItems': cartItems
            .map(
              (line) => {
                'productId': line.item.productId,
                'price': line.unitPrice,
                'name': line.item.name,
                'category': line.item.category,
                'quantity': line.quantity,
              },
            )
            .toList(),
      },
    );
    if (response is Map && response['data'] is Map) {
      return Map<String, dynamic>.from(response['data'] as Map);
    }
    return null;
  }

  /// Get active logged-in customer profile
  Future<CustomerProfileModel?> getCurrentCustomer({
    String? restaurantId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final business =
        restaurantId ?? prefs.getString('customer_auth_restaurant');
    if (business == null || business.isEmpty) return null;
    CustomerProfileModel? customer;
    try {
      customer = await TableQrPhoneAuth(restaurantId: business).restore();
    } catch (_) {
      return null;
    }
    if (customer == null) return null;
    try {
      final cached = CustomerProfileModel.fromJson(
        jsonDecode(prefs.getString(_prefCustomerKey) ?? '{}'),
      );
      if (cached.id == customer.id) {
        return customer.copyWith(addresses: cached.addresses);
      }
    } catch (_) {}
    return customer;
  }

  /// Update customer profile details
  Future<bool> updateCustomerProfile(CustomerProfileModel profile) async {
    await _saveProfileLocally(profile);
    try {
      await _firestore.saveCustomerProfile(profile.toJson());
      return true;
    } catch (e) {
      debugPrint(
        '[CustomerStorefrontApiService] Error syncing profile to cloud: $e',
      );
      return true; // Local persistence succeeded
    }
  }

  /// Add or update an address
  Future<CustomerProfileModel?> saveAddress(
    CustomerAddressModel address,
  ) async {
    final current = await getCurrentCustomer();
    if (current == null) return null;

    final updatedAddresses = List<CustomerAddressModel>.from(current.addresses);
    final existingIdx = updatedAddresses.indexWhere((a) => a.id == address.id);
    if (existingIdx >= 0) {
      updatedAddresses[existingIdx] = address;
    } else {
      updatedAddresses.add(address);
    }

    final updatedProfile = current.copyWith(addresses: updatedAddresses);
    await updateCustomerProfile(updatedProfile);
    return updatedProfile;
  }

  /// Log out customer
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefCustomerKey);
  }

  Future<void> _saveProfileLocally(CustomerProfileModel profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCustomerKey, jsonEncode(profile.toJson()));
    } catch (e) {
      debugPrint(
        '[CustomerStorefrontApiService] Error saving profile locally: $e',
      );
    }
  }

  /// Place dynamic customer order across DatabaseService, Cloud Firestore, and API
  Future<CustomerOrderTrackingModel?> placeCustomerOrder({
    required RestaurantModel restaurant,
    required CustomerProfileModel customer,
    required CustomerAddressModel selectedAddress,
    required List<StorefrontCartItem> cartItems,
    required String paymentMethod,
    required double subtotal,
    required double deliveryFee,
    required double tax,
    required double grandTotal,
    double discount = 0.0,
    String? couponCode,
    String deliveryInstructions = '',
    String? tableNumber,
    OrderType orderType = OrderType.delivery,
    double codCharge = 0.0,
    CustomerOrderTrackingModel? existingOrder,
  }) async {
    final now = DateTime.now();
    final datePrefix =
        '${now.year.toString().substring(2)}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final randomSuffix = (1000 + Random().nextInt(9000)).toString();
    final orderNumber = '#ORD-$datePrefix-$randomSuffix';
    final orderId = 'ord_${now.millisecondsSinceEpoch}_$randomSuffix';
    final nowIso = now.toIso8601String();
    final bool isDineIn =
        orderType == OrderType.dineIn ||
        (tableNumber != null && tableNumber.trim().isNotEmpty);
    final String resolvedAddress = isDineIn
        ? 'Table ${tableNumber?.trim() ?? "Dine-In"}'
        : '${selectedAddress.label}: ${selectedAddress.fullAddress}';

    // 1. Build Item Summaries
    final itemSummaries = cartItems.map((c) {
      return CustomerOrderItemSummary(
        name: c.item.name,
        size: c.selectedSize != null
            ? '${c.selectedSize!.name} (${c.selectedSize!.description})'
            : '',
        quantity: c.quantity,
        price: c.unitPrice,
        addons: c.selectedAddons
            .where((a) => a.isSelected)
            .map((a) => a.name)
            .toList(),
        instructions: c.instructions.isNotEmpty ? c.instructions : null,
      );
    }).toList();

    final bool isTableDineIn =
        isDineIn || (tableNumber != null && tableNumber.trim().isNotEmpty);
    final lowerPay = paymentMethod.trim().toLowerCase();
    final bool isCash = lowerPay.contains('cash') || lowerPay == 'cod';
    final bool isPayAtCounter =
        lowerPay.contains('pay at counter') || lowerPay.contains('pay at store');
    final bool isExplicitOnlineForTable =
        isTableDineIn &&
        !isPayAtCounter &&
        !isCash &&
        (lowerPay.contains('upi') ||
            lowerPay.contains('card') ||
            lowerPay.contains('net') ||
            lowerPay.contains('wallet'));
    // Payment is only confirmed paid after server verification; never mark paid solely from selection.
    const bool resolvedIsPaid = false;
    const String resolvedPaymentStatus = 'pending';
    final String resolvedPaymentMethod = isTableDineIn
        ? (isExplicitOnlineForTable
            ? (lowerPay.contains('card')
                ? 'Credit / Debit Card'
                : lowerPay.contains('net')
                    ? 'Net Banking'
                    : lowerPay.contains('wallet')
                        ? 'Wallets'
                        : 'UPI')
            : isCash
                ? 'Cash on Delivery'
                : 'Pay at Counter / Table')
        : isPayAtCounter
            ? 'Pay at Store'
            : isCash
                ? 'Cash on Delivery'
                : lowerPay.contains('card')
                    ? 'Credit / Debit Card'
                    : lowerPay.contains('net')
                        ? 'Net Banking'
                        : lowerPay.contains('wallet')
                            ? 'Wallets'
                            : 'UPI';

    final String resolvedEta = isDineIn
        ? '15 - 20 mins'
        : (restaurant.deliverySettingsConfigured &&
                restaurant.deliveryEstimatedTime.trim().isNotEmpty
            ? restaurant.deliveryEstimatedTime.trim()
            : '25 - 35 mins');

    // 2. Build Tracking Model
    var trackingModel = CustomerOrderTrackingModel(
      orderId: orderId,
      orderNumber: orderNumber,
      restaurantId: restaurant.id,
      restaurantName: restaurant.name,
      status: 'pending',
      currentStepIndex: 0,
      estimatedDeliveryMinutes: resolvedEta,
      items: itemSummaries,
      subtotal: subtotal,
      deliveryFee: deliveryFee,
      tax: tax,
      discount: discount,
      grandTotal: grandTotal,
      paymentMethod: resolvedPaymentMethod,
      paymentStatus: 'Pending',
      deliveryAddress: resolvedAddress,
      deliveryInstructions: deliveryInstructions,
      createdAt: now,
    );

    try {
      final savedOrder = await StorefrontOrderService().submit(
        OrderModel(
          id: orderId,
          orderNumber: orderNumber,
          items: cartItems.map((c) => c.toCartItemModel()).toList(),
          orderType: isDineIn ? OrderType.dineIn : orderType,
          tableNumber: tableNumber?.trim(),
          status: OrderStatus.pending,
          subtotal: subtotal,
          discountAmount: discount,
          couponCode: couponCode,
          couponDiscount: couponCode == null ? 0 : discount,
          taxAmount: tax,
          deliveryCharge: isDineIn ? 0 : deliveryFee,
          totalAmount: grandTotal,
          paymentMethod: resolvedPaymentMethod,
          paymentStatus: resolvedPaymentStatus,
          isPaid: resolvedIsPaid,
          customerName: customer.name,
          customerPhone: customer.phone,
          deliveryAddress: resolvedAddress,
          createdAt: nowIso,
          orderSource: 'storefront',
          notes: deliveryInstructions.trim().isNotEmpty
              ? deliveryInstructions.trim()
              : null,
        ),
        restaurant,
        notes: deliveryInstructions,
        customerLatitude: selectedAddress.latitude,
        customerLongitude: selectedAddress.longitude,
        distanceKm: DeliveryCalculator.calculateDistanceKm(
          restaurant.outletLatitude,
          restaurant.outletLongitude,
          selectedAddress.latitude,
          selectedAddress.longitude,
        ),
        codCharge: codCharge,
        existingOrderId: isDineIn ? existingOrder?.orderId : null,
        existingOrderNumber: isDineIn ? existingOrder?.orderNumber : null,
      );
      final serverMerged = _didServerMergeOrder(
        savedOrder: savedOrder,
        addedItems: cartItems,
        addedSubtotal: subtotal,
        addedGrandTotal: grandTotal,
      );
      var orderForDb = savedOrder;
      if (serverMerged) {
        trackingModel = trackingModel.copyWith(
          orderId: savedOrder.id,
          orderNumber: savedOrder.orderNumber,
          status: savedOrder.status.name,
          currentStepIndex: CustomerOrderStatus.resolve({'status': savedOrder.status.name}).step,
          paymentStatus: savedOrder.isPaid ? 'Paid' : savedOrder.paymentStatus,
          items: _summariesFromOrderModel(
            savedOrder,
            existingSummaries: existingOrder?.items ?? const [],
            addedSummaries: itemSummaries,
          ),
          subtotal: savedOrder.subtotal,
          deliveryFee: savedOrder.deliveryCharge,
          tax: savedOrder.taxAmount,
          discount: savedOrder.discountAmount,
          grandTotal: savedOrder.totalAmount,
          createdAt: existingOrder?.createdAt ?? DateTime.tryParse(savedOrder.createdAt),
        );
      } else if (isDineIn && existingOrder != null) {
        trackingModel = _mergeTrackingOrders(existingOrder, trackingModel);
        orderForDb = savedOrder.copyWith(
          id: trackingModel.orderId,
          orderNumber: trackingModel.orderNumber,
          items: trackingModel.items
              .map(
                (s) => CartItemModel.fromJson({
                  'name': s.name,
                  'price': s.price,
                  'quantity': s.quantity,
                  'note': s.instructions ?? '',
                }),
              )
              .toList(),
          subtotal: trackingModel.subtotal,
          taxAmount: trackingModel.tax,
          discountAmount: trackingModel.discount,
          totalAmount: trackingModel.grandTotal,
          notes: trackingModel.deliveryInstructions.trim().isNotEmpty
              ? trackingModel.deliveryInstructions.trim()
              : null,
        );
      } else {
        trackingModel = trackingModel.copyWith(
          orderId: savedOrder.id,
          orderNumber: savedOrder.orderNumber,
          status: savedOrder.status.name,
          currentStepIndex: CustomerOrderStatus.resolve({'status': savedOrder.status.name}).step,
          paymentStatus: savedOrder.isPaid ? 'Paid' : savedOrder.paymentStatus,
        );
      }
      await _db.placeOnlineStorefrontOrder(
        orderForDb,
        skipFirestoreSync: true,
        showIncomingAlert: false,
      );
    } on ApiException {
      rethrow;
    } catch (error) {
      debugPrint(
        '[CustomerStorefrontApiService] Restaurant order submission failed: $error',
      );
      return null;
    }

    // 6. Cache active order locally
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefActiveOrderKey,
        jsonEncode(trackingModel.toJson()),
      );
    } catch (_) {}

    await _rememberOrder(trackingModel);
    return trackingModel;
  }

  bool _didServerMergeOrder({
    required OrderModel savedOrder,
    required List<StorefrontCartItem> addedItems,
    required double addedSubtotal,
    required double addedGrandTotal,
  }) {
    if (savedOrder.items.length != addedItems.length) return true;
    final addedTotalQty = addedItems.fold<int>(0, (sum, item) => sum + item.quantity);
    final savedTotalQty = savedOrder.items.fold<int>(0, (sum, item) => sum + item.quantity);
    if (savedTotalQty > addedTotalQty) return true;
    if ((savedOrder.totalAmount - addedGrandTotal).abs() > 0.01) return true;
    if ((savedOrder.subtotal - addedSubtotal).abs() > 0.01) return true;
    return false;
  }

  List<CustomerOrderItemSummary> _summariesFromOrderModel(
    OrderModel savedOrder, {
    List<CustomerOrderItemSummary> existingSummaries = const [],
    List<CustomerOrderItemSummary> addedSummaries = const [],
  }) {
    final lookup = <String, CustomerOrderItemSummary>{
      for (final s in existingSummaries) s.name.trim().toLowerCase(): s,
      for (final s in addedSummaries) s.name.trim().toLowerCase(): s,
    };
    return savedOrder.items.map((line) {
      final key = line.item.name.trim().toLowerCase();
      final meta = lookup[key];
      final rawNote = line.note?.trim() ?? '';
      return CustomerOrderItemSummary(
        name: line.item.name,
        size: meta?.size ?? '',
        quantity: line.quantity,
        price: line.item.effectivePrice > 0 ? line.item.effectivePrice : line.item.price,
        addons: meta?.addons ?? const [],
        instructions: rawNote.isNotEmpty ? rawNote : meta?.instructions,
      );
    }).toList();
  }

  CustomerOrderTrackingModel _mergeTrackingOrders(
    CustomerOrderTrackingModel existing,
    CustomerOrderTrackingModel added,
  ) {
    final merged = List<CustomerOrderItemSummary>.from(existing.items);
    for (final line in added.items) {
      final idx = merged.indexWhere(
        (row) =>
            row.name.trim().toLowerCase() == line.name.trim().toLowerCase() &&
            (row.price - line.price).abs() < 0.01 &&
            row.size == line.size &&
            (row.instructions ?? '').trim() == (line.instructions ?? '').trim(),
      );
      if (idx >= 0) {
        final prev = merged[idx];
        merged[idx] = CustomerOrderItemSummary(
          name: prev.name,
          size: prev.size,
          quantity: prev.quantity + line.quantity,
          price: prev.price,
          addons: prev.addons,
          instructions: prev.instructions,
        );
      } else {
        merged.add(line);
      }
    }
    final existingNote = existing.deliveryInstructions.trim();
    final addedNote = added.deliveryInstructions.trim();
    final combinedNote = addedNote.isEmpty
        ? existingNote
        : (existingNote.isEmpty || existingNote.contains(addedNote)
              ? addedNote
              : '$existingNote | $addedNote');
    return existing.copyWith(
      status: existing.status.toLowerCase() == 'ready' ? 'preparing' : existing.status,
      items: merged,
      subtotal: double.parse((existing.subtotal + added.subtotal).toStringAsFixed(2)),
      tax: double.parse((existing.tax + added.tax).toStringAsFixed(2)),
      discount: double.parse((existing.discount + added.discount).toStringAsFixed(2)),
      grandTotal: double.parse((existing.grandTotal + added.grandTotal).toStringAsFixed(2)),
      deliveryInstructions: combinedNote,
    );
  }

  String _storefrontSlugFor(RestaurantModel restaurant) {
    if (restaurant.storefrontSlug.trim().isNotEmpty) {
      return restaurant.storefrontSlug.trim();
    }
    if (restaurant.slug.trim().isNotEmpty) {
      return restaurant.slug.trim();
    }
    return restaurant.id.trim();
  }

  String _generateHex32Key() {
    final rng = Random.secure();
    return List.generate(32, (_) => rng.nextInt(16).toRadixString(16)).join();
  }

  /// Starts a verified UPI checkout session (Paytm Business / Razorpay Dynamic QR) on the server.
  Future<Map<String, dynamic>> startUpiCheckout({
    required RestaurantModel restaurant,
    required CustomerProfileModel customer,
    required CustomerAddressModel selectedAddress,
    required List<StorefrontCartItem> cartItems,
    required double grandTotal,
    String? couponCode,
    String deliveryInstructions = '',
    String? tableNumber,
    OrderType orderType = OrderType.delivery,
    String? idempotencyKey,
  }) async {
    final slug = _storefrontSlugFor(restaurant);
    final bool isDineIn =
        orderType == OrderType.dineIn ||
        (tableNumber != null && tableNumber.trim().isNotEmpty);
    final hexObjectId = RegExp(r'^[a-fA-F0-9]{24}$');

    final serializedItems = cartItems.map((c) {
      final selectedAddons = c.selectedAddons.where((a) => a.isSelected).toList();
      final addonIds = <String>[];
      final addonNames = <String>[];
      for (final a in selectedAddons) {
        if (hexObjectId.hasMatch(a.id)) {
          addonIds.add(a.id);
        } else if (a.name.trim().isNotEmpty) {
          addonNames.add(a.name.trim());
        }
      }
      return {
        'productId': c.item.productId.isNotEmpty ? c.item.productId : c.item.id,
        if (c.selectedSize != null && c.selectedSize!.name.trim().isNotEmpty)
          'variant': c.selectedSize!.name.trim(),
        'quantity': c.quantity,
        if (addonIds.isNotEmpty) 'addonIds': addonIds,
        if (addonNames.isNotEmpty) 'addonNames': addonNames,
        if (c.instructions.trim().isNotEmpty) 'instructions': c.instructions.trim(),
      };
    }).toList();

    final authOptions = await TableQrPhoneAuth(restaurantId: restaurant.id).options();
    final response = await ApiClient().post(
      ApiEndpoints.storefrontUpiCheckout(slug),
      data: {
        'idempotencyKey': idempotencyKey ?? _generateHex32Key(),
        'businessId': restaurant.id,
        'orderType': isDineIn ? 'dineIn' : orderType.name,
        if (isDineIn && tableNumber != null && tableNumber.trim().isNotEmpty)
          'tableNumber': tableNumber.trim(),
        'customerName': customer.name,
        'customerPhone': customer.phone,
        'deliveryAddress': isDineIn ? '' : selectedAddress.fullAddress,
        if (!isDineIn && selectedAddress.latitude != null)
          'latitude': selectedAddress.latitude,
        if (!isDineIn && selectedAddress.longitude != null)
          'longitude': selectedAddress.longitude,
        if (couponCode != null && couponCode.trim().isNotEmpty)
          'couponCode': couponCode.trim().toUpperCase(),
        if (deliveryInstructions.trim().isNotEmpty) 'notes': deliveryInstructions.trim(),
        'totalAmount': grandTotal,
        'items': serializedItems,
      },
      options: authOptions,
    );

    final data = response is Map && response['data'] is Map
        ? Map<String, dynamic>.from(response['data'] as Map)
        : <String, dynamic>{};
    if (data.isEmpty) {
      throw ApiException(message: 'Unable to initiate UPI verification. Please try again.');
    }
    return data;
  }

  /// Verifies payment status with the server-side payment gateway (Paytm / Razorpay).
  Future<Map<String, dynamic>> verifyUpiCheckout({
    required RestaurantModel restaurant,
    required String checkoutId,
    String? checkoutToken,
  }) async {
    final slug = _storefrontSlugFor(restaurant);
    final authOptions = await TableQrPhoneAuth(restaurantId: restaurant.id).options();
    final mergedHeaders = <String, dynamic>{
      ...?authOptions.headers,
      if (checkoutToken != null && checkoutToken.trim().isNotEmpty)
        'x-checkout-token': checkoutToken.trim(),
    };
    final response = await ApiClient().post(
      ApiEndpoints.storefrontUpiCheckoutVerify(slug, checkoutId),
      data: {
        if (checkoutToken != null && checkoutToken.trim().isNotEmpty)
          'checkoutToken': checkoutToken.trim(),
      },
      options: Options(headers: mergedHeaders),
    );
    return response is Map && response['data'] is Map
        ? Map<String, dynamic>.from(response['data'] as Map)
        : <String, dynamic>{};
  }

  /// Runs the full UPI payment + server verification flow and ONLY creates/records
  /// a PAID order after the gateway confirms the transaction.
  Future<CustomerOrderTrackingModel?> payAndPlaceUpiOrder({
    required RestaurantModel restaurant,
    required CustomerProfileModel customer,
    required CustomerAddressModel selectedAddress,
    required List<StorefrontCartItem> cartItems,
    required double subtotal,
    required double deliveryFee,
    required double tax,
    required double grandTotal,
    required PresentUpiPayment presentUpi,
    double discount = 0.0,
    String? couponCode,
    String deliveryInstructions = '',
    String? tableNumber,
    OrderType orderType = OrderType.delivery,
  }) async {
    final idempotencyKey = _generateHex32Key();
    final startResult = await startUpiCheckout(
      restaurant: restaurant,
      customer: customer,
      selectedAddress: selectedAddress,
      cartItems: cartItems,
      grandTotal: grandTotal,
      couponCode: couponCode,
      deliveryInstructions: deliveryInstructions,
      tableNumber: tableNumber,
      orderType: orderType,
      idempotencyKey: idempotencyKey,
    );

    Map<String, dynamic>? finalResult = startResult;
    if (startResult['status'] != 'paid') {
      final checkoutId = (startResult['checkoutId'] ?? '').toString();
      final checkoutToken = (startResult['checkoutToken'] ?? '').toString();
      if (checkoutId.isEmpty) {
        throw ApiException(message: 'Unable to open UPI checkout session.');
      }
      finalResult = await presentUpi(
        startResult,
        () => verifyUpiCheckout(
          restaurant: restaurant,
          checkoutId: checkoutId,
          checkoutToken: checkoutToken,
        ),
      );
    }

    if (finalResult == null) {
      throw ApiException(
        message: 'UPI payment was cancelled. No order was placed.',
        code: 'UPI_CANCELLED',
      );
    }

    final status = finalResult['status']?.toString();
    if (status != 'paid' || finalResult['receipt'] is! Map) {
      final errMsg = switch (status) {
        'failed' => 'UPI payment failed. Please retry or select another payment method.',
        'expired' => 'UPI payment link expired before confirmation.',
        _ => 'Payment could not be verified yet. Please check your UPI app.',
      };
      throw ApiException(message: errMsg, code: 'UPI_NOT_VERIFIED');
    }

    final receipt = Map<String, dynamic>.from(finalResult['receipt'] as Map);
    final now = DateTime.now();
    final bool isDineIn =
        orderType == OrderType.dineIn ||
        (tableNumber != null && tableNumber.trim().isNotEmpty);
    final String resolvedAddress = isDineIn
        ? 'Table ${tableNumber?.trim() ?? "Dine-In"}'
        : '${selectedAddress.label}: ${selectedAddress.fullAddress}';
    final resolvedId = (receipt['orderId'] ?? receipt['_id'] ?? '').toString();
    final resolvedNumber = (receipt['orderNumber'] ?? '#ONL-${now.millisecondsSinceEpoch}').toString();

    final itemSummaries = cartItems.map((c) {
      return CustomerOrderItemSummary(
        name: c.item.name,
        size: c.selectedSize != null
            ? '${c.selectedSize!.name} (${c.selectedSize!.description})'
            : '',
        quantity: c.quantity,
        price: c.unitPrice,
        addons: c.selectedAddons.where((a) => a.isSelected).map((a) => a.name).toList(),
        instructions: c.instructions.isNotEmpty ? c.instructions : null,
      );
    }).toList();

    final savedOrder = OrderModel(
      id: resolvedId,
      orderNumber: resolvedNumber,
      items: cartItems.map((c) => c.toCartItemModel()).toList(),
      orderType: isDineIn ? OrderType.dineIn : orderType,
      tableNumber: tableNumber?.trim(),
      status: OrderStatus.pending,
      subtotal: (receipt['subtotal'] as num?)?.toDouble() ?? subtotal,
      discountAmount: (receipt['discountAmount'] as num?)?.toDouble() ?? discount,
      couponCode: receipt['couponCode']?.toString() ?? couponCode,
      couponDiscount: (receipt['discountAmount'] as num?)?.toDouble() ?? discount,
      taxAmount: (receipt['taxAmount'] as num?)?.toDouble() ?? tax,
      deliveryCharge: (receipt['deliveryCharge'] as num?)?.toDouble() ?? (isDineIn ? 0.0 : deliveryFee),
      totalAmount: (receipt['totalAmount'] as num?)?.toDouble() ?? grandTotal,
      paymentMethod: 'UPI',
      paymentStatus: 'paid',
      isPaid: true,
      customerName: customer.name,
      customerPhone: customer.phone,
      deliveryAddress: resolvedAddress,
      createdAt: receipt['createdAt']?.toString() ?? now.toIso8601String(),
      orderSource: 'storefront',
      notes: (receipt['notes']?.toString().trim().isNotEmpty == true)
          ? receipt['notes'].toString().trim()
          : (deliveryInstructions.trim().isNotEmpty ? deliveryInstructions.trim() : null),
      isSynced: true,
    );

    unawaited(_firestore.submitStorefrontOrder(savedOrder, restaurantId: restaurant.id));
    await _db.placeOnlineStorefrontOrder(
      savedOrder,
      skipFirestoreSync: true,
      showIncomingAlert: false,
    );

    final trackingModel = CustomerOrderTrackingModel(
      orderId: resolvedId,
      orderNumber: resolvedNumber,
      restaurantId: restaurant.id,
      restaurantName: restaurant.name,
      status: receipt['status']?.toString() ?? 'pending',
      currentStepIndex: 0,
      estimatedDeliveryMinutes: isDineIn
          ? '15 - 20 mins'
          : (restaurant.deliverySettingsConfigured &&
                  restaurant.deliveryEstimatedTime.trim().isNotEmpty
              ? restaurant.deliveryEstimatedTime.trim()
              : '25 - 35 mins'),
      items: itemSummaries,
      subtotal: savedOrder.subtotal,
      deliveryFee: savedOrder.deliveryCharge,
      tax: savedOrder.taxAmount,
      discount: savedOrder.discountAmount,
      grandTotal: savedOrder.totalAmount,
      paymentMethod: 'UPI',
      paymentStatus: 'Paid',
      deliveryAddress: resolvedAddress,
      deliveryInstructions: deliveryInstructions,
      createdAt: DateTime.tryParse(savedOrder.createdAt) ?? now,
    );

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefActiveOrderKey, jsonEncode(trackingModel.toJson()));
    } catch (_) {}

    await _rememberOrder(trackingModel);
    return trackingModel;
  }

  List<CustomerOrderItemSummary> _mergeTrackingItemMetadata(
    List<dynamic> rawItems,
    List<CustomerOrderItemSummary> existingItems,
  ) {
    final existingLookup = {
      for (final item in existingItems) item.name.trim().toLowerCase(): item,
    };
    return rawItems.whereType<Map>().map((raw) {
      final parsed = CustomerOrderItemSummary.fromJson(Map<String, dynamic>.from(raw));
      final prev = existingLookup[parsed.name.trim().toLowerCase()];
      if (parsed.size.isEmpty && parsed.addons.isEmpty && prev != null) {
        return CustomerOrderItemSummary(
          name: parsed.name,
          size: prev.size,
          quantity: parsed.quantity,
          price: parsed.price > 0 ? parsed.price : prev.price,
          addons: prev.addons,
          instructions: parsed.instructions ?? prev.instructions,
        );
      }
      return parsed;
    }).where((item) => item.name.trim().isNotEmpty).toList();
  }

  CustomerOrderTrackingModel _applyOrderStatusPayload(
    CustomerOrderTrackingModel base,
    Map<String, dynamic> data, {
    bool authoritative = false,
  }) {
    final status = CustomerOrderStatus.resolve(data);
    List<CustomerOrderItemSummary>? updatedItems;
    var applyUpdatedTotals = false;
    if (data['items'] is List && (data['items'] as List).isNotEmpty) {
      final parsedList = _mergeTrackingItemMetadata(data['items'] as List, base.items);
      final incomingTotal =
          (data['totalAmount'] as num?)?.toDouble() ??
          (data['grandTotal'] as num?)?.toDouble();
      final existingTotalQty = base.items.fold<int>(0, (s, i) => s + i.quantity);
      final parsedTotalQty = parsedList.fold<int>(0, (s, i) => s + i.quantity);
      final isNotRegressing = parsedList.length >= base.items.length &&
          parsedTotalQty >= existingTotalQty &&
          (incomingTotal == null || incomingTotal >= base.grandTotal - 0.01);
      if (parsedList.isNotEmpty && (authoritative || isNotRegressing)) {
        updatedItems = parsedList;
        applyUpdatedTotals = true;
      }
    }
    return base.copyWith(
      status: status.name,
      currentStepIndex: status.step,
      paymentStatus: data['paymentStatus']?.toString() ?? base.paymentStatus,
      items: updatedItems,
      subtotal: applyUpdatedTotals ? (data['subtotal'] as num?)?.toDouble() : null,
      tax: applyUpdatedTotals
          ? ((data['taxAmount'] as num?)?.toDouble() ?? (data['tax'] as num?)?.toDouble())
          : null,
      discount: applyUpdatedTotals
          ? ((data['discountAmount'] as num?)?.toDouble() ?? (data['discount'] as num?)?.toDouble())
          : null,
      grandTotal: applyUpdatedTotals
          ? ((data['totalAmount'] as num?)?.toDouble() ?? (data['grandTotal'] as num?)?.toDouble())
          : null,
    );
  }

  /// Fetch latest server order status including merchant-added POS items & totals
  Future<CustomerOrderTrackingModel?> refreshOrderTracking(
    CustomerOrderTrackingModel order,
    RestaurantModel restaurant,
  ) async {
    try {
      final response = await ApiClient().get(
        '${ApiEndpoints.storefrontOrder(_storefrontSlugFor(restaurant))}/${Uri.encodeComponent(order.orderId)}/status',
        queryParameters: {'orderNumber': order.orderNumber},
        options: Options(
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );
      if (response is Map && response['data'] is Map) {
        final updated = _applyOrderStatusPayload(
          order,
          Map<String, dynamic>.from(response['data']),
          authoritative: true,
        );
        unawaited(_rememberOrder(updated));
        return updated;
      }
    } catch (_) {}
    return null;
  }

  /// Real-time stream of order status updates
  Stream<CustomerOrderTrackingModel?> streamOrderStatus(
    String orderId, {
    CustomerOrderTrackingModel? receipt,
    RestaurantModel? restaurant,
  }) {
    late StreamController<CustomerOrderTrackingModel?> controller;
    StreamSubscription<Map<String, dynamic>?>? subscription;
    Timer? timer;
    var polling = false;
    var authoritative = false;
    CustomerOrderTrackingModel? latest = receipt;

    void emit(Map<String, dynamic> data) {
      if (controller.isClosed) return;
      final status = CustomerOrderStatus.resolve(data);
      final base = latest;
      if (base == null) return;
      // Terminal receipts cannot regress when an older cache snapshot arrives.
      if (['completed', 'cancelled'].contains(base.status) &&
          base.status != status.name) {
        return;
      }
      latest = _applyOrderStatusPayload(base, data, authoritative: authoritative);
      controller.add(latest);
      unawaited(_rememberOrder(latest!));
    }

    Future<void> refresh() async {
      if (polling ||
          controller.isClosed ||
          receipt == null ||
          restaurant == null) {
        return;
      }
      polling = true;
      try {
        final response = await ApiClient().get(
          '${ApiEndpoints.storefrontOrder(_storefrontSlugFor(restaurant))}/${Uri.encodeComponent(orderId)}/status',
          queryParameters: {'orderNumber': receipt.orderNumber},
          options: Options(
            receiveTimeout: const Duration(seconds: 8),
            sendTimeout: const Duration(seconds: 8),
          ),
        );
        if (response is Map && response['data'] is Map) {
          authoritative = true;
          emit(Map<String, dynamic>.from(response['data']));
        }
      } catch (_) {
        // A transient connection failure must not reset a known order status.
      } finally {
        polling = false;
      }
    }

    // 1. Check local order first
    void checkLocal() {
      final local = _db.orders
          .where((o) => o.id == orderId || o.orderNumber == orderId)
          .firstOrNull;
      if (local != null) {
        if (authoritative) return;
        int stepIdx = 0;
        if (local.status == OrderStatus.preparing) stepIdx = 1;
        if (local.status == OrderStatus.ready) stepIdx = 2;
        if (local.status == OrderStatus.completed) stepIdx = 3;

        final model = CustomerOrderTrackingModel(
          orderId: local.id,
          orderNumber: local.orderNumber,
          restaurantId: _db.restaurant?.id ?? 'rest_01',
          restaurantName: _db.restaurant?.name ?? 'Pizza 47',
          status: local.status.name,
          currentStepIndex: stepIdx,
          subtotal: local.subtotal,
          deliveryFee: local.deliveryCharge,
          tax: local.taxAmount,
          discount: local.discountAmount,
          grandTotal: local.totalAmount,
          paymentMethod: local.paymentMethod,
          paymentStatus: local.isPaid ? 'Paid' : 'Pending',
          deliveryAddress: local.deliveryAddress ?? '',
          createdAt: DateTime.tryParse(local.createdAt) ?? DateTime.now(),
        );
        latest ??= model;
        final json = local.toJson();
        if (local.items.any((line) => line.kotQuantity > 0)) {
          json['kotStatus'] = 'sent';
        }
        emit(json);
      }
    }

    controller = StreamController<CustomerOrderTrackingModel?>(
      onListen: () {
        if (latest != null) controller.add(latest);
        _db.addListener(checkLocal);
        checkLocal();
        subscription = _firestore.streamStorefrontOrder(orderId).listen((data) {
          if (data != null && !authoritative) emit(data);
        }, onError: (Object _) {});
        unawaited(refresh());
        timer = Timer.periodic(
          const Duration(seconds: 3),
          (_) => unawaited(refresh()),
        );
      },
      onCancel: () async {
        timer?.cancel();
        _db.removeListener(checkLocal);
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }

  /// Update order status for simulation or POS trigger
  Future<void> updateOrderStatus(String orderId, int stepIndex) async {
    final statuses = [
      'confirmed',
      'preparing',
      'out_for_delivery',
      'delivered',
    ];
    final status = stepIndex >= 0 && stepIndex < statuses.length
        ? statuses[stepIndex]
        : 'confirmed';

    // Update in local POS
    final localOrder = _db.orders
        .where((o) => o.id == orderId || o.orderNumber == orderId)
        .firstOrNull;
    if (localOrder != null) {
      OrderStatus posStatus = OrderStatus.pending;
      if (stepIndex == 1) posStatus = OrderStatus.preparing;
      if (stepIndex == 2) posStatus = OrderStatus.ready;
      if (stepIndex == 3) posStatus = OrderStatus.completed;

      _db.updateOrderStatus(localOrder.id, posStatus);
    }

    // Sync to Cloud
    await _firestore.updateStorefrontOrderStatus(orderId, status, stepIndex);
  }
}
