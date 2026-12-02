import 'menu_item_model.dart';
import 'incoming_order_payload.dart';

enum OrderType { dineIn, takeaway, delivery }
enum OrderStatus { pending, preparing, ready, completed, cancelled }

class CartItemModel {
  final MenuItemModel item;
  int quantity;
  String? note;
  String? get notes => note;
  int? _kotQuantity;

  int get kotQuantity => _kotQuantity ?? 0;
  set kotQuantity(int? value) {
    _kotQuantity = value ?? 0;
  }

  CartItemModel({
    required this.item,
    this.quantity = 1,
    this.note,
    int? kotQuantity,
  }) : _kotQuantity = kotQuantity ?? 0;

  /// Quantity that has not yet been sent/printed to the kitchen
  int get pendingKotQuantity => (quantity - kotQuantity).clamp(0, quantity);

  /// Whether there are new or increased units of this item waiting to be sent to kitchen
  bool get hasPendingKot => pendingKotQuantity > 0;

  /// Total price calculated using the effective sale price of the item/variant
  double get totalPrice => item.effectivePrice * quantity;

  /// Original total price before discount
  double get originalTotalPrice => item.price * quantity;

  /// Total discount saved for this line item
  double get discountTotal => (item.price - item.effectivePrice).clamp(0.0, double.infinity) * quantity;

  /// Effective GST rate for this item (e.g. 0.0 for No GST, 5.0, 12.0, etc.)
  double get effectiveGstRate => item.gstPercent ?? 5.0;

  /// Whether this item is explicitly tax-exempt / has 0% GST
  bool get isTaxExempt => (item.gstPercent != null && item.gstPercent! <= 0.0);

  CartItemModel clone() => CartItemModel(
        item: item,
        quantity: quantity,
        note: note,
        kotQuantity: kotQuantity,
      );

  CartItemModel copyWith({
    MenuItemModel? item,
    int? quantity,
    String? note,
    int? kotQuantity,
  }) {
    return CartItemModel(
      item: item ?? this.item,
      quantity: quantity ?? this.quantity,
      note: note ?? this.note,
      kotQuantity: kotQuantity ?? this.kotQuantity,
    );
  }

  Map<String, dynamic> toJson() => {
        'item': item.toJson(),
        'quantity': quantity,
        'note': note,
        'kotQuantity': kotQuantity,
      };

  factory CartItemModel.fromJson(Map<dynamic, dynamic> json) {
    final int parsedKotQty = _toIntSafe(json['kotQuantity']);
    if (json['item'] != null && json['item'] is Map) {
      return CartItemModel(
        item: MenuItemModel.fromJson(Map<String, dynamic>.from(json['item'] as Map)),
        quantity: _toIntSafe(json['quantity'], fallback: 1),
        note: json['note']?.toString(),
        kotQuantity: parsedKotQty,
      );
    }
    // Flat item structure returned from backend Order / Sale
    final double rawPrice = _toDoubleSafe(json['price']);
    final double rawSale = _toDoubleSafe(json['salePrice'] ?? json['effectivePrice']);
    final double rawDisc = _toDoubleSafe(json['discountPercent'] ?? json['discount']);
    final bool hasDisc = json['hasDiscount'] == true || rawDisc > 0 || (rawSale > 0 && rawSale < rawPrice);
    final double? rawGst = json['gstPercent'] != null
        ? _toDoubleSafe(json['gstPercent'])
        : (json['taxPercentage'] != null
            ? _toDoubleSafe(json['taxPercentage'])
            : (json['gst'] != null ? _toDoubleSafe(json['gst']) : null));

    final String foodTypeStr = (json['foodType'] ?? json['itemType'] ?? '').toString().toLowerCase();
    final String resolvedFoodType = foodTypeStr.contains('non')
        ? 'Non-Veg'
        : (foodTypeStr.contains('egg') ? 'Egg' : 'Veg');

    final menuItem = MenuItemModel(
      id: json['productId']?.toString() ?? json['_id']?.toString() ?? json['id']?.toString() ?? '',
      productId: json['productId']?.toString() ?? json['_id']?.toString() ?? json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? json['productName']?.toString() ?? 'Item',
      category: json['category']?.toString() ?? 'General',
      price: rawPrice,
      salePrice: rawSale > 0 ? rawSale : null,
      hasDiscount: hasDisc,
      discountPercent: rawDisc,
      gstPercent: rawGst,
      description: json['description']?.toString() ?? '',
      imageUrl: json['imageUrl']?.toString() ?? json['image']?.toString() ?? '',
      itemType: resolvedFoodType,
    );
    return CartItemModel(
      item: menuItem,
      quantity: _toIntSafe(json['quantity'], fallback: 1),
      note: json['note']?.toString(),
      kotQuantity: parsedKotQty,
    );
  }
}

