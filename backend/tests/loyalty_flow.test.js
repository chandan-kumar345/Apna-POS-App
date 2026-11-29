const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const CustomerLoyalty = require('../src/models/CustomerLoyalty');
const LoyaltyTransaction = require('../src/models/LoyaltyTransaction');
const loyaltyService = require('../src/services/loyaltyService');
const grantBusinessAccess = require('./helpers/grantBusinessAccess');
require('./setup');

describe('End-to-End Cashback Loyalty Program & OTP Redemption Flow', () => {
  let authToken;
  let businessId;
  const testPhone = '9876543210';
  const testCustomerName = 'Rahul Sharma';

  beforeEach(async () => {
    const regRes = await request(app).post('/api/v1/auth/register').send({
      name: 'Loyalty Owner',
      email: 'loyalty_test_user@apnapos.com',
      password: 'SecurePassword@123',
      phone: '9876543210',
      companyName: 'THE ROYAL GARDENIA',
    });

    authToken = regRes.body.data.accessToken;
    await grantBusinessAccess(authToken);

    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${authToken}`);
    businessId = meRes.body.data.business._id || meRes.body.data.business.id;
  });

  test('1. Create Cashback Program & Reject Points Program Creation via REST API', async () => {
    const rejectPointsRes = await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_visit_made',
        type: 'visit_made',
        title: 'Visit Made',
        isActive: true,
      });
    expect(rejectPointsRes.status).toBe(400);

    const createRes = await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_royal',
        type: 'cashback',
        title: 'Royal Cashback',
        description: 'Earn 10% cashback on every order',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 150,
        isActive: true,
        status: 'active',
      });

    expect(createRes.status).toBe(200);
    expect(createRes.body.success).toBe(true);

    const listRes = await request(app)
      .get('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`);
    expect(listRes.status).toBe(200);
    const prog = listRes.body.data.programs.find((p) => p.id === 'prog_cashback_royal');
    expect(prog).toBeDefined();
    expect(prog.type).toBe('cashback');
  });

  test('2. Award Cashback Only on Completed Order (No Visit Points)', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_earn',
        type: 'cashback',
        title: '10% Cashback',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 100,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    const earnResult = await loyaltyService.awardPointsForCompletedOrder(businessId, {
      _id: new mongoose.Types.ObjectId(),
      orderNumber: 'ORD-TEST-001',
      orderType: 'dineIn',
      totalAmount: 450,
      subtotal: 450,
      customerName: testCustomerName,
      customerPhone: testPhone,
      status: 'completed',
    });

    expect(earnResult.earned).toBe(true);
    expect(earnResult.pointsAwarded).toBe(0);
    expect(earnResult.cashbackAwarded).toBe(45);
    expect(earnResult.newCashbackBalance).toBe(45);
    expect(earnResult.totalVisits).toBe(1);
    expect(earnResult.message).toContain('cashback');

    const tx = await LoyaltyTransaction.findOne({ businessId, customerPhone: testPhone, type: 'earn' });
    expect(tx).not.toBeNull();
    expect(tx.discountAmount).toBe(45);
    expect(tx.programId).toBe('prog_cashback_earn');
  });

  test('3. Query Customer Cashback Profile via REST API', async () => {
    await CustomerLoyalty.create({
      businessId,
      customerPhone: testPhone,
      customerName: testCustomerName,
      pointsBalance: 350,
      cashbackBalance: 120,
      totalCashbackEarned: 120,
      totalVisits: 5,
    });

    const res = await request(app)
      .get(`/api/v1/loyalty/customer/${testPhone}`)
      .set('Authorization', `Bearer ${authToken}`);

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.cashbackBalance).toBe(120);
    expect(res.body.data.pointsBalance).toBe(0);
    expect(res.body.data.availableStages).toEqual([]);
  });

  test('4. Generate & Verify OTP for Cashback Redemption', async () => {
    await CustomerLoyalty.create({
      businessId,
      customerPhone: testPhone,
      customerName: testCustomerName,
      cashbackBalance: 200,
      totalCashbackEarned: 200,
      totalVisits: 4,
    });

    const otpRes = await request(app)
      .post('/api/v1/loyalty/send-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: testPhone,
        stageId: 'cashback_custom',
        amountToRedeem: 100,
      });

    expect(otpRes.status).toBe(200);
    expect(otpRes.body.success).toBe(true);
    expect(otpRes.body.data.stageId).toBe('cashback_custom');
    expect(otpRes.body.data.discountValue).toBe(100);
    expect(otpRes.body.data.redemptionType).toBe('cashback');

    const otpDebug = otpRes.body.data.otpDebug;
    expect(otpDebug).toBeDefined();
    expect(otpDebug).toHaveLength(4);

    const invalidVerifyRes = await request(app)
      .post('/api/v1/loyalty/verify-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: testPhone, otp: '0000' });
    expect(invalidVerifyRes.status).toBe(400);

    const validVerifyRes = await request(app)
      .post('/api/v1/loyalty/verify-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: testPhone, otp: otpDebug });
    expect(validVerifyRes.status).toBe(200);
    expect(validVerifyRes.body.data.verified).toBe(true);
    expect(validVerifyRes.body.data.discountAmount).toBe(100);
  });

  test('5. Settle Cashback Redemption & Deduct Cashback Balance', async () => {
    await CustomerLoyalty.create({
      businessId,
      customerPhone: testPhone,
      customerName: testCustomerName,
      cashbackBalance: 250,
      totalCashbackEarned: 250,
      totalVisits: 5,
    });

    const redeemRes = await request(app)
      .post('/api/v1/loyalty/redeem')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: testPhone,
        stageId: 'cashback_custom',
        discountAmount: 100,
        orderNumber: 'ORD-TEST-002',
      });

    expect(redeemRes.status).toBe(200);
    expect(redeemRes.body.success).toBe(true);
    expect(redeemRes.body.data.isCashback).toBe(true);
    expect(redeemRes.body.data.remainingCashbackBalance).toBe(150);

    const custLoyalty = await CustomerLoyalty.findOne({ businessId, customerPhone: testPhone });
    expect(custLoyalty.cashbackBalance).toBe(150);
    expect(custLoyalty.totalCashbackRedeemed).toBe(100);
    expect(custLoyalty.activeOtp).toBeNull();

    const redeemTx = await LoyaltyTransaction.findOne({
      businessId,
      customerPhone: testPhone,
      type: 'redeem',
    });
    expect(redeemTx).not.toBeNull();
    expect(redeemTx.discountAmount).toBe(100);
    expect(redeemTx.balanceAfter).toBe(150);
    expect(redeemTx.message).toContain('₹100 cashback discount applied');
  });

  test('6. Minimum Order & Max Cashback Cap Enforcement', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_caps',
        type: 'cashback',
        title: 'Capped 20% Cashback',
        cashbackType: 'percentage',
        cashbackPercentage: 20,
        minimumOrder: 500,
        maximumCashback: 50,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    const failRes = await loyaltyService.awardPointsForCompletedOrder(businessId, {
      id: new mongoose.Types.ObjectId().toString(),
      orderNumber: 'ORD-LOW-01',
      customerPhone: '9123456780',
      totalAmount: 300,
      orderType: 'Dine-In',
    });
    expect(failRes.earned).toBe(false);

    const capRes = await loyaltyService.awardPointsForCompletedOrder(businessId, {
      id: new mongoose.Types.ObjectId().toString(),
      orderNumber: 'ORD-HIGH-01',
      customerPhone: '9123456780',
      totalAmount: 600,
      orderType: 'Dine-In',
    });
    expect(capRes.earned).toBe(true);
    expect(capRes.cashbackAwarded).toBe(50);
    expect(capRes.pointsAwarded).toBe(0);
  });

  test('7. Dynamic Loyalty Performance API reflects Cashback transactions', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_perf',
        type: 'cashback',
        title: 'Perf Cashback',
        cashbackType: 'fixed',
        cashbackAmount: 30,
        minimumOrder: 100,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    await loyaltyService.awardPointsForCompletedOrder(businessId, {
      id: new mongoose.Types.ObjectId().toString(),
      orderNumber: 'ORD-PERF-01',
      customerPhone: testPhone,
      totalAmount: 1200,
      orderType: 'Dine-In',
    });

    const perfRes = await request(app)
      .get('/api/v1/loyalty/performance')
      .set('Authorization', `Bearer ${authToken}`);

    expect(perfRes.status).toBe(200);
    const data = perfRes.body.data;
    expect(data.statusSection.activeCount).toBeGreaterThanOrEqual(1);
    expect(data.cashbackMetrics.cashbackGiven).toBeGreaterThanOrEqual(30);
    if (data.recentActivitySection.activities.length > 0) {
      expect(data.recentActivitySection.activities[0].customerPhone).toBe(testPhone);
    }
  });
});
