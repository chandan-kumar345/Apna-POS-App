const ApiError = require('../utils/ApiError');
const razorpayService = require('./razorpayService');

const CHANNEL_KEYS = ['profile', 'table_qr'];
const METHOD_KEYS = ['pay_at_store', 'online_payment', 'cod'];
const SHOW_OPTION_MODES = ['all_enabled', 'dropdown', 'selected_only'];
const GATEWAY_TYPES = ['upi', 'razorpay', 'gateway'];
const COD_PAYMENT_MODES = ['full', 'partial'];
const MIN_ONLINE_PAYMENT_TYPES = ['percent', 'fixed'];

const UPI_VPA_REGEX = /^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z]{2,64}$/;

const HANDLE_PROVIDERS = {
  ybl: 'PhonePe / Yes Bank',
  ibl: 'PhonePe / ICICI Bank',
  axl: 'PhonePe / Axis Bank',
  okicici: 'Google Pay / ICICI',
  okhdfcbank: 'Google Pay / HDFC',
  okaxis: 'Google Pay / Axis',
  oksbi: 'Google Pay / SBI',
  paytm: 'Paytm Payments',
  pthdfc: 'Paytm / HDFC',
  ptyes: 'Paytm / Yes Bank',
  apl: 'Amazon Pay',
  upi: 'BHIM UPI',
  icici: 'ICICI iMobile',
  hdfcbank: 'HDFC Bank',
  sbi: 'SBI YONO',
};

function roundCurrency(value) {
  const num = Number(value);
  if (!Number.isFinite(num)) return 0;
  return Math.round(num * 100) / 100;
}

function toFiniteNumber(value, fallback = 0) {
  if (value === null || value === undefined || value === '') return fallback;
  const cleaned = typeof value === 'string' ? value.replace(/,/g, '').trim() : value;
  const num = Number(cleaned);
  return Number.isFinite(num) ? num : fallback;
}

function normalizeChannelKey(rawChannel) {
  const clean = String(rawChannel || '')
    .trim()
    .toLowerCase()
    .replace(/[-\s]+/g, '_');
  if (
    clean === 'table_qr' ||
    clean === 'tableqr' ||
    clean === 'table' ||
    clean === 'qr' ||
    clean === 'dine_in' ||
    clean === 'dinein'
  ) {
    return 'table_qr';
  }
  return 'profile';
}

function validateUpiVpa(rawVpa) {
  const cleaned = String(rawVpa || '').trim().toLowerCase();
  if (!cleaned) {
    return {
      valid: false,
      normalizedVpa: '',
      providerLabel: '',
      message: 'UPI VPA ID cannot be empty.',
    };
  }
  if (!UPI_VPA_REGEX.test(cleaned)) {
    return {
      valid: false,
      normalizedVpa: cleaned,
      providerLabel: '',
      message: 'Enter a valid UPI ID (e.g. merchant@ybl or name@okicici).',
    };
  }
  const handle = cleaned.split('@')[1] || '';
  return {
    valid: true,
    normalizedVpa: cleaned,
    providerLabel: HANDLE_PROVIDERS[handle] || `${handle.toUpperCase()} UPI`,
    message: 'Valid UPI VPA ID',
  };
}

function _defaultChannelConfig(channelKey, legacyUpiId = '') {
  const isTable = channelKey === 'table_qr';
  return {
    payAtStore: { enabled: true },
    onlinePayment: {
      enabled: !isTable,
      gatewayType: 'upi',
      upiId: String(legacyUpiId || '').trim(),
      acceptedMethods: {
        upi: true,
        cards: true,
        netBanking: !isTable,
        wallets: true,
      },
    },
    cod: {
      enabled: !isTable,
      limit: isTable ? 0 : 2000,
      applyCharges: false,
      chargeAmount: 0,
      paymentMode: 'full',
      minOnlinePaymentType: 'percent',
      minOnlinePaymentValue: 20,
    },
    defaultMethod: isTable ? 'pay_at_store' : 'online_payment',
    showOptionsMode: 'all_enabled',
  };
}

function _resolveValidDefaultMethod(channelConfig, preferredMethod) {
  const candidate = METHOD_KEYS.includes(preferredMethod)
    ? preferredMethod
    : channelConfig.defaultMethod;

  const isEnabled = (method) => {
    if (method === 'pay_at_store') return channelConfig.payAtStore.enabled;
    if (method === 'online_payment') return channelConfig.onlinePayment.enabled;
    if (method === 'cod') return channelConfig.cod.enabled;
    return false;
  };

  if (isEnabled(candidate)) return candidate;
  for (const fallback of ['online_payment', 'pay_at_store', 'cod']) {
    if (isEnabled(fallback)) return fallback;
  }
  return 'pay_at_store';
}

