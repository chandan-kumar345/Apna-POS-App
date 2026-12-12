const Business = require('../models/Business');
const Product = require('../models/Product');
const Category = require('../models/Category');
const Extra = require('../models/Extra');
const Order = require('../models/Order');
const Table = require('../models/Table');
const Coupon = require('../models/Coupon');
const Campaign = require('../models/Campaign');
const deliveryService = require('../services/deliveryService');
const paymentSettingsService = require('../services/paymentSettingsService');
const ApiResponse = require('../utils/ApiResponse');
const ApiError = require('../utils/ApiError');
const crypto = require('crypto');

const mongoose = require('mongoose');
const tableService = require('../services/tableService');

const { orderReceipt, notifyMerchant, notifyTableItemsAdded } = require('../services/storefrontOrderReceipt');

function buildTableMatcher(tableNumber, matchedTable = null) {
  const cleanTable = String(tableNumber || '').trim();
  const upperTable = cleanTable.toUpperCase();
  const parsedNum = parseInt(upperTable.replace(/[^0-9]/g, ''), 10);
  const aliases = new Set([cleanTable, upperTable].filter(Boolean));
  if (matchedTable?.name) aliases.add(String(matchedTable.name).trim());
  if (!Number.isNaN(parsedNum) && parsedNum > 0) {
    const padded = String(parsedNum).padStart(2, '0');
    for (const candidate of [
      String(parsedNum),
      padded,
      `T${parsedNum}`,
      `T${padded}`,
      `T-${parsedNum}`,
      `T-${padded}`,
      `Table ${parsedNum}`,
      `Table ${padded}`,
    ]) {
      aliases.add(candidate);
    }
  }
  const numRegex = !Number.isNaN(parsedNum) && parsedNum > 0
    ? new RegExp(`^(?:(?:table\\s*|t[-\\s]*))?0*${parsedNum}$`, 'i')
    : null;
  const normalizedRaw = upperTable.replace(/\s+/g, '');
  const mongoConditions = [
    { tableNumber: { $in: Array.from(aliases) } },
    ...(numRegex ? [{ tableNumber: { $regex: numRegex } }] : []),
  ];
  return {
    mongoConditions,
    matches(candidate) {
      const value = String(candidate || '').trim();
      if (!value) return false;
      if (numRegex && numRegex.test(value)) return true;
      return value.toUpperCase().replace(/\s+/g, '') === normalizedRaw || aliases.has(value);
    },
  };
}

function mergeOrderItems(existingItems = [], addedItems = [], { markExistingPrinted = false } = {}) {
  const merged = existingItems.map((entry) => {
    const plain = entry && typeof entry.toObject === 'function' ? entry.toObject() : { ...entry };
    const qty = Math.max(1, Number(plain.quantity) || 1);
    const hasKotQty = plain.kotQuantity !== undefined &&
      plain.kotQuantity !== null &&
      Number.isFinite(Number(plain.kotQuantity));
    const kotQty = hasKotQty
      ? Math.max(0, Math.min(qty, Number(plain.kotQuantity)))
      : (markExistingPrinted ? qty : 0);
    return {
      ...(plain._id ? { _id: plain._id } : {}),
      productId: plain.productId,
      name: String(plain.name || '').trim(),
      price: Number(plain.price) || 0,
      quantity: qty,
      kotQuantity: kotQty,
      foodType: plain.foodType || 'veg',
      note: String(plain.note || '').trim(),
    };
  });
  for (const incoming of addedItems) {
    const normName = String(incoming.name || '').trim().toLowerCase();
    const normNote = String(incoming.note || '').trim();
    const normFood = incoming.foodType || 'veg';
    const normPrice = Number(incoming.price) || 0;
    const normProductId = incoming.productId != null ? String(incoming.productId) : '';
    const normQty = Math.max(1, Number(incoming.quantity) || 1);

    const existingIdx = merged.findIndex((row) =>
      row.name.toLowerCase() === normName &&
      Math.abs(row.price - normPrice) < 0.01 &&
      row.foodType === normFood &&
      row.note === normNote &&
      (!normProductId || !row.productId || String(row.productId) === normProductId)
    );
    if (existingIdx >= 0) {
      merged[existingIdx].quantity += normQty;
    } else {
      merged.push({
        productId: incoming.productId,
        name: String(incoming.name || '').trim(),
        price: normPrice,
        quantity: normQty,
        kotQuantity: 0,
        foodType: normFood,
        note: normNote,
      });
    }
  }
  return merged;
}

