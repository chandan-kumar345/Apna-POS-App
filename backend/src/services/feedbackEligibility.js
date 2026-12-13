const FeedbackResponse = require('../models/FeedbackResponse');
const whatsapp = require('./whatsappService');

function phoneKey(value) {
  return whatsapp.isValidPhoneNumber(value) ? whatsapp.normalizePhoneNumber(value) : '';
}

function phoneVariants(phone) {
  return /^91\d{10}$/.test(phone)
    ? [phone, '+' + phone, phone.slice(2), '0' + phone.slice(2)]
    : [phone, '+' + phone];
}

async function hasOffer(businessId, campaignId, phone) {
  return FeedbackResponse.exists({
    businessId, campaignId, customerPhone: { $in: phoneVariants(phone) },
    $or: [{ offerKey: { $exists: true } }, { 'rewardIssued.issued': true },
      { 'googleBonusIssued.issued': true }],
  });
}

async function earnedIds(businessId, phone) {
  if (!phone) return [];
  const responses = await FeedbackResponse.find({
    businessId, customerPhone: { $in: phoneVariants(phone) },
  }).select('campaignId rewardIssued googleBonusIssued googleReviewClaimed').lean();
  if (!responses.length) return [];
  const gated = await require('../models/FeedbackCampaign').distinct('_id', {
    businessId, _id: { $in: responses.map(r => r.campaignId) }, 'googleReview.enabled': true,
  });
  const locked = new Set(gated.map(String));
  return responses.filter(r => r.googleReviewClaimed || !locked.has(String(r.campaignId)))
    .flatMap(r => [r.rewardIssued, r.googleBonusIssued])
    .filter(r => r?.issued && /^[a-f\d]{24}$/i.test(r.couponId))
    .map(r => r.couponId);
}

function isPrivate(coupon) {
  return coupon.feedbackOnly || ['feedback', 'google_review'].includes(coupon.rewardSource);
}

async function canUse(businessId, coupon, number) {
  if (!isPrivate(coupon)) return true;
  const phone = phoneKey(number);
  return !!phone && phone === phoneKey(coupon.eligibleCustomerPhone) &&
    (await earnedIds(businessId, phone)).includes(String(coupon._id));
}

module.exports = { phoneKey, phoneVariants, hasOffer, earnedIds, isPrivate, canUse };
