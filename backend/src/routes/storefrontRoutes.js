const express = require('express');
const storefrontController = require('../controllers/storefrontController');

const router = express.Router();
const customerAuth = require('../services/storefrontCustomerAuthService');
const ApiResponse = require('../utils/ApiResponse');
const rateLimit = require('express-rate-limit');
const otpLimit = rateLimit({ windowMs: 15 * 60 * 1000, max: 100, standardHeaders: true, legacyHeaders: false });
router.post('/:slug/customer/send-otp', otpLimit, async (req, res, next) => {
  try { return ApiResponse.success(res, await customerAuth.send(req.params.slug, req.body)); } catch (e) { next(e); }
});
router.post('/:slug/customer/verify-otp', otpLimit, async (req, res, next) => {
  try { res.set('Cache-Control', 'no-store'); return ApiResponse.success(res, await customerAuth.verify(req.params.slug, req.body)); } catch (e) { next(e); }
});
for (const action of ['me', 'orders']) router.get(`/:slug/customer/${action}`, async (req, res, next) => {
  try { res.set('Cache-Control', 'no-store'); return ApiResponse.success(res, await customerAuth[action](req.params.slug, req.get('x-storefront-session'))); } catch (e) { next(e); }
});

const upiCheckout = require('../services/storefrontUpiCheckout');
const paymentLimit = rateLimit({ windowMs: 60000, max: 90, standardHeaders: true, legacyHeaders: false });
router.post('/paytm/callback', async (req, res, next) => {
  try {
    await upiCheckout.callback(req.body);
    res.sendStatus(200);
  } catch (err) { next(err); }
});
router.post('/:slug/upi-checkout', paymentLimit, async (req, res, next) => {
  try {
    res.set('Cache-Control', 'no-store');
    const reqOrigin = req.get('host') ? `${req.protocol}://${req.get('host')}` : '';
    return ApiResponse.success(
      res,
      await upiCheckout.start(req.params.slug, req.get('x-storefront-session'), req.body, { reqOrigin })
    );
  } catch (err) { next(err); }
});
router.post('/:slug/upi-checkout/:id/verify', paymentLimit, async (req, res, next) => {
  try {
    res.set('Cache-Control', 'no-store');
    const checkoutToken = req.get('x-checkout-token') || req.body?.checkoutToken || '';
    return ApiResponse.success(
      res,
      await upiCheckout.check(req.params.slug, req.get('x-storefront-session'), req.params.id, checkoutToken)
    );
  } catch (err) { next(err); }
});

// Public storefront routes (no auth required so customers can browse & order)
const Coupon = require('../models/Coupon');
const Campaign = require('../models/Campaign');
router.get('/:businessId/coupons', async (req, res, next) => {
  try {
    const { businessId } = req.params;
    if (!/^[a-f\d]{24}$/i.test(businessId)) return ApiResponse.success(res, []);
    const visible = await Campaign.find({ businessId, 'couponSettings.displayCouponInProfile': true }).distinct('_id');
    const now = new Date();
    const coupons = await Coupon.find({
      businessId,
      isActive: true,
      showInProfile: { $ne: false },
      campaignId: { $in: [null, ...visible] },
      $and: [
        { $or: [{ startDate: null }, { startDate: { $lte: now } }] },
        { $or: [{ endDate: null }, { endDate: { $gte: new Date(now.getFullYear(), now.getMonth(), now.getDate(), 0, 0, 0) } }] },
      ],
    })
      .select(
        'code title description discountType rewardScope discountValue minCartAmount maxDiscountAmount ' +
        'isActive startDate endDate showInProfile displayPosition allowOnlineOrders allowTableQrOrders ' +
        'freeGiftProductId freeGiftProductName freeGiftProductPrice giftQuantity buyProductId buyProductName ' +
        'buyQuantity bogoDiscountPercent promoMode customRuleMode tieredRules priority'
      )
      .sort({ priority: -1, createdAt: -1 })
      .limit(100)
      .lean();
    return ApiResponse.success(res, coupons);
  } catch (error) { next(error); }
});
router.post('/:businessId/coupon-quote', async (req, res, next) => {
  try {
    if (!/^[a-f\d]{24}$/i.test(req.params.businessId)) throw require('../utils/ApiError').badRequest('Invalid restaurant.');
    const { code, subtotal, orderType, channel, cartItems, customerPhone } = req.body;
    if (typeof code !== 'string' || !Array.isArray(cartItems) || cartItems.length > 500) {
      throw require('../utils/ApiError').badRequest('Invalid coupon request.');
    }
    const resolvedChannel = channel || (String(orderType || '').toLowerCase().includes('dine') ? 'table_qr' : 'online');
    const result = await require('../services/couponService').validateCoupon(req.params.businessId, {
      code, subtotal, orderType, channel: resolvedChannel, cartItems, customerPhone,
    });
    const fallback = !result.valid && ['WELCOME50','CHEF20','FESTIVE100'].includes(code.toUpperCase()) &&
      !await Coupon.exists({ businessId: req.params.businessId, code: code.toUpperCase() }) &&
      !await Campaign.exists({ businessId: req.params.businessId, 'couponSettings.couponCode': code.toUpperCase() });
    return ApiResponse.success(res, {
      valid: result.valid,
      allowDefaultOffer: fallback,
      message: result.message,
      discountAmount: result.discountAmount,
      code: result.coupon?.code,
      freeGiftName: result.freeGiftName,
      freeGiftQty: result.freeGiftQty,
    });
  } catch (error) { next(error); }
});
router.get('/:slug', (req, res, next) => storefrontController.getStorefront(req, res, next));
router.post('/:slug/delivery-quote', (req, res, next) => storefrontController.getDeliveryQuote(req, res, next));
router.post('/:slug/payment-quote', (req, res, next) => storefrontController.getPaymentQuote(req, res, next));
router.post('/:slug/order', (req, res, next) => storefrontController.createStorefrontOrder(req, res, next));
router.get('/:slug/order/:orderId/status', (req, res, next) => storefrontController.getOrderStatus(req, res, next));

module.exports = router;