async function findActiveTableOrder({
  businessId,
  tableMatcher,
  matchedTable = null,
  existingOrderId = '',
  existingOrderNumber = '',
}) {
  const activeFilter = {
    businessId,
    orderType: 'dineIn',
    status: { $in: ['pending', 'preparing', 'ready'] },
    isPaid: { $ne: true },
    paymentStatus: { $ne: 'paid' },
  };
  const explicitConditions = [];
  if (existingOrderId && mongoose.Types.ObjectId.isValid(existingOrderId)) {
    explicitConditions.push({ _id: existingOrderId });
  }
  if (existingOrderNumber) {
    const cleanNum = existingOrderNumber.replace(/^#/, '').trim();
    explicitConditions.push({ orderNumber: existingOrderNumber });
    if (cleanNum) {
      explicitConditions.push({ orderNumber: cleanNum });
      explicitConditions.push({ orderNumber: `#${cleanNum}` });
    }
  }
  if (explicitConditions.length > 0) {
    const explicit = await Order.findOne({ ...activeFilter, $or: explicitConditions });
    if (explicit && tableMatcher.matches(explicit.tableNumber)) {
      return explicit;
    }
  }
  if (matchedTable?.currentOrderId && mongoose.Types.ObjectId.isValid(String(matchedTable.currentOrderId))) {
    const current = await Order.findOne({ ...activeFilter, _id: matchedTable.currentOrderId });
    if (current && tableMatcher.matches(current.tableNumber)) {
      return current;
    }
  }
  return Order.findOne({
    ...activeFilter,
    $or: tableMatcher.mongoConditions,
  }).sort({ createdAt: -1 });
}

function slugify(text) {
  if (!text) return 'store';
  return text
    .toString()
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '') || 'store';
}

async function resolveStorefrontBusiness(rawSlug, targetBusinessId = '') {
  const cleanId = (targetBusinessId || '').toString().trim();
  if (cleanId && /^[0-9a-fA-F]{24}$/.test(cleanId)) {
    const byId = await Business.findById(cleanId).lean();
    if (byId) return byId;
  }

  const cleanSlug = (rawSlug || '').trim().toLowerCase();
  if (!cleanSlug) return null;

  let business = await Business.findOne({
    $or: [
      { 'profile.slug': cleanSlug },
      { slug: cleanSlug },
      { 'storefront.slug': cleanSlug },
    ],
  }).lean();

  if (!business) {
    const slugRegex = new RegExp(
      '^' + cleanSlug.replace(/-/g, ' ').replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '$',
      'i'
    );
    business = await Business.findOne({
      $or: [
        { 'profile.companyName': { $regex: slugRegex } },
        { 'profile.name': { $regex: slugRegex } },
        { companyName: { $regex: slugRegex } },
        { name: { $regex: slugRegex } },
      ],
    }).lean();
  }

  if (!business && /^[0-9a-fA-F]{24}$/.test(cleanSlug)) {
    business = await Business.findById(cleanSlug).lean();
  }
  return business;
}

async function fetchPublicStorefrontCoupons(businessId) {
  if (!businessId || !/^[a-f\d]{24}$/i.test(String(businessId))) return [];
  const visible = await Campaign.find({
    businessId,
    'couponSettings.displayCouponInProfile': true,
  }).distinct('_id');
  const now = new Date();
  return Coupon.find({
    businessId,
    isActive: true,
    showInProfile: { $ne: false },
    feedbackOnly: { $ne: true },
    rewardSource: { $nin: ['feedback', 'google_review'] },
    $nor: [
      {
        title: { $in: ['Customer Feedback Reward', 'Google Review Bonus'] },
        code: /^(FB|GR)-/,
      },
    ],
    campaignId: { $in: [null, ...visible] },
    $and: [
      { $or: [{ startDate: null }, { startDate: { $lte: now } }] },
      { $or: [{ endDate: null }, { endDate: { $gte: new Date(now.getFullYear(), now.getMonth(), now.getDate(), 0, 0, 0) } }] },
    ],
  })
    .select(
      'code title description discountType rewardScope discountValue minCartAmount maxDiscountAmount ' +
      'isActive startDate endDate showInProfile displayPosition allowOnlineOrders allowTableQrOrders ' +
      'freeGiftProductId freeGiftProductName freeGiftProductPrice giftQuantity buyProductId buyProductName ' +
      'buyQuantity bogoDiscountPercent promoMode customRuleMode tieredRules priority'
    )
    .sort({ priority: -1, createdAt: -1 })
    .limit(100)
    .lean();
}

class StorefrontController {
  async fetchPublicStorefrontCoupons(businessId) {
    return fetchPublicStorefrontCoupons(businessId);
  }
  // Receipt holders can track status without a merchant login. Return no
  // customer/contact/billing data and require both receipt identifiers.
  async getOrderStatus(req, res, next) {
    try {
      const { orderId, slug } = req.params;
      const number = String(req.query.orderNumber || '').trim();
      if (!/^[a-f0-9]{24}$/i.test(orderId) || !number) {
        throw ApiError.notFound('Order not found');
      }
      const order = await Order.findOne({ _id: orderId, orderNumber: number })
        .select('businessId status paymentStatus kotStatus kotNumber orderNumber items subtotal discountAmount taxAmount totalAmount whatsappDetails.acceptanceStatus')
        .lean();
      if (!order) throw ApiError.notFound('Order not found');
      const business = await Business.findById(order.businessId)
        .select('profile.name profile.companyName profile.slug slug storefront.slug').lean();
      const names = [
        String(order.businessId), business?.profile?.slug, business?.slug,
        business?.storefront?.slug,
        business?.profile?.name && slugify(business.profile.name),
        business?.profile?.companyName && slugify(business.profile.companyName),
      ];
      if (!business || !names.some((name) => name && name.toLowerCase() === slug.toLowerCase())) {
        throw ApiError.notFound('Order not found');
      }
      let kotStatus = order.kotStatus;
      if (['pending', 'preparing'].includes(order.status)) {
        const table = await Table.findOne({
          businessId: order.businessId,
          $or: [{ currentOrderId: orderId }, { activeOrderNumber: order.orderNumber }],
        }).select('status').lean();
        if (['runningKot', 'running_kot'].includes(table?.status)) kotStatus = 'running';
      }
      res.set('Cache-Control', 'no-store');
      return ApiResponse.success(res, {
        orderId,
        orderNumber: order.orderNumber,
        status: order.status,
        paymentStatus: order.paymentStatus,
        kotStatus,
        kotNumber: order.kotNumber || 0,
        acceptanceStatus: order.whatsappDetails?.acceptanceStatus,
        items: Array.isArray(order.items) ? order.items : [],
        subtotal: Number(order.subtotal) || 0,
        discountAmount: Number(order.discountAmount) || 0,
        taxAmount: Number(order.taxAmount) || 0,
        totalAmount: Number(order.totalAmount) || 0,
      });
    } catch (error) { next(error); }
  }

