const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const Order = require('../src/models/Order');
const Customer = require('../src/models/Customer');
const LoyaltyTransaction = require('../src/models/LoyaltyTransaction');
const loyaltyService = require('../src/services/loyaltyService');
const grantBusinessAccess = require('./helpers/grantBusinessAccess');
require('./setup');

describe('Loyalty Landing Dynamic Metrics & Per-Program Stats', () => {
  let authToken;
  let businessId;

  beforeEach(async () => {
    const regRes = await request(app).post('/api/v1/auth/register').send({
      name: 'Loyalty Metrics Owner',
      email: 'loyalty_metrics@apnapos.com',
      password: 'SecurePassword@123',
      phone: '9811112222',
      companyName: 'Pizza 47',
    });
    authToken = regRes.body.data.accessToken;
    await grantBusinessAccess(authToken);

    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${authToken}`);
    businessId = meRes.body.data.business._id || meRes.body.data.business.id;
  });

  test('GET /api/v1/loyalty/programs returns live members, cashback, redemptions, revenue, growth %, and program membersCount', async () => {
    // 1. Create active cashback program
    const progRes = await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_live',
        type: 'cashback',
        title: 'Cashback on Every Order',
        description: 'Give cashback to customers on their orders.',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 200,
        maximumCashback: 200,
        validity: '01 Oct 2026 – 23 Nov 2026',
        isActive: true,
        status: 'active',
      });
    expect(progRes.status).toBe(200);

    const now = Date.now();
    const prevDate = new Date(now - 40 * 24 * 60 * 60 * 1000); // 40 days ago (prior 30d window)
    const currDate = new Date(now - 2 * 24 * 60 * 60 * 1000);  // 2 days ago (current 30d window)

    // 2. Historical order (40 days ago): ₹1000 by customer A -> ₹100 cashback
    const orderPrev = await Order.create({
      businessId,
      orderNumber: 'ORD-PREV-1',
      orderType: 'dineIn',
      customerName: 'Alice',
      customerPhone: '9900000001',
      items: [{ name: 'Margherita', price: 1000, quantity: 1 }],
      subtotal: 1000,
      totalAmount: 1000,
      status: 'completed',
      isPaid: true,
      completedAt: prevDate,
      createdAt: prevDate,
    });
    await loyaltyService.awardPointsForCompletedOrder(businessId, orderPrev);

    // 3. Recent order (2 days ago): ₹1500 by customer B -> ₹150 cashback
    const orderCurr = await Order.create({
      businessId,
      orderNumber: 'ORD-CURR-1',
      orderType: 'takeaway',
      customerName: 'Bob',
      customerPhone: '9900000002',
      items: [{ name: 'Farmhouse', price: 1500, quantity: 1 }],
      subtotal: 1500,
      totalAmount: 1500,
      status: 'completed',
      isPaid: true,
      completedAt: currDate,
      createdAt: currDate,
    });
    await loyaltyService.awardPointsForCompletedOrder(businessId, orderCurr);

    // 4. Anonymous non-loyalty walk-in order (should NOT count in loyalty revenue)
    await Order.create({
      businessId,
      orderNumber: 'ORD-ANON-1',
      orderType: 'takeaway',
      customerName: '',
      customerPhone: '',
      items: [{ name: 'Soda', price: 500, quantity: 1 }],
      subtotal: 500,
      totalAmount: 500,
      status: 'completed',
      isPaid: true,
      completedAt: currDate,
      createdAt: currDate,
    });

    // 5. Redeem ₹40 for Alice (smaller than total cashback earned ₹250!)
    await loyaltyService.redeemLoyaltyPoints(
      businessId,
      '9900000001',
      orderPrev._id.toString(),
      'cashback_custom',
      40,
      40,
      'ORD-PREV-1'
    );

    // 6. Query dynamic dashboard endpoint
    const res = await request(app)
      .get('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`);

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    const data = res.body.data;
    const metrics = data.dashboardMetrics;

    expect(metrics.members).toBe(2);
    // Earned 100 + 150 = 250 (not overwritten by 40 redemption!)
    expect(metrics.totalCashback).toBe(250);
    expect(metrics.redemptions).toBe(1);
    // Revenue: 1000 + 1500 = 2500 (anonymous 500 excluded)
    expect(metrics.revenue).toBe(2500);
    // Growth: (1500 - 1000) / 1000 = +50%
    expect(metrics.revenueGrowthPercent).toBe(50);

    const prog = data.programs.find((p) => p.id === 'prog_cashback_live');
    expect(prog).toBeDefined();
    expect(prog.membersCount).toBe(2);
    expect(prog.ordersCount).toBe(2);
    expect(prog.cashbackGiven).toBe(250);
  });

  test('excludes unengaged lookup stubs, non-loyalty historical orders, cancelled orders, and legacy visit redemptions from metrics', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_clean',
        type: 'cashback',
        title: 'Cashback on Every Order',
        cashbackType: 'percentage',
        cashbackPercentage: 5,
        minimumOrder: 100,
        maximumCashback: 500,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    // 1. Lookup-only customers (0 visits, 0 cashback) should NOT inflate members count
    await loyaltyService.getCustomerLoyalty(businessId, '9800000001', 'Lookup One');
    await loyaltyService.getCustomerLoyalty(businessId, '9800000002', 'Lookup Two');
    await loyaltyService.getCustomerLoyalty(businessId, '9800000003', 'Lookup Three');

    const now = Date.now();
    const olderDate = new Date(now - 40 * 24 * 60 * 60 * 1000);
    const recentDate = new Date(now - 2 * 24 * 60 * 60 * 1000);

    // 2. Historical non-loyalty completed order by same phone (should NOT inflate loyalty revenue or growth %)
    await Order.create({
      businessId,
      orderNumber: 'ORD-NON-LOYALTY-HIST',
      orderType: 'dineIn',
      customerName: 'Regular Diner',
      customerPhone: '9911111111',
      items: [{ name: 'Party Combo', price: 50000, quantity: 1 }],
      subtotal: 50000,
      totalAmount: 50000,
      status: 'completed',
      isPaid: true,
      completedAt: recentDate,
      createdAt: recentDate,
    });

    // 3. Two true loyalty completed orders for 2 customers (including +91 phone variant)
    const ord1 = await Order.create({
      businessId,
      orderNumber: 'ORD-LOY-1',
      orderType: 'takeaway',
      customerName: 'Regular Diner',
      customerPhone: '9911111111',
      items: [{ name: 'Pizza', price: 2000, quantity: 1 }],
      subtotal: 2000,
      totalAmount: 2000,
      status: 'completed',
      isPaid: true,
      completedAt: olderDate,
      createdAt: olderDate,
    });
    await loyaltyService.awardPointsForCompletedOrder(businessId, ord1);

    const ord2 = await Order.create({
      businessId,
      orderNumber: 'ORD-LOY-2',
      orderType: 'delivery',
      customerName: 'Priya',
      customerPhone: '+91 9922222222',
      items: [{ name: 'Pasta', price: 3000, quantity: 1 }],
      subtotal: 3000,
      totalAmount: 3000,
      status: 'completed',
      isPaid: true,
      completedAt: recentDate,
      createdAt: recentDate,
    });
    await loyaltyService.awardPointsForCompletedOrder(businessId, ord2);

    // 4. Cancelled order whose earn tx exists must be excluded
    const cancelledOrd = await Order.create({
      businessId,
      orderNumber: 'ORD-LOY-CANCEL',
      orderType: 'takeaway',
      customerName: 'Cancel User',
      customerPhone: '9933333333',
      items: [{ name: 'Burger', price: 4000, quantity: 1 }],
      subtotal: 4000,
      totalAmount: 4000,
      status: 'completed',
      isPaid: true,
      completedAt: recentDate,
      createdAt: recentDate,
    });
    await loyaltyService.awardPointsForCompletedOrder(businessId, cancelledOrd);
    await Order.updateOne({ _id: cancelledOrd._id }, { $set: { status: 'cancelled' } });
    // Clear cancelled customer loyalty stub balances as unrelated noise shouldn't count
    const cancelledCl = await loyaltyService._findCustomerLoyalty(businessId, '9933333333');
    if (cancelledCl) {
      cancelledCl.cashbackBalance = 0;
      cancelledCl.totalCashbackEarned = 0;
      await cancelledCl.save();
    }

    // 5. Cashback redemption + legacy visit_made 0-discount redemption (only cashback counts)
    await loyaltyService.redeemLoyaltyPoints(
      businessId,
      '+919911111111',
      ord2._id.toString(),
      'cashback_custom',
      50,
      50,
      'ORD-LOY-2'
    );
    await LoyaltyTransaction.create({
      businessId,
      customerPhone: '9800000001',
      type: 'redeem',
      programId: 'prog_visit_made',
      stageId: 'stage_1',
      points: -300,
      discountAmount: 0,
      balanceAfter: 0,
    });

    const res = await request(app)
      .get('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`);

    expect(res.status).toBe(200);
    const metrics = res.body.data.dashboardMetrics;
    expect(metrics.members).toBe(2);
    expect(metrics.totalCashback).toBe(250); // 5% of 2000 (100) + 5% of 3000 (150); cancelled 4000 excluded
    expect(metrics.redemptions).toBe(1); // legacy visit_made stage tx excluded
    expect(metrics.revenue).toBe(5000); // 2000 + 3000 (50000 non-loyalty + 4000 cancelled excluded!)
    expect(metrics.revenueGrowthPercent).toBe(50); // (3000 - 2000) / 2000 = +50%

    const prog = res.body.data.programs.find((p) => p.id === 'prog_cashback_clean');
    expect(prog).toBeDefined();
    expect(prog.membersCount).toBe(2); // Matches active members accurately
  });

  test('GET /api/v1/loyalty/performance returns program-attributed KPIs, growth %, and customer name/phone directory', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_perf_clean',
        type: 'cashback',
        title: 'Cashback on Every Order',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 500,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    await Customer.create({
      businessId,
      name: 'Rahul Sharma',
      phone: '9911111111',
    });

    const now = Date.now();
    const prevWindowDate = new Date(now - 45 * 24 * 60 * 60 * 1000); // Previous 30d window
    const currWindowDate = new Date(now - 5 * 24 * 60 * 60 * 1000);  // Current 30d window

    // Non-loyalty walk-in order in current 30d window (MUST NOT count in program Revenue!)
    await Order.create({
      businessId,
      orderNumber: 'ORD-WALKIN-BIG',
      orderType: 'dineIn',
      customerName: 'Walk In',
      customerPhone: '',
      items: [{ name: 'Banquet', price: 75000, quantity: 1 }],
      subtotal: 75000,
      totalAmount: 75000,
      status: 'completed',
      isPaid: true,
      completedAt: currWindowDate,
      createdAt: currWindowDate,
    });

    // Previous 30d loyalty order: ₹1000
    const prevOrd = await Order.create({
      businessId,
      orderNumber: 'ORD-PERF-PREV',
      orderType: 'takeaway',
      customerName: 'Rahul Sharma',
      customerPhone: '9911111111',
      items: [{ name: 'Combo', price: 1000, quantity: 1 }],
      subtotal: 1000,
      totalAmount: 1000,
      status: 'completed',
      isPaid: true,
      completedAt: prevWindowDate,
      createdAt: prevWindowDate,
    });
    const prevEarn = await loyaltyService.awardPointsForCompletedOrder(businessId, prevOrd);
    await LoyaltyTransaction.collection.updateOne(
      { _id: new mongoose.Types.ObjectId(prevEarn.transactionId) },
      { $set: { createdAt: prevWindowDate } }
    );

    // Current 30d loyalty orders: Rahul (₹1000 -> ₹100 cb) & Priya (₹2000 -> ₹200 cb)
    const currOrd1 = await Order.create({
      businessId,
      orderNumber: 'ORD-PERF-C1',
      orderType: 'takeaway',
      customerName: 'Rahul Sharma',
      customerPhone: '+91 9911111111',
      items: [{ name: 'Pizza', price: 1000, quantity: 1 }],
      subtotal: 1000,
      totalAmount: 1000,
      status: 'completed',
      isPaid: true,
      completedAt: currWindowDate,
      createdAt: currWindowDate,
    });
    const earn1 = await loyaltyService.awardPointsForCompletedOrder(businessId, currOrd1);
    await LoyaltyTransaction.collection.updateOne(
      { _id: new mongoose.Types.ObjectId(earn1.transactionId) },
      { $set: { createdAt: currWindowDate } }
    );

    const currOrd2 = await Order.create({
      businessId,
      orderNumber: 'ORD-PERF-C2',
      orderType: 'delivery',
      customerName: 'Priya Patel',
      customerPhone: '9922222222',
      items: [{ name: 'Pasta', price: 2000, quantity: 1 }],
      subtotal: 2000,
      totalAmount: 2000,
      status: 'completed',
      isPaid: true,
      completedAt: currWindowDate,
      createdAt: currWindowDate,
    });
    const earn2 = await loyaltyService.awardPointsForCompletedOrder(businessId, currOrd2);
    await LoyaltyTransaction.collection.updateOne(
      { _id: new mongoose.Types.ObjectId(earn2.transactionId) },
      { $set: { createdAt: currWindowDate } }
    );

    // Redeem ₹60 for Rahul on currOrd2 or currOrd1 -> 60 / 300 = 20% redemption rate
    await loyaltyService.redeemLoyaltyPoints(
      businessId,
      '9911111111',
      currOrd1._id.toString(),
      'cashback_custom',
      60,
      60,
      'ORD-PERF-C1'
    );
    await LoyaltyTransaction.collection.updateMany(
      { businessId: new mongoose.Types.ObjectId(businessId), type: 'redeem' },
      { $set: { createdAt: currWindowDate } }
    );

    // Cancelled loyalty order (excluded)
    const cancelOrd = await Order.create({
      businessId,
      orderNumber: 'ORD-PERF-CANC',
      orderType: 'takeaway',
      customerName: 'Ghost',
      customerPhone: '9944444444',
      items: [{ name: 'Sub', price: 5000, quantity: 1 }],
      subtotal: 5000,
      totalAmount: 5000,
      status: 'completed',
      isPaid: true,
      completedAt: currWindowDate,
      createdAt: currWindowDate,
    });
    const cancelEarn = await loyaltyService.awardPointsForCompletedOrder(businessId, cancelOrd);
    await LoyaltyTransaction.collection.updateOne(
      { _id: new mongoose.Types.ObjectId(cancelEarn.transactionId) },
      { $set: { createdAt: currWindowDate } }
    );
    await Order.updateOne({ _id: cancelOrd._id }, { $set: { status: 'cancelled' } });

    const perfRes = await request(app)
      .get('/api/v1/loyalty/performance?dateRange=Last%2030%20Days&programId=prog_cashback_perf_clean')
      .set('Authorization', `Bearer ${authToken}`);

    expect(perfRes.status).toBe(200);
    const cb = perfRes.body.data.cashbackMetrics;
    expect(cb.totalCustomers).toBe(2);
    expect(cb.ordersCount).toBe(2); // 2 unique non-cancelled loyalty orders in Last 30 Days
    expect(cb.cashbackGiven).toBe(300); // ₹100 + ₹200
    expect(cb.redemptionRate).toBe(20); // ₹60 / ₹300 * 100
    expect(cb.totalRevenue).toBe(3000); // Only loyalty orders (₹75,000 walk-in & ₹5,000 cancelled excluded)
    expect(cb.revenueGrowthPercent).toBe(200); // (3000 - 1000) / 1000 = +200%
    expect(cb.avgRevenuePerRedemption).toBe(3000); // 3000 / 1 redemption

    expect(Array.isArray(cb.customers)).toBe(true);
    expect(cb.customers).toHaveLength(2);
    const names = cb.customers.map((c) => c.name);
    const phones = cb.customers.map((c) => c.phone);
    expect(names).toContain('Rahul Sharma');
    expect(names).toContain('Priya Patel');
    expect(phones.some((p) => p.includes('9911111111'))).toBe(true);
    expect(phones.some((p) => p.includes('9922222222'))).toBe(true);

    // Date range with zero activity returns clean zeroes (never stale fallback!)
    const todayRes = await request(app)
      .get('/api/v1/loyalty/performance?dateRange=Today&programId=prog_cashback_perf_clean')
      .set('Authorization', `Bearer ${authToken}`);
    expect(todayRes.status).toBe(200);
    expect(todayRes.body.data.cashbackMetrics.totalCustomers).toBe(0);
    expect(todayRes.body.data.cashbackMetrics.ordersCount).toBe(0);
    expect(todayRes.body.data.cashbackMetrics.totalRevenue).toBe(0);
    expect(todayRes.body.data.cashbackMetrics.customers).toEqual([]);
  });
});