function _normalizeChannelConfig(channelKey, rawChannel, legacyUpiId = '', legacyMethods = null) {
  const defaults = _defaultChannelConfig(channelKey, legacyUpiId);
  const src = rawChannel && typeof rawChannel === 'object' ? rawChannel : {};
  const srcPayAtStore = src.payAtStore && typeof src.payAtStore === 'object' ? src.payAtStore : {};
  const srcOnline = src.onlinePayment && typeof src.onlinePayment === 'object' ? src.onlinePayment : {};
  const srcAccepted =
    srcOnline.acceptedMethods && typeof srcOnline.acceptedMethods === 'object'
      ? srcOnline.acceptedMethods
      : {};
  const srcCod = src.cod && typeof src.cod === 'object' ? src.cod : {};

  let payAtStoreEnabled =
    typeof srcPayAtStore.enabled === 'boolean'
      ? srcPayAtStore.enabled
      : defaults.payAtStore.enabled;

  let onlineEnabled =
    typeof srcOnline.enabled === 'boolean'
      ? srcOnline.enabled
      : typeof legacyMethods?.upi === 'boolean' && channelKey === 'profile'
        ? legacyMethods.upi
        : defaults.onlinePayment.enabled;

  let codEnabled =
    typeof srcCod.enabled === 'boolean'
      ? srcCod.enabled
      : typeof legacyMethods?.cash === 'boolean' && channelKey === 'profile'
        ? legacyMethods.cash
        : defaults.cod.enabled;

  if (!payAtStoreEnabled && !onlineEnabled && !codEnabled) {
    payAtStoreEnabled = true;
  }

  const gatewayType = GATEWAY_TYPES.includes(srcOnline.gatewayType)
    ? srcOnline.gatewayType
    : defaults.onlinePayment.gatewayType;
  const resolvedUpiId =
    srcOnline.upiId !== undefined && String(srcOnline.upiId).trim() !== ''
      ? String(srcOnline.upiId).trim()
      : String(legacyUpiId || '').trim();

  let acceptUpi =
    typeof srcAccepted.upi === 'boolean' ? srcAccepted.upi : defaults.onlinePayment.acceptedMethods.upi;
  const acceptCards =
    typeof srcAccepted.cards === 'boolean'
      ? srcAccepted.cards
      : typeof legacyMethods?.card === 'boolean' && channelKey === 'profile'
        ? legacyMethods.card
        : defaults.onlinePayment.acceptedMethods.cards;
  const acceptNetBanking =
    typeof srcAccepted.netBanking === 'boolean'
      ? srcAccepted.netBanking
      : defaults.onlinePayment.acceptedMethods.netBanking;
  const acceptWallets =
    typeof srcAccepted.wallets === 'boolean'
      ? srcAccepted.wallets
      : defaults.onlinePayment.acceptedMethods.wallets;

  if (!acceptUpi && !acceptCards && !acceptNetBanking && !acceptWallets) {
    acceptUpi = true;
  }

  const normalized = {
    payAtStore: { enabled: payAtStoreEnabled },
    onlinePayment: {
      enabled: onlineEnabled,
      gatewayType,
      upiId: resolvedUpiId,
      acceptedMethods: {
        upi: acceptUpi,
        cards: acceptCards,
        netBanking: acceptNetBanking,
        wallets: acceptWallets,
      },
    },
    cod: {
      enabled: codEnabled,
      limit: Math.max(0, roundCurrency(toFiniteNumber(srcCod.limit, defaults.cod.limit))),
      applyCharges:
        typeof srcCod.applyCharges === 'boolean'
          ? srcCod.applyCharges
          : defaults.cod.applyCharges,
      chargeAmount: Math.max(
        0,
        roundCurrency(toFiniteNumber(srcCod.chargeAmount, defaults.cod.chargeAmount))
      ),
      paymentMode: COD_PAYMENT_MODES.includes(srcCod.paymentMode)
        ? srcCod.paymentMode
        : defaults.cod.paymentMode,
      minOnlinePaymentType: MIN_ONLINE_PAYMENT_TYPES.includes(srcCod.minOnlinePaymentType)
        ? srcCod.minOnlinePaymentType
        : defaults.cod.minOnlinePaymentType,
      minOnlinePaymentValue: Math.max(
        0,
        roundCurrency(
          toFiniteNumber(srcCod.minOnlinePaymentValue, defaults.cod.minOnlinePaymentValue)
        )
      ),
    },
    defaultMethod: defaults.defaultMethod,
    showOptionsMode: SHOW_OPTION_MODES.includes(src.showOptionsMode)
      ? src.showOptionsMode
      : defaults.showOptionsMode,
  };

  normalized.defaultMethod = _resolveValidDefaultMethod(normalized, src.defaultMethod);
  return normalized;
}

