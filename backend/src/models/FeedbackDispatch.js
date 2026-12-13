const mongoose = require('mongoose');
const tenantIsolationPlugin = require('../plugins/tenantIsolationPlugin');

const feedbackDispatchSchema = new mongoose.Schema(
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
    orderId: {
      type: String,
      required: true,
      trim: true,
    },
    orderNumber: { type: String, default: '', trim: true },
    customerId: { type: String, default: '', trim: true },
    customerName: { type: String, default: 'Valued Customer', trim: true },
    customerPhone: { type: String, required: true, trim: true },
    invitationKey: { type: String, unique: true, sparse: true },
    billAmount: { type: Number, default: 0 },
    currencySymbol: { type: String, default: '₹', trim: true },
    rewardSummaryText: { type: String, required: true, trim: true },
    feedbackUrl: { type: String, required: true, trim: true },
    token: {
      type: String,
      required: true,
      unique: true,
      index: true,
      trim: true,
    },
    channelType: {
      type: String,
      enum: ['softcode_shared', 'business_whatsapp'],
      default: 'softcode_shared',
    },
    headerName: { type: String, default: 'Apna POSS', trim: true },
    wabaId: { type: String, default: '', trim: true },
    phoneNumberId: { type: String, default: '', trim: true },
    templateName: {
      type: String,
      default: 'apna_pos_order_feedback_utility',
      trim: true,
    },
    whatsappMessageId: { type: String, default: '', trim: true, index: true },
    status: {
      type: String,
      enum: [
        'queued',
        'processing',
        'sent',
        'delivered',
        'read',
        'submitted',
        'failed',
        'skipped',
      ],
      default: 'queued',
      index: true,
    },
    scheduledFor: {
      type: Date,
      required: true,
      index: true,
    },
    lockedAt: { type: Date, default: null },
    sentAt: { type: Date, default: null },
    deliveredAt: { type: Date, default: null },
    readAt: { type: Date, default: null },
    submittedAt: { type: Date, default: null },
    attempts: { type: Number, default: 0 },
    lastError: { type: String, default: '' },
  },
  { timestamps: true }
);

feedbackDispatchSchema.index({ businessId: 1, orderId: 1 }, { unique: true });
feedbackDispatchSchema.index({ status: 1, scheduledFor: 1 });
feedbackDispatchSchema.index({ businessId: 1, createdAt: -1 });
feedbackDispatchSchema.plugin(tenantIsolationPlugin);

module.exports = mongoose.model('FeedbackDispatch', feedbackDispatchSchema);
