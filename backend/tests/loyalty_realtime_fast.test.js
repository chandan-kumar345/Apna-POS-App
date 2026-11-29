const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const loyaltyService = require('../src/services/loyaltyService');
const socketService = require('../src/services/socketService');
const grantBusinessAccess = require('./helpers/grantBusinessAccess');
require('./setup');

describe('Loyalty Fast Lookup & Real-time Updates', () => {
  let authToken;
  let businessId;
  const testPhone = '9876543210';

  beforeEach(async () => {
    const regRes = await request(app).post('/api/v1/auth/register').send({
      name: 'Fast Loyalty Owner',
      email: 'fast_loyalty_owner@apnapos.com',
      password: 'SecurePassword@123',
      phone: '9876543210',
      companyName: 'FAST PIZZA HUB',
    });

    authToken = regRes.body.data.accessToken;
    await grantBusinessAccess(authToken);

    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${authToken}`);
    businessId = meRes.body.data.business._id || meRes.body.data.business.id;
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('getCustomerLoyalty & sendLoyaltyRedemptionOtp bypass full analytics scan and only earn/redeem cashback (no points)', async () => {
    // Legacy points/visit_made program creation is rejected
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_points_legacy',
        type: 'points',
        title: 'Points Program',
        isActive: true,
      })
      .expect(400);

    // Create active 10% cashback program
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_fast',
        type: 'cashback',
        title: 'FAST PIZZA HUB Cashback',
        description: 'Earn 10% cashback on orders.',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 100,
        status: 'active',
        isActive: true,
      })
      .expect(200);

    const analyticsSpy = jest.spyOn(loyaltyService, 'getLoyaltyPrograms');
    const socketSpy = jest.spyOn(socketService, 'emitLoyaltyUpdated').mockImplementation(() => {});

    const awardResult = await loyaltyService.awardPointsForCompletedOrder(businessId, {
      id: new mongoose.Types.ObjectId().toString(),
      orderNumber: 'ORD-REALTIME-01',
      customerPhone: testPhone,
      customerName: 'Aarav',
      totalAmount: 500,
      orderType: 'Dine-In',
    });

    expect(awardResult.earned).toBe(true);
    expect(awardResult.pointsAwarded).toBe(0);
    expect(awardResult.cashbackAwarded).toBe(50);
    expect(socketSpy).toHaveBeenCalledWith(
      businessId,
      expect.objectContaining({
        customerPhone: testPhone,
        cashbackBalance: 50,
        pointsBalance: 0,
      })
    );
    expect(analyticsSpy).not.toHaveBeenCalled();

    const customerRes = await request(app)
      .get(`/api/v1/loyalty/customer/${testPhone}`)
      .set('Authorization', `Bearer ${authToken}`);

    expect(customerRes.status).toBe(200);
    expect(customerRes.body.data.cashbackBalance).toBe(50);
    expect(customerRes.body.data.pointsBalance).toBe(0);
    expect(customerRes.body.data.availableStages).toEqual([]);
    expect(analyticsSpy).not.toHaveBeenCalled();

    const otpRes = await request(app)
      .post('/api/v1/loyalty/send-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: testPhone, stageId: 'cashback_custom', amountToRedeem: 20 });

    expect(otpRes.status).toBe(200);
    expect(otpRes.body.data.discountValue).toBe(20);
    expect(otpRes.body.data.redemptionType).toBe('cashback');
    expect(analyticsSpy).not.toHaveBeenCalled();

    socketSpy.mockClear();

    const redeemRes = await request(app)
      .post('/api/v1/loyalty/redeem')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: testPhone,
        stageId: 'cashback_custom',
        discountAmount: 20,
        orderNumber: 'ORD-REALTIME-02',
      });

    expect(redeemRes.status).toBe(200);
    expect(redeemRes.body.data.isCashback).toBe(true);
    expect(redeemRes.body.data.remainingCashbackBalance).toBe(30);
    expect(socketSpy).toHaveBeenCalledTimes(1);
    expect(String(socketSpy.mock.calls[0][0])).toBe(String(businessId));
    expect(socketSpy.mock.calls[0][1]).toEqual(
      expect.objectContaining({
        customerPhone: testPhone,
        cashbackBalance: 30,
        pointsBalance: 0,
      })
    );
    expect(analyticsSpy).not.toHaveBeenCalled();

    // Legacy customer with only pointsBalance and 0 cashback cannot redeem points
    const pointsPhone = '9876543211';
    const CustomerLoyalty = require('../src/models/CustomerLoyalty');
    await CustomerLoyalty.create({
      businessId,
      customerPhone: pointsPhone,
      customerName: 'Legacy Points Customer',
      pointsBalance: 35,
      cashbackBalance: 0,
      totalPointsEarned: 35,
      totalVisits: 3,
    });

    const pointsRedeemRes = await request(app)
      .post('/api/v1/loyalty/redeem')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: pointsPhone,
        stageId: 'stage_1',
        discountAmount: 20,
        orderNumber: 'ORD-REALTIME-03',
      });

    expect(pointsRedeemRes.status).toBe(400);
    expect(analyticsSpy).not.toHaveBeenCalled();
  });

  test('cashback program mutations invalidate quick cache so customer lookup sees latest program title', async () => {
    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_cache',
        type: 'cashback',
        title: 'V1 Cashback',
        cashbackType: 'fixed',
        cashbackAmount: 25,
        status: 'active',
        isActive: true,
      })
      .expect(200);

    const first = await request(app)
      .get(`/api/v1/loyalty/customer/${testPhone}`)
      .set('Authorization', `Bearer ${authToken}`)
      .expect(200);
    expect(first.body.data.programName).toBe('V1 Cashback');
    expect(first.body.data.pointsBalance).toBe(0);

    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_cache',
        type: 'cashback',
        title: 'V2 Cashback',
        cashbackType: 'fixed',
        cashbackAmount: 50,
        status: 'active',
        isActive: true,
      })
      .expect(200);

    const second = await request(app)
      .get(`/api/v1/loyalty/customer/${testPhone}`)
      .set('Authorization', `Bearer ${authToken}`)
      .expect(200);
    expect(second.body.data.programName).toBe('V2 Cashback');
    expect(second.body.data.activeCashbackPrograms[0].cashbackAmount).toBe(50);
  });
});
