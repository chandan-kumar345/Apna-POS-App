const crypto = require('crypto');
const mongoose = require('mongoose');
const FeedbackCampaign = require('../models/FeedbackCampaign');
const FeedbackDispatch = require('../models/FeedbackDispatch');
const FeedbackResponse = require('../models/FeedbackResponse');
const Business = require('../models/Business');
const Customer = require('../models/Customer');
const Coupon = require('../models/Coupon');
const Order = require('../models/Order');
const eligibility = require('./feedbackEligibility');
const whatsappService = require('./whatsappService');
const campaignService = require('./campaignService');
const env = require('../config/env');
const ApiError = require('../utils/ApiError');

const DEFAULT_QUESTIONS = [
  { id: 'q_staff', text: 'Staff Assistance', enabled: true, sortOrder: 0 },
  { id: 'q_quality', text: 'Overall Quality', enabled: true, sortOrder: 1 },
  { id: 'q_hygiene', text: 'Hygiene Standards', enabled: true, sortOrder: 2 },
  { id: 'q_venue', text: 'Venue Location', enabled: false, sortOrder: 3 },
  { id: 'q_value', text: 'Worth the Price', enabled: true, sortOrder: 4 },
];

const DEFAULT_CATEGORIES = ['Service', 'Food'];
const ALL_CATEGORIES = ['Service', 'Food', 'Ambience', 'Cleanliness', 'Value', 'Other'];
const ALL_DISCOVERY_OPTIONS = [
  'Social Platform',
  'Internet Search',
  'News Publication',
  'Walking By',
];

const POSITIVE_WORDS = [
  'great', 'good', 'love', 'loved', 'amazing', 'awesome', 'fast', 'quick',
  'delicious', 'fresh', 'clean', 'friendly', 'polite', 'best', 'tasty',
  'hygienic', 'excellent', 'fantastic', 'nice', 'happy', 'super', 'wow',
];

const NEGATIVE_WORDS = [
  'bad', 'slow', 'late', 'cold', 'rude', 'dirty', 'stale', 'worst',
  'terrible', 'average', 'wait', 'waiting', 'long', 'expensive', 'overpriced',
  'salty', 'burnt', 'undercooked', 'poor', 'disappointed', 'unclean',
];

class FeedbackService {
  _toObjectId(id) {
    return mongoose.Types.ObjectId.isValid(id)
      ? new mongoose.Types.ObjectId(id)
      : id;
  }

  _formatNumber(num) {
    const val = Number(num) || 0;
    return Number.isInteger(val)
      ? String(val)
      : val.toFixed(2).replace(/\.?0+$/, '');
  }

  _formatSingleRewardText(reward, currencySymbol = '₹') {
    if (!reward || reward.enabled === false) return '';
    const type = String(reward.rewardType || 'percentage').toLowerCase();
    const val = Number(reward.discountValue) || 0;
    const giftName = String(reward.giftItemName || '').trim();

    if (type === 'flat_discount' && val > 0) {
      return `${currencySymbol}${this._formatNumber(val)} off`;
    }
    if (type === 'percentage' && val > 0) {
      return `${this._formatNumber(val)}% off`;
    }
    if (type === 'free_gift') {
      return giftName ? `Free ${giftName}` : 'a Free Gift';
    }
    if (type === 'bogo') {
      return 'Buy 1 Get 1 Free';
    }
    return '';
  }

  /**
   * Builds the exact {{3}} parameter injected into the Meta UTILITY template,
   * explicitly mentioning both feedback reward amount and Google Review bonus amount when active.
   */
  buildRewardBenefitSummary(campaign, currencySymbol = '₹') {
    const primary = this._formatSingleRewardText(campaign?.reward, currencySymbol);
    const hasGoogleBonus =
      Boolean(campaign?.googleReview?.enabled) &&
      Boolean(campaign?.googleReviewBonus?.enabled);
    const googleBonus = hasGoogleBonus
      ? this._formatSingleRewardText(
          { ...campaign.googleReviewBonus, enabled: true },
          currencySymbol
        )
      : '';

    if (primary && googleBonus) {
      return `${primary} + ${googleBonus} Google Review Bonus`;
    }
    if (primary) return primary;
    if (googleBonus) return `${googleBonus} Google Review Bonus`;
    return 'exclusive customer rewards';
  }

  buildPublicFeedbackUrl(token) {
    const base = String(
      process.env.FEEDBACK_PUBLIC_BASE_URL ||
        process.env.STOREFRONT_BASE_URL ||
        'https://apnaposs.vercel.app'
    )
      .trim()
      .replace(/\/+$/, '');
    return `${base}/feedback/${token}`;
  }

  computeScheduledFor(schedule = {}, baseDate = new Date()) {
    const mode = String(schedule?.mode || 'instant').toLowerCase();
    if (mode !== 'scheduled') return new Date(baseDate.getTime());

    const rawDelay = Math.max(1, Math.min(720, Number(schedule?.delayValue) || 1));
    const unit = String(schedule?.delayUnit || 'hours').toLowerCase();
    let unitMs = 60 * 60 * 1000;
    if (unit === 'minutes') unitMs = 60 * 1000;
    else if (unit === 'days') unitMs = 24 * 60 * 60 * 1000;

    return new Date(baseDate.getTime() + rawDelay * unitMs);
  }

  normalizeRatingScore(reviewStyle = 'stars', rawRating = 5, questionScores = []) {
    const style = String(reviewStyle || 'stars').toLowerCase();
    const numeric = Number(rawRating);
    let mainScore = 5.0;

    if (style === 'thumbs') {
      mainScore = numeric >= 3 || rawRating === true || rawRating === 'up' ? 5.0 : 1.0;
    } else if (Number.isFinite(numeric)) {
      mainScore = Math.max(1.0, Math.min(5.0, numeric));
    }

    const validQ = (Array.isArray(questionScores) ? questionScores : [])
      .map((q) => Number(q?.score))
      .filter((s) => Number.isFinite(s) && s >= 1 && s <= 5);

    if (validQ.length > 0) {
      const qAvg = validQ.reduce((a, b) => a + b, 0) / validQ.length;
      return Number((0.6 * mainScore + 0.4 * qAvg).toFixed(1));
    }
    return Number(mainScore.toFixed(1));
  }

  analyzeSentimentDeterministic({ normalizedRating, comment = '', selectedCategories = [] }) {
    const ratingBase = (normalizedRating - 3.0) / 2.0; // -1.0 .. 1.0
    const tokens = String(comment || '')
      .toLowerCase()
      .replace(/[^a-z0-9\s]/g, ' ')
      .split(/\s+/)
      .filter(Boolean);

    let posHits = 0;
    let negHits = 0;
    for (const word of tokens) {
      if (POSITIVE_WORDS.includes(word)) posHits += 1;
      if (NEGATIVE_WORDS.includes(word)) negHits += 1;
    }

    const textShift = tokens.length > 0
      ? Math.max(-0.35, Math.min(0.35, (posHits * 0.18 - negHits * 0.22)))
      : 0;

    const score = Number(
      Math.max(-1.0, Math.min(1.0, 0.78 * ratingBase + textShift)).toFixed(2)
    );

    let sentiment = 'Neutral';
    if (score >= 0.25 && normalizedRating >= 3.5) {
      sentiment = 'Positive';
    } else if (score <= -0.15 || normalizedRating <= 2.3) {
      sentiment = 'Negative';
    }

    const catText = selectedCategories.length > 0
      ? ` Areas highlighted: ${selectedCategories.join(', ')}.`
      : '';
    const aiSummary =
      sentiment === 'Positive'
        ? `Guest rated ${normalizedRating}/5 (${sentiment}).${catText}`
        : sentiment === 'Negative'
          ? `Guest expressed concern (${normalizedRating}/5, Needs Attention).${catText}`
          : `Guest shared mixed/neutral feedback (${normalizedRating}/5).${catText}`;

    return { sentiment, sentimentScore: score, aiSummary };
  }

