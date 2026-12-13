const mongoose = require('mongoose');
const Order = require('../models/Order');
const Sale = require('../models/Sale');
const Table = require('../models/Table');
const Customer = require('../models/Customer');
const Cart = require('../models/Cart');
const Product = require('../models/Product');
const Business = require('../models/Business');
const PrintLog = require('../models/PrintLog');
const notificationService = require('./notificationService');
const loyaltyService = require('./loyaltyService');
const feedbackService = require('./feedbackService');
const tableService = require('./tableService');
const socketService = require('./socketService');
const inventoryService = require('./inventoryService');
const couponService = require('./couponService');
const ApiError = require('../utils/ApiError');

class OrderService {
  _getTableQuery(businessId, tableStr) {
    if (!tableStr) return { businessId: null };
    const bId = mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    const raw = tableStr.toString().trim();
    const cleanNum = raw.replace(/\D/g, '');
    const orConditions = [
      { name: raw },
      { name: new RegExp(`^${raw}$`, 'i') },
      { name: `Table ${raw}` },
      { name: `T-${raw}` },
      { name: `T${raw}` },
    ];
    if (cleanNum) {
      const num = Number(cleanNum);
      if (!isNaN(num)) {
        orConditions.push({ tableNumber: num });
        orConditions.push({ name: `T${num}` });
        orConditions.push({ name: `T-${num}` });
        orConditions.push({ name: `Table ${num}` });
      }
    }
    return { businessId: bId, $or: orConditions };
  }

  async _releaseDineInTable(businessId, tableRef) {
    if (!tableRef || !tableRef.toString().trim()) return;
    const bId = mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    const raw = tableRef.toString().trim();
    const digitsMatch = raw.match(/\d+/);
    const numStr = digitsMatch ? String(parseInt(digitsMatch[0], 10)) : '';
    const cartMatchers = [{ tableNumber: raw }];
    if (numStr) {
      const padded = numStr.padStart(2, '0');
      cartMatchers.push(
        { tableNumber: numStr },
        { tableNumber: padded },
        { tableNumber: `T-${numStr}` },
        { tableNumber: `T${numStr}` },
        { tableNumber: `T-${padded}` },
        { tableNumber: `Table ${numStr}` },
        { tableNumber: { $regex: new RegExp(`^\\s*(?:table|t)?\\s*[-#]?\\s*0*${numStr}\\s*$`, 'i') } }
      );
    }
    await Cart.deleteMany({
      businessId: bId,
      orderType: 'dineIn',
      $or: cartMatchers,
    }).catch(() => {});

    await Table.findOneAndUpdate(
      this._getTableQuery(bId, raw),
      {
        $set: {
          status: 'free',
          currentOrderId: null,
          currentOrderNumber: null,
          currentOrderTotal: 0,
          activeItemCount: 0,
          occupiedSince: null,
        },
      }
    ).catch(() => {});
    tableService.emitTableUpdateForTable(bId, raw);
  }

  _generateOrderNumber() {
    const random = Math.floor(1000 + Math.random() * 9000);
    const dateStr = new Date().toISOString().slice(2, 10).replace(/-/g, '');
    return `ORD-${dateStr}-${random}`;
  }

  _mapOrderItems(items = [], existingItems = []) {
    const existingList = Array.isArray(existingItems) ? existingItems : [];
    return (Array.isArray(items) ? items : []).map((i) => {
      const qty = Math.max(1, Number(i.quantity) || 1);
      const rawPid = (i.productId || '').toString().trim();
      const validPid = rawPid.length === 24 ? rawPid : undefined;
      const itemName = String(i.name || '').trim();
      const itemNote = String(i.note || '').trim();
      const hasExplicitKot =
        i.kotQuantity !== undefined &&
        i.kotQuantity !== null &&
        Number.isFinite(Number(i.kotQuantity));
      let resolvedKotQty = 0;
      if (hasExplicitKot) {
        resolvedKotQty = Math.max(0, Math.min(qty, Number(i.kotQuantity)));
      } else {
        const matchedExisting = existingList.find((ex) => {
          const exPid = ex.productId ? String(ex.productId) : '';
          if (validPid && exPid && validPid === exPid && String(ex.note || '').trim() === itemNote) {
            return true;
          }
          return (
            String(ex.name || '').trim().toLowerCase() === itemName.toLowerCase() &&
            String(ex.note || '').trim() === itemNote
          );
        });
        if (matchedExisting && Number.isFinite(Number(matchedExisting.kotQuantity))) {
          resolvedKotQty = Math.max(0, Math.min(qty, Number(matchedExisting.kotQuantity)));
        }
      }
      return {
        productId: validPid,
        name: itemName,
        price: Number(i.price) || 0,
        quantity: qty,
        kotQuantity: resolvedKotQty,
        foodType: (i.foodType || 'veg').toString().toLowerCase().replace('-', '_'),
        note: itemNote,
      };
    });
  }

  _markInitialKotOnPreparing(order) {
    if (!order) return;
    if (order.kotStatus === 'not_sent') {
      order.kotStatus = 'sent';
    }
    if ((Number(order.kotNumber) || 0) === 0) {
      order.kotNumber = 1;
    }
    if (
      Array.isArray(order.items) &&
      order.items.length > 0 &&
      order.items.every((item) => (Number(item.kotQuantity) || 0) === 0)
    ) {
      order.items.forEach((item) => {
        item.kotQuantity = Math.max(1, Number(item.quantity) || 1);
      });
    }
  }

