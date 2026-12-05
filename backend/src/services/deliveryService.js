const ApiError = require('../utils/ApiError');

const ALL_DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const DAY_INDEX = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 };
const ALLOWED_CHARGE_MODES = ['standard', 'free_all'];
const ALLOWED_AVAILABILITY_MODES = ['all_days', 'custom'];

function roundCurrency(value) {
  const num = Number(value);
  if (!Number.isFinite(num)) return 0;
  return Math.round(num * 100) / 100;
}

function toFiniteNumber(value, fallback = 0) {
  if (value === null || value === undefined || value === '') return fallback;
  const num = Number(value);
  return Number.isFinite(num) ? num : fallback;
}

function parseTimeToMinutes(timeStr) {
  if (!timeStr || typeof timeStr !== 'string') return null;
  const trimmed = timeStr.trim();
  // Match 12-hour format e.g. "09:00 AM" or "9:30 pm"
  const amPmMatch = /^(\d{1,2}):(\d{2})\s*(AM|PM)$/i.exec(trimmed);
  if (amPmMatch) {
    let hours = parseInt(amPmMatch[1], 10);
    const minutes = parseInt(amPmMatch[2], 10);
    const meridiem = amPmMatch[3].toUpperCase();
    if (hours < 1 || hours > 12 || minutes < 0 || minutes > 59) return null;
    if (hours === 12) hours = 0;
    if (meridiem === 'PM') hours += 12;
    return hours * 60 + minutes;
  }

  // Match 24-hour format e.g. "09:00" or "23:30"
  const h24Match = /^(\d{1,2}):(\d{2})$/.exec(trimmed);
  if (h24Match) {
    const hours = parseInt(h24Match[1], 10);
    const minutes = parseInt(h24Match[2], 10);
    if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
    return hours * 60 + minutes;
  }

  return null;
}

