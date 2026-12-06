const crypto = require('crypto');
const Checkout = require('../models/StorefrontUpiCheckout');
const Account = require('../models/StorefrontUpiAccount');
const Order = require('../models/Order');
const env = require('../config/env');
const paytm = require('./storefrontPaytm');
const razorpayService = require('./razorpayService');
const auth = require('./storefrontCustomerAuthService');
const { resolveCheckoutPaymentOptions, validateUpiVpa } = require('./paymentSettingsService');
const { orderReceipt, notifyMerchant } = require('./storefrontOrderReceipt');
const { quote } = require('./storefrontUpiQuote');
const ApiError = require('../utils/ApiError');

const reference = (checkout) => 'SF' + checkout._id;
const paid = (order) => ({ status: 'paid', receipt: orderReceipt(order) });
const unavailable = () =>
  ApiError.conflict(
    'Verified UPI is unavailable for this restaurant. Connect Paytm Business or Razorpay in Payment Settings, or choose another payment method.'
  );

function checkoutTokenFor(checkout) {
  const secret = String(process.env.JWT_ACCESS_SECRET || env.JWT_ACCESS_SECRET || 'apna-pos-storefront-upi-key');
  return crypto
    .createHmac('sha256', `sf-checkout:${secret}`)
    .update(`${checkout._id}:${checkout.businessId}:${checkout.customerId}`)
    .digest('hex');
}

function isValidCheckoutToken(checkout, token) {
  if (typeof token !== 'string' || !/^[a-f0-9]{64}$/i.test(token.trim())) return false;
  const expected = checkoutTokenFor(checkout);
  try {
    return crypto.timingSafeEqual(Buffer.from(expected, 'hex'), Buffer.from(token.trim().toLowerCase(), 'hex'));
  } catch (_) {
    return false;
  }
}

async function findAccount(business, upiId) {
  const cleanUpi = String(upiId || '').trim().toLowerCase();
  if (!cleanUpi) return null;
  // Prefer exact UPI + active environment match, then any active Paytm account for this business & UPI (or latest active).
  const preferred = await Account.findOne({
    businessId: business._id,
    isActive: { $ne: false },
    environment: paytm.environment(),
    upiId: cleanUpi,
  })
    .sort({ updatedAt: -1 })
    .select('+encryptedKey');
  if (preferred) return preferred;

  const sameVpa = await Account.findOne({
    businessId: business._id,
    isActive: { $ne: false },
    upiId: cleanUpi,
  })
    .sort({ updatedAt: -1 })
    .select('+encryptedKey');
  if (sameVpa) return sameVpa;

  return Account.findOne({
    businessId: business._id,
    isActive: { $ne: false },
  })
    .sort({ updatedAt: -1 })
    .select('+encryptedKey');
}

async function resolveActiveGateway(business, upiOption) {
  const vendorUpi = upiOption?.upiId || '';
  const paytmAccount = await findAccount(business, vendorUpi);
  const gatewayType = String(upiOption?.gatewayType || 'upi').toLowerCase();

  if (gatewayType === 'razorpay') {
    if (razorpayService.isConfigured()) {
      return { gateway: 'razorpay', account: null, vendorUpi };
    }
    if (paytmAccount) {
      return { gateway: 'paytm', account: paytmAccount, vendorUpi: vendorUpi || paytmAccount.upiId };
    }
    return null;
  }

  if (paytmAccount) {
    return { gateway: 'paytm', account: paytmAccount, vendorUpi: vendorUpi || paytmAccount.upiId };
  }
  if (razorpayService.isConfigured() && validateUpiVpa(vendorUpi).valid) {
    return { gateway: 'razorpay', account: null, vendorUpi };
  }
  return null;
}

async function ownerOrGuestCustomer(slug, token, payload = {}) {
  const business = await auth.business(slug);
  if (typeof token === 'string' && token.trim().length > 0) {
    const { customer } = await auth.authenticate(business._id, token.trim());
    return { business, customer };
  }
  const phone = auth.phoneNumber(payload.customerPhone || payload.phone);
  const customer = await auth.getCustomer(business._id, phone);
  const cleanName = String(payload.customerName || payload.name || '').trim().slice(0, 80);
  if (cleanName && (!customer.name || customer.name === 'Valued Customer')) {
    customer.name = cleanName;
    await customer.save().catch(() => {});
  }
  return { business, customer };
}

function checkoutView(checkout) {
  let gatewayVpa = checkout.vendorUpiId || '';
  try {
    if (checkout.paymentUri) {
      const parsed = new URL(checkout.paymentUri);
      gatewayVpa = parsed.searchParams.get('pa') || gatewayVpa;
    }
  } catch (_) {}
  return {
    status: 'pending',
    checkoutId: checkout.id,
    checkoutToken: checkoutTokenFor(checkout),
    gateway: checkout.gateway || 'paytm',
    amountPaise: checkout.amountPaise,
    upiId: checkout.vendorUpiId || gatewayVpa,
    gatewayVpa,
    paymentUri: checkout.paymentUri || '',
    qrImageUrl: checkout.qrImageUrl || '',
    expiresAt: checkout.expiresAt,
  };
}

