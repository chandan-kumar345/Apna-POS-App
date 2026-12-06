const Product = require('../models/Product');
const Extra = require('../models/Extra');
const Coupon = require('../models/Coupon');
const Campaign = require('../models/Campaign');
const couponService = require('./couponService');
const deliveryService = require('./deliveryService');
const ApiError = require('../utils/ApiError');

const money = (value) => Math.round((value + Number.EPSILON) * 100) / 100;
const objectId = /^[a-f0-9]{24}$/i;
const refresh = () => ApiError.conflict('Your cart price or availability changed. Refresh the storefront before paying.');

function priceOf(item) {
  if (item.salePrice > 0) return item.salePrice;
  return item.hasDiscount ? item.price * (1 - item.discountPercent / 100) : item.price;
}

async function priceLines(businessId, lines) {
  if (!Array.isArray(lines) || !lines.length || lines.length > 200) throw ApiError.badRequest('Invalid cart.');
  if (lines.some(l => !l || typeof l.productId !== 'string' || !Number.isSafeInteger(l.quantity) ||
      l.quantity < 1 || l.quantity > 999 || (l.addonIds != null && (!Array.isArray(l.addonIds) ||
        l.addonIds.length > 50 || !l.addonIds.every(id => typeof id === 'string' && objectId.test(id)))) ||
      (l.addonNames != null && (!Array.isArray(l.addonNames) || l.addonNames.length > 50 ||
        !l.addonNames.every(n => typeof n === 'string'))))) {
    throw ApiError.badRequest('Invalid product, quantity or add-on.');
  }
  const ids = lines.map(l => l.productId);
  const addonIds = lines.flatMap(l => l.addonIds || []);
  const addonNames = lines.flatMap(l => (l.addonNames || []).map(n => n.trim())).filter(Boolean);
  const [products, extras] = await Promise.all([
    Product.find({ businessId, isAvailable: true, $or: [
      { productId: { $in: ids } }, { _id: { $in: ids.filter(id => objectId.test(id)) } },
    ] }).lean(),
    (addonIds.length || addonNames.length)
      ? Extra.find({
          businessId,
          type: { $in: ['addon', 'extra'] },
          isAvailable: true,
          $or: [
            ...(addonIds.length ? [{ _id: { $in: addonIds } }] : []),
            ...(addonNames.length ? [{ name: { $in: addonNames } }] : []),
          ],
        }).lean()
      : [],
  ]);
  const quantities = new Map();
  return lines.map(line => {
    const product = products.find(p => String(p._id) === line.productId || p.productId === line.productId);
    if (!product) throw refresh();
    const rawVariant = String(line.variant || '').trim();
    const variants = Array.isArray(product.variants) ? product.variants : [];
    const variant = rawVariant
      ? variants.find(v => v.name === rawVariant || (v.name && rawVariant.startsWith(`${v.name} (`)))
      : variants[0];
    if (rawVariant && variants.length > 0 && !variant) throw refresh();
    const stockKey = String(product._id) + '|' + (variant?.name || '');
    const qty = (quantities.get(stockKey) || 0) + line.quantity;
    quantities.set(stockKey, qty);
    const stock = variant?.stock ?? product.stock;
    if (product.trackInventory !== false && stock >= 0 && qty > stock) throw refresh();
    const selectedById = (line.addonIds || []).map(id => {
      const extra = extras.find(e => String(e._id) === id);
      if (!extra || (extra.productId && ![product.productId, String(product._id)].includes(extra.productId)) ||
          (extra.categoryId && extra.categoryId.toLowerCase() !== product.category.toLowerCase())) throw refresh();
      return extra;
    });
    if (new Set(line.addonIds || []).size !== selectedById.length) throw refresh();
    const selectedByName = (line.addonIds?.length ? [] : (line.addonNames || [])).map(rawName => {
      const clean = rawName.trim().toLowerCase();
      const extra = extras.find(e =>
        String(e.name || '').trim().toLowerCase() === clean &&
        (!e.productId || [product.productId, String(product._id)].includes(e.productId)) &&
        (!e.categoryId || e.categoryId.toLowerCase() === product.category.toLowerCase())
      );
      if (!extra) throw refresh();
      return extra;
    });
    const selected = [...selectedById, ...selectedByName];
    const price = money(priceOf(variant || product) + selected.reduce((n, e) => n + (e.price || e.value || 0), 0));
    const notes = [selected.map(e => e.name).join(', '), String(line.instructions || '').trim()].filter(Boolean);
    return {
      productId: product.productId || String(product._id),
      name: product.name + (variant ? ' (' + variant.name + ')' : ''),
      category: product.category,
      price,
      quantity: line.quantity,
      foodType: product.foodType,
      note: notes.join(' • '),
    };
  });
}

