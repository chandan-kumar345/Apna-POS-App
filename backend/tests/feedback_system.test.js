const mongoose = require('mongoose');
const request = require('supertest');
const app = require('../src/app');
const User = require('../src/models/User');
const Business = require('../src/models/Business');
const Order = require('../src/models/Order');
const Coupon = require('../src/models/Coupon');
const FeedbackCampaign = require('../src/models/FeedbackCampaign');
const FeedbackDispatch = require('../src/models/FeedbackDispatch');
const FeedbackResponse = require('../src/models/FeedbackResponse');
const feedbackService = require('../src/services/feedbackService');
const orderService = require('../src/services/orderService');
const whatsappService = require('../src/services/whatsappService');
const tokenService = require('../src/services/tokenService');
require('./setup');

const oid = () => new mongoose.Types.ObjectId();

describe('Customer Feedback End-to-End Flow, Utility WhatsApp & API', () => {
  let businessId;
  let owner;
  let authToken;

  beforeEach(async () => {
    businessId = oid();
    owner = await User.create({
      businessId,
      email: 'feedback.owner@example.test',
      passwordHash: 'test-hash',
      role: 'owner',
    });
    await Business.create({
      _id: businessId,
      ownerId: owner._id,
      name: 'Pizza Da Dabha',
      profile: {
        companyName: 'Pizza Da Dabha',
        currencySymbol: '₹',
      },
      isSubscription: true,
      subscriptionExpiresAt: new Date(Date.now() + 864000000),
    });
    authToken = tokenService.generateAccessToken(owner);
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('Utility benefit summary explicitly includes feedback reward and Google Review bonus amounts', () => {
    const onlyReward = {
      reward: { enabled: true, rewardType: 'flat_discount', discountValue: 25 },
      googleReview: { enabled: false },
      googleReviewBonus: { enabled: false },
    };
    expect(feedbackService.buildRewardBenefitSummary(onlyReward, '₹')).toBe('₹25 off');

    const withGoogleBonus = {
      reward: { enabled: true, rewardType: 'flat_discount', discountValue: 25 },
      googleReview: { enabled: true },
      googleReviewBonus: { enabled: true, rewardType: 'flat_discount', discountValue: 20 },
    };
    expect(feedbackService.buildRewardBenefitSummary(withGoogleBonus, '₹')).toBe(
      '₹25 off + ₹20 off Google Review Bonus'
    );
  });

  test('Full lifecycle: campaign activation -> Apna POSS UTILITY template -> POS billing dispatch -> Web submit -> Coupon + Google Bonus -> Analytics & CSV', async () => {
    const waSpy = jest.spyOn(whatsappService, 'sendFeedbackUtilityMessage');

    // 1. Create & activate campaign via REST API
    const createRes = await request(app)
      .post('/api/v1/feedback/campaigns')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        campaignName: 'Dine-in Feedback',
        isActive: true,
        branding: {
          themeColorHex: '#0A66FF',
          textColorHex: '#0D172A',
          reviewStyle: 'stars',
          bannerHeadline: 'Share Your Experience',
        },
        categories: ['Service', 'Food'],
        discoveryOptions: ['Social Platform', 'Internet Search'],
        reward: {
          enabled: true,
          rewardType: 'flat_discount',
          discountValue: 25,
          minSpendEnabled: true,
          minSpendAmount: 500,
        },
        schedule: { mode: 'instant', delayValue: 1, delayUnit: 'hours' },
        whatsappChannel: {
          channelType: 'softcode_shared',
          headerName: 'Apna POSS',
        },
        googleReview: {
          enabled: true,
          businessSearchQuery: 'Pizza Da Dabha',
          reviewUrl: 'https://g.page/r/PizzaDaDabha/review',
        },
        googleReviewBonus: {
          enabled: true,
          rewardType: 'percentage',
          discountValue: 10,
        },
      });

    expect(createRes.status).toBe(201);
    const campaign = createRes.body.data.campaign;
    expect(campaign.whatsappChannel.headerName).toBe('Apna POSS');
    expect(campaign.whatsappChannel.templateName).toBe('apna_pos_order_feedback_utility');
    expect(campaign.whatsappChannel.templateStatus).toBe('APPROVED');

    // 2. Check UTILITY template approval endpoint on Apna POSS header
    const tplRes = await request(app)
      .post('/api/v1/feedback/whatsapp-template/submit')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ channelType: 'softcode_shared' });

    expect(tplRes.status).toBe(200);
    expect(tplRes.body.data.category).toBe('UTILITY');
    expect(tplRes.body.data.name).toBe('apna_pos_order_feedback_utility');
    expect(tplRes.body.data.headerName).toBe('Apna POSS');

    // 3. Complete POS billing -> automatic WhatsApp UTILITY feedback dispatch
    const billedOrder = await Order.create({
      businessId,
      orderNumber: 'ORD-5001',
      customerName: 'Rahul Sharma',
      customerPhone: '9876543210',
      orderType: 'dineIn',
      subtotal: 650,
      totalAmount: 650,
      status: 'completed',
      paymentStatus: 'paid',
      isPaid: true,
      items: [{ name: 'Margherita', price: 650, quantity: 1 }],
    });

    const firstTrigger = await feedbackService.triggerPostBillingFeedback(
      businessId,
      billedOrder
    );
    expect(firstTrigger.triggered).toBe(true);
    expect(firstTrigger.mode).toBe('instant');
    expect(waSpy).toHaveBeenCalledTimes(1);
    expect(waSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        to: '919876543210',
        customerName: 'Rahul Sharma',
        businessName: 'Pizza Da Dabha',
        rewardBenefitText: '₹25 off + 10% off Google Review Bonus',
        templateName: 'apna_pos_order_feedback_utility',
      })
    );

    // Idempotency guard: duplicate trigger for same order must NOT resend
    const secondTrigger = await feedbackService.triggerPostBillingFeedback(
      businessId,
      billedOrder
    );
    expect(secondTrigger.triggered).toBe(false);
    expect(secondTrigger.reason).toBe('ALREADY_DISPATCHED_FOR_BILL');
    expect(waSpy).toHaveBeenCalledTimes(1);

    const dispatchToken = firstTrigger.dispatch.token;

    // 4. Customer opens Public Web Feedback Form (no auth header)
    const pubRes = await request(app).get(`/api/v1/feedback/public/${dispatchToken}`);
    expect(pubRes.status).toBe(200);
    expect(pubRes.body.data.restaurantName).toBe('Pizza Da Dabha');
    expect(pubRes.body.data.alreadySubmitted).toBe(false);

    // 5. Customer submits feedback -> coupon issued + sentiment analyzed
    const submitRes = await request(app)
      .post(`/api/v1/feedback/public/${dispatchToken}/submit`)
      .send({
        rating: 5,
        reviewStyle: 'stars',
        questionResponses: [
          { questionId: 'q_staff', questionText: 'Staff Assistance', score: 5 },
          { questionId: 'q_quality', questionText: 'Overall Quality', score: 5 },
        ],
        selectedCategories: ['Service', 'Food'],
        discoverySource: 'Social Platform',
        comment: 'Great food and quick service! Loved the ambience.',
      });

    expect(submitRes.status).toBe(200);
    expect(submitRes.body.data.alreadySubmitted).toBe(false);
    expect(submitRes.body.data.response.sentiment).toBe('Positive');
    expect(submitRes.body.data.rewardCoupon.issued).toBe(true);
    const fbCouponCode = submitRes.body.data.rewardCoupon.couponCode;
    expect(fbCouponCode).toMatch(/^FB-/);

    const couponInDb = await Coupon.findOne({ businessId, code: fbCouponCode }).lean();
    expect(couponInDb).toBeTruthy();
    expect(couponInDb.discountValue).toBe(25);
    expect(couponInDb.minCartAmount).toBe(500);
    expect(couponInDb.showInProfile).toBe(false);
    expect(couponInDb.feedbackOnly).toBe(true);
    expect(couponInDb.rewardSource).toBe('feedback');
    expect(couponInDb.totalUsageLimit).toBe(1);

    // 6. Customer claims Google Review Bonus (idempotent)
    const claimRes = await request(app).post(
      `/api/v1/feedback/public/${dispatchToken}/google-claim`
    );
    expect(claimRes.status).toBe(200);
    expect(claimRes.body.data.bonusCoupon.issued).toBe(true);
    const grCouponCode = claimRes.body.data.bonusCoupon.couponCode;
    expect(grCouponCode).toMatch(/^GR-/);

    const grCouponInDb = await Coupon.findOne({ businessId, code: grCouponCode }).lean();
    expect(grCouponInDb).toBeTruthy();
    expect(grCouponInDb.showInProfile).toBe(false);
    expect(grCouponInDb.feedbackOnly).toBe(true);
    expect(grCouponInDb.rewardSource).toBe('google_review');

    // Feedback & review reward coupons NEVER appear in public storefront coupon listings
    const storefrontCouponsRes = await request(app).get(
      `/api/v1/storefront/${businessId}/coupons`
    );
    expect(storefrontCouponsRes.status).toBe(200);
    const publicCodes = (storefrontCouponsRes.body.data || []).map((c) => c.code);
    expect(publicCodes).not.toContain(fbCouponCode);
    expect(publicCodes).not.toContain(grCouponCode);

    // Another customer's phone cannot redeem a feedback-exclusive coupon
    const wrongPhoneValidate = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        code: fbCouponCode,
        subtotal: 650,
        customerPhone: '9999999999',
      });
    expect(wrongPhoneValidate.body.data.valid).toBe(false);

    const eligiblePhoneValidate = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        code: fbCouponCode,
        subtotal: 650,
        customerPhone: '9876543210',
      });
    expect(eligiblePhoneValidate.body.data.valid).toBe(true);

    const claimAgain = await request(app).post(
      `/api/v1/feedback/public/${dispatchToken}/google-claim`
    );
    expect(claimAgain.body.data.alreadyClaimed).toBe(true);

    // 7. Verify Webhook delivery / read tracking + Analytics endpoints
    await feedbackService.processWebhookStatusUpdate({
      messageId: firstTrigger.dispatch.whatsappMessageId,
      status: 'delivered',
    });

    const perfRes = await request(app)
      .get('/api/v1/feedback/performance?range=7d')
      .set('Authorization', `Bearer ${authToken}`);
    expect(perfRes.status).toBe(200);
    expect(perfRes.body.data.kpis.sent).toBe(1);
    expect(perfRes.body.data.kpis.responses).toBe(1);
    expect(perfRes.body.data.kpis.responseRate).toBe(100);
    expect(perfRes.body.data.kpis.rewardGiven).toBeGreaterThanOrEqual(25);
    expect(perfRes.body.data.trend.length).toBe(7);

    const sumRes = await request(app)
      .get('/api/v1/feedback/summary')
      .set('Authorization', `Bearer ${authToken}`);
    expect(sumRes.status).toBe(200);
    expect(sumRes.body.data.totalResponses).toBe(1);
    expect(sumRes.body.data.positivePct).toBe(100);
    expect(sumRes.body.data.categoryRatings.length).toBeGreaterThan(0);

    const listRes = await request(app)
      .get('/api/v1/feedback/responses?sentiment=positive')
      .set('Authorization', `Bearer ${authToken}`);
    expect(listRes.status).toBe(200);
    expect(listRes.body.data.items.length).toBe(1);

    const csvRes = await request(app)
      .get('/api/v1/feedback/export')
      .set('Authorization', `Bearer ${authToken}`);
    expect(csvRes.status).toBe(200);
    expect(csvRes.text).toContain('Rahul Sharma');
    expect(csvRes.text).toContain(fbCouponCode);
  });

  test('Scheduled delay queues feedback dispatch on billing and Cron worker dispatches when due', async () => {
    await FeedbackCampaign.create({
      businessId,
      campaignName: 'Delayed Delivery Review',
      isActive: true,
      status: 'active',
      reward: { enabled: true, rewardType: 'percentage', discountValue: 15 },
      schedule: { mode: 'scheduled', delayValue: 2, delayUnit: 'hours' },
      whatsappChannel: { channelType: 'softcode_shared', headerName: 'Apna POSS' },
    });

    const waSpy = jest.spyOn(whatsappService, 'sendFeedbackUtilityMessage');

    const res = await orderService.generatePosOrder(businessId.toString(), {
      customerName: 'Priya Mehta',
      customerPhone: '9123456789',
      orderType: 'delivery',
      status: 'completed',
      isPaid: true,
      paymentStatus: 'paid',
      paymentMethod: 'upi',
      items: [{ name: 'Pasta', price: 300, quantity: 1 }],
      totalAmount: 300,
    });
    expect(res.order.status).toBe('completed');

    // Wait briefly for non-blocking post-billing hook promise
    await new Promise((r) => setTimeout(r, 150));

    const queued = await FeedbackDispatch.findOne({ businessId }).lean();
    expect(queued).toBeTruthy();
    expect(queued.status).toBe('queued');
    expect(waSpy).not.toHaveBeenCalled();

    // Advance clock past 2-hour delay and run worker
    const future = new Date(Date.now() + 3 * 3600 * 1000);
    const workerRes = await feedbackService.processDueFeedbackDispatches(future);
    expect(workerRes.processed).toBe(1);
    expect(workerRes.sent).toBe(1);
    expect(waSpy).toHaveBeenCalledTimes(1);
  });
});
