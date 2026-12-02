import 'dart:math' as math;
import '../../../core/models/coupon_model.dart';
import '../../storefront/models/storefront_model.dart';

enum OfferChannel { pos, online, tableQr }

class OfferCartLine {
  final String productId;
  final String name;
  final String category;
  final double unitPrice;
  final int quantity;

  const OfferCartLine({
    required this.productId,
    required this.name,
    required this.category,
    required this.unitPrice,
    required this.quantity,
  });

  double get lineTotal => unitPrice * quantity;
}

class OfferCartContext {
  final double subtotal;
  final List<OfferCartLine> items;
  final String orderType; // 'dineIn' | 'takeaway' | 'delivery'
  final OfferChannel channel;
  final int? customerCompletedOrders;
  final int? customerCouponRedemptions;

  const OfferCartContext({
    required this.subtotal,
    this.items = const [],
    this.orderType = 'dineIn',
    this.channel = OfferChannel.pos,
    this.customerCompletedOrders,
    this.customerCouponRedemptions,
  });
}

class CouponEvaluationResult {
  final bool valid;
  final double discountAmount;
  final double eligibleSubtotal;
  final double amountNeededToUnlock;
  final String reasonCode;
  final String message;
  final String? freeGiftName;
  final int freeGiftQuantity;
  final CouponTierRule? appliedTier;

  const CouponEvaluationResult({
    required this.valid,
    this.discountAmount = 0.0,
    this.eligibleSubtotal = 0.0,
    this.amountNeededToUnlock = 0.0,
    this.reasonCode = 'ok',
    this.message = '',
    this.freeGiftName,
    this.freeGiftQuantity = 0,
    this.appliedTier,
  });
}

class CouponEvaluationEntry {
  final CouponModel coupon;
  final CouponEvaluationResult evaluation;

  const CouponEvaluationEntry({
    required this.coupon,
    required this.evaluation,
  });
}

class OfferRecommendationResult {
  final CouponEvaluationEntry? bestOffer;
  final List<CouponEvaluationEntry> eligibleOffers;
  final List<CouponEvaluationEntry> unlockableOffers;

  const OfferRecommendationResult({
    this.bestOffer,
    this.eligibleOffers = const [],
    this.unlockableOffers = const [],
  });
}

class OfferLifecycleStats {
  final int total;
  final int active;
  final int scheduled;
  final int expired;
  final int paused;
  final int totalRedemptions;

  const OfferLifecycleStats({
    required this.total,
    required this.active,
    required this.scheduled,
    required this.expired,
    required this.paused,
    this.totalRedemptions = 0,
  });
}

/// Pure, deterministic business logic & algorithm engine for Coupons, Offers & Banners.
class CouponEngine {
  const CouponEngine._();

  static OfferLifecycleStats computeCouponStats(
    List<CouponModel> coupons, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    int active = 0;
    int scheduled = 0;
    int expired = 0;
    int paused = 0;
    int redemptions = 0;

    for (final c in coupons) {
      redemptions += c.totalTimesUsed;
      switch (c.lifecycleAt(ref)) {
        case CouponLifecycleStatus.active:
          active++;
          break;
        case CouponLifecycleStatus.scheduled:
          scheduled++;
          break;
        case CouponLifecycleStatus.expired:
          expired++;
          break;
        case CouponLifecycleStatus.paused:
          paused++;
          break;
      }
    }

    return OfferLifecycleStats(
      total: coupons.length,
      active: active,
      scheduled: scheduled,
      expired: expired,
      paused: paused,
      totalRedemptions: redemptions,
    );
  }

  static OfferLifecycleStats computeBannerStats(
    List<StorefrontBanner> banners, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    int active = 0;
    int scheduled = 0;
    int expired = 0;
    int paused = 0;

    for (final b in banners) {
      switch (b.lifecycleAt(ref)) {
        case BannerLifecycleStatus.active:
          active++;
          break;
        case BannerLifecycleStatus.scheduled:
          scheduled++;
          break;
        case BannerLifecycleStatus.expired:
          expired++;
          break;
        case BannerLifecycleStatus.draft:
          paused++;
          break;
      }
    }

    return OfferLifecycleStats(
      total: banners.length,
      active: active,
      scheduled: scheduled,
      expired: expired,
      paused: paused,
    );
  }