double _toDoubleSafe(dynamic val, {double fallback = 0.0}) {
  if (val == null) return fallback;
  if (val is num) return val.toDouble();
  if (val is String) {
    final clean = val.replaceAll(RegExp(r'[^0-9.-]'), '');
    return double.tryParse(clean) ?? fallback;
  }
  return fallback;
}

int _toIntSafe(dynamic val, {int fallback = 0}) {
  if (val == null) return fallback;
  if (val is num) return val.toInt();
  if (val is String) {
    final clean = val.replaceAll(RegExp(r'[^0-9-]'), '');
    return int.tryParse(clean) ?? fallback;
  }
  return fallback;
}

class OrderModel {
  final String id;
  final String orderNumber;
  final String? tableNumber;
  final OrderType orderType;
  final OrderStatus status;
  final List<CartItemModel> items;
  final double subtotal;
  final double taxAmount;
  final double discountAmount;
  final double tipAmount;
  final double deliveryCharge;
  final double roundOff;
  final double totalAmount;
  final String paymentMethod; // Cash, Card, UPI
  final String paymentStatus; // pending, paid
  final bool isPaid;
  final bool isSynced;
  final String? deliveryAddress;
  final String createdAt;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String? invoiceNumber;
  final int printCount;
  final String? qrIntentUrl;
  final String? qrImageUrl;
  final String? staffId;
  final String? staffName;
  final String? staffRole;
  final String? couponCode;
  final double couponDiscount;
  final double loyaltyDiscountAmount;
  final int loyaltyPointsRedeemed;
  final String? loyaltyStageId;
  final String? orderSource; // 'pos', 'whatsapp', 'online', 'qr'
  final String? whatsappAcceptanceStatus; // 'pending_review', 'accepted', 'rejected'

