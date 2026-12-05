import 'dart:math' as math;
import '../models/restaurant_model.dart';

class DeliveryAvailabilityStatus {
  final bool isAvailable;
  final String? reason;
  final String availabilityMode;

  const DeliveryAvailabilityStatus({
    required this.isAvailable,
    this.reason,
    this.availabilityMode = 'all_days',
  });
}

class DeliveryQuoteResult {
  final bool deliverable;
  final bool available;
  final bool withinCoverage;
  final String? reason;
  final String chargeMode;
  final double deliveryFee;
  final double baseCharge;
  final double baseDistanceKm;
  final double chargePerKm;
  final double extraDistanceKm;
  final double extraDistanceFee;
  final bool freeDeliveryApplied;
  final bool freeDeliveryEnabled;
  final double freeDeliveryMinOrder;
  final double amountForFreeDelivery;
  final double maxDistanceKm;
  final double? distanceKm;
  final int preparationTimeMinutes;
  final String estimatedDeliveryTime;
  final DeliveryAvailabilityStatus availability;

  const DeliveryQuoteResult({
    required this.deliverable,
    required this.available,
    required this.withinCoverage,
    this.reason,
    required this.chargeMode,
    required this.deliveryFee,
    required this.baseCharge,
    required this.baseDistanceKm,
    required this.chargePerKm,
    this.extraDistanceKm = 0.0,
    this.extraDistanceFee = 0.0,
    required this.freeDeliveryApplied,
    required this.freeDeliveryEnabled,
    required this.freeDeliveryMinOrder,
    required this.amountForFreeDelivery,
    required this.maxDistanceKm,
    this.distanceKm,
    required this.preparationTimeMinutes,
    required this.estimatedDeliveryTime,
    required this.availability,
  });

  factory DeliveryQuoteResult.fromJson(Map<String, dynamic> json) {
    final availMap = json['availability'] is Map
        ? Map<String, dynamic>.from(json['availability'] as Map)
        : const <String, dynamic>{};
    final availability = DeliveryAvailabilityStatus(
      isAvailable: availMap['isAvailable'] is bool
          ? availMap['isAvailable'] as bool
          : (json['available'] is bool ? json['available'] as bool : true),
      reason: availMap['reason']?.toString(),
      availabilityMode: availMap['availabilityMode']?.toString() ?? 'all_days',
    );
    return DeliveryQuoteResult(
      deliverable: json['deliverable'] is bool ? json['deliverable'] as bool : true,
      available: json['available'] is bool
          ? json['available'] as bool
          : availability.isAvailable,
      withinCoverage:
          json['withinCoverage'] is bool ? json['withinCoverage'] as bool : true,
      reason: json['reason']?.toString(),
      chargeMode: json['chargeMode']?.toString() ?? 'standard',
      deliveryFee: (json['deliveryFee'] as num?)?.toDouble() ?? 0.0,
      baseCharge: (json['baseCharge'] as num?)?.toDouble() ?? 0.0,
      baseDistanceKm: (json['baseDistanceKm'] as num?)?.toDouble() ?? 5.0,
      chargePerKm: (json['chargePerKm'] as num?)?.toDouble() ?? 0.0,
      extraDistanceKm: (json['extraDistanceKm'] as num?)?.toDouble() ?? 0.0,
      extraDistanceFee: (json['extraDistanceFee'] as num?)?.toDouble() ?? 0.0,
      freeDeliveryApplied: json['freeDeliveryApplied'] is bool
          ? json['freeDeliveryApplied'] as bool
          : false,
      freeDeliveryEnabled: json['freeDeliveryEnabled'] is bool
          ? json['freeDeliveryEnabled'] as bool
          : false,
      freeDeliveryMinOrder:
          (json['freeDeliveryMinOrder'] as num?)?.toDouble() ?? 0.0,
      amountForFreeDelivery:
          (json['amountForFreeDelivery'] as num?)?.toDouble() ?? 0.0,
      maxDistanceKm: (json['maxDistanceKm'] as num?)?.toDouble() ?? 10.0,
      distanceKm: (json['distanceKm'] as num?)?.toDouble(),
      preparationTimeMinutes:
          (json['preparationTimeMinutes'] as num?)?.toInt() ?? 20,
      estimatedDeliveryTime:
          json['estimatedDeliveryTime']?.toString() ?? '30 – 45 mins',
      availability: availability,
    );
  }
}

