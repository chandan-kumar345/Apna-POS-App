const request = require('supertest');
const checksum = require('paytmchecksum');
require('./setup');
const app = require('../src/app');
const User = require('../src/models/User');
const Business = require('../src/models/Business');
const Product = require('../src/models/Product');
const Order = require('../src/models/Order');
const Sale = require('../src/models/Sale');
const StorefrontUpiAccount = require('../src/models/StorefrontUpiAccount');
const StorefrontUpiCheckout = require('../src/models/StorefrontUpiCheckout');
const tokenService = require('../src/services/tokenService');

describe('Storefront Paytm UPI Verification, Checkout & Complete Paid Flow', () => {
  const originalFetch = global.fetch;
  const merchantMid = 'PAYTMMID123456';
  const merchantKey = '0123456789abcdef'; // 16-byte Paytm key
  const vendorUpi = 'vendorstore@ybl';
  const paytmGatewayVpa = 'paytmqr281005@paytm';

  let user;
  let token;
  let business;
  let product;
  let slug;
  let mockOrderStatus;

  function mockPaytmFetch({ useDynamicQrFallback = false } = {}) {
    global.fetch = jest.fn(async (url, init) => {
      const payload = JSON.parse(init.body || '{}');
      const reqBody = payload.body || {};
      const urlStr = String(url);

      if (urlStr.includes('/theia/api/v1/initiateTransaction')) {
        const resBody = {
          resultInfo: { resultStatus: 'S', resultCode: '0000', resultMsg: 'Success' },
          txnToken: 'txn_tok_test_123',
        };
        const sig = await checksum.generateSignature(JSON.stringify(resBody), merchantKey);
        return {
          ok: true,
          status: 200,
          text: async () => JSON.stringify({ head: { signature: sig }, body: resBody }),
        };
      }

      if (urlStr.includes('/theia/api/v1/processTransaction')) {
        if (useDynamicQrFallback) {
          return {
            ok: true,
            status: 200,
            text: async () => JSON.stringify({ head: {}, body: { resultInfo: { resultStatus: 'F' } } }),
          };
        }
        const deepLink = `upi://pay?pa=${paytmGatewayVpa}&pn=Royal%20Kitchen&tr=${reqBody.orderId}&am=525.00&cu=INR`;
        const linkForSetup = reqBody.orderId.startsWith('SETUP')
          ? `upi://pay?pa=${paytmGatewayVpa}&pn=Royal%20Kitchen&tr=${reqBody.orderId}&am=1.00&cu=INR`
          : deepLink;
        return {
          ok: true,
          status: 200,
          text: async () =>
            JSON.stringify({
              head: {},
              body: {
                deepLinkInfo: {
                  orderId: reqBody.orderId,
                  deepLink: linkForSetup,
                },
              },
            }),
        };
      }

      if (urlStr.includes('/paymentservices/qr/create')) {
        const resBody = {
          resultInfo: { resultStatus: 'S', resultCode: 'QR_0001', resultMsg: 'Success' },
          qrCodeId: 'QRID_TEST_001',
          qrData: `upi://pay?pa=${paytmGatewayVpa}&pn=Royal%20Kitchen&tr=${reqBody.orderId}&am=${reqBody.amount}&cu=INR`,
          image: 'iVBORw0KGgo=',
        };
        const sig = await checksum.generateSignature(JSON.stringify(resBody), merchantKey);
        return {
          ok: true,
          status: 200,
          text: async () => JSON.stringify({ head: { signature: sig }, body: resBody }),
        };
      }

      if (urlStr.includes('/v3/order/status')) {
        let resBody;
        if (mockOrderStatus.state === 'PENDING') {
          resBody = {
            resultInfo: { resultStatus: 'PENDING', resultCode: '400', resultMsg: 'Pending' },
            orderId: reqBody.orderId,
            mid: reqBody.mid,
          };
        } else if (mockOrderStatus.state === 'TXN_FAILURE') {
          resBody = {
            resultInfo: { resultStatus: 'TXN_FAILURE', resultCode: '227', resultMsg: 'Failed' },
            orderId: reqBody.orderId,
            mid: reqBody.mid,
          };
        } else if (mockOrderStatus.state === 'TXN_SUCCESS') {
          resBody = {
            resultInfo: { resultStatus: 'TXN_SUCCESS', resultCode: '01', resultMsg: 'Txn Success' },
            orderId: reqBody.orderId,
            mid: reqBody.mid,
            txnId: mockOrderStatus.txnId || 'PTM_TXN_99887766',
            bankTxnId: 'UTR424242424242',
            txnAmount: mockOrderStatus.txnAmount || '525.00',
            currency: 'INR',
            paymentMode: mockOrderStatus.paymentMode || 'UPI_INTENT',
            refundAmt: '0.00',
          };
        } else {
          resBody = {
            resultInfo: { resultStatus: 'NO_RECORD_FOUND', resultCode: '334', resultMsg: 'Not found' },
          };
        }
        const sig = await checksum.generateSignature(JSON.stringify(resBody), merchantKey);
        return {
          ok: true,
          status: 200,
          text: async () => JSON.stringify({ head: { signature: sig }, body: resBody }),
        };
      }

      return originalFetch(url, init);
    });
  }

  beforeEach(async () => {
    process.env.JWT_ACCESS_SECRET = process.env.JWT_ACCESS_SECRET || 'test-jwt-secret-key';
    delete process.env.STOREFRONT_PAYTM_ENCRYPTION_KEY;
    delete process.env.STOREFRONT_PAYTM_CALLBACK_URL;
    mockOrderStatus = { state: 'PENDING' };

    user = await User.create({
      email: `upi_${Date.now()}@apnapos.com`,
      passwordHash: 'hashed_password_123',
      phone: '9709593705',
      role: 'owner',
    });

    slug = `royal-kitchen-${Date.now()}`;
    business = await Business.create({
      ownerId: user._id,
      profile: {
        name: 'Royal Kitchen',
        companyName: 'Royal Kitchen Foods',
        slug,
        phone: '9709593705',
      },
      orderSettings: {
        services: { dineIn: true, takeaway: true, delivery: true },
        tax: { type: 'gst', percentage: 5, gstNumber: '07AAAAA0000A1Z5' },
        upiId: vendorUpi,
        paymentSettings: {
          configured: true,
          activeScope: 'profile',
          channels: {
            profile: {
              payAtStore: { enabled: false },
              onlinePayment: {
                enabled: true,
                gatewayType: 'upi',
                upiId: vendorUpi,
                acceptedMethods: { upi: true, cards: false, netBanking: false, wallets: false },
              },
              cod: { enabled: true, limit: 2000, paymentMode: 'full' },
              defaultMethod: 'online_payment',
            },
          },
        },
        deliverySettings: {
          configured: true,
          enabled: true,
          chargeMode: 'free_all',
        },
      },
    });

    user.businessId = business._id;
    await user.save();

    product = await Product.create({
      businessId: business._id,
      name: 'Paneer Tikka Pizza',
      category: 'Pizza',
      price: 500,
      isAvailable: true,
      variants: [{ name: 'Medium', price: 500 }],
    });

    token = tokenService.generateAccessToken(user);
    mockPaytmFetch();
  });

  afterEach(() => {
    global.fetch = originalFetch;
  });

  test('connects Paytm credentials cleanly, exposes storefrontUpiAvailable, and masks/protects secrets', async () => {
    const res = await request(app)
      .post('/api/v1/payment-settings/paytm')
      .set('Authorization', `Bearer ${token}`)
      .send({
        upiId: vendorUpi,
        mid: merchantMid,
        merchantKey,
        environment: 'production',
      });

    expect(res.status).toBe(200);
    expect(res.body.data.connected).toBe(true);
    expect(res.body.data.upiId).toBe(vendorUpi);
    expect(res.body.data.gatewayVpa).toBe(paytmGatewayVpa);
    expect(res.body.data.midMasked).toContain('PAYT***456');
    expect(JSON.stringify(res.body)).not.toContain(merchantKey);

    const statusRes = await request(app)
      .get('/api/v1/payment-settings/paytm')
      .set('Authorization', `Bearer ${token}`);
    expect(statusRes.status).toBe(200);
    expect(statusRes.body.data.connected).toBe(true);

    const sfRes = await request(app).get(`/api/v1/storefront/${slug}`);
    expect(sfRes.status).toBe(200);
    expect(sfRes.body.data.restaurant.storefrontUpiAvailable).toBe(true);
    expect(sfRes.body.data.restaurant.upiId).toBe(vendorUpi);
    expect(sfRes.body.data.restaurant.upiGatewayProvider).toBe('paytm');
  });

  test('guest UPI checkout creates zero unpaid orders and only creates a PAID order after Paytm verification', async () => {
    await request(app)
      .post('/api/v1/payment-settings/paytm')
      .set('Authorization', `Bearer ${token}`)
      .send({ upiId: vendorUpi, mid: merchantMid, merchantKey });

    const startRes = await request(app)
      .post(`/api/v1/storefront/${slug}/upi-checkout`)
      .send({
        idempotencyKey: 'a1b2c3d4e5f60718293a4b5c6d7e8f90',
        businessId: business._id.toString(),
        orderType: 'delivery',
        customerName: 'Aarav',
        customerPhone: '9876543210',
        deliveryAddress: 'B-12 Sector 15',
        totalAmount: 525,
        items: [
          {
            productId: product._id.toString(),
            variant: 'Medium (10")',
            quantity: 1,
          },
        ],
      });

    expect(startRes.status).toBe(200);
    expect(startRes.body.data.status).toBe('pending');
    expect(startRes.body.data.upiId).toBe(vendorUpi);
    expect(startRes.body.data.paymentUri).toContain('upi://pay?');
    expect(startRes.body.data.checkoutToken).toMatch(/^[a-f0-9]{64}$/);
    expect(await Order.countDocuments({ businessId: business._id })).toBe(0);

    // 1. Verify while payment is still pending -> no order created
    mockOrderStatus = { state: 'PENDING' };
    const pendingRes = await request(app)
      .post(`/api/v1/storefront/${slug}/upi-checkout/${startRes.body.data.checkoutId}/verify`)
      .set('x-checkout-token', startRes.body.data.checkoutToken)
      .send({});
    expect(pendingRes.status).toBe(200);
    expect(pendingRes.body.data.status).toBe('pending');
    expect(await Order.countDocuments({ businessId: business._id })).toBe(0);

    // 2. Verify once Paytm reports TXN_SUCCESS -> creates ONE PAID order
    mockOrderStatus = { state: 'TXN_SUCCESS', txnId: 'PTM_OK_1001', txnAmount: '525.00', paymentMode: 'UPI_INTENT' };
    const paidRes = await request(app)
      .post(`/api/v1/storefront/${slug}/upi-checkout/${startRes.body.data.checkoutId}/verify`)
      .set('x-checkout-token', startRes.body.data.checkoutToken)
      .send({});
    expect(paidRes.status).toBe(200);
    expect(paidRes.body.data.status).toBe('paid');
    expect(paidRes.body.data.receipt.isPaid).toBe(true);
    expect(paidRes.body.data.receipt.paymentStatus).toBe('paid');
    expect(paidRes.body.data.receipt.paymentMethod).toBe('UPI');

    const orders = await Order.find({ businessId: business._id });
    expect(orders).toHaveLength(1);
    expect(orders[0].isPaid).toBe(true);
    expect(orders[0].paymentStatus).toBe('paid');
    expect(orders[0].storefrontPaymentId).toBe('PTM_OK_1001');
    expect(orders[0].upiUtr).toBe('UTR424242424242');

    // 3. Re-verifying is idempotent and creates no duplicate orders
    const retryRes = await request(app)
      .post(`/api/v1/storefront/${slug}/upi-checkout/${startRes.body.data.checkoutId}/verify`)
      .set('x-checkout-token', startRes.body.data.checkoutToken)
      .send({});
    expect(retryRes.status).toBe(200);
    expect(retryRes.body.data.status).toBe('paid');
    expect(await Order.countDocuments({ businessId: business._id })).toBe(1);

    // 4. Complete Paid endpoint marks paid order completed while preserving UPI payment metadata & upserts Sale
    const completeRes = await request(app)
      .post(`/api/v1/orders/${orders[0]._id}/complete-paid`)
      .set('Authorization', `Bearer ${token}`)
      .send({});
    expect(completeRes.status).toBe(200);
    expect(completeRes.body.data.order.status).toBe('completed');
    expect(completeRes.body.data.order.isPaid).toBe(true);
    expect(completeRes.body.data.order.paymentMethod).toBe('UPI');
    expect(completeRes.body.data.order.upiUtr).toBe('UTR424242424242');

    const sale = await Sale.findOne({ businessId: business._id, orderId: orders[0]._id });
    expect(sale).not.toBeNull();
    expect(sale.paymentMethod).toBe('upi');
    expect(sale.totalAmount).toBe(525);
  });

  test('falls back to Paytm Dynamic QR API and honors valid callback while rejecting unverified direct UPI orders & COD keeps working', async () => {
    mockPaytmFetch({ useDynamicQrFallback: true });
    await request(app)
      .post('/api/v1/payment-settings/paytm')
      .set('Authorization', `Bearer ${token}`)
      .send({ upiId: vendorUpi, mid: merchantMid, merchantKey });

    const startRes = await request(app)
      .post(`/api/v1/storefront/${slug}/upi-checkout`)
      .send({
        idempotencyKey: 'f1e2d3c4b5a69788796a5b4c3d2e1f00',
        orderType: 'takeaway',
        customerName: 'Neha',
        customerPhone: '9811122233',
        totalAmount: 525,
        items: [{ productId: product._id.toString(), quantity: 1 }],
      });
    expect(startRes.status).toBe(200);
    expect(startRes.body.data.qrImageUrl).toContain('data:image/png;base64,');

    const savedCheckout = await StorefrontUpiCheckout.findById(startRes.body.data.checkoutId);
    expect(savedCheckout).not.toBeNull();

    // Invalid callback rejected
    const badCb = await request(app)
      .post('/api/v1/storefront/paytm/callback')
      .send({ ORDERID: 'SF' + savedCheckout._id, MID: merchantMid, STATUS: 'TXN_SUCCESS', CHECKSUMHASH: 'bad' });
    expect(badCb.status).toBe(403);

    // Valid callback creates PAID order
    mockOrderStatus = { state: 'TXN_SUCCESS', txnId: 'PTM_CB_202', txnAmount: '525.00', paymentMode: 'QR_CODE' };
    const cbFields = { ORDERID: 'SF' + savedCheckout._id, MID: merchantMid, STATUS: 'TXN_SUCCESS' };
    const cbHash = await checksum.generateSignature({ ...cbFields }, merchantKey);
    const goodCb = await request(app)
      .post('/api/v1/storefront/paytm/callback')
      .send({ ...cbFields, CHECKSUMHASH: cbHash });
    expect(goodCb.status).toBe(200);
    const createdPaid = await Order.findById(savedCheckout._id);
    expect(createdPaid.isPaid).toBe(true);
    expect(createdPaid.paymentStatus).toBe('paid');

    // Direct unverified UPI order is rejected
    const directUpi = await request(app)
      .post(`/api/v1/storefront/${slug}/order`)
      .send({
        orderType: 'delivery',
        customerName: 'Neha',
        customerPhone: '9811122233',
        deliveryAddress: 'A-1',
        paymentMethod: 'UPI',
        subtotal: 500,
        taxAmount: 25,
        totalAmount: 525,
        items: [{ productId: product._id.toString(), name: 'Paneer Tikka Pizza', price: 500, quantity: 1 }],
      });
    expect(directUpi.status).toBe(409);

    // COD order continues to work normally as pending/unpaid and cannot use complete-paid while unpaid
    const directCod = await request(app)
      .post(`/api/v1/storefront/${slug}/order`)
      .send({
        orderType: 'delivery',
        customerName: 'Neha',
        customerPhone: '9811122233',
        deliveryAddress: 'A-1',
        paymentMethod: 'Cash on Delivery',
        subtotal: 500,
        taxAmount: 25,
        totalAmount: 525,
        items: [{ productId: product._id.toString(), name: 'Paneer Tikka Pizza', price: 500, quantity: 1 }],
      });
    expect(directCod.status).toBe(201);
    expect(directCod.body.data.isPaid).toBe(false);

    const unpaidComplete = await request(app)
      .post(`/api/v1/orders/${directCod.body.data.orderId}/complete-paid`)
      .set('Authorization', `Bearer ${token}`)
      .send({});
    expect(unpaidComplete.status).toBe(409);
  });
});