  OrderModel({
    required this.id,
    required this.orderNumber,
    this.tableNumber,
    this.orderType = OrderType.dineIn,
    this.status = OrderStatus.pending,
    required this.items,
    required this.subtotal,
    required this.taxAmount,
    this.discountAmount = 0.0,
    this.tipAmount = 0.0,
    this.deliveryCharge = 0.0,
    this.roundOff = 0.0,
    required this.totalAmount,
    this.paymentMethod = 'UPI',
    this.paymentStatus = 'pending',
    this.isPaid = false,
    this.isSynced = false,
    this.deliveryAddress,
    required this.createdAt,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.invoiceNumber,
    this.printCount = 0,
    this.qrIntentUrl,
    this.qrImageUrl,
    this.staffId,
    this.staffName,
    this.staffRole,
    this.couponCode,
    this.couponDiscount = 0.0,
    this.loyaltyDiscountAmount = 0.0,
    this.loyaltyPointsRedeemed = 0,
    this.loyaltyStageId,
    this.orderSource,
    this.whatsappAcceptanceStatus,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'orderNumber': orderNumber,
        'tableNumber': tableNumber,
        'orderType': orderType.name,
        'status': status.name,
        'items': items.map((i) => i.toJson()).toList(),
        'subtotal': subtotal,
        'taxAmount': taxAmount,
        'discountAmount': discountAmount,
        'tipAmount': tipAmount,
        'deliveryCharge': deliveryCharge,
        'roundOff': roundOff,
        'totalAmount': totalAmount,
        'paymentMethod': paymentMethod,
        'paymentStatus': paymentStatus,
        'isPaid': isPaid,
        'isSynced': isSynced,
        'deliveryAddress': deliveryAddress,
        'createdAt': createdAt,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'invoiceNumber': invoiceNumber,
        'printCount': printCount,
        'qrIntentUrl': qrIntentUrl,
        'qrImageUrl': qrImageUrl,
        'staffId': staffId,
        'staffName': staffName,
        'staffRole': staffRole,
        'couponCode': couponCode,
        'couponDiscount': couponDiscount,
        'loyaltyDiscountAmount': loyaltyDiscountAmount,
        'loyaltyPointsRedeemed': loyaltyPointsRedeemed,
        'loyaltyStageId': loyaltyStageId,
        'orderSource': orderSource,
        'whatsappAcceptanceStatus': whatsappAcceptanceStatus,
      };

  factory OrderModel.fromJson(Map<dynamic, dynamic> json) {
    final rawPm = (json['paymentMethod'] ?? json['paymentMode'] ?? 'Cash').toString();
    final rawPs = (json['paymentStatus'] ?? '').toString().toLowerCase().trim();
    final String rawId = json['id']?.toString() ?? json['_id']?.toString() ?? '';
    final bool rawIsSynced = json['isSynced'] == true || (rawId.isNotEmpty && rawId.length == 24 && !rawId.startsWith('ORD-') && !rawId.startsWith('LOCAL_'));

    // Order Type normalization
    final String rawTypeStr = (json['orderType'] ?? json['type'] ?? json['order_type'] ?? '').toString().toLowerCase().trim();
    final String rawAddress = (json['deliveryAddress'] ?? json['address'] ?? '').toString();
    final bool hasTableAddress = IncomingOrderPayload.tableFromText(rawAddress) != null;
    final resolvedTableNumber = IncomingOrderPayload.tableNumber(
      Map<String, dynamic>.from(json), preserveFormat: true,
    );
    final OrderType parsedType;
    if (rawTypeStr.contains('takeaway') || rawTypeStr.contains('take_away') || rawTypeStr.contains('pickup') || rawTypeStr.contains('parcel')) {
      parsedType = OrderType.takeaway;
    } else if (rawTypeStr.contains('delivery') || rawTypeStr.contains('deliv')) {
      parsedType = OrderType.delivery;
    } else if (rawTypeStr.contains('dine') || (resolvedTableNumber != null && resolvedTableNumber.isNotEmpty) || hasTableAddress) {
      parsedType = OrderType.dineIn;
    } else {
      parsedType = OrderType.takeaway;
    }

    final bool isTableDineIn = (resolvedTableNumber != null && resolvedTableNumber.isNotEmpty) || parsedType == OrderType.dineIn || hasTableAddress;

    // Status normalization (case-insensitive & synonym-aware)
    final String rawStatusStr = (json['status'] ?? json['orderStatus'] ?? '').toString().toLowerCase().trim();
    final bool isTableSettled = rawStatusStr == 'completed' || rawStatusStr == 'settled' || rawStatusStr == 'closed';

    final OrderStatus parsedStatus;
    if (isTableDineIn) {
      // Table QR orders are physical dining table orders. They can only be completed when explicitly settled / closed by merchant!
      // 'paid' from storefront does NOT mean the table order is completed or paid!
      if (isTableSettled) {
        parsedStatus = OrderStatus.completed;
      } else if (rawStatusStr == 'cancelled' || rawStatusStr == 'canceled' || rawStatusStr == 'void' || rawStatusStr == 'voided' || rawStatusStr == 'rejected') {
        parsedStatus = OrderStatus.cancelled;
      } else if (rawStatusStr == 'preparing' || rawStatusStr == 'cooking' || rawStatusStr == 'in_kitchen' || rawStatusStr == 'running_kot' || rawStatusStr == 'kot') {
        parsedStatus = OrderStatus.preparing;
      } else if (rawStatusStr == 'ready' || rawStatusStr == 'prepared') {
        parsedStatus = OrderStatus.ready;
      } else {
        parsedStatus = OrderStatus.pending;
      }
    } else {
      if (rawStatusStr == 'completed' ||
          rawStatusStr == 'settled' ||
          rawStatusStr == 'paid' ||
          rawStatusStr == 'closed' ||
          rawStatusStr == 'delivered' ||
          rawStatusStr == 'done' ||
          rawStatusStr == 'success' ||
          rawStatusStr == 'served') {
        parsedStatus = OrderStatus.completed;
      } else if (rawStatusStr == 'cancelled' || rawStatusStr == 'canceled' || rawStatusStr == 'void' || rawStatusStr == 'voided' || rawStatusStr == 'rejected') {
        parsedStatus = OrderStatus.cancelled;
      } else if (rawStatusStr == 'preparing' || rawStatusStr == 'cooking' || rawStatusStr == 'in_kitchen' || rawStatusStr == 'running_kot' || rawStatusStr == 'kot') {
        parsedStatus = OrderStatus.preparing;
      } else if (rawStatusStr == 'ready' || rawStatusStr == 'prepared') {
        parsedStatus = OrderStatus.ready;
      } else {
        parsedStatus = OrderStatus.pending;
      }
    }

    final bool rawIsPaid;
    if (isTableDineIn) {
      // Table QR orders are strictly UNPAID until settled by the merchant
      rawIsPaid = isTableSettled;
    } else {
      rawIsPaid = json['isPaid'] == true ||
          rawPs == 'paid' ||
          rawPs == 'success' ||
          rawPs == 'settled' ||
          parsedStatus == OrderStatus.completed;
    }

    // Order Number resolution
    final String resolvedOrderNumber = json['orderNumber']?.toString() ??
        json['orderNo']?.toString() ??
        json['order_number']?.toString() ??
        json['billNo']?.toString() ??
        json['billNumber']?.toString() ??
        json['invoiceNumber']?.toString() ??
        json['invoiceNo']?.toString() ??
        (rawId.isNotEmpty ? rawId : '');

    // Robust extraction of customer details from flat or nested/populated MongoDB structures
    String? resolvedCustomerName = json['customerName']?.toString() ??
        json['customer_name']?.toString() ??
        json['clientName']?.toString();
    String? resolvedCustomerPhone = json['customerPhone']?.toString() ??
        json['customer_phone']?.toString() ??
        json['phone']?.toString() ??
        json['mobile']?.toString() ??
        json['customerMobile']?.toString() ??
        json['mobileNumber']?.toString() ??
        json['contactPhone']?.toString() ??
        json['contactNumber']?.toString();
    String? resolvedDeliveryAddress = json['deliveryAddress']?.toString() ?? json['address']?.toString();
    String? resolvedCustomerId = json['customerId']?.toString() ?? json['customer_id']?.toString();

    if (json['customer'] is Map) {
      final custMap = json['customer'] as Map;
      resolvedCustomerId ??= custMap['_id']?.toString() ?? custMap['id']?.toString();
      resolvedCustomerName ??= custMap['name']?.toString() ?? custMap['customerName']?.toString();
      resolvedCustomerPhone ??= custMap['phone']?.toString() ?? custMap['mobile']?.toString() ?? custMap['customerPhone']?.toString();
      resolvedDeliveryAddress ??= custMap['address']?.toString();
    } else if (json['customer'] is String && json['customer'].toString().isNotEmpty) {
      final cStr = json['customer'].toString();
      if (cStr.length == 24) {
        resolvedCustomerId ??= cStr;
      } else if (RegExp(r'^[0-9+ -]+$').hasMatch(cStr) && cStr.replaceAll(RegExp(r'[^0-9]'), '').length >= 7) {
        resolvedCustomerPhone ??= cStr;
      } else {
        resolvedCustomerName ??= cStr;
      }
    }

    final itemsList = (json['items'] as List<dynamic>?)
            ?.map((i) {
              if (i is Map) {
                try {
                  return CartItemModel.fromJson(i);
                } catch (_) {
                  return null;
                }
              }
              return null;
            })
            .whereType<CartItemModel>()
            .toList() ??
        [];

    final double subtotalVal = _toDoubleSafe(json['subtotal']);
    final double taxVal = _toDoubleSafe(json['taxAmount'] ?? json['tax']);
    final double discVal = _toDoubleSafe(json['discountAmount'] ?? json['discount']);
    final double tipVal = _toDoubleSafe(json['tipAmount'] ?? json['tip']);
    final double delVal = _toDoubleSafe(json['deliveryCharge'] ?? json['delivery_charge']);
    final double roundVal = _toDoubleSafe(json['roundOff'] ?? json['round_off']);
    final double totalVal = _toDoubleSafe(json['totalAmount'] ?? json['amount'] ?? json['total']);

    final double computedItemsSub = itemsList.fold<double>(0.0, (sum, i) => sum + i.totalPrice);
    final double finalSubtotal = subtotalVal > 0 ? subtotalVal : (computedItemsSub > 0 ? computedItemsSub : (totalVal > 0 ? totalVal : 0.0));
    final double calculatedTotal = (finalSubtotal - discVal + taxVal + tipVal + delVal + roundVal).clamp(0.0, double.infinity);
    final double finalTotal = (itemsList.isNotEmpty && finalSubtotal > 0 && (totalVal - calculatedTotal).abs() > 0.05)
        ? calculatedTotal
        : (totalVal > 0 ? totalVal : calculatedTotal);

    final String resolvedCreatedAt = json['createdAt']?.toString() ??
        json['created_at']?.toString() ??
        json['date']?.toString() ??
        json['orderDate']?.toString() ??
        json['timestamp']?.toString() ??
        json['updatedAt']?.toString() ??
        '';

    final String? rawSrcCandidate = json['orderSource']?.toString() ??
        json['source']?.toString() ??
        json['order_source']?.toString() ??
        (json['whatsappDetails'] != null ? 'whatsapp' : null) ??
        (rawTypeStr.contains('whatsapp') ? 'whatsapp' : null) ??
        (rawTypeStr.contains('profile') ? 'profile' : null) ??
        (rawTypeStr.contains('storefront') ? 'storefront' : null);
    final String? resolvedOrderSource = rawSrcCandidate?.toLowerCase().trim();
    String? resolvedWhatsappStatus = json['whatsappAcceptanceStatus']?.toString();
    if (resolvedWhatsappStatus == null && json['whatsappDetails'] is Map) {
      resolvedWhatsappStatus = (json['whatsappDetails'] as Map)['acceptanceStatus']?.toString();
    }

    return OrderModel(
      id: rawId,
      orderNumber: resolvedOrderNumber,
      tableNumber: resolvedTableNumber,
      orderType: parsedType,
      status: parsedStatus,
      items: itemsList,
      subtotal: finalSubtotal,
      taxAmount: taxVal,
      discountAmount: discVal,
      tipAmount: tipVal,
      deliveryCharge: delVal,
      roundOff: roundVal,
      totalAmount: finalTotal,
      paymentMethod: (isTableDineIn && !rawIsPaid) ? 'Pay at Counter / Table' : rawPm,
      paymentStatus: (isTableDineIn && !rawIsPaid) ? 'pending' : (rawPs.isNotEmpty ? rawPs : (rawIsPaid ? 'paid' : 'pending')),
      isPaid: rawIsPaid,
      isSynced: rawIsSynced,
      deliveryAddress: resolvedDeliveryAddress,
      createdAt: resolvedCreatedAt,
      customerId: resolvedCustomerId,
      customerName: resolvedCustomerName,
      customerPhone: resolvedCustomerPhone,
      invoiceNumber: json['invoiceNumber']?.toString() ?? json['invoiceNo']?.toString(),
      printCount: _toIntSafe(json['printCount']),
      qrIntentUrl: json['qrIntentUrl']?.toString(),
      qrImageUrl: json['qrImageUrl']?.toString(),
      staffId: json['staffId']?.toString() ?? json['waiterId']?.toString() ?? json['userId']?.toString() ?? json['cashierId']?.toString(),
      staffName: json['staffName']?.toString() ?? json['waiterName']?.toString() ?? json['userName']?.toString() ?? json['servedBy']?.toString() ?? json['cashierName']?.toString() ?? json['staff']?.toString(),
      staffRole: json['staffRole']?.toString() ?? json['role']?.toString(),
      couponCode: json['couponCode']?.toString(),
      couponDiscount: _toDoubleSafe(json['couponDiscount']),
      loyaltyDiscountAmount: _toDoubleSafe(json['loyaltyDiscountAmount']),
      loyaltyPointsRedeemed: _toIntSafe(json['loyaltyPointsRedeemed']),
      loyaltyStageId: json['loyaltyStageId']?.toString(),
      orderSource: resolvedOrderSource,
      whatsappAcceptanceStatus: resolvedWhatsappStatus,
    );
  }

  /// Effective items subtotal calculated dynamically from line items
  double get computedItemsSubtotal => items.fold<double>(0.0, (sum, i) => sum + i.totalPrice);

  /// Effective subtotal (uses subtotal if > 0, otherwise falls back to line items sum)
  double get effectiveSubtotal => subtotal > 0 ? subtotal : computedItemsSubtotal;

  /// Effective grand total reconciling subtotal, discounts, taxes, tips, delivery charge, and roundOff
  double get effectiveTotalAmount {
    final double calc = (effectiveSubtotal - discountAmount + taxAmount + tipAmount + deliveryCharge + roundOff).clamp(0.0, double.infinity);
    if (items.isNotEmpty && effectiveSubtotal > 0) {
      if ((totalAmount - calc).abs() > 0.05) {
        return calc;
      }
    }
    return totalAmount > 0 ? totalAmount : calc;
  }

  DateTime? _cachedDateTime;

  /// Helper to safely resolve the exact DateTime of this order in local timezone
  DateTime get createdDateTime {
    if (_cachedDateTime != null) return _cachedDateTime!;

    if (createdAt.isNotEmpty) {
      final parsed = DateTime.tryParse(createdAt);
      if (parsed != null) {
        _cachedDateTime = parsed.isUtc ? parsed.toLocal() : parsed;
        return _cachedDateTime!;
      }
    }
    // Fallback 1: try parsing orderNumber if formatted with date/time prefix (e.g. YYYYMMDD-HHmmss...)
    final cleanNum = orderNumber.replaceAll(RegExp(r'^#'), '').trim();
    if (cleanNum.length >= 8) {
      final dStr = cleanNum.substring(0, 8);
      final y = int.tryParse(dStr.substring(0, 4));
      final m = int.tryParse(dStr.substring(4, 6));
      final d = int.tryParse(dStr.substring(6, 8));
      if (y != null && m != null && d != null) {
        int hour = 0;
        int min = 0;
        int sec = 0;
        if (cleanNum.length >= 15 && cleanNum[8] == '-') {
          final tStr = cleanNum.substring(9, 15);
          final parsedH = int.tryParse(tStr.substring(0, 2));
          final parsedM = int.tryParse(tStr.substring(2, 4));
          final parsedS = int.tryParse(tStr.substring(4, 6));
          if (parsedH != null) hour = parsedH;
          if (parsedM != null) min = parsedM;
          if (parsedS != null) sec = parsedS;
        }
        _cachedDateTime = DateTime(y, m, d, hour, min, sec);
        return _cachedDateTime!;
      }
    }
    // Fallback 2: If createdAt is a time format like "19:42" or "19:42:00"
    if (createdAt.isNotEmpty && RegExp(r'^\d{1,2}:\d{2}').hasMatch(createdAt.trim())) {
      final parts = createdAt.trim().split(':');
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts.length > 1 ? parts[1].substring(0, 2) : '0') ?? 0;
      final now = DateTime.now();
      _cachedDateTime = DateTime(now.year, now.month, now.day, h, m);
      return _cachedDateTime!;
    }
    _cachedDateTime = DateTime.now();
    return _cachedDateTime!;
  }

