jest.mock('../src/services/pushNotificationService', () => ({
  sendPushNotificationToBusiness: jest.fn(async () => ({ success: true })),
}));
jest.mock('../src/services/socketService', () => ({
  broadcastToBusiness: jest.fn(),
  emitOrderCreated: jest.fn(),
  emitOrderUpdated: jest.fn(),
  emitWhatsAppOrderRequest: jest.fn(),
  emitTableUpdated: jest.fn(),
}));
require('./setup');
const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const Business = require('../src/models/Business');
const Table = require('../src/models/Table');
const Order = require('../src/models/Order');
const orderService = require('../src/services/orderService');
const pushService = require('../src/services/pushNotificationService');
const socketService = require('../src/services/socketService');

describe('Table QR Add New Item onto active table order', () => {
  let business;
  let table;
  const slug = 'table-add-cafe';

  beforeEach(async () => {
    jest.clearAllMocks();
    business = await Business.create({
      ownerId: new mongoose.Types.ObjectId(),
      profile: { companyName: 'Table Add Cafe', slug },
      orderSettings: { tableCount: 5 },
    });
    table = await Table.create({
      businessId: business._id,
      tableNumber: 1,
      name: 'Table 01',
      floor: 'Ground Floor',
      capacity: 4,
      status: 'free',
    });
  });

  test('appends new Table QR items onto the active table order, merges duplicates, updates totals & notifies POS', async () => {
    const endpoint = `/api/v1/storefront/${slug}/order`;

    // 1. Place initial dine-in order for Table T01
    const firstRes = await request(app).post(endpoint).send({
      orderId: 'client-order-round-1',
      orderNumber: '#ORD-TBL-101',
      idempotencyKey: 'client-order-round-1',
      orderType: 'dineIn',
      tableNumber: 'T01',
      customerName: 'Aman',
      customerPhone: '9876543210',
      paymentMethod: 'Pay at Counter / Table',
      subtotal: 400,
      taxAmount: 20,
      totalAmount: 420,
      items: [
        { productId: 'p1', name: 'Special Loaded Pizza', price: 400, quantity: 1, foodType: 'veg' },
      ],
    });

    expect(firstRes.status).toBe(201);
    const firstOrderId = firstRes.body.data.orderId;
    expect(firstOrderId).toBeDefined();
    expect(await Order.countDocuments({ businessId: business._id })).toBe(1);

    // 2. Simulate POS accepting order into preparing / runningKot on Table 01
    await Order.findByIdAndUpdate(firstOrderId, { $set: { status: 'preparing' } });
    await Table.findByIdAndUpdate(table._id, {
      $set: {
        status: 'runningKot',
        currentOrderId: firstOrderId,
        currentOrderTotal: 420,
        activeItemCount: 1,
      },
    });
    jest.clearAllMocks();

    // 3. Customer clicks "Add New Item" and places a second batch on the same Table T01
    const secondPayload = {
      orderId: 'client-order-round-2',
      orderNumber: '#ORD-TBL-102',
      idempotencyKey: 'client-order-round-2',
      existingOrderId: firstOrderId,
      existingOrderNumber: '#ORD-TBL-101',
      orderType: 'dineIn',
      tableNumber: 'T01',
      customerName: 'Aman',
      customerPhone: '9876543210',
      paymentMethod: 'Pay at Counter / Table',
      subtotal: 550,
      taxAmount: 27.5,
      totalAmount: 577.5,
      notes: 'Extra crispy',
      items: [
        { productId: 'p1', name: 'Special Loaded Pizza', price: 400, quantity: 1, foodType: 'veg' },
        { productId: 'p2', name: 'Garlic Bread', price: 150, quantity: 1, foodType: 'veg' },
      ],
    };

    const secondRes = await request(app).post(endpoint).send(secondPayload);
    expect(secondRes.status).toBe(201);
    expect(secondRes.body.data.orderId).toBe(firstOrderId);
    expect(secondRes.body.data.orderNumber).toBe('#ORD-TBL-101');
    expect(secondRes.body.data.appended).toBe(true);
    expect(secondRes.body.data.subtotal).toBe(950);
    expect(secondRes.body.data.taxAmount).toBe(47.5);
    expect(secondRes.body.data.totalAmount).toBe(997.5);
    expect(secondRes.body.data.items).toHaveLength(2);
    expect(secondRes.body.data.items.find((i) => i.name === 'Special Loaded Pizza').quantity).toBe(2);
    expect(secondRes.body.data.items.find((i) => i.name === 'Garlic Bread').quantity).toBe(1);

    // Must NOT create a separate order document
    expect(await Order.countDocuments({ businessId: business._id })).toBe(1);

    // Linked Table totals reflect merged order
    const updatedTable = await Table.findById(table._id).lean();
    expect(updatedTable.currentOrderTotal).toBe(997.5);
    expect(updatedTable.activeItemCount).toBe(2);

    // POS notifications dispatched
    expect(socketService.emitOrderUpdated).toHaveBeenCalledTimes(1);
    expect(socketService.broadcastToBusiness).toHaveBeenCalledWith(
      String(business._id),
      'table_items_added',
      expect.objectContaining({ orderId: String(firstOrderId), totalAmount: 997.5 })
    );
    expect(pushService.sendPushNotificationToBusiness).toHaveBeenCalledTimes(1);

    // 4. Network retry with same round-2 idempotency key does NOT duplicate items
    const retryRes = await request(app).post(endpoint).send(secondPayload);
    expect(retryRes.status).toBe(201);
    expect(retryRes.body.data.totalAmount).toBe(997.5);
    expect(retryRes.body.data.items.find((i) => i.name === 'Special Loaded Pizza').quantity).toBe(2);
    expect(socketService.emitOrderUpdated).toHaveBeenCalledTimes(1);

    // 5. After bill is settled & paid, a new order on T01 creates a fresh order
    await Order.findByIdAndUpdate(firstOrderId, {
      $set: { status: 'completed', paymentStatus: 'paid', isPaid: true },
    });
    const nextDinerRes = await request(app).post(endpoint).send({
      orderId: 'client-order-round-3',
      orderNumber: '#ORD-TBL-103',
      idempotencyKey: 'client-order-round-3',
      orderType: 'dineIn',
      tableNumber: 'T01',
      paymentMethod: 'Pay at Counter / Table',
      subtotal: 150,
      taxAmount: 7.5,
      totalAmount: 157.5,
      items: [{ productId: 'p2', name: 'Garlic Bread', price: 150, quantity: 1, foodType: 'veg' }],
    });
    expect(nextDinerRes.status).toBe(201);
    expect(nextDinerRes.body.data.orderId).not.toBe(firstOrderId);
    expect(nextDinerRes.body.data.appended).toBeUndefined();
    expect(await Order.countDocuments({ businessId: business._id })).toBe(2);
  });

  test('tracks kotQuantity per round, exposes items in storefront status & syncs merchant POS additions', async () => {
    const endpoint = `/api/v1/storefront/${slug}/order`;

    // 1. Place Round 1 and accept/mark preparing on POS
    const round1 = await request(app).post(endpoint).send({
      orderId: 'kot-round-1',
      orderNumber: '#ORD-KOT-201',
      idempotencyKey: 'kot-round-1',
      orderType: 'dineIn',
      tableNumber: 'T01',
      customerName: 'Riya',
      customerPhone: '9876543211',
      paymentMethod: 'Pay at Counter / Table',
      subtotal: 400,
      taxAmount: 20,
      totalAmount: 420,
      items: [
        { productId: 'p1', name: 'Margherita Pizza', price: 400, quantity: 1, foodType: 'veg' },
      ],
    });
    expect(round1.status).toBe(201);
    const orderId = round1.body.data.orderId;

    await orderService.updateOrderStatus(business._id, orderId, 'preparing');
    let saved = await Order.findById(orderId).lean();
    expect(saved.status).toBe('preparing');
    expect(saved.kotNumber).toBe(1);
    expect(saved.items[0].kotQuantity).toBe(1);

    // 2. Customer adds +1 Margherita Pizza and +1 Pasta via Table QR Add New Item
    jest.clearAllMocks();
    const round2 = await request(app).post(endpoint).send({
      orderId: 'kot-round-2',
      orderNumber: '#ORD-KOT-202',
      idempotencyKey: 'kot-round-2',
      existingOrderId: orderId,
      existingOrderNumber: '#ORD-KOT-201',
      orderType: 'dineIn',
      tableNumber: 'T01',
      paymentMethod: 'Pay at Counter / Table',
      subtotal: 650,
      taxAmount: 32.5,
      totalAmount: 682.5,
      items: [
        { productId: 'p1', name: 'Margherita Pizza', price: 400, quantity: 1, foodType: 'veg' },
        { productId: 'p3', name: 'Arrabbiata Pasta', price: 250, quantity: 1, foodType: 'veg' },
      ],
    });
    expect(round2.status).toBe(201);
    saved = await Order.findById(orderId).lean();
    expect(saved.kotNumber).toBe(2);
    const pizzaLine = saved.items.find((i) => i.name === 'Margherita Pizza');
    const pastaLine = saved.items.find((i) => i.name === 'Arrabbiata Pasta');
    expect(pizzaLine.quantity).toBe(2);
    expect(pizzaLine.kotQuantity).toBe(1); // Only +1 pending for delta KOT
    expect(pastaLine.quantity).toBe(1);
    expect(pastaLine.kotQuantity).toBe(0); // Brand new item pending for delta KOT

    // 3. POS marks delta KOT printed -> kotQuantity updates without changing order total
    await orderService.markKotPrinted(business._id, orderId, {
      kotNumber: 2,
      items: [
        { name: 'Margherita Pizza', quantity: 2, kotQuantity: 2, note: '' },
        { name: 'Arrabbiata Pasta', quantity: 1, kotQuantity: 1, note: '' },
      ],
    });
    saved = await Order.findById(orderId).lean();
    expect(saved.kotStatus).toBe('printed');
    expect(saved.items.every((i) => i.kotQuantity === i.quantity)).toBe(true);

    // 4. Merchant adds a product on POS for this Table QR customer via saveAndPrintOrder
    jest.clearAllMocks();
    await orderService.saveAndPrintOrder(business._id, {
      orderId,
      orderNumber: '#ORD-KOT-201',
      orderType: 'dineIn',
      tableNumber: 'T01',
      status: 'preparing',
      subtotal: 1170,
      taxAmount: 58.5,
      totalAmount: 1228.5,
      items: [
        { productId: 'p1', name: 'Margherita Pizza', price: 400, quantity: 2, kotQuantity: 2, foodType: 'veg' },
        { productId: 'p3', name: 'Arrabbiata Pasta', price: 250, quantity: 1, kotQuantity: 1, foodType: 'veg' },
        { productId: 'p4', name: 'Cold Coffee', price: 120, quantity: 1, kotQuantity: 0, foodType: 'beverage' },
      ],
    });

    saved = await Order.findById(orderId).lean();
    expect(saved.orderSource).toBe('storefront');
    expect(saved.items).toHaveLength(3);
    expect(saved.items.find((i) => i.name === 'Cold Coffee').kotQuantity).toBe(0);
    expect(socketService.emitOrderUpdated).toHaveBeenCalledTimes(1);

    // 5. Customer storefront status endpoint reflects merchant-added items & totals dynamically
    const statusRes = await request(app)
      .get(`/api/v1/storefront/${slug}/order/${orderId}/status`)
      .query({ orderNumber: '#ORD-KOT-201' });
    expect(statusRes.status).toBe(200);
    expect(statusRes.body.data.items).toHaveLength(3);
    expect(statusRes.body.data.totalAmount).toBe(1228.5);
    expect(statusRes.body.data.items.some((i) => i.name === 'Cold Coffee')).toBe(true);
  });
});