async function start(slug, token, payload = {}, { reqOrigin = '' } = {}) {
  const { business, customer } = await ownerOrGuestCustomer(slug, token, payload);
  if (
    !/^[a-f0-9]{24,64}$/i.test(String(payload.idempotencyKey || '')) ||
    (payload.businessId && String(payload.businessId) !== business.id)
  ) {
    throw ApiError.badRequest('Invalid checkout reference.');
  }
  const id = crypto
    .createHash('sha256')
    .update([business.id, customer.id, payload.idempotencyKey].join(':'))
    .digest('hex')
    .slice(0, 24);
  const requestHash = crypto
    .createHash('sha256')
    .update(
      JSON.stringify([
        payload.orderType,
        payload.tableNumber || '',
        payload.items,
        payload.couponCode || '',
        payload.deliveryAddress || '',
        payload.latitude ?? null,
        payload.longitude ?? null,
        payload.notes || '',
        payload.totalAmount ?? null,
      ])
    )
    .digest('hex');

  const lookup = { _id: id, businessId: business._id, customerId: customer._id };
  const previous = await Checkout.findOne(lookup);
  if (previous) {
    if (previous.requestHash !== requestHash) {
      throw ApiError.conflict('This payment request belongs to a different cart.');
    }
    if (!previous.paymentUri) {
      if (Date.now() - previous.createdAt.valueOf() > 60000) {
        return { status: 'failed' };
      }
      throw ApiError.conflict('Preparing your payment. Please retry in a moment.');
    }
    const result = await verify(previous);
    if (result.status === 'pending') return checkoutView(previous);
    return { ...result, checkoutToken: checkoutTokenFor(previous) };
  }

  const rawType = String(payload.orderType || (payload.tableNumber ? 'dineIn' : 'delivery'))
    .toLowerCase()
    .replace(/[-_\s]/g, '');
  const isDineIn = rawType.includes('dine') || Boolean(payload.tableNumber);
  const channel = isDineIn ? 'table_qr' : 'profile';
  const orderType = isDineIn ? 'dineIn' : (rawType.includes('take') ? 'takeaway' : 'delivery');

  const options = resolveCheckoutPaymentOptions(business, { channel, orderType });
  const upi = options.availableOptions.find((option) => option.id === 'upi' && option.eligible);
  const activeGateway = upi ? await resolveActiveGateway(business, upi) : null;
  if (!activeGateway) throw unavailable();

  const draft = await quote(business, customer, payload);
  const order = new Order({ ...draft, _id: id, orderNumber: 'ONL-' + id.toUpperCase(), status: 'pending' });
  await order.validate();

  const checkout = new Checkout({
    ...lookup,
    accountId: activeGateway.account?._id,
    gateway: activeGateway.gateway,
    channel,
    vendorUpiId: activeGateway.vendorUpi || upi.upiId || '',
    customerPhone: customer.phone || '',
    requestHash,
    draft: order.toObject(),
    amountPaise: Math.round(order.totalAmount * 100),
    expiresAt: new Date(Date.now() + 15 * 60000),
  });
  try {
    await checkout.save();
  } catch (err) {
    if (err.code === 11000) throw ApiError.conflict('Preparing your payment. Please retry in a moment.');
    throw err;
  }

  try {
    if (activeGateway.gateway === 'paytm') {
      const linkResult = await paytm.createLink(
        activeGateway.account,
        paytm.unpackKey(activeGateway.account),
        reference(checkout),
        checkout.amountPaise,
        customer.id,
        { reqOrigin }
      );
      checkout.paymentUri = typeof linkResult === 'string' ? linkResult : linkResult.paymentUri;
      checkout.gatewayQrId = typeof linkResult === 'string' ? '' : (linkResult.gatewayQrId || '');
      checkout.qrImageUrl = typeof linkResult === 'string' ? '' : (linkResult.qrImageUrl || '');
    } else {
      const qr = await razorpayService.createDynamicUpiQr({
        businessId: business._id,
        orderNumber: order.orderNumber,
        amount: order.totalAmount,
        customerName: customer.name,
        customerPhone: customer.phone,
        notes: {
          storefrontCheckoutId: String(checkout._id),
          businessId: String(business._id),
          source: 'storefront_upi',
        },
      });
      if (!qr?.isDynamicGateway || !qr.qrIntentUrl) {
        throw unavailable();
      }
      checkout.paymentUri = qr.qrIntentUrl;
      checkout.gatewayQrId = qr.qrId || '';
      checkout.qrImageUrl = qr.qrImageUrl || '';
    }
  } catch (err) {
    await Checkout.deleteOne({ _id: checkout._id, businessId: business._id }).catch(() => {});
    throw new ApiError(err.statusCode || 502, err.message, 'UPI_START_FAILED');
  }
  await checkout.save();
  return checkoutView(checkout);
}