  /// Whether this order explicitly originated from an external remote channel (WhatsApp, Profile, Storefront, QR, Online, Table QR)
  bool get isExplicitExternal {
    final src = orderSource?.toLowerCase() ?? '';
    return src == 'whatsapp' ||
        src == 'profile' ||
        src == 'storefront' ||
        src == 'online' ||
        src == 'qr' ||
        src.contains('table') ||
        src.contains('qr') ||
        (tableNumber != null && tableNumber!.trim().isNotEmpty && src != 'pos' && src != 'counter' && src != 'local') ||
        whatsappAcceptanceStatus != null;
  }

  /// Whether this order originated from local in-store POS (DineIn, Takeaway, Delivery, Counter)
  bool get isPosOrder =>
      !isExplicitExternal &&
      (orderSource?.toLowerCase() == 'pos' ||
          orderSource?.toLowerCase() == 'counter' ||
          orderSource?.toLowerCase() == 'local' ||
          paymentMethod.toLowerCase().contains('kot') ||
          (orderNumber.contains('-T') && !isExplicitExternal) ||
          orderNumber.contains('-TK'));

  /// Whether this order originated from WhatsApp
  bool get isWhatsAppOrder =>
      (orderSource?.toLowerCase() == 'whatsapp') || (whatsappAcceptanceStatus != null);