  buildSuggestedReplyDeterministic({
    customerName = 'Guest',
    restaurantName = 'our restaurant',
    sentiment = 'Positive',
    comment = '',
    couponCode = '',
  }) {
    const first = String(customerName || 'there').trim().split(/\s+/)[0] || 'there';
    const rewardNote = couponCode
      ? ` Use code ${couponCode} for a special reward on your next visit!`
      : '';

    if (sentiment === 'Positive') {
      return `Hi ${first}, thank you so much for your wonderful feedback for ${restaurantName}! We're thrilled you enjoyed your experience.${rewardNote}`;
    }
    if (sentiment === 'Negative') {
      const hasWait = /wait|slow|late/i.test(comment);
      const issue = hasWait
        ? 'the wait time'
        : 'the experience';
      return `Hi ${first}, we sincerely apologize that ${issue} at ${restaurantName} did not meet expectations. Your feedback helps our team improve immediately.${rewardNote}`;
    }
    return `Hi ${first}, thank you for sharing your honest feedback with ${restaurantName}! We're always working to make every visit even better.${rewardNote}`;
  }

  async _tryGeminiSentimentAndReply({
    restaurantName,
    customerName,
    normalizedRating,
    comment,
    selectedCategories,
    couponCode,
  }) {
    const apiKey = (env.GEMINI_API_KEY || process.env.GEMINI_API_KEY || '').trim();
    if (!apiKey || process.env.NODE_ENV === 'test') return null;

    try {
      const { GoogleGenAI } = require('@google/genai');
      const aiClient = new GoogleGenAI({ apiKey });
      const prompt = `Analyze this restaurant customer feedback and return strict JSON with keys: sentiment ("Positive"|"Neutral"|"Negative"), sentimentScore (-1 to 1), aiSummary (max 140 chars), suggestedReply (warm, polite 1-2 sentence reply addressing customer "${customerName}" from "${restaurantName}"${couponCode ? `, optionally mention coupon ${couponCode}` : ''}).
Rating: ${normalizedRating}/5
Categories: ${(selectedCategories || []).join(', ') || 'General'}
Comment: "${String(comment || '').slice(0, 600)}"`;

      const response = await Promise.race([
        aiClient.models.generateContent({
          model: 'gemini-2.5-flash',
          contents: prompt,
          config: { responseMimeType: 'application/json' },
        }),
        new Promise((_, reject) =>
          setTimeout(() => reject(new Error('Gemini feedback timeout')), 4500)
        ),
      ]);

      const raw = response?.text || '';
      const parsed = JSON.parse(raw);
      if (['Positive', 'Neutral', 'Negative'].includes(parsed?.sentiment)) {
        return {
          sentiment: parsed.sentiment,
          sentimentScore: Number(parsed.sentimentScore) || 0,
          aiSummary: String(parsed.aiSummary || '').slice(0, 200),
          suggestedReply: String(parsed.suggestedReply || '').slice(0, 500),
        };
      }
    } catch (_) {
      // Fallback cleanly to deterministic analysis
    }
    return null;
  }

  async resolveWhatsAppChannelContext(businessId, preferredChannelType = '') {
    const bId = this._toObjectId(businessId);
    const biz = await Business.findById(bId)
      .select('name profile.companyName whatsappSettings metaPartnerSettings')
      .lean();
    const bizName =
      biz?.profile?.companyName?.trim() ||
      biz?.name?.trim() ||
      'Apna POS';
    const channels = await campaignService.getChannels(bId, biz).catch(() => []);
    const wantsCompany =
      !preferredChannelType ||
      preferredChannelType === 'softcode_shared' ||
      /apna\s*poss/i.test(String(preferredChannelType));

    const ownChannel = channels.find((c) => c.id === 'business_whatsapp');
    if (!wantsCompany && ownChannel && ownChannel.isConnected) {
      const wa = biz?.whatsappSettings || {};
      return {
        channelType: 'business_whatsapp',
        headerName: biz?.metaPartnerSettings?.verifiedName?.trim() || bizName,
        wabaId: ownChannel.wabaId || '',
        phoneNumberId: wa.phoneNumberId || ownChannel.phoneNumberId || '',
        accessToken: wa.accessToken || whatsappService.accessToken,
        appSecret: wa.appSecret || whatsappService.appSecret,
        isCompanyHeader: false,
        channels,
        businessName: bizName,
      };
    }

    return {
      channelType: 'softcode_shared',
      headerName: 'Apna POSS',
      wabaId: whatsappService.getPlatformWabaId(),
      phoneNumberId: whatsappService.phoneNumberId,
      accessToken: whatsappService.accessToken,
      appSecret: whatsappService.appSecret,
      isCompanyHeader: true,
      channels,
      businessName: bizName,
    };
  }

  async getTemplateStatus(businessId, channelType = 'softcode_shared') {
    const ctx = await this.resolveWhatsAppChannelContext(businessId, channelType);
    return whatsappService.getFeedbackUtilityTemplateStatus({
      wabaId: ctx.wabaId,
      accessToken: ctx.accessToken,
      appSecret: ctx.appSecret,
    });
  }

  async submitFeedbackUtilityTemplate(businessId, channelType = 'softcode_shared') {
    const ctx = await this.resolveWhatsAppChannelContext(businessId, channelType);
    const metaResult = await whatsappService.ensureFeedbackUtilityTemplate({
      wabaId: ctx.wabaId,
      accessToken: ctx.accessToken,
      appSecret: ctx.appSecret,
    });

    await FeedbackCampaign.updateMany(
      { businessId: this._toObjectId(businessId), 'whatsappChannel.channelType': ctx.channelType },
      {
        $set: {
          'whatsappChannel.headerName': ctx.headerName,
          'whatsappChannel.wabaId': ctx.wabaId,
          'whatsappChannel.phoneNumberId': ctx.phoneNumberId,
          'whatsappChannel.templateName': metaResult.name,
          'whatsappChannel.templateStatus': metaResult.status,
          'whatsappChannel.metaTemplateId': metaResult.id || '',
          'whatsappChannel.lastSyncedAt': new Date(),
        },
      }
    );

    return {
      ...metaResult,
      headerName: ctx.headerName,
      channelType: ctx.channelType,
    };
  }

