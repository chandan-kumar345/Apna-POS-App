const request = require('supertest');
const mongoose = require('mongoose');
require('./setup');
const app = require('../src/app');
const User = require('../src/models/User');
const Business = require('../src/models/Business');
const Product = require('../src/models/Product');
const tokenService = require('../src/services/tokenService');
const deliveryService = require('../src/services/deliveryService');
const whatsappOrderSessionService = require('../src/services/whatsappOrderSessionService');

describe('Delivery Settings API, Algorithm & Multi-Channel Integration', () => {
  let user;
  let token;
  let business;
  let product;

  beforeEach(async () => {
    user = await User.create({
      email: `delivery_${Date.now()}@apnapos.com`,
      passwordHash: 'hashed_password_123',
      phone: '9876543210',
      role: 'owner',
    });

    business = await Business.create({
      ownerId: user._id,
      profile: {
        name: 'Spice Route',
        companyName: 'Spice Route Kitchen',
        slug: 'spice-route',
        phone: '9876543210',
      },
      business: {
        country: 'IN',
        currency: 'INR',
        timezone: 'Asia/Kolkata',
      },
      address: {
        addressLine: 'Connaught Place, New Delhi',
        city: 'New Delhi',
        state: 'Delhi',
        postalCode: '110001',
        // ~ 28.6315 N, 77.2167 E -> GeoJSON [lng, lat]
        location: { type: 'Point', coordinates: [77.2167, 28.6315] },
      },
      orderSettings: {
        services: { dineIn: true, takeaway: true, delivery: true },
        tax: { type: 'gst', percentage: 5, gstNumber: '07AAAAA0000A1Z5' },
        tableCount: 10,
      },
    });

    user.businessId = business._id;
    await user.save();

    product = await Product.create({
      businessId: business._id,
      name: 'Paneer Tikka Pizza',
      category: 'Pizza',
      price: 300,
      isAvailable: true,
    });

    token = tokenService.generateAccessToken(user);
  });

  describe('Pure calculation & availability engine (deliveryService)', () => {
    test('calculates standard distance-based delivery charge accurately', () => {
      const biz = {
        orderSettings: {
          services: { delivery: true },
          deliverySettings: {
            enabled: true,
            configured: true,
            chargeMode: 'standard',
            baseCharge: 30,
            baseDistanceKm: 5,
            chargePerKm: 10,
            freeDeliveryEnabled: true,
            freeDeliveryMinOrder: 499,
            maxDistanceKm: 12,
          },
        },
      };

      // Within base distance (3 km <= 5 km) -> flat base charge ₹30
      const withinBase = deliveryService.calculateDeliveryQuote(biz, {
        subtotal: 250,
        orderType: 'delivery',
        distanceKm: 3,
      });
      expect(withinBase.deliverable).toBe(true);
      expect(withinBase.deliveryFee).toBe(30);
      expect(withinBase.extraDistanceKm).toBe(0);
      expect(withinBase.amountForFreeDelivery).toBe(249);

      // Beyond base distance (8 km = 5 base + 3 extra km * ₹10 = ₹60)
      const beyondBase = deliveryService.calculateDeliveryQuote(biz, {
        subtotal: 250,
        orderType: 'delivery',
        distanceKm: 8,
      });
      expect(beyondBase.deliverable).toBe(true);
      expect(beyondBase.extraDistanceKm).toBe(3);
      expect(beyondBase.extraDistanceFee).toBe(30);
      expect(beyondBase.deliveryFee).toBe(60);

      // Free delivery above threshold (>= ₹499) overrides distance fee
      const waivedAboveMin = deliveryService.calculateDeliveryQuote(biz, {
        subtotal: 499,
        orderType: 'delivery',
        distanceKm: 8,
      });
      expect(waivedAboveMin.deliveryFee).toBe(0);
      expect(waivedAboveMin.freeDeliveryApplied).toBe(true);
      expect(waivedAboveMin.amountForFreeDelivery).toBe(0);

      // Exceeds max distance (15 km > 12 km)
      const outOfRange = deliveryService.calculateDeliveryQuote(biz, {
        subtotal: 600,
        orderType: 'delivery',
        distanceKm: 15,
      });
      expect(outOfRange.deliverable).toBe(false);
      expect(outOfRange.withinCoverage).toBe(false);
      expect(outOfRange.reason).toContain('12 km');
    });

    test('calculates Haversine distance from outlet coordinates to customer coordinates', () => {
      // Connaught Place [77.2167, 28.6315] to India Gate [77.2295, 28.6129] (~2.4 km)
      const quoteNearby = deliveryService.calculateDeliveryQuote(
        {
          address: { location: { type: 'Point', coordinates: [77.2167, 28.6315] } },
          orderSettings: {
            services: { delivery: true },
            deliverySettings: {
              enabled: true,
              configured: true,
              chargeMode: 'standard',
              baseCharge: 30,
              baseDistanceKm: 5,
              chargePerKm: 10,
              maxDistanceKm: 10,
            },
          },
        },
        {
          subtotal: 200,
          orderType: 'delivery',
          latitude: 28.6129,
          longitude: 77.2295,
        }
      );

      expect(quoteNearby.distanceKm).toBeGreaterThan(2.0);
      expect(quoteNearby.distanceKm).toBeLessThan(3.0);
      expect(quoteNearby.deliverable).toBe(true);
      expect(quoteNearby.deliveryFee).toBe(30);

      // Tampered distanceKm: 0 must NOT override real far customer coordinates (~16+ km away)
      const quoteSpoofed = deliveryService.calculateDeliveryQuote(
        {
          address: { location: { type: 'Point', coordinates: [77.2167, 28.6315] } },
          orderSettings: {
            services: { delivery: true },
            deliverySettings: {
              enabled: true,
              configured: true,
              chargeMode: 'standard',
              baseCharge: 30,
              baseDistanceKm: 5,
              chargePerKm: 10,
              maxDistanceKm: 10,
            },
          },
        },
        {
          subtotal: 200,
          orderType: 'delivery',
          distanceKm: 0,
          latitude: 28.4595,
          longitude: 77.0266,
        }
      );
      expect(quoteSpoofed.distanceKm).toBeGreaterThan(15.0);
      expect(quoteSpoofed.withinCoverage).toBe(false);
      expect(quoteSpoofed.deliverable).toBe(false);
    });

    test('free_all charge mode waives delivery fee regardless of distance within coverage', () => {
      const biz = {
        orderSettings: {
          services: { delivery: true },
          deliverySettings: {
            enabled: true,
            configured: true,
            chargeMode: 'free_all',
            baseCharge: 40,
            baseDistanceKm: 3,
            chargePerKm: 15,
            maxDistanceKm: 10,
          },
        },
      };

      const quote = deliveryService.calculateDeliveryQuote(biz, {
        subtotal: 120,
        orderType: 'delivery',
        distanceKm: 9,
      });
      expect(quote.deliverable).toBe(true);
      expect(quote.deliveryFee).toBe(0);
      expect(quote.freeDeliveryApplied).toBe(true);
    });

    test('checks custom weekday & time availability windows including overnight ranges in IST', () => {
      // 2026-11-30T14:30:00Z = 20:00 IST (08:00 PM Monday in Asia/Kolkata)
      const monday8pmIst = new Date('2026-11-30T14:30:00.000Z');
      // 2026-11-30T03:00:00Z = 08:30 AM Monday in Asia/Kolkata
      const monday830amIst = new Date('2026-11-30T03:00:00.000Z');
      // 2026-12-01T19:30:00Z = 01:00 AM Tuesday IST (falls inside Mon overnight 06:00 PM - 02:00 AM)
      const tuesday1amIst = new Date('2026-12-01T19:30:00.000Z');

      const bizSameDay = {
        business: { timezone: 'Asia/Kolkata' },
        orderSettings: {
          services: { delivery: true },
          deliverySettings: {
            enabled: true,
            configured: true,
            availabilityMode: 'custom',
            availableDays: ['Mon', 'Wed', 'Fri'],
            startTime: '10:00 AM',
            endTime: '10:00 PM',
          },
        },
      };

      expect(deliveryService.checkDeliveryAvailability(bizSameDay, monday8pmIst).isAvailable).toBe(true);
      expect(deliveryService.checkDeliveryAvailability(bizSameDay, monday830amIst).isAvailable).toBe(false);

      const bizOvernight = {
        business: { timezone: 'Asia/Kolkata' },
        orderSettings: {
          services: { delivery: true },
          deliverySettings: {
            enabled: true,
            configured: true,
            availabilityMode: 'custom',
            availableDays: ['Tue'],
            startTime: '06:00 PM',
            endTime: '02:00 AM',
          },
        },
      };
      // 2026-12-01T19:30:00Z is Wednesday 01:00 AM IST -> still inside Tuesday overnight shift!
      expect(deliveryService.checkDeliveryAvailability(bizOvernight, tuesday1amIst).isAvailable).toBe(true);
      expect(deliveryService.checkDeliveryAvailability(bizOvernight, monday8pmIst).isAvailable).toBe(false);
    });
  });

  describe('Merchant Delivery Settings API (/api/v1/delivery-settings)', () => {
    test('GET returns defaults and PUT saves all fields + syncs services.delivery and deliveryEta', async () => {
      const initialRes = await request(app)
        .get('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`);

      expect(initialRes.status).toBe(200);
      expect(initialRes.body.success).toBe(true);
      expect(initialRes.body.data.deliverySettings.maxDistanceKm).toBe(10);

      const savePayload = {
        enabled: true,
        chargeMode: 'standard',
        baseCharge: 30,
        baseDistanceKm: 5,
        chargePerKm: 10,
        freeDeliveryEnabled: true,
        freeDeliveryMinOrder: 499,
        maxDistanceKm: 15,
        preparationTimeMinutes: 25,
        estimatedDeliveryTime: '30 – 45 mins',
        availabilityMode: 'custom',
        availableDays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        startTime: '10:00 AM',
        endTime: '11:00 PM',
      };

      const putRes = await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send(savePayload);

      expect(putRes.status).toBe(200);
      expect(putRes.body.data.deliverySettings).toMatchObject({
        enabled: true,
        configured: true,
        chargeMode: 'standard',
        baseCharge: 30,
        baseDistanceKm: 5,
        chargePerKm: 10,
        freeDeliveryEnabled: true,
        freeDeliveryMinOrder: 499,
        maxDistanceKm: 15,
        preparationTimeMinutes: 25,
        estimatedDeliveryTime: '30 – 45 mins',
        availabilityMode: 'custom',
        availableDays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        startTime: '10:00 AM',
        endTime: '11:00 PM',
      });

      const updated = await Business.findById(business._id);
      expect(updated.orderSettings.services.delivery).toBe(true);
      expect(updated.storefront.deliveryEta).toBe('30 – 45 mins');
      expect(updated.orderSettings.deliverySettings.configured).toBe(true);

      // Updating outletAddress + GPS coordinates persists cleanly and exposes them in GET /delivery-settings
      const outletUpdateRes = await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          outletAddress: 'Uttam Nagar, New Delhi – 110059',
          outletCity: 'New Delhi',
          outletPostalCode: '110059',
          outletLatitude: 28.6219,
          outletLongitude: 77.0585,
        });
      expect(outletUpdateRes.status).toBe(200);
      expect(outletUpdateRes.body.data.outletLocation).toMatchObject({
        latitude: 28.6219,
        longitude: 77.0585,
        postalCode: '110059',
      });
      expect(outletUpdateRes.body.data.outletLocation.address).toContain('Uttam Nagar');

      // Re-saving onboarding order settings must NOT wipe deliverySettings
      const orderSettingsRes = await request(app)
        .patch('/api/v1/onboarding/order-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          services: { dineIn: true, takeaway: true, delivery: true },
          tax: { type: 'gst', gstNumber: '07AAAAA0000A1Z5', percentage: 5 },
          restaurantType: 'both',
          paymentMethods: { cash: true, upi: true, card: false },
          upiId: 'test@upi',
          tableCount: 12,
        });

      expect(orderSettingsRes.status).toBe(200);
      const afterOrderSettings = await Business.findById(business._id);
      expect(afterOrderSettings.orderSettings.deliverySettings.baseCharge).toBe(30);
      expect(afterOrderSettings.orderSettings.deliverySettings.freeDeliveryMinOrder).toBe(499);
    });

    test('validates invalid charges, distances, and custom days cleanly', async () => {
      const badCharge = await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({ baseCharge: -10 });
      expect(badCharge.status).toBe(400);

      const badFreeMin = await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          chargeMode: 'standard',
          freeDeliveryEnabled: true,
          freeDeliveryMinOrder: 0,
        });
      expect(badFreeMin.status).toBe(400);

      const badDays = await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          availabilityMode: 'custom',
          availableDays: [],
        });
      expect(badDays.status).toBe(400);
    });
  });

  describe('Storefront public delivery integration & enforcement', () => {
    test('storefront exposes dynamic settings & quote endpoint computes fees accurately', async () => {
      await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          enabled: true,
          chargeMode: 'standard',
          baseCharge: 30,
          baseDistanceKm: 5,
          chargePerKm: 10,
          freeDeliveryEnabled: true,
          freeDeliveryMinOrder: 500,
          maxDistanceKm: 10,
          preparationTimeMinutes: 20,
          estimatedDeliveryTime: '30 – 45 mins',
          availabilityMode: 'all_days',
        });

      const sfRes = await request(app).get('/api/v1/storefront/spice-route');
      expect(sfRes.status).toBe(200);
      expect(sfRes.body.data.restaurant).toMatchObject({
        deliveryBaseCharge: 30,
        deliveryBaseDistanceKm: 5,
        deliveryChargePerKm: 10,
        deliveryChargeMode: 'standard',
        freeDeliveryEnabled: true,
        freeDeliveryMinOrder: 500,
        maxDeliveryDistanceKm: 10,
        deliveryEnabled: true,
        deliveryPrepTimeMinutes: 20,
        deliveryEta: '30 – 45 mins',
      });

      const quoteRes = await request(app)
        .post('/api/v1/storefront/spice-route/delivery-quote')
        .send({ subtotal: 300, distanceKm: 7 });
      expect(quoteRes.status).toBe(200);
      expect(quoteRes.body.data.deliveryFee).toBe(50); // 30 + (7 - 5)*10

      // Order at 7 km with subtotal 300 enforces ₹50 server-side
      const orderRes = await request(app)
        .post('/api/v1/storefront/spice-route/order')
        .send({
          orderType: 'delivery',
          subtotal: 300,
          taxAmount: 15,
          deliveryCharge: 0, // tampered client value should be corrected server-side
          totalAmount: 315,
          distanceKm: 7,
          customerName: 'Amit',
          customerPhone: '9876543210',
          deliveryAddress: 'Sector 18, 110001',
          items: [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        });
      expect(orderRes.status).toBe(201);
      expect(orderRes.body.data.totalAmount).toBe(365); // 300 + 15 + 50

      // Out-of-radius order is rejected
      const farOrder = await request(app)
        .post('/api/v1/storefront/spice-route/order')
        .send({
          orderType: 'delivery',
          subtotal: 300,
          distanceKm: 18,
          customerName: 'Far Customer',
          customerPhone: '9876543210',
          deliveryAddress: 'Far Suburb, 110099',
          items: [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        });
      expect(farOrder.status).toBe(400);
    });

    test('disabled delivery rejects customer delivery orders while allowing takeaway', async () => {
      await request(app)
        .put('/api/v1/delivery-settings')
        .set('Authorization', `Bearer ${token}`)
        .send({
          enabled: false,
          chargeMode: 'standard',
          baseCharge: 30,
          maxDistanceKm: 10,
        });

      const delivRes = await request(app)
        .post('/api/v1/storefront/spice-route/order')
        .send({
          orderType: 'delivery',
          subtotal: 300,
          customerName: 'Amit',
          customerPhone: '9876543210',
          deliveryAddress: 'CP, New Delhi, 110001',
          items: [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        });
      expect(delivRes.status).toBe(400);

      const takeawayRes = await request(app)
        .post('/api/v1/storefront/spice-route/order')
        .send({
          orderType: 'takeaway',
          subtotal: 300,
          totalAmount: 300,
          customerName: 'Amit',
          customerPhone: '9876543210',
          items: [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        });
      expect(takeawayRes.status).toBe(201);
    });

    test('WhatsApp financial calculation honors free_all and configured delivery fee', async () => {
      const updatedFree = await Business.findByIdAndUpdate(
        business._id,
        {
          $set: {
            'orderSettings.deliverySettings': {
              enabled: true,
              configured: true,
              chargeMode: 'free_all',
              baseCharge: 50,
              baseDistanceKm: 5,
              chargePerKm: 10,
              freeDeliveryEnabled: false,
              freeDeliveryMinOrder: 0,
              maxDistanceKm: 10,
            },
          },
        },
        { new: true }
      );

      const financialsFree = whatsappOrderSessionService._calculateFinancials(
        updatedFree,
        [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        'delivery'
      );
      expect(financialsFree.deliveryFee).toBe(0);

      const updatedStandard = await Business.findByIdAndUpdate(
        business._id,
        {
          $set: {
            'orderSettings.deliverySettings.chargeMode': 'standard',
            'orderSettings.deliverySettings.baseCharge': 35,
          },
        },
        { new: true }
      );
      const financialsStd = whatsappOrderSessionService._calculateFinancials(
        updatedStandard,
        [{ productId: product._id, name: product.name, price: 300, quantity: 1 }],
        'delivery'
      );
      expect(financialsStd.deliveryFee).toBe(35);
    });
  });
});
