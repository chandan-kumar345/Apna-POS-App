import 'package:intl/intl.dart';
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

  /// Cleaned item note for KOT & order UI, stripping duplicate variant labels
  /// already included on [item.name] and redundant `"Note:"` prefixes.
  String? get kotDisplayNote => normalizeDisplayNote(
        note,
        itemName: item.name,
        knownVariantNames: item.variants.map((v) => v.name).toList(),
      );

  /// Normalizes [rawNote] by omitting variant/size tokens already shown in
  /// [itemName] or [variantName] and stripping redundant `"Note:"` prefixes.
  static String? normalizeDisplayNote(
    String? rawNote, {
    required String itemName,
    String? variantName,
    List<String> knownVariantNames = const [],
  }) {
    final trimmed = rawNote?.trim() ?? '';
    if (trimmed.isEmpty) return null;

    final lowerName = itemName.trim().toLowerCase();
    final lowerVariant = (variantName ?? '').trim().toLowerCase();
    final lowerKnownVariants = knownVariantNames
        .map((v) => v.trim().toLowerCase())
        .where((v) => v.isNotEmpty)
        .toSet();

    final kept = <String>[];
    for (final rawSeg in trimmed.split(RegExp(r'\s*•\s*'))) {
      var seg = rawSeg.trim();
      seg = seg.replaceFirst(RegExp(r'^note\s*:\s*', caseSensitive: false), '').trim();
      if (seg.isEmpty) continue;

      final isParen = seg.startsWith('(') && seg.endsWith(')') && seg.length > 2;
      final unwrapped = (isParen ? seg.substring(1, seg.length - 1) : seg).trim();
      final lowerUnwrapped = unwrapped.toLowerCase();
      final lowerSeg = seg.toLowerCase();

      final matchesExplicitVariant = lowerVariant.isNotEmpty &&
          (lowerSeg == lowerVariant || lowerUnwrapped == lowerVariant);
      final matchesKnownInName = lowerKnownVariants.contains(lowerUnwrapped) &&
          lowerName.contains('($lowerUnwrapped)');
      final matchesParenInName =
          isParen && lowerName.contains('($lowerUnwrapped)');

      if (matchesExplicitVariant || matchesKnownInName || matchesParenInName) {
        continue;
      }
      kept.add(seg);
    }

    if (kept.isEmpty) return null;
    return kept.join(' • ');
  }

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
        note: (json['note'] ?? json['notes'] ?? json['instructions'])?.toString(),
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

    final String resolvedPid = ([
          json['productId']?.toString(),
          json['_id']?.toString(),
          json['id']?.toString(),
        ].firstWhere(
          (v) => v != null && v.trim().isNotEmpty && v != 'null',
          orElse: () => '',
        ) ??
        '').trim();

    final menuItem = MenuItemModel(
      id: resolvedPid,
      productId: resolvedPid,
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
    final int resolvedQty = _toIntSafe(json['quantity'], fallback: 1);
    return CartItemModel(
      item: menuItem,
      quantity: resolvedQty,
      note: (json['note'] ?? json['notes'] ?? json['instructions'])?.toString(),
      kotQuantity: parsedKotQty.clamp(0, resolvedQty),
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
  final int kotNumber;
  final String? notes;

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
    this.kotNumber = 0,
    this.notes,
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
        'kotNumber': kotNumber,
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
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

    final rawNotes = (json['notes'] ??
            json['note'] ??
            json['specialInstructions'] ??
            json['deliveryInstructions'] ??
            json['kitchenNotes'] ??
            json['remarks'])
        ?.toString()
        .trim();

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
      kotNumber: _toIntSafe(json['kotNumber']),
      notes: (rawNotes != null && rawNotes.isNotEmpty) ? rawNotes : null,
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

  static final List<DateFormat> _fallbackDateFormats = [
    DateFormat('dd-MM-yyyy hh:mm:ss a', 'en_US'),
    DateFormat('dd-MM-yyyy,hh:mm:ss a', 'en_US'),
    DateFormat('dd-MM-yyyy, hh:mm:ss a', 'en_US'),
    DateFormat('dd-MM-yyyy hh:mm a', 'en_US'),
    DateFormat('dd-MM-yyyy, hh:mm a', 'en_US'),
    DateFormat('dd/MM/yyyy hh:mm:ss a', 'en_US'),
    DateFormat('dd/MM/yyyy hh:mm a', 'en_US'),
    DateFormat('dd-MM-yyyy HH:mm:ss', 'en_US'),
    DateFormat('dd-MM-yyyy HH:mm', 'en_US'),
    DateFormat('dd/MM/yyyy HH:mm:ss', 'en_US'),
    DateFormat('dd/MM/yyyy HH:mm', 'en_US'),
    DateFormat('dd MMM yyyy, hh:mm a', 'en_US'),
    DateFormat('d MMM yyyy, hh:mm a', 'en_US'),
    DateFormat('dd MMM yyyy, h:mm a', 'en_US'),
    DateFormat('d MMM yyyy, h:mm a', 'en_US'),
  ];

  /// Safely parses any timestamp (ISO UTC/local, epoch millis/seconds, or formatted date) into local timezone.
  static DateTime? tryParseLocalDateTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.isUtc ? raw.toLocal() : raw;
    final s = raw.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return null;

    // 1. ISO-8601 (MongoDB UTC "...Z" / "+00:00" or local ISO without offset)
    final parsedIso = DateTime.tryParse(s);
    if (parsedIso != null) {
      return parsedIso.isUtc ? parsedIso.toLocal() : parsedIso;
    }

    // 2. Numeric epoch seconds or milliseconds
    final epoch = int.tryParse(s);
    if (epoch != null && epoch > 1000000000) {
      if (epoch > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true).toLocal();
      }
      return DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true).toLocal();
    }

    // 3. Common formatted date/time strings (normalize am/pm casing for DateFormat)
    final normalizedAmPm = s.replaceAllMapped(
      RegExp(r'\b(am|pm)\b', caseSensitive: false),
      (m) => m.group(1)!.toUpperCase(),
    );
    for (final fmt in _fallbackDateFormats) {
      try {
        final parsed = fmt.parseStrict(normalizedAmPm);
        return parsed.isUtc ? parsed.toLocal() : parsed;
      } catch (_) {}
    }

    // 4. Time-only format like "19:42" or "19:42:00"
    if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(s)) {
      final parts = s.split(':');
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final sec = parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60 && sec >= 0 && sec < 60) {
        final now = DateTime.now();
        return DateTime(now.year, now.month, now.day, h, m, sec);
      }
    }

    return null;
  }

  /// Resolves clean Invoice display identifier without duplicating 'INV-' prefix.
  String get displayInvoiceNumber {
    final explicitInv = (invoiceNumber ?? '').trim().replaceFirst(RegExp(r'^#'), '');
    if (explicitInv.isNotEmpty) return explicitInv;
    final cleanOrd = orderNumber.trim().replaceFirst(RegExp(r'^#'), '');
    if (cleanOrd.toUpperCase().startsWith('INV-')) return cleanOrd;
    return cleanOrd.isNotEmpty ? 'INV-$cleanOrd' : 'INV';
  }

  /// Helper to safely resolve the exact DateTime of this order in local timezone
  DateTime get createdDateTime {
    if (_cachedDateTime != null) return _cachedDateTime!;

    final parsedCreated = tryParseLocalDateTime(createdAt);
    if (parsedCreated != null) {
      _cachedDateTime = parsedCreated;
      return _cachedDateTime!;
    }

    // Fallback: try parsing orderNumber ONLY if formatted strictly as YYYYMMDD-HHmmss...
    final cleanNum = orderNumber.replaceAll(RegExp(r'^#'), '').trim();
    final match = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(?:$|-|\D)').firstMatch(cleanNum);
    if (match != null) {
      final y = int.parse(match.group(1)!);
      final m = int.parse(match.group(2)!);
      final d = int.parse(match.group(3)!);
      final hour = int.parse(match.group(4)!);
      final min = int.parse(match.group(5)!);
      final sec = int.parse(match.group(6)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31 && hour >= 0 && hour < 24 && min >= 0 && min < 60 && sec >= 0 && sec < 60) {
        _cachedDateTime = DateTime(y, m, d, hour, min, sec);
        return _cachedDateTime!;
      }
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
    int? kotNumber,
    String? notes,
    bool clearNotes = false,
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
      kotNumber: kotNumber ?? this.kotNumber,
      notes: clearNotes ? null : (notes ?? this.notes),
    );
  }
}
