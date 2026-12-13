const mongoose = require('mongoose');
const tenantIsolationPlugin = require('../plugins/tenantIsolationPlugin');

const feedbackQuestionSchema = new mongoose.Schema(
  {
    id: { type: String, required: true, trim: true },
    text: { type: String, required: true, trim: true },
    enabled: { type: Boolean, default: true },
    required: { type: Boolean, default: false },
    sortOrder: { type: Number, default: 0 },
  },
  { _id: false }
);

const rewardRuleSubSchema = new mongoose.Schema(
  {
    enabled: { type: Boolean, default: true },
    rewardType: {
      type: String,
      enum: ['percentage', 'flat_discount', 'free_gift', 'bogo'],
      default: 'percentage',
    },
    discountValue: { type: Number, default: 10, min: 0 },
    maxDiscountCap: { type: Number, default: null, min: 0 },
    giftItemName: { type: String, default: '', trim: true },
    applyOn: {
      type: String,
      enum: ['whole_bill', 'chosen_categories', 'chosen_products'],
      default: 'whole_bill',
    },
    applyTargetNames: [{ type: String, trim: true }],
    minSpendEnabled: { type: Boolean, default: false },
    minSpendAmount: { type: Number, default: 0, min: 0 },
    validityDays: { type: Number, default: 30, min: 1 },
    termsAndConditions: {
      type: [String],
      default: [
        'Valid only on your next visit.',
        'Discount is non-transferable.',
      ],
    },
  },
  { _id: false }
);

const feedbackCampaignSchema = new mongoose.Schema(
  {
    businessId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Business',
      required: true,
      index: true,
    },
    campaignName: {
      type: String,
      required: [true, 'Campaign name is required'],
      trim: true,
      default: 'Dine-in Feedback',
    },
    status: {
      type: String,
      enum: ['draft', 'active', 'paused'],
      default: 'active',
      index: true,
    },
    isActive: {
      type: Boolean,
      default: true,
      index: true,
    },
    branding: {
      logoUrl: { type: String, default: '', trim: true },
      bannerUrl: { type: String, default: '', trim: true },
      bannerHeadline: { type: String, default: 'Share Your Experience', trim: true },
      themeColorHex: { type: String, default: '#0A66FF', trim: true },
      textColorHex: { type: String, default: '#0D172A', trim: true },
      reviewStyle: {
        type: String,
        enum: ['stars', 'emoji', 'rating_1_5', 'thumbs'],
        default: 'stars',
      },
    },
    questions: {
      type: [feedbackQuestionSchema],
      default: () => [
        { id: 'q_staff', text: 'Staff Assistance', enabled: true, sortOrder: 0 },
        { id: 'q_quality', text: 'Overall Quality', enabled: true, sortOrder: 1 },
        { id: 'q_hygiene', text: 'Hygiene Standards', enabled: true, sortOrder: 2 },
        { id: 'q_venue', text: 'Venue Location', enabled: false, sortOrder: 3 },
        { id: 'q_value', text: 'Worth the Price', enabled: true, sortOrder: 4 },
      ],
    },
    categories: {
      type: [String],
      default: () => ['Service', 'Food'],
    },
    discoveryOptions: {
      type: [String],
      default: () => ['Social Platform', 'Internet Search'],
    },
    reward: {
      type: rewardRuleSubSchema,
      default: () => ({}),
    },
    schedule: {
      audience: { type: String, enum: ['new', 'returning', 'recurring'], default: 'recurring' },
      mode: {
        type: String,
        enum: ['instant', 'scheduled'],
        default: 'instant',
      },
      delayValue: { type: Number, default: 1, min: 1, max: 720 },
      delayUnit: {
        type: String,
        enum: ['minutes', 'hours', 'days'],
        default: 'hours',
      },
    },
    whatsappChannel: {
      channelType: {
        type: String,
        enum: ['softcode_shared', 'business_whatsapp'],
        default: 'softcode_shared',
      },
      headerName: { type: String, default: 'Apna POSS', trim: true },
      phoneNumberId: { type: String, default: '', trim: true },
      wabaId: { type: String, default: '2525727467906581', trim: true },
      templateName: {
        type: String,
        default: 'apna_pos_order_feedback_utility',
        trim: true,
      },
      templateStatus: { type: String, default: 'PENDING', trim: true },
      metaTemplateId: { type: String, default: '', trim: true },
      lastSyncedAt: { type: Date, default: null },
    },
    googleReview: {
      enabled: { type: Boolean, default: true },
      businessSearchQuery: { type: String, default: '', trim: true },
      reviewUrl: { type: String, default: '', trim: true },
      verified: { type: Boolean, default: false },
    },
    aiSettings: {
      enableAiSentiment: { type: Boolean, default: true },
      enableSmartReplies: { type: Boolean, default: true },
    },
    googleReviewBonus: {
      enabled: { type: Boolean, default: false },
      rewardType: {
        type: String,
        enum: ['percentage', 'flat_discount', 'free_gift', 'bogo'],
        default: 'percentage',
      },
      discountValue: { type: Number, default: 10, min: 0 },
      giftItemName: { type: String, default: '', trim: true },
      minSpendAmount: { type: Number, default: 0, min: 0 },
    },
    stats: {
      sentCount: { type: Number, default: 0 },
      deliveredCount: { type: Number, default: 0 },
      readCount: { type: Number, default: 0 },
      responseCount: { type: Number, default: 0 },
      totalRewardValueGiven: { type: Number, default: 0 },
    },
  },
  { timestamps: true }
);

feedbackCampaignSchema.index({ businessId: 1, isActive: 1, updatedAt: -1 });
feedbackCampaignSchema.plugin(tenantIsolationPlugin);

module.exports = mongoose.model('FeedbackCampaign', feedbackCampaignSchema);
