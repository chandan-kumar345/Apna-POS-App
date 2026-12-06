const request = require('supertest');
const app = require('../src/app');
const Table = require('../src/models/Table');
const Cart = require('../src/models/Cart');
const Order = require('../src/models/Order');
const orderService = require('../src/services/orderService');
const tableService = require('../src/services/tableService');
require('./setup');

describe('Table QR Order Completion Cleanup (Table total & Cart clearing)', () => {
  let token;
  let businessId;
  let table1;

  beforeEach(async () => {
    const res = await request(app)
      .post('/api/v1/auth/register')
      .send({
        email: `tbl_qr_${Date.now()}_${Math.random()}@example.com`,
        password: 'Password@123',
        restaurantName: 'Pizza 47',
      });
    token = res.body.data.accessToken;
    await require('./helpers/grantBusinessAccess')(token);
    const me = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${token}`);
    businessId = me.body.data.business.id || me.body.data.business._id;
    table1 = await Table.create({
      businessId,
      tableNumber: 1,
      name: 'T-1',
      status: 'free',
    });
  });

  it('clears currentOrderTotal, currentOrderNumber, and aliased Cart entries when Table QR order is completed', async () => {
    const qrOrder = await Order.create({
      businessId,
      orderNumber: 'ONL-QR-445',
      orderType: 'dineIn',
      tableNumber: 'Table 1',
      tableCode: '1',
      status: 'preparing',
      items: [
        {
          name: 'Farmhouse Pizza',
          price: 445,
          quantity: 1,
          foodType: 'veg',
        },
      ],
      subtotal: 445,
      taxAmount: 0,
      totalAmount: 445,
      orderSource: 'storefront',
    });

    await Table.findByIdAndUpdate(table1._id, {
      $set: {
        status: 'occupied',
        currentOrderId: qrOrder._id,
        currentOrderNumber: qrOrder.orderNumber,
        currentOrderTotal: 445,
        activeItemCount: 1,
        occupiedSince: new Date(),
      },
    });

    await Cart.create({
      businessId,
      tableNumber: '1',
      orderType: 'dineIn',
      items: [
        {
          productId: 'p1',
          name: 'Farmhouse Pizza',
          price: 445,
          effectivePrice: 445,
          quantity: 1,
        },
      ],
      subtotal: 445,
      itemCount: 1,
    });

    await orderService.updateOrderStatus(businessId, qrOrder._id.toString(), 'completed');

    const refreshed = await Table.findById(table1._id).lean();
    expect(refreshed.status).toBe('free');
    expect(refreshed.currentOrderTotal).toBe(0);
    expect(refreshed.currentOrderNumber).toBeNull();
    expect(refreshed.currentOrderId).toBeNull();
    expect(refreshed.activeItemCount).toBe(0);

    const remainingCarts = await Cart.find({ businessId, orderType: 'dineIn' }).lean();
    expect(remainingCarts).toHaveLength(0);

    const apiTables = await tableService.getTables(businessId);
    const apiT1 = apiTables.find((t) => t.tableNumber === 1);
    expect(apiT1.status).toBe('free');
    expect(apiT1.currentOrderTotal).toBe(0);
    expect(apiT1.activeOrder).toBeNull();
    expect(apiT1.cart).toBeNull();
  });

  it('sanitizes stale currentOrderTotal on a free table when serving GET /api/v1/tables', async () => {
    await Table.findByIdAndUpdate(table1._id, {
      $set: {
        status: 'free',
        currentOrderTotal: 445,
        currentOrderNumber: 'STALE-445',
        activeItemCount: 1,
      },
    });

    const res = await request(app)
      .get('/api/v1/tables')
      .set('Authorization', `Bearer ${token}`);

    expect(res.status).toBe(200);
    const t1 = res.body.data.tables.find((t) => t.tableNumber === 1);
    expect(t1.status).toBe('free');
    expect(t1.currentOrderTotal).toBe(0);
    expect(t1.currentOrderNumber).toBeNull();
    expect(t1.activeItemCount).toBe(0);
  });
});