function _collectUpiOptions(ps, legacyUpi, profileCfg, tableCfg) {
  const candidates = [
    ...(Array.isArray(ps?.upiOptions) ? ps.upiOptions : []),
    legacyUpi,
    profileCfg?.onlinePayment?.upiId,
    tableCfg?.onlinePayment?.upiId,
  ];
  const deduped = [];
  for (const entry of candidates) {
    const clean = String(entry || '').trim();
    if (clean && clean !== 'RAZORPAY_GATEWAY' && !deduped.includes(clean)) {
      deduped.push(clean);
    }
  }
  return deduped;
}

/**
 * Produces canonical paymentSettings from a Business document.
 */
function normalizePaymentSettings(business) {
  const settings = business?.orderSettings || {};
  const ps = settings.paymentSettings || {};
  const legacyUpi = String(settings.upiId || '').trim();
  const legacyMethods = ps.configured === true ? null : settings.paymentMethods || null;
  const rawChannels = ps.channels || {};

  const profileChannel = _normalizeChannelConfig(
    'profile',
    rawChannels.profile,
    legacyUpi,
    legacyMethods
  );
  const tableQrChannel = _normalizeChannelConfig(
    'table_qr',
    rawChannels.table_qr,
    legacyUpi,
    null
  );

  const upiOptions = _collectUpiOptions(ps, legacyUpi, profileChannel, tableQrChannel);

  return {
    configured: ps.configured === true,
    activeScope: CHANNEL_KEYS.includes(ps.activeScope) ? ps.activeScope : 'profile',
    upiOptions,
    channels: {
      profile: profileChannel,
      table_qr: tableQrChannel,
    },
  };
}

function _validateChannelForSave(channelKey, cfg) {
  const label = channelKey === 'table_qr' ? 'Table Ordering (QR)' : 'Profile Ordering';

  if (!cfg.payAtStore.enabled && !cfg.onlinePayment.enabled && !cfg.cod.enabled) {
    throw ApiError.badRequest(
      `Enable at least one payment method for ${label}.`
    );
  }

  if (cfg.onlinePayment.enabled) {
    const acc = cfg.onlinePayment.acceptedMethods;
    if (!acc.upi && !acc.cards && !acc.netBanking && !acc.wallets) {
      throw ApiError.badRequest(
        `Select at least one accepted online payment method for ${label}.`
      );
    }

    const cleanUpi = String(cfg.onlinePayment.upiId || '').trim();
    if (cleanUpi) {
      const check = validateUpiVpa(cleanUpi);
      if (!check.valid) {
        throw ApiError.badRequest(`${label}: ${check.message}`);
      }
      cfg.onlinePayment.upiId = check.normalizedVpa;
    } else if (cfg.onlinePayment.gatewayType === 'upi' && acc.upi && !razorpayService.isConfigured()) {
      throw ApiError.badRequest(
        `Enter a valid UPI VPA ID for Online Payment in ${label}.`
      );
    }
  }

  if (cfg.cod.limit < 0 || cfg.cod.limit > 1000000) {
    throw ApiError.badRequest(`${label}: COD limit must be between ₹0 and ₹10,00,000.`);
  }
  if (cfg.cod.chargeAmount < 0 || cfg.cod.chargeAmount > 5000) {
    throw ApiError.badRequest(`${label}: COD charge cannot exceed ₹5,000.`);
  }
  if (cfg.cod.enabled && cfg.cod.paymentMode === 'partial') {
    if (!MIN_ONLINE_PAYMENT_TYPES.includes(cfg.cod.minOnlinePaymentType)) {
      throw ApiError.badRequest(`${label}: Invalid minimum online payment unit.`);
    }
    if (cfg.cod.minOnlinePaymentValue <= 0) {
      throw ApiError.badRequest(
        `${label}: Minimum online payment must be greater than 0 for partial COD.`
      );
    }
    if (cfg.cod.minOnlinePaymentType === 'percent' && cfg.cod.minOnlinePaymentValue > 100) {
      throw ApiError.badRequest(
        `${label}: Minimum online payment percentage cannot exceed 100%.`
      );
    }
    if (cfg.cod.minOnlinePaymentType === 'fixed' && cfg.cod.minOnlinePaymentValue > 100000) {
      throw ApiError.badRequest(
        `${label}: Minimum online payment amount cannot exceed ₹1,00,000.`
      );
    }
  }

  if (!METHOD_KEYS.includes(cfg.defaultMethod)) {
    throw ApiError.badRequest(`${label}: Invalid default payment method.`);
  }
  const defaultEnabled =
    (cfg.defaultMethod === 'pay_at_store' && cfg.payAtStore.enabled) ||
    (cfg.defaultMethod === 'online_payment' && cfg.onlinePayment.enabled) ||
    (cfg.defaultMethod === 'cod' && cfg.cod.enabled);
  if (!defaultEnabled) {
    throw ApiError.badRequest(
      `${label}: Default payment method must be enabled.`
    );
  }
}