  async _syncRunningTableAndEmitUpdate(businessId, order, { isKot = false, fallbackStartTime = null } = {}) {
    if (!order) return;
    const bId = businessId ? businessId.toString() : order.businessId?.toString();
    if (!bId) return;

    if (order.orderType === 'dineIn' && order.tableNumber) {
      const tQuery = this._getTableQuery(bId, order.tableNumber);
      const existingTable = await Table.findOne(tQuery);
      const alreadyRunningKot =
        existingTable &&
        (existingTable.status === 'runningKot' || existingTable.status === 'running_kot');
      const tableStatus = isKot || order.status === 'preparing' || alreadyRunningKot
        ? 'runningKot'
        : 'occupied';

      let resolvedStart = existingTable?.occupiedSince;
      if (!resolvedStart && fallbackStartTime) {
        const parsed = new Date(fallbackStartTime);
        if (!isNaN(parsed.getTime())) resolvedStart = parsed;
      }
      if (!resolvedStart && order.createdAt) {
        const parsedOrderCreated = new Date(order.createdAt);
        if (!isNaN(parsedOrderCreated.getTime())) resolvedStart = parsedOrderCreated;
      }
      if (!resolvedStart) resolvedStart = new Date();

      await Table.findOneAndUpdate(tQuery, {
        $set: {
          status: tableStatus,
          currentOrderId: order._id,
          currentOrderNumber: order.orderNumber,
          currentOrderTotal: Number(order.totalAmount) || 0,
          activeItemCount: Array.isArray(order.items) ? order.items.length : 0,
          occupiedSince: resolvedStart,
        },
      });
      tableService.emitTableUpdateForTable(bId, order.tableNumber);
    }

    try {
      const orderJson = order.toJSON ? order.toJSON() : order;
      socketService.emitOrderUpdated(bId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        paymentStatus: order.paymentStatus || 'pending',
        isPaid: Boolean(order.isPaid),
        kotNumber: order.kotNumber || 0,
        subtotal: Number(order.subtotal) || 0,
        discountAmount: Number(order.discountAmount) || 0,
        taxAmount: Number(order.taxAmount) || 0,
        totalAmount: Number(order.totalAmount) || 0,
        items: orderJson.items || order.items || [],
        order: orderJson,
      });
    } catch (sockErr) {
      console.warn('[OrderService] _syncRunningTableAndEmitUpdate warning:', sockErr.message);
    }
  }

  async markKotPrinted(businessId, orderId, { items = [], kotNumber = null } = {}) {
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }

    const incomingList = Array.isArray(items) ? items : [];
    for (const existing of order.items || []) {
      const qty = Math.max(1, Number(existing.quantity) || 1);
      if (incomingList.length > 0) {
        const match = incomingList.find((inc) => {
          const incPid = inc.productId ? String(inc.productId) : '';
          const exPid = existing.productId ? String(existing.productId) : '';
          if (incPid && exPid && incPid === exPid && String(inc.note || '').trim() === String(existing.note || '').trim()) {
            return true;
          }
          return (
            String(inc.name || '').trim().toLowerCase() === String(existing.name || '').trim().toLowerCase() &&
            String(inc.note || '').trim() === String(existing.note || '').trim()
          );
        });
        if (match && Number.isFinite(Number(match.kotQuantity))) {
          existing.kotQuantity = Math.max(
            Number(existing.kotQuantity) || 0,
            Math.min(qty, Number(match.kotQuantity))
          );
        }
      } else {
        existing.kotQuantity = qty;
      }
    }

    order.kotStatus = 'printed';
    if (kotNumber != null && Number.isFinite(Number(kotNumber))) {
      order.kotNumber = Math.max(Number(order.kotNumber) || 0, Number(kotNumber));
    } else {
      order.kotNumber = Math.max(1, Number(order.kotNumber) || 0);
    }
    await order.save();
    await this._syncRunningTableAndEmitUpdate(businessId, order, {
      isKot: order.status === 'preparing',
    });
    return order;
  }

  async generatePosOrder(businessId, rawData) {
    // 1. Check Idempotency Key & Existing Order Lookup
    const idempotencyKey = (
      rawData.idempotencyKey ||
      rawData.syncId ||
      rawData.clientSyncId ||
      rawData.localOrderId ||
      ''
    ).toString().trim();

    const lookupOrderNumber = (rawData.orderNumber || rawData.orderNo || rawData.orderNO || '').toString().trim();
    const lookupOrderId = (rawData.orderId || rawData._id || rawData.id || '').toString().trim();

    let existingOrder = null;
    const searchConditions = [];
    if (idempotencyKey) {
      searchConditions.push({ idempotencyKey });
      searchConditions.push({ clientSyncId: idempotencyKey });
      searchConditions.push({ localOrderId: idempotencyKey });
    }
    if (lookupOrderNumber) {
      const cleanNum = lookupOrderNumber.replace(/^#/, '').trim();
      searchConditions.push({ orderNumber: lookupOrderNumber });
      if (cleanNum) {
        searchConditions.push({ orderNumber: cleanNum });
        searchConditions.push({ orderNumber: `#${cleanNum}` });
      }
    }
    if (mongoose.Types.ObjectId.isValid(lookupOrderId)) {
      searchConditions.push({ _id: lookupOrderId });
    }

    if (searchConditions.length > 0) {
      existingOrder = await Order.findOne({
        businessId,
        $or: searchConditions,
      });
    }

    if (existingOrder) {
      const isKot = Boolean(rawData.isKOT) ||
        (rawData.paymentMethod && rawData.paymentMethod.toString().toLowerCase().includes('kot')) ||
        rawData.status === 'pending' ||
        rawData.status === 'preparing';

      const incomingIsPaid = !isKot && (
        rawData.isPaid === true ||
        rawData.status === 'completed' ||
        rawData.paymentStatus === 'paid'
      );

      // If incoming sync is completing an existing order, update it and generate Sale!
      if (incomingIsPaid) {
        if (rawData.couponCode != null) {
          existingOrder.couponCode = rawData.couponCode;
          existingOrder.couponDiscount = Number(rawData.couponDiscount) || 0;
          if (rawData.discountAmount != null) existingOrder.discountAmount = Number(rawData.discountAmount);
        }
        this._applySettlementLoyaltyAndCustomerFields(existingOrder, rawData);
        const pm = (rawData.paymentMethod || rawData.paymentMode || existingOrder.paymentMethod || 'Cash').toString();
        existingOrder.status = 'completed';
        existingOrder.paymentStatus = 'paid';
        existingOrder.isPaid = true;
        existingOrder.paymentMethod = pm;
        existingOrder.completedAt = new Date();
        const incomingStaffId = (rawData.staffId || rawData.waiterId || rawData.cashierId || rawData.CreatedByUserId || rawData.createdByUserId || '').toString().trim();
        const incomingStaffName = (rawData.staffName || rawData.servedBy || rawData.waiterName || rawData.cashierName || '').toString().trim();
        const incomingStaffRole = (rawData.staffRole || rawData.role || '').toString().trim();
        const incomingServedBy = (rawData.servedBy || incomingStaffName || '').toString().trim();
        if (incomingStaffId) existingOrder.staffId = incomingStaffId;
        if (incomingStaffName) existingOrder.staffName = incomingStaffName;
        if (incomingStaffRole) existingOrder.staffRole = incomingStaffRole;
        if (incomingServedBy) existingOrder.servedBy = incomingServedBy;
        if (rawData.totalAmount !== undefined && Number(rawData.totalAmount) > 0) {
          existingOrder.totalAmount = Number(rawData.totalAmount);
        }
        if (Array.isArray(rawData.items) && rawData.items.length > 0) {
          existingOrder.items = this._mapOrderItems(rawData.items, existingOrder.items);
        }
        await existingOrder.save();

        // Create or update Sale record
        const sale = await Sale.findOneAndUpdate(
          { businessId, orderId: existingOrder._id },
          {
            $set: {
              orderNumber: existingOrder.orderNumber,
              orderType: existingOrder.orderType,
              tableNumber: existingOrder.tableNumber || '',
              customerName: existingOrder.customerName || '',
              customerPhone: existingOrder.customerPhone || '',
              items: existingOrder.items.map((i) => ({
                productId: i.productId,
                name: i.name,
                price: i.price,
                quantity: i.quantity,
                foodType: i.foodType,
                totalPrice: Number((i.price * i.quantity).toFixed(2)),
              })),
              subtotal: existingOrder.subtotal,
              discountAmount: existingOrder.discountAmount,
              taxAmount: existingOrder.taxAmount,
              totalAmount: existingOrder.totalAmount,
              paymentMethod: pm,
              saleDate: existingOrder.completedAt || new Date(),
            },
            $setOnInsert: { businessId, orderId: existingOrder._id },
          },
          { upsert: true, new: true }
        );

        // Free table & clear dineIn cart
        if (existingOrder.orderType === 'dineIn' && existingOrder.tableNumber) {
          await this._releaseDineInTable(businessId, existingOrder.tableNumber);
        }

        // Award Loyalty points if customer phone is present
        if (existingOrder.customerPhone) {
          loyaltyService.awardPointsForCompletedOrder(businessId, existingOrder).catch(err => console.warn('[OrderService] awardPointsForCompletedOrder error:', err.message));
        }
        feedbackService.triggerPostBillingFeedback(businessId, existingOrder).catch(err => console.warn('[OrderService] triggerPostBillingFeedback error:', err.message));

        return {
          order: existingOrder,
          sale,
          invoice: {
            invoiceNumber: existingOrder.invoiceNumber || `INV-${existingOrder.orderNumber}`,
            invoiceDate: existingOrder.completedAt || existingOrder.createdAt,
            totalAmount: existingOrder.totalAmount,
          },
          isExisting: true,
          message: 'Order settled and synced successfully',
        };
      }

      // If already completed previously
      if (existingOrder.status === 'completed' || existingOrder.isPaid) {
        const existingSale = await Sale.findOne({ businessId, orderId: existingOrder._id });
        return {
          order: existingOrder,
          sale: existingSale || null,
          invoice: {
            invoiceNumber: existingOrder.invoiceNumber || `INV-${existingOrder.orderNumber}`,
            invoiceDate: existingOrder.completedAt || existingOrder.createdAt,
            totalAmount: existingOrder.totalAmount,
          },
          isExisting: true,
          message: 'Order already processed (idempotent)',
        };
      }

      // If order is still running / pending and items were updated
      if (Array.isArray(rawData.items) && rawData.items.length > 0) {
        const isKotUpdate = Boolean(rawData.isKOT || rawData.isKot ||
          (rawData.paymentMethod || rawData.paymentMode || '').toString().toLowerCase().includes('kot'));
        existingOrder.items = this._mapOrderItems(rawData.items, existingOrder.items);
        if (rawData.subtotal !== undefined) existingOrder.subtotal = Number(rawData.subtotal);
        if (rawData.discountAmount !== undefined) existingOrder.discountAmount = Number(rawData.discountAmount);
        if (rawData.taxAmount !== undefined) existingOrder.taxAmount = Number(rawData.taxAmount);
        if (rawData.cgst !== undefined) existingOrder.cgst = Number(rawData.cgst);
        if (rawData.sgst !== undefined) existingOrder.sgst = Number(rawData.sgst);
        if (rawData.igst !== undefined) existingOrder.igst = Number(rawData.igst);
        if (rawData.tipAmount !== undefined) existingOrder.tipAmount = Number(rawData.tipAmount);
        if (rawData.totalAmount !== undefined) existingOrder.totalAmount = Number(rawData.totalAmount);
        if (rawData.status && rawData.status !== 'pending') existingOrder.status = rawData.status;
        if (rawData.notes !== undefined || rawData.remarks !== undefined) {
          existingOrder.notes = (rawData.notes ?? rawData.remarks ?? '').toString().trim();
        }
        if (isKotUpdate) {
          if (existingOrder.status === 'pending' || existingOrder.status === 'ready') {
            existingOrder.status = 'preparing';
          }
          existingOrder.kotStatus = rawData.kotStatus || 'sent';
          if (rawData.kotNumber != null) {
            existingOrder.kotNumber = Number(rawData.kotNumber) || existingOrder.kotNumber || 1;
          } else {
            existingOrder.kotNumber = Math.max(1, Number(existingOrder.kotNumber) || 0);
          }
        }
        await existingOrder.save();
        await this._syncRunningTableAndEmitUpdate(businessId, existingOrder, { isKot: isKotUpdate });
      }

      return {
        order: existingOrder,
        sale: null,
        invoice: {
          invoiceNumber: existingOrder.invoiceNumber || `INV-${existingOrder.orderNumber}`,
          invoiceDate: existingOrder.createdAt,
          totalAmount: existingOrder.totalAmount,
        },
        isExisting: true,
        message: 'Order running state updated',
      };
    }

    // 2. Map Payload Keys & Defaults
    const venderUserId = (rawData.VenderUserId || rawData.venderUserId || rawData.vendorUserId || '').toString().trim();
    const venderCardId = (rawData.VenderCardId || rawData.venderCardId || '').toString().trim();
    const createdByUserId = (rawData.CreatedByUserId || rawData.createdByUserId || '').toString().trim();
    const createdByCardId = (rawData.CreatedByCardId || rawData.createdByCardId || '').toString().trim();
    const staffId = (rawData.staffId || rawData.waiterId || rawData.cashierId || createdByUserId || venderUserId || '').toString().trim();
    const staffName = (rawData.staffName || rawData.servedBy || rawData.waiterName || rawData.cashierName || rawData.userName || '').toString().trim();
    const staffRole = (rawData.staffRole || rawData.role || '').toString().trim();
    const servedBy = (rawData.servedBy || staffName || '').toString().trim();
    const waiterId = (rawData.waiterId || staffId || '').toString().trim();
    const waiterName = (rawData.waiterName || staffName || '').toString().trim();
    const cashierId = (rawData.cashierId || staffId || '').toString().trim();
    const cashierName = (rawData.cashierName || staffName || '').toString().trim();
    const cartId = (rawData.cartId || '').toString().trim();
    const isKOT = Boolean(rawData.isKOT);
    const paymentDetails = Array.isArray(rawData.paymentDetails) ? rawData.paymentDetails : [];
    const ncReason = (rawData.ncReason || '').toString().trim();
    const paymentMode = (rawData.paymentMode || rawData.paymentMethod || '').toString().trim();
    const orderDevice = (rawData.orderDevice || 'web').toString().trim();
    const rawMethod = (rawData.paymentMethod || paymentMode || '').toLowerCase();
    const isKotOrder = isKOT || Boolean(rawData.isKot) || rawMethod.includes('kot');
    const isDineIn = rawData.isDineIn !== undefined ? Boolean(rawData.isDineIn) : (rawData.orderType === 'dineIn' || Boolean(rawData.T || rawData.tableNumber));
    const isTableOrder = isDineIn || Boolean(rawData.tableNumber || rawData.T);
    const isPaid = isTableOrder
      ? (rawData.status === 'completed' && (rawData.isPaid === true || rawData.paymentStatus === 'paid'))
      : (!isKotOrder && (
          rawData.isPaid === true ||
          (rawData.paymentStatus === 'paid' && rawData.status === 'completed') ||
          rawData.status === 'completed'
        ));
    const restaurantCode = (rawData.R || '').toString().trim();
    const tableCode = (rawData.T || rawData.tableNumber || '').toString().trim();
    const reason = (rawData.reason || '').toString().trim();
    const remarks = (rawData.remarks || rawData.notes || '').toString().trim();
    const clientSyncId = (rawData.clientSyncId || rawData.syncId || rawData.localOrderId || rawData._id || rawData.orderId || '').toString().trim();
    const syncId = (rawData.syncId || '').toString().trim();
    const localOrderId = (rawData.localOrderId || rawData._id || rawData.orderId || '').toString().trim();
    const tokenNo = (rawData.TokenNo || rawData.tokenNo || '').toString().trim();
    const orderNumber = (rawData.orderNumber || rawData.orderNo || rawData.orderNO || rawData.orderId || '').toString().trim() || this._generateOrderNumber();

    // 3. Resolve Items & Cart
    let items = Array.isArray(rawData.items) && rawData.items.length > 0 ? rawData.items : [];
    let cartSubtotal = 0;
    let cartDiscount = 0;

    if (items.length === 0 && cartId) {
      const isObjectId = /^[0-9a-fA-F]{24}$/.test(cartId);
      const cart = await Cart.findOne({
        businessId,
        ...(isObjectId ? { _id: cartId } : { tableNumber: cartId }),
      });

      if (cart && Array.isArray(cart.items) && cart.items.length > 0) {
        items = cart.items.map((i) => ({
          productId: i.productId,
          name: i.name,
          price: i.effectivePrice != null ? i.effectivePrice : i.price,
          quantity: i.quantity,
          foodType: (i.foodType || 'veg').toString().toLowerCase().replace('-', '_'),
          note: '',
        }));
        cartSubtotal = cart.subtotal || 0;
        cartDiscount = cart.totalDiscount || 0;
      }
    }

    if (items.length === 0) {
      const fallbackPrice = Number(rawData.totalAmount) || Number(rawData.subtotal) || 1;
      items = [{
        name: (typeof rawData.notes === 'string' && rawData.notes.trim()) ? rawData.notes.trim() : 'Order Item',
        price: fallbackPrice,
        quantity: 1,
        foodType: 'veg',
        note: '',
      }];
    }

    // 4. Calculate Financials
    const computedSubtotal = items.reduce((sum, i) => sum + (Number(i.price) || 0) * (Number(i.quantity) || 1), 0);
    const subtotal = rawData.subtotal !== undefined ? Number(rawData.subtotal) : (computedSubtotal || cartSubtotal);
    const discountAmount = rawData.discountAmount !== undefined ? Number(rawData.discountAmount) : cartDiscount;
    const taxAmount = Number(rawData.taxAmount) || 0;
    const cgst = rawData.cgst !== undefined ? Number(rawData.cgst) : Number((taxAmount / 2).toFixed(2));
    const sgst = rawData.sgst !== undefined ? Number(rawData.sgst) : Number((taxAmount / 2).toFixed(2));
    const igst = rawData.igst !== undefined ? Number(rawData.igst) : 0;
    const tipAmount = Number(rawData.tipAmount) || 0;
    const totalAmount = rawData.totalAmount !== undefined
      ? Number(rawData.totalAmount)
      : Math.max(0, Number(((subtotal - discountAmount) + taxAmount + tipAmount).toFixed(2)));

    // 5. Validate Payment Details & Amounts
    if (paymentDetails.length > 0) {
      const totalPaidAmount = paymentDetails.reduce((sum, p) => sum + (Number(p.amount) || 0), 0);
      if (isPaid && !ncReason && totalPaidAmount < totalAmount - 0.01) {
        throw ApiError.badRequest(`Payment amount (${totalPaidAmount}) does not match or cover total order amount (${totalAmount})`);
      }
    }

    // Determine normalized paymentMethod and status
    let paymentMethod = (rawData.paymentMethod || paymentMode || (isKotOrder ? 'kot pending' : (isPaid ? 'cash' : 'unpaid'))).toLowerCase();
    if (isPaid) {
      if (paymentDetails.length > 1) {
        paymentMethod = 'split';
      } else if (paymentDetails.length === 1 && paymentDetails[0].paymentMethod) {
        paymentMethod = paymentDetails[0].paymentMethod.toLowerCase();
      }
    } else if (isKotOrder) {
      if (!paymentMethod.includes('kot')) {
        paymentMethod = 'kot pending';
      }
    }

    const status = isPaid ? 'completed' : (isTableOrder && (rawData.status === 'preparing' || rawData.isKot) ? 'preparing' : (rawData.status || 'pending'));
    const paymentStatus = isPaid ? 'paid' : 'pending';
    const rawTypeCandidate = (rawData.orderType || (tableCode ? 'dineIn' : 'takeaway')).toString().toLowerCase();
    let orderType = isDineIn ? 'dineIn' : 'takeaway';
    if (rawTypeCandidate.includes('takeaway') || rawTypeCandidate.includes('pickup') || rawTypeCandidate.includes('take_away') || rawTypeCandidate.includes('parcel')) {
      orderType = 'takeaway';
    } else if (rawTypeCandidate.includes('delivery') || rawTypeCandidate.includes('deliv')) {
      orderType = 'delivery';
    } else if (rawTypeCandidate.includes('dine') || isDineIn || Boolean(tableCode || rawData.tableNumber)) {
      orderType = 'dineIn';
    } else if (rawTypeCandidate.includes('whatsapp') || rawTypeCandidate.includes('profile') || rawTypeCandidate.includes('storefront') || rawTypeCandidate.includes('online')) {
      orderType = (isDineIn || Boolean(tableCode || rawData.tableNumber)) ? 'dineIn' : (rawData.deliveryAddress ? 'delivery' : 'takeaway');
    } else {
      orderType = isDineIn ? 'dineIn' : 'takeaway';
    }
    const tableNumber = orderType === 'dineIn' ? (tableCode || rawData.tableNumber || '') : '';
    const deliveryAddress = orderType === 'delivery' ? (rawData.deliveryAddress || '').trim() : '';

    // 6. Update Customer CRM if phone provided
    let customerId = null;
    if (rawData.customerPhone && rawData.customerPhone.trim()) {
      const cleanPhone = rawData.customerPhone.trim();
      const customerSetFields = {
        name: rawData.customerName || 'Walk-in Guest',
        lastVisit: new Date(),
      };
      if (deliveryAddress) {
        customerSetFields.address = deliveryAddress;
      }

      const customer = await Customer.findOneAndUpdate(
        { businessId, phone: cleanPhone },
        {
          $set: customerSetFields,
          $inc: {
            totalOrders: 1,
            totalSpent: status === 'completed' ? totalAmount : 0,
          },
          $setOnInsert: {
            businessId,
            phone: cleanPhone,
            firstVisit: new Date(),
          },
        },
        { upsert: true, new: true }
      );
      customerId = customer ? customer._id : null;
    }

    // 7. Create or Update Order Document (Atomic deduplication)
    const invoiceNumber = `INV-${orderNumber}`;
    const cleanNum = orderNumber.replace(/^#/, '').trim();
    const existingConflict = await Order.findOne({
      businessId,
      orderNumber: { $in: [orderNumber, cleanNum, `#${cleanNum}`] },
    });

    if (existingConflict) {
      const nextStatus = status === 'pending' && ['preparing', 'ready'].includes(existingConflict.status)
        ? existingConflict.status
        : status;
      existingConflict.status = nextStatus;
      existingConflict.items = this._mapOrderItems(items, existingConflict.items);
      existingConflict.subtotal = subtotal;
      existingConflict.discountAmount = discountAmount;
      if (rawData.couponCode != null) {
        existingConflict.couponCode = rawData.couponCode;
        existingConflict.couponDiscount = Number(rawData.couponDiscount) || 0;
      }
      existingConflict.taxAmount = taxAmount;
      existingConflict.cgst = cgst;
      existingConflict.sgst = sgst;
      existingConflict.igst = igst;
      existingConflict.tipAmount = tipAmount;
      existingConflict.totalAmount = totalAmount;
      if (rawData.paymentMethod) existingConflict.paymentMethod = rawData.paymentMethod;
      if (rawData.customerName) existingConflict.customerName = rawData.customerName;
      if (rawData.customerPhone) existingConflict.customerPhone = rawData.customerPhone;
      if (rawData.notes !== undefined || rawData.remarks !== undefined) {
        existingConflict.notes = (rawData.notes ?? rawData.remarks ?? '').toString().trim();
      }
      if (isKotOrder) {
        existingConflict.kotStatus = rawData.kotStatus || 'sent';
        existingConflict.kotNumber = rawData.kotNumber != null
          ? (Number(rawData.kotNumber) || existingConflict.kotNumber || 1)
          : Math.max(1, Number(existingConflict.kotNumber) || 0);
      }
      if (staffId) existingConflict.staffId = staffId;
      if (staffName) existingConflict.staffName = staffName;
      if (staffRole) existingConflict.staffRole = staffRole;
      if (servedBy) existingConflict.servedBy = servedBy;
      if (waiterId) existingConflict.waiterId = waiterId;
      if (waiterName) existingConflict.waiterName = waiterName;
      if (cashierId) existingConflict.cashierId = cashierId;
      if (cashierName) existingConflict.cashierName = cashierName;
      await existingConflict.save();
      await this._syncRunningTableAndEmitUpdate(businessId, existingConflict, { isKot: isKotOrder });

      return {
        order: existingConflict,
        sale: null,
        invoice: {
          invoiceNumber: existingConflict.invoiceNumber || `INV-${existingConflict.orderNumber}`,
          invoiceDate: existingConflict.completedAt || existingConflict.createdAt,
          totalAmount: existingConflict.totalAmount,
        },
        isExisting: true,
        message: 'Order already exists and was synchronized',
      };
    }

    const order = await Order.create({
      businessId,
      orderNumber,
      orderType,
      tableNumber,
      deliveryAddress,
      customerId,
      customerName: rawData.customerName || '',
      customerPhone: rawData.customerPhone || '',
      staffId,
      staffName,
      staffRole,
      servedBy,
      waiterId,
      waiterName,
      cashierId,
      cashierName,
      status,
      items: this._mapOrderItems(items),
      subtotal,
      discountAmount,
      taxAmount,
      cgst,
      sgst,
      igst,
      tipAmount,
      roundOff: Number(rawData.roundOff) || 0,
      couponCode: (rawData.couponCode || rawData.coupon || '').toString().trim().toUpperCase(),
      couponDiscount: Number(rawData.couponDiscount) || 0,
      loyaltyDiscountAmount: Number(rawData.loyaltyDiscountAmount) || 0,
      loyaltyPointsRedeemed: Number(rawData.loyaltyPointsRedeemed) || 0,
      loyaltyStageId: (rawData.loyaltyStageId || '').toString().trim(),
      loyaltyRedeemed: Boolean(rawData.loyaltyRedeemed || Number(rawData.loyaltyDiscountAmount) > 0 || Number(rawData.loyaltyPointsRedeemed) > 0),
      totalAmount,
      paymentMethod,
      paymentStatus,
      kotStatus: rawData.kotStatus || (isKOT ? 'sent' : 'not_sent'),
      kotNumber: rawData.kotNumber || (isKOT ? 1 : 0),
      notes: remarks,
      idempotencyKey,
      cartId,
      venderUserId,
      venderCardId,
      createdByUserId,
      createdByCardId,
      isKOT,
      paymentDetails,
      ncReason,
      paymentMode,
      orderDevice,
      isPaid,
      isDineIn,
      tableCode,
      restaurantCode,
      reason,
      remarks,
      clientSyncId,
      syncId,
      localOrderId,
      tokenNo,
      invoiceNumber,
      invoiceGenerated: status === 'completed',
      orderSource: (() => {
        const rawSrc = (rawData.orderSource || rawData.source || '').toString().toLowerCase();
        const rawType = (rawData.orderType || '').toString().toLowerCase();
        if (rawSrc.includes('whatsapp') || rawType.includes('whatsapp')) return 'whatsapp';
        if (rawSrc.includes('profile') || rawType.includes('profile')) return 'profile';
        if (rawSrc.includes('storefront') || rawType.includes('storefront')) return 'storefront';
        if (rawSrc.includes('online') || rawType.includes('online')) return 'online';
        if (rawSrc.includes('qr') || rawType.includes('qr')) return 'qr';
        return rawData.orderSource || rawData.source || 'pos';
      })(),
      whatsappDetails: (() => {
        const rawSrc = (rawData.orderSource || rawData.source || '').toString().toLowerCase();
        const rawType = (rawData.orderType || '').toString().toLowerCase();
        if (rawSrc.includes('whatsapp') || rawType.includes('whatsapp')) {
          return {
            chatId: rawData.chatId || null,
            customerPhone: rawData.customerPhone || '',
            customerName: rawData.customerName || '',
            acceptanceStatus: 'pending_review',
            estimatedPrepTimeMinutes: Number(rawData.estimatedPrepTimeMinutes) || 20,
          };
        }
        return undefined;
      })(),
    });

    // 8. Update Table status
    if (order.orderType === 'dineIn' && order.tableNumber) {
      const tQuery = this._getTableQuery(businessId, order.tableNumber);
      if (status === 'completed') {
        await this._releaseDineInTable(businessId, order.tableNumber);
      } else {
        const existingTable = await Table.findOne(tQuery);
        const resolvedStatus = (order.status === 'preparing' || existingTable?.status === 'runningKot' || existingTable?.status === 'running_kot')
          ? 'runningKot'
          : 'occupied';

        let resolvedStart = existingTable?.occupiedSince;
        const candidateTime = rawData.occupiedSince || rawData.createdAt || order.createdAt;
        if (!resolvedStart && candidateTime) {
          const parsedCandidate = new Date(candidateTime);
          if (!isNaN(parsedCandidate.getTime())) {
            resolvedStart = parsedCandidate;
          }
        }
        if (!resolvedStart) {
          resolvedStart = new Date();
        }

        await Table.findOneAndUpdate(
          tQuery,
          {
            $set: {
              status: resolvedStatus,
              currentOrderId: order._id,
              currentOrderNumber: order.orderNumber,
              currentOrderTotal: order.totalAmount || 0,
              activeItemCount: Array.isArray(order.items) ? order.items.length : 0,
              occupiedSince: resolvedStart,
            },
          }
        );
        tableService.emitTableUpdateForTable(businessId, order.tableNumber);
      }
    }

    // 9. Deduct Inventory & Create Sale/Invoice Record if completed
    let sale = null;
    if (status === 'completed') {
      sale = await Sale.findOneAndUpdate(
        { businessId, orderId: order._id },
        {
          $set: {
            orderNumber: order.orderNumber,
            orderType: order.orderType,
            tableNumber: order.tableNumber || '',
            customerName: order.customerName || '',
            customerPhone: order.customerPhone || '',
            items: (order.items || []).map((i) => ({
              name: i.name,
              price: i.price,
              quantity: i.quantity,
              foodType: i.foodType || 'veg',
            })),
            subtotal: order.subtotal,
            discountAmount: order.discountAmount || 0,
            taxAmount: order.taxAmount || 0,
            tipAmount: order.tipAmount || 0,
            totalAmount: order.totalAmount,
            paymentMethod: (order.paymentMethod || 'cash').toLowerCase(),
            saleDate: order.completedAt || order.createdAt || new Date(),
          },
          $setOnInsert: { businessId, orderId: order._id },
        },
        { upsert: true, new: true }
      );

      // 1. Deduct raw material restaurant inventory according to configured recipes
      const recipeDeductedItems = new Set();
      try {
        const invRes = await inventoryService.deductRecipeInventoryForOrder(businessId, order);
        if (invRes && Array.isArray(invRes.summary)) {
          invRes.summary.forEach((s) => {
            if (s.productId) recipeDeductedItems.add(s.productId.toString());
            if (s.productName) recipeDeductedItems.add(s.productName.toString().toLowerCase().trim());
          });
        }
      } catch (invErr) {
        console.warn('[generatePosOrder] Recipe inventory deduction warning:', invErr.message);
      }

      // 2. Direct inventory deduction ONLY for items that did NOT use recipe stock
      for (const item of order.items) {
        const pId = item.productId ? item.productId.toString() : '';
        const pName = (item.name || '').toString().toLowerCase().trim();
        if (pId && !recipeDeductedItems.has(pId) && !recipeDeductedItems.has(pName)) {
          await Product.findOneAndUpdate(
            { _id: item.productId, businessId, trackInventory: true, stock: { $gt: 0 } },
            { $inc: { stock: -item.quantity } }
          );
        }
      }

      // 3. Record coupon redemption if coupon applied
      if (order.couponCode) {
        try {
          await couponService.recordRedemption(businessId, {
            couponCode: order.couponCode,
            orderId: order._id,
            orderNumber: order.orderNumber,
            customerPhone: order.customerPhone,
            customerName: order.customerName,
            orderSubtotal: order.subtotal,
            discountAmount: order.couponDiscount || order.discountAmount || 0,
            finalOrderAmount: order.totalAmount,
          });
        } catch (cpErr) {
          console.warn('[generatePosOrder] Coupon redemption logging warning:', cpErr.message);
        }
      }

      // PrintLog snapshot for completed order
      try {
        const existingPrints = await PrintLog.countDocuments({ businessId, orderId: order._id });
        await PrintLog.create({
          businessId,
          orderId: order._id,
          orderNumber: order.orderNumber,
          printNumber: existingPrints + 1,
          printType: 'receipt',
          orderStatus: 'completed',
          paymentStatus: 'paid',
          paymentMethod: (order.paymentMethod || 'cash').toLowerCase(),
          subtotal: order.subtotal,
          discountAmount: order.discountAmount || 0,
          taxAmount: order.taxAmount || 0,
          cgst: order.cgst || 0,
          sgst: order.sgst || 0,
          igst: order.igst || 0,
          tipAmount: order.tipAmount || 0,
          totalAmount: order.totalAmount,
          orderType: order.orderType,
          tableNumber: order.tableNumber || '',
          deliveryAddress: order.deliveryAddress || '',
          customerName: order.customerName || '',
          customerPhone: order.customerPhone || '',
          items: (order.items || []).map((i) => ({
            productId: i.productId ? i.productId.toString() : '',
            name: i.name,
            price: Number(i.price) || 0,
            quantity: Number(i.quantity) || 1,
            foodType: (i.foodType || 'veg').toString().toLowerCase().replace('-', '_'),
            note: i.note || '',
            totalPrice: Number(((Number(i.price) || 0) * (Number(i.quantity) || 1)).toFixed(2)),
          })),
          invoiceNumber,
        });
      } catch (err) {
        console.error('[generatePosOrder] PrintLog creation error:', err);
      }

      // Award Loyalty points if customer phone is present
      if (order.customerPhone) {
        loyaltyService.awardPointsForCompletedOrder(businessId, order).catch(err => console.warn('[OrderService] awardPointsForCompletedOrder error:', err.message));
      }
      feedbackService.triggerPostBillingFeedback(businessId, order).catch(err => console.warn('[OrderService] triggerPostBillingFeedback error:', err.message));
    }

    // Broadcast real-time order state across all connected devices
    try {
      if (status === 'completed') {
        socketService.emitOrderSettled(businessId, {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          tableNumber: order.tableNumber || '',
          totalAmount: order.totalAmount,
          status: 'completed',
          paymentStatus: 'paid',
          paymentMethod: order.paymentMethod,
          completedAt: order.completedAt || order.createdAt,
          order: order.toJSON ? order.toJSON() : order,
          sale: sale && sale.toJSON ? sale.toJSON() : sale,
        });
        socketService.emitOrderUpdated(businessId, {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          tableNumber: order.tableNumber || '',
          status: 'completed',
          paymentStatus: 'paid',
          order: order.toJSON ? order.toJSON() : order,
        });
      } else {
        const oSource = (order.orderSource || rawData.orderSource || rawData.source || 'pos').toString().toLowerCase();
        const oType = (order.orderType || rawData.orderType || '').toString().toLowerCase();

        socketService.emitOrderCreated(businessId, {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          tableNumber: order.tableNumber || '',
          status: order.status,
          totalAmount: order.totalAmount,
          orderType: order.orderType || 'takeaway',
          orderSource: oSource,
          order: order.toJSON ? order.toJSON() : order,
        });

        const isPosOrder = oSource === 'pos' || oSource === 'counter' || oSource === 'local';
        const isExternalAcceptOrder = (
          oSource === 'whatsapp' ||
          oSource === 'online' ||
          oSource === 'storefront' ||
          oSource === 'profile' ||
          oSource === 'qr' ||
          rawData.isExternalOrder === true
        ) && !isPosOrder;

        if ((order.status === 'pending' || order.status === 'preparing') && isExternalAcceptOrder) {
          // 1. Emit whatsapp:order:request for instant accept dialog popup on POS devices
          try {
            socketService.emitWhatsAppOrderRequest(businessId, {
              order: order.toJSON ? order.toJSON() : order,
              customerPhone: order.customerPhone || '',
              customerName: order.customerName || 'Customer',
              totalAmount: order.totalAmount,
              orderType: order.orderType,
              tableNumber: order.tableNumber || '',
              orderSource: oSource,
            });
          } catch (sockReqErr) {
            console.warn('[generatePosOrder] emitWhatsAppOrderRequest notice:', sockReqErr.message);
          }

          // 2. Broadcast high-priority push notification so device rings even when closed
          try {
            const pushNotificationService = require('./pushNotificationService');
            const bId = (businessId?._id || businessId).toString();
            pushNotificationService.sendPushNotificationToBusiness({
              businessId: bId,
              title: `🔔 #${order.orderNumber} • ₹${order.totalAmount}`,
              message: `${order.customerName || 'Customer'} • ${(order.orderType || 'takeaway').toUpperCase()}`,
              data: {
                type: 'whatsapp_order_request',
                orderId: order._id.toString(),
                entityId: order._id.toString(),
                notificationTag: `order_${order._id ? order._id.toString() : order.orderNumber}`,
                orderNumber: order.orderNumber,
                customerPhone: order.customerPhone || '',
                customerName: order.customerName || 'Customer',
                totalAmount: String(order.totalAmount || 0),
                orderType: order.orderType || 'takeaway',
                orderSource: oSource,
                tableNumber: order.tableNumber || '',
                deliveryAddress: order.deliveryAddress || '',
                items: JSON.stringify(order.items || []),
                createdAt: (order.createdAt || new Date()).toISOString(),
              },
            }).catch((err) => console.warn('[generatePosOrder] Push dispatch notice:', err.message));
          } catch (pushErr) {
            console.warn('[generatePosOrder] Push notification notice:', pushErr.message);
          }
        }
      }
    } catch (sockErr) {
      console.warn('[generatePosOrder] Socket emission warning:', sockErr.message);
    }

    return {
      order,
      sale,
      invoice: {
        invoiceNumber,
        invoiceDate: order.createdAt,
        totalAmount: order.totalAmount,
      },
    };
  }

  async createOrder(businessId, orderData) {
    const result = await this.generatePosOrder(businessId, orderData);
    return result.order || result;
  }

  async getOrders(businessId, { page = 1, limit = 50, status, orderType, search, startDate, endDate } = {}) {
    const query = { businessId };

    if (status && status !== 'All') {
      query.status = status.toLowerCase();
    }

    if (orderType && orderType !== 'All') {
      query.orderType = orderType.toLowerCase();
    }

    if (startDate || endDate) {
      query.createdAt = {};
      if (startDate) query.createdAt.$gte = new Date(startDate);
      if (endDate) query.createdAt.$lte = new Date(endDate);
    }

    if (search && search.trim()) {
      const regex = new RegExp(search.trim(), 'i');
      query.$or = [
        { orderNumber: regex },
        { customerName: regex },
        { customerPhone: regex },
        { tableNumber: regex },
      ];
    }

    const skip = (Math.max(1, parseInt(page, 10)) - 1) * Math.max(1, parseInt(limit, 10));
    const parsedLimit = Math.max(1, parseInt(limit, 10));

    const [orders, total] = await Promise.all([
      Order.find(query).sort({ createdAt: -1 }).skip(skip).limit(parsedLimit),
      Order.countDocuments(query),
    ]);

    return {
      orders,
      pagination: {
        total,
        page: parseInt(page, 10),
        limit: parsedLimit,
        totalPages: Math.ceil(total / parsedLimit),
      },
    };
  }

  async getOrderById(businessId, orderId) {
    const order = await Order.findOne({ _id: orderId, businessId });
    if (!order) {
      throw ApiError.notFound('Order not found or does not belong to this business');
    }
    return order;
  }

  async updateOrderStatus(businessId, orderId, status, { reason } = {}) {
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: (orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }

    const previousStatus = order.status;
    order.status = status;
    if (status === 'completed' && order.couponCode) await order.validate();
    if (status === 'preparing' && previousStatus === 'pending') {
      this._markInitialKotOnPreparing(order);
    }
    if (status === 'completed') {
      order.completedAt = order.completedAt || new Date();
      order.paymentStatus = 'paid';
      order.isPaid = true;
      order.invoiceGenerated = true;
      if (!order.paymentMethod || !order.paymentMethod.trim()) {
        order.paymentMethod = 'Cash';
      }
      if (!order.paymentMode || !order.paymentMode.trim()) {
        order.paymentMode = order.paymentMethod;
      }
      if (!Array.isArray(order.paymentDetails) || order.paymentDetails.length === 0) {
        order.paymentDetails = [
          {
            paymentType: order.paymentMethod,
            paymentName: order.paymentMethod,
            amount: order.totalAmount,
            paymentMethod: order.paymentMethod,
          },
        ];
      }
      // Free linked table and delete cart
      if (order.tableNumber) {
        await this._releaseDineInTable(businessId, order.tableNumber);
      }

      // Upsert Sale record
      await Sale.findOneAndUpdate(
        { businessId, orderId: order._id },
        {
          $set: {
            orderNumber: order.orderNumber,
            orderType: order.orderType,
            tableNumber: order.tableNumber || '',
            customerName: order.customerName || '',
            customerPhone: order.customerPhone || '',
            items: (order.items || []).map((i) => ({
              name: i.name,
              price: i.price,
              quantity: i.quantity,
              foodType: i.foodType || 'veg',
            })),
            subtotal: order.subtotal,
            discountAmount: order.discountAmount || 0,
            taxAmount: order.taxAmount || 0,
            tipAmount: order.tipAmount || 0,
            totalAmount: order.totalAmount,
            paymentMethod: (order.paymentMethod || 'cash').toLowerCase(),
            saleDate: order.completedAt || new Date(),
          },
          $setOnInsert: { businessId, orderId: order._id },
        },
        { upsert: true }
      );

      // Update customer CRM total spent
      if (order.customerPhone && order.customerPhone.trim()) {
        await Customer.findOneAndUpdate(
          { businessId, phone: order.customerPhone.trim() },
          {
            $inc: { totalSpent: order.totalAmount },
            $set: { lastVisit: new Date() },
          }
        );
      }

      // Deduct raw material restaurant inventory according to configured recipes, then direct stock fallback
      const recipeDeductedItems = new Set();
      try {
        const invRes = await inventoryService.deductRecipeInventoryForOrder(businessId, order);
        if (invRes && Array.isArray(invRes.summary)) {
          invRes.summary.forEach((s) => {
            if (s.productId) recipeDeductedItems.add(s.productId.toString());
            if (s.productName) recipeDeductedItems.add(s.productName.toString().toLowerCase().trim());
          });
        }
      } catch (invErr) {
        console.warn('[updateOrderStatus] Recipe inventory deduction warning:', invErr.message);
      }
      for (const item of order.items || []) {
        const pId = item.productId ? item.productId.toString() : '';
        const pName = (item.name || '').toString().toLowerCase().trim();
        if (pId && !recipeDeductedItems.has(pId) && !recipeDeductedItems.has(pName)) {
          await Product.findOneAndUpdate(
            { _id: item.productId, businessId, trackInventory: true, stock: { $gt: 0 } },
            { $inc: { stock: -item.quantity } }
          ).catch(() => {});
        }
      }

      if (order.couponCode) {
        try {
          await couponService.recordRedemption(businessId, {
            couponCode: order.couponCode,
            orderId: order._id,
            orderNumber: order.orderNumber,
            customerPhone: order.customerPhone,
            customerName: order.customerName,
            orderSubtotal: order.subtotal,
            discountAmount: order.couponDiscount || order.discountAmount || 0,
            finalOrderAmount: order.totalAmount,
          });
        } catch (cpErr) {
          console.warn('[updateOrderStatus] Coupon redemption logging warning:', cpErr.message);
        }
      }
    } else if (status === 'cancelled') {
      order.cancelledAt = new Date();
      if (reason) order.cancellationReason = reason;

      // Free linked table and delete cart
      if (order.tableNumber) {
        await this._releaseDineInTable(businessId, order.tableNumber);
      }

      // Remove any Sale record associated with cancelled order
      await Sale.findOneAndDelete({ businessId, orderId: order._id });
    }

    await order.save();

    if (status === 'completed' && order.customerPhone) {
      loyaltyService.awardPointsForCompletedOrder(businessId, order).catch(err => console.warn('[OrderService.updateOrderStatus] awardPointsForCompletedOrder error:', err.message));
    }
    if (status === 'completed') {
      feedbackService.triggerPostBillingFeedback(businessId, order).catch(err => console.warn('[OrderService.updateOrderStatus] triggerPostBillingFeedback error:', err.message));
    }

    try {
      if (status === 'completed') {
        const linkedSale = await Sale.findOne({ businessId, orderId: order._id });
        socketService.emitOrderSettled(businessId, {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          tableNumber: order.tableNumber || '',
          totalAmount: order.totalAmount,
          status: 'completed',
          paymentStatus: 'paid',
          isPaid: true,
          paymentMethod: order.paymentMethod || '',
          order: order.toJSON ? order.toJSON() : order,
          sale: linkedSale && linkedSale.toJSON ? linkedSale.toJSON() : linkedSale,
        });
      }
      socketService.emitOrderUpdated(businessId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        paymentStatus: order.paymentStatus,
        isPaid: Boolean(order.isPaid),
        paymentMethod: order.paymentMethod || '',
        order: order.toJSON ? order.toJSON() : order,
      });
    } catch (sockErr) {
      console.warn('[updateOrderStatus] Socket emission warning:', sockErr.message);
    }

    return order;
  }

  /**
   * Accept an incoming WhatsApp customer order from the POS alert dialog
   */
  async acceptWhatsAppOrder(businessId, orderId, { prepTimeMinutes = 20, estimatedPrepTimeMinutes = null, note = '' } = {}) {
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: (orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }

    if (order.status === 'cancelled') {
      throw ApiError.badRequest('Cannot accept an order that has already been cancelled');
    }
    if (order.status !== 'pending') {
      throw ApiError.badRequest('This order has already been handled on another device');
    }

    const prepMins = Math.max(5, parseInt(estimatedPrepTimeMinutes || prepTimeMinutes, 10) || 20);

    // 1. Update order status to 'preparing'
    order.status = 'preparing';
    this._markInitialKotOnPreparing(order);
    if (!order.whatsappDetails) {
      order.whatsappDetails = {};
    }
    order.whatsappDetails.acceptanceStatus = 'accepted';
    order.whatsappDetails.estimatedPrepTimeMinutes = prepMins;
    order.whatsappDetails.respondedAt = new Date();
    if (note) {
      order.notes = order.notes ? `${order.notes} | ${note}` : note;
    }
    order = await Order.findOneAndUpdate(
      { _id: order._id, businessId, status: 'pending' },
      {
        $set: {
          status: order.status,
          kotStatus: order.kotStatus,
          kotNumber: order.kotNumber,
          items: order.items,
          whatsappDetails: order.whatsappDetails,
          notes: order.notes,
        },
      },
      { new: true, runValidators: true }
    );
    if (!order) throw ApiError.badRequest('This order has already been handled on another device');

    // 4. Broadcast state updates to all terminals
    try {
      socketService.emitOrderUpdated(businessId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        kotNumber: order.kotNumber || 0,
        items: order.items || [],
        totalAmount: order.totalAmount || 0,
        order: order.toJSON ? order.toJSON() : order,
      });
      socketService.emitWhatsAppOrderAccepted(businessId, {
        order: order.toJSON ? order.toJSON() : order,
        prepTimeMinutes: prepMins,
      });
    } catch (sockErr) {
      console.warn('[acceptWhatsAppOrder] Socket warning:', sockErr.message);
    }

    // 2. Resolve Business & WhatsApp context
    const business = await Business.findById(businessId).lean();
    const restaurantName = business?.profile?.name || business?.name || 'Our Restaurant';
    const targetPhone = order.customerPhone || order.whatsappDetails?.customerPhone;

    // 3. Dispatch real-time WhatsApp acceptance message to customer
    if (targetPhone) {
      try {
        const whatsappService = require('./whatsappService');
        const WhatsAppChat = require('../models/WhatsAppChat');
        const WhatsAppMessage = require('../models/WhatsAppMessage');

        const activePhoneId = business?.whatsappSettings?.phoneNumberId || whatsappService.phoneNumberId;
        const activeToken = business?.whatsappSettings?.accessToken || whatsappService.accessToken;

        const customerMsg = `✅ *ORDER ACCEPTED!* 🎉\n━━━━━━━━━━━━━━━━━━━━\nGreat news! Your order *#${order.orderNumber}* has been accepted by *${restaurantName}*.\n\n👨‍🍳 *Status*: In Kitchen / Preparing\n⏰ *Estimated Prep Time*: *${prepMins} minutes*\n💰 *Total Amount*: *₹${order.totalAmount}*\n🛵 *Type*: ${order.orderType === 'delivery' ? 'Home Delivery' : 'Takeaway / Pickup'}\n━━━━━━━━━━━━━━━━━━━━\n🙏 _We are preparing your meal fresh and hot. Thank you for ordering with us!_ 🍽️`;

        const sendResult = await whatsappService.sendChatMessage({
          to: targetPhone,
          text: customerMsg,
          phoneNumberId: activePhoneId,
          accessToken: activeToken,
        });

        // Link with WhatsAppChat and log OUTGOING message
        const chat = await WhatsAppChat.findOne({
          businessId,
          customerPhone: whatsappService.normalizePhoneNumber(targetPhone),
        });

        if (chat) {
          await WhatsAppMessage.create({
            businessId,
            chatId: chat._id,
            customerPhone: chat.customerPhone,
            direction: 'OUTGOING',
            messageType: 'text',
            text: customerMsg,
            whatsappMessageId: sendResult?.messageId || `wamid.accept.${Date.now()}`,
            status: 'SENT',
            timestamp: new Date(),
          });

          chat.lastMessage = `✅ Order #${order.orderNumber} Accepted`;
          chat.lastMessageAt = new Date();
          chat.lastMessageDirection = 'OUTGOING';
          await chat.save();

          socketService.emitWhatsAppMessageReceived(businessId, {
            chat,
            message: { text: customerMsg, direction: 'OUTGOING', timestamp: new Date() },
            ownerId: business?.ownerId,
          });
        }
      } catch (waErr) {
        console.warn('[acceptWhatsAppOrder] WhatsApp customer notification notice:', waErr.message);
      }
    }

    return {
      success: true,
      order,
      message: `Order #${order.orderNumber} accepted successfully and customer notified via WhatsApp.`,
    };
  }

  /**
   * Reject / Cancel an incoming WhatsApp customer order with reason
   */
  async rejectWhatsAppOrder(businessId, orderId, { reason = '', rejectionReason = '' } = {}) {
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: (orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }

    if (order.status !== 'pending') {
      throw ApiError.badRequest('Cannot reject an order that has already been handled');
    }

    const cancelReason = (rejectionReason || reason || '').trim() || 'Restaurant unable to accept order at this time';

    // 1. Update order status to 'cancelled'
    order.status = 'cancelled';
    order.cancelledAt = new Date();
    order.cancellationReason = cancelReason;
    if (!order.whatsappDetails) {
      order.whatsappDetails = {};
    }
    order.whatsappDetails.acceptanceStatus = 'rejected';
    order.whatsappDetails.rejectionReason = cancelReason;
    order.whatsappDetails.respondedAt = new Date();
    order = await Order.findOneAndUpdate(
      { _id: order._id, businessId, status: 'pending' },
      { $set: {
        status: order.status, cancelledAt: order.cancelledAt,
        cancellationReason: cancelReason, whatsappDetails: order.whatsappDetails,
      } },
      { new: true, runValidators: true }
    );
    if (!order) throw ApiError.badRequest('This order has already been handled on another device');

    // 5. Broadcast state updates to all terminals
    try {
      socketService.emitOrderUpdated(businessId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        status: order.status,
        order: order.toJSON ? order.toJSON() : order,
      });
      socketService.emitWhatsAppOrderRejected(businessId, {
        order: order.toJSON ? order.toJSON() : order,
        reason: cancelReason,
      });
    } catch (sockErr) {
      console.warn('[rejectWhatsAppOrder] Socket warning:', sockErr.message);
    }

    // 2. Free table if dineIn
    if (order.tableNumber) {
      await this._releaseDineInTable(businessId, order.tableNumber);
    }

    // 3. Resolve Business & WhatsApp context
    const business = await Business.findById(businessId).lean();
    const restaurantName = business?.profile?.name || business?.name || 'Our Restaurant';
    const targetPhone = order.customerPhone || order.whatsappDetails?.customerPhone;

    // 4. Dispatch real-time WhatsApp cancellation message to customer
    if (targetPhone) {
      try {
        const whatsappService = require('./whatsappService');
        const WhatsAppChat = require('../models/WhatsAppChat');
        const WhatsAppMessage = require('../models/WhatsAppMessage');

        const activePhoneId = business?.whatsappSettings?.phoneNumberId || whatsappService.phoneNumberId;
        const activeToken = business?.whatsappSettings?.accessToken || whatsappService.accessToken;

        const customerMsg = `❌ *ORDER DECLINED* ❌\n━━━━━━━━━━━━━━━━━━━━\nWe are sorry! Your order *#${order.orderNumber}* could not be accepted by *${restaurantName}*.\n\n📝 *Reason*: ${cancelReason}\n━━━━━━━━━━━━━━━━━━━━\n🙏 _We sincerely apologize for the inconvenience. Please feel free to order again or contact us directly._ 💐`;

        const sendResult = await whatsappService.sendChatMessage({
          to: targetPhone,
          text: customerMsg,
          phoneNumberId: activePhoneId,
          accessToken: activeToken,
        });

        // Link with WhatsAppChat and log OUTGOING message
        const chat = await WhatsAppChat.findOne({
          businessId,
          customerPhone: whatsappService.normalizePhoneNumber(targetPhone),
        });

        if (chat) {
          await WhatsAppMessage.create({
            businessId,
            chatId: chat._id,
            customerPhone: chat.customerPhone,
            direction: 'OUTGOING',
            messageType: 'text',
            text: customerMsg,
            whatsappMessageId: sendResult?.messageId || `wamid.reject.${Date.now()}`,
            status: 'SENT',
            timestamp: new Date(),
          });

          chat.lastMessage = `❌ Order #${order.orderNumber} Declined`;
          chat.lastMessageAt = new Date();
          chat.lastMessageDirection = 'OUTGOING';
          await chat.save();

          socketService.emitWhatsAppMessageReceived(businessId, {
            chat,
            message: { text: customerMsg, direction: 'OUTGOING', timestamp: new Date() },
            ownerId: business?.ownerId,
          });
        }
      } catch (waErr) {
        console.warn('[rejectWhatsAppOrder] WhatsApp customer notification notice:', waErr.message);
      }
    }

    return {
      success: true,
      order,
      message: `Order #${order.orderNumber} declined and customer notified via WhatsApp.`,
    };
  }

  async payOrder(businessId, orderId, { paymentMethod, amountPaid }) {
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: (orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }

    order.paymentMethod = paymentMethod;
    order.paymentStatus = 'paid';
    order.status = 'completed';
    order.completedAt = new Date();
    await order.save();

    // Create Sale record
    const sale = await Sale.create({
      businessId,
      orderId: order._id,
      orderNumber: order.orderNumber,
      orderType: order.orderType,
      tableNumber: order.tableNumber || '',
      customerName: order.customerName || '',
      customerPhone: order.customerPhone || '',
      items: order.items.map((i) => ({
        name: i.name,
        price: i.price,
        quantity: i.quantity,
        foodType: i.foodType,
      })),
      subtotal: order.subtotal,
      discountAmount: order.discountAmount,
      taxAmount: order.taxAmount,
      tipAmount: order.tipAmount,
      roundOff: order.roundOff || 0,
      totalAmount: order.totalAmount,
      paymentMethod,
      saleDate: new Date(),
    });

    // Free table if dineIn
    if (order.tableNumber) {
      await this._releaseDineInTable(businessId, order.tableNumber);
    }

    // Update customer lifetime spend
    if (order.customerPhone && order.customerPhone.trim()) {
      await Customer.findOneAndUpdate(
        { businessId, phone: order.customerPhone.trim() },
        {
          $inc: { totalSpent: order.totalAmount },
          $set: { lastVisit: new Date() },
        }
      );

      // Award Loyalty points
      loyaltyService.awardPointsForCompletedOrder(businessId, order).catch(err => console.warn('[OrderService] awardPointsForCompletedOrder error:', err.message));
      feedbackService.triggerPostBillingFeedback(businessId, order).catch(err => console.warn('[OrderService.payOrder] triggerPostBillingFeedback error:', err.message));
    }

    return { order, sale };
  }

  _buildUpiIntentUri(business, orderNumber, amount) {
    const upiId = (
      business?.orderSettings?.upiId ||
      business?.upiId ||
      business?.profile?.upiId ||
      'apnapos@upi'
    ).trim();
    const businessName = (
      business?.profile?.name ||
      business?.profile?.companyName ||
      business?.name ||
      'Apna POS Store'
    ).trim();

    const safeAmount = Number(amount || 0).toFixed(2);
    const encodedName = encodeURIComponent(businessName);
    const encodedNote = encodeURIComponent(`Bill ${orderNumber}`);

    return `upi://pay?pa=${upiId}&pn=${encodedName}&am=${safeAmount}&cu=INR&tr=${orderNumber}&tn=${encodedNote}`;
  }

  async saveAndPrintOrder(businessId, rawData) {
    const bId = mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    const business = await Business.findById(bId);

    // 1. Resolve existing running order if ID or orderNumber is provided
    const lookupOrderId = (rawData.orderId || rawData._id || rawData.id || '').toString().trim();
    const lookupOrderNumber = (rawData.orderNumber || rawData.orderNo || '').toString().trim();
    const lookupSyncId = (rawData.clientSyncId || rawData.syncId || rawData.localOrderId || rawData.idempotencyKey || '').toString().trim();

    let existingOrder = null;
    const searchConditions = [];
    if (mongoose.Types.ObjectId.isValid(lookupOrderId)) {
      searchConditions.push({ _id: lookupOrderId });
    }
    if (lookupOrderNumber) {
      const cleanNum = lookupOrderNumber.replace(/^#/, '').trim();
      searchConditions.push({ orderNumber: lookupOrderNumber });
      if (cleanNum) {
        searchConditions.push({ orderNumber: cleanNum });
        searchConditions.push({ orderNumber: `#${cleanNum}` });
      }
    }
    if (lookupSyncId) {
      searchConditions.push({ clientSyncId: lookupSyncId });
      searchConditions.push({ localOrderId: lookupSyncId });
      searchConditions.push({ idempotencyKey: lookupSyncId });
    }

    if (searchConditions.length > 0) {
      existingOrder = await Order.findOne({
        businessId: bId,
        $or: searchConditions,
      });
    }

    if (!existingOrder && rawData.tableNumber && (rawData.orderType === 'dineIn' || rawData.orderType === 'dine_in')) {
      const cleanTable = rawData.tableNumber.toString().replace('T-', '').trim();
      existingOrder = await Order.findOne({
        businessId: bId,
        $or: [
          { tableNumber: rawData.tableNumber },
          { tableNumber: `T-${cleanTable}` },
          { tableNumber: cleanTable },
        ],
        status: { $in: ['pending', 'preparing', 'ready'] },
      }).sort({ createdAt: -1 });
    } else if (!existingOrder && (rawData.orderType === 'takeaway' || rawData.orderType === 'takeAway' || rawData.orderType === 'delivery')) {
      existingOrder = await Order.findOne({
        businessId: bId,
        orderType: { $regex: new RegExp(`^${rawData.orderType}$`, 'i') },
        status: { $in: ['pending', 'preparing', 'ready'] },
      }).sort({ createdAt: -1 });
    }

    // 2. Parse Items & Financials
    let items = Array.isArray(rawData.items) && rawData.items.length > 0 ? rawData.items : [];
    if (items.length === 0 && rawData.cartId) {
      const isObjectId = /^[0-9a-fA-F]{24}$/.test(rawData.cartId);
      const cart = await Cart.findOne({
        businessId: bId,
        ...(isObjectId ? { _id: rawData.cartId } : { tableNumber: rawData.cartId }),
      });
      if (cart && Array.isArray(cart.items) && cart.items.length > 0) {
        items = cart.items.map((i) => ({
          productId: i.productId,
          name: i.name,
          price: i.effectivePrice != null ? i.effectivePrice : i.price,
          quantity: i.quantity,
          foodType: (i.foodType || 'veg').toString().toLowerCase().replace('-', '_'),
          note: i.note || '',
        }));
      }
    }

    if (items.length === 0) {
      const fallbackPrice = Number(rawData.totalAmount) || Number(rawData.subtotal) || 1;
      items = [{
        name: (typeof rawData.notes === 'string' && rawData.notes.trim()) ? rawData.notes.trim() : 'Order Item',
        price: fallbackPrice,
        quantity: 1,
        foodType: 'veg',
        note: '',
      }];
    }

    const computedSubtotal = items.reduce((sum, i) => sum + (Number(i.price) || 0) * (Number(i.quantity) || 1), 0);
    const subtotal = rawData.subtotal !== undefined ? Number(rawData.subtotal) : computedSubtotal;
    const discountAmount = Number(rawData.discountAmount) || 0;
    const taxAmount = Number(rawData.taxAmount) || 0;
    const cgst = rawData.cgst !== undefined ? Number(rawData.cgst) : Number((taxAmount / 2).toFixed(2));
    const sgst = rawData.sgst !== undefined ? Number(rawData.sgst) : Number((taxAmount / 2).toFixed(2));
    const igst = Number(rawData.igst) || 0;
    const tipAmount = Number(rawData.tipAmount) || 0;
    const deliveryCharge = Number(rawData.deliveryCharge) || 0;
    const roundOff = Number(rawData.roundOff) || 0;
    const totalAmount = rawData.totalAmount !== undefined
      ? Number(rawData.totalAmount)
      : Math.max(0, Number(((subtotal - discountAmount) + taxAmount + tipAmount + deliveryCharge + roundOff).toFixed(2)));

    const orderType = rawData.orderType || (rawData.tableNumber ? 'dineIn' : 'takeaway');
    const tableNumber = orderType === 'dineIn' ? (rawData.tableNumber || rawData.T || '') : '';
    const deliveryAddress = orderType === 'delivery' ? (rawData.deliveryAddress || '').trim() : '';
    const customerName = (rawData.customerName || '').trim();
    const customerPhone = (rawData.customerPhone || '').trim();
    const notes = (rawData.notes || rawData.remarks || '').trim();
    const staffId = (rawData.staffId || rawData.waiterId || rawData.cashierId || rawData.CreatedByUserId || rawData.createdByUserId || '').toString().trim();
    const staffName = (rawData.staffName || rawData.servedBy || rawData.waiterName || rawData.cashierName || rawData.userName || '').toString().trim();
    const staffRole = (rawData.staffRole || rawData.role || '').toString().trim();
    const servedBy = (rawData.servedBy || staffName || '').toString().trim();

    let order = existingOrder;
    const formattedItems = this._mapOrderItems(items, order?.items || []);
    const couponFields = rawData.couponCode == null ? {} : {
      couponCode: rawData.couponCode, couponDiscount: Number(rawData.couponDiscount) || 0,
    };
    let orderNumber = existingOrder ? existingOrder.orderNumber : (lookupOrderNumber || this._generateOrderNumber());

    // Generate Dynamic UPI QR
    const qrIntentUrl = this._buildUpiIntentUri(business, orderNumber, totalAmount);

    if (order) {
      // UPDATE EXISTING RUNNING ORDER
      Object.assign(order, couponFields);
      order.items = formattedItems;
      order.subtotal = subtotal;
      order.discountAmount = discountAmount;
      order.taxAmount = taxAmount;
      order.cgst = cgst;
      order.sgst = sgst;
      order.igst = igst;
      order.tipAmount = tipAmount;
      order.totalAmount = totalAmount;
      order.orderType = orderType;
      order.tableNumber = tableNumber;
      order.deliveryAddress = deliveryAddress;
      if (customerName) order.customerName = customerName;
      if (customerPhone) order.customerPhone = customerPhone;
      if (notes) order.notes = notes;
      if (staffId) order.staffId = staffId;
      if (staffName) order.staffName = staffName;
      if (staffRole) order.staffRole = staffRole;
      if (servedBy) order.servedBy = servedBy;
      order.qrIntentUrl = qrIntentUrl;
      order.printCount = (order.printCount || 0) + 1;
      await order.save();
    } else {
      // Final guard: check if an order with this orderNumber already exists for this business
      const cleanNum = orderNumber.replace(/^#/, '').trim();
      const existingConflict = await Order.findOne({
        businessId: bId,
        orderNumber: { $in: [orderNumber, cleanNum, `#${cleanNum}`] },
      });

      if (existingConflict) {
        order = existingConflict;
        Object.assign(order, couponFields);
        order.items = this._mapOrderItems(items, existingConflict.items);
        order.subtotal = subtotal;
        order.discountAmount = discountAmount;
        order.taxAmount = taxAmount;
        order.cgst = cgst;
        order.sgst = sgst;
        order.igst = igst;
        order.tipAmount = tipAmount;
        order.totalAmount = totalAmount;
        order.orderType = orderType;
        order.tableNumber = tableNumber;
        order.deliveryAddress = deliveryAddress;
        if (customerName) order.customerName = customerName;
        if (customerPhone) order.customerPhone = customerPhone;
        if (notes) order.notes = notes;
        if (staffId) order.staffId = staffId;
        if (staffName) order.staffName = staffName;
        if (staffRole) order.staffRole = staffRole;
        if (servedBy) order.servedBy = servedBy;
        order.qrIntentUrl = qrIntentUrl;
        order.printCount = (order.printCount || 0) + 1;
        await order.save();
      } else {
        // CREATE NEW RUNNING ORDER
        const invoiceNumber = `INV-${orderNumber}`;
        order = await Order.create({
          ...couponFields,
          businessId: bId,
          orderNumber,
          orderType,
          tableNumber,
          deliveryAddress,
          customerName,
          customerPhone,
          staffId,
          staffName,
          staffRole,
          servedBy,
          status: rawData.status || 'pending',
          orderSource: rawData.orderSource || 'pos',
          paymentStatus: 'pending',
          paymentMethod: 'unpaid',
          items: formattedItems,
          subtotal,
          discountAmount,
          taxAmount,
          cgst,
          sgst,
          igst,
          tipAmount,
          totalAmount,
          notes,
          qrIntentUrl,
          invoiceNumber,
          printCount: 1,
          clientSyncId: lookupSyncId || undefined,
          localOrderId: lookupSyncId || undefined,
        });
      }
    }

    await this._syncRunningTableAndEmitUpdate(bId, order, {
      isKot: order.status === 'preparing',
      fallbackStartTime: rawData.occupiedSince || rawData.createdAt || existingOrder?.createdAt,
    });

    // Determine printNumber sequence for this order
    const existingPrintsCount = await PrintLog.countDocuments({ businessId: bId, orderId: order._id });
    const printNumber = existingPrintsCount + 1;

    // Create immutable PrintLog snapshot
    const printLog = await PrintLog.create({
      businessId: bId,
      orderId: order._id,
      orderNumber: order.orderNumber,
      printNumber,
      printType: rawData.printType || 'save_and_print',
      orderStatus: order.status,
      paymentStatus: order.paymentStatus || 'pending',
      paymentMethod: order.paymentMethod || 'unpaid',
      subtotal: order.subtotal,
      discountAmount: order.discountAmount,
      taxAmount: order.taxAmount,
      cgst: order.cgst || cgst,
      sgst: order.sgst || sgst,
      igst: order.igst || igst,
      tipAmount: order.tipAmount || tipAmount,
      deliveryCharge,
      roundOff,
      totalAmount: order.totalAmount,
      orderType: order.orderType,
      tableNumber: order.tableNumber,
      deliveryAddress: order.deliveryAddress,
      customerName: order.customerName,
      customerPhone: order.customerPhone,
      items: order.items.map((i) => ({
        productId: i.productId ? i.productId.toString() : '',
        name: i.name,
        price: i.price,
        quantity: i.quantity,
        foodType: i.foodType,
        note: i.note,
        totalPrice: Number((i.price * i.quantity).toFixed(2)),
      })),
      qrPayload: qrIntentUrl,
      invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
      isReprint: false,
      printedBy: (rawData.CreatedByUserId || rawData.createdByUserId || rawData.user || '').toString().trim(),
      notes: notes || `Bill Version #${printNumber}`,
    });

    return {
      order,
      invoice: {
        invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
        invoiceDate: order.createdAt,
        totalAmount: order.totalAmount,
      },
      printLog,
      qrData: {
        qrIntentUrl,
        upiId: business?.orderSettings?.upiId || business?.upiId || 'apnapos@upi',
      },
      printNumber,
    };
  }

  _applySettlementLoyaltyAndCustomerFields(order, source = {}) {
    if (!order || !source) return;
    const phone = (source.customerPhone || '').toString().trim();
    const name = (source.customerName || '').toString().trim();
    if (phone) order.customerPhone = phone;
    if (name) order.customerName = name;
    if (source.loyaltyDiscountAmount != null || source.loyaltyPointsRedeemed != null) {
      const lDisc = Number(source.loyaltyDiscountAmount) || 0;
      const lPts = Number(source.loyaltyPointsRedeemed) || 0;
      if (lDisc > 0) order.loyaltyDiscountAmount = lDisc;
      if (lPts > 0) order.loyaltyPointsRedeemed = lPts;
      if (source.loyaltyStageId) order.loyaltyStageId = String(source.loyaltyStageId).trim();
      order.loyaltyRedeemed = lDisc > 0 || lPts > 0;
    }
  }

  async completePaidOrder(businessId, orderId, options = {}) {
    const bId = mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId: bId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId: bId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: String(orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order) {
      throw ApiError.notFound('Order not found');
    }
    if (!order.isPaid && order.paymentStatus !== 'paid') {
      throw ApiError.conflict('Payment for this order has not been verified yet.');
    }
    if (order.status === 'completed') {
      const existingSale = await Sale.findOne({ businessId: bId, orderId: order._id });
      return {
        order,
        sale: existingSale,
        isExisting: true,
        message: 'Paid order already completed',
      };
    }

    const preservedMethod = (order.paymentMethod || order.paymentMode || 'UPI').toString().trim();
    order.paymentMethod = preservedMethod;
    order.paymentMode = preservedMethod;
    if (!Array.isArray(order.paymentDetails) || order.paymentDetails.length === 0) {
      order.paymentDetails = [
        {
          paymentType: preservedMethod,
          paymentName: preservedMethod,
          amount: order.totalAmount,
          paymentMethod: preservedMethod,
        },
      ];
    }
    order.paymentStatus = 'paid';
    order.isPaid = true;
    order.status = 'completed';
    order.completedAt = order.completedAt || new Date();
    order.invoiceGenerated = true;
    await order.save();

    const sale = await Sale.findOneAndUpdate(
      { businessId: bId, orderId: order._id },
      {
        $set: {
          orderNumber: order.orderNumber,
          orderType: order.orderType,
          tableNumber: order.tableNumber || '',
          customerName: order.customerName || '',
          customerPhone: order.customerPhone || '',
          items: (order.items || []).map((i) => ({
            name: i.name,
            price: i.price,
            quantity: i.quantity,
            foodType: i.foodType || 'veg',
          })),
          subtotal: order.subtotal,
          discountAmount: order.discountAmount || 0,
          taxAmount: order.taxAmount || 0,
          tipAmount: order.tipAmount || 0,
          roundOff: order.roundOff || 0,
          totalAmount: order.totalAmount,
          paymentMethod: preservedMethod.toLowerCase(),
          saleDate: order.completedAt || new Date(),
        },
        $setOnInsert: { businessId: bId, orderId: order._id },
      },
      { upsert: true, new: true }
    );

    const recipeDeductedItems = new Set();
    try {
      const invRes = await inventoryService.deductRecipeInventoryForOrder(bId, order);
      if (invRes && Array.isArray(invRes.summary)) {
        invRes.summary.forEach((s) => {
          if (s.productId) recipeDeductedItems.add(s.productId.toString());
          if (s.productName) recipeDeductedItems.add(s.productName.toString().toLowerCase().trim());
        });
      }
    } catch (invErr) {
      console.warn('[completePaidOrder] Recipe inventory deduction warning:', invErr.message);
    }
    for (const item of order.items || []) {
      const pId = item.productId ? item.productId.toString() : '';
      const pName = (item.name || '').toString().toLowerCase().trim();
      if (pId && !recipeDeductedItems.has(pId) && !recipeDeductedItems.has(pName)) {
        await Product.findOneAndUpdate(
          { _id: item.productId, businessId: bId, trackInventory: true, stock: { $gt: 0 } },
          { $inc: { stock: -item.quantity } }
        ).catch(() => {});
      }
    }

    if (order.couponCode) {
      try {
        await couponService.recordRedemption(bId, {
          couponCode: order.couponCode,
          orderId: order._id,
          orderNumber: order.orderNumber,
          customerPhone: order.customerPhone,
          customerName: order.customerName,
          orderSubtotal: order.subtotal,
          discountAmount: order.couponDiscount || order.discountAmount || 0,
          finalOrderAmount: order.totalAmount,
        });
      } catch (cpErr) {
        console.warn('[completePaidOrder] Coupon redemption warning:', cpErr.message);
      }
    }

    if (order.tableNumber) {
      await this._releaseDineInTable(bId, order.tableNumber);
    }

    if (order.customerPhone && order.customerPhone.trim()) {
      await Customer.findOneAndUpdate(
        { businessId: bId, phone: order.customerPhone.trim() },
        {
          $inc: { totalSpent: order.totalAmount, totalOrders: 1 },
          $set: { lastVisit: new Date(), name: order.customerName || 'Walk-in Guest' },
        },
        { upsert: true }
      ).catch(() => {});
      loyaltyService.awardPointsForCompletedOrder(bId, order).catch(() => {});
      feedbackService.triggerPostBillingFeedback(bId, order).catch(() => {});
    }

    try {
      socketService.emitOrderSettled(bId.toString(), {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        totalAmount: order.totalAmount,
        status: 'completed',
        paymentStatus: 'paid',
        isPaid: true,
        paymentMethod: order.paymentMethod,
        order: order.toJSON ? order.toJSON() : order,
        sale: sale && sale.toJSON ? sale.toJSON() : sale,
      });
      socketService.emitOrderUpdated(bId.toString(), {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        paymentStatus: order.paymentStatus,
        isPaid: true,
        paymentMethod: order.paymentMethod,
        order: order.toJSON ? order.toJSON() : order,
      });
    } catch (_) {}

    return {
      order,
      sale,
      invoice: {
        invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
        invoiceDate: order.completedAt || order.createdAt,
        totalAmount: order.totalAmount,
      },
      message: 'Paid order marked completed',
    };
  }

  async settleOrder(businessId, orderId, paymentData = {}) {
    const bId = mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    let order = null;
    if (mongoose.Types.ObjectId.isValid(orderId)) {
      order = await Order.findOne({ _id: orderId, businessId: bId });
    }
    if (!order) {
      order = await Order.findOne({
        businessId: bId,
        $or: [
          { clientSyncId: orderId },
          { localOrderId: orderId },
          { orderNumber: orderId },
          { orderNumber: (orderId || '').replace('ord_', '').replace('ORD-', '') },
        ],
      });
    }
    if (!order && (paymentData.tableNumber || paymentData.tableCode || paymentData.table)) {
      const tRef = (paymentData.tableNumber || paymentData.tableCode || paymentData.table).toString().trim();
      order = await this.getActiveTableOrder(bId, tRef);
    }
    if (!order) {
      if (Array.isArray(paymentData.items) && paymentData.items.length > 0) {
        const createResult = await this.generatePosOrder(bId, {
          ...paymentData,
          orderId: orderId,
          clientSyncId: orderId,
          status: 'completed',
          isPaid: true,
          paymentStatus: 'paid',
        });
        return createResult;
      }
    }
    if (!order) {
      throw ApiError.notFound('Order not found for settlement');
    }

    // Idempotency: if already settled
    if (order.status === 'completed' && order.paymentStatus === 'paid' && order.isPaid) {
      if (order.tableNumber) {
        await this._releaseDineInTable(bId, order.tableNumber);
      }
      const existingSale = await Sale.findOne({ businessId: bId, orderId: order._id });
      const lastPrintLog = await PrintLog.findOne({ businessId: bId, orderId: order._id, paymentStatus: 'paid' }).sort({ createdAt: -1 });
      return {
        order,
        sale: existingSale,
        invoice: {
          invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
          invoiceDate: order.completedAt || order.createdAt,
          totalAmount: order.totalAmount,
        },
        printLog: lastPrintLog,
        isExisting: true,
        message: 'Order already settled',
      };
    }

    const paymentMethod = (paymentData.paymentMethod || paymentData.paymentMode || 'Cash').toString().trim();
    const paymentDetails = Array.isArray(paymentData.paymentDetails) && paymentData.paymentDetails.length > 0
      ? paymentData.paymentDetails
      : [
          {
            paymentType: paymentMethod,
            paymentName: paymentMethod,
            amount: paymentData.amountPaid !== undefined ? Number(paymentData.amountPaid) : order.totalAmount,
            paymentMethod,
            ncReason: paymentData.ncReason || '',
          },
        ];

    order.paymentMethod = paymentMethod;
    order.paymentMode = paymentMethod;
    order.paymentDetails = paymentDetails;
    order.paymentStatus = 'paid';
    order.isPaid = true;
    order.status = 'completed';
    order.completedAt = new Date();
    order.invoiceGenerated = true;
    const staffId = (paymentData.staffId || paymentData.waiterId || paymentData.cashierId || paymentData.CreatedByUserId || paymentData.createdByUserId || order.staffId || '').toString().trim();
    const staffName = (paymentData.staffName || paymentData.servedBy || paymentData.waiterName || paymentData.cashierName || order.staffName || '').toString().trim();
    const staffRole = (paymentData.staffRole || paymentData.role || order.staffRole || '').toString().trim();
    const servedBy = (paymentData.servedBy || staffName || order.servedBy || '').toString().trim();
    if (staffId) order.staffId = staffId;
    if (staffName) order.staffName = staffName;
    if (staffRole) order.staffRole = staffRole;
    if (servedBy) order.servedBy = servedBy;
    if (paymentData.roundOff !== undefined) {
      order.roundOff = Number(paymentData.roundOff) || 0;
    }
    if (paymentData.totalAmount !== undefined) {
      order.totalAmount = Number(paymentData.totalAmount);
    }
    if (paymentData.couponCode != null) {
      order.couponCode = String(paymentData.couponCode).trim().toUpperCase();
    }
    if (paymentData.couponDiscount != null) {
      order.couponDiscount = Number(paymentData.couponDiscount) || 0;
    }
    if (paymentData.discountAmount != null) {
      order.discountAmount = Number(paymentData.discountAmount) || 0;
    }
    this._applySettlementLoyaltyAndCustomerFields(order, paymentData);
    await order.save();

    // 1. Create or Upsert Sale record (ensures exactly 1 sale record per settled order!)
    const sale = await Sale.findOneAndUpdate(
      { businessId: bId, orderId: order._id },
      {
        $set: {
          orderNumber: order.orderNumber,
          orderType: order.orderType,
          tableNumber: order.tableNumber || '',
          customerName: order.customerName || '',
          customerPhone: order.customerPhone || '',
          items: (order.items || []).map((i) => ({
            name: i.name,
            price: i.price,
            quantity: i.quantity,
            foodType: i.foodType || 'veg',
          })),
          subtotal: order.subtotal,
          discountAmount: order.discountAmount || 0,
          taxAmount: order.taxAmount || 0,
          tipAmount: order.tipAmount || 0,
          roundOff: order.roundOff || 0,
          totalAmount: order.totalAmount,
          paymentMethod: paymentMethod.toLowerCase(),
          saleDate: order.completedAt || new Date(),
        },
        $setOnInsert: { businessId: bId, orderId: order._id },
      },
      { upsert: true, new: true }
    );

    // 2. Deduct raw material restaurant inventory according to configured recipes
    const recipeDeductedItems = new Set();
    try {
      const invRes = await inventoryService.deductRecipeInventoryForOrder(bId, order);
      if (invRes && Array.isArray(invRes.summary)) {
        invRes.summary.forEach((s) => {
          if (s.productId) recipeDeductedItems.add(s.productId.toString());
          if (s.productName) recipeDeductedItems.add(s.productName.toString().toLowerCase().trim());
        });
      }
    } catch (invErr) {
      console.warn('[settleOrder] Recipe inventory deduction warning:', invErr.message);
    }

    // Direct inventory deduction ONLY for items that did NOT use recipe stock
    for (const item of order.items) {
      const pId = item.productId ? item.productId.toString() : '';
      const pName = (item.name || '').toString().toLowerCase().trim();
      if (pId && !recipeDeductedItems.has(pId) && !recipeDeductedItems.has(pName)) {
        await Product.findOneAndUpdate(
          { _id: item.productId, businessId: bId, trackInventory: true, stock: { $gt: 0 } },
          { $inc: { stock: -item.quantity } }
        );
      }
    }

    // Record coupon redemption if coupon applied
    if (order.couponCode) {
      try {
        await couponService.recordRedemption(bId, {
          couponCode: order.couponCode,
          orderId: order._id,
          orderNumber: order.orderNumber,
          customerPhone: order.customerPhone,
          customerName: order.customerName,
          orderSubtotal: order.subtotal,
          discountAmount: order.couponDiscount || order.discountAmount || 0,
          finalOrderAmount: order.totalAmount,
        });
      } catch (cpErr) {
        console.warn('[settleOrder] Coupon redemption logging warning:', cpErr.message);
      }
    }

    // 3. Free Table if dineIn
    if (order.tableNumber) {
      const cleanTable = order.tableNumber.toString().replace(/\D/g, '');
      await Order.updateMany(
        {
          businessId: bId,
          _id: { $ne: order._id },
          $or: [
            { tableNumber: order.tableNumber },
            ...(cleanTable
              ? [
                  { tableNumber: `T-${cleanTable}` },
                  { tableNumber: `Table ${cleanTable}` },
                  { tableNumber: cleanTable },
                ]
              : []),
          ],
          status: { $in: ['pending', 'preparing', 'ready'] },
        },
        {
          $set: {
            status: 'completed',
            paymentStatus: 'paid',
            isPaid: true,
            completedAt: new Date(),
          },
        }
      );
      await this._releaseDineInTable(bId, order.tableNumber);
    } else {
      // Also resolve any duplicate pending/preparing orders for takeaway/delivery
      await Order.updateMany(
        {
          businessId: bId,
          _id: { $ne: order._id },
          orderType: { $regex: new RegExp(`^${order.orderType}$`, 'i') },
          status: { $in: ['pending', 'preparing', 'ready'] },
        },
        {
          $set: {
            status: 'completed',
            paymentStatus: 'paid',
            isPaid: true,
            completedAt: new Date(),
          },
        }
      );
    }

    // 4. Update Customer CRM metrics
    if (order.customerPhone && order.customerPhone.trim()) {
      await Customer.findOneAndUpdate(
        { businessId: bId, phone: order.customerPhone.trim() },
        {
          $inc: { totalSpent: order.totalAmount, totalOrders: 1 },
          $set: { lastVisit: new Date(), name: order.customerName || 'Walk-in Guest' },
        },
        { upsert: true }
      );

      // Settle cashback redemption / earn award & send appropriate Utility WhatsApp template
      loyaltyService.awardPointsForCompletedOrder(bId, order).catch(err => console.warn('[OrderService.settleOrder] awardPointsForCompletedOrder error:', err.message));
      feedbackService.triggerPostBillingFeedback(bId, order).catch(err => console.warn('[OrderService.settleOrder] triggerPostBillingFeedback error:', err.message));
    }

    // 5. Create final paid receipt PrintLog
    const existingPrintsCount = await PrintLog.countDocuments({ businessId: bId, orderId: order._id });
    const printNumber = existingPrintsCount + 1;

    const printLog = await PrintLog.create({
      businessId: bId,
      orderId: order._id,
      orderNumber: order.orderNumber,
      printNumber,
      printType: 'receipt',
      orderStatus: 'completed',
      paymentStatus: 'paid',
      paymentMethod,
      subtotal: order.subtotal,
      discountAmount: order.discountAmount,
      taxAmount: order.taxAmount,
      cgst: order.cgst,
      sgst: order.sgst,
      igst: order.igst,
      tipAmount: order.tipAmount,
      totalAmount: order.totalAmount,
      orderType: order.orderType,
      tableNumber: order.tableNumber,
      deliveryAddress: order.deliveryAddress,
      customerName: order.customerName,
      customerPhone: order.customerPhone,
      items: order.items.map((i) => ({
        productId: i.productId ? i.productId.toString() : '',
        name: i.name,
        price: i.price,
        quantity: i.quantity,
        foodType: i.foodType,
        note: i.note,
        totalPrice: Number((i.price * i.quantity).toFixed(2)),
      })),
      invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
      isReprint: false,
      printedBy: (paymentData.user || paymentData.CreatedByUserId || '').toString().trim(),
      notes: `Final Settlement Receipt #${printNumber}`,
    });

    // Broadcast real-time order settlement to all connected devices in this business
    try {
      socketService.emitOrderSettled(bId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        totalAmount: order.totalAmount,
        status: 'completed',
        paymentStatus: 'paid',
        paymentMethod,
        completedAt: order.completedAt,
        order: order.toJSON ? order.toJSON() : order,
        sale: sale && sale.toJSON ? sale.toJSON() : sale,
      });
      socketService.emitOrderUpdated(bId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: 'completed',
        paymentStatus: 'paid',
        order: order.toJSON ? order.toJSON() : order,
      });
    } catch (sockErr) {
      console.warn('[settleOrder] Socket emission warning:', sockErr.message);
    }

    return {
      success: true,
      order,
      sale,
      invoice: {
        invoiceNumber: order.invoiceNumber || `INV-${order.orderNumber}`,
        invoiceDate: order.completedAt,
        totalAmount: order.totalAmount,
      },
      printLog,
    };
  }

  async getActiveTableOrder(businessId, tableNumber) {
    const order = await Order.findOne({
      businessId,
      tableNumber,
      status: { $in: ['pending', 'preparing', 'ready'] },
    }).sort({ createdAt: -1 });

    return order;
  }

  /**
   * Permanently delete an order across MongoDB Order, Sale, and PrintLog collections,
   * freeing any associated table and broadcasting real-time socket events.
   */
  async deleteOrder(businessId, orderId, user = null) {
    const bId = businessId && mongoose.Types.ObjectId.isValid(businessId) ? new mongoose.Types.ObjectId(businessId) : businessId;
    const rawLookup = (orderId || '').toString().trim();
    const cleanNum = rawLookup.replace(/^#/, '');

    // Find order by _id, orderNumber, localOrderId, or clientSyncId
    let order = null;
    if (mongoose.Types.ObjectId.isValid(rawLookup)) {
      order = await Order.findOne(bId ? { _id: rawLookup, businessId: bId } : { _id: rawLookup });
    }
    if (!order && cleanNum) {
      const orConditions = [
        { orderNumber: rawLookup },
        { orderNumber: `#${cleanNum}` },
        { orderNumber: cleanNum },
        { localOrderId: rawLookup },
        { clientSyncId: rawLookup },
      ];
      order = await Order.findOne(bId ? { businessId: bId, $or: orConditions } : { $or: orConditions });
    }

    if (!order && cleanNum) {
      // Direct global fallback lookup without business filter if superadmin or cross-business call
      order = await Order.findOne({
        $or: [
          { orderNumber: rawLookup },
          { orderNumber: `#${cleanNum}` },
          { orderNumber: cleanNum },
        ],
      });
    }

    if (!order) {
      throw new ApiError(404, `Order '${rawLookup}' not found in database`);
    }

    // STRICT IMMUTABILITY CHECK FOR COMPLETED ORDERS:
    // Completed or paid orders can NEVER be deleted by staff, cashiers, owners, or normal app operations.
    // They can ONLY be deleted directly from database or Superadmin panel by a verified SuperAdmin.
    const isSuperAdmin = user && (
      user.role === 'superadmin' ||
      user.isSuperAdmin === true ||
      (user.email || '').toLowerCase() === 'chandanyaduvanshi190@gmail.com'
    );

    const isOrderCompleted = order.status === 'completed' || order.isPaid === true || order.paymentStatus === 'paid';
    if (isOrderCompleted && !isSuperAdmin) {
      throw ApiError.forbidden(
        'Completed orders cannot be deleted. Completed orders are permanently protected and can only be deleted directly from database or Superadmin panel.'
      );
    }

    const orderNumber = order.orderNumber;
    const targetBusinessId = order.businessId;

    // 1. Delete associated Sale record(s) so sales reports and dashboard update cleanly
    await Sale.deleteMany({
      $or: [
        { orderId: order._id },
        { orderNumber: orderNumber },
        { 'order.orderNumber': orderNumber },
        { orderNumber: cleanNum },
        { orderNumber: `#${cleanNum}` },
      ],
    });

    // 2. Delete associated PrintLog record(s)
    await PrintLog.deleteMany({
      $or: [
        { orderId: order._id },
        { orderNumber: orderNumber },
        { orderNumber: cleanNum },
        { orderNumber: `#${cleanNum}` },
      ],
    });

    // 3. Free table if order was active on table
    if (order.tableNumber) {
      const tableQuery = this._getTableQuery(targetBusinessId, order.tableNumber);
      const table = await Table.findOne(tableQuery);
      if (table && (table.currentOrderNumber === orderNumber || table.activeOrderNumber === orderNumber || (table.currentOrderId && table.currentOrderId.toString() === order._id.toString()))) {
        table.status = 'free';
        table.currentOrderId = null;
        table.currentOrderNumber = null;
        table.currentOrderTotal = 0;
        table.activeItemCount = 0;
        table.occupiedSince = null;
        await table.save();

        try {
          socketService.emitTableUpdated(targetBusinessId, table);
        } catch (_) {}
      }
    }

    // 4. Delete the order document itself (allowCompletedDelete: true passes model pre-hooks for authorized superadmin deletion)
    await Order.deleteOne({ _id: order._id }, { allowCompletedDelete: true });

    // 5. Broadcast real-time deletion to all connected clients
    try {
      socketService.emitOrderDeleted(targetBusinessId, {
        orderId: order._id.toString(),
        orderNumber: orderNumber,
        businessId: targetBusinessId.toString(),
      });
    } catch (_) {}

    return {
      success: true,
      deletedOrderId: order._id.toString(),
      deletedOrderNumber: orderNumber,
    };
  }

  async deleteOrderByNumber(businessId, orderNumber, user = null) {
    return this.deleteOrder(businessId, orderNumber, user);
  }
}

module.exports = new OrderService();