  /// Whether this order originated from Storefront / Profile
  bool get isProfileOrder =>
      (orderSource?.toLowerCase() == 'profile') || (orderSource?.toLowerCase() == 'storefront');

  /// Whether this order is an external online/remote customer order requiring merchant attention
  bool get isExternalOnlineOrder =>
      isExplicitExternal ||
      isWhatsAppOrder ||
      isProfileOrder ||
      (tableNumber != null && tableNumber!.trim().isNotEmpty) ||
      orderSource?.toLowerCase() == 'online' ||
      orderSource?.toLowerCase() == 'qr' ||
      orderSource?.toLowerCase() == 'storefront' ||
      orderSource?.toLowerCase() == 'profile' ||
      (orderSource?.toLowerCase().contains('table') ?? false);

  /// Whether this order is a WhatsApp or external online order awaiting merchant acceptance/rejection
  bool get isWhatsAppPendingReview =>
      (isWhatsAppOrder || isProfileOrder || isExternalOnlineOrder) &&
      (whatsappAcceptanceStatus == 'pending_review' ||
          (status == OrderStatus.pending && whatsappAcceptanceStatus != 'accepted' && whatsappAcceptanceStatus != 'rejected'));

  OrderModel copyWith({
    String? id,
    String? orderNumber,
    String? tableNumber,
    OrderType? orderType,
    OrderStatus? status,
    String? paymentMethod,
    String? paymentStatus,
    bool? isPaid,
    bool? isSynced,
    String? deliveryAddress,
    String? customerId,
    String? customerName,
    String? customerPhone,
    double? roundOff,
    double? totalAmount,
    double? subtotal,
    double? taxAmount,
    double? discountAmount,
    double? tipAmount,
    double? deliveryCharge,
    List<CartItemModel>? items,
    String? invoiceNumber,
    int? printCount,
    String? qrIntentUrl,
    String? qrImageUrl,
    String? staffId,
    String? staffName,
    String? staffRole,
    String? couponCode,
    double? couponDiscount,
    double? loyaltyDiscountAmount,
    int? loyaltyPointsRedeemed,
    String? loyaltyStageId,
    String? orderSource,
    String? whatsappAcceptanceStatus,
  }) {
    return OrderModel(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      tableNumber: tableNumber ?? this.tableNumber,
      orderType: orderType ?? this.orderType,
      status: status ?? this.status,
      items: items ?? this.items,
      subtotal: subtotal ?? this.subtotal,
      taxAmount: taxAmount ?? this.taxAmount,
      discountAmount: discountAmount ?? this.discountAmount,
      tipAmount: tipAmount ?? this.tipAmount,
      deliveryCharge: deliveryCharge ?? this.deliveryCharge,
      roundOff: roundOff ?? this.roundOff,
      totalAmount: totalAmount ?? this.totalAmount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      isPaid: isPaid ?? this.isPaid,
      isSynced: isSynced ?? this.isSynced,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      createdAt: createdAt,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      printCount: printCount ?? this.printCount,
      qrIntentUrl: qrIntentUrl ?? this.qrIntentUrl,
      qrImageUrl: qrImageUrl ?? this.qrImageUrl,
      staffId: staffId ?? this.staffId,
      staffName: staffName ?? this.staffName,
      staffRole: staffRole ?? this.staffRole,
      couponCode: couponCode ?? this.couponCode,
      couponDiscount: couponDiscount ?? this.couponDiscount,
      loyaltyDiscountAmount: loyaltyDiscountAmount ?? this.loyaltyDiscountAmount,
      loyaltyPointsRedeemed: loyaltyPointsRedeemed ?? this.loyaltyPointsRedeemed,
      loyaltyStageId: loyaltyStageId ?? this.loyaltyStageId,
      orderSource: orderSource ?? this.orderSource,
      whatsappAcceptanceStatus: whatsappAcceptanceStatus ?? this.whatsappAcceptanceStatus,
    );
  }
}
