const mongoose = require('mongoose');

// Kept separate from Business, which is serialized by profile/settings APIs.
const schema = new mongoose.Schema({
  businessId: { type: mongoose.Schema.Types.ObjectId, required: true },
  provider: { type: String, enum: ['paytm', 'razorpay'], default: 'paytm' },
  environment: { type: String, enum: ['staging', 'production'], required: true },
  mid: { type: String, required: true },
  upiId: { type: String, required: true },
  gatewayVpa: { type: String, default: '' },
  isActive: { type: Boolean, default: true },
  encryptedKey: { type: String, required: true, select: false },
}, { timestamps: true });
schema.index({ businessId: 1, environment: 1, upiId: 1, mid: 1 }, { unique: true });
module.exports = mongoose.model('StorefrontUpiAccount', schema);