function _mergeIncomingChannel(existingCfg, incoming) {
  if (!incoming || typeof incoming !== 'object') return existingCfg;

  const nextPayAtStore = incoming.payAtStore && typeof incoming.payAtStore === 'object'
    ? {
        enabled:
          typeof incoming.payAtStore.enabled === 'boolean'
            ? incoming.payAtStore.enabled
            : existingCfg.payAtStore.enabled,
      }
    : existingCfg.payAtStore;

  const incOnline = incoming.onlinePayment && typeof incoming.onlinePayment === 'object'
    ? incoming.onlinePayment
    : {};
  const incAccepted =
    incOnline.acceptedMethods && typeof incOnline.acceptedMethods === 'object'
      ? incOnline.acceptedMethods
      : {};

  const nextOnline = {
    enabled:
      typeof incOnline.enabled === 'boolean'
        ? incOnline.enabled
        : existingCfg.onlinePayment.enabled,
    gatewayType: GATEWAY_TYPES.includes(incOnline.gatewayType)
      ? incOnline.gatewayType
      : existingCfg.onlinePayment.gatewayType,
    upiId:
      incOnline.upiId !== undefined
        ? String(incOnline.upiId).trim()
        : existingCfg.onlinePayment.upiId,
    acceptedMethods: {
      upi:
        typeof incAccepted.upi === 'boolean'
          ? incAccepted.upi
          : existingCfg.onlinePayment.acceptedMethods.upi,
      cards:
        typeof incAccepted.cards === 'boolean'
          ? incAccepted.cards
          : existingCfg.onlinePayment.acceptedMethods.cards,
      netBanking:
        typeof incAccepted.netBanking === 'boolean'
          ? incAccepted.netBanking
          : existingCfg.onlinePayment.acceptedMethods.netBanking,
      wallets:
        typeof incAccepted.wallets === 'boolean'
          ? incAccepted.wallets
          : existingCfg.onlinePayment.acceptedMethods.wallets,
    },
  };

  const incCod = incoming.cod && typeof incoming.cod === 'object' ? incoming.cod : {};
  const rawLimit = toFiniteNumber(incCod.limit, existingCfg.cod.limit);
  const rawCharge = toFiniteNumber(incCod.chargeAmount, existingCfg.cod.chargeAmount);
  const rawMinOnline = toFiniteNumber(
    incCod.minOnlinePaymentValue,
    existingCfg.cod.minOnlinePaymentValue
  );
  if (rawLimit < 0 || rawCharge < 0 || rawMinOnline < 0) {
    throw ApiError.badRequest('COD limits and payment amounts cannot be negative.');
  }

  const nextCod = {
    enabled:
      typeof incCod.enabled === 'boolean' ? incCod.enabled : existingCfg.cod.enabled,
    limit: roundCurrency(rawLimit),
    applyCharges:
      typeof incCod.applyCharges === 'boolean'
        ? incCod.applyCharges
        : existingCfg.cod.applyCharges,
    chargeAmount: roundCurrency(rawCharge),
    paymentMode: COD_PAYMENT_MODES.includes(incCod.paymentMode)
      ? incCod.paymentMode
      : existingCfg.cod.paymentMode,
    minOnlinePaymentType: MIN_ONLINE_PAYMENT_TYPES.includes(incCod.minOnlinePaymentType)
      ? incCod.minOnlinePaymentType
      : existingCfg.cod.minOnlinePaymentType,
    minOnlinePaymentValue: roundCurrency(rawMinOnline),
  };

  if (
    incoming.showOptionsMode !== undefined &&
    !SHOW_OPTION_MODES.includes(incoming.showOptionsMode)
  ) {
    throw ApiError.badRequest(
      "showOptionsMode must be 'all_enabled', 'dropdown', or 'selected_only'."
    );
  }

  const candidateDefault = incoming.defaultMethod ?? existingCfg.defaultMethod;
  return {
    payAtStore: nextPayAtStore,
    onlinePayment: nextOnline,
    cod: nextCod,
    defaultMethod: candidateDefault,
    showOptionsMode: incoming.showOptionsMode ?? existingCfg.showOptionsMode,
  };
}