async function discountFor(businessId, code, subtotal, cartItems, orderType, customerPhone, channel = 'online') {
  if (!code) return 0;
  const quote = await couponService.validateCoupon(businessId, { code, subtotal, cartItems, orderType, channel, customerPhone });
  if (quote.valid) return money(quote.discountAmount);
  // Same introductory offers displayed by the storefront when no matching merchant offer exists.
  if (['WELCOME50', 'CHEF20', 'FESTIVE100'].includes(code) &&
      !await Coupon.exists({ businessId, code }) &&
      !await Campaign.exists({ businessId, 'couponSettings.couponCode': code })) {
    if (code === 'WELCOME50' && subtotal >= 200) return 50;
    if (code === 'CHEF20' && subtotal >= 300) return money(Math.min(100, subtotal * 0.2));
    if (code === 'FESTIVE100' && subtotal >= 500) return 100;
  }
  throw ApiError.badRequest(quote.message || 'The selected coupon is unavailable.');
}

async function quote(business, customer, payload) {
  const rawType = String(payload.orderType || (payload.tableNumber ? 'dineIn' : 'delivery')).toLowerCase().replace(/[-_\s]/g, '');
  const isDineIn = rawType.includes('dine') || Boolean(payload.tableNumber);
  const orderType = isDineIn ? 'dineIn' : (rawType.includes('take') ? 'takeaway' : 'delivery');
  const paymentChannel = isDineIn ? 'table_qr' : 'profile';
  const couponChannel = isDineIn ? 'table_qr' : 'online';
  const tableNumber = isDineIn ? String(payload.tableNumber || '').trim() : '';

  if (business.storefront?.isOnline === false || business.orderSettings?.services?.[orderType] === false) {
    throw ApiError.badRequest('This storefront order type is unavailable.');
  }
  if (!['INR', '₹'].includes(business.business?.currency || 'INR')) throw ApiError.badRequest('UPI checkout requires INR.');
  const items = await priceLines(business._id, payload.items);
  const subtotal = money(items.reduce((sum, item) => sum + item.price * item.quantity, 0));
  const couponCode = String(payload.couponCode || '').trim().toUpperCase();
  const discountAmount = await discountFor(business._id, couponCode, subtotal, items, orderType, customer.phone, couponChannel);
  const tax = business.orderSettings?.tax;
  const taxAmount = tax?.type === 'no_gst' ? 0 : money(subtotal * (tax?.percentage || 0) / 100);
  let deliveryCharge = 0;
  if (!isDineIn && orderType === 'delivery') {
    const delivery = deliveryService.calculateDeliveryQuote(business, {
      orderType,
      subtotal,
      distanceKm: payload.distanceKm,
      latitude: payload.latitude,
      longitude: payload.longitude,
    });
    if (!delivery.deliverable) throw ApiError.badRequest(delivery.reason || 'Delivery is unavailable.');
    deliveryCharge = delivery.deliveryFee || 0;
  }
  const totalAmount = money(Math.max(0, subtotal + taxAmount + deliveryCharge - discountAmount));
  if (!(totalAmount > 0)) throw refresh();
  if (typeof payload.totalAmount === 'number' && Math.abs(money(payload.totalAmount) - totalAmount) > 2) {
    throw refresh();
  }
  return {
    businessId: business._id,
    customerId: customer._id,
    customerName: customer.name || String(payload.customerName || '').trim() || 'Valued Customer',
    customerPhone: customer.phone,
    items,
    orderType,
    tableNumber,
    tableCode: tableNumber,
    isDineIn,
    orderSource: 'storefront',
    paymentChannel,
    paymentMethod: 'UPI',
    paymentMode: 'UPI',
    deliveryAddress: isDineIn ? '' : String(payload.deliveryAddress || ''),
    notes: String(payload.notes || ''),
    subtotal,
    taxAmount,
    couponCode,
    couponDiscount: discountAmount,
    discountAmount,
    deliveryCharge,
    totalAmount,
  };
}

module.exports = { quote };
