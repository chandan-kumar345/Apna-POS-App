const mongoose = require('mongoose');
const tenantIsolationPlugin = require('../plugins/tenantIsolationPlugin');

const couponSchema = new mongoose.Schema(
  {
    businessId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Business',
      required: true,
      index: true,
    },
    campaignId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Campaign',
      default: null,
      index: true,
    },
    code: {
      type: String,
      required: [true, 'Coupon code is required'],
      trim: true,
      uppercase: true,
    },
    title: {
      type: String,
      default: '',
      trim: true,
    },
    description: {
      type: String,
      default: '',
      trim: true,
    },
    discountType: {
      type: String,
      enum: ['percentage', 'flat', 'cashback', 'free_gift', 'bogo', 'promotional', 'custom'],
      default: 'percentage',
      required: true,
    },
    rewardScope: {
      type: String,
      enum: ['whole_bill', 'chosen_products', 'chosen_categories'],
      default: 'whole_bill',
    },
    freeGiftProductId: {
      type: String,
      default: '',
    },
    freeGiftProductName: {
      type: String,
      default: '',
    },
    freeGiftProductPrice: {
      type: Number,
      default: 0,
    },
    // Present on item-specific mobile offers. Older gift coupons retain their original calculation.
    giftQuantity: { type: Number, min: 1, default: 1 },
    buyProductId: { type: String, default: '' },
    buyProductName: { type: String, default: '' },
    buyQuantity: { type: Number, min: 1, default: 1 },
    bogoDiscountPercent: { type: Number, min: 0, max: 100, default: 100 },
    promoMode: {
      type: String,
      enum: ['percentage', 'flat', 'announcement'],
      default: 'percentage',
    },
    customRuleMode: {
      type: String,
      enum: ['percentage', 'flat', 'tiered', 'bogo', 'free_gift'],
      default: 'percentage',
    },
    tieredRules: [
      {
        minSpend: { type: Number, min: 0, required: true },
        discountType: { type: String, enum: ['percentage', 'flat'], default: 'percentage' },
        discountValue: { type: Number, min: 0, required: true },
        maxDiscountAmount: { type: Number, default: null },
      },
    ],
    showInProfile: {
      type: Boolean,
      default: true,
    },
    feedbackOnly: {
      type: Boolean,
      default: false,
      index: true,
    },
    rewardSource: {
      type: String,
      enum: ['manual', 'campaign', 'feedback', 'google_review'],
      default: 'manual',
    },
    eligibleCustomerPhone: {
      type: String,
      default: '',
      trim: true,
    },
    displayPosition: {
      type: String,
      enum: ['top_banner', 'offers_section'],
      default: 'offers_section',
    },
    allowOnlineOrders: {
      type: Boolean,
      default: true,
    },
    allowTableQrOrders: {
      type: Boolean,
      default: true,
    },
    allowPosOrders: {
      type: Boolean,
      default: true,
    },
    priority: {
      type: Number,
      default: 0,
    },
    stackable: {
      type: Boolean,
      default: false,
    },
    discountValue: {
      type: Number,
      default: 0,
      min: [0, 'Discount value cannot be negative'],
    },
    maxDiscountAmount: {
      type: Number,
      default: null,
      min: 0,
    },
    minCartAmount: {
      type: Number,
      default: 0,
      min: 0,
    },
    startDate: {
      type: Date,
      default: Date.now,
    },
    endDate: {
      type: Date,
      default: null,
    },
    isActive: {
      type: Boolean,
      default: true,
      index: true,
    },
    orderTypes: {
      type: [String],
      enum: ['dineIn', 'takeaway', 'delivery'],
      default: ['dineIn', 'takeaway', 'delivery'],
    },
    applicableCategories: {
      type: [String],
      default: [],
    },
    applicableProducts: {
      type: [String], // Array of productId or product names
      default: [],
    },
    excludedProducts: {
      type: [String],
      default: [],
    },
    customerEligibility: {
      type: String,
      enum: ['all', 'new', 'repeat', 'min_orders'],
      default: 'all',
    },
    customerMinOrders: {
      type: Number,
      default: 0,
      min: 0,
    },
    usageLimitPerCustomer: {
      type: Number,
      default: 1, // Default 1 per customer or 0 for unlimited
      min: 0,
    },
    totalUsageLimit: {
      type: Number,
      default: 0, // 0 means unlimited
      min: 0,
    },
    totalTimesUsed: {
      type: Number,
      default: 0,
      min: 0,
    },
    validDays: {
      type: [Number], // 0: Sunday, 1: Monday, ..., 6: Saturday
      default: [0, 1, 2, 3, 4, 5, 6],
    },
    timeSlots: [
      {
        startTime: { type: String, trim: true }, // e.g., "11:00"
        endTime: { type: String, trim: true },   // e.g., "15:00"
      },
    ],
    termsAndConditions: {
      type: [String],
      default: [],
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

couponSchema.index({ businessId: 1, code: 1 }, { unique: true });
couponSchema.index({ businessId: 1, isActive: 1, startDate: 1, endDate: 1 });
couponSchema.plugin(tenantIsolationPlugin);

const Coupon = mongoose.model('Coupon', couponSchema);

module.exports = Coupon;