  async getDeliveryQuote(req, res, next) {
    try {
      const rawSlug = (req.params.slug || '').trim().toLowerCase();
      if (!rawSlug) {
        throw new ApiError(400, 'Storefront slug is required');
      }
      const source = { ...(req.query || {}), ...(req.body || {}) };
      const business = await resolveStorefrontBusiness(
        rawSlug,
        source.businessId || source.restaurantId || ''
      );
      if (!business) throw new ApiError(404, 'Storefront business not found');

      const quote = deliveryService.calculateDeliveryQuote(business, {
        subtotal: source.subtotal,
        orderType: source.orderType || 'delivery',
        distanceKm: source.distanceKm,
        latitude: source.latitude ?? source.customerLat,
        longitude: source.longitude ?? source.customerLng,
      });
      return ApiResponse.success(res, quote, 'Delivery quote calculated');
    } catch (error) {
      next(error);
    }
  }

  async getPaymentQuote(req, res, next) {
    try {
      const rawSlug = (req.params.slug || '').trim().toLowerCase();
      if (!rawSlug) {
        throw new ApiError(400, 'Storefront slug is required');
      }
      const source = { ...(req.query || {}), ...(req.body || {}) };
      const business = await resolveStorefrontBusiness(
        rawSlug,
        source.businessId || source.restaurantId || ''
      );
      if (!business) throw new ApiError(404, 'Storefront business not found');

      const quote = paymentSettingsService.resolveCheckoutPaymentOptions(business, {
        channel: source.channel || (String(source.orderType || '').toLowerCase().includes('dine') ? 'table_qr' : 'profile'),
        orderType: source.orderType || 'delivery',
        subtotal: source.subtotal ?? 0,
        requestedMethod: source.paymentMethod ?? null,
      });
      return ApiResponse.success(res, quote, 'Payment quote calculated');
    } catch (error) {
      next(error);
    }
  }

