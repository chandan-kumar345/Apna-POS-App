const request = require('supertest');
require('./setup');
const app = require('../src/app');
const User = require('../src/models/User');
const Business = require('../src/models/Business');
const Product = require('../src/models/Product');
const Order = require('../src/models/Order');
const tokenService = require('../src/services/tokenService');
const paymentSettingsService = require('../src/services/paymentSettingsService');

describe('Payment Settings API, Resolution Engine & Storefront Integration', () => {
  let user;
  let token;
  let business;
  let product;

  beforeEach(async () => {
    user = await User.create({
      email: `pay_${Date.now()}@apnapos.com`,
      passwordHash: 'hashed_password_123',
      phone: '9709593705',
      role: 'owner',
    });

    business = await Business.create({
      ownerId: user._id,
      profile: {
        name: 'Royal Biryani',
        companyName: 'Royal Biryani Kitchen',
        slug: `royal-biryani-${Date.now()}`,
        phone: '9709593705',
      },
      orderSettings: {
        services: { dineIn: true, takeaway: true, delivery: true },
        tax: { type: 'gst', percentage: 5, gstNumber: '07AAAAA0000A1Z5' },
        upiId: '9709593705@ybl',
        tableCount: 10,
      },
    });

    user.businessId = business._id;
    await user.save();

    product = await Product.create({
      businessId: business._id,
      name: 'Hyderabadi Dum Biryani',
      category: 'Main',
      price: 500,
      isAvailable: true,
    });

    token = tokenService.generateAccessToken(user);
  });

  describe('Pure payment resolution & validation engine', () => {
    test('normalizes channel defaults and hydrates legacy UPI ID', () => {
      const normalized = paymentSettingsService.normalizePaymentSettings(business);
      expect(normalized.configured).toBe(false);
      expect(normalized.activeScope).toBe('profile');
      expect(normalized.upiOptions).toContain('9709593705@ybl');
      expect(normalized.channels.profile.payAtStore.enabled).toBe(true);
      expect(normalized.channels.profile.onlinePayment.enabled).toBe(true);
      expect(normalized.channels.profile.onlinePayment.upiId).toBe('9709593705@ybl');
      expect(normalized.channels.profile.cod.limit).toBe(2000);
      expect(normalized.channels.profile.defaultMethod).toBe('online_payment');
      expect(normalized.channels.table_qr.defaultMethod).toBe('pay_at_store');
    });

    test('enforces COD limit, calculates COD surcharge, and filters showSelectedOnly mode', () => {
      const configuredBiz = {
        orderSettings: {
          upiId: '9709593705@ybl',
          paymentSettings: {
            configured: true,
            activeScope: 'profile',
            upiOptions: ['9709593705@ybl'],
            channels: {
              profile: {
                payAtStore: { enabled: true },
                onlinePayment: {
                  enabled: true,
                  gatewayType: 'upi',
                  upiId: '9709593705@ybl',
                  acceptedMethods: {
                    upi: true,
                    cards: true,
                    netBanking: false,
                    wallets: true,
                  },
                },
                cod: {
                  enabled: true,
                  limit: 2000,
                  applyCharges: true,
                  chargeAmount: 35,
                },
                defaultMethod: 'online_payment',
                showOptionsMode: 'all_enabled',
              },
              table_qr: {
                payAtStore: { enabled: true },
                onlinePayment: {
                  enabled: true,
                  gatewayType: 'upi',
                  upiId: 'table@ybl',
                  acceptedMethods: { upi: true, cards: false, netBanking: false, wallets: false },
                },
                cod: { enabled: false, limit: 0, applyCharges: false, chargeAmount: 0 },
                defaultMethod: 'online_payment',
                showOptionsMode: 'selected_only',
              },
            },
          },
        },
      };

      // Profile under limit with COD selected -> adds ₹35 surcharge
      const codAllowed = paymentSettingsService.resolveCheckoutPaymentOptions(configuredBiz, {
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 1200,
        requestedMethod: 'Cash on Delivery',
      });
      expect(codAllowed.selectedMethodValid).toBe(true);
      expect(codAllowed.effectiveCodCharge).toBe(35);
      expect(codAllowed.finalTotal).toBe(1235);
      expect(codAllowed.onlineSubMethods.map((m) => m.value)).toEqual([
        'UPI',
        'Credit / Debit Card',
        'Wallets',
      ]);

      // Profile over COD limit -> COD rejected cleanly
      const codOverLimit = paymentSettingsService.resolveCheckoutPaymentOptions(configuredBiz, {
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 2500,
        requestedMethod: 'Cash on Delivery',
      });
      expect(codOverLimit.selectedMethodValid).toBe(false);
      expect(codOverLimit.selectedMethodError).toContain('2000');

      // Table QR with showOptionsMode: 'selected_only' + defaultMethod: 'online_payment'
      const tableSelectedOnly = paymentSettingsService.resolveCheckoutPaymentOptions(configuredBiz, {
        channel: 'table_qr',
        orderType: 'dineIn',
        subtotal: 600,
      });
      expect(tableSelectedOnly.availableOptions.map((o) => o.value)).toEqual(['UPI']);
      expect(tableSelectedOnly.upiId).toBe('table@ybl');
    });

    test('validates UPI VPA format cleanly', () => {
      const ok = paymentSettingsService.validateUpiVpa('9709593705@ybl');
      expect(ok.valid).toBe(true);
      expect(ok.providerLabel).toContain('PhonePe');

      const bad = paymentSettingsService.validateUpiVpa('not-a-upi');
      expect(bad.valid).toBe(false);
    });
  });

  describe('HTTP Endpoints (/api/v1/payment-settings & storefront integration)', () => {
    test('GET and PUT /api/v1/payment-settings persist channel settings and sync legacy fields', async () => {
      const getRes = await request(app)
        .get('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`);
      expect(getRes.status).toBe(200);
      expect(getRes.body.data.paymentSettings.channels.profile.onlinePayment.upiId).toBe(
        '9709593705@ybl'
      );

      const updateRes = await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          activeScope: 'profile',
          channels: {
            profile: {
              payAtStore: { enabled: true },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: 'merchant@okicici',
                acceptedMethods: { upi: true, cards: true, netBanking: true, wallets: false },
              },
              cod: {
                enabled: true,
                limit: 1500,
                applyCharges: true,
                chargeAmount: 25,
              },
              defaultMethod: 'online_payment',
              showOptionsMode: 'all_enabled',
            },
            table_qr: {
              payAtStore: { enabled: true },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: 'tables@ybl',
                acceptedMethods: { upi: true, cards: false, netBanking: false, wallets: false },
              },
              cod: { enabled: false, limit: 0, applyCharges: false, chargeAmount: 0 },
              defaultMethod: 'pay_at_store',
              showOptionsMode: 'all_enabled',
            },
          },
        });

      expect(updateRes.status).toBe(200);
      expect(updateRes.body.data.paymentSettings.configured).toBe(true);
      expect(updateRes.body.data.paymentSettings.channels.profile.onlinePayment.upiId).toBe(
        'merchant@okicici'
      );
      expect(updateRes.body.data.paymentSettings.channels.profile.cod.chargeAmount).toBe(25);
      expect(updateRes.body.data.upiId).toBe('merchant@okicici');

      const refreshed = await Business.findById(business._id).lean();
      expect(refreshed.orderSettings.upiId).toBe('merchant@okicici');
      expect(refreshed.orderSettings.paymentSettings.channels.table_qr.onlinePayment.upiId).toBe(
        'tables@ybl'
      );
    });

    test('PUT /api/v1/payment-settings rejects invalid UPI and disabling all methods', async () => {
      const badUpiRes = await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          scope: 'profile',
          payAtStore: { enabled: true },
          onlinePayment: {
            enabled: true,
            gatewayType: 'upi',
            upiId: 'invalid_vpa_without_at',
            acceptedMethods: { upi: true, cards: false, netBanking: false, wallets: false },
          },
          cod: { enabled: false, limit: 0, applyCharges: false, chargeAmount: 0 },
          defaultMethod: 'online_payment',
        });
      expect(badUpiRes.status).toBe(400);

      const noMethodsRes = await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          scope: 'profile',
          payAtStore: { enabled: false },
          onlinePayment: { enabled: false },
          cod: { enabled: false },
          defaultMethod: 'pay_at_store',
        });
      expect(noMethodsRes.status).toBe(400);
    });

    test('Storefront & Table QR checkout enforce saved payment settings and COD charges', async () => {
      await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          channels: {
            profile: {
              payAtStore: { enabled: true },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: '9709593705@ybl',
                acceptedMethods: { upi: true, cards: true, netBanking: true, wallets: true },
              },
              cod: { enabled: true, limit: 1000, applyCharges: true, chargeAmount: 30 },
              defaultMethod: 'online_payment',
              showOptionsMode: 'all_enabled',
            },
            table_qr: {
              payAtStore: { enabled: true },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: '9709593705@ybl',
                acceptedMethods: { upi: true, cards: false, netBanking: false, wallets: false },
              },
              cod: { enabled: false, limit: 0, applyCharges: false, chargeAmount: 0 },
              defaultMethod: 'pay_at_store',
              showOptionsMode: 'all_enabled',
            },
          },
        });

      const slug = business.profile.slug;

      // Quote check
      const quoteRes = await request(app)
        .post(`/api/v1/storefront/${slug}/payment-quote`)
        .send({ channel: 'profile', orderType: 'delivery', subtotal: 500, paymentMethod: 'Cash on Delivery' });
      expect(quoteRes.status).toBe(200);
      expect(quoteRes.body.data.effectiveCodCharge).toBe(30);
      expect(quoteRes.body.data.finalTotal).toBe(530);

      // COD over ₹1000 limit is rejected
      const blockedOrder = await request(app)
        .post(`/api/v1/storefront/${slug}/order`)
        .send({
          orderType: 'delivery',
          paymentMethod: 'Cash on Delivery',
          subtotal: 1200,
          taxAmount: 0,
          deliveryCharge: 0,
          totalAmount: 1200,
          deliveryAddress: 'Connaught Place, Delhi',
          customerName: 'Rahul',
          customerPhone: '9876543210',
          items: [{ productId: product._id, name: product.name, price: 600, quantity: 2 }],
        });
      expect(blockedOrder.status).toBe(400);

      // Valid COD under ₹1000 automatically reconciles ₹30 COD fee into Order
      const validCodOrder = await request(app)
        .post(`/api/v1/storefront/${slug}/order`)
        .send({
          orderType: 'delivery',
          paymentMethod: 'Cash on Delivery',
          subtotal: 500,
          taxAmount: 25,
          deliveryCharge: 0,
          totalAmount: 525,
          deliveryAddress: 'Connaught Place, Delhi',
          customerName: 'Rahul',
          customerPhone: '9876543210',
          items: [{ productId: product._id, name: product.name, price: 500, quantity: 1 }],
        });
      expect(validCodOrder.status).toBe(201);
      const dbOrder = await Order.findById(validCodOrder.body.data.orderId).lean();
      expect(dbOrder.codCharge).toBe(30);
      expect(dbOrder.totalAmount).toBe(555);

      // Table QR order choosing UPI persists 'UPI' instead of forcing 'Pay at Counter / Table'
      const tableUpiOrder = await request(app)
        .post(`/api/v1/storefront/${slug}/order`)
        .send({
          orderType: 'dineIn',
          tableNumber: 'T01',
          paymentMethod: 'UPI',
          subtotal: 500,
          taxAmount: 25,
          deliveryCharge: 0,
          totalAmount: 525,
          customerName: 'Aman',
          customerPhone: '9876543210',
          items: [{ productId: product._id, name: product.name, price: 500, quantity: 1 }],
        });
      expect(tableUpiOrder.status).toBe(201);
      const dbTableOrder = await Order.findById(tableUpiOrder.body.data.orderId).lean();
      expect(dbTableOrder.paymentMethod).toBe('UPI');
      expect(dbTableOrder.paymentChannel).toBe('table_qr');
    });

    test('supports partial COD split calculation, validation, and Show as Dropdown mode', async () => {
      const saveRes = await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          activeScope: 'profile',
          channels: {
            profile: {
              payAtStore: { enabled: true },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: 'yourbusiness@upi',
                acceptedMethods: { upi: true, cards: true, netBanking: true, wallets: true },
              },
              cod: {
                enabled: true,
                limit: 2000,
                applyCharges: false,
                chargeAmount: 0,
                paymentMode: 'partial',
                minOnlinePaymentType: 'percent',
                minOnlinePaymentValue: 20,
              },
              defaultMethod: 'online_payment',
              showOptionsMode: 'dropdown',
            },
          },
        });
      expect(saveRes.status).toBe(200);
      const profileSaved = saveRes.body.data.paymentSettings.channels.profile;
      expect(profileSaved.cod.paymentMode).toBe('partial');
      expect(profileSaved.cod.minOnlinePaymentType).toBe('percent');
      expect(profileSaved.cod.minOnlinePaymentValue).toBe(20);
      expect(profileSaved.showOptionsMode).toBe('dropdown');

      // Invalid percentage (> 100%) should be rejected
      const badPctRes = await request(app)
        .put('/api/v1/payment-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          scope: 'profile',
          cod: {
            enabled: true,
            limit: 2000,
            paymentMode: 'partial',
            minOnlinePaymentType: 'percent',
            minOnlinePaymentValue: 120,
          },
        });
      expect(badPctRes.status).toBe(400);

      // Quote for ₹1000 order calculates ₹200 advance online and ₹800 COD balance
      const slug = business.profile.slug;
      const quoteRes = await request(app)
        .post(`/api/v1/storefront/${slug}/payment-quote`)
        .send({
          channel: 'profile',
          orderType: 'delivery',
          subtotal: 1000,
          paymentMethod: 'Cash on Delivery',
        });
      expect(quoteRes.status).toBe(200);
      expect(quoteRes.body.data.showOptionsMode).toBe('dropdown');
      expect(quoteRes.body.data.codPaymentMode).toBe('partial');
      expect(quoteRes.body.data.advanceOnlineAmount).toBe(200);
      expect(quoteRes.body.data.remainingCodAmount).toBe(800);

      // Order placement records codAdvanceAmount & codBalanceDue
      const orderRes = await request(app)
        .post(`/api/v1/storefront/${slug}/order`)
        .send({
          orderType: 'delivery',
          paymentMethod: 'Cash on Delivery',
          subtotal: 1000,
          taxAmount: 0,
          deliveryCharge: 0,
          totalAmount: 1000,
          deliveryAddress: 'MG Road',
          customerName: 'Neha',
          customerPhone: '9876543210',
          items: [{ productId: product._id, name: product.name, price: 500, quantity: 2 }],
        });
      expect(orderRes.status).toBe(201);
      const dbPartialOrder = await Order.findById(orderRes.body.data.orderId).lean();
      expect(dbPartialOrder.codPaymentMode).toBe('partial');
      expect(dbPartialOrder.codAdvanceAmount).toBe(200);
      expect(dbPartialOrder.codBalanceDue).toBe(800);
    });
  });
});
