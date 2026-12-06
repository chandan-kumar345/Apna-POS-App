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
});