/**
 * Validates and builds normalized paymentSettings + legacy compatibility updates.
 */
function validateAndNormalizePaymentPayload(body = {}, business = {}) {
  const existing = normalizePaymentSettings(business);
  const payload = body && typeof body === 'object' ? body : {};

  const activeScope = payload.activeScope
    ? normalizeChannelKey(payload.activeScope)
    : payload.channel || payload.scope
      ? normalizeChannelKey(payload.channel || payload.scope)
      : existing.activeScope;

  const incomingChannels = payload.channels && typeof payload.channels === 'object'
    ? payload.channels
    : null;

  let nextProfile = existing.channels.profile;
  let nextTableQr = existing.channels.table_qr;

  if (incomingChannels) {
    if (incomingChannels.profile) {
      nextProfile = _mergeIncomingChannel(nextProfile, incomingChannels.profile);
    }
    if (incomingChannels.table_qr) {
      nextTableQr = _mergeIncomingChannel(nextTableQr, incomingChannels.table_qr);
    }
  } else if (
    payload.payAtStore !== undefined ||
    payload.onlinePayment !== undefined ||
    payload.cod !== undefined ||
    payload.defaultMethod !== undefined ||
    payload.showOptionsMode !== undefined
  ) {
    if (activeScope === 'table_qr') {
      nextTableQr = _mergeIncomingChannel(nextTableQr, payload);
    } else {
      nextProfile = _mergeIncomingChannel(nextProfile, payload);
    }
  }

  if (!incomingChannels && payload.channels === undefined && payload.payAtStore === undefined &&
      payload.onlinePayment === undefined && payload.cod === undefined &&
      typeof payload.upiId === 'string') {
    const clean = payload.upiId.trim();
    if (clean) {
      const check = validateUpiVpa(clean);
      if (!check.valid) throw ApiError.badRequest(check.message);
      nextProfile.onlinePayment.upiId = check.normalizedVpa;
      nextTableQr.onlinePayment.upiId = check.normalizedVpa;
    }
  }

  _validateChannelForSave('profile', nextProfile);
  _validateChannelForSave('table_qr', nextTableQr);

  const rawUpiList = Array.isArray(payload.upiOptions)
    ? payload.upiOptions
    : existing.upiOptions;
  const cleanedOptions = [];
  for (const candidate of [
    ...rawUpiList,
    nextProfile.onlinePayment.upiId,
    nextTableQr.onlinePayment.upiId,
  ]) {
    const clean = String(candidate || '').trim().toLowerCase();
    if (clean && UPI_VPA_REGEX.test(clean) && !cleanedOptions.includes(clean)) {
      cleanedOptions.push(clean);
    }
  }

  const paymentSettings = {
    configured: true,
    activeScope,
    upiOptions: cleanedOptions,
    channels: {
      profile: nextProfile,
      table_qr: nextTableQr,
    },
  };

  const primaryUpiId =
    nextProfile.onlinePayment.upiId ||
    nextTableQr.onlinePayment.upiId ||
    String(business?.orderSettings?.upiId || '').trim();

  const existingLegacy = business?.orderSettings?.paymentMethods || {};
  const legacyPaymentMethods = {
    cash: Boolean(nextProfile.payAtStore.enabled || nextProfile.cod.enabled || existingLegacy.cash),
    upi: Boolean(
      (nextProfile.onlinePayment.enabled && nextProfile.onlinePayment.acceptedMethods.upi) ||
      nextTableQr.onlinePayment.enabled
    ),
    card: Boolean(
      (nextProfile.onlinePayment.enabled && nextProfile.onlinePayment.acceptedMethods.cards) ||
      existingLegacy.card
    ),
  };

  return {
    paymentSettings,
    primaryUpiId,
    legacyPaymentMethods,
  };
}

