const crypto = require('crypto');
const request = require('supertest');
const app = require('../src/app');
const Business = require('../src/models/Business');
const CustomerLoyalty = require('../src/models/CustomerLoyalty');
const NotificationModule = require('../src/models/Notification');
const Notification = NotificationModule.Notification || NotificationModule;
const loyaltyService = require('../src/services/loyaltyService');
const whatsappService = require('../src/services/whatsappService');
const grantBusinessAccess = require('./helpers/grantBusinessAccess');
require('./setup');

describe('Loyalty Redeem OTP Meta Dispatch, Failure Propagation & Webhook Tracking', () => {
  let authToken;
  let businessId;
  const origEnv = process.env.NODE_ENV;
  const origFetch = global.fetch;

  beforeEach(async () => {
    process.env.NODE_ENV = 'test';
    const regRes = await request(app).post('/api/v1/auth/register').send({
      name: 'Pizza 47 Owner',
      email: 'redeem_otp_owner@apnapos.com',
      password: 'SecurePassword@123',
      phone: '9822224444',
      companyName: 'Pizza 47',
    });
    authToken = regRes.body.data.accessToken;
    await grantBusinessAccess(authToken);

    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${authToken}`);
    businessId = meRes.body.data.business._id || meRes.body.data.business.id;

    await Business.updateOne(
      { _id: businessId },
      {
        $set: {
          'whatsappSettings.enabled': true,
          'whatsappSettings.phoneNumberId': '1284061438133660',
          'whatsappSettings.accessToken': 'Bearer EAAGliveOtpToken12345',
          'whatsappSettings.appSecret': 'test_app_secret_otp_123',
        },
      }
    );

    await CustomerLoyalty.create({
      businessId,
      customerPhone: '9876501234',
      customerName: 'Aarav',
      cashbackBalance: 200,
      totalCashbackEarned: 200,
    });
  });

  afterEach(() => {
    process.env.NODE_ENV = origEnv;
    global.fetch = origFetch;
    jest.restoreAllMocks();
  });

  test('1. Dispatches apna_pos_auth_otp (en) first on a single API call and matches leading-0 phone variants', async () => {
    process.env.NODE_ENV = 'production';
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.otp_single_en_1' }],
      }),
    });

    const res = await request(app)
      .post('/api/v1/loyalty/send-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: '09876501234',
        stageId: 'cashback_custom',
        amountToRedeem: 50,
      });

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.whatsappDispatched).toBe(true);
    expect(res.body.data.whatsappMessageId).toBe('wamid.otp_single_en_1');
    expect(res.body.data.whatsappTemplateName).toBe('apna_pos_auth_otp:en');

    // Only 1 Meta API call — did not burn quota on missing loyalty_redemption_otp / en_US first
    expect(global.fetch).toHaveBeenCalledTimes(1);
    const [, reqInit] = global.fetch.mock.calls[0];
    const body = JSON.parse(reqInit.body);
    expect(body.to).toBe('919876501234');
    expect(body.template.name).toBe('apna_pos_auth_otp');
    expect(body.template.language.code).toBe('en');

    const notif = await Notification.findOne({ businessId }).sort({ createdAt: -1 }).lean();
    expect(notif.title).toBe('[APNA POS] Loyalty Redemption OTP');
    expect(notif.metadata.whatsappMessageId).toBe('wamid.otp_single_en_1');
    expect(notif.metadata.whatsappStatus).toBe('accepted');
  });

  test('2. Surfaces Meta payment/funds block (131042) immediately without 131047 masking or faking OTP success', async () => {
    process.env.NODE_ENV = 'production';
    global.fetch = jest.fn().mockResolvedValue({
      ok: false,
      status: 400,
      json: async () => ({
        error: {
          code: 131042,
          message: 'Business eligibility payment issue',
          error_data: {
            details: 'Message failed to send because there were one or more errors related to your payment method.',
          },
        },
      }),
    });

    const res = await request(app)
      .post('/api/v1/loyalty/send-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: '+91 9876501234',
        stageId: 'cashback_custom',
        amountToRedeem: 50,
      });

    expect(res.status).toBe(400);
    expect(res.body.success).toBe(false);
    expect(res.body.error.code).toBe('131042');
    expect(res.body.error.message).toContain('Meta Payment / Funds Issue (Code 131042)');
    expect(res.body.error.message).not.toContain('24-Hour Policy');

    // Fatal code 131042 stops immediately after 1 Meta request
    expect(global.fetch).toHaveBeenCalledTimes(1);

    // Dead undelivered OTP is cleared from customer loyalty account
    const profile = await CustomerLoyalty.findOne({ businessId, customerPhone: '9876501234' });
    expect(profile.activeOtp).toBeNull();

    // Audit notification explicitly records failed status & Meta error code
    const notif = await Notification.findOne({ businessId }).sort({ createdAt: -1 }).lean();
    expect(notif.title).toBe('[APNA POS] Loyalty Redemption OTP Failed');
    expect(notif.metadata.whatsappStatus).toBe('failed');
    expect(notif.metadata.whatsappErrorCode).toBe('131042');
  });

  test('3. Template parameter/other failure is never masked by 24h direct-text 131047 fallback error', async () => {
    process.env.NODE_ENV = 'production';
    global.fetch = jest
      .fn()
      // 4 template attempts fail with 132000 (non-fatal template error -> continues candidates + direct text)
      .mockResolvedValueOnce({
        ok: false,
        status: 400,
        json: async () => ({ error: { code: 132000, message: 'Number of parameters does not match the expected number of params' } }),
      })
      .mockResolvedValueOnce({
        ok: false,
        status: 400,
        json: async () => ({ error: { code: 132001, message: 'Template name does not exist in the translation' } }),
      })
      .mockResolvedValueOnce({
        ok: false,
        status: 400,
        json: async () => ({ error: { code: 132001, message: 'Template name does not exist in the translation' } }),
      })
      .mockResolvedValueOnce({
        ok: false,
        status: 400,
        json: async () => ({ error: { code: 132001, message: 'Template name does not exist in the translation' } }),
      })
      // Direct text fallback hits 131047 outside 24h window
      .mockResolvedValueOnce({
        ok: false,
        status: 400,
        json: async () => ({ error: { code: 131047, message: 'Re-engagement message' } }),
      });

    await expect(
      loyaltyService.sendLoyaltyRedemptionOtp(businessId, '9876501234', {
        stageId: 'cashback_custom',
        amountToRedeem: 50,
      })
    ).rejects.toMatchObject({
      code: '132000',
    });
  });

  test('4. Webhook async failure updates accepted OTP Notification with Meta error details', async () => {
    process.env.NODE_ENV = 'production';
    global.fetch = jest.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.otp_webhook_async_1' }],
      }),
    });

    await loyaltyService.sendLoyaltyRedemptionOtp(businessId, '9876501234', {
      stageId: 'cashback_custom',
      amountToRedeem: 50,
    });

    const webhookBody = {
      object: 'whatsapp_business_account',
      entry: [
        {
          changes: [
            {
              value: {
                statuses: [
                  {
                    id: 'wamid.otp_webhook_async_1',
                    status: 'failed',
                    recipient_id: '919876501234',
                    errors: [
                      {
                        code: 130429,
                        title: 'Rate limit hit',
                        error_data: {
                          details: 'Message failed to send because there were too many messages sent from this phone number in a short period of time.',
                        },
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

    const notif = await Notification.findOne({ 'metadata.whatsappMessageId': 'wamid.otp_webhook_async_1' }).lean();
    expect(notif.title).toBe('[APNA POS] Loyalty Redemption OTP Failed');
    expect(notif.metadata.whatsappStatus).toBe('failed');
    expect(notif.metadata.whatsappErrorCode).toBe('130429');
    expect(notif.metadata.whatsappError).toContain('too many messages sent');
  });

  test('5. Fast lean verify-otp validates sent OTP, /redeem clears activeOtp atomically, and blocks replay', async () => {
    process.env.NODE_ENV = 'production';
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({
        messaging_product: 'whatsapp',
        messages: [{ id: 'wamid.otp_verify_fast_1' }],
      }),
    });

    const sendRes = await request(app)
      .post('/api/v1/loyalty/send-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: '+91 9876501234',
        stageId: 'cashback_custom',
        amountToRedeem: 50,
      });

    expect(sendRes.status).toBe(200);
    const [, reqInit] = global.fetch.mock.calls[0];
    const body = JSON.parse(reqInit.body);
    const sentOtp = body.template.components[0].parameters[0].text;
    expect(sentOtp).toMatch(/^\d{4}$/);

    const badVerifyRes = await request(app)
      .post('/api/v1/loyalty/verify-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: '+91 9876501234', otp: '0000' });
    expect(badVerifyRes.status).toBe(400);

    const verifyRes = await request(app)
      .post('/api/v1/loyalty/verify-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: '+91 9876501234', otp: sentOtp });

    expect(verifyRes.status).toBe(200);
    expect(verifyRes.body.data.verified).toBe(true);
    expect(verifyRes.body.data.discountAmount).toBe(50);

    const redeemRes = await request(app)
      .post('/api/v1/loyalty/redeem')
      .set('Authorization', `Bearer ${authToken}`)
      .send({
        phone: '+91 9876501234',
        orderId: `ord_verify_fast_${Date.now()}`,
        stageId: 'cashback_custom',
        discountAmount: 50,
        pointsToRedeem: 50,
      });
    expect(redeemRes.status).toBe(200);

    const profile = await CustomerLoyalty.findOne({ businessId, customerPhone: '9876501234' }).lean();
    expect(profile.activeOtp).toBeNull();

    const replayRes = await request(app)
      .post('/api/v1/loyalty/verify-otp')
      .set('Authorization', `Bearer ${authToken}`)
      .send({ phone: '+91 9876501234', otp: sentOtp });
    expect(replayRes.status).toBe(400);
  });
});