class DeliveryCalculator {
  DeliveryCalculator._();

  static const List<String> allDays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<int> preparationTimeOptions = [
    10,
    15,
    20,
    25,
    30,
    40,
    45,
    60,
  ];

  static const List<String> estimatedDeliveryTimeOptions = [
    '15 – 20 minutes',
    '20 – 30 minutes',
    '25 – 35 minutes',
    '30 – 45 minutes',
    '45 – 60 minutes',
    '60 – 75 minutes',
  ];

  static double _round2(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).roundToDouble() / 100.0;
  }

  /// Parses 12h ("09:00 AM") or 24h ("21:30") time strings to minutes since midnight (0..1439).
  static int? parseTimeToMinutes(String? timeStr) {
    if (timeStr == null || timeStr.trim().isEmpty) return null;
    final trimmed = timeStr.trim();

    final amPmMatch =
        RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false)
            .firstMatch(trimmed);
    if (amPmMatch != null) {
      var hours = int.tryParse(amPmMatch.group(1) ?? '') ?? -1;
      final minutes = int.tryParse(amPmMatch.group(2) ?? '') ?? -1;
      final meridiem = (amPmMatch.group(3) ?? '').toUpperCase();
      if (hours < 1 || hours > 12 || minutes < 0 || minutes > 59) return null;
      if (hours == 12) hours = 0;
      if (meridiem == 'PM') hours += 12;
      return hours * 60 + minutes;
    }

    final h24Match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
    if (h24Match != null) {
      final hours = int.tryParse(h24Match.group(1) ?? '') ?? -1;
      final minutes = int.tryParse(h24Match.group(2) ?? '') ?? -1;
      if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
      return hours * 60 + minutes;
    }
    return null;
  }

  static String formatMinutesTo12h(int totalMinutes) {
    final normalized = ((totalMinutes % 1440) + 1440) % 1440;
    final h24 = normalized ~/ 60;
    final m = normalized % 60;
    final meridiem = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '${h12.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} $meridiem';
  }

  static String dayShortFromWeekday(int dartWeekday) {
    // DateTime.monday == 1 .. DateTime.sunday == 7
    final idx = (dartWeekday - 1).clamp(0, 6);
    return allDays[idx];
  }

  static double? calculateDistanceKm(
    double? lat1,
    double? lng1,
    double? lat2,
    double? lng2,
  ) {
    if (lat1 == null || lng1 == null || lat2 == null || lng2 == null) {
      return null;
    }
    if (!lat1.isFinite || !lng1.isFinite || !lat2.isFinite || !lng2.isFinite) {
      return null;
    }
    if (lat1 < -90 ||
        lat1 > 90 ||
        lat2 < -90 ||
        lat2 > 90 ||
        lng1 < -180 ||
        lng1 > 180 ||
        lng2 < -180 ||
        lng2 > 180) {
      return null;
    }
    if ((lat1 == 0 && lng1 == 0) || (lat2 == 0 && lng2 == 0)) {
      return null;
    }

    const earthRadiusKm = 6371.0;
    double toRad(double deg) => deg * math.pi / 180.0;
    final dLat = toRad(lat2 - lat1);
    final dLng = toRad(lng2 - lng1);
    final sinDLat = math.sin(dLat / 2);
    final sinDLng = math.sin(dLng / 2);
    final a = sinDLat * sinDLat +
        math.cos(toRad(lat1)) *
            math.cos(toRad(lat2)) *
            sinDLng *
            sinDLng;
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _round2(earthRadiusKm * c);
  }

  static DeliveryAvailabilityStatus checkAvailability(
    RestaurantModel restaurant, {
    DateTime? referenceTime,
  }) {
    final isExplicitlyDisabled = restaurant.deliverySettingsConfigured
        ? (!restaurant.deliveryEnabled || !restaurant.services.contains('Delivery'))
        : !restaurant.deliveryEnabled;

    if (isExplicitlyDisabled) {
      return DeliveryAvailabilityStatus(
        isAvailable: false,
        reason: 'Delivery is currently disabled by the restaurant.',
        availabilityMode: restaurant.deliveryAvailabilityMode,
      );
    }

    if (restaurant.deliveryAvailabilityMode != 'custom') {
      return const DeliveryAvailabilityStatus(
        isAvailable: true,
        reason: null,
        availabilityMode: 'all_days',
      );
    }

    final now = referenceTime ?? DateTime.now();
    final allowedDays = restaurant.deliveryAvailableDays.isNotEmpty
        ? restaurant.deliveryAvailableDays
        : allDays;
    final todayShort = dayShortFromWeekday(now.weekday);
    final yesterdayShort =
        dayShortFromWeekday(now.subtract(const Duration(days: 1)).weekday);
    final nowMinutes = now.hour * 60 + now.minute;

    final startMin = parseTimeToMinutes(restaurant.deliveryStartTime);
    final endMin = parseTimeToMinutes(restaurant.deliveryEndTime);

    if (startMin == null || endMin == null || startMin == endMin) {
      final dayOk = allowedDays.contains(todayShort);
      return DeliveryAvailabilityStatus(
        isAvailable: dayOk,
        reason: dayOk
            ? null
            : 'Delivery is available on ${allowedDays.join(', ')} (${restaurant.deliveryStartTime} – ${restaurant.deliveryEndTime}).',
        availabilityMode: 'custom',
      );
    }

    final bool openNow;
    if (startMin < endMin) {
      openNow = allowedDays.contains(todayShort) &&
          nowMinutes >= startMin &&
          nowMinutes <= endMin;
    } else {
      // Overnight shift (e.g. 06:00 PM – 02:00 AM)
      final afterStartToday =
          allowedDays.contains(todayShort) && nowMinutes >= startMin;
      final beforeEndYesterday =
          allowedDays.contains(yesterdayShort) && nowMinutes <= endMin;
      openNow = afterStartToday || beforeEndYesterday;
    }

    return DeliveryAvailabilityStatus(
      isAvailable: openNow,
      reason: openNow
          ? null
          : 'Delivery is currently closed. Available ${allowedDays.join(', ')} (${restaurant.deliveryStartTime} – ${restaurant.deliveryEndTime}).',
      availabilityMode: 'custom',
    );
  }

  static DeliveryQuoteResult calculateQuote(
    RestaurantModel restaurant, {
    required double subtotal,
    bool isDeliveryOrder = true,
    double? distanceKm,
    double? customerLat,
    double? customerLng,
    DateTime? referenceTime,
  }) {
    final cleanSubtotal = math.max(0.0, _round2(subtotal));
    final eta = restaurant.deliveryEstimatedTime.trim().isNotEmpty
        ? restaurant.deliveryEstimatedTime.trim()
        : '30 – 45 mins';

    if (!isDeliveryOrder) {
      return DeliveryQuoteResult(
        deliverable: true,
        available: true,
        withinCoverage: true,
        chargeMode: restaurant.deliveryChargeMode,
        deliveryFee: 0.0,
        baseCharge: restaurant.deliveryBaseCharge,
        baseDistanceKm: restaurant.deliveryBaseDistanceKm,
        chargePerKm: restaurant.deliveryChargePerKm,
        freeDeliveryApplied: false,
        freeDeliveryEnabled: restaurant.freeDeliveryEnabled,
        freeDeliveryMinOrder: restaurant.freeDeliveryMinOrder,
        amountForFreeDelivery: 0.0,
        maxDistanceKm: restaurant.maxDeliveryDistanceKm,
        preparationTimeMinutes: restaurant.deliveryPrepTimeMinutes,
        estimatedDeliveryTime: eta,
        availability: DeliveryAvailabilityStatus(
          isAvailable: true,
          availabilityMode: restaurant.deliveryAvailabilityMode,
        ),
      );
    }

    final availability = checkAvailability(
      restaurant,
      referenceTime: referenceTime,
    );

    double? resolvedDistanceKm;
    if (customerLat != null && customerLng != null) {
      resolvedDistanceKm = calculateDistanceKm(
        restaurant.outletLatitude,
        restaurant.outletLongitude,
        customerLat,
        customerLng,
      );
    }
    if (resolvedDistanceKm == null &&
        distanceKm != null &&
        distanceKm.isFinite &&
        distanceKm >= 0) {
      resolvedDistanceKm = _round2(distanceKm);
    }

    final maxDist = restaurant.maxDeliveryDistanceKm;
    final withinCoverage =
        resolvedDistanceKm == null || maxDist <= 0 || resolvedDistanceKm <= maxDist;

    String? reason;
    var deliverable = true;
    if (!availability.isAvailable) {
      deliverable = false;
      reason = availability.reason;
    } else if (!withinCoverage) {
      deliverable = false;
      reason =
          'Delivery is only available within ${maxDist % 1 == 0 ? maxDist.toInt() : maxDist} km of the outlet (your location is $resolvedDistanceKm km away).';
    }

    var deliveryFee = 0.0;
    var extraDistanceKm = 0.0;
    var extraDistanceFee = 0.0;
    var freeDeliveryApplied = false;

    if (cleanSubtotal > 0) {
      if (restaurant.deliveryChargeMode == 'free_all') {
        deliveryFee = 0.0;
        freeDeliveryApplied = true;
      } else if (restaurant.freeDeliveryEnabled &&
          restaurant.freeDeliveryMinOrder > 0 &&
          cleanSubtotal >= restaurant.freeDeliveryMinOrder) {
        deliveryFee = 0.0;
        freeDeliveryApplied = true;
      } else {
        if (resolvedDistanceKm != null &&
            resolvedDistanceKm > restaurant.deliveryBaseDistanceKm &&
            restaurant.deliveryChargePerKm > 0) {
          extraDistanceKm =
              _round2(resolvedDistanceKm - restaurant.deliveryBaseDistanceKm);
          extraDistanceFee = _round2(extraDistanceKm * restaurant.deliveryChargePerKm);
        }
        deliveryFee = _round2(restaurant.deliveryBaseCharge + extraDistanceFee);
      }
    }

    final amountForFreeDelivery =
        restaurant.deliveryChargeMode == 'standard' &&
                restaurant.freeDeliveryEnabled &&
                restaurant.freeDeliveryMinOrder > cleanSubtotal
            ? _round2(restaurant.freeDeliveryMinOrder - cleanSubtotal)
            : 0.0;

    return DeliveryQuoteResult(
      deliverable: deliverable,
      available: availability.isAvailable,
      withinCoverage: withinCoverage,
      reason: reason,
      chargeMode: restaurant.deliveryChargeMode,
      deliveryFee: deliveryFee,
      baseCharge: restaurant.deliveryBaseCharge,
      baseDistanceKm: restaurant.deliveryBaseDistanceKm,
      chargePerKm: restaurant.deliveryChargePerKm,
      extraDistanceKm: extraDistanceKm,
      extraDistanceFee: extraDistanceFee,
      freeDeliveryApplied: freeDeliveryApplied,
      freeDeliveryEnabled: restaurant.freeDeliveryEnabled,
      freeDeliveryMinOrder: restaurant.freeDeliveryMinOrder,
      amountForFreeDelivery: amountForFreeDelivery,
      maxDistanceKm: maxDist,
      distanceKm: resolvedDistanceKm,
      preparationTimeMinutes: restaurant.deliveryPrepTimeMinutes,
      estimatedDeliveryTime: eta,
      availability: availability,
    );
  }
}