function _mapMethodToValueAndGroup(rawMethod) {
  const clean = String(rawMethod || '').trim().toLowerCase();
  if (!clean) return { methodGroup: null, normalizedValue: '' };
  if (
    clean === 'pay_at_store' ||
    clean.includes('pay at store') ||
    clean.includes('pay at counter') ||
    clean.includes('outlet')
  ) {
    return { methodGroup: 'pay_at_store', normalizedValue: clean.includes('counter') ? 'Pay at Counter / Table' : 'Pay at Store' };
  }
  if (clean === 'cod' || clean.includes('cash on delivery') || clean === 'cash') {
    return { methodGroup: 'cod', normalizedValue: 'Cash on Delivery' };
  }
  if (
    clean === 'online_payment' ||
    clean.includes('online') ||
    clean.includes('upi') ||
    clean.includes('card') ||
    clean.includes('net banking') ||
    clean.includes('netbanking') ||
    clean.includes('wallet') ||
    clean.includes('razorpay')
  ) {
    const val = clean.includes('card')
      ? 'Credit / Debit Card'
      : clean.includes('net')
        ? 'Net Banking'
        : clean.includes('wallet')
          ? 'Wallets'
          : 'UPI';
    return { methodGroup: 'online_payment', normalizedValue: val };
  }
  return { methodGroup: null, normalizedValue: rawMethod };
}

/**
 * Deterministic payment options, COD limit/surcharge, and checkout eligibility engine.
 */
