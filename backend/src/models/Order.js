const mongoose = require('mongoose');

const orderItemSchema = new mongoose.Schema(
  {
    productId: {
      type: mongoose.Schema.Types.Mixed,
    },
    name: {
      type: String,
      required: true,
      trim: true,
    },
    price: {
      type: Number,
      required: true,
      min: 0,
    },
    quantity: {
      type: Number,
      required: true,
      min: 1,
    },
    kotQuantity: {
      type: Number,
      default: 0,
      min: 0,
    },
    foodType: {
      type: String,
      enum: ['veg', 'non_veg', 'egg', 'beverage'],
      default: 'veg',
    },
    note: {
      type: String,
      default: '',
    },
  },
  { _id: true }
);

const orderSchema = new mongoose.Schema(
  {
    businessId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Business',
      required: true,
      index: true,
    },
    orderNumber: {
      type: String,
      required: true,
      index: true,
    },
    orderType: {
      type: String,
      enum: ['dineIn', 'takeaway', 'delivery'],
      default: 'dineIn',
      index: true,
    },
    tableNumber: {
      type: String,
      default: '',
      index: true,
    },
    deliveryAddress: {
      type: String,
      default: '',
      trim: true,
    },
    customerId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Customer',
      index: true,
    },
    customerName: {
      type: String,
      default: '',
      trim: true,
    },
    customerPhone: {
      type: String,
      default: '',
      trim: true,
    },
    status: {
      type: String,
      enum: ['pending', 'preparing', 'ready', 'completed', 'cancelled'],
      default: 'pending',
      index: true,
    },
    items: [orderItemSchema],
    subtotal: {
      type: Number,
      required: true,
      min: 0,
    },
    discountAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    cgst: {
      type: Number,
      default: 0,
      min: 0,
    },
    sgst: {
      type: Number,
      default: 0,
      min: 0,
    },
    igst: {
      type: Number,
      default: 0,
      min: 0,
    },
    taxAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    tipAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    roundOff: {
      type: Number,
      default: 0,
    },
    redeemedFeedbackCoupon: { type: mongoose.Schema.Types.ObjectId, unique: true, sparse: true },
    couponCode: {
      type: String,
      default: '',
      uppercase: true,
      trim: true,
      index: true,
    },
    couponDiscount: {
      type: Number,
      default: 0,
    },
    loyaltyDiscountAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    loyaltyPointsRedeemed: {
      type: Number,
      default: 0,
      min: 0,
    },
    loyaltyStageId: {
      type: String,
      default: '',
      trim: true,
    },
    loyaltyRedeemed: {
      type: Boolean,
      default: false,
    },
    codCharge: {
      type: Number,
      default: 0,
      min: 0,
    },
    codPaymentMode: {
      type: String,
      enum: ['full', 'partial', ''],
      default: '',
    },
    codAdvanceAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    codBalanceDue: {
      type: Number,
      default: 0,
      min: 0,
    },
    paymentChannel: {
      type: String,
      enum: ['profile', 'table_qr', 'pos', ''],
      default: '',
    },
    totalAmount: {
      type: Number,
      required: true,
      min: 0,
    },
    paymentMethod: {
      type: String,
      default: 'unpaid',
      index: true,
    },
    paymentStatus: {
      type: String,
      enum: ['pending', 'paid', 'refunded'],
      default: 'pending',
      index: true,
    },
    storefrontPaymentId: { type: String, immutable: true },
    kotStatus: {
      type: String,
      enum: ['not_sent', 'sent', 'printed'],
      default: 'not_sent',
    },
    kotNumber: {
      type: Number,
      default: 0,
    },
    notes: {
      type: String,
      default: '',
    },
    cancellationReason: {
      type: String,
      default: '',
    },
    cancelledAt: {
      type: Date,
    },
    completedAt: {
      type: Date,
    },
    idempotencyKey: {
      type: String,
      default: '',
      trim: true,
      index: true,
      sparse: true,
    },
    appliedIdempotencyKeys: {
      type: [String],
      default: [],
    },
    cartId: {
      type: String,
      default: '',
      trim: true,
    },
    venderUserId: {
      type: String,
      default: '',
      trim: true,
    },
    venderCardId: {
      type: String,
      default: '',
      trim: true,
    },
    createdByUserId: {
      type: String,
      default: '',
      trim: true,
    },
    createdByCardId: {
      type: String,
      default: '',
      trim: true,
    },
    isKOT: {
      type: Boolean,
      default: false,
    },
    paymentDetails: [
      {
        paymentType: { type: String, default: 'CASH' },
        paymentName: { type: String, default: 'CASH' },
        amount: { type: Number, default: 0 },
        paymentMethod: { type: String, default: 'CASH' },
        ncReason: { type: String, default: '' },
      },
    ],
    ncReason: {
      type: String,
      default: '',
    },
    paymentMode: {
      type: String,
      default: 'CASH',
    },
    orderDevice: {
      type: String,
      default: 'web',
    },
    isPaid: {
      type: Boolean,
      default: false,
    },
    isDineIn: {
      type: Boolean,
      default: false,
    },
    tableCode: {
      type: String,
      default: '',
    },
    restaurantCode: {
      type: String,
      default: '',
    },
    reason: {
      type: String,
      default: '',
    },
    remarks: {
      type: String,
      default: '',
    },
    clientSyncId: {
      type: String,
      default: '',
      trim: true,
      index: true,
      sparse: true,
    },
    syncId: {
      type: String,
      default: '',
      trim: true,
    },
    localOrderId: {
      type: String,
      default: '',
      trim: true,
    },
    tokenNo: {
      type: String,
      default: '',
      trim: true,
    },
    invoiceNumber: {
      type: String,
      default: '',
      trim: true,
    },
    invoiceGenerated: {
      type: Boolean,
      default: false,
    },
    printCount: {
      type: Number,
      default: 0,
    },
    razorpayQrId: {
      type: String,
      default: '',
      trim: true,
      index: true,
    },
    razorpayPaymentId: {
      type: String,
      default: '',
      trim: true,
      index: true,
    },
    razorpayOrderId: {
      type: String,
      default: '',
      trim: true,
    },
    upiUtr: {
      type: String,
      default: '',
      trim: true,
    },
    upiVpa: {
      type: String,
      default: '',
      trim: true,
    },
    qrImageUrl: {
      type: String,
      default: '',
      trim: true,
    },
    qrIntentUrl: {
      type: String,
      default: '',
      trim: true,
    },
    qrExpiresAt: {
      type: Date,
    },
    staffId: {
      type: String,
      default: '',
      trim: true,
      index: true,
    },
    staffName: {
      type: String,
      default: '',
      trim: true,
    },
    staffRole: {
      type: String,
      default: '',
      trim: true,
    },
    servedBy: {
      type: String,
      default: '',
      trim: true,
    },
    waiterId: {
      type: String,
      default: '',
      trim: true,
    },
    waiterName: {
      type: String,
      default: '',
      trim: true,
    },
    cashierId: {
      type: String,
      default: '',
      trim: true,
    },
    cashierName: {
      type: String,
      default: '',
      trim: true,
    },
    ebill: {
      enabled: { type: Boolean, default: false },
      latestEbillId: { type: mongoose.Schema.Types.ObjectId, ref: 'EBill', default: null },
      lastSentAt: { type: Date, default: null },
    },
    orderSource: {
      type: String,
      enum: ['pos', 'whatsapp', 'online', 'qr', 'storefront', 'profile'],
      default: 'pos',
      index: true,
    },
    whatsappDetails: {
      chatId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'WhatsAppChat',
      },
      customerPhone: {
        type: String,
        default: '',
        trim: true,
      },
      customerName: {
        type: String,
        default: '',
        trim: true,
      },
      acceptanceStatus: {
        type: String,
        enum: ['pending_review', 'accepted', 'rejected'],
        default: 'pending_review',
        index: true,
      },
      estimatedPrepTimeMinutes: {
        type: Number,
        default: 20,
      },
      rejectionReason: {
        type: String,
        default: '',
        trim: true,
      },
      respondedAt: {
        type: Date,
      },
    },
  },

  {
    timestamps: true,
    toJSON: {
      transform(doc, ret) {
        ret.id = ret._id;
        delete ret._id;
        delete ret.__v;
        return ret;
      },
    },
  }
);