async function _finalizePaidOrder(checkout, verification) {
  const lookup = { _id: checkout._id, businessId: checkout.businessId };
  const totalRupees = Number((checkout.amountPaise / 100).toFixed(2));
  const gatewayLabel = checkout.gateway === 'razorpay' ? 'Razorpay UPI' : 'Paytm UPI';
  const order = new Order({
    ...checkout.draft,
    ...lookup,
    isPaid: true,
    paymentStatus: 'paid',
    paymentMethod: 'UPI',
    paymentMode: 'UPI',
    storefrontPaymentId: verification.transactionId,
    upiUtr: verification.bankTxnId || verification.transactionId || '',
    upiVpa: verification.vpa || checkout.vendorUpiId || '',
    ...(checkout.gateway === 'razorpay'
      ? {
          razorpayQrId: checkout.gatewayQrId || '',
          razorpayPaymentId: verification.transactionId || '',
        }
      : {}),
    paymentDetails: [
      {
        paymentType: 'UPI',
        paymentName: gatewayLabel,
        amount: checkout.draft?.totalAmount || totalRupees,
        paymentMethod: 'UPI',
      },
    ],
  });
  try {
    await order.save();
  } catch (err) {
    if (err.code === 11000) {
      const winner = await Order.findOne(lookup);
      if (winner) return paid(winner);
    }
    throw err;
  }
  notifyMerchant(order);
  return paid(order);
}

async function verify(checkout) {
  const lookup = { _id: checkout._id, businessId: checkout.businessId };
  const existing = await Order.findOne(lookup);
  if (existing) return paid(existing);
  if (!checkout.paymentUri) throw ApiError.conflict('Payment has not been initiated.');

  if (checkout.gateway === 'razorpay') {
    const result = await razorpayService.checkQrPaymentForCheckout(
      checkout.gatewayQrId,
      checkout.amountPaise
    );
    if (result.status === 'paid') {
      return _finalizePaidOrder(checkout, {
        transactionId: result.paymentId,
        bankTxnId: result.utr,
        vpa: result.vpa || checkout.vendorUpiId || '',
      });
    }
    return { status: Date.now() >= checkout.expiresAt ? 'expired' : (result.status || 'pending') };
  }

  const account = await Account.findOne({
    _id: checkout.accountId,
    businessId: checkout.businessId,
  }).select('+encryptedKey');
  if (!account) throw unavailable();

  const result = await paytm.status(account, reference(checkout), checkout.amountPaise);
  if (result.status === 'unpaid') return { status: Date.now() >= checkout.expiresAt ? 'expired' : 'pending' };
  if (result.status !== 'paid') return { status: result.status };

  return _finalizePaidOrder(checkout, result);
}

async function check(slug, token, id, checkoutToken = '') {
  const business = await auth.business(slug);
  const checkout = /^[a-f0-9]{24}$/i.test(String(id || '')) &&
    await Checkout.findOne({ _id: id, businessId: business._id });
  if (!checkout) throw ApiError.notFound('Payment request not found.');

  let authorized = isValidCheckoutToken(checkout, checkoutToken);
  if (!authorized && typeof token === 'string' && token.trim().length > 0) {
    const { customer } = await auth.authenticate(business._id, token.trim());
    authorized = String(customer._id) === String(checkout.customerId);
  }
  if (!authorized) {
    throw ApiError.unauthorized('Please sign in or use your active checkout session to verify payment.');
  }
  return verify(checkout);
}

async function callback(input = {}) {
  const id = /^SF([a-f0-9]{24})$/i.exec(String(input.ORDERID || ''))?.[1];
  const checkout = id && await Checkout.findById(id);
  if (!checkout) throw ApiError.notFound('Unknown payment reference.');
  const account = await Account.findOne({
    _id: checkout.accountId,
    businessId: checkout.businessId,
    mid: String(input.MID || ''),
  }).select('+encryptedKey');
  if (
    !account ||
    !Object.values(input).every((v) => typeof v === 'string') ||
    !paytm.verifiedSignature({ ...input }, paytm.unpackKey(account), input.CHECKSUMHASH)
  ) {
    throw ApiError.forbidden('Invalid payment callback.');
  }
  const result = await verify(checkout);
  if (input.STATUS === 'TXN_SUCCESS' && result.status !== 'paid') {
    throw new ApiError(503, 'Waiting for payment confirmation.');
  }
}

module.exports = { findAccount, start, check, callback, verify, checkoutTokenFor };
