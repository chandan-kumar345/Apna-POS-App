const mongoose = require('mongoose');

const schema = new mongoose.Schema({
  businessId: { type: mongoose.Schema.Types.ObjectId, required: true },
  customerId: { type: mongoose.Schema.Types.ObjectId, required: true },
  accountId: { type: mongoose.Schema.Types.ObjectId, required: false },
  gateway: { type: String, enum: ['paytm', 'razorpay'], default: 'paytm' },
  channel: { type: String, enum: ['profile', 'table_qr'], default: 'profile' },
  vendorUpiId: { type: String, default: '' },
  customerPhone: { type: String, default: '' },
  requestHash: { type: String, required: true },
  amountPaise: { type: Number, required: true },
  // The validated snapshot is immutable for the lifetime of the payment.
  draft: { type: mongoose.Schema.Types.Mixed, required: true },
  paymentUri: String,
  gatewayQrId: { type: String, default: '' },
  qrImageUrl: { type: String, default: '' },
  expiresAt: { type: Date, required: true },
}, { timestamps: true });
schema.index({ gatewayQrId: 1 }, { sparse: true });
module.exports = mongoose.model('StorefrontUpiCheckout', schema);