  async getStorefront(req, res, next) {
    try {
      const rawSlug = (req.params.slug || '').trim().toLowerCase();
      if (!rawSlug) {
        throw new ApiError(400, 'Storefront slug is required');
      }

      const business = await resolveStorefrontBusiness(rawSlug);

      if (!business) throw new ApiError(404, 'Storefront business not found');
      const businessId = business._id;

      const config = business.storefront || {};
      const settings = business.orderSettings || {};
      const deliverySettings = deliveryService.normalizeDeliverySettings(business);
      const deliveryAvailability = deliveryService.checkDeliveryAvailability(business);
      const paymentSettings = paymentSettingsService.normalizePaymentSettings(business);
      const outletCoords = deliveryService.getOutletCoordinates(business);
      const resolvedDeliveryEta =
        (settings.deliverySettings?.configured ? deliverySettings.estimatedDeliveryTime : config.deliveryEta) ||
        config.deliveryEta ||
        deliverySettings.estimatedDeliveryTime ||
        '25–35 mins';
      const services = Object.entries(settings.services || {})
        .filter(([, enabled]) => enabled === true)
        .map(([key]) => ({ dineIn: 'Dine In', takeaway: 'Takeaway', delivery: 'Delivery' }[key]))
        .filter(Boolean);
      const resolvedUpi =
        paymentSettings.channels?.profile?.onlinePayment?.upiId ||
        settings.upiId ||
        '';
      const razorpayOk = require('../services/razorpayService').isConfigured();
      const isBrandingOnly = req.query.brandingOnly === 'true';
      const tableQuery = (req.query.T || req.query.t || req.query.table || req.query.tableNumber || '').toString().trim();
      const restaurantCodeQuery = (req.query.R || req.query.r || req.query.restaurant || '').toString().trim();
      const isTableQrRequest = Boolean(tableQuery);

      let paytmAccount = null;
      let categories = [];
      let products = [];
      let addons = [];
      let tables = [];
      let coupons = [];

      if (isBrandingOnly) {
        paytmAccount = resolvedUpi
          ? await require('../services/storefrontUpiCheckout').findAccount(business, resolvedUpi)
          : null;
      } else {
        [paytmAccount, categories, products, addons, tables, coupons] = await Promise.all([
          resolvedUpi
            ? require('../services/storefrontUpiCheckout').findAccount(business, resolvedUpi)
            : Promise.resolve(null),
          Category.find({ businessId, isActive: { $ne: false } })
            .select('name sortOrder')
            .sort({ sortOrder: 1, name: 1 })
            .lean(),
          Product.find({ businessId, isAvailable: { $ne: false } })
            .select('productId name category description price salePrice hasDiscount discountPercent image imageUrl images videoUrl gstPercent taxPercentage foodType itemType isAvailable stock variants addons rating')
            .sort({ createdAt: -1 })
            .lean(),
          Extra.find({ businessId, isAvailable: { $ne: false }, type: { $in: ['addon', 'extra'] } })
            .select('name price type code isAvailable')
            .lean(),
          tableQuery
            ? Table.find({ businessId }).select('tableNumber name floor capacity status').sort({ tableNumber: 1 }).lean()
            : Promise.resolve([]),
          fetchPublicStorefrontCoupons(businessId),
        ]);
      }

      const restaurant = {
        id: String(business._id),
        name: business.profile?.companyName || business.profile?.name || '',
        companyName: business.profile?.companyName || '',
        slug: business.profile?.slug || business.slug || rawSlug,
        tagline: business.profile?.tagline || '',
        cuisineType: business.profile?.cuisineType || business.business?.businessType || 'Indian & Continental',
        phone: business.profile?.phone || '',
        address: [business.address?.addressLine, business.address?.city, business.address?.state, business.address?.postalCode].filter(Boolean).join(', ') || '34, Chanakya Place, Delhi, 110059',
        logoUrl: business.profile?.profileImage || '',
        currencySymbol: ({ INR: '₹', USD: '$', EUR: '€', GBP: '£' })[business.business?.currency] || business.business?.currency || '₹',
        openingTime: settings.openingTime || '09:00 AM', closingTime: settings.closingTime || '11:00 PM',
        services,
        taxRate: settings.tax?.type === 'no_gst' ? 0 : (settings.tax?.percentage ?? 0),
        billingType: settings.tax?.type === 'no_gst' ? 'Non-GST' : 'GST',
        upiId: resolvedUpi,
        paytmConnected: Boolean(paytmAccount),
        storefrontUpiAvailable: Boolean(paytmAccount || (resolvedUpi && razorpayOk)),
        upiGatewayProvider: paytmAccount ? 'paytm' : (resolvedUpi && razorpayOk ? 'razorpay' : ''),
        paymentSettings,
        tableCount: settings.tableCount ?? 0,
        deliveryBaseCharge: deliverySettings.baseCharge,
        deliveryBaseDistanceKm: deliverySettings.baseDistanceKm,
        deliveryChargePerKm: deliverySettings.chargePerKm,
        deliveryChargeMode: deliverySettings.chargeMode,
        freeDeliveryEnabled: deliverySettings.freeDeliveryEnabled,
        freeDeliveryMinOrder: deliverySettings.freeDeliveryMinOrder,
        maxDeliveryDistanceKm: deliverySettings.maxDistanceKm,
        deliveryEnabled: deliverySettings.enabled,
        deliveryPrepTimeMinutes: deliverySettings.preparationTimeMinutes,
        deliveryAvailabilityMode: deliverySettings.availabilityMode,
        deliveryAvailableDays: deliverySettings.availableDays,
        deliveryStartTime: deliverySettings.startTime,
        deliveryEndTime: deliverySettings.endTime,
        deliverySettings,
        deliveryAvailability,
        outletLatitude: outletCoords?.latitude ?? null,
        outletLongitude: outletCoords?.longitude ?? null,
        isStorefrontOnline: config.isOnline ?? true,
        storefrontThemeColor: config.themeColorHex ?? 0xFFE65100,
        storefrontThemeColorEnd: config.themeColorEndHex ?? null,
        likesCount: 0,
        rating: business.profile?.rating ?? 4.6,
        reviewCount: business.profile?.reviewCount ?? '1.2k+',
        deliveryEta: resolvedDeliveryEta,
        pickupEta: config.pickupEta || '15–20 mins',
      };
      if (typeof res.set === 'function') {
        res.set('Cache-Control', 'public, max-age=10, stale-while-revalidate=30');
      }
      if (isBrandingOnly) {
        return ApiResponse.success(res, { restaurant }, 'Restaurant branding loaded');
      }

      const categoryNames = [...new Set(categories.length
        ? categories.map(c => c.name).filter(Boolean)
        : products.map(p => p.category).filter(Boolean))];

      const now = new Date();
      const configuredBanners = config.banners || [];
      let banners = configuredBanners.filter((b) => {
        if (b.isActive === false) return false;
        const showInOnlineStore = b.showInOnlineStore !== false;
        const showInTableQr = b.showInTableQr !== false;
        if (isTableQrRequest ? !showInTableQr : !showInOnlineStore) return false;
        if (b.startDate && new Date(b.startDate) > now) return false;
        if (b.endDate) {
          const end = new Date(b.endDate);
          if (end.getHours() === 0 && end.getMinutes() === 0 && end.getSeconds() === 0) {
            end.setHours(23, 59, 59, 999);
          }
          if (end < now) return false;
        }
        return true;
      }).sort((a, b) => (a.displayOrder || 0) - (b.displayOrder || 0));

      if (configuredBanners.length === 0 && banners.length === 0) {
        banners = [{
          id: 'combo-hero',
          headline: 'COMBO DELIGHT BOX',
          subtitle: 'Pizza + Fries + Cold Drink at exclusive prices',
          tag: 'SUPER SAVER COMBO',
          discountText: 'FLAT ₹100 OFF',
          couponCode: 'COMBO100',
          ctaText: 'GRAB COMBO →',
          ctaLink: '',
          imageUrl: 'https://images.unsplash.com/photo-1513104890138-7c749659a591?w=900&auto=format&fit=crop&q=80',
          isActive: true,
          showInOnlineStore: true,
          showInTableQr: true,
          displayOrder: 0,
        }];
      }

      let tableInfo = null;
      if (tableQuery) {
        const cleanTable = tableQuery.toUpperCase();
        const parsedNum = parseInt(cleanTable.replace(/[^0-9]/g, ''), 10);

        const configuredCount = (business?.orderSettings?.tableCount && business.orderSettings.tableCount > 0)
          ? business.orderSettings.tableCount
          : tables.length;
        const maxDbTableNum = tables.length > 0
          ? Math.max(...tables.map((t) => t.tableNumber || 0))
          : configuredCount;
        const totalTables = Math.max(configuredCount, tables.length, maxDbTableNum);

        // Check if the requested table exists or is within the business's allowed table limit (1..totalTables)
        const matchedTable = tables.find((t) =>
          (parsedNum && t.tableNumber === parsedNum) ||
          (t.name && t.name.toUpperCase().replace(/\s+/g, '') === cleanTable.replace(/\s+/g, '')) ||
          (cleanTable === `T${String(t.tableNumber).padStart(2, '0')}`)
        );

        const isWithinRange = !isNaN(parsedNum) && parsedNum >= 1 && parsedNum <= totalTables;
        const isValid = !!matchedTable || isWithinRange;

        if (isValid) {
          const finalNum = matchedTable ? matchedTable.tableNumber : parsedNum;
          tableInfo = {
            isValid: true,
            tableCode: `T${String(finalNum).padStart(2, '0')}`,
            tableNumber: finalNum,
            name: matchedTable?.name || `Table ${finalNum}`,
            floor: matchedTable?.floor || 'Ground Floor',
            capacity: matchedTable?.capacity || 4,
            isTableOrdering: true,
            restaurantCode: restaurantCodeQuery || 'R1',
            totalTables,
          };
        } else {
          tableInfo = {
            isValid: false,
            tableCode: cleanTable,
            tableNumber: !isNaN(parsedNum) ? parsedNum : null,
            totalTables,
            isTableOrdering: false,
            error: `Table ${cleanTable} is not available at ${restaurant.name}. This outlet only has ${totalTables} tables (Table 1 to Table ${totalTables}).`,
          };
        }
      }

      return ApiResponse.success(res, {
        restaurant,
        categories: categoryNames,
        products: products.map((p) => ({
          ...p,
          id: p._id ? p._id.toString() : (p.id || p.productId),
          productId: p.productId || (p._id ? p._id.toString() : p.id),
          itemType: p.itemType || p.foodType || 'Veg',
          rating: p.rating ?? 4.8,
          variants: Array.isArray(p.variants) ? p.variants : [],
          addons: Array.isArray(p.addons) ? p.addons : [],
        })),
        addons: addons.map((a) => ({
          ...a,
          id: a._id ? a._id.toString() : a.id,
        })),
        banners,
        isOnline: restaurant.isStorefrontOnline,
        themeColorHex: restaurant.storefrontThemeColor,
        themeColorEndHex: restaurant.storefrontThemeColorEnd,
        deliveryEta: config.deliveryEta || (settings.deliverySettings?.configured ? deliverySettings.estimatedDeliveryTime : ''),
        pickupEta: config.pickupEta || '',
        deliverySettings,
        deliveryAvailability,
        paymentSettings,
        coupons,
        table: tableInfo,
      }, 'Storefront loaded successfully');
    } catch (error) {
      next(error);
    }
  }

