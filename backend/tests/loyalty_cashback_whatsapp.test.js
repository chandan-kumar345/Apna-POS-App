const crypto = require('crypto');
const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const Business = require('../src/models/Business');
const Order = require('../src/models/Order');
const CustomerLoyalty = require('../src/models/CustomerLoyalty');
const LoyaltyTransaction = require('../src/models/LoyaltyTransaction');
const loyaltyService = require('../src/services/loyaltyService');
const whatsappService = require('../src/services/whatsappService');
const grantBusinessAccess = require('./helpers/grantBusinessAccess');
require('./setup');

describe('Loyalty Cashback WhatsApp Delivery Tracking, Webhook & Idempotent Retry', () => {
  let authToken;
  let businessId;
  const origEnv = process.env.NODE_ENV;
  const origFetch = global.fetch;

  beforeEach(async () => {
    process.env.NODE_ENV = 'test';
    const regRes = await request(app).post('/api/v1/auth/register').send({
      name: 'Pizza 47 Owner',
      email: 'cashback_wa_owner@apnapos.com',
      password: 'SecurePassword@123',
      phone: '9822223333',
      companyName: 'Pizza 47',
    });
    authToken = regRes.body.data.accessToken;
    await grantBusinessAccess(authToken);

    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${authToken}`);
    businessId = meRes.body.data.business._id || meRes.body.data.business.id;

    // Configure realistic store WhatsApp credentials & active 10% cashback program
    await Business.updateOne(
      { _id: businessId },
      {
        $set: {
          'whatsappSettings.enabled': true,
          'whatsappSettings.phoneNumberId': '987654321012345',
          'whatsappSettings.accessToken': 'Bearer EAAGliveTestToken12345',
          'whatsappSettings.appSecret': 'test_app_secret_12345',
        },
      }
    );

    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: 'Cashback\nRewards',
        description: 'Earn 10% cashback on orders.',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 500,
        isActive: true,
        status: 'active',
      });
  });

  afterEach(() => {
    process.env.NODE_ENV = origEnv;
    global.fetch = origFetch;
  });

  test('1. Records exact Meta error code & failed status when WhatsApp dispatch fails synchronously', async () => {
    process.env.NODE_ENV = 'development';
    global.fetch = jest.fn().mockResolvedValue({
      ok: false,
      status: 429,
      json: async () => ({
        error: {
          message: 'Too many messages sent from this phone number in a short period of time',
          type: 'OAuthException',
          code: 131056,
          error_subcode: 2494055,
        },
      }),
    });

    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-WA-FAIL-1',
      orderType: 'dineIn',
      customerName: 'Rohan\nVerma',
      customerPhone: '9876543210',
      items: [{ name: 'Farmhouse Pizza', price: 1000, quantity: 1 }],
      subtotal: 1000,
      totalAmount: 1000,
      status: 'completed',
      isPaid: true,
    });

    const earnRes = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(earnRes.earned).toBe(true);
    expect(earnRes.cashbackAwarded).toBe(100);
    expect(earnRes.whatsappNotification.status).toBe('failed');
    expect(earnRes.whatsappNotification.errorCode).toBe('131056');
    expect(earnRes.whatsappNotification.error).toContain('131056');

    const tx = await LoyaltyTransaction.findById(earnRes.transactionId);
    expect(tx.whatsappStatus).toBe('failed');
    expect(tx.whatsappErrorCode).toBe('131056');
    expect(tx.whatsappError).toContain('Meta Rate Limit');
    expect(tx.whatsappAttempts).toBe(1);
    expect(tx.whatsappPhoneNumberId).toBe('987654321012345');

    // Check sanitized template body parameters sent to Meta (no newlines & cleaned Bearer token)
    expect(global.fetch).toHaveBeenCalledTimes(1);
    const [fetchUrl, fetchOpts] = global.fetch.mock.calls[0];
    expect(fetchUrl).toContain('/987654321012345/messages');
    expect(fetchOpts.headers.Authorization).toBe('Bearer EAAGliveTestToken12345');
    const sentBody = JSON.parse(fetchOpts.body);
    expect(sentBody.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Rohan Verma',
      '100',
      'Pizza 47',
      '100',
    ]);

    // Verify GET /api/v1/loyalty/notifications?status=failed exposes the failed notification
    const listRes = await request(app)
      .get('/api/v1/loyalty/notifications?status=failed')
      .set('Authorization', `Bearer ${authToken}`);
    expect(listRes.status).toBe(200);
    expect(listRes.body.data).toHaveLength(1);
    expect(listRes.body.data[0].orderNumber).toBe('ORD-WA-FAIL-1');
    expect(listRes.body.data[0].whatsappErrorCode).toBe('131056');
  });

  test('2. Saves accepted wamid, handles Meta webhook failure/delivery, and retries without double-crediting', async () => {
    process.env.NODE_ENV = 'development';
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.accepted_001' }],
      }),
    });

    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-WA-HOOK-1',
      orderType: 'takeaway',
      customerName: 'Neha Singh',
      customerPhone: '9988776655',
      items: [{ name: 'Loaded Pizza', price: 800, quantity: 1 }],
      subtotal: 800,
      totalAmount: 800,
      status: 'completed',
      isPaid: true,
    });

    const earnRes = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(earnRes.cashbackAwarded).toBe(80);
    expect(earnRes.whatsappNotification.status).toBe('accepted');
    expect(earnRes.whatsappNotification.messageId).toBe('wamid.accepted_001');

    // Re-running order award skips without double-crediting and reports existing WA status
    const repeatAward = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(repeatAward.earned).toBe(false);
    expect(repeatAward.whatsappMessageId).toBe('wamid.accepted_001');

    // Simulate asynchronous Meta FAILED webhook callback (signed when appSecret is configured)
    const webhookBody = {
      entry: [
        {
          changes: [
            {
              value: {
                statuses: [
                  {
                    id: 'wamid.accepted_001',
                    status: 'failed',
                    recipient_id: '919988776655',
                    timestamp: String(Math.floor(Date.now() / 1000)),
                    errors: [
                      {
                        code: 131026,
                        title: 'Message undeliverable',
                        error_data: { details: 'Recipient number is not on WhatsApp' },
                      },
                    ],
                  },
                ],
              },
            },
          ],
        },
      ],
    };
    const rawWebhookBody = JSON.stringify(webhookBody);
    const webhookHeaders = { 'Content-Type': 'application/json' };
    if (whatsappService.appSecret) {
      webhookHeaders['x-hub-signature-256'] = `sha256=${crypto
        .createHmac('sha256', whatsappService.appSecret)
        .update(rawWebhookBody)
        .digest('hex')}`;
    }

    const hookRes = await request(app)
      .post('/api/v1/whatsapp/webhook')
      .set(webhookHeaders)
      .send(rawWebhookBody);
    expect(hookRes.status).toBe(200);

    let tx = await LoyaltyTransaction.findById(earnRes.transactionId);
    expect(tx.whatsappStatus).toBe('failed');
    expect(tx.whatsappErrorCode).toBe('131026');
    expect(tx.whatsappError).toContain('Recipient number is not on WhatsApp');
    expect(tx.whatsappError).toContain('131026');

    // Now retry the failed cashback notification via REST API
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.retry_002' }],
      }),
    });

    const retryRes = await request(app)
      .post(`/api/v1/loyalty/transactions/${earnRes.transactionId}/retry-notification`)
      .set('Authorization', `Bearer ${authToken}`)
      .send({});

    expect(retryRes.status).toBe(200);
    expect(retryRes.body.success).toBe(true);
    expect(retryRes.body.data.retried).toBe(true);
    expect(retryRes.body.data.customerCreditedAgain).toBe(false);
    expect(retryRes.body.data.notification.status).toBe('accepted');
    expect(retryRes.body.data.notification.messageId).toBe('wamid.retry_002');
    expect(retryRes.body.data.notification.attempts).toBe(2);

    // Assert customer cashback balance was NEVER credited a second time (still ₹80)
    const loyaltyProfile = await CustomerLoyalty.findOne({
      businessId,
      customerPhone: '9988776655',
    });
    expect(loyaltyProfile.cashbackBalance).toBe(80);
    expect(loyaltyProfile.totalCashbackEarned).toBe(80);

    // Simulate Meta DELIVERED webhook for the retried wamid
    await loyaltyService.processWebhookStatusUpdate({
      messageId: 'wamid.retry_002',
      status: 'delivered',
      timestamp: new Date(),
    });

    tx = await LoyaltyTransaction.findById(earnRes.transactionId);
    expect(tx.whatsappStatus).toBe('delivered');
    expect(tx.whatsappError).toBe('');
    expect(tx.whatsappErrorCode).toBe('');
    expect(tx.whatsappDeliveredAt).not.toBeNull();

    // Calling retry again without force skips cleanly
    const secondRetryRes = await request(app)
      .post(`/api/v1/loyalty/transactions/${earnRes.transactionId}/retry-notification`)
      .set('Authorization', `Bearer ${authToken}`)
      .send({});
    expect(secondRetryRes.status).toBe(200);
    expect(secondRetryRes.body.data.retried).toBe(false);
    expect(secondRetryRes.body.data.alreadySent).toBe(true);
    expect(secondRetryRes.body.data.customerCreditedAgain).toBe(false);

    // Performance recentActivity also surfaces whatsappStatus
    const perfRes = await request(app)
      .get('/api/v1/loyalty/performance?dateRange=All%20Time&programId=prog_cashback_wa')
      .set('Authorization', `Bearer ${authToken}`);
    expect(perfRes.status).toBe(200);
    const activity = perfRes.body.data.recentActivity || [];
    const matchedRow = activity.find((a) => a.orderNumber === 'ORD-WA-HOOK-1');
    expect(matchedRow).toBeDefined();
    expect(matchedRow.whatsappStatus).toBe('delivered');
    expect(matchedRow.whatsappMessageId).toBe('wamid.retry_002');
  });

  test('3. Retries historical untracked cashback transaction without crediting twice & preserves template error over 24h fallback error', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9123456789',
      customerName: 'Amit Kumar',
      cashbackBalance: 55,
      totalCashbackEarned: 55,
    });

    // Historical transaction created before WhatsApp tracking existed
    const legacyTx = await LoyaltyTransaction.create({
      businessId,
      customerPhone: '9123456789',
      orderNumber: 'ORD-NOV27-01',
      type: 'earn',
      programId: 'prog_cashback_wa',
      points: 55,
      discountAmount: 55,
      balanceAfter: 0,
      message: '[APNA POS] Congratulations! You earned ₹55 cashback.',
    });

    // First retry: all templates return 132000 (param mismatch), direct text returns 131047 (24h window)
    global.fetch = jest.fn().mockImplementation(async (_url, opts) => {
      const payload = JSON.parse(opts.body);
      if (payload.type === 'template') {
        return {
          ok: false,
          status: 400,
          json: async () => ({
            error: {
              message: 'Number of parameters does not match the expected number of params',
              code: 132000,
            },
          }),
        };
      }
      return {
        ok: false,
        status: 400,
        json: async () => ({
          error: {
            message: 'Re-engagement message: more than 24 hours have passed since customer last replied',
            code: 131047,
          },
        }),
      };
    });

    const failRetryRes = await request(app)
      .post(`/api/v1/loyalty/transactions/${legacyTx._id}/retry-notification`)
      .set('Authorization', `Bearer ${authToken}`)
      .send({});

    expect(failRetryRes.status).toBe(200);
    expect(failRetryRes.body.success).toBe(false);
    expect(failRetryRes.body.data.customerCreditedAgain).toBe(false);
    // Template error 132000 must be surfaced cleanly rather than being overwritten by 24h text 131047
    expect(failRetryRes.body.data.notification.errorCode).toBe('132000');

    const refreshedCustomer = await CustomerLoyalty.findOne({ businessId, customerPhone: '9123456789' });
    expect(refreshedCustomer.cashbackBalance).toBe(55);
    expect(refreshedCustomer.totalCashbackEarned).toBe(55);
  });

  test('4. Concurrent awardPointsForCompletedOrder calls credit cashback once and send only one WhatsApp message', async () => {
    process.env.NODE_ENV = 'development';
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.concurrent_single_001' }],
      }),
    });

    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-CONCURRENT-1',
      orderType: 'dineIn',
      customerName: 'Chandan',
      customerPhone: '9709593705',
      items: [{ name: 'Farmhouse Pizza', price: 1000, quantity: 1 }],
      subtotal: 1000,
      totalAmount: 1000,
      status: 'completed',
      isPaid: true,
    });

    const [res1, res2] = await Promise.all([
      loyaltyService.awardPointsForCompletedOrder(businessId, order),
      loyaltyService.awardPointsForCompletedOrder(businessId, order),
    ]);

    const earnedCount = [res1, res2].filter((r) => r.earned === true).length;
    expect(earnedCount).toBe(1);
    expect(global.fetch).toHaveBeenCalledTimes(1);

    const earnTxs = await LoyaltyTransaction.find({ businessId, orderId: order._id, type: 'earn' });
    expect(earnTxs).toHaveLength(1);
    expect(earnTxs[0].discountAmount).toBe(100);

    const profile = await CustomerLoyalty.findOne({ businessId, customerPhone: '9709593705' });
    expect(profile.cashbackBalance).toBe(100);
    expect(profile.totalCashbackEarned).toBe(100);
  });

  test('5. Meta webhook 130429 schedules automatic cashback retry without double-crediting', async () => {
    process.env.NODE_ENV = 'development';
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.rate_130429_1' }],
      }),
    });

    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-RATE-LIMIT-1',
      orderType: 'dineIn',
      customerName: 'Chandan',
      customerPhone: '9709593705',
      items: [{ name: 'Farmhouse Pizza', price: 500, quantity: 1 }],
      subtotal: 500,
      totalAmount: 500,
      status: 'completed',
      isPaid: true,
    });

    const earnRes = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(earnRes.whatsappNotification.messageId).toBe('wamid.rate_130429_1');

    await loyaltyService.processWebhookStatusUpdate({
      messageId: 'wamid.rate_130429_1',
      status: 'failed',
      timestamp: new Date(),
      errors: [
        {
          code: 130429,
          title: 'Rate limit hit',
          error_data: {
            details: 'Message failed to send because there were too many messages sent from this phone number in a short period of time.',
          },
        },
      ],
    });

    let tx = await LoyaltyTransaction.findById(earnRes.transactionId);
    expect(tx.whatsappStatus).toBe('failed');
    expect(tx.whatsappErrorCode).toBe('130429');
    expect(tx.whatsappMetadata.nextRetryAt).toBeTruthy();
    expect(tx.whatsappMetadata.autoRetryCount).toBe(1);

    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.rate_130429_retry_ok' }],
      }),
    });

    const processed = await loyaltyService.processPendingCashbackRetries(new Date(Date.now() + 6 * 60 * 1000));
    expect(processed).toBe(1);

    tx = await LoyaltyTransaction.findById(earnRes.transactionId);
    expect(tx.whatsappStatus).toBe('accepted');
    expect(tx.whatsappMessageId).toBe('wamid.rate_130429_retry_ok');

    const profile = await CustomerLoyalty.findOne({ businessId, customerPhone: '9709593705' });
    expect(profile.cashbackBalance).toBe(50);
  });

  test('6. sendLoyaltyRedemptionOtp never exposes OTP in message or otpDebug outside test env', async () => {
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9876501234',
      customerName: 'Customer',
      cashbackBalance: 200,
      totalCashbackEarned: 200,
    });

    process.env.NODE_ENV = 'production';
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ messages: [{ id: 'wamid.otp_1' }] }),
    });

    const res = await loyaltyService.sendLoyaltyRedemptionOtp(businessId, '9876501234', {
      stageId: 'cashback_custom',
      pointsToRedeem: 50,
      amountToRedeem: 50,
    });

    expect(res.success).toBe(true);
    expect(res.otpDebug).toBeUndefined();
    expect(res.message).not.toMatch(/OTP generated:/i);
    expect(res.message).not.toMatch(/\b\d{4}\b/);
  });

  test('7. Routes loyalty cashback WhatsApp notifications to Apna POSS header or selected connected business header', async () => {
    process.env.NODE_ENV = 'development';
    const origWaPhoneId = process.env.WHATSAPP_PHONE_NUMBER_ID;
    const origWaToken = process.env.WHATSAPP_ACCESS_TOKEN;
    process.env.WHATSAPP_PHONE_NUMBER_ID = '777000111222333';
    process.env.WHATSAPP_ACCESS_TOKEN = 'EAAGCompanyApnaPossToken';
    try {
      // A) Disconnected business -> GET /loyalty/channels returns Apna POSS connected & rejects disconnected business header
    await Business.updateOne(
      { _id: businessId },
      {
        $set: {
          'whatsappSettings.enabled': false,
          'whatsappSettings.phoneNumberId': '',
          'whatsappSettings.accessToken': '',
        },
      }
    );

    const chRes = await request(app)
      .get('/api/v1/loyalty/channels')
      .set('Authorization', `Bearer ${authToken}`);
    expect(chRes.status).toBe(200);
    expect(chRes.body.data.find((c) => c.id === 'business_whatsapp')?.connected).toBe(false);
    expect(chRes.body.data.find((c) => c.id === 'softcode_shared')).toMatchObject({
      id: 'softcode_shared',
      headerName: 'Apna POSS',
      connected: true,
      isCompanyChannel: true,
    });

    await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: 'Disconnected Header Test',
        cashbackType: 'fixed',
        cashbackAmount: 40,
        minimumOrder: 100,
        metaChannel: 'business_whatsapp',
        metaChannelType: 'business_whatsapp',
        isActive: true,
        status: 'active',
      })
      .expect(400);

    // Save program using Apna POSS company header
    const apnaCreateRes = await request(app)
      .post('/api/v1/loyalty/programs')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: 'Apna POSS Cashback',
        cashbackType: 'fixed',
        cashbackAmount: 40,
        minimumOrder: 100,
        metaChannel: 'softcode_shared',
        metaChannelType: 'softcode_shared',
        metaChannelHeader: 'Apna POSS',
        isActive: true,
        status: 'active',
      });
    expect(apnaCreateRes.status).toBe(200);

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ messaging_product: 'whatsapp', messages: [{ id: 'wamid.apna_poss_1' }] }),
    });

    const orderApna = await Order.create({
      businessId,
      orderNumber: 'ORD-APNA-HDR-1',
      orderType: 'dineIn',
      customerName: 'Vikram',
      customerPhone: '9876543211',
      items: [{ name: 'Pizza', price: 500, quantity: 1 }],
      subtotal: 500,
      totalAmount: 500,
      status: 'completed',
      isPaid: true,
    });

    const earnApna = await loyaltyService.awardPointsForCompletedOrder(businessId, orderApna);
    expect(earnApna.earned).toBe(true);
    expect(earnApna.whatsappNotification.phoneNumberId).toBe('777000111222333');
    expect(earnApna.whatsappNotification.messageHeader).toBe('Apna POSS');
    const [apnaUrl, apnaOpts] = global.fetch.mock.calls[0];
    expect(apnaUrl).toContain('/777000111222333/messages');
    expect(apnaOpts.headers.Authorization).toBe('Bearer EAAGCompanyApnaPossToken');
    expect(JSON.parse(apnaOpts.body).template.components[0].parameters[2].text).toBe('Apna POSS');

    // B) Connected business with multiple headers -> selecting custom header sends through that header's phoneNumberId
    await Business.updateOne(
      { _id: businessId },
      {
        $set: {
          'whatsappSettings.enabled': true,
          'whatsappSettings.phoneNumberId': '111222333444555',
          'whatsappSettings.accessToken': 'Bearer EAAGMerchantHeaderToken',
          'metaPartnerSettings.isPartnerManaged': true,
          'metaPartnerSettings.channels': [
            {
              channelId: 'hdr_main',
              name: 'Pizza 47 Main',
              phoneNumber: '+919990001111',
              phoneNumberId: '111222333444555',
              wabaId: '222333444555',
              isActive: true,
              status: 'ACTIVE',
            },
            {
              channelId: 'hdr_vip',
              name: 'Pizza 47 VIP',
              phoneNumber: '+919990002222',
              phoneNumberId: '999888777666555',
              wabaId: '222333444555',
              isActive: true,
              status: 'ACTIVE',
            },
          ],
        },
      }
    );

    const chConnectedRes = await request(app)
      .get('/api/v1/loyalty/channels')
      .set('Authorization', `Bearer ${authToken}`);
    expect(chConnectedRes.status).toBe(200);
    expect(chConnectedRes.body.data.map((c) => c.headerName)).toEqual([
      'Pizza 47 Main',
      'Pizza 47 VIP',
      'Apna POSS',
    ]);

    await request(app)
      .put('/api/v1/loyalty/programs/prog_cashback_wa')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: 'VIP Cashback',
        cashbackType: 'fixed',
        cashbackAmount: 40,
        minimumOrder: 100,
        metaChannel: 'business_channel:hdr_vip',
        metaChannelType: 'business_whatsapp',
        metaChannelHeader: 'Pizza 47 VIP',
        isActive: true,
        status: 'active',
      })
      .expect(200);

    global.fetch.mockClear();
    const orderVip = await Order.create({
      businessId,
      orderNumber: 'ORD-VIP-HDR-2',
      orderType: 'delivery',
      customerName: 'Ananya',
      customerPhone: '9876543212',
      items: [{ name: 'Pasta', price: 500, quantity: 1 }],
      subtotal: 500,
      totalAmount: 500,
      status: 'completed',
      isPaid: true,
    });

    const earnVip = await loyaltyService.awardPointsForCompletedOrder(businessId, orderVip);
    expect(earnVip.earned).toBe(true);
    expect(earnVip.whatsappNotification.phoneNumberId).toBe('999888777666555');
    expect(earnVip.whatsappNotification.messageHeader).toBe('Pizza 47 VIP');
    const [vipUrl, vipOpts] = global.fetch.mock.calls[0];
    expect(vipUrl).toContain('/999888777666555/messages');
    expect(vipOpts.headers.Authorization).toBe('Bearer EAAGMerchantHeaderToken');
    expect(JSON.parse(vipOpts.body).template.components[0].parameters[2].text).toBe('Pizza 47 VIP');
    } finally {
      if (origWaPhoneId === undefined) delete process.env.WHATSAPP_PHONE_NUMBER_ID;
      else process.env.WHATSAPP_PHONE_NUMBER_ID = origWaPhoneId;
      if (origWaToken === undefined) delete process.env.WHATSAPP_ACCESS_TOKEN;
      else process.env.WHATSAPP_ACCESS_TOKEN = origWaToken;
    }
  });

  test('6. Order with cashback redemption + earn sends ONLY loyalty_cashback_redeemed Utility template with redeemed, earned, and updated balance', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9811112222',
      customerName: 'Karan Mehta',
      cashbackBalance: 98.81,
      totalCashbackEarned: 98.81,
      totalVisits: 2,
    });

    // Program gives 5% cashback on orders >= ₹100
    await request(app)
      .put('/api/v1/loyalty/programs/prog_cashback_wa')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: '5% Cashback',
        cashbackType: 'percentage',
        cashbackPercentage: 5,
        minimumOrder: 100,
        maximumCashback: 500,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.redeem_combined_1' }],
      }),
    });

    // Order payable ₹400 after ₹60 cashback redemption => earns 5% = ₹20; final balance = 98.81 - 60 + 20 = 58.81
    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-REDEEM-EARN-1',
      orderType: 'dineIn',
      customerName: 'Karan Mehta',
      customerPhone: '9811112222',
      items: [{ name: 'Farmhouse Pizza', price: 460, quantity: 1 }],
      subtotal: 460,
      discountAmount: 60,
      loyaltyDiscountAmount: 60,
      loyaltyPointsRedeemed: 60,
      loyaltyStageId: 'cashback_custom',
      loyaltyRedeemed: true,
      totalAmount: 400,
      status: 'completed',
      isPaid: true,
    });

    const settleRes = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(settleRes.earned).toBe(true);
    expect(settleRes.redeemed).toBe(true);
    expect(settleRes.cashbackRedeemed).toBe(60);
    expect(settleRes.cashbackAwarded).toBe(20);
    expect(settleRes.newCashbackBalance).toBe(58.81);
    expect(settleRes.whatsappNotification.kind).toBe('redeem');
    expect(settleRes.whatsappNotification.templateName).toBe('loyalty_cashback_redeemed:en_US');

    // Only ONE WhatsApp template call made (loyalty_cashback_redeemed) — never duplicate earn message
    expect(global.fetch).toHaveBeenCalledTimes(1);
    const sentPayload = JSON.parse(global.fetch.mock.calls[0][1].body);
    expect(sentPayload.template.name).toBe('loyalty_cashback_redeemed');
    expect(sentPayload.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Pizza 47',
      '60',
      '20',
      '58.81',
    ]);

    // Legacy fallback redeemLoyaltyPoints call on same order is idempotent (no second deduction, no second WA)
    const fallbackRedeem = await loyaltyService.redeemLoyaltyPoints(
      businessId,
      '9811112222',
      order._id.toString(),
      'cashback_custom',
      60,
      60,
      'ORD-REDEEM-EARN-1'
    );
    expect(fallbackRedeem.alreadyRedeemed).toBe(true);
    expect(fallbackRedeem.remainingCashbackBalance).toBe(58.81);
    expect(global.fetch).toHaveBeenCalledTimes(1);

    const cl = await CustomerLoyalty.findOne({ businessId, customerPhone: '9811112222' });
    expect(cl.cashbackBalance).toBe(58.81);

    // Earn transaction's separate WA must stay suppressed (not_applicable)
    const earnTx = await LoyaltyTransaction.findOne({ businessId, orderId: order._id, type: 'earn' });
    const redeemTx = await LoyaltyTransaction.findOne({ businessId, orderId: order._id, type: 'redeem' });
    expect(earnTx.whatsappStatus).toBe('not_applicable');
    expect(earnTx.whatsappMetadata.suppressedByRedeemNotification).toBe(true);
    expect(redeemTx.whatsappTemplateName).toBe('loyalty_cashback_redeemed:en_US');
    expect(redeemTx.whatsappMetadata.cashbackRedeemed).toBe(60);
    expect(redeemTx.whatsappMetadata.cashbackEarned).toBe(20);
    expect(redeemTx.whatsappMetadata.availableBalance).toBe(58.81);
  });

  test('7. Redeem-only order (earned=0) sends loyalty_cashback_redeemed and retry works without double-deducting', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9833334444',
      customerName: 'Pooja Nair',
      cashbackBalance: 120,
      totalCashbackEarned: 120,
      totalVisits: 3,
    });

    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: false,
      status: 429,
      json: async () => ({ error: { code: 131056, message: 'Rate limited' } }),
    });

    // Order total ₹80 < ₹100 minimumOrder -> earns 0 cashback, redeems ₹60
    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-REDEEM-ONLY-1',
      orderType: 'takeaway',
      customerName: 'Pooja Nair',
      customerPhone: '9833334444',
      items: [{ name: 'Garlic Bread', price: 140, quantity: 1 }],
      subtotal: 140,
      discountAmount: 60,
      loyaltyDiscountAmount: 60,
      loyaltyPointsRedeemed: 60,
      loyaltyStageId: 'cashback_custom',
      loyaltyRedeemed: true,
      totalAmount: 80,
      status: 'completed',
      isPaid: true,
    });

    const settleRes = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
    expect(settleRes.earned).toBe(false);
    expect(settleRes.redeemed).toBe(true);
    expect(settleRes.cashbackRedeemed).toBe(60);
    expect(settleRes.newCashbackBalance).toBe(60);
    expect(settleRes.whatsappNotification.status).toBe('failed');

    const failSent = JSON.parse(global.fetch.mock.calls[0][1].body);
    expect(failSent.template.name).toBe('loyalty_cashback_redeemed');
    expect(failSent.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Pizza 47',
      '60',
      '0',
      '60',
    ]);

    // Retry failed redeem notification without deducting twice
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.redeem_retry_1' }],
      }),
    });

    const retryRes = await request(app)
      .post(`/api/v1/loyalty/transactions/${settleRes.transactionId}/retry-notification`)
      .set('Authorization', `Bearer ${authToken}`)
      .send({});

    expect(retryRes.status).toBe(200);
    expect(retryRes.body.success).toBe(true);
    expect(retryRes.body.data.type).toBe('redeem');
    expect(retryRes.body.data.notification.templateName).toBe('loyalty_cashback_redeemed:en_US');

    const cl = await CustomerLoyalty.findOne({ businessId, customerPhone: '9833334444' });
    expect(cl.cashbackBalance).toBe(60);
    expect(cl.totalCashbackRedeemed).toBe(60);
  });

  test('8. POST /api/v1/orders with loyaltyDiscountAmount settles cashback and sends loyalty_cashback_redeemed; earn-only order sends loyalty_cashback_earned', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9844445555',
      customerName: 'Vikram Gill',
      cashbackBalance: 100,
      totalCashbackEarned: 100,
      totalVisits: 2,
    });

    await request(app)
      .put('/api/v1/loyalty/programs/prog_cashback_wa')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        id: 'prog_cashback_wa',
        type: 'cashback',
        title: '10% Cashback',
        cashbackType: 'percentage',
        cashbackPercentage: 10,
        minimumOrder: 100,
        maximumCashback: 500,
        isActive: true,
        status: 'active',
      })
      .expect(200);

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.order_api_1' }],
      }),
    });

    // A) Order with cashback redemption sends loyalty_cashback_redeemed
    const orderRes = await request(app)
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        orderNumber: 'ORD-API-REDEEM-1',
        orderType: 'takeaway',
        status: 'completed',
        isPaid: true,
        paymentStatus: 'paid',
        paymentMethod: 'Cash',
        customerName: 'Vikram Gill',
        customerPhone: '9844445555',
        items: [{ name: 'Farmhouse Pizza', price: 360, quantity: 1 }],
        subtotal: 360,
        discountAmount: 60,
        loyaltyDiscountAmount: 60,
        loyaltyPointsRedeemed: 60,
        loyaltyStageId: 'cashback_custom',
        totalAmount: 300,
      });

    expect(orderRes.status).toBe(201);
    // Allow non-blocking post-order loyalty hook to finish
    await new Promise((r) => setTimeout(r, 250));

    expect(global.fetch).toHaveBeenCalledTimes(1);
    const redeemSent = JSON.parse(global.fetch.mock.calls[0][1].body);
    expect(redeemSent.template.name).toBe('loyalty_cashback_redeemed');
    // Balance: 100 - 60 redeemed + 30 earned (10% of 300) = 70
    expect(redeemSent.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Pizza 47',
      '60',
      '30',
      '70',
    ]);

    // B) Next earn-only order sends loyalty_cashback_earned (never loyalty_cashback_redeemed)
    global.fetch.mockClear();
    const earnOnlyRes = await request(app)
      .post('/api/v1/orders')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        orderNumber: 'ORD-API-EARN-2',
        orderType: 'takeaway',
        status: 'completed',
        isPaid: true,
        paymentStatus: 'paid',
        paymentMethod: 'UPI',
        customerName: 'Vikram Gill',
        customerPhone: '9844445555',
        items: [{ name: 'Margherita', price: 500, quantity: 1 }],
        subtotal: 500,
        totalAmount: 500,
      });

    expect(earnOnlyRes.status).toBe(201);
    await new Promise((r) => setTimeout(r, 250));

    expect(global.fetch).toHaveBeenCalledTimes(1);
    const earnSent = JSON.parse(global.fetch.mock.calls[0][1].body);
    expect(earnSent.template.name).toBe('loyalty_cashback_earned');
    // Balance: 70 + 50 earned (10% of 500) = 120
    expect(earnSent.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Vikram Gill',
      '50',
      'Pizza 47',
      '120',
    ]);
  });

  test('9. Removes legacy order_cashback_update mapping from cashback earn dispatch', async () => {
    process.env.NODE_ENV = 'development';
    global.fetch = jest.fn().mockImplementation(async (_url, opts) => {
      const payload = JSON.parse(opts.body);
      if (payload.type === 'template') {
        return {
          ok: false,
          status: 400,
          json: async () => ({
            error: {
              message: 'Template name does not exist in the translation',
              code: 132001,
            },
          }),
        };
      }
      return {
        ok: false,
        status: 400,
        json: async () => ({
          error: {
            message: 'Re-engagement message: more than 24 hours have passed since customer last replied',
            code: 131047,
          },
        }),
      };
    });

    const result = await whatsappService.sendLoyaltyCashbackEarnedMessage({
      to: '9876543210',
      customerName: 'Sonia Kapoor',
      businessName: 'Pizza 47',
      cashbackEarned: 45,
      availableBalance: 95,
      orderNumber: 'ORD-NO-OLD-TPL',
    });

    expect(result.success).toBe(false);
    const attemptedTemplates = global.fetch.mock.calls
      .map(([, opts]) => JSON.parse(opts.body))
      .filter((b) => b.type === 'template')
      .map((b) => `${b.template.name}:${b.template.language.code}`);

    expect(attemptedTemplates).toEqual([
      'loyalty_cashback_earned:en_US',
      'loyalty_cashback_earned:en',
    ]);
    expect(attemptedTemplates.some((t) => t.startsWith('order_cashback_update'))).toBe(false);
  });

  test('10. Settling KOT with newly entered customerPhone and loyaltyDiscountAmount sends loyalty_cashback_redeemed to that number', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9855556666',
      customerName: 'Neha Verma',
      cashbackBalance: 100,
      totalCashbackEarned: 100,
      totalVisits: 1,
    });

    const kotOrder = await Order.create({
      businessId,
      orderNumber: 'ORD-KOT-SETTLE-1',
      orderType: 'dineIn',
      tableNumber: 'T3',
      status: 'preparing',
      isPaid: false,
      paymentStatus: 'pending',
      items: [{ name: 'Paneer Pizza', price: 350, quantity: 1 }],
      subtotal: 350,
      totalAmount: 350,
    });

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.kot_settle_redeem_1' }],
      }),
    });

    const settleRes = await request(app)
      .post(`/api/v1/orders/${kotOrder._id}/settle`)
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        paymentMethod: 'UPI',
        customerName: 'Neha Verma',
        customerPhone: '+91 9855556666',
        loyaltyDiscountAmount: 50,
        loyaltyPointsRedeemed: 50,
        loyaltyStageId: 'cashback_custom',
        discountAmount: 50,
        totalAmount: 300,
      });

    expect(settleRes.status).toBe(200);
    await new Promise((r) => setTimeout(r, 250));

    expect(global.fetch).toHaveBeenCalledTimes(1);
    const sent = JSON.parse(global.fetch.mock.calls[0][1].body);
    expect(sent.to).toBe('919855556666');
    expect(sent.template.name).toBe('loyalty_cashback_redeemed');
    // Balance: 100 - 50 redeemed + 30 earned (10% of 300) = 80
    expect(sent.template.components[0].parameters.map((p) => p.text)).toEqual([
      'Pizza 47',
      '50',
      '30',
      '80',
    ]);
  });

  test('11. Concurrent awardPointsForCompletedOrder and redeemLoyaltyPoints with local orderId serialize cleanly', async () => {
    process.env.NODE_ENV = 'development';
    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9866667777',
      customerName: 'Arjun',
      cashbackBalance: 120,
      totalCashbackEarned: 120,
      totalVisits: 2,
    });

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.concurrent_redeem_1' }],
      }),
    });

    const order = await Order.create({
      businessId,
      orderNumber: 'ORD-RACE-SAFE-1',
      orderType: 'takeaway',
      customerName: 'Arjun',
      customerPhone: '9866667777',
      items: [{ name: 'Pasta', price: 250, quantity: 1 }],
      subtotal: 250,
      discountAmount: 50,
      loyaltyDiscountAmount: 50,
      loyaltyPointsRedeemed: 50,
      loyaltyStageId: 'cashback_custom',
      loyaltyRedeemed: true,
      totalAmount: 200,
      status: 'completed',
      isPaid: true,
    });

    await Promise.all([
      loyaltyService.awardPointsForCompletedOrder(businessId, order),
      loyaltyService.redeemLoyaltyPoints(
        businessId,
        '9866667777',
        'ord_local_temp_123',
        'cashback_custom',
        50,
        50,
        'ORD-RACE-SAFE-1'
      ),
    ]);

    expect(global.fetch).toHaveBeenCalledTimes(1);
    const cl = await CustomerLoyalty.findOne({ businessId, customerPhone: '9866667777' });
    // Started 120 - 50 redeemed + 20 earned (10% of 200) = 90
    expect(cl.cashbackBalance).toBe(90);
    expect(cl.totalCashbackRedeemed).toBe(50);

    const redeemTxs = await LoyaltyTransaction.find({ businessId, orderNumber: 'ORD-RACE-SAFE-1', type: 'redeem' });
    expect(redeemTxs).toHaveLength(1);
  });
});
