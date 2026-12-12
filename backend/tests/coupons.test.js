const request = require('supertest');
const app = require('../src/app');
require('./setup');

describe('Coupons Management & Validation APIs (/api/v1/coupons)', () => {
  let token;
  let businessId;

  beforeEach(async () => {
    const res = await request(app)
      .post('/api/v1/auth/register')
      .send({
        email: `coupon_owner_${Date.now()}@example.com`,
        password: 'Password@123',
        restaurantName: 'Coupon Test Bistro',
      });

    token = res.body.data.accessToken;
    businessId = res.body.data.business.id || res.body.data.business._id;
    await require('../src/models/Business').updateOne({ ownerId: res.body.data.user.id }, {
      $set: { isSubscription: true, subscriptionExpiresAt: new Date(Date.now() + 86400000) },
    });
  });

  it('POST /api/v1/coupons - should create a new percentage coupon', async () => {
    const res = await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'WELCOME20',
        title: '20% Off Welcome Deal',
        discountType: 'percentage',
        discountValue: 20,
        minCartAmount: 200,
        maxDiscountAmount: 100,
        orderTypes: ['dineIn', 'takeaway', 'delivery'],
        showInProfile: true,
        displayPosition: 'top_banner',
        allowOnlineOrders: true,
        allowTableQrOrders: false,
      });

    expect(res.status).toBe(201);
    expect(res.body.success).toBe(true);
    expect(res.body.data.code).toBe('WELCOME20');
    expect(res.body.data.discountValue).toBe(20);
    expect(res.body.data.displayPosition).toBe('top_banner');
    expect(res.body.data.allowTableQrOrders).toBe(false);
  });

  it('GET /api/v1/coupons - should list created coupons and filter scheduled vs active', async () => {
    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'LISTTEST10',
        discountType: 'percentage',
        discountValue: 10,
      });

    const tomorrow = new Date(Date.now() + 2 * 86400000).toISOString();
    const nextWeek = new Date(Date.now() + 10 * 86400000).toISOString();
    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'FUTURE25',
        discountType: 'percentage',
        discountValue: 25,
        startDate: tomorrow,
        endDate: nextWeek,
      });

    const activeRes = await request(app)
      .get('/api/v1/coupons?status=active')
      .set('Authorization', `Bearer ${token}`);
    expect(activeRes.status).toBe(200);
    expect(activeRes.body.data.coupons.some((c) => c.code === 'LISTTEST10')).toBe(true);
    expect(activeRes.body.data.coupons.some((c) => c.code === 'FUTURE25')).toBe(false);

    const schedRes = await request(app)
      .get('/api/v1/coupons?status=scheduled')
      .set('Authorization', `Bearer ${token}`);
    expect(schedRes.status).toBe(200);
    expect(schedRes.body.data.coupons.some((c) => c.code === 'FUTURE25')).toBe(true);
  });

  it('POST /api/v1/coupons/validate - should fail if below minCartAmount', async () => {
    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'MINCHECK',
        discountType: 'flat',
        discountValue: 50,
        minCartAmount: 300,
      });

    const res = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'MINCHECK',
        subtotal: 150,
        orderType: 'dineIn',
      });

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(false);
    expect(res.body.message).toContain('Add products worth');
  });

  it('POST /api/v1/coupons/validate - should calculate percentage discount correctly with cap', async () => {
    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'CAPCHECK',
        discountType: 'percentage',
        discountValue: 20,
        minCartAmount: 200,
        maxDiscountAmount: 100,
      });

    const res = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'CAPCHECK',
        subtotal: 600,
        orderType: 'dineIn',
      });

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.discountAmount).toBe(100);
    expect(res.body.data.valid).toBe(true);
  });

  it('POST /api/v1/coupons - create flat discount coupon and validate', async () => {
    const createRes = await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'FLAT50',
        title: 'Flat 50 Off',
        discountType: 'flat',
        discountValue: 50,
        minCartAmount: 100,
      });

    expect(createRes.status).toBe(201);

    const valRes = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'FLAT50',
        subtotal: 250,
        orderType: 'takeaway',
      });

    expect(valRes.status).toBe(200);
    expect(valRes.body.success).toBe(true);
    expect(valRes.body.data.discountAmount).toBe(50);
  });

  it('POST /api/v1/coupons - supports BOGO, Free Gift, Custom Tiered Slabs, and channel gating', async () => {
    // 1. Cart-wide BOGO
    const bogoRes = await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'BOGOPIZZA',
        title: 'Buy 1 Get 1 Free',
        discountType: 'bogo',
        buyQuantity: 1,
        giftQuantity: 1,
        bogoDiscountPercent: 100,
        allowOnlineOrders: true,
        allowTableQrOrders: false,
      });
    expect(bogoRes.status).toBe(201);
    expect(bogoRes.body.data.discountType).toBe('bogo');

    // Cheapest item (150) should be free when cart has 300 + 150
    const bogoVal = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'BOGOPIZZA',
        subtotal: 450,
        channel: 'online',
        orderType: 'delivery',
        cartItems: [
          { productId: 'p1', price: 300, quantity: 1 },
          { productId: 'p2', price: 150, quantity: 1 },
        ],
      });
    expect(bogoVal.body.data.valid).toBe(true);
    expect(bogoVal.body.data.discountAmount).toBe(150);

    // Channel gate blocks table_qr
    const blockedQr = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'BOGOPIZZA',
        subtotal: 450,
        channel: 'table_qr',
        orderType: 'dineIn',
        cartItems: [{ productId: 'p1', price: 300, quantity: 2 }],
      });
    expect(blockedQr.body.data.valid).toBe(false);

    // 2. Custom Tiered Spend Slabs
    const tieredRes = await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'TIERSAVE',
        discountType: 'custom',
        customRuleMode: 'tiered',
        tieredRules: [
          { minSpend: 500, discountType: 'percentage', discountValue: 10, maxDiscountAmount: 100 },
          { minSpend: 1000, discountType: 'percentage', discountValue: 20, maxDiscountAmount: 300 },
        ],
      });
    expect(tieredRes.status).toBe(201);

    const tier2Val = await request(app)
      .post('/api/v1/coupons/validate')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'TIERSAVE',
        subtotal: 1200,
        orderType: 'delivery',
      });
    expect(tier2Val.body.data.valid).toBe(true);
    expect(tier2Val.body.data.discountAmount).toBe(240);

    // 3. Storefront public coupons respect showInProfile and feedbackOnly gating
    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'HIDDENPOS',
        discountType: 'flat',
        discountValue: 30,
        showInProfile: false,
      });

    await request(app)
      .post('/api/v1/coupons')
      .set('Authorization', `Bearer ${token}`)
      .send({
        code: 'FEEDBACKONLY50',
        discountType: 'flat',
        discountValue: 50,
        showInProfile: true,
        feedbackOnly: true,
      });

    const sfCoupons = await request(app).get(`/api/v1/storefront/${businessId}/coupons`);
    expect(sfCoupons.status).toBe(200);
    expect(sfCoupons.body.data.some((c) => c.code === 'BOGOPIZZA')).toBe(true);
    expect(sfCoupons.body.data.some((c) => c.code === 'HIDDENPOS')).toBe(false);
    expect(sfCoupons.body.data.some((c) => c.code === 'FEEDBACKONLY50')).toBe(false);
  });
});