orderSchema.index({ storefrontPaymentId: 1 }, { unique: true, partialFilterExpression: { storefrontPaymentId: { $type: 'string' } } });
orderSchema.index({ businessId: 1, createdAt: -1 });
orderSchema.index({ businessId: 1, orderNumber: 1 });
orderSchema.index({ businessId: 1, status: 1, createdAt: -1 });
orderSchema.index({ businessId: 1, orderType: 1, createdAt: -1 });
orderSchema.index({ businessId: 1, paymentMethod: 1, createdAt: -1 });
orderSchema.index({ businessId: 1, customerId: 1 });
orderSchema.index({ businessId: 1, tableNumber: 1 });
orderSchema.index({ businessId: 1, idempotencyKey: 1 });
orderSchema.index({ businessId: 1, clientSyncId: 1 });
orderSchema.index({ businessId: 1, orderSource: 1, createdAt: -1 });
orderSchema.index({ businessId: 1, 'whatsappDetails.acceptanceStatus': 1, createdAt: -1 });

const tenantIsolationPlugin = require('../plugins/tenantIsolationPlugin');
orderSchema.plugin(tenantIsolationPlugin);

// POS sync can save an order without going through the coupon quote endpoint.
orderSchema.pre('validate', async function () {
  if (!this.couponCode || !this.businessId ||
      !['couponCode', 'customerPhone', 'status', 'isPaid', 'paymentStatus'].some(k => this.isModified(k))) return;
  if (['cancelled', 'void'].includes(this.status)) return;
  const coupon = await require('./Coupon').findOne({
    businessId: this.businessId, code: this.couponCode,
    $or: [{ feedbackOnly: true }, { rewardSource: { $in: ['feedback', 'google_review'] } }],
  }).lean();
  if (!coupon) return;
  const eligibility = require('../services/feedbackEligibility');
  if (!await eligibility.canUse(this.businessId, coupon, this.customerPhone)) {
    throw require('../utils/ApiError').badRequest('The customer has not earned this feedback coupon.');
  }
  if (this.isPaid || this.paymentStatus === 'paid' || this.status === 'completed') {
    this.redeemedFeedbackCoupon = coupon._id;
  }
});