  async lookupGoogleReviewLink(businessId, query = '') {
    const biz = await Business.findById(this._toObjectId(businessId))
      .select('name profile.companyName address.city address.addressLine address.postalCode')
      .lean();
    const name = biz?.profile?.companyName || biz?.name || '';
    const raw = String(query || '').trim() || name;
    if (!raw || raw.length > 250) throw ApiError.badRequest('Enter a business name and city');
    const address = biz?.address;
    const textQuery = raw === name
      ? [raw, address?.addressLine, address?.city, address?.postalCode].filter(Boolean).join(', ')
      : raw;
    const key = process.env.GOOGLE_PLACES_API_KEY;
    if (!key) return { places: [], message: 'Google search is not configured. Paste your Google Business Profile review link below.' };
    try {
      const response = await fetch('https://places.googleapis.com/v1/places:searchText', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': key,
          'X-Goog-FieldMask': 'places.id,places.displayName,places.formattedAddress,places.googleMapsLinks.writeAReviewUri',
        },
        body: JSON.stringify({ textQuery, pageSize: 5 }),
        signal: AbortSignal.timeout(8000),
      });
      if (!response.ok) throw new Error('Places lookup failed');
      const data = await response.json();
      const places = (data.places || []).filter(p => p.id && p.displayName?.text).map(p => ({
        name: p.displayName.text,
        address: p.formattedAddress || '',
        reviewUrl: p.googleMapsLinks?.writeAReviewUri ||
          'https://search.google.com/local/writereview?placeid=' + encodeURIComponent(p.id),
      }));
      return { places };
    } catch {
      throw ApiError.internal('Google search unavailable. Try again or paste your review link.');
    }
  }

  async getOverview(businessId) {
    const bId = this._toObjectId(businessId);
    const [campaigns, channels, perf, summary] = await Promise.all([
      FeedbackCampaign.find({ businessId: bId }).sort({ updatedAt: -1 }).lean(),
      campaignService.getChannels(bId).catch(() => []),
      this.getPerformance(businessId, { range: '7d' }),
      this.getSummary(businessId),
    ]);

    const activeCampaign =
      campaigns.find((c) => c.isActive && c.status === 'active') ||
      campaigns[0] ||
      null;

    const biz = await Business.findById(bId)
      .select('name profile.companyName profile.profileImage profile.logoUrl profile.currencySymbol')
      .lean();

    const businessName =
      biz?.profile?.companyName?.trim() || biz?.name?.trim() || 'My Store';
    const currencySymbol = biz?.profile?.currencySymbol || '₹';

    return {
      businessName,
      logoUrl: biz?.profile?.profileImage || biz?.profile?.logoUrl || '',
      currencySymbol,
      activeCampaign,
      campaigns,
      channels,
      templateSpec: whatsappService.getFeedbackUtilityTemplateSpec(),
      performance: perf.kpis,
      summary: {
        totalResponses: summary.totalResponses,
        positivePct: summary.positivePct,
      },
      defaults: {
        questions: DEFAULT_QUESTIONS,
        categories: ALL_CATEGORIES,
        defaultSelectedCategories: DEFAULT_CATEGORIES,
        discoveryOptions: ALL_DISCOVERY_OPTIONS,
      },
    };
  }

  async listCampaigns(businessId) {
    return FeedbackCampaign.find({ businessId: this._toObjectId(businessId) })
      .sort({ isActive: -1, updatedAt: -1 })
      .lean();
  }

  async getCampaignById(businessId, campaignId) {
    const doc = await FeedbackCampaign.findOne({
      _id: this._toObjectId(campaignId),
      businessId: this._toObjectId(businessId),
    }).lean();
    if (!doc) throw ApiError.notFound('Feedback campaign not found');
    return doc;
  }

  async _prepareCampaignPayload(businessId, payload = {}) {
    const channelType =
      payload?.whatsappChannel?.channelType ||
      (payload?.whatsappChannel?.headerName &&
      !/apna\s*poss/i.test(payload.whatsappChannel.headerName)
        ? 'business_whatsapp'
        : 'softcode_shared');

    const waCtx = await this.resolveWhatsAppChannelContext(businessId, channelType);

    const isDraft = payload.status === 'draft';
    const isActive =
      isDraft
        ? false
        : payload.isActive !== undefined
          ? Boolean(payload.isActive)
          : payload.status !== 'paused';
    const status = isDraft ? 'draft' : isActive ? 'active' : 'paused';

    return {
      campaignName: String(payload.campaignName || 'Dine-in Feedback').trim(),
      status,
      isActive,
      branding: {
        logoUrl: String(payload?.branding?.logoUrl || '').trim(),
        bannerUrl: String(payload?.branding?.bannerUrl || '').trim(),
        bannerHeadline: String(
          payload?.branding?.bannerHeadline || 'Share Your Experience'
        ).trim(),
        themeColorHex: String(payload?.branding?.themeColorHex || '#0A66FF').trim(),
        textColorHex: String(payload?.branding?.textColorHex || '#0D172A').trim(),
        reviewStyle: payload?.branding?.reviewStyle || 'stars',
      },
      questions:
        Array.isArray(payload.questions) && payload.questions.length > 0
          ? payload.questions.map((q, idx) => ({
              id: String(q.id || `q_${idx}`),
              text: String(q.text || '').trim() || `Question ${idx + 1}`,
              enabled: q.enabled !== false,
              required: Boolean(q.required),
              sortOrder: Number.isFinite(Number(q.sortOrder)) ? Number(q.sortOrder) : idx,
            }))
          : DEFAULT_QUESTIONS,
      categories: Array.isArray(payload.categories)
        ? payload.categories.map((c) => String(c).trim()).filter(Boolean)
        : DEFAULT_CATEGORIES,
      discoveryOptions: Array.isArray(payload.discoveryOptions)
        ? payload.discoveryOptions.map((d) => String(d).trim()).filter(Boolean)
        : ['Social Platform', 'Internet Search'],
      reward: {
        enabled: payload?.reward?.enabled !== false,
        rewardType: payload?.reward?.rewardType || 'percentage',
        discountValue: Math.max(0, Number(payload?.reward?.discountValue) || 0),
        maxDiscountCap:
          payload?.reward?.maxDiscountCap != null
            ? Number(payload.reward.maxDiscountCap)
            : null,
        giftItemName: String(payload?.reward?.giftItemName || '').trim(),
        applyOn: payload?.reward?.applyOn || 'whole_bill',
        applyTargetNames: Array.isArray(payload?.reward?.applyTargetNames)
          ? payload.reward.applyTargetNames
          : [],
        minSpendEnabled: Boolean(payload?.reward?.minSpendEnabled),
        minSpendAmount: Math.max(0, Number(payload?.reward?.minSpendAmount) || 0),
        validityDays: Math.max(1, Number(payload?.reward?.validityDays) || 30),
        termsAndConditions:
          Array.isArray(payload?.reward?.termsAndConditions) &&
          payload.reward.termsAndConditions.length > 0
            ? payload.reward.termsAndConditions.map((t) => String(t).trim()).filter(Boolean)
            : [
                'Valid only on your next visit.',
                'Discount is non-transferable.',
              ],
      },
      schedule: {
        audience: ['new', 'returning', 'recurring'].includes(payload.schedule?.audience)
          ? payload.schedule.audience : 'recurring',
        mode: payload?.schedule?.mode === 'scheduled' ? 'scheduled' : 'instant',
        delayValue: Math.max(1, Math.min(720, Number(payload?.schedule?.delayValue) || 1)),
        delayUnit: ['minutes', 'hours', 'days'].includes(payload?.schedule?.delayUnit)
          ? payload.schedule.delayUnit
          : 'hours',
      },
      whatsappChannel: {
        channelType: waCtx.channelType,
        headerName: waCtx.headerName,
        phoneNumberId: waCtx.phoneNumberId,
        wabaId: waCtx.wabaId,
        templateName: 'apna_pos_order_feedback_utility',
        templateStatus: payload?.whatsappChannel?.templateStatus || 'PENDING',
        metaTemplateId: payload?.whatsappChannel?.metaTemplateId || '',
      },
      googleReview: {
        enabled: payload?.googleReview?.enabled !== false,
        businessSearchQuery: String(
          payload?.googleReview?.businessSearchQuery || waCtx.businessName || ''
        ).trim(),
        reviewUrl: String(payload?.googleReview?.reviewUrl || '').trim(),
        verified: Boolean(payload?.googleReview?.verified && payload?.googleReview?.reviewUrl),
      },
      aiSettings: {
        enableAiSentiment: payload?.aiSettings?.enableAiSentiment !== false,
        enableSmartReplies: payload?.aiSettings?.enableSmartReplies !== false,
      },
      googleReviewBonus: {
        enabled: Boolean(payload?.googleReviewBonus?.enabled),
        rewardType: payload?.googleReviewBonus?.rewardType || 'percentage',
        discountValue: Math.max(
          0,
          Number(payload?.googleReviewBonus?.discountValue) || 0
        ),
        giftItemName: String(payload?.googleReviewBonus?.giftItemName || '').trim(),
        minSpendAmount: Math.max(
          0,
          Number(payload?.googleReviewBonus?.minSpendAmount) || 0
        ),
      },
    };
  }

  async _syncTemplateBestEffort(businessId, campaignDoc) {
    try {
      const ctx = await this.resolveWhatsAppChannelContext(
        businessId,
        campaignDoc.whatsappChannel?.channelType
      );
      const res = await whatsappService.ensureFeedbackUtilityTemplate({
        wabaId: ctx.wabaId,
        accessToken: ctx.accessToken,
        appSecret: ctx.appSecret,
        templateName: campaignDoc.whatsappChannel?.templateName,
      });
      campaignDoc.whatsappChannel.templateStatus = res.status || 'PENDING';
      campaignDoc.whatsappChannel.metaTemplateId = res.id || '';
      campaignDoc.whatsappChannel.lastSyncedAt = new Date();
      await campaignDoc.save();
    } catch (err) {
      console.warn('[FeedbackService] Utility template sync notice:', err.message);
    }
  }

  async createCampaign(businessId, payload = {}) {
    const bId = this._toObjectId(businessId);
    const data = await this._prepareCampaignPayload(bId, payload);

    if (data.isActive) {
      await FeedbackCampaign.updateMany(
        { businessId: bId, isActive: true },
        { $set: { isActive: false, status: 'paused' } }
      );
    }

    const created = await FeedbackCampaign.create({
      businessId: bId,
      ...data,
    });

    if (created.isActive) {
      await this._syncTemplateBestEffort(bId, created);
    }

    return created.toObject();
  }

  async updateCampaign(businessId, campaignId, payload = {}) {
    const bId = this._toObjectId(businessId);
    const existing = await FeedbackCampaign.findOne({
      _id: this._toObjectId(campaignId),
      businessId: bId,
    });
    if (!existing) throw ApiError.notFound('Feedback campaign not found');

    const data = await this._prepareCampaignPayload(bId, payload);
    if (data.isActive) {
      await FeedbackCampaign.updateMany(
        { businessId: bId, _id: { $ne: existing._id }, isActive: true },
        { $set: { isActive: false, status: 'paused' } }
      );
    }

    Object.assign(existing, data);
    await existing.save();

    if (existing.isActive) {
      await this._syncTemplateBestEffort(bId, existing);
    }

    return existing.toObject();
  }

  async toggleCampaignStatus(businessId, campaignId, isActive) {
    const bId = this._toObjectId(businessId);
    const existing = await FeedbackCampaign.findOne({
      _id: this._toObjectId(campaignId),
      businessId: bId,
    });
    if (!existing) throw ApiError.notFound('Feedback campaign not found');

    const activeBool = isActive === true || isActive === 'true';
    if (activeBool) {
      await FeedbackCampaign.updateMany(
        { businessId: bId, _id: { $ne: existing._id }, isActive: true },
        { $set: { isActive: false, status: 'paused' } }
      );
    }

    existing.isActive = activeBool;
    existing.status = activeBool ? 'active' : 'paused';
    await existing.save();

    if (activeBool) {
      await this._syncTemplateBestEffort(bId, existing);
    }
    return existing.toObject();
  }

  async deleteCampaign(businessId, campaignId) {
    const deleted = await FeedbackCampaign.findOneAndDelete({
      _id: this._toObjectId(campaignId),
      businessId: this._toObjectId(businessId),
    });
    if (!deleted) throw ApiError.notFound('Feedback campaign not found');
    return { deleted: true, id: campaignId };
  }

  /**
   * Automatically queues/sends post-billing WhatsApp UTILITY feedback invite
   * when an order settles/completes cleanly.
   */
  async triggerPostBillingFeedback(businessId, order) {
    if (!businessId || !order) return { triggered: false, reason: 'INVALID_INPUT' };
    const bId = this._toObjectId(businessId);

    const status = String(order.status || '').toLowerCase();
    const isPaid = Boolean(
      order.isPaid || String(order.paymentStatus || '').toLowerCase() === 'paid'
    );
    if (status === 'cancelled' || status === 'void' || (!isPaid && status !== 'completed')) {
      return { triggered: false, reason: 'ORDER_NOT_COMPLETED' };
    }

    const campaign = await FeedbackCampaign.findOne({
      businessId: bId,
      isActive: true,
      status: 'active',
    }).lean();
    if (!campaign) {
      return { triggered: false, reason: 'NO_ACTIVE_FEEDBACK_CAMPAIGN' };
    }

    let phone = String(order.customerPhone || order.whatsappDetails?.customerPhone || '').trim();
    let customerName = String(order.customerName || '').trim();
    if ((!phone || !customerName) && order.customerId) {
      const cust = await Customer.findOne({
        _id: order.customerId,
        businessId: bId,
      })
        .select('name phone')
        .lean();
      if (cust) {
        if (!phone) phone = String(cust.phone || '').trim();
        if (!customerName) customerName = String(cust.name || '').trim();
      }
    }

    if (!phone || !whatsappService.isValidPhoneNumber(phone)) {
      return { triggered: false, reason: 'NO_VALID_CUSTOMER_PHONE' };
    }

    const orderIdStr = String(
      order._id?.toString() || order.id || order.orderNumber || order.clientSyncId || ''
    ).trim();
    if (!orderIdStr) {
      return { triggered: false, reason: 'MISSING_ORDER_ID' };
    }

    const existingDispatch = await FeedbackDispatch.findOne({
      businessId: bId,
      orderId: orderIdStr,
    }).lean();
    if (existingDispatch) {
      return { triggered: false, reason: 'ALREADY_DISPATCHED_FOR_BILL' };
    }

    const recipient = eligibility.phoneKey(phone);
    const audience = campaign.schedule?.audience || 'recurring';
    if (await eligibility.hasOffer(bId, campaign._id, recipient)) {
      return { triggered: false, reason: 'OFFER_ALREADY_EARNED' };
    }
    if (audience !== 'recurring') {
      const phones = eligibility.phoneVariants(recipient);
      const prior = await Order.exists({
        businessId: bId,
        ...(order._id ? { _id: { $ne: order._id } } : { orderNumber: { $ne: order.orderNumber } }),
        status: { $nin: ['cancelled', 'void'] },
        $and: [
          { $or: [{ isPaid: true }, { paymentStatus: 'paid' }, { status: 'completed' }] },
          { $or: [{ customerPhone: { $in: phones } }, { 'whatsappDetails.customerPhone': { $in: phones } },
            ...(order.customerId ? [{ customerId: order.customerId }] : [])] },
        ],
      });
      if ((audience === 'returning') !== Boolean(prior)) {
        return { triggered: false, reason: 'OUTSIDE_AUDIENCE' };
      }
      if (await FeedbackDispatch.exists({ businessId: bId, campaignId: campaign._id,
        customerPhone: { $in: phones }, status: { $nin: ['failed', 'skipped'] } })) {
        return { triggered: false, reason: 'ALREADY_INVITED' };
      }
    }

    const biz = await Business.findById(bId)
      .select('name profile.companyName profile.currencySymbol whatsappSettings metaPartnerSettings')
      .lean();
    const businessName =
      biz?.profile?.companyName?.trim() || biz?.name?.trim() || 'Our Store';
    const currencySymbol = biz?.profile?.currencySymbol || '₹';

    const rewardSummaryText = this.buildRewardBenefitSummary(campaign, currencySymbol);
    const token = crypto.randomBytes(16).toString('hex');
    const feedbackUrl = this.buildPublicFeedbackUrl(token);
    const now = new Date();
    const scheduledFor = this.computeScheduledFor(campaign.schedule, now);
    const isInstant = campaign.schedule?.mode !== 'scheduled';

    const waCtx = await this.resolveWhatsAppChannelContext(
      bId,
      campaign.whatsappChannel?.channelType
    );

    let dispatch;
    try {
      dispatch = await FeedbackDispatch.create({
        businessId: bId,
        campaignId: campaign._id,
        orderId: orderIdStr,
        orderNumber: String(order.orderNumber || orderIdStr),
        customerId: order.customerId ? String(order.customerId) : '',
        customerName: customerName || 'Valued Customer',
        customerPhone: recipient,
        invitationKey: audience === 'recurring' ? undefined : [bId, campaign._id, recipient].join(':'),
        billAmount: Number(order.totalAmount) || 0,
        currencySymbol,
        rewardSummaryText,
        feedbackUrl,
        token,
        channelType: waCtx.channelType,
        headerName: waCtx.headerName,
        wabaId: waCtx.wabaId,
        phoneNumberId: waCtx.phoneNumberId,
        templateName: campaign.whatsappChannel?.templateName || 'apna_pos_order_feedback_utility',
        status: 'queued',
        scheduledFor,
      });
    } catch (dupErr) {
      if (dupErr?.code === 11000) {
        return { triggered: false, reason: 'ALREADY_DISPATCHED_FOR_BILL' };
      }
      throw dupErr;
    }

    if (isInstant) {
      const result = await this._sendDispatchNow(dispatch, {
        businessName,
        waCtx,
      });
      return { triggered: true, mode: 'instant', dispatch: result };
    }

    return { triggered: true, mode: 'scheduled', dispatch: dispatch.toObject() };
  }

  async _sendDispatchNow(dispatchDoc, { businessName = '', waCtx = null } = {}) {
    const bId = dispatchDoc.businessId;
    if (await eligibility.hasOffer(bId, dispatchDoc.campaignId, dispatchDoc.customerPhone)) {
      dispatchDoc.status = 'skipped';
      await dispatchDoc.save();
      return dispatchDoc.toObject();
    }
    const resolvedCtx =
      waCtx ||
      (await this.resolveWhatsAppChannelContext(bId, dispatchDoc.channelType));
    const displayStoreName = businessName || resolvedCtx.businessName || 'Our Store';

    dispatchDoc.attempts = Number(dispatchDoc.attempts || 0) + 1;
    dispatchDoc.lockedAt = new Date();

    try {
      const sendRes = await whatsappService.sendFeedbackUtilityMessage({
        to: dispatchDoc.customerPhone,
        customerName: dispatchDoc.customerName,
        businessName: displayStoreName,
        rewardBenefitText: dispatchDoc.rewardSummaryText,
        feedbackToken: dispatchDoc.token,
        feedbackUrl: dispatchDoc.feedbackUrl,
        templateName: dispatchDoc.templateName,
        phoneNumberId: resolvedCtx.phoneNumberId,
        accessToken: resolvedCtx.accessToken,
        appSecret: resolvedCtx.appSecret,
      });

      if (sendRes?.success) {
        dispatchDoc.status = 'sent';
        dispatchDoc.whatsappMessageId = sendRes.messageId || '';
        dispatchDoc.sentAt = new Date();
        dispatchDoc.lastError = '';
        await dispatchDoc.save();

        await FeedbackCampaign.updateOne(
          { _id: dispatchDoc.campaignId, businessId: bId },
          { $inc: { 'stats.sentCount': 1 } }
        );
        return dispatchDoc.toObject();
      }

      const errMsg = sendRes?.error || 'WhatsApp dispatch failed';
      dispatchDoc.lastError = errMsg;
      if (dispatchDoc.attempts < 3) {
        dispatchDoc.status = 'queued';
        dispatchDoc.scheduledFor = new Date(
          Date.now() + Math.pow(2, dispatchDoc.attempts) * 2 * 60 * 1000
        );
      } else {
        dispatchDoc.status = 'failed';
      }
      await dispatchDoc.save();
      return dispatchDoc.toObject();
    } catch (err) {
      dispatchDoc.lastError = err.message || 'Dispatch exception';
      if (dispatchDoc.attempts < 3) {
        dispatchDoc.status = 'queued';
        dispatchDoc.scheduledFor = new Date(
          Date.now() + Math.pow(2, dispatchDoc.attempts) * 2 * 60 * 1000
        );
      } else {
        dispatchDoc.status = 'failed';
      }
      await dispatchDoc.save();
      return dispatchDoc.toObject();
    }
  }

  /**
   * Cron worker invoked every 60s to dispatch due scheduled feedback WhatsApp invites.
   */
  async processDueFeedbackDispatches(now = new Date(), limit = 25) {
    let processed = 0;
    let sent = 0;

    for (let i = 0; i < limit; i++) {
      const claimed = await FeedbackDispatch.findOneAndUpdate(
        {
          status: 'queued',
          scheduledFor: { $lte: now },
        },
        {
          $set: { status: 'processing', lockedAt: now },
        },
        {
          sort: { scheduledFor: 1 },
          new: true,
        }
      );
      if (!claimed) break;
      processed += 1;
      const updated = await this._sendDispatchNow(claimed);
      if (updated.status === 'sent') sent += 1;
    }

    return { processed, sent };
  }

  async processWebhookStatusUpdate(update) {
    if (!update?.messageId || !update?.status) return null;
    const dispatch = await FeedbackDispatch.findOne({
      whatsappMessageId: update.messageId,
    });
    if (!dispatch) return null;

    const status = String(update.status).toLowerCase();
    const now = update.timestamp ? new Date(update.timestamp) : new Date();

    if (status === 'delivered' && !dispatch.deliveredAt) {
      dispatch.deliveredAt = now;
      if (dispatch.status === 'sent' || dispatch.status === 'queued') {
        dispatch.status = 'delivered';
      }
      await dispatch.save();
      await FeedbackCampaign.updateOne(
        { _id: dispatch.campaignId, businessId: dispatch.businessId },
        { $inc: { 'stats.deliveredCount': 1 } }
      );
    } else if (status === 'read' && !dispatch.readAt) {
      dispatch.readAt = now;
      if (dispatch.status !== 'submitted') {
        dispatch.status = 'read';
      }
      await dispatch.save();
      await FeedbackCampaign.updateOne(
        { _id: dispatch.campaignId, businessId: dispatch.businessId },
        { $inc: { 'stats.readCount': 1 } }
      );
    } else if (status === 'failed') {
      dispatch.status = 'failed';
      dispatch.lastError =
        update.errorMessage || update.errors?.[0]?.title || 'Meta delivery failure';
      await dispatch.save();
    }
    return dispatch.toObject();
  }

  async _createRewardCoupon({
    businessId,
    campaignId,
    codePrefix = 'FB',
    rewardConfig,
    billAmount = 0,
    customerPhone = '',
  }) {
    if (!rewardConfig || rewardConfig.enabled === false) {
      return { issued: false, monetaryEstimate: 0 };
    }

    const rType = String(rewardConfig.rewardType || 'percentage').toLowerCase();
    let discountType = 'percentage';
    if (rType === 'flat_discount') discountType = 'flat';
    else if (rType === 'free_gift') discountType = 'free_gift';
    else if (rType === 'bogo') discountType = 'bogo';

    const val = Math.max(0, Number(rewardConfig.discountValue) || 0);
    const minSpend =
      rewardConfig.minSpendEnabled === false
        ? 0
        : Math.max(0, Number(rewardConfig.minSpendAmount) || 0);
    const validityDays = Math.max(1, Number(rewardConfig.validityDays) || 30);
    const expiryDate = new Date(Date.now() + validityDays * 86400000);

    let suffix = crypto.randomBytes(3).toString('hex').toUpperCase();
    const code = `${codePrefix}-${suffix}`;
    const cleanPhone = eligibility.phoneKey(customerPhone);
    if (!cleanPhone) throw ApiError.badRequest('Missing reward phone number');
    // Repeated claims, including parallel Google bonus requests, use one document.
    const rewardId = crypto.createHash('sha256')
      .update([businessId, campaignId, cleanPhone, codePrefix].join(':'))
      .digest('hex').slice(0, 24);
    const coupon = await Coupon.findOneAndUpdate({
      _id: rewardId, businessId,
    }, { $setOnInsert: {
      businessId: this._toObjectId(businessId),
      code,
      title: `${codePrefix === 'GR' ? 'Google Review Bonus' : 'Customer Feedback Reward'}`,
      description:
        rewardConfig.giftItemName ||
        (discountType === 'flat'
          ? `Flat ${val} off on next visit`
          : discountType === 'percentage'
            ? `${val}% off on next visit`
            : 'Special reward from customer feedback'),
      discountType,
      rewardScope: rewardConfig.applyOn || 'whole_bill',
      freeGiftProductName: rewardConfig.giftItemName || '',
      discountValue: discountType === 'free_gift' || discountType === 'bogo' ? 0 : val,
      maxDiscountAmount: rewardConfig.maxDiscountCap || null,
      minCartAmount: minSpend,
      totalUsageLimit: 1,
      usageLimitPerCustomer: 1,
      startDate: new Date(),
      endDate: expiryDate,
      showInProfile: false,
      feedbackOnly: true,
      rewardSource: codePrefix === 'GR' ? 'google_review' : 'feedback',
      eligibleCustomerPhone: cleanPhone,
      termsAndConditions: Array.isArray(rewardConfig.termsAndConditions)
        ? rewardConfig.termsAndConditions
        : [],
      isActive: true,
      allowOnlineOrders: true,
      allowTableQrOrders: true,
      allowPosOrders: true,
    } }, { upsert: true, new: true, runValidators: true });

    let monetaryEstimate = 0;
    if (discountType === 'flat') {
      monetaryEstimate = val;
    } else if (discountType === 'percentage') {
      const refBill = billAmount > 0 ? billAmount : 400;
      const computed = Number(((refBill * val) / 100).toFixed(2));
      monetaryEstimate = rewardConfig.maxDiscountCap
        ? Math.min(computed, Number(rewardConfig.maxDiscountCap))
        : computed;
    }

    return {
      issued: true,
      couponId: coupon._id.toString(),
      couponCode: coupon.code,
      rewardType: rType,
      rewardValue: val,
      giftItemName: rewardConfig.giftItemName || '',
      monetaryEstimate,
      customerPhone,
    };
  }

  async getPublicFeedbackByToken(token) {
    const clean = String(token || '').trim();
    if (!clean) throw ApiError.badRequest('Feedback token is required');

    const dispatch = await FeedbackDispatch.findOne({ token: clean }).lean();
    if (!dispatch) {
      if (['demo', 'demo-feedback-token', 'preview'].includes(clean.toLowerCase())) {
        const activeCampaign = await FeedbackCampaign.findOne({ isActive: true })
          .sort({ updatedAt: -1 })
          .lean();
        const biz = activeCampaign
          ? await Business.findById(activeCampaign.businessId)
              .select('name profile.companyName profile.profileImage profile.logoUrl profile.currencySymbol')
              .lean()
          : null;
        return {
          token: clean,
          orderNumber: 'ORD-DEMO',
          customerFirstName: 'Guest',
          restaurantName:
            biz?.profile?.companyName?.trim() ||
            biz?.name?.trim() ||
            'Apna POS Outlet',
          currencySymbol: biz?.profile?.currencySymbol || '₹',
          rewardSummaryText: activeCampaign
            ? this.buildRewardBenefitSummary(
                activeCampaign,
                biz?.profile?.currencySymbol || '₹'
              )
            : '₹25 off',
          alreadySubmitted: false,
          existingResponse: null,
          isDemo: true,
          campaign: activeCampaign ? {
            ...activeCampaign,
            branding: {
              ...activeCampaign.branding,
              logoUrl: activeCampaign.branding?.logoUrl || biz?.profile?.profileImage || biz?.profile?.logoUrl || '',
            },
          } : {
            campaignName: 'Customer Feedback',
            branding: {
              bannerHeadline: 'Share Your Experience',
              themeColorHex: '#0A66FF',
              textColorHex: '#0D172A',
              reviewStyle: 'stars',
            },
            questions: DEFAULT_QUESTIONS,
            categories: DEFAULT_CATEGORIES,
            discoveryOptions: ALL_DISCOVERY_OPTIONS,
            reward: {
              enabled: true,
              rewardType: 'flat_discount',
              discountValue: 25,
            },
            googleReview: { enabled: true },
            googleReviewBonus: {
              enabled: true,
              rewardType: 'percentage',
              discountValue: 10,
            },
          },
        };
      }
      throw ApiError.notFound('Feedback link is invalid or expired');
    }

    const [campaign, biz, existingResponse] = await Promise.all([
      FeedbackCampaign.findOne({
        _id: dispatch.campaignId,
        businessId: dispatch.businessId,
      }).lean(),
      Business.findById(dispatch.businessId)
        .select('name profile.companyName profile.profileImage profile.logoUrl profile.currencySymbol')
        .lean(),
      FeedbackResponse.findOne({ dispatchId: dispatch._id }).lean(),
    ]);

    if (!campaign) throw ApiError.notFound('Feedback campaign no longer exists');
    if (existingResponse?.rewardPending) {
      await this._ensureFeedbackReward(existingResponse, campaign, dispatch);
    }
    if (!existingResponse && await eligibility.hasOffer(dispatch.businessId,
      dispatch.campaignId, dispatch.customerPhone)) {
      throw ApiError.conflict('You have already earned this offer. Open your original feedback link.');
    }

    const reviewUnlockPending = Boolean(
      existingResponse &&
        campaign.googleReview?.enabled &&
        !existingResponse.googleReviewClaimed
    );

    const safeRewardIssued = existingResponse?.rewardIssued
      ? reviewUnlockPending
        ? {
            ...existingResponse.rewardIssued,
            couponCode: null,
            lockedUntilReview: true,
          }
        : existingResponse.rewardIssued
      : null;

    return {
      token: dispatch.token,
      orderNumber: dispatch.orderNumber,
      customerFirstName:
        String(dispatch.customerName || 'Guest').trim().split(/\s+/)[0] || 'Guest',
      restaurantName:
        biz?.profile?.companyName?.trim() || biz?.name?.trim() || 'Our Restaurant',
      currencySymbol: dispatch.currencySymbol || biz?.profile?.currencySymbol || '₹',
      rewardSummaryText: dispatch.rewardSummaryText,
      alreadySubmitted: Boolean(existingResponse),
      requiresReviewUnlock: Boolean(campaign.googleReview?.enabled),
      reviewCompleted: Boolean(existingResponse?.googleReviewClaimed),
      existingResponse: existingResponse
        ? {
            normalizedRating: existingResponse.normalizedRating,
            sentiment: existingResponse.sentiment,
            aiSuggestedReply: existingResponse.aiSuggestedReply,
            rewardIssued: safeRewardIssued,
            googleReviewClaimed: existingResponse.googleReviewClaimed,
            googleBonusIssued: existingResponse.googleBonusIssued,
          }
        : null,
      campaign: {
        campaignName: campaign.campaignName,
        branding: {
          ...campaign.branding,
          logoUrl: campaign.branding?.logoUrl || biz?.profile?.profileImage || biz?.profile?.logoUrl || '',
        },
        questions: (campaign.questions || [])
          .filter((q) => q.enabled !== false)
          .sort((a, b) => (a.sortOrder || 0) - (b.sortOrder || 0)),
        categories: campaign.categories || [],
        discoveryOptions: campaign.discoveryOptions || [],
        reward: campaign.reward,
        googleReview: campaign.googleReview,
        googleReviewBonus: campaign.googleReviewBonus,
      },
    };
  }

  async submitPublicFeedback(token, payload = {}) {
    const clean = String(token || '').trim();
    if (!clean) throw ApiError.badRequest('Feedback token is required');

    const dispatch = await FeedbackDispatch.findOne({ token: clean });
    if (!dispatch) {
      if (['demo', 'demo-feedback-token', 'preview'].includes(clean.toLowerCase())) {
        return {
          alreadySubmitted: false,
          isDemo: true,
          response: {
            normalizedRating: this.normalizeRatingScore(
              payload.reviewStyle || 'stars',
              payload.rating ?? 5,
              payload.questionResponses || []
            ),
            sentiment: 'Positive',
            aiSuggestedReply:
              'Thank you for sharing your feedback! After live customer bills, a real single-use coupon code unlocks automatically.',
          },
          rewardCoupon: {
            issued: true,
            couponCode: 'FB-DEMO25',
          },
        };
      }
      throw ApiError.notFound('Feedback link is invalid or expired');
    }

    const existing = await FeedbackResponse.findOne({ dispatchId: dispatch._id }).lean();
    if (existing) {
      if (existing.rewardPending) {
        const savedCampaign = await FeedbackCampaign.findOne({
          businessId: dispatch.businessId, _id: dispatch.campaignId,
        }).lean();
        if (savedCampaign) await this._ensureFeedbackReward(existing, savedCampaign, dispatch);
      }
      return {
        alreadySubmitted: true,
        response: existing,
        rewardCoupon: existing.rewardIssued,
      };
    }

    const [campaign, biz] = await Promise.all([
      FeedbackCampaign.findOne({
        _id: dispatch.campaignId,
        businessId: dispatch.businessId,
      }),
      Business.findById(dispatch.businessId)
        .select('name profile.companyName')
        .lean(),
    ]);
    if (!campaign) throw ApiError.notFound('Feedback campaign not found');

    const restaurantName =
      biz?.profile?.companyName?.trim() || biz?.name?.trim() || 'Our Store';
    const reviewStyle = payload.reviewStyle || campaign.branding?.reviewStyle || 'stars';
    const questionResponses = (Array.isArray(payload.questionResponses)
      ? payload.questionResponses
      : []
    ).map((q) => ({
      questionId: String(q.questionId || ''),
      questionText: String(q.questionText || ''),
      score: Math.max(1, Math.min(5, Number(q.score) || 5)),
      answerText: String(q.answerText || ''),
    }));

    const normalizedRating = this.normalizeRatingScore(
      reviewStyle,
      payload.rating ?? 5,
      questionResponses
    );
    const selectedCategories = Array.isArray(payload.selectedCategories)
      ? payload.selectedCategories.map((c) => String(c).trim()).filter(Boolean)
      : [];
    const comment = String(payload.comment || '').trim();

    const hasReward = campaign.reward?.enabled ||
      (campaign.googleReview?.enabled && campaign.googleReviewBonus?.enabled);
    const recipient = eligibility.phoneKey(dispatch.customerPhone);
    if (hasReward && (!recipient || await eligibility.hasOffer(dispatch.businessId, campaign._id, recipient))) {
      throw ApiError.conflict('This offer was already claimed. Open your original feedback link.');
    }

    const deterministic = this.analyzeSentimentDeterministic({
      normalizedRating,
      comment,
      selectedCategories,
    });

    let aiResult = null;
    if (campaign.aiSettings?.enableAiSentiment !== false) {
      aiResult = await this._tryGeminiSentimentAndReply({
        restaurantName,
        customerName: dispatch.customerName,
        normalizedRating,
        comment,
        selectedCategories,
        couponCode: '',
      });
    }

    const sentiment = aiResult?.sentiment || deterministic.sentiment;
    const sentimentScore = aiResult?.sentimentScore ?? deterministic.sentimentScore;
    const aiSummary = aiResult?.aiSummary || deterministic.aiSummary;
    const aiSuggestedReply =
      aiResult?.suggestedReply ||
      this.buildSuggestedReplyDeterministic({
        customerName: dispatch.customerName,
        restaurantName,
        sentiment,
        comment,
        couponCode: '',
      });

    const responseDoc = await FeedbackResponse.create({
      businessId: dispatch.businessId,
      campaignId: campaign._id,
      dispatchId: dispatch._id,
      orderId: dispatch.orderId,
      orderNumber: dispatch.orderNumber,
      customerId: dispatch.customerId,
      customerName: dispatch.customerName,
      customerPhone: dispatch.customerPhone,
      reviewStyle,
      rawRatingValue: Number(payload.rating) || 5,
      normalizedRating,
      questionResponses,
      selectedCategories,
      discoverySource: String(payload.discoverySource || '').trim(),
      comment,
      sentiment,
      sentimentScore,
      aiSummary,
      aiSuggestedReply,
      offerKey: hasReward ? [dispatch.businessId, campaign._id, recipient].join(':') : undefined,
      rewardPending: Boolean(campaign.reward?.enabled),
    }).catch(error => {
      if (error.code === 11000) throw ApiError.conflict('Feedback already received for this offer.');
      throw error;
    });

    const rewardIssued = await this._ensureFeedbackReward(responseDoc, campaign, dispatch);
    dispatch.status = 'submitted';
    dispatch.submittedAt = new Date();
    await dispatch.save();

    await FeedbackCampaign.updateOne(
      { _id: campaign._id, businessId: dispatch.businessId },
      {
        $inc: {
          'stats.responseCount': 1,
          'stats.totalRewardValueGiven': rewardIssued.monetaryEstimate || 0,
        },
      }
    );

    return {
      alreadySubmitted: false,
      requiresReviewUnlock: Boolean(campaign.googleReview?.enabled),
      response: responseDoc.toObject(),
      rewardCoupon: rewardIssued,
      googleReview: campaign.googleReview,
      googleReviewBonus: campaign.googleReviewBonus,
    };
  }

  async _ensureFeedbackReward(response, campaign, dispatch) {
    if (response.rewardIssued?.issued || !response.offerKey || !campaign.reward?.enabled) {
      return response.rewardIssued || { issued: false };
    }
    const reward = await this._createRewardCoupon({
      businessId: dispatch.businessId,
      campaignId: campaign._id,
      rewardConfig: campaign.reward,
      billAmount: dispatch.billAmount,
      customerPhone: dispatch.customerPhone,
    });
    await FeedbackResponse.updateOne({ _id: response._id, businessId: dispatch.businessId },
      { $set: { rewardIssued: reward, rewardPending: false } });
    response.rewardIssued = reward;
    return reward;
  }

  async claimGoogleReviewBonus(token) {
    const clean = String(token || '').trim();
    const dispatch = await FeedbackDispatch.findOne({ token: clean }).lean();
    if (!dispatch) {
      if (['demo', 'demo-feedback-token', 'preview'].includes(clean.toLowerCase())) {
        return {
          alreadyClaimed: false,
          isDemo: true,
          bonusCoupon: {
            issued: true,
            couponCode: 'GR-DEMO10',
          },
        };
      }
      throw ApiError.notFound('Feedback link is invalid');
    }

    const response = await FeedbackResponse.findOne({ dispatchId: dispatch._id });
    if (!response) {
      throw ApiError.badRequest('Please submit your feedback before claiming the Google Review bonus');
    }

    if (response.googleReviewClaimed) {
      return {
        alreadyClaimed: true,
        bonusCoupon: response.googleBonusIssued,
        unlockedFeedbackReward: response.rewardIssued,
      };
    }

    const campaign = await FeedbackCampaign.findOne({
      _id: dispatch.campaignId,
      businessId: dispatch.businessId,
    }).lean();
    if (!campaign?.googleReview?.enabled) {
      throw ApiError.badRequest('Google Review step is not active on this campaign');
    }

    if (!campaign?.googleReviewBonus?.enabled) {
      response.googleReviewClaimed = true;
      await response.save();
      return {
        alreadyClaimed: false,
        bonusCoupon: response.rewardIssued,
        unlockedFeedbackReward: response.rewardIssued,
        reviewUrl: campaign.googleReview.reviewUrl || '',
      };
    }

    const bonusCoupon = await this._createRewardCoupon({
      businessId: dispatch.businessId,
      campaignId: campaign._id,
      codePrefix: 'GR',
      rewardConfig: { ...campaign.googleReviewBonus, enabled: true },
      billAmount: dispatch.billAmount,
      customerPhone: dispatch.customerPhone,
    });

    response.googleReviewClaimed = true;
    response.googleBonusIssued = bonusCoupon;
    await response.save();

    await FeedbackCampaign.updateOne(
      { _id: campaign._id, businessId: dispatch.businessId },
      {
        $inc: {
          'stats.totalRewardValueGiven': bonusCoupon.monetaryEstimate || 0,
        },
      }
    );

    return {
      alreadyClaimed: false,
      bonusCoupon,
      unlockedFeedbackReward: response.rewardIssued,
      reviewUrl: campaign.googleReview.reviewUrl || '',
    };
  }

  _resolveDateRange({ from, to, range = '7d' } = {}) {
    const now = new Date();
    let end = to ? new Date(to) : new Date(now);
    if (Number.isNaN(end.getTime())) end = new Date(now);
    end.setHours(23, 59, 59, 999);

    let start = from ? new Date(from) : null;
    if (!start || Number.isNaN(start.getTime())) {
      const days = String(range).toLowerCase() === '30d' ? 29 : 6;
      start = new Date(end.getTime() - days * 86400000);
    }
    start.setHours(0, 0, 0, 0);
    return { start, end };
  }

  async getPerformance(businessId, { from, to, range = '7d' } = {}) {
    const bId = this._toObjectId(businessId);
    const { start, end } = this._resolveDateRange({ from, to, range });

    const [dispatches, responses] = await Promise.all([
      FeedbackDispatch.find({
        businessId: bId,
        createdAt: { $gte: start, $lte: end },
        status: { $in: ['sent', 'delivered', 'read', 'submitted'] },
      })
        .select('createdAt status')
        .lean(),
      FeedbackResponse.find({
        businessId: bId,
        createdAt: { $gte: start, $lte: end },
      })
        .select('createdAt rewardIssued googleBonusIssued')
        .lean(),
    ]);

    const sentCount = dispatches.length;
    const responseCount = responses.length;
    const responseRate =
      sentCount > 0 ? Number(((responseCount / sentCount) * 100).toFixed(1)) : 0.0;

    let rewardGiven = 0;
    const bucketMap = new Map();
    const cursor = new Date(start);
    while (cursor <= end) {
      const key = cursor.toISOString().slice(0, 10);
      bucketMap.set(key, { date: key, responses: 0, sent: 0 });
      cursor.setDate(cursor.getDate() + 1);
    }

    for (const d of dispatches) {
      const key = new Date(d.createdAt).toISOString().slice(0, 10);
      if (bucketMap.has(key)) bucketMap.get(key).sent += 1;
    }

    for (const r of responses) {
      rewardGiven +=
        (Number(r.rewardIssued?.monetaryEstimate) || 0) +
        (Number(r.googleBonusIssued?.monetaryEstimate) || 0);
      const key = new Date(r.createdAt).toISOString().slice(0, 10);
      if (bucketMap.has(key)) bucketMap.get(key).responses += 1;
    }

    return {
      range: { start: start.toISOString(), end: end.toISOString() },
      kpis: {
        sent: sentCount,
        responses: responseCount,
        responseRate,
        rewardGiven: Math.round(rewardGiven),
      },
      trend: Array.from(bucketMap.values()),
    };
  }

  async getSummary(businessId, { from, to } = {}) {
    const bId = this._toObjectId(businessId);
    const filter = { businessId: bId };
    if (from || to) {
      const { start, end } = this._resolveDateRange({ from, to, range: '30d' });
      filter.createdAt = { $gte: start, $lte: end };
    }

    const responses = await FeedbackResponse.find(filter)
      .select('sentiment normalizedRating questionResponses selectedCategories')
      .lean();

    const totalResponses = responses.length;
    let positiveCount = 0;
    let neutralCount = 0;
    let negativeCount = 0;

    const categoryBuckets = new Map();
    const addScore = (label, score) => {
      const key = String(label || '').trim();
      if (!key) return;
      const cur = categoryBuckets.get(key) || { sum: 0, count: 0 };
      cur.sum += Number(score) || 0;
      cur.count += 1;
      categoryBuckets.set(key, cur);
    };

    for (const r of responses) {
      if (r.sentiment === 'Positive') positiveCount += 1;
      else if (r.sentiment === 'Negative') negativeCount += 1;
      else neutralCount += 1;

      if (Array.isArray(r.questionResponses) && r.questionResponses.length > 0) {
        for (const q of r.questionResponses) {
          addScore(q.questionText || q.questionId, q.score);
        }
      }
      if (Array.isArray(r.selectedCategories) && r.selectedCategories.length > 0) {
        for (const c of r.selectedCategories) {
          addScore(c, r.normalizedRating);
        }
      }
    }

    const pct = (n) =>
      totalResponses > 0 ? Number(((n / totalResponses) * 100).toFixed(1)) : 0.0;

    const categoryRatings = Array.from(categoryBuckets.entries())
      .map(([name, val]) => ({
        name,
        averageRating: Number((val.sum / val.count).toFixed(1)),
        count: val.count,
      }))
      .sort((a, b) => b.averageRating - a.averageRating);

    return {
      totalResponses,
      positiveCount,
      neutralCount,
      negativeCount,
      positivePct: pct(positiveCount),
      neutralPct: pct(neutralCount),
      negativePct: pct(negativeCount),
      categoryRatings,
    };
  }

  async getResponses(
    businessId,
    { sentiment = 'all', search = '', page = 1, limit = 30 } = {}
  ) {
    const bId = this._toObjectId(businessId);
    const cleanSent = String(sentiment || 'all').toLowerCase();
    const filter = { businessId: bId };

    if (cleanSent === 'positive') filter.sentiment = 'Positive';
    else if (cleanSent === 'neutral') filter.sentiment = 'Neutral';
    else if (cleanSent === 'negative') filter.sentiment = 'Negative';

    if (search && String(search).trim()) {
      const rx = new RegExp(String(search).trim(), 'i');
      filter.$or = [{ customerName: rx }, { comment: rx }, { orderNumber: rx }];
    }

    const p = Math.max(1, Number(page) || 1);
    const l = Math.max(1, Math.min(100, Number(limit) || 30));

    const [items, countsAgg] = await Promise.all([
      FeedbackResponse.find(filter)
        .sort({ createdAt: -1 })
        .skip((p - 1) * l)
        .limit(l)
        .lean(),
      FeedbackResponse.aggregate([
        { $match: { businessId: bId } },
        { $group: { _id: '$sentiment', count: { $sum: 1 } } },
      ]),
    ]);

    const counts = { all: 0, positive: 0, neutral: 0, negative: 0 };
    for (const row of countsAgg) {
      const key = String(row._id || '').toLowerCase();
      if (key in counts) counts[key] = row.count;
      counts.all += row.count;
    }

    return {
      items,
      counts,
      page: p,
      limit: l,
    };
  }

  async generateAiReply(businessId, responseId) {
    const bId = this._toObjectId(businessId);
    const doc = await FeedbackResponse.findOne({
      _id: this._toObjectId(responseId),
      businessId: bId,
    });
    if (!doc) throw ApiError.notFound('Feedback response not found');

    const biz = await Business.findById(bId)
      .select('name profile.companyName')
      .lean();
    const restaurantName =
      biz?.profile?.companyName?.trim() || biz?.name?.trim() || 'our restaurant';

    const aiRes = await this._tryGeminiSentimentAndReply({
      restaurantName,
      customerName: doc.customerName,
      normalizedRating: doc.normalizedRating,
      comment: doc.comment,
      selectedCategories: doc.selectedCategories,
      couponCode: doc.rewardIssued?.couponCode || '',
    });

    const reply =
      aiRes?.suggestedReply ||
      this.buildSuggestedReplyDeterministic({
        customerName: doc.customerName,
        restaurantName,
        sentiment: doc.sentiment,
        comment: doc.comment,
        couponCode: doc.rewardIssued?.couponCode || '',
      });

    doc.aiSuggestedReply = reply;
    await doc.save();

    return { responseId: doc._id.toString(), suggestedReply: reply };
  }

  async saveMerchantReply(businessId, responseId, { replyText, sendWhatsapp = false } = {}) {
    const cleanReply = String(replyText || '').trim();
    if (!cleanReply) throw ApiError.badRequest('Reply text cannot be empty');

    const bId = this._toObjectId(businessId);
    const doc = await FeedbackResponse.findOne({
      _id: this._toObjectId(responseId),
      businessId: bId,
    });
    if (!doc) throw ApiError.notFound('Feedback response not found');

    doc.merchantReply = cleanReply;
    doc.repliedAt = new Date();
    await doc.save();

    let whatsappDispatched = false;
    if (sendWhatsapp && doc.customerPhone && whatsappService.isValidPhoneNumber(doc.customerPhone)) {
      try {
        const waCtx = await this.resolveWhatsAppChannelContext(bId, 'softcode_shared');
        const res = await whatsappService.sendChatMessage({
          to: doc.customerPhone,
          text: cleanReply,
          phoneNumberId: waCtx.phoneNumberId,
          accessToken: waCtx.accessToken,
        });
        whatsappDispatched = Boolean(res?.success);
      } catch (_) {}
    }

    return { response: doc.toObject(), whatsappDispatched };
  }

  _escapeCsvCell(val) {
    let str = String(val ?? '').replace(/\r?\n/g, ' ');
    if (/^[=+\-@]/.test(str)) {
      str = `'${str}`;
    }
    return `"${str.replace(/"/g, '""')}"`;
  }

  async exportFeedbackReportCsv(businessId) {
    const responses = await FeedbackResponse.find({
      businessId: this._toObjectId(businessId),
    })
      .sort({ createdAt: -1 })
      .lean();

    const headers = [
      'Date',
      'Order Number',
      'Customer Name',
      'Phone',
      'Rating',
      'Sentiment',
      'Categories',
      'Discovery Source',
      'Comment',
      'Feedback Coupon',
      'Google Review Claimed',
      'Reply',
    ];

    const rows = responses.map((r) => [
      new Date(r.createdAt).toISOString(),
      r.orderNumber || r.orderId || '',
      r.customerName || '',
      r.customerPhone || '',
      r.normalizedRating ?? '',
      r.sentiment || '',
      (r.selectedCategories || []).join(' | '),
      r.discoverySource || '',
      r.comment || '',
      r.rewardIssued?.couponCode || '',
      r.googleReviewClaimed ? 'Yes' : 'No',
      r.merchantReply || '',
    ]);

    const csvLines = [
      headers.map((h) => this._escapeCsvCell(h)).join(','),
      ...rows.map((row) => row.map((c) => this._escapeCsvCell(c)).join(',')),
    ];
    return `\uFEFF${csvLines.join('\n')}`;
  }
}

module.exports = new FeedbackService();