function resolveCheckoutPaymentOptions(
  business,
  { channel = 'profile', orderType = 'delivery', subtotal = 0, requestedMethod = null } = {}
) {
  const ps = normalizePaymentSettings(business);
  const channelKey = normalizeChannelKey(channel);
  const isTable = channelKey === 'table_qr' || String(orderType || '').toLowerCase().includes('dine');
  const effectiveChannelKey = isTable ? 'table_qr' : 'profile';
  const cfg = ps.channels[effectiveChannelKey];
  const orderSubtotal = Math.max(0, roundCurrency(toFiniteNumber(subtotal, 0)));

  const allConfiguredOptions = [];
  const onlineSubMethods = [];

  if (cfg.payAtStore.enabled) {
    allConfiguredOptions.push({
      id: 'pay_at_store',
      group: 'pay_at_store',
      value: isTable ? 'Pay at Counter / Table' : 'Pay at Store',
      title: isTable ? 'Pay at Counter' : 'Pay at Store',
      subtitle: 'Pay directly at the outlet (Cash, Card, UPI)',
      eligible: true,
      codCharge: 0,
      ineligibleReason: null,
    });
  }

  if (cfg.onlinePayment.enabled) {
    const acc = cfg.onlinePayment.acceptedMethods;
    const upiVpa = cfg.onlinePayment.upiId || String(business?.orderSettings?.upiId || '').trim();
    if (acc.upi) {
      const opt = {
        id: 'upi',
        group: 'online_payment',
        value: 'UPI',
        title: 'UPI (Google Pay, PhonePe, etc.)',
        subtitle: upiVpa ? `Instant UPI payment (${upiVpa})` : 'Pay directly via UPI apps',
        upiId: upiVpa,
        gatewayType: cfg.onlinePayment.gatewayType,
        eligible: true,
        codCharge: 0,
        ineligibleReason: null,
      };
      allConfiguredOptions.push(opt);
      onlineSubMethods.push(opt);
    }
    if (acc.cards) {
      const opt = {
        id: 'cards',
        group: 'online_payment',
        value: 'Credit / Debit Card',
        title: 'Credit / Debit Card',
        subtitle: 'Visa, MasterCard, RuPay',
        gatewayType: cfg.onlinePayment.gatewayType,
        eligible: true,
        codCharge: 0,
        ineligibleReason: null,
      };
      allConfiguredOptions.push(opt);
      onlineSubMethods.push(opt);
    }
    if (acc.netBanking) {
      const opt = {
        id: 'net_banking',
        group: 'online_payment',
        value: 'Net Banking',
        title: 'Net Banking',
        subtitle: 'Pay securely via internet banking',
        gatewayType: cfg.onlinePayment.gatewayType,
        eligible: true,
        codCharge: 0,
        ineligibleReason: null,
      };
      allConfiguredOptions.push(opt);
      onlineSubMethods.push(opt);
    }
    if (acc.wallets) {
      const opt = {
        id: 'wallets',
        group: 'online_payment',
        value: 'Wallets',
        title: 'Wallets',
        subtitle: 'Paytm, Amazon Pay, PhonePe Wallet',
        gatewayType: cfg.onlinePayment.gatewayType,
        eligible: true,
        codCharge: 0,
        ineligibleReason: null,
      };
      allConfiguredOptions.push(opt);
      onlineSubMethods.push(opt);
    }
  }

  const codChargeIfSelected =
    cfg.cod.enabled && cfg.cod.applyCharges && cfg.cod.chargeAmount > 0
      ? roundCurrency(cfg.cod.chargeAmount)
      : 0;
  const codPaymentMode =
    cfg.cod.paymentMode === 'partial' ? 'partial' : 'full';
  const minOnlineType =
    cfg.cod.minOnlinePaymentType === 'fixed' ? 'fixed' : 'percent';
  const minOnlineVal = Math.max(0, roundCurrency(cfg.cod.minOnlinePaymentValue || 0));
  const codPayableTotal = roundCurrency(orderSubtotal + codChargeIfSelected);
  let advanceOnlineAmount = 0;
  let remainingCodAmount = codPayableTotal;

  if (cfg.cod.enabled && codPaymentMode === 'partial' && minOnlineVal > 0 && codPayableTotal > 0) {
    const rawAdvance =
      minOnlineType === 'percent'
        ? (codPayableTotal * Math.min(100, minOnlineVal)) / 100
        : Math.min(codPayableTotal, minOnlineVal);
    advanceOnlineAmount = roundCurrency(Math.max(0, Math.min(codPayableTotal, rawAdvance)));
    remainingCodAmount = roundCurrency(Math.max(0, codPayableTotal - advanceOnlineAmount));
  }

  const limitBasis = codPaymentMode === 'partial' ? remainingCodAmount : orderSubtotal;
  const codWithinLimit = cfg.cod.limit <= 0 || limitBasis <= cfg.cod.limit;

  if (cfg.cod.enabled) {
    let codSubtitle = codChargeIfSelected > 0
      ? `Pay on delivery (+₹${codChargeIfSelected} COD fee)`
      : 'Pay when you receive your order';
    if (codPaymentMode === 'partial' && advanceOnlineAmount > 0) {
      const advLabel = minOnlineType === 'percent'
        ? `${minOnlineVal}% (₹${advanceOnlineAmount})`
        : `₹${advanceOnlineAmount}`;
      codSubtitle = `Pay ${advLabel} online now • ₹${remainingCodAmount} on delivery`;
    }

    allConfiguredOptions.push({
      id: 'cod',
      group: 'cod',
      value: 'Cash on Delivery',
      title: 'Cash on Delivery',
      subtitle: codSubtitle,
      eligible: codWithinLimit,
      codLimit: cfg.cod.limit,
      codCharge: codChargeIfSelected,
      codPaymentMode,
      minOnlinePaymentType: minOnlineType,
      minOnlinePaymentValue: minOnlineVal,
      advanceOnlineAmount,
      remainingCodAmount,
      ineligibleReason: codWithinLimit
        ? null
        : `Cash on Delivery is limited to orders up to ₹${cfg.cod.limit}.`,
    });
  }

  let availableOptions = allConfiguredOptions;
  if (cfg.showOptionsMode === 'selected_only') {
    const filtered = allConfiguredOptions.filter(
      (o) => o.group === cfg.defaultMethod
    );
    if (filtered.length > 0) {
      availableOptions = filtered;
    }
  }

  const firstEligibleDefault =
    availableOptions.find((o) => o.group === cfg.defaultMethod && o.eligible) ||
    availableOptions.find((o) => o.eligible) ||
    availableOptions[0] ||
    null;

  let selectedMethodValid = true;
  let selectedMethodError = null;
  let effectiveCodCharge = 0;
  let selectedCodMode = '';
  let effectiveAdvanceOnline = 0;
  let effectiveRemainingCod = 0;

  if (requestedMethod !== null && requestedMethod !== undefined && String(requestedMethod).trim() !== '') {
    const mapped = _mapMethodToValueAndGroup(requestedMethod);
    const matching = availableOptions.find(
      (o) => o.value.toLowerCase() === mapped.normalizedValue.toLowerCase() || o.group === mapped.methodGroup
    );
    if (!matching) {
      selectedMethodValid = false;
      selectedMethodError = 'Selected payment method is not enabled for this ordering channel.';
    } else if (!matching.eligible) {
      selectedMethodValid = false;
      selectedMethodError = matching.ineligibleReason || 'Selected payment method is not eligible for this order.';
    } else if (matching.group === 'cod') {
      effectiveCodCharge = matching.codCharge || 0;
      selectedCodMode = codPaymentMode;
      effectiveAdvanceOnline = advanceOnlineAmount;
      effectiveRemainingCod = remainingCodAmount;
    }
  } else if (firstEligibleDefault?.group === 'cod') {
    effectiveCodCharge = firstEligibleDefault.codCharge || 0;
    selectedCodMode = codPaymentMode;
    effectiveAdvanceOnline = advanceOnlineAmount;
    effectiveRemainingCod = remainingCodAmount;
  }

  return {
    configured: ps.configured,
    channel: effectiveChannelKey,
    showOptionsMode: cfg.showOptionsMode,
    defaultMethod: cfg.defaultMethod,
    defaultMethodValue: firstEligibleDefault?.value || (isTable ? 'Pay at Counter / Table' : 'UPI'),
    upiId: cfg.onlinePayment.upiId || ps.upiOptions[0] || '',
    gatewayType: cfg.onlinePayment.gatewayType,
    codLimit: cfg.cod.limit,
    applyCodCharges: cfg.cod.applyCharges,
    codChargeIfSelected,
    effectiveCodCharge,
    codPaymentMode: selectedCodMode || codPaymentMode,
    minOnlinePaymentType: minOnlineType,
    minOnlinePaymentValue: minOnlineVal,
    advanceOnlineAmount: effectiveAdvanceOnline,
    remainingCodAmount: effectiveRemainingCod,
    finalTotal: roundCurrency(orderSubtotal + effectiveCodCharge),
    availableOptions,
    onlineSubMethods,
    selectedMethodValid,
    selectedMethodError,
  };
}