function normalizeTimeString(timeStr, fallback) {
  const mins = parseTimeToMinutes(timeStr);
  if (mins === null) return fallback;
  const h24 = Math.floor(mins / 60);
  const m = mins % 60;
  const meridiem = h24 >= 12 ? 'PM' : 'AM';
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${String(h12).padStart(2, '0')}:${String(m).padStart(2, '0')} ${meridiem}`;
}

function normalizeDays(rawDays) {
  if (!Array.isArray(rawDays) || rawDays.length === 0) return [...ALL_DAYS];
  const mapped = [];
  for (const d of rawDays) {
    const clean = String(d || '').trim().slice(0, 3);
    const matched = ALL_DAYS.find((day) => day.toLowerCase() === clean.toLowerCase());
    if (matched && !mapped.includes(matched)) {
      mapped.push(matched);
    }
  }
  return mapped.length > 0 ? mapped : [...ALL_DAYS];
}

function calculateDistanceKm(lat1, lng1, lat2, lng2) {
  const coords = [lat1, lng1, lat2, lng2].map(Number);
  if (coords.some((c) => !Number.isFinite(c))) return null;
  const [aLat, aLng, bLat, bLng] = coords;
  if (
    aLat < -90 || aLat > 90 || bLat < -90 || bLat > 90 ||
    aLng < -180 || aLng > 180 || bLng < -180 || bLng > 180
  ) {
    return null;
  }
  if ((aLat === 0 && aLng === 0) || (bLat === 0 && bLng === 0)) {
    return null;
  }

  const R = 6371; // Earth radius in km
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const sinDLat = Math.sin(dLat / 2);
  const sinDLng = Math.sin(dLng / 2);
  const a =
    sinDLat * sinDLat +
    Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * sinDLng * sinDLng;
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return Math.round(R * c * 100) / 100;
}

function getOutletCoordinates(business) {
  const coords = business?.address?.location?.coordinates;
  if (!Array.isArray(coords) || coords.length < 2) return null;
  const lng = Number(coords[0]);
  const lat = Number(coords[1]);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (lat === 0 && lng === 0) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return { latitude: lat, longitude: lng };
}

function normalizeDeliverySettings(business) {
  const settings = business?.orderSettings || {};
  const ds = settings.deliverySettings || {};
  const services = settings.services || {};
  const configured = ds.configured === true;

  let enabled;
  if (typeof ds.enabled === 'boolean') {
    enabled = ds.enabled;
  } else if (typeof services.delivery === 'boolean') {
    enabled = services.delivery;
  } else {
    enabled = false;
  }

  // Only block legacy businesses if delivery was explicitly turned off or configured off
  const explicitlyDisabled =
    ds.enabled === false || (configured && services.delivery === false && ds.enabled !== true);

  const chargeMode = ALLOWED_CHARGE_MODES.includes(ds.chargeMode) ? ds.chargeMode : 'standard';
  const baseCharge = Math.max(0, roundCurrency(toFiniteNumber(ds.baseCharge, 0)));
  const baseDistanceKm = Math.max(
    0,
    roundCurrency(
      ds.baseDistanceKm !== undefined && ds.baseDistanceKm !== null
        ? toFiniteNumber(ds.baseDistanceKm, configured ? 5 : 0)
        : configured
          ? 5
          : 0
    )
  );
  const chargePerKm = Math.max(0, roundCurrency(toFiniteNumber(ds.chargePerKm, 0)));
  const freeDeliveryEnabled = ds.freeDeliveryEnabled === true;
  const freeDeliveryMinOrder = Math.max(0, roundCurrency(toFiniteNumber(ds.freeDeliveryMinOrder, 0)));
  const maxDistanceKm = Math.min(100, Math.max(0, roundCurrency(toFiniteNumber(ds.maxDistanceKm, 10))));
  const preparationTimeMinutes = Math.max(
    0,
    Math.round(toFiniteNumber(ds.preparationTimeMinutes, 20))
  );
  const estimatedDeliveryTime =
    (typeof ds.estimatedDeliveryTime === 'string' && ds.estimatedDeliveryTime.trim()) ||
    (typeof business?.storefront?.deliveryEta === 'string' && business.storefront.deliveryEta.trim()) ||
    '30 – 45 mins';
  const availabilityMode = ALLOWED_AVAILABILITY_MODES.includes(ds.availabilityMode)
    ? ds.availabilityMode
    : 'all_days';
  const availableDays = normalizeDays(ds.availableDays);
  const startTime = normalizeTimeString(ds.startTime, '09:00 AM');
  const endTime = normalizeTimeString(ds.endTime, '11:00 PM');

  return {
    enabled,
    configured,
    explicitlyDisabled,
    chargeMode,
    baseCharge,
    baseDistanceKm,
    chargePerKm,
    freeDeliveryEnabled,
    freeDeliveryMinOrder,
    maxDistanceKm,
    preparationTimeMinutes,
    estimatedDeliveryTime,
    availabilityMode,
    availableDays,
    startTime,
    endTime,
  };
}

function getNowInTimezone(timezone, referenceDate = new Date()) {
  const tz = timezone && typeof timezone === 'string' ? timezone : 'Asia/Kolkata';
  const date = referenceDate instanceof Date ? referenceDate : new Date(referenceDate);
  try {
    const parts = new Intl.DateTimeFormat('en-US', {
      timeZone: tz,
      weekday: 'short',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    }).formatToParts(date);

    const map = {};
    for (const p of parts) {
      map[p.type] = p.value;
    }
    const rawHour = parseInt(map.hour || '0', 10) % 24;
    const rawMinute = parseInt(map.minute || '0', 10);
    const dayShort = ALL_DAYS.find((d) => d.toLowerCase() === String(map.weekday || '').toLowerCase()) || 'Mon';
    const previousDayShort =
      ALL_DAYS[(ALL_DAYS.indexOf(dayShort) + ALL_DAYS.length - 1) % ALL_DAYS.length];
    return {
      timezone: tz,
      dayShort,
      previousDayShort,
      dayIndex: DAY_INDEX[dayShort],
      minutesSinceMidnight: rawHour * 60 + rawMinute,
    };
  } catch (_) {
    const utcHour = date.getUTCHours();
    const utcMin = date.getUTCMinutes();
    const dayShort = Object.keys(DAY_INDEX).find((k) => DAY_INDEX[k] === date.getUTCDay()) || 'Mon';
    const previousDayShort =
      ALL_DAYS[(ALL_DAYS.indexOf(dayShort) + ALL_DAYS.length - 1) % ALL_DAYS.length];
    return {
      timezone: 'UTC',
      dayShort,
      previousDayShort,
      dayIndex: date.getUTCDay(),
      minutesSinceMidnight: utcHour * 60 + utcMin,
    };
  }
}

function checkDeliveryAvailability(business, referenceDate = new Date()) {
  const settings = normalizeDeliverySettings(business);
  const timezone = business?.business?.timezone || 'Asia/Kolkata';

  if (settings.explicitlyDisabled) {
    return {
      isAvailable: false,
      reason: 'Delivery is currently disabled by the restaurant.',
      availabilityMode: settings.availabilityMode,
      timezone,
    };
  }

  if (settings.availabilityMode !== 'custom') {
    return {
      isAvailable: true,
      reason: null,
      availabilityMode: 'all_days',
      timezone,
    };
  }

  const nowTz = getNowInTimezone(timezone, referenceDate);
  const startMin = parseTimeToMinutes(settings.startTime);
  const endMin = parseTimeToMinutes(settings.endTime);
  const allowedDays = settings.availableDays;

  if (startMin === null || endMin === null || startMin === endMin) {
    const dayOk = allowedDays.includes(nowTz.dayShort);
    return {
      isAvailable: dayOk,
      reason: dayOk
        ? null
        : `Delivery is only available on ${allowedDays.join(', ')} (${settings.startTime} – ${settings.endTime}).`,
      availabilityMode: 'custom',
      timezone: nowTz.timezone,
      currentDay: nowTz.dayShort,
    };
  }

  let openNow = false;
  if (startMin < endMin) {
    // Same-day window (e.g. 09:00 AM - 11:00 PM)
    openNow =
      allowedDays.includes(nowTz.dayShort) &&
      nowTz.minutesSinceMidnight >= startMin &&
      nowTz.minutesSinceMidnight <= endMin;
  } else {
    // Overnight window (e.g. 06:00 PM - 02:00 AM)
    const afterStartToday =
      allowedDays.includes(nowTz.dayShort) && nowTz.minutesSinceMidnight >= startMin;
    const beforeEndYesterday =
      allowedDays.includes(nowTz.previousDayShort) && nowTz.minutesSinceMidnight <= endMin;
    openNow = afterStartToday || beforeEndYesterday;
  }

  return {
    isAvailable: openNow,
    reason: openNow
      ? null
      : `Delivery is currently closed. Available ${allowedDays.join(', ')} (${settings.startTime} – ${settings.endTime}).`,
    availabilityMode: 'custom',
    timezone: nowTz.timezone,
    currentDay: nowTz.dayShort,
  };
}

function calculateDeliveryQuote(
  business,
  {
    subtotal = 0,
    orderType = 'delivery',
    distanceKm = null,
    latitude = null,
    longitude = null,
    referenceDate = new Date(),
  } = {}
) {
  const settings = normalizeDeliverySettings(business);
  const cleanSubtotal = Math.max(0, roundCurrency(toFiniteNumber(subtotal, 0)));
  const cleanType = String(orderType || 'delivery').toLowerCase().trim();

  if (cleanType !== 'delivery') {
    return {
      deliverable: true,
      available: true,
      reason: null,
      orderType: cleanType,
      chargeMode: settings.chargeMode,
      deliveryFee: 0,
      baseCharge: settings.baseCharge,
      baseDistanceKm: settings.baseDistanceKm,
      chargePerKm: settings.chargePerKm,
      extraDistanceKm: 0,
      extraDistanceFee: 0,
      freeDeliveryApplied: false,
      freeDeliveryEnabled: settings.freeDeliveryEnabled,
      freeDeliveryMinOrder: settings.freeDeliveryMinOrder,
      amountForFreeDelivery: 0,
      maxDistanceKm: settings.maxDistanceKm,
      distanceKm: null,
      preparationTimeMinutes: settings.preparationTimeMinutes,
      estimatedDeliveryTime: settings.estimatedDeliveryTime,
      availability: { isAvailable: true, reason: null, availabilityMode: settings.availabilityMode },
    };
  }

  const availability = checkDeliveryAvailability(business, referenceDate);

  let resolvedDistanceKm = null;
  const parsedLat =
    latitude !== null && latitude !== undefined && latitude !== '' ? Number(latitude) : NaN;
  const parsedLng =
    longitude !== null && longitude !== undefined && longitude !== '' ? Number(longitude) : NaN;
  const outletCoords = getOutletCoordinates(business);
  if (outletCoords && Number.isFinite(parsedLat) && Number.isFinite(parsedLng)) {
    resolvedDistanceKm = calculateDistanceKm(
      outletCoords.latitude,
      outletCoords.longitude,
      parsedLat,
      parsedLng
    );
  }
  if (resolvedDistanceKm === null && distanceKm !== null && distanceKm !== undefined && distanceKm !== '') {
    const parsed = Number(distanceKm);
    if (Number.isFinite(parsed) && parsed >= 0) {
      resolvedDistanceKm = Math.round(parsed * 100) / 100;
    }
  }

  const withinCoverage =
    resolvedDistanceKm === null ||
    settings.maxDistanceKm <= 0 ||
    resolvedDistanceKm <= settings.maxDistanceKm;

  let reason = null;
  let deliverable = true;
  if (!availability.isAvailable) {
    deliverable = false;
    reason = availability.reason;
  } else if (!withinCoverage) {
    deliverable = false;
    reason = `Delivery is only available within ${settings.maxDistanceKm} km of the outlet (your location is ${resolvedDistanceKm} km away).`;
  }

  let deliveryFee = 0;
  let extraDistanceKm = 0;
  let extraDistanceFee = 0;
  let freeDeliveryApplied = false;

  if (cleanSubtotal > 0) {
    if (settings.chargeMode === 'free_all') {
      deliveryFee = 0;
      freeDeliveryApplied = true;
    } else if (
      settings.freeDeliveryEnabled &&
      settings.freeDeliveryMinOrder > 0 &&
      cleanSubtotal >= settings.freeDeliveryMinOrder
    ) {
      deliveryFee = 0;
      freeDeliveryApplied = true;
    } else {
      if (resolvedDistanceKm !== null && resolvedDistanceKm > settings.baseDistanceKm && settings.chargePerKm > 0) {
        extraDistanceKm = Math.round((resolvedDistanceKm - settings.baseDistanceKm) * 100) / 100;
        extraDistanceFee = roundCurrency(extraDistanceKm * settings.chargePerKm);
      }
      deliveryFee = roundCurrency(settings.baseCharge + extraDistanceFee);
    }
  }

  const amountForFreeDelivery =
    settings.chargeMode === 'standard' &&
    settings.freeDeliveryEnabled &&
    settings.freeDeliveryMinOrder > cleanSubtotal
      ? roundCurrency(settings.freeDeliveryMinOrder - cleanSubtotal)
      : 0;

  return {
    deliverable,
    available: availability.isAvailable,
    withinCoverage,
    reason,
    orderType: 'delivery',
    chargeMode: settings.chargeMode,
    deliveryFee,
    baseCharge: settings.baseCharge,
    baseDistanceKm: settings.baseDistanceKm,
    chargePerKm: settings.chargePerKm,
    extraDistanceKm,
    extraDistanceFee,
    freeDeliveryApplied,
    freeDeliveryEnabled: settings.freeDeliveryEnabled,
    freeDeliveryMinOrder: settings.freeDeliveryMinOrder,
    amountForFreeDelivery,
    maxDistanceKm: settings.maxDistanceKm,
    distanceKm: resolvedDistanceKm,
    preparationTimeMinutes: settings.preparationTimeMinutes,
    estimatedDeliveryTime: settings.estimatedDeliveryTime,
    availability,
  };
}

function validateAndNormalizeDeliveryPayload(body, business) {
  if (!body || typeof body !== 'object') {
    throw ApiError.badRequest('Delivery settings payload is required');
  }

  const current = normalizeDeliverySettings(business);

  const enabled =
    body.enabled !== undefined
      ? Boolean(body.enabled)
      : body.enableDelivery !== undefined
        ? Boolean(body.enableDelivery)
        : current.enabled;

  const rawChargeMode = body.chargeMode ?? body.pricingMode ?? current.chargeMode;
  if (!ALLOWED_CHARGE_MODES.includes(rawChargeMode)) {
    throw ApiError.badRequest("chargeMode must be either 'standard' or 'free_all'");
  }

  const baseCharge = Number(body.baseCharge ?? body.deliveryBaseCharge ?? current.baseCharge);
  if (!Number.isFinite(baseCharge) || baseCharge < 0 || baseCharge > 100000) {
    throw ApiError.badRequest('Base delivery fee must be a valid non-negative number');
  }

  const baseDistanceKm = Number(
    body.baseDistanceKm ?? body.deliveryBaseDistanceKm ?? (current.configured ? current.baseDistanceKm : 5)
  );
  if (!Number.isFinite(baseDistanceKm) || baseDistanceKm < 0 || baseDistanceKm > 100) {
    throw ApiError.badRequest('Base distance must be between 0 and 100 km');
  }

  const chargePerKm = Number(body.chargePerKm ?? body.deliveryChargePerKm ?? current.chargePerKm);
  if (!Number.isFinite(chargePerKm) || chargePerKm < 0 || chargePerKm > 10000) {
    throw ApiError.badRequest('Charge per KM must be a valid non-negative number');
  }

  const freeDeliveryEnabled =
    body.freeDeliveryEnabled !== undefined
      ? Boolean(body.freeDeliveryEnabled)
      : current.freeDeliveryEnabled;

  const freeDeliveryMinOrder = Number(
    body.freeDeliveryMinOrder ?? current.freeDeliveryMinOrder
  );
  if (!Number.isFinite(freeDeliveryMinOrder) || freeDeliveryMinOrder < 0 || freeDeliveryMinOrder > 1000000) {
    throw ApiError.badRequest('Free delivery minimum order amount must be non-negative');
  }
  if (rawChargeMode === 'standard' && freeDeliveryEnabled && freeDeliveryMinOrder <= 0) {
    throw ApiError.badRequest('Enter a minimum order amount above 0 when Free Delivery Above is enabled');
  }

  const maxDistanceKm = Number(
    body.maxDistanceKm ?? body.maxDeliveryDistanceKm ?? current.maxDistanceKm
  );
  if (!Number.isFinite(maxDistanceKm) || maxDistanceKm < 1 || maxDistanceKm > 100) {
    throw ApiError.badRequest('Delivery coverage max distance must be between 1 and 100 km');
  }

  const preparationTimeMinutes = Math.round(
    Number(body.preparationTimeMinutes ?? current.preparationTimeMinutes)
  );
  if (!Number.isFinite(preparationTimeMinutes) || preparationTimeMinutes < 1 || preparationTimeMinutes > 360) {
    throw ApiError.badRequest('Preparation time must be between 1 and 360 minutes');
  }

  const rawEta =
    body.estimatedDeliveryTime ?? body.deliveryEta ?? current.estimatedDeliveryTime;
  const estimatedDeliveryTime = String(rawEta || '').trim() || '30 – 45 mins';
  if (estimatedDeliveryTime.length > 50) {
    throw ApiError.badRequest('Estimated delivery time text is too long');
  }

  const availabilityMode = body.availabilityMode ?? current.availabilityMode;
  if (!ALLOWED_AVAILABILITY_MODES.includes(availabilityMode)) {
    throw ApiError.badRequest("availabilityMode must be either 'all_days' or 'custom'");
  }

  let availableDays = current.availableDays;
  if (body.availableDays !== undefined) {
    if (!Array.isArray(body.availableDays)) {
      throw ApiError.badRequest('availableDays must be an array of weekday names');
    }
    const parsedDays = [];
    for (const d of body.availableDays) {
      const clean = String(d || '').trim().slice(0, 3);
      const matched = ALL_DAYS.find((day) => day.toLowerCase() === clean.toLowerCase());
      if (matched && !parsedDays.includes(matched)) {
        parsedDays.push(matched);
      }
    }
    if (availabilityMode === 'custom' && parsedDays.length === 0) {
      throw ApiError.badRequest('Select at least one day for Custom Days & Time availability');
    }
    availableDays = parsedDays.length > 0 ? parsedDays : [...ALL_DAYS];
  }

  const rawStart = body.startTime !== undefined ? String(body.startTime).trim() : current.startTime;
  const rawEnd = body.endTime !== undefined ? String(body.endTime).trim() : current.endTime;
  if (parseTimeToMinutes(rawStart) === null) {
    throw ApiError.badRequest('Invalid delivery start time format (use e.g. 09:00 AM)');
  }
  if (parseTimeToMinutes(rawEnd) === null) {
    throw ApiError.badRequest('Invalid delivery end time format (use e.g. 11:00 PM)');
  }

  let outletCoordinates = null;
  const rawLat = body.outletLatitude ?? body.latitude;
  const rawLng = body.outletLongitude ?? body.longitude;
  if (rawLat !== undefined && rawLng !== undefined && rawLat !== null && rawLng !== null && rawLat !== '' && rawLng !== '') {
    const lat = Number(rawLat);
    const lng = Number(rawLng);
    if (
      !Number.isFinite(lat) ||
      !Number.isFinite(lng) ||
      lat < -90 ||
      lat > 90 ||
      lng < -180 ||
      lng > 180
    ) {
      throw ApiError.badRequest('Invalid outlet latitude or longitude');
    }
    if (lat !== 0 || lng !== 0) {
      outletCoordinates = [lng, lat];
    }
  }

  const rawOutletAddress = body.outletAddress ?? body.addressLine;
  const outletAddressUpdates = {};
  if (typeof rawOutletAddress === 'string' && rawOutletAddress.trim()) {
    outletAddressUpdates['address.addressLine'] = rawOutletAddress.trim().slice(0, 300);
  }
  if (typeof body.outletCity === 'string' && body.outletCity.trim()) {
    outletAddressUpdates['address.city'] = body.outletCity.trim().slice(0, 100);
  }
  if (typeof body.outletState === 'string' && body.outletState.trim()) {
    outletAddressUpdates['address.state'] = body.outletState.trim().slice(0, 100);
  }
  if (typeof body.outletPostalCode === 'string' && body.outletPostalCode.trim()) {
    outletAddressUpdates['address.postalCode'] = body.outletPostalCode.trim().slice(0, 20);
  }

  return {
    deliverySettings: {
      enabled,
      configured: true,
      chargeMode: rawChargeMode,
      baseCharge: roundCurrency(baseCharge),
      baseDistanceKm: roundCurrency(baseDistanceKm),
      chargePerKm: roundCurrency(chargePerKm),
      freeDeliveryEnabled,
      freeDeliveryMinOrder: roundCurrency(freeDeliveryMinOrder),
      maxDistanceKm: roundCurrency(maxDistanceKm),
      preparationTimeMinutes,
      estimatedDeliveryTime,
      availabilityMode,
      availableDays,
      startTime: normalizeTimeString(rawStart, '09:00 AM'),
      endTime: normalizeTimeString(rawEnd, '11:00 PM'),
    },
    outletCoordinates,
    outletAddressUpdates,
  };
}

module.exports = {
  ALL_DAYS,
  roundCurrency,
  parseTimeToMinutes,
  calculateDistanceKm,
  getOutletCoordinates,
  normalizeDeliverySettings,
  checkDeliveryAvailability,
  calculateDeliveryQuote,
  validateAndNormalizeDeliveryPayload,
};
