const mongoose = require('mongoose');
const tenantIsolationPlugin = require('../plugins/tenantIsolationPlugin');

const questionAnswerSchema = new mongoose.Schema(
  {
    questionId: { type: String, default: '' },
    questionText: { type: String, default: '' },
    score: { type: Number, min: 1, max: 5, default: 5 },
    answerText: { type: String, default: '' },
  },
  { _id: false }
);

const issuedRewardSchema = new mongoose.Schema(
  {
    issued: { type: Boolean, default: false },
    couponId: { type: String, default: '' },
    couponCode: { type: String, default: '' },
    rewardType: { type: String, default: '' },
    rewardValue: { type: Number, default: 0 },
    giftItemName: { type: String, default: '' },
    monetaryEstimate: { type: Number, default: 0 },
  },
  { _id: false }
);

const feedbackResponseSchema = new mongoose.Schema(
  {
    businessId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Business',
      required: true,
      index: true,
    },
    campaignId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'FeedbackCampaign',
      required: true,
      index: true,
    },
    dispatchId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'FeedbackDispatch',
      default: null,
    },
    orderId: { type: String, default: '', trim: true },
    orderNumber: { type: String, default: '', trim: true },
    customerId: { type: String, default: '', trim: true },
    customerName: { type: String, default: 'Valued Customer', trim: true },
    customerPhone: { type: String, default: '', trim: true },
    offerKey: { type: String, unique: true, sparse: true },
    rewardPending: { type: Boolean, default: false },
    reviewStyle: {
      type: String,
      enum: ['stars', 'emoji', 'rating_1_5', 'thumbs'],
      default: 'stars',
    },
    rawRatingValue: { type: Number, default: 5 },
    normalizedRating: { type: Number, min: 1, max: 5, default: 5 },
    questionResponses: { type: [questionAnswerSchema], default: [] },
    selectedCategories: { type: [String], default: [] },
    discoverySource: { type: String, default: '', trim: true },
    comment: { type: String, default: '', trim: true },
    sentiment: {
      type: String,
      enum: ['Positive', 'Neutral', 'Negative'],
      default: 'Positive',
      index: true,
    },
    sentimentScore: { type: Number, min: -1, max: 1, default: 0.8 },
    aiSummary: { type: String, default: '' },
    aiSuggestedReply: { type: String, default: '' },
    merchantReply: { type: String, default: '' },
    repliedAt: { type: Date, default: null },
    rewardIssued: { type: issuedRewardSchema, default: () => ({}) },
    googleReviewClaimed: { type: Boolean, default: false },
    googleBonusIssued: { type: issuedRewardSchema, default: () => ({}) },
  },
  { timestamps: true }
);

feedbackResponseSchema.index({ businessId: 1, createdAt: -1 });
feedbackResponseSchema.index({ businessId: 1, sentiment: 1, createdAt: -1 });
feedbackResponseSchema.index(
  { dispatchId: 1 },
  { unique: true, sparse: true }
);
feedbackResponseSchema.plugin(tenantIsolationPlugin);

module.exports = mongoose.model('FeedbackResponse', feedbackResponseSchema);