// Strict Immutability Protection: Completed or paid orders can NEVER be deleted
// unless explicitly authorized by a Superadmin ({ allowCompletedDelete: true }).
orderSchema.pre('deleteOne', { document: true, query: false }, async function (next) {
  if (this.status === 'completed' || this.isPaid || this.paymentStatus === 'paid') {
    return next(new Error('PROTECTED_COMPLETED_ORDER: Completed orders cannot be deleted. Only Superadmin or direct database administrators can delete completed orders.'));
  }
  next();
});

orderSchema.pre('deleteOne', { document: false, query: true }, async function (next) {
  const options = this.getOptions();
  if (options && options.allowCompletedDelete) return next();
  const filter = this.getFilter();
  const doc = await this.model.findOne(filter);
  if (doc && (doc.status === 'completed' || doc.isPaid || doc.paymentStatus === 'paid')) {
    return next(new Error('PROTECTED_COMPLETED_ORDER: Completed orders cannot be deleted. Only Superadmin or direct database administrators can delete completed orders.'));
  }
  next();
});

orderSchema.pre('findOneAndDelete', async function (next) {
  const options = this.getOptions();
  if (options && options.allowCompletedDelete) return next();
  const filter = this.getFilter();
  const doc = await this.model.findOne(filter);
  if (doc && (doc.status === 'completed' || doc.isPaid || doc.paymentStatus === 'paid')) {
    return next(new Error('PROTECTED_COMPLETED_ORDER: Completed orders cannot be deleted. Only Superadmin or direct database administrators can delete completed orders.'));
  }
  next();
});

orderSchema.pre('deleteMany', async function (next) {
  const options = this.getOptions();
  if (options && options.allowCompletedDelete) return next();
  const filter = this.getFilter();
  const count = await this.model.countDocuments({
    ...filter,
    $or: [{ status: 'completed' }, { isPaid: true }, { paymentStatus: 'paid' }],
  });
  if (count > 0) {
    return next(new Error(`PROTECTED_COMPLETED_ORDER: Cannot delete ${count} completed order(s). Completed orders are permanently protected.`));
  }
  next();
});

const Order = mongoose.model('Order', orderSchema);

module.exports = Order;