  /// Evaluates a single coupon against a cart & channel context using the full 12-step pipeline.
  static CouponEvaluationResult evaluate(
    CouponModel coupon,
    OfferCartContext ctx, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final status = coupon.lifecycleAt(ref);

    if (status == CouponLifecycleStatus.paused) {
      return const CouponEvaluationResult(
        valid: false,
        reasonCode: 'paused',
        message: 'This offer is currently paused.',
      );
    }
    if (status == CouponLifecycleStatus.scheduled) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'scheduled',
        message: 'Offer "${coupon.code}" starts soon and is not active yet.',
      );
    }
    if (status == CouponLifecycleStatus.expired) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'expired',
        message: 'Offer "${coupon.code}" has expired.',
      );
    }

    // Channel availability check
    if (ctx.channel == OfferChannel.online && !coupon.allowOnlineOrders) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'channel_blocked',
        message: 'Offer "${coupon.code}" is not enabled for Online Orders.',
      );
    }
    if (ctx.channel == OfferChannel.tableQr && !coupon.allowTableQrOrders) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'channel_blocked',
        message: 'Offer "${coupon.code}" is not enabled for Table QR Orders.',
      );
    }
    if (ctx.channel == OfferChannel.pos && !coupon.allowPosOrders) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'channel_blocked',
        message: 'Offer "${coupon.code}" is not enabled for POS Counter.',
      );
    }

    // Order type check
    final normType = ctx.orderType.toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');
    final allowedTypes = coupon.orderTypes
        .map((t) => t.toLowerCase().replaceAll(RegExp(r'[-_\s]'), ''))
        .toList();
    if (allowedTypes.isNotEmpty && normType.isNotEmpty && !allowedTypes.contains(normType)) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'order_type',
        message: 'Offer "${coupon.code}" is not valid for ${ctx.orderType} orders.',
      );
    }

    // Weekday check (0 = Sunday, 1 = Monday ... 6 = Saturday)
    final jsWeekday = ref.weekday % 7;
    if (coupon.validDays.isNotEmpty && !coupon.validDays.contains(jsWeekday)) {
      const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'day_blocked',
        message: 'Offer "${coupon.code}" is not valid on ${names[jsWeekday]}.',
      );
    }

    // Time slot check
    if (coupon.timeSlots.isNotEmpty) {
      final hh = ref.hour.toString().padLeft(2, '0');
      final mm = ref.minute.toString().padLeft(2, '0');
      final nowStr = '$hh:$mm';
      final inWindow = coupon.timeSlots.any((slot) {
        if (slot.startTime.isEmpty || slot.endTime.isEmpty) return true;
        if (slot.startTime.compareTo(slot.endTime) <= 0) {
          return nowStr.compareTo(slot.startTime) >= 0 &&
              nowStr.compareTo(slot.endTime) <= 0;
        }
        // Overnight time window (e.g. 22:00 - 02:00)
        return nowStr.compareTo(slot.startTime) >= 0 ||
            nowStr.compareTo(slot.endTime) <= 0;
      });
      if (!inWindow) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'time_slot',
          message: 'Offer "${coupon.code}" is only valid during happy hours.',
        );
      }
    }

    // Global & per-customer usage limits
    if (coupon.totalUsageLimit > 0 && coupon.totalTimesUsed >= coupon.totalUsageLimit) {
      return CouponEvaluationResult(
        valid: false,
        reasonCode: 'total_limit',
        message: 'Offer "${coupon.code}" redemption limit has been reached.',
      );
    }
    if (ctx.customerCouponRedemptions != null && coupon.usageLimitPerCustomer > 0) {
      if (ctx.customerCouponRedemptions! >= coupon.usageLimitPerCustomer) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'customer_limit',
          message: 'You have reached the maximum usage limit for "${coupon.code}".',
        );
      }
    }

    // Customer eligibility
    if (ctx.customerCompletedOrders != null) {
      final count = ctx.customerCompletedOrders!;
      if (coupon.customerEligibility == 'new' && count > 0) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'customer_eligibility',
          message: 'Offer "${coupon.code}" is valid for new customers only.',
        );
      }
      if (coupon.customerEligibility == 'repeat' && count == 0) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'customer_eligibility',
          message: 'Offer "${coupon.code}" is valid for repeat customers only.',
        );
      }
      if (coupon.customerEligibility == 'min_orders' && count < coupon.customerMinOrders) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'customer_eligibility',
          message: 'Requires ${coupon.customerMinOrders} past orders to unlock "${coupon.code}".',
        );
      }
    }

    // Product / Category scope filtering
    final hasProductFilter = coupon.applicableProducts.isNotEmpty ||
        coupon.rewardScope == 'chosen_products';
    final hasCategoryFilter = coupon.applicableCategories.isNotEmpty;
    final hasExclusion = coupon.excludedProducts.isNotEmpty;

    double eligibleSubtotal = math.max(0.0, ctx.subtotal);
    List<OfferCartLine> eligibleLines = List.of(ctx.items);

    if (ctx.items.isNotEmpty && (hasProductFilter || hasCategoryFilter || hasExclusion)) {
      final filtered = <OfferCartLine>[];
      double filteredSum = 0.0;

      for (final line in ctx.items) {
        final pId = line.productId.trim();
        final pName = line.name.toLowerCase();
        final pCat = line.category.toLowerCase();

        if (hasExclusion) {
          final excluded = coupon.excludedProducts.any(
            (ex) => ex == pId || pName.contains(ex.toLowerCase()),
          );
          if (excluded) continue;
        }

        bool ok = true;
        if (hasCategoryFilter) {
          ok = coupon.applicableCategories.any((c) => pCat.contains(c.toLowerCase()));
        }
        if (coupon.applicableProducts.isNotEmpty) {
          final prodOk = coupon.applicableProducts.any(
            (p) => p == pId || pName.contains(p.toLowerCase()),
          );
          ok = hasCategoryFilter ? (ok && prodOk) : prodOk;
        }

        if (ok) {
          filtered.add(line);
          filteredSum += line.lineTotal;
        }
      }

      if ((hasProductFilter || hasCategoryFilter) && filtered.isEmpty) {
        return const CouponEvaluationResult(
          valid: false,
          reasonCode: 'product_mismatch',
          message: 'Add eligible items to your cart to apply this offer.',
        );
      }
      eligibleLines = filtered;
      eligibleSubtotal = filteredSum;
    }

    if (eligibleSubtotal <= 0 && ctx.items.isEmpty) {
      return const CouponEvaluationResult(
        valid: false,
        reasonCode: 'empty_cart',
        message: 'Add items to your cart to apply this coupon.',
      );
    }

    // Minimum spend check
    if (coupon.minCartAmount > 0 && eligibleSubtotal < coupon.minCartAmount) {
      final shortfall = coupon.minCartAmount - eligibleSubtotal;
      return CouponEvaluationResult(
        valid: false,
        eligibleSubtotal: eligibleSubtotal,
        amountNeededToUnlock: _roundMoney(shortfall),
        reasonCode: 'min_spend',
        message: 'Add items worth ₹${shortfall.ceil()} more to unlock ${coupon.code}.',
      );
    }

    // Reward calculation per Offer Type
    final type = coupon.normalizedType;
    final effectiveMode = type == 'custom'
        ? coupon.customRuleMode
        : (type == 'promotional' ? coupon.promoMode : type);

    if (type == 'custom' &&
        coupon.customRuleMode == 'tiered' &&
        coupon.tieredRules.isNotEmpty) {
      return _evaluateTiered(coupon, eligibleSubtotal);
    }

    if (effectiveMode == 'free_gift') {
      return _evaluateFreeGift(coupon, ctx.items, eligibleSubtotal);
    }

    if (effectiveMode == 'bogo') {
      return _evaluateBogo(coupon, ctx.items, eligibleLines, eligibleSubtotal);
    }

    if (effectiveMode == 'announcement') {
      return CouponEvaluationResult(
        valid: true,
        discountAmount: 0.0,
        eligibleSubtotal: eligibleSubtotal,
        message: coupon.title.isNotEmpty
            ? 'Promotional offer "${coupon.title}" applied!'
            : 'Promotional offer "${coupon.code}" applied!',
      );
    }

    if (effectiveMode == 'flat') {
      final discount = _roundMoney(math.min(coupon.discountValue, eligibleSubtotal));
      return CouponEvaluationResult(
        valid: true,
        discountAmount: discount,
        eligibleSubtotal: eligibleSubtotal,
        message: 'Coupon "${coupon.code}" applied! You save ₹${_fmt(discount)}',
      );
    }

    // Percentage / Cashback
    double calc = (eligibleSubtotal * coupon.discountValue) / 100.0;
    if (coupon.maxDiscountAmount != null && coupon.maxDiscountAmount! > 0) {
      calc = math.min(calc, coupon.maxDiscountAmount!);
    }
    final discount = _roundMoney(math.min(calc, eligibleSubtotal));
    return CouponEvaluationResult(
      valid: true,
      discountAmount: discount,
      eligibleSubtotal: eligibleSubtotal,
      message: 'Coupon "${coupon.code}" applied! You save ₹${_fmt(discount)}',
    );
  }

  static CouponEvaluationResult _evaluateTiered(
    CouponModel coupon,
    double eligibleSubtotal,
  ) {
    final sorted = [...coupon.tieredRules]
      ..sort((a, b) => a.minSpend.compareTo(b.minSpend));

    CouponTierRule? unlocked;
    for (final rule in sorted) {
      if (eligibleSubtotal >= rule.minSpend) {
        unlocked = rule;
      }
    }

    if (unlocked == null) {
      final needed = sorted.first.minSpend - eligibleSubtotal;
      return CouponEvaluationResult(
        valid: false,
        eligibleSubtotal: eligibleSubtotal,
        amountNeededToUnlock: _roundMoney(needed),
        reasonCode: 'min_spend',
        message: 'Add items worth ₹${needed.ceil()} more to unlock tier 1 of ${coupon.code}.',
      );
    }

    double discount;
    if (unlocked.discountType == 'flat') {
      discount = math.min(unlocked.discountValue, eligibleSubtotal);
    } else {
      discount = (eligibleSubtotal * unlocked.discountValue) / 100.0;
      if (unlocked.maxDiscountAmount != null && unlocked.maxDiscountAmount! > 0) {
        discount = math.min(discount, unlocked.maxDiscountAmount!);
      }
      discount = math.min(discount, eligibleSubtotal);
    }
    discount = _roundMoney(discount);

    return CouponEvaluationResult(
      valid: true,
      discountAmount: discount,
      eligibleSubtotal: eligibleSubtotal,
      appliedTier: unlocked,
      message: 'Tiered offer "${coupon.code}" applied! You save ₹${_fmt(discount)}',
    );
  }

  static CouponEvaluationResult _evaluateFreeGift(
    CouponModel coupon,
    List<OfferCartLine> allItems,
    double eligibleSubtotal,
  ) {
    final targetQty = math.max(1, coupon.giftQuantity);
    final giftId = coupon.freeGiftProductId.trim();
    final giftName = coupon.freeGiftProductName.trim().isNotEmpty
        ? coupon.freeGiftProductName.trim()
        : 'Free Gift';

    double discount = 0.0;
    if (giftId.isNotEmpty && allItems.isNotEmpty) {
      final matching = allItems
          .where((l) =>
              l.productId == giftId ||
              (coupon.freeGiftProductName.isNotEmpty &&
                  l.name.toLowerCase() == coupon.freeGiftProductName.toLowerCase()))
          .toList()
        ..sort((a, b) => a.unitPrice.compareTo(b.unitPrice));

      int rem = targetQty;
      for (final line in matching) {
        final take = math.min(rem, line.quantity);
        discount += take * line.unitPrice;
        rem -= take;
        if (rem <= 0) break;
      }
    }

    if (discount <= 0) {
      // Complimentary gift value fallback (merchant packs free item with order)
      final fallbackUnit = coupon.freeGiftProductPrice > 0
          ? coupon.freeGiftProductPrice
          : coupon.discountValue;
      discount = math.min(fallbackUnit * targetQty, eligibleSubtotal);
    }

    discount = _roundMoney(math.min(discount, eligibleSubtotal));
    return CouponEvaluationResult(
      valid: true,
      discountAmount: discount,
      eligibleSubtotal: eligibleSubtotal,
      freeGiftName: giftName,
      freeGiftQuantity: targetQty,
      message: discount > 0
          ? 'Free Gift ($targetQty× $giftName) unlocked! Saved ₹${_fmt(discount)}'
          : 'Free Gift ($targetQty× $giftName) unlocked with this order!',
    );
  }

  static CouponEvaluationResult _evaluateBogo(
    CouponModel coupon,
    List<OfferCartLine> allItems,
    List<OfferCartLine> eligibleLines,
    double eligibleSubtotal,
  ) {
    final buyQty = math.max(1, coupon.buyQuantity);
    final giftQty = math.max(1, coupon.giftQuantity);
    final pctFactor = (coupon.bogoDiscountPercent.clamp(0.0, 100.0)) / 100.0;
    final buyId = coupon.buyProductId.trim();
    final giftId = coupon.freeGiftProductId.trim();

    if (allItems.isEmpty) {
      return const CouponEvaluationResult(
        valid: false,
        reasonCode: 'empty_cart',
        message: 'Add qualifying items to unlock BOGO.',
      );
    }

    double discount = 0.0;

    if (buyId.isNotEmpty && giftId.isNotEmpty) {
      final boughtCount = allItems
          .where((l) => l.productId == buyId)
          .fold<int>(0, (sum, l) => sum + l.quantity);
      final sameItem = buyId == giftId;
      final bundleSize = sameItem ? (buyQty + giftQty) : buyQty;
      final freeUnits = (boughtCount ~/ bundleSize) * giftQty;
      if (freeUnits < 1) {
        final needed = bundleSize - (boughtCount % bundleSize);
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'product_mismatch',
          message: 'Add $needed more qualifying item(s) to unlock BOGO.',
        );
      }

      final giftLines = allItems
          .where((l) => l.productId == giftId)
          .toList()
        ..sort((a, b) => a.unitPrice.compareTo(b.unitPrice));

      if (giftLines.isEmpty) {
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'product_mismatch',
          message: 'Add ${coupon.freeGiftProductName.isNotEmpty ? coupon.freeGiftProductName : "the reward item"} to cart to get it free!',
        );
      }

      int remaining = freeUnits;
      for (final line in giftLines) {
        final take = math.min(remaining, line.quantity);
        discount += take * line.unitPrice * pctFactor;
        remaining -= take;
        if (remaining <= 0) break;
      }
    } else {
      // Cart-wide greedy BOGO: expand eligible items into unit prices ascending -> cheapest items free!
      final unitPrices = <double>[];
      for (final line in eligibleLines) {
        for (int i = 0; i < line.quantity; i++) {
          unitPrices.add(line.unitPrice);
        }
      }
      final bundleSize = buyQty + giftQty;
      if (unitPrices.length < bundleSize) {
        final needed = bundleSize - unitPrices.length;
        return CouponEvaluationResult(
          valid: false,
          reasonCode: 'product_mismatch',
          message: 'Add $needed more item(s) to unlock Buy $buyQty Get $giftQty!',
        );
      }
      unitPrices.sort();
      final freeUnits = (unitPrices.length ~/ bundleSize) * giftQty;
      for (int i = 0; i < freeUnits && i < unitPrices.length; i++) {
        discount += unitPrices[i] * pctFactor;
      }
    }

    discount = _roundMoney(math.min(discount, eligibleSubtotal));
    return CouponEvaluationResult(
      valid: true,
      discountAmount: discount,
      eligibleSubtotal: eligibleSubtotal,
      freeGiftName: coupon.freeGiftProductName.isNotEmpty ? coupon.freeGiftProductName : null,
      freeGiftQuantity: giftQty,
      message: 'BOGO "${coupon.code}" applied! You save ₹${_fmt(discount)}',
    );
  }

  /// Evaluates all coupons and returns best offer + ranked eligible list + near-unlockable upsells.
  static OfferRecommendationResult recommendOffers(
    List<CouponModel> coupons,
    OfferCartContext ctx, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final eligible = <CouponEvaluationEntry>[];
    final unlockable = <CouponEvaluationEntry>[];

    for (final coupon in coupons) {
      final result = evaluate(coupon, ctx, now: ref);
      final entry = CouponEvaluationEntry(coupon: coupon, evaluation: result);
      if (result.valid) {
        eligible.add(entry);
      } else if (result.reasonCode == 'min_spend' && result.amountNeededToUnlock > 0) {
        unlockable.add(entry);
      }
    }

    eligible.sort((a, b) {
      final cmpDiscount = b.evaluation.discountAmount.compareTo(a.evaluation.discountAmount);
      if (cmpDiscount != 0) return cmpDiscount;
      final cmpPriority = b.coupon.priority.compareTo(a.coupon.priority);
      if (cmpPriority != 0) return cmpPriority;
      final aEnd = a.coupon.endDate?.millisecondsSinceEpoch ?? 9999999999999;
      final bEnd = b.coupon.endDate?.millisecondsSinceEpoch ?? 9999999999999;
      return aEnd.compareTo(bEnd);
    });

    unlockable.sort((a, b) =>
        a.evaluation.amountNeededToUnlock.compareTo(b.evaluation.amountNeededToUnlock));

    return OfferRecommendationResult(
      bestOffer: eligible.isNotEmpty ? eligible.first : null,
      eligibleOffers: eligible,
      unlockableOffers: unlockable,
    );
  }

  /// Smart collision-free coupon code generator matching offer type and discount value.
  static String smartGenerateCode({
    required String offerType,
    double discountValue = 0,
    String title = '',
    Set<String> existingCodes = const {},
  }) {
    final upperSet = existingCodes.map((e) => e.trim().toUpperCase()).toSet();
    final valStr = discountValue > 0 ? discountValue.round().toString() : '';

    String base;
    switch (offerType) {
      case 'flat':
        base = valStr.isNotEmpty ? 'FLAT$valStr' : 'FLATOFF';
        break;
      case 'free_gift':
        base = 'FREEGIFT';
        break;
      case 'bogo':
        base = 'BOGO';
        break;
      case 'promotional':
        base = valStr.isNotEmpty ? 'PROMO$valStr' : 'SPECIAL';
        break;
      case 'custom':
        base = valStr.isNotEmpty ? 'DEAL$valStr' : 'VIPDEAL';
        break;
      case 'percentage':
      default:
        base = valStr.isNotEmpty ? 'SAVE$valStr' : 'SAVE20';
        break;
    }

    if (title.trim().isNotEmpty && base.length < 4) {
      final letters = title.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
      if (letters.length >= 3) {
        base = '${letters.substring(0, math.min(5, letters.length))}$valStr';
      }
    }

    if (!upperSet.contains(base)) return base;
    for (int i = 1; i <= 99; i++) {
      final candidate = '$base$i';
      if (!upperSet.contains(candidate)) return candidate;
    }
    return '${base}_${DateTime.now().millisecondsSinceEpoch % 1000}';
  }

  static double _roundMoney(double v) => (v * 100).roundToDouble() / 100.0;

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}