/**
 * Validates payment selection and COD surcharge during Storefront / Table QR order placement.
 * When paymentSettings.configured is false, preserves permissive legacy behavior.
 */
function validateOrderPaymentForStorefront(
  business,
  { isDineIn = false, orderType = 'delivery', subtotal = 0, paymentMethod = '' } = {}
) {
  const ps = normalizePaymentSettings(business);
  if (!ps.configured) {
    return {
      enforced: false,
      allowed: true,
      channel: isDineIn ? 'table_qr' : 'profile',
      normalizedMethod: isDineIn
        ? (String(paymentMethod || '').trim() || 'Pay at Counter / Table')
        : (String(paymentMethod || '').trim() || 'UPI'),
      codCharge: 0,
      codPaymentMode: '',
      advanceOnlineAmount: 0,
      remainingCodAmount: 0,
      errorMessage: null,
    };
  }

  const channel = isDineIn ? 'table_qr' : 'profile';
  const requested = String(paymentMethod || '').trim();
  const resolution = resolveCheckoutPaymentOptions(business, {
    channel,
    orderType,
    subtotal,
    requestedMethod: requested || null,
  });

  if (requested && !resolution.selectedMethodValid) {
    return {
      enforced: true,
      allowed: false,
      channel,
      normalizedMethod: requested,
      codCharge: 0,
      codPaymentMode: '',
      advanceOnlineAmount: 0,
      remainingCodAmount: 0,
      errorMessage: resolution.selectedMethodError,
    };
  }

  if (!resolution.availableOptions.some((o) => o.eligible)) {
    const blockedReason =
      resolution.availableOptions[0]?.ineligibleReason ||
      'No payment method is currently available for this order.';
    return {
      enforced: true,
      allowed: false,
      channel,
      normalizedMethod: requested || resolution.defaultMethodValue,
      codCharge: 0,
      codPaymentMode: '',
      advanceOnlineAmount: 0,
      remainingCodAmount: 0,
      errorMessage: blockedReason,
    };
  }

  const chosenValue = requested || resolution.defaultMethodValue;
  const chosenMapped = _mapMethodToValueAndGroup(chosenValue);
  const isCodOrder = chosenMapped.methodGroup === 'cod';
  return {
    enforced: true,
    allowed: true,
    channel,
    normalizedMethod: chosenValue,
    codCharge: resolution.effectiveCodCharge,
    codPaymentMode: isCodOrder ? resolution.codPaymentMode : '',
    advanceOnlineAmount: isCodOrder ? resolution.advanceOnlineAmount : 0,
    remainingCodAmount: isCodOrder ? resolution.remainingCodAmount : 0,
    errorMessage: null,
  };
}

module.exports = {
  CHANNEL_KEYS,
  METHOD_KEYS,
  SHOW_OPTION_MODES,
  GATEWAY_TYPES,
  COD_PAYMENT_MODES,
  MIN_ONLINE_PAYMENT_TYPES,
  normalizeChannelKey,
  validateUpiVpa,
  normalizePaymentSettings,
  validateAndNormalizePaymentPayload,
  resolveCheckoutPaymentOptions,
  validateOrderPaymentForStorefront,
};
