function orderReceipt(order, { appended = false } = {}) {
  const receipt = {
    orderId: order._id,
    orderNumber: order.orderNumber,
    businessId: order.businessId,
    status: order.status,
    orderType: order.orderType,
    tableNumber: order.tableNumber || '',
    items: order.items || [],
    subtotal: order.subtotal || 0,
    taxAmount: order.taxAmount || 0,
    deliveryCharge: order.deliveryCharge || 0,
    discountAmount: order.discountAmount || 0,
    couponCode: order.couponCode || '',
    totalAmount: order.totalAmount,
    paymentMethod: order.paymentMethod || '',
    paymentStatus: order.paymentStatus,
    isPaid: Boolean(order.isPaid),
    upiUtr: order.upiUtr || '',
    storefrontPaymentId: order.storefrontPaymentId || '',
    customerName: order.customerName || '',
    customerPhone: order.customerPhone || '',
    deliveryAddress: order.deliveryAddress || '',
    notes: order.notes || '',
    createdAt: order.createdAt,
  };
  if (appended) receipt.appended = true;
  return receipt;
}

function notifyMerchant(order) {
  const { businessId, orderNumber, tableNumber } = order;
  const bId = businessId.toString();
  const isDineIn = order.orderType === 'dineIn';

  // 1. Emit real-time socket events across all connected POS terminals
  try {
    const socketService = require('./socketService');
    if (socketService) {
      const orderJson = order.toJSON ? order.toJSON() : order;
      const tableLabel = tableNumber ? ` • Table ${tableNumber}` : '';
      const paidLabel = order.isPaid ? ' • PAID' : '';
      socketService.broadcastToBusiness(bId, 'new_order', {
        order: orderJson,
        alertTitle: isDineIn ? `🍽️ New Table Order (${tableNumber ? `Table ${tableNumber}` : 'Dine-In'})!` : '🔔 New Online Order Received!',
        alertMessage: `Order #${orderNumber} for ₹${order.totalAmount}${tableLabel}${paidLabel}`,
      });
      socketService.emitOrderCreated(bId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        totalAmount: order.totalAmount,
        orderType: order.orderType,
        orderSource: order.orderSource || 'storefront',
        status: 'pending',
        isPaid: Boolean(order.isPaid),
        paymentStatus: order.paymentStatus,
        paymentMethod: order.paymentMethod || '',
        order: orderJson,
      });
      socketService.emitWhatsAppOrderRequest(bId, {
        order: orderJson,
        customerName: order.customerName,
        customerPhone: order.customerPhone,
        totalAmount: order.totalAmount,
        orderType: order.orderType,
        tableNumber: order.tableNumber || '',
        orderSource: order.orderSource || 'storefront',
        isPaid: Boolean(order.isPaid),
        paymentStatus: order.paymentStatus || 'pending',
        paymentMethod: order.paymentMethod || '',
      });
    }
  } catch (sockErr) {
    console.warn('[storefrontController] Socket emission notice:', sockErr.message);
  }

  // 2. Dispatch high-priority push notification so device rings even if app is closed / locked
  try {
    const pushNotificationService = require('./pushNotificationService');
    const tableLabel = order.tableNumber ? ` • Table ${tableNumber}` : '';
    pushNotificationService.sendPushNotificationToBusiness({
      businessId: bId,
      title: `🔔 #${order.orderNumber} • ₹${order.totalAmount}${tableLabel}${order.isPaid ? ' (PAID)' : ''}`,
      message: `${order.customerName || 'Customer'} • ${(order.orderType || 'takeaway').toUpperCase()}${tableLabel}`,
      data: {
        type: 'whatsapp_order_request',
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        customerPhone: order.customerPhone || '',
        customerName: order.customerName || 'Customer',
        totalAmount: String(order.totalAmount || 0),
        orderType: order.orderType || 'dineIn',
        tableNumber: order.tableNumber || '',
        orderSource: order.orderSource,
        isPaid: String(Boolean(order.isPaid)),
        paymentStatus: order.paymentStatus,
        paymentMethod: order.paymentMethod,
        upiUtr: order.upiUtr || '',
        deliveryAddress: order.deliveryAddress || '',
        notes: order.notes || '',
        items: JSON.stringify(order.items || []),
        createdAt: (order.createdAt || new Date()).toISOString(),
      },
    }).catch((err) => console.warn('[storefrontController] Push dispatch notice:', err.message));
  } catch (pushErr) {
    console.warn('[storefrontController] Push notification notice:', pushErr.message);
  }
}

function notifyTableItemsAdded(order, addedItems = [], { batchKey = '' } = {}) {
  const bId = order.businessId.toString();
  const tableLabel = order.tableNumber ? `Table ${order.tableNumber}` : 'Dine-In';
  const addedSummary = addedItems
    .map((line) => `${line.quantity || 1}x ${line.name}`)
    .slice(0, 3)
    .join(', ');
  const resolvedBatchKey = batchKey || `${order._id}_${order.kotNumber || 0}_${order.items?.length || 0}_${order.totalAmount || 0}`;

  try {
    const socketService = require('./socketService');
    if (socketService) {
      const orderJson = order.toJSON ? order.toJSON() : order;
      socketService.emitOrderUpdated?.(bId, {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        paymentStatus: order.paymentStatus,
        isPaid: Boolean(order.isPaid),
        kotNumber: order.kotNumber || 0,
        kotBatchKey: resolvedBatchKey,
        itemsAdded: addedItems,
        order: orderJson,
      });
      socketService.broadcastToBusiness?.(bId, 'table_items_added', {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        tableNumber: order.tableNumber || '',
        status: order.status,
        kotNumber: order.kotNumber || 0,
        kotBatchKey: resolvedBatchKey,
        addedItems,
        subtotal: order.subtotal || 0,
        discountAmount: order.discountAmount || 0,
        taxAmount: order.taxAmount || 0,
        totalAmount: order.totalAmount,
        order: orderJson,
        alertTitle: `🍽️ Items Added (${tableLabel})`,
        alertMessage: `${addedSummary || 'New items'} added to #${order.orderNumber} (Total ₹${order.totalAmount})`,
      });
    }
  } catch (sockErr) {
    console.warn('[storefrontController] Table add-item socket notice:', sockErr.message);
  }

  try {
    const pushNotificationService = require('./pushNotificationService');
    pushNotificationService.sendPushNotificationToBusiness({
      businessId: bId,
      title: `🍽️ ${tableLabel} Added Items • #${order.orderNumber}`,
      message: `${addedSummary || 'New items added'} • Updated Bill ₹${order.totalAmount}`,
      data: {
        type: order.status === 'pending' ? 'whatsapp_order_request' : 'table_items_added',
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        customerPhone: order.customerPhone || '',
        customerName: order.customerName || 'Customer',
        totalAmount: String(order.totalAmount || 0),
        orderType: order.orderType || 'dineIn',
        tableNumber: order.tableNumber || '',
        orderSource: order.orderSource || 'storefront',
        isPaid: String(Boolean(order.isPaid)),
        paymentStatus: order.paymentStatus || 'pending',
        paymentMethod: order.paymentMethod || '',
        notes: order.notes || '',
        items: JSON.stringify(order.items || []),
        createdAt: (order.createdAt || new Date()).toISOString(),
      },
    }).catch((err) => console.warn('[storefrontController] Table add-item push notice:', err.message));
  } catch (pushErr) {
    console.warn('[storefrontController] Table add-item push notice:', pushErr.message);
  }
}

module.exports = { orderReceipt, notifyMerchant, notifyTableItemsAdded };