  async createStorefrontOrder(req, res, next) {
    try {
      const rawSlug = (req.params.slug || '').trim().toLowerCase();
      const orderPayload = req.body;

      const targetBusinessId = (orderPayload.businessId || orderPayload.restaurantId || '').toString().trim();
      let business = null;

      if (targetBusinessId && /^[0-9a-fA-F]{24}$/.test(targetBusinessId)) {
        business = await Business.findById(targetBusinessId);
      }

      if (!business && rawSlug) {
        const slugRegex = new RegExp('^' + rawSlug.replace(/-/g, ' ').replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '$', 'i');
        business = await Business.findOne({
          $or: [
            { 'profile.slug': rawSlug },
            { slug: rawSlug },
            { 'storefront.slug': rawSlug },
            { 'profile.companyName': { $regex: slugRegex } },
            { 'profile.name': { $regex: slugRegex } },
            { companyName: { $regex: slugRegex } },
            { name: { $regex: slugRegex } },
          ],
        });
      }

      if (!business && /^[0-9a-fA-F]{24}$/.test(rawSlug)) {
        business = await Business.findById(rawSlug);
      }

      if (!business) {
        throw new ApiError(404, 'Storefront business not found');
      }

      const businessId = business._id;

      let verifiedCustomer = null;
      const storefrontSessionToken = typeof req.get === 'function'
        ? req.get('x-storefront-session')
        : (req.headers?.['x-storefront-session'] || req.headers?.['X-Storefront-Session']);
      if (storefrontSessionToken) {
        verifiedCustomer = (await require('../services/storefrontCustomerAuthService')
          .authenticate(businessId, storefrontSessionToken)).customer;
        orderPayload.customerName = verifiedCustomer.name || 'Valued Customer';
        orderPayload.customerPhone = verifiedCustomer.phone;
      }
      const rawOrderType = (orderPayload.orderType || (orderPayload.tableNumber ? 'dineIn' : 'delivery')).toString();
      const cleanType = rawOrderType.toLowerCase().replace(/[-_\s]/g, '');
      const isDineIn = cleanType.includes('dine') || !!orderPayload.tableNumber || !!orderPayload.T;
      const orderType = isDineIn ? 'dineIn' : (cleanType.includes('take') ? 'takeaway' : 'delivery');
      const tableNumber = isDineIn ? (orderPayload.tableNumber || orderPayload.T || '').toString().trim() : '';

      let matchedTable = null;
      if (isDineIn) {
        const cleanTable = (tableNumber || '').toString().trim().toUpperCase();
        const parsedNum = parseInt(cleanTable.replace(/[^0-9]/g, ''), 10);
        const tables = await Table.find({ businessId }).lean();
        const configuredCount = (business?.orderSettings?.tableCount && business.orderSettings.tableCount > 0)
          ? business.orderSettings.tableCount
          : tables.length;
        const maxDbTableNum = tables.length > 0
          ? Math.max(...tables.map((t) => t.tableNumber || 0))
          : configuredCount;
        const totalTables = Math.max(configuredCount, tables.length, maxDbTableNum);

        matchedTable = tables.find((t) =>
          (parsedNum && t.tableNumber === parsedNum) ||
          (t.name && t.name.toUpperCase().replace(/\s+/g, '') === cleanTable.replace(/\s+/g, '')) ||
          (cleanTable === `T${String(t.tableNumber).padStart(2, '0')}`)
        );
        const isWithinRange = !isNaN(parsedNum) && parsedNum >= 1 && parsedNum <= totalTables;

        if (!matchedTable && !isWithinRange) {
          throw new ApiError(
            400,
            `Table ${tableNumber} is not available. This outlet only supports tables from 1 to ${totalTables}.`
          );
        }
      }

      const clientKey = String(orderPayload.idempotencyKey || orderPayload.orderId || '').trim().slice(0, 200);
      const receiptId = clientKey
        ? crypto.createHash('sha256').update(`${businessId}:storefront:${clientKey}`).digest('hex').slice(0, 24)
        : undefined;
      if (clientKey) {
        const existing = await Order.findOne({
          businessId,
          $or: [
            ...(receiptId ? [{ _id: receiptId }] : []),
            { idempotencyKey: clientKey },
            { appliedIdempotencyKeys: clientKey },
          ],
        });
        if (existing) {
          const appended = Array.isArray(existing.appliedIdempotencyKeys) &&
            existing.appliedIdempotencyKeys.includes(clientKey);
          return ApiResponse.created(
            res,
            orderReceipt(existing, { appended }),
            appended ? 'Items already added to order' : 'Order already received'
          );
        }
      }
      const items = (Array.isArray(orderPayload.items) ? orderPayload.items : []).map((line) => {
        const item = line.item || {};
        const type = String(line.foodType || item.itemType || 'veg').toLowerCase();
        return {
          productId: line.productId || item.productId || item.id,
          name: line.name || item.name,
          price: line.price ?? item.salePrice ?? item.price,
          quantity: line.quantity,
          foodType: type.includes('non') ? 'non_veg' : type.includes('egg') ? 'egg' : type.includes('beverage') ? 'beverage' : 'veg',
          note: line.note || line.instructions || '',
        };
      });
      if (!items.length) throw ApiError.badRequest('Add at least one product to place an order');
      let couponFields = {};
      if (orderPayload.couponCode) {
        const quote = await require('../services/couponService').validateCoupon(businessId, {
          code: String(orderPayload.couponCode), orderType, cartItems: items,
          subtotal: orderPayload.subtotal, customerPhone: orderPayload.customerPhone,
        });
        if (!quote.valid) throw ApiError.badRequest(quote.message);
        if (Math.abs(quote.discountAmount - Number(orderPayload.discountAmount || 0)) > 0.01) {
          throw ApiError.badRequest('The coupon discount changed. Apply the coupon again.');
        }
        couponFields = { couponCode: quote.coupon.code, couponDiscount: quote.discountAmount };
      }
      let effectiveDeliveryCharge = isDineIn ? 0 : (Number(orderPayload.deliveryCharge) || 0);
      let effectiveTotalAmount = Number(orderPayload.totalAmount || 0);
      if (!isDineIn && orderType === 'delivery') {
        const quote = deliveryService.calculateDeliveryQuote(business, {
          subtotal: Number(orderPayload.subtotal || 0),
          orderType: 'delivery',
          distanceKm: orderPayload.distanceKm,
          latitude: orderPayload.latitude ?? orderPayload.customerLat,
          longitude: orderPayload.longitude ?? orderPayload.customerLng,
        });
        if (!quote.available || !quote.withinCoverage) {
          throw ApiError.badRequest(quote.reason || 'Delivery is currently unavailable');
        }
        const hasConfiguredDelivery = business.orderSettings?.deliverySettings?.configured === true;
        const hasDistanceInput =
          orderPayload.distanceKm != null ||
          (orderPayload.latitude != null && orderPayload.longitude != null) ||
          (orderPayload.customerLat != null && orderPayload.customerLng != null);
        if (hasConfiguredDelivery || hasDistanceInput || orderPayload.deliveryCharge === undefined) {
          const previousFee = Number(orderPayload.deliveryCharge || 0);
          effectiveDeliveryCharge = quote.deliveryFee;
          if (orderPayload.totalAmount !== undefined && Math.abs(previousFee - effectiveDeliveryCharge) > 0.01) {
            effectiveTotalAmount = Math.max(
              0,
              Number((effectiveTotalAmount - previousFee + effectiveDeliveryCharge).toFixed(2))
            );
          }
        }
      }

      const paymentCheck = paymentSettingsService.validateOrderPaymentForStorefront(business, {
        isDineIn,
        orderType: isDineIn ? 'dineIn' : orderType,
        subtotal: Math.max(0, Number(orderPayload.subtotal || 0) - Number(orderPayload.discountAmount || 0)),
        paymentMethod: orderPayload.paymentMethod || '',
      });
      if (!paymentCheck.allowed) {
        throw ApiError.badRequest(
          paymentCheck.errorMessage || 'Selected payment method is unavailable for this order.'
        );
      }

      if (!isDineIn && /upi/i.test(paymentCheck.normalizedMethod) &&
          !/^pay at /i.test(paymentCheck.normalizedMethod)) {
        throw ApiError.conflict('Confirm your UPI payment through storefront checkout before placing this order.');
      }

      const clientCodCharge = Number(orderPayload.codCharge || 0);
      const effectiveCodCharge = paymentCheck.enforced ? (paymentCheck.codCharge || 0) : 0;
      if (paymentCheck.enforced && effectiveCodCharge !== clientCodCharge) {
        effectiveTotalAmount = Math.max(
          0,
          Number((effectiveTotalAmount - clientCodCharge + effectiveCodCharge).toFixed(2))
        );
      }

      if (isDineIn && tableNumber) {
        const tableMatcher = buildTableMatcher(tableNumber, matchedTable);
        const activeTableOrder = await findActiveTableOrder({
          businessId,
          tableMatcher,
          matchedTable,
          existingOrderId: String(
            orderPayload.existingOrderId || orderPayload.targetOrderId || orderPayload.appendToOrderId || ''
          ).trim(),
          existingOrderNumber: String(orderPayload.existingOrderNumber || '').trim(),
        });

        if (activeTableOrder) {
          const alreadyApplied = clientKey && (
            activeTableOrder.idempotencyKey === clientKey ||
            (Array.isArray(activeTableOrder.appliedIdempotencyKeys) &&
              activeTableOrder.appliedIdempotencyKeys.includes(clientKey))
          );
          if (alreadyApplied) {
            return ApiResponse.created(
              res,
              orderReceipt(activeTableOrder, { appended: true }),
              'Items already added to order'
            );
          }

          const addedSubtotal = orderPayload.subtotal !== undefined
            ? Number(orderPayload.subtotal) || 0
            : items.reduce((sum, i) => sum + (Number(i.price) || 0) * (Number(i.quantity) || 1), 0);
          const addedDiscount = Number(orderPayload.discountAmount || 0);
          const addedTax = Number(orderPayload.taxAmount || 0);
          const mergedSubtotal = Number((Number(activeTableOrder.subtotal || 0) + addedSubtotal).toFixed(2));
          const mergedDiscount = Number((Number(activeTableOrder.discountAmount || 0) + addedDiscount).toFixed(2));
          const mergedTax = Number((Number(activeTableOrder.taxAmount || 0) + addedTax).toFixed(2));
          const mergedCod = Number((Number(activeTableOrder.codCharge || 0) + effectiveCodCharge).toFixed(2));
          const mergedTotal = Number((Number(activeTableOrder.totalAmount || 0) + effectiveTotalAmount).toFixed(2));

          const isKitchenActive = ['preparing', 'ready'].includes(activeTableOrder.status) ||
            activeTableOrder.kotStatus === 'printed' ||
            ['runningKot', 'running_kot'].includes(matchedTable?.status);

          activeTableOrder.items = mergeOrderItems(activeTableOrder.items, items, {
            markExistingPrinted: isKitchenActive,
          });
          if (isKitchenActive) {
            activeTableOrder.kotNumber = (Number(activeTableOrder.kotNumber) || 1) + 1;
          }
          activeTableOrder.subtotal = mergedSubtotal;
          activeTableOrder.discountAmount = mergedDiscount;
          activeTableOrder.taxAmount = mergedTax;
          activeTableOrder.cgst = Number((mergedTax / 2).toFixed(2));
          activeTableOrder.sgst = Number((mergedTax / 2).toFixed(2));
          activeTableOrder.codCharge = mergedCod;
          activeTableOrder.totalAmount = mergedTotal;
          if (couponFields.couponCode) {
            if (!activeTableOrder.couponCode) activeTableOrder.couponCode = couponFields.couponCode;
            activeTableOrder.couponDiscount = Number(
              (Number(activeTableOrder.couponDiscount || 0) + Number(couponFields.couponDiscount || 0)).toFixed(2)
            );
          }
          if (activeTableOrder.status === 'ready') {
            activeTableOrder.status = 'preparing';
          }
          const incomingNote = String(orderPayload.notes || '').trim();
          if (incomingNote && !String(activeTableOrder.notes || '').includes(incomingNote)) {
            activeTableOrder.notes = activeTableOrder.notes
              ? `${activeTableOrder.notes} | ${incomingNote}`
              : incomingNote;
          }
          if (verifiedCustomer && !activeTableOrder.customerId) {
            activeTableOrder.customerId = verifiedCustomer._id;
          }
          if (!activeTableOrder.customerPhone && orderPayload.customerPhone) {
            activeTableOrder.customerPhone = orderPayload.customerPhone;
          }
          if (
            (!activeTableOrder.customerName || /^guest/i.test(activeTableOrder.customerName)) &&
            orderPayload.customerName &&
            !/^guest/i.test(orderPayload.customerName)
          ) {
            activeTableOrder.customerName = orderPayload.customerName;
          }
          if (clientKey) {
            const existingKeys = Array.isArray(activeTableOrder.appliedIdempotencyKeys)
              ? activeTableOrder.appliedIdempotencyKeys
              : [];
            activeTableOrder.appliedIdempotencyKeys = Array.from(new Set([...existingKeys, clientKey])).slice(-50);
          }

          await activeTableOrder.save();

          if (matchedTable) {
            try {
              const linked = matchedTable.currentOrderId &&
                String(matchedTable.currentOrderId) === String(activeTableOrder._id);
              const isBusy = ['runningKot', 'running_kot', 'occupied'].includes(matchedTable.status);
              if (linked || isBusy || activeTableOrder.status !== 'pending') {
                await Table.findByIdAndUpdate(matchedTable._id, {
                  $set: {
                    currentOrderId: activeTableOrder._id,
                    currentOrderTotal: activeTableOrder.totalAmount,
                    currentOrderNumber: activeTableOrder.orderNumber,
                    activeItemCount: activeTableOrder.items.length,
                  },
                });
                tableService.emitTableUpdateForTable?.(businessId, activeTableOrder.tableNumber || tableNumber);
              }
            } catch (tableSyncErr) {
              console.warn('[storefrontController] Table metadata sync notice:', tableSyncErr.message);
            }
          }

          notifyTableItemsAdded(activeTableOrder, items, { batchKey: clientKey });
          return ApiResponse.created(
            res,
            orderReceipt(activeTableOrder, { appended: true }),
            'Items added to your table order!'
          );
        }
      }

      const orderNumber = String(orderPayload.orderNumber || '').trim() || `ONL-${Date.now()}-${Math.floor(1000 + Math.random() * 9000)}`;
      const order = new Order({
        ...(receiptId ? { _id: receiptId } : {}),
        idempotencyKey: clientKey,
        businessId,
        orderNumber,
        orderType: isDineIn ? 'dineIn' : orderType,
        tableNumber: isDineIn ? (tableNumber || '') : '',
        tableCode: isDineIn ? (tableNumber || '') : '',
        status: 'pending',
        items,
        subtotal: orderPayload.subtotal || 0,
        discountAmount: orderPayload.discountAmount || 0,
        ...couponFields,
        taxAmount: orderPayload.taxAmount || 0,
        deliveryCharge: effectiveDeliveryCharge,
        codCharge: effectiveCodCharge,
        codPaymentMode: paymentCheck.codPaymentMode || '',
        codAdvanceAmount: paymentCheck.advanceOnlineAmount || 0,
        codBalanceDue: paymentCheck.remainingCodAmount || 0,
        paymentChannel: paymentCheck.channel,
        totalAmount: effectiveTotalAmount,
        paymentMethod: paymentCheck.normalizedMethod,
        paymentStatus: 'pending',
        isPaid: false,
        isDineIn: isDineIn,
        deliveryAddress: isDineIn ? '' : (orderPayload.deliveryAddress || ''),
        customerName: orderPayload.customerName || (isDineIn ? `Guest (Table ${tableNumber || 'Dine-In'})` : 'Online Guest'),
        customerPhone: orderPayload.customerPhone || '',
        ...(verifiedCustomer ? { customerId: verifiedCustomer._id } : {}),
        orderSource: (orderPayload.orderSource || '').toString().toLowerCase() === 'profile' ? 'profile' : 'storefront',
        notes: orderPayload.notes || '',
      });

      try {
        await order.save();
      } catch (error) {
        if (receiptId && error.code === 11000) {
          const existing = await Order.findOne({ _id: receiptId, businessId });
          if (existing) return ApiResponse.created(res, orderReceipt(existing), 'Order already received');
        }
        throw error;
      }

      notifyMerchant(order);
      return ApiResponse.created(res, orderReceipt(order), 'Online order placed successfully!');
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new StorefrontController();
