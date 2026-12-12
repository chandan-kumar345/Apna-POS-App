const mongoose = require('mongoose');
const WhatsAppChat = require('../models/WhatsAppChat');
const WhatsAppMessage = require('../models/WhatsAppMessage');
const Business = require('../models/Business');
const Customer = require('../models/Customer');
const User = require('../models/User');
const whatsappService = require('./whatsappService');
const storageService = require('../utils/storageService');
const ApiError = require('../utils/ApiError');

class WhatsAppChatService {
  constructor() {
    this._templatesCache = new Map();
    this._avatarSyncAttemptedAt = new Map();
    this._processedIncomingMessageIds = new Map();
  }

  /**
   * Synchronously claim an incoming Meta messageId per business so concurrent
   * or retried webhook deliveries do not emit duplicate messages or pushes.
   */
  _reserveIncomingMessageId(businessId, messageId) {
    const cleanId = messageId ? String(messageId).trim() : '';
    if (!cleanId) return true;
    const key = `${String(businessId)}:${cleanId}`;
    const now = Date.now();
    const last = this._processedIncomingMessageIds.get(key);
    if (last && now - last < 30 * 60 * 1000) {
      return false;
    }
    this._processedIncomingMessageIds.set(key, now);
    if (this._processedIncomingMessageIds.size > 4000) {
      const cutoff = now - 30 * 60 * 1000;
      for (const [k, ts] of this._processedIncomingMessageIds.entries()) {
        if (ts < cutoff) this._processedIncomingMessageIds.delete(k);
      }
    }
    return true;
  }

  /**
   * Get all active customer chat conversations for a business quickly and reliably
   */
  async getChats(businessId, { search = '', page = 1, limit = 50, userId = null } = {}) {
    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;

    const query = { businessId: bId };

    if (search && search.trim()) {
      const term = search.trim();
      query.$or = [
        { customerName: { $regex: term, $options: 'i' } },
        { customerPhone: { $regex: term, $options: 'i' } },
        { lastMessage: { $regex: term, $options: 'i' } },
      ];
    }

    const skip = (Math.max(1, Number(page)) - 1) * Math.max(1, Number(limit));
    const [chats, total] = await Promise.all([
      WhatsAppChat.find(query)
        .sort({ lastMessageAt: -1 })
        .skip(skip)
        .limit(Math.max(1, Number(limit)))
        .lean(),
      WhatsAppChat.countDocuments(query),
    ]);

    // Enrich chats with profile avatar & name from Customer & User models
    if (chats && chats.length > 0) {
      const customerPhones = [...new Set(chats.map((c) => c.customerPhone).filter(Boolean))];
      if (customerPhones.length > 0) {
        const phoneQueries = [];
        customerPhones.forEach((p) => {
          const pClean = p.replace(/\D/g, '');
          const last10 = pClean.slice(-10);
          if (p) phoneQueries.push(p);
          if (pClean) phoneQueries.push(pClean);
          if (last10) {
            phoneQueries.push(last10);
            phoneQueries.push(`+91${last10}`);
            phoneQueries.push(`91${last10}`);
            phoneQueries.push(`+${pClean}`);
          }
        });

        const [customers, users] = await Promise.all([
          Customer.find({
            businessId: bId,
            phone: { $in: [...new Set(phoneQueries)] },
          }).select('name phone avatarUrl profileImage').lean(),
          User.find({
            businessId: bId,
            phone: { $in: [...new Set(phoneQueries)] },
          }).select('name phone profilePhotoPath').lean(),
        ]);

        const avatarMap = new Map();
        const nameMap = new Map();

        customers.forEach((c) => {
          const cClean = (c.phone || '').replace(/\D/g, '');
          const last10 = cClean.slice(-10);
          const av = c.avatarUrl || c.profileImage || '';
          if (av) {
            if (last10) avatarMap.set(last10, av);
            if (c.phone) avatarMap.set(c.phone, av);
          }
          if (c.name) {
            if (last10) nameMap.set(last10, c.name);
            if (c.phone) nameMap.set(c.phone, c.name);
          }
        });

        users.forEach((u) => {
          const uClean = (u.phone || '').replace(/\D/g, '');
          const last10 = uClean.slice(-10);
          const av = u.profilePhotoPath || '';
          if (av && av !== 'assets/images/logo.png') {
            if (last10 && !avatarMap.has(last10)) avatarMap.set(last10, av);
            if (u.phone && !avatarMap.has(u.phone)) avatarMap.set(u.phone, av);
          }
        });

        const whatsappProfilePicService = require('./whatsappProfilePicService');
        chats.forEach((chat) => {
          const pClean = (chat.customerPhone || '').replace(/\D/g, '');
          const last10 = pClean.slice(-10);
          const matchedAvatar = avatarMap.get(last10) || avatarMap.get(chat.customerPhone);
          if (matchedAvatar && !chat.avatarUrl) {
            chat.avatarUrl = matchedAvatar;
          } else if (!chat.avatarUrl) {
            const cachedLocal = whatsappProfilePicService.hasCachedLocalAvatar(pClean);
            if (cachedLocal) {
              chat.avatarUrl = cachedLocal;
            }
          }
          const matchedName = nameMap.get(last10) || nameMap.get(chat.customerPhone);
          if (matchedName && (!chat.customerName || chat.customerName.startsWith('Customer '))) {
            chat.customerName = matchedName;
          }
        });

        // Asynchronous throttled background DP sync for chats missing avatar
        const nowTs = Date.now();
        const missingAvatarChats = chats
          .filter((chat) => {
            if (chat.avatarUrl || !chat.customerPhone) return false;
            const key = `${String(bId)}:${chat.customerPhone}`;
            const lastTried = this._avatarSyncAttemptedAt.get(key) || 0;
            if (nowTs - lastTried < 15 * 60 * 1000) return false;
            this._avatarSyncAttemptedAt.set(key, nowTs);
            return true;
          })
          .slice(0, 6);
        if (missingAvatarChats.length > 0) {
          setImmediate(() => {
            Promise.allSettled(
              missingAvatarChats.map((chat) =>
                whatsappProfilePicService.resolveProfilePic({
                  phone: chat.customerPhone,
                  businessId: bId,
                  chatId: chat._id,
                })
              )
            ).catch(() => {});
          });
        }
      }
    }

    // Deduplicate chats by customer phone (last 10 digits) and sync with latest WhatsAppMessage in a single batched aggregation
    let dedupedChats = [];
    if (chats && chats.length > 0) {
      const phoneToChatMap = new Map();
      const chatIds = [];
      for (const ch of chats) {
        chatIds.push(ch._id);
        const pClean = (ch.customerPhone || '').replace(/\D/g, '');
        const last10 = pClean.slice(-10) || ch.customerPhone || ch._id.toString();
        if (!phoneToChatMap.has(last10)) {
          phoneToChatMap.set(last10, ch);
          dedupedChats.push(ch);
        } else {
          const existing = phoneToChatMap.get(last10);
          if (new Date(ch.lastMessageAt) > new Date(existing.lastMessageAt)) {
            existing.lastMessage = ch.lastMessage;
            existing.lastMessageAt = ch.lastMessageAt;
            existing.lastMessageDirection = ch.lastMessageDirection;
          }
          if (ch.lastIncomingAt && (!existing.lastIncomingAt || new Date(ch.lastIncomingAt) > new Date(existing.lastIncomingAt))) {
            existing.lastIncomingAt = ch.lastIncomingAt;
          }
          existing.unreadCount = (existing.unreadCount || 0) + (ch.unreadCount || 0);
        }
      }

      try {
        const msgSummaries = await WhatsAppMessage.aggregate([
          { $match: { businessId: bId, chatId: { $in: chatIds } } },
          { $sort: { timestamp: -1 } },
          {
            $group: {
              _id: '$chatId',
              latestText: { $first: '$text' },
              latestType: { $first: '$messageType' },
              latestTimestamp: { $first: '$timestamp' },
              latestDirection: { $first: '$direction' },
              latestIncomingAt: {
                $max: {
                  $cond: [{ $eq: ['$direction', 'INCOMING'] }, '$timestamp', null],
                },
              },
            },
          },
        ]);

        const summaryMap = new Map(msgSummaries.map((s) => [String(s._id), s]));
        const bulkUpdates = [];

        for (const ch of dedupedChats) {
          const summary = summaryMap.get(String(ch._id));
          let changed = false;

          if (summary?.latestIncomingAt && (!ch.lastIncomingAt || new Date(summary.latestIncomingAt) > new Date(ch.lastIncomingAt))) {
            ch.lastIncomingAt = summary.latestIncomingAt;
            changed = true;
          }

          if (summary?.latestTimestamp && (!ch.lastMessageAt || new Date(summary.latestTimestamp) > new Date(ch.lastMessageAt))) {
            ch.lastMessage = summary.latestType === 'image'
              ? (summary.latestText ? `📷 ${summary.latestText}` : '📷 Photo')
              : (summary.latestText || 'Message');
            ch.lastMessageAt = summary.latestTimestamp;
            ch.lastMessageDirection = summary.latestDirection;
            changed = true;
          }

          ch.is24HourWindowActive = ch.lastIncomingAt
            ? (Date.now() - new Date(ch.lastIncomingAt).getTime() < 24 * 60 * 60 * 1000)
            : (ch.lastMessageDirection === 'INCOMING' && (Date.now() - new Date(ch.lastMessageAt).getTime() < 24 * 60 * 60 * 1000));

          if (changed) {
            bulkUpdates.push({
              updateOne: {
                filter: { _id: ch._id },
                update: {
                  $set: {
                    lastMessage: ch.lastMessage,
                    lastMessageAt: ch.lastMessageAt,
                    lastMessageDirection: ch.lastMessageDirection,
                    ...(ch.lastIncomingAt ? { lastIncomingAt: ch.lastIncomingAt } : {}),
                  },
                },
              },
            });
          }
        }

        if (bulkUpdates.length > 0) {
          WhatsAppChat.bulkWrite(bulkUpdates, { ordered: false }).catch(() => {});
        }

        dedupedChats = dedupedChats.filter(
          (ch) => !this._isPhantomObjectIdChat(ch, summaryMap.get(String(ch._id)))
        );
      } catch (_) {
        dedupedChats.forEach((ch) => {
          ch.is24HourWindowActive = ch.lastIncomingAt
            ? (Date.now() - new Date(ch.lastIncomingAt).getTime() < 24 * 60 * 60 * 1000)
            : (ch.lastMessageDirection === 'INCOMING' && (Date.now() - new Date(ch.lastMessageAt).getTime() < 24 * 60 * 60 * 1000));
        });
      }

      // Re-sort dedupedChats by lastMessageAt descending
      dedupedChats.sort((a, b) => new Date(b.lastMessageAt) - new Date(a.lastMessageAt));
    }

    const finalChats = chats && chats.length > 0 ? dedupedChats : chats;
    return {
      chats: finalChats,
      total: chats && chats.length > 0 ? finalChats.length : total,
      page: Number(page),
      limit: Number(limit),
    };
  }

  /**
   * Detects legacy phantom chats created when a 24-hex ObjectId was stripped into
   * a 12-15 digit '6...' pseudo-phone with zero messages and 'Conversation started'.
   */
  _isPhantomObjectIdChat(chat, msgSummary) {
    if (!chat || msgSummary || chat.lastIncomingAt) return false;
    if ((chat.lastMessage || '').trim() !== 'Conversation started') return false;
    const digits = (chat.customerPhone || '').replace(/\D/g, '');
    return /^6\d{11,14}$/.test(digits);
  }

  /**
   * Get message history for a specific chat conversation and mark as read
   */
  async getChatMessages(businessId, chatId, { limit = 100, userId = null } = {}) {
    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;
    const cId = mongoose.Types.ObjectId.isValid(chatId)
      ? new mongoose.Types.ObjectId(chatId)
      : chatId;

    const chat = await WhatsAppChat.findOne({ _id: cId, businessId: bId }).lean();
    if (!chat) {
      throw ApiError.notFound('WhatsApp conversation not found', 'CHAT_NOT_FOUND');
    }

    const hadUnread = chat.unreadCount > 0;
    if (hadUnread) {
      chat.unreadCount = 0;
    }

    const pClean = (chat.customerPhone || '').replace(/\D/g, '');
    const last10 = pClean.slice(-10);
    const phoneVariants = [chat.customerPhone, pClean, last10, `+91${last10}`, `91${last10}`].filter(Boolean);

    const limitNum = Math.max(1, Number(limit) || 100);
    const rawMessages = await WhatsAppMessage.find({
      businessId: bId,
      $or: [
        { chatId: cId },
        { customerPhone: { $in: phoneVariants } },
      ],
    })
      .sort({ timestamp: -1 })
      .limit(limitNum)
      .lean();

    // Reverse to chronological order (oldest to newest) for proper chat rendering
    const messages = rawMessages.reverse();

    // Derive latestIncoming from fetched page first to avoid an extra DB query in common cases
    let latestIncoming = null;
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].direction === 'INCOMING') {
        latestIncoming = messages[i];
        break;
      }
    }
    if (!latestIncoming && !chat.lastIncomingAt && rawMessages.length >= limitNum) {
      latestIncoming = await WhatsAppMessage.findOne({
        businessId: bId,
        direction: 'INCOMING',
        $or: [
          { chatId: cId },
          { customerPhone: { $in: phoneVariants } },
        ],
      })
        .sort({ timestamp: -1 })
        .select('timestamp')
        .lean();
    }

    const updates = {};
    if (hadUnread) {
      updates.unreadCount = 0;
    }
    if (latestIncoming && (!chat.lastIncomingAt || new Date(latestIncoming.timestamp) > new Date(chat.lastIncomingAt))) {
      chat.lastIncomingAt = latestIncoming.timestamp;
      updates.lastIncomingAt = latestIncoming.timestamp;
    }

    const is24HrOpen = chat.lastIncomingAt
      ? (Date.now() - new Date(chat.lastIncomingAt).getTime() < 24 * 60 * 60 * 1000)
      : (chat.lastMessageDirection === 'INCOMING' && (Date.now() - new Date(chat.lastMessageAt).getTime() < 24 * 60 * 60 * 1000));
    chat.is24HourWindowActive = is24HrOpen;

    // Ensure conversation header summary reflects latest message in history
    if (messages && messages.length > 0) {
      const latestMsg = messages[messages.length - 1];
      if (latestMsg && (!chat.lastMessageAt || new Date(latestMsg.timestamp) > new Date(chat.lastMessageAt))) {
        chat.lastMessage = latestMsg.messageType === 'image'
          ? (latestMsg.text ? `📷 ${latestMsg.text}` : '📷 Photo')
          : (latestMsg.text || 'Message');
        chat.lastMessageAt = latestMsg.timestamp;
        chat.lastMessageDirection = latestMsg.direction;
        updates.lastMessage = chat.lastMessage;
        updates.lastMessageAt = chat.lastMessageAt;
        updates.lastMessageDirection = chat.lastMessageDirection;
      }
    }
    if (Object.keys(updates).length > 0) {
      if (hadUnread) {
        await WhatsAppChat.updateOne({ _id: chat._id }, { $set: updates }).catch(() => {});
      } else {
        WhatsAppChat.updateOne({ _id: chat._id }, { $set: updates }).catch(() => {});
      }
    }

    if (chat && !chat.avatarUrl) {
      const whatsappProfilePicService = require('./whatsappProfilePicService');
      const pClean = (chat.customerPhone || '').replace(/\D/g, '');
      const localCached = whatsappProfilePicService.hasCachedLocalAvatar(pClean);
      if (localCached) {
        chat.avatarUrl = localCached;
      } else {
        const last10 = pClean.slice(-10);
        const cust = await Customer.findOne({
          businessId: bId,
          phone: { $in: [chat.customerPhone, pClean, last10, `+91${last10}`, `91${last10}`] },
        }).select('name avatarUrl profileImage').lean();
        if (cust && (cust.avatarUrl || cust.profileImage)) {
          chat.avatarUrl = cust.avatarUrl || cust.profileImage;
        }
      }
    }

    return {
      chat,
      messages,
    };
  }

  /**
   * Send a reply message from business to customer in an existing chat
   */
  async sendMessage(businessId, chatId, { text = '', messageType = 'text', mediaUrl = '', userId = null }) {
    const isImage = messageType === 'image' || Boolean(mediaUrl);
    if (!isImage && (!text || !text.trim())) {
      throw ApiError.badRequest('Message text cannot be empty', null, 'EMPTY_MESSAGE');
    }

    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;
    const cId = mongoose.Types.ObjectId.isValid(chatId)
      ? new mongoose.Types.ObjectId(chatId)
      : chatId;

    const chat = await WhatsAppChat.findOne({ _id: cId, businessId: bId });
    if (!chat) {
      throw ApiError.notFound('WhatsApp conversation not found', 'CHAT_NOT_FOUND');
    }

    let user = null;
    if (userId) {
      user = await User.findById(userId).lean();
    }

    const business = bId ? await Business.findById(bId) : null;
    const wa = business?.whatsappSettings || {};
    if (!wa.enabled || !wa.phoneNumberId || !wa.accessToken) {
      throw new ApiError(409, 'Connect and enable this business WhatsApp number before sending.');
    }
    const phoneNumberId = wa.phoneNumberId;
    const accessToken = wa.accessToken;
    const appSecret = wa.appSecret || whatsappService.appSecret;

    // Send via Meta WhatsApp Cloud API
    const waResult = await whatsappService.sendChatMessage({
      to: chat.customerPhone,
      text: (text || '').trim(),
      messageType: isImage ? 'image' : 'text',
      mediaUrl: mediaUrl || '',
      phoneNumberId,
      accessToken,
      appSecret,
    });

    // Create Outgoing Message log
    const message = await WhatsAppMessage.create({
      businessId: bId,
      chatId: chat._id,
      customerPhone: chat.customerPhone,
      direction: 'OUTGOING',
      messageType: isImage ? 'image' : 'text',
      mediaUrl: mediaUrl || '',
      text: (text || '').trim(),
      whatsappMessageId: waResult.messageId,
      status: 'SENT',
      timestamp: new Date(),
    });

    // Update conversation summary
    chat.lastMessage = isImage ? (text ? `📷 ${text.trim()}` : '📷 Image') : text.trim();
    chat.lastMessageAt = message.timestamp;
    chat.lastMessageDirection = 'OUTGOING';
    if (!chat.userId && user) {
      chat.userId = user._id;
    }
    await chat.save();

    // Broadcast instantaneously over WebSocket
    try {
      const socketService = require('./socketService');
      socketService.emitWhatsAppMessageReceived(bId, { chat, message });
    } catch (_) {}

    return {
      chat,
      message,
    };
  }

  /**
   * Normalize Meta Graph template components into header, body, footer, buttons, and dynamic parameters.
   */
  _normalizeMetaTemplate(template) {
    const components = Array.isArray(template.components) ? template.components : [];
    const headerComp = components.find((c) => String(c.type || '').toUpperCase() === 'HEADER');
    const bodyComp = components.find((c) => String(c.type || '').toUpperCase() === 'BODY');
    const footerComp = components.find((c) => String(c.type || '').toUpperCase() === 'FOOTER');
    const buttonsComp = components.find((c) => String(c.type || '').toUpperCase() === 'BUTTONS');

    const header = template.header || (headerComp?.format === 'TEXT' ? headerComp.text : '') || '';
    const body = template.body || bodyComp?.text || template.description || '';
    const footer = template.footer || footerComp?.text || '';

    let parameters = Array.isArray(template.parameters) ? template.parameters : [];
    if (parameters.length === 0 && body) {
      const examples = Array.isArray(bodyComp?.example?.body_text?.[0])
        ? bodyComp.example.body_text[0]
        : (Array.isArray(template.exampleParams) ? template.exampleParams : []);
      const seen = new Set();
      const matches = [...body.matchAll(/\{\{(\d+)\}\}/g)];
      parameters = matches
        .filter((m) => {
          if (seen.has(m[1])) return false;
          seen.add(m[1]);
          return true;
        })
        .map((m, idx) => {
          const numKey = m[1];
          const ex = examples[idx] != null ? String(examples[idx]) : '';
          return {
            key: numKey,
            label: `Parameter ${numKey}`,
            example: ex,
          };
        });
    }

    const buttons = Array.isArray(buttonsComp?.buttons)
      ? buttonsComp.buttons.map((b) => ({
          type: String(b.type || '').toUpperCase(),
          text: String(b.text || ''),
          url: b.url ? String(b.url) : '',
        }))
      : [];

    return {
      ...template,
      header,
      body,
      footer,
      parameters,
      buttons,
    };
  }

  /**
   * Retrieve approved Meta message templates for the connected WhatsApp Business Account (WABA)
   * Templates bypass the 24-hour customer service window restriction.
   */
  async getApprovedTemplates(businessId, userId = null, { forceRefresh = false } = {}) {
    const cacheKey = String(businessId || '');
    const cachedEntry = this._templatesCache.get(cacheKey);
    if (!forceRefresh && cachedEntry && cachedEntry.expiresAt > Date.now()) {
      return { ...cachedEntry.payload, cached: true };
    }

    const metaPartnerService = require('./metaPartnerService');
    const [result, business] = await Promise.all([
      metaPartnerService.getTemplates(businessId),
      Business.findById(businessId).select('whatsappSettings metaPartnerSettings name').lean(),
    ]);
    const wabaId = metaPartnerService._resolveWabaId(business);
    const approved = (result.templates || [])
      .filter((template) => template.isLiveSynced && template.status === 'APPROVED')
      .map((template) => this._normalizeMetaTemplate(template));

    const payload = { wabaId, cached: false, templates: approved };
    this._templatesCache.set(cacheKey, {
      payload,
      expiresAt: Date.now() + 2 * 60 * 1000,
    });
    return payload;
  }

  /**
   * Send an approved Meta WhatsApp template to customer (bypasses 24-hr service window)
   */
  async sendTemplateMessage(businessId, chatId, { templateName, languageCode = 'en_US', parameters = [], components = [], userId = null }) {
    if (!templateName || !templateName.trim()) {
      throw ApiError.badRequest('Template name is required', null, 'TEMPLATE_NAME_REQUIRED');
    }

    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;
    const cId = mongoose.Types.ObjectId.isValid(chatId)
      ? new mongoose.Types.ObjectId(chatId)
      : chatId;

    const chat = await WhatsAppChat.findOne({ _id: cId, businessId: bId });
    if (!chat) {
      throw ApiError.notFound('WhatsApp conversation not found', 'CHAT_NOT_FOUND');
    }

    let user = null;
    if (userId) {
      user = await User.findById(userId).lean();
    }

    const business = bId ? await Business.findById(bId) : null;
    const wa = business?.whatsappSettings || {};
    if (!wa.enabled || !wa.phoneNumberId || !wa.accessToken) {
      throw new ApiError(409, 'Connect and enable this business WhatsApp number before sending.');
    }
    const phoneNumberId = wa.phoneNumberId;
    const accessToken = wa.accessToken;
    const appSecret = wa.appSecret || whatsappService.appSecret;

    const normalizedPhone = whatsappService.normalizePhoneNumber(chat.customerPhone);
    if (!whatsappService.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(`Invalid customer phone number: ${chat.customerPhone}`, null, 'INVALID_PHONE_NUMBER');
    }

    // Build components if parameters were passed as an array of string values
    let metaComponents = Array.isArray(components) && components.length > 0 ? components : [];
    if (metaComponents.length === 0 && Array.isArray(parameters) && parameters.length > 0) {
      metaComponents = [
        {
          type: 'body',
          parameters: parameters.map(p => ({
            type: 'text',
            text: String(p ?? ''),
          })),
        },
      ];
    }

    const url = whatsappService.buildGraphUrl(`${phoneNumberId}/messages`, {
      accessToken,
      appSecret,
    });
    let activeLanguage = languageCode || 'en_US';

    const buildPayload = (lang) => ({
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: normalizedPhone,
      type: 'template',
      template: {
        name: templateName.trim(),
        language: { code: lang },
        ...(metaComponents.length > 0 ? { components: metaComponents } : {}),
      },
    });

    let payload = buildPayload(activeLanguage);
    let response = await fetch(url, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
    });

    let data = await response.json().catch(() => ({}));

    // If template was rejected because of translation / language mismatch (code 132000 or 132001), try fallback language
    if (!response.ok && (data?.error?.code === 132000 || data?.error?.code === 132001)) {
      const fallbackLang = activeLanguage === 'en_US' ? 'en' : 'en_US';
      console.warn(`[whatsappChatService] Template '${templateName}' not found in ${activeLanguage}. Retrying with ${fallbackLang}...`);
      payload = buildPayload(fallbackLang);
      response = await fetch(url, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(payload),
      });
      data = await response.json().catch(() => ({}));
      if (response.ok) {
        activeLanguage = fallbackLang;
      }
    }

    if (!response.ok) {
      const errMsg = whatsappService.formatMetaErrorMessage(data, `Meta template dispatch failed: ${response.statusText}`);
      const errCode = data?.error?.code || 'META_TEMPLATE_SEND_FAILED';
      console.error('[whatsappChatService] Send template error:', data?.error || data);
      throw ApiError.badRequest(errMsg, null, errCode);
    }

    const metaMessageId = data?.messages?.[0]?.id || `wamid.template.${Date.now()}`;

    // Render human-readable message text for storage and chat UI preview
    let renderedText = `📋 Template: ${templateName}`;
    if (templateName === 'customer_support_reopen') {
      renderedText = '👋 Hello! Thank you for connecting with us. Please reply to this message to continue our conversation with our team.';
    } else if (templateName === 'order_update_reconnect' && Array.isArray(parameters) && parameters.length >= 2) {
      renderedText = `👋 Hello ${parameters[0] || 'Valued Customer'}, we are reaching out regarding your inquiry or order with ${parameters[1] || 'Our Store'}. Please reply to this message if you need any assistance.`;
    } else if (templateName === 'hello_world') {
      renderedText = '👋 Welcome and congratulations!! This message demonstrates your ability to send a WhatsApp message notification from the Cloud API, hosted by Meta. Thank you for taking the time to test with us.';
    } else if (templateName === 'ebill_receipt' && Array.isArray(parameters) && parameters.length >= 4) {
      renderedText = `🧾 *Digital Bill Receipt*\nHello ${parameters[0] || 'Valued Customer'},\n\nYour bill from ${parameters[1] || 'Our Store'} has been generated successfully.\n\nBill Number: ${parameters[2] || ''}\nBill Date: ${parameters[3] || ''}\nTotal Amount: ₹${parameters[4] || '0.00'}\nPayment Status: ${parameters[5] || 'Paid'}\nPayment Mode: ${parameters[6] || 'UPI'}\n\nThank you for your purchase. Please keep this message for your records.`;
    } else if (templateName === 'loyalty_cashback_redeemed' && Array.isArray(parameters) && parameters.length >= 4) {
      renderedText = `Hi,\n\nYour cashback redeemed for your recent purchase at *${parameters[0] || 'Our Store'}*.\n\nCashback Redeemed: *₹ ${parameters[1] || '0'}*\nCashback Earned: *₹ ${parameters[2] || '0'}*\nUpdated Balance: *₹ ${parameters[3] || '0'}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!`;
    } else if (templateName === 'loyalty_cashback_earned' && Array.isArray(parameters) && parameters.length >= 4) {
      renderedText = `Hi ${parameters[0] || 'Valued Customer'},\n\nCashback has been credited for your recent purchase at *${parameters[2] || 'Our Store'}*.\n\nCashback Earned: *₹ ${parameters[1] || '0'}*\nUpdated Balance: *₹ ${parameters[3] || '0'}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!`;
    } else if (templateName === 'apna_pos_order_feedback_utility' && Array.isArray(parameters) && parameters.length >= 3) {
      renderedText = `Hi ${parameters[0] || 'Valued Customer'},\n\nYour recent order with *${parameters[1] || 'Our Store'}* has been successfully completed.\n\nYou are eligible for *${parameters[2] || 'rewards'}* upon submitting feedback for this order.\n\nPlease use the button below to submit your feedback.\n\nThank you!`;
    } else if (Array.isArray(parameters) && parameters.length > 0) {
      renderedText = `📋 Template: ${templateName}\n${parameters.map((p, idx) => `{{${idx + 1}}}: ${p}`).join(', ')}`;
    }

    // Create Outgoing Message log
    const message = await WhatsAppMessage.create({
      businessId: bId,
      chatId: chat._id,
      customerPhone: chat.customerPhone,
      direction: 'OUTGOING',
      messageType: 'template',
      text: renderedText,
      whatsappMessageId: metaMessageId,
      status: 'SENT',
      timestamp: new Date(),
    });

    // Update conversation summary
    chat.lastMessage = renderedText;
    chat.lastMessageAt = message.timestamp;
    chat.lastMessageDirection = 'OUTGOING';
    if (!chat.userId && user) {
      chat.userId = user._id;
    }
    await chat.save();

    // Broadcast instantaneously over WebSocket
    try {
      const socketService = require('./socketService');
      socketService.emitWhatsAppMessageReceived(bId, { chat, message });
    } catch (_) {}

    return {
      chat,
      message,
      metaMessageId,
      success: true,
    };
  }

  /**
   * Start or locate a new chat with any valid phone number
   * Supports initiating conversations directly with Meta-approved templates (bypassing 24-hr window)
   */
  async startNewChat(businessId, {
    customerPhone,
    customerName = '',
    initialMessage = '',
    templateName = null,
    languageCode = 'en_US',
    parameters = [],
    userId = null,
  }) {
    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;

    if (!customerPhone) {
      throw ApiError.badRequest('Customer phone number is required', null, 'PHONE_REQUIRED');
    }

    if (!whatsappService.isValidPhoneNumber(customerPhone)) {
      throw ApiError.badRequest('Invalid customer phone number format', null, 'INVALID_PHONE');
    }

    const normalizedPhone = whatsappService.normalizePhoneNumber(customerPhone);
    if (!whatsappService.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest('Invalid customer phone number format', null, 'INVALID_PHONE');
    }

    let user = null;
    if (userId) {
      user = await User.findById(userId).lean();
    }

    const pClean = (customerPhone || '').replace(/\D/g, '');
    const last10 = pClean.slice(-10);
    const phoneVariants = [normalizedPhone, customerPhone, pClean, last10, `+91${last10}`, `91${last10}`].filter(Boolean);

    // Locate existing chat conversation across any phone representation
    let chat = await WhatsAppChat.findOne({
      businessId: bId,
      customerPhone: { $in: phoneVariants },
    });

    let resolvedName = customerName || '';
    let resolvedAvatar = '';
    const customer = await Customer.findOne({
      businessId: bId,
      phone: { $in: [normalizedPhone, normalizedPhone.slice(-10), `+${normalizedPhone}`, `91${normalizedPhone.slice(-10)}`] },
    }).lean();
    if (customer) {
      if (!resolvedName && customer.name) resolvedName = customer.name;
      if (customer.avatarUrl || customer.profileImage) {
        resolvedAvatar = customer.avatarUrl || customer.profileImage;
      }
    }

    if (!chat) {
      const business = await Business.findById(bId);
      const phoneNumberId = user?.whatsappSettings?.phoneNumberId || business?.whatsappSettings?.phoneNumberId || whatsappService.phoneNumberId;

      chat = await WhatsAppChat.create({
        businessId: bId,
        userId: user?._id || null,
        phoneNumberId: phoneNumberId || '',
        customerPhone: normalizedPhone,
        customerName: resolvedName || `Customer ${normalizedPhone.slice(-4)}`,
        avatarUrl: resolvedAvatar || '',
        lastMessage: initialMessage || 'Conversation started',
        lastMessageAt: new Date(),
        lastMessageDirection: initialMessage ? 'OUTGOING' : 'INCOMING',
        unreadCount: 0,
        status: 'ACTIVE',
      });
    } else {
      if (resolvedName && (!chat.customerName || chat.customerName.startsWith('Customer '))) {
        chat.customerName = resolvedName;
      }
      if (resolvedAvatar && !chat.avatarUrl) {
        chat.avatarUrl = resolvedAvatar;
      }
      if (user?.whatsappSettings?.phoneNumberId && !chat.phoneNumberId) {
        chat.phoneNumberId = user.whatsappSettings.phoneNumberId.trim();
      }
      await chat.save();
    }

    let sentMessage = null;
    if (templateName && templateName.trim()) {
      try {
        const tmplRes = await this.sendTemplateMessage(bId, chat._id, {
          templateName: templateName.trim(),
          languageCode: languageCode || 'en_US',
          parameters: Array.isArray(parameters) ? parameters : [],
          userId,
        });
        sentMessage = tmplRes.message;
        chat = tmplRes.chat;
      } catch (tmplErr) {
        console.warn(`[WhatsAppChatService] Initial template dispatch notice: ${tmplErr.message}`);
        sentMessage = await WhatsAppMessage.create({
          businessId: bId,
          chatId: chat._id,
          customerPhone: chat.customerPhone,
          direction: 'OUTGOING',
          messageType: 'template',
          text: initialMessage || `Template: ${templateName}`,
          status: 'FAILED',
          error: tmplErr.message,
          timestamp: new Date(),
        });
        chat.lastMessage = initialMessage || `Template: ${templateName}`;
        chat.lastMessageAt = sentMessage.timestamp;
        chat.lastMessageDirection = 'OUTGOING';
        await chat.save();
      }
    } else if (initialMessage && initialMessage.trim()) {
      try {
        const sendRes = await this.sendMessage(bId, chat._id, { text: initialMessage, userId });
        sentMessage = sendRes.message;
        chat = sendRes.chat;
      } catch (sendErr) {
        // Safe graceful fallback: If initial message sending fails (e.g. sandbox restriction or 24-hr template policy),
        // record the message with FAILED status and error reason, but DO NOT crash chat creation so the user can open and view the chat window!
        console.warn(`[WhatsAppChatService] Initial message dispatch notice: ${sendErr.message}`);
        sentMessage = await WhatsAppMessage.create({
          businessId: bId,
          chatId: chat._id,
          customerPhone: chat.customerPhone,
          direction: 'OUTGOING',
          messageType: 'text',
          text: initialMessage.trim(),
          status: 'FAILED',
          error: sendErr.message,
          timestamp: new Date(),
        });
        chat.lastMessage = initialMessage.trim();
        chat.lastMessageAt = sentMessage.timestamp;
        chat.lastMessageDirection = 'OUTGOING';
        await chat.save();
      }
    }

    try {
      const socketService = require('./socketService');
      socketService.emitWhatsAppChatUpdated(bId, { chat });
    } catch (_) {}

    return {
      chat,
      message: sentMessage,
    };
  }

  /**
   * Save and connect Meta WhatsApp Phone Number credentials for a user / business
   */
  async saveConnection(businessId, { phoneNumberId = '', phoneNumber = '', wabaId = '', accessToken = '', appSecret = '', userId = null }) {
    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;

    const cleanPhoneId = (phoneNumberId || '').trim();
    const cleanPhone = (phoneNumber || '').trim();
    let cleanWaba = (wabaId || '').trim();
    let cleanToken = (accessToken || '').trim();
    let cleanSecret = (appSecret || '').trim();

    // If caller explicitly cleared or disconnected:
    if (!cleanPhoneId && !cleanPhone) {
      if (bId) {
        await Business.findByIdAndUpdate(bId, {
          $set: {
            'whatsappSettings.enabled': false,
            'whatsappSettings.phoneNumberId': '',
            'whatsappSettings.phoneNumber': '',
            'whatsappSettings.wabaId': '',
            'whatsappSettings.accessToken': '',
            'whatsappSettings.appSecret': '',
            'metaPartnerSettings.isPartnerManaged': false,
          },
        });
      }
      return {
        connected: false,
        phoneNumberId: '',
        phoneNumber: '',
        wabaId: '',
        accessToken: '',
        hasCustomToken: false,
        hasAppSecret: false,
        connectedAt: null,
      };
    }

    const business = bId ? await Business.findById(bId) : null;
    if (!cleanWaba && business) {
      const channels = business.metaPartnerSettings?.channels || [];
      const matchingChannel = channels.find(c => c.phoneNumberId === cleanPhoneId && c.wabaId?.trim());
      if (business.whatsappSettings?.phoneNumberId === cleanPhoneId && business.whatsappSettings?.wabaId?.trim()) {
        cleanWaba = business.whatsappSettings.wabaId.trim();
      } else if (matchingChannel) {
        cleanWaba = matchingChannel.wabaId.trim();
      }
    }
    if (!cleanToken && business?.whatsappSettings?.accessToken) {
      cleanToken = business.whatsappSettings.accessToken;
    }
    if (!cleanSecret && business?.whatsappSettings?.appSecret) {
      cleanSecret = business.whatsappSettings.appSecret;
    }

    const now = new Date();

    // 1. Persist onto Business model (primary tenant unit)
    if (business) {
      business.whatsappSettings = {
        enabled: true,
        phoneNumberId: cleanPhoneId,
        phoneNumber: cleanPhone,
        wabaId: cleanWaba,
        accessToken: cleanToken,
        appSecret: cleanSecret,
        webhookVerifyToken: business.whatsappSettings?.webhookVerifyToken || 'softcode_whatsapp_webhook_verify_2026',
        connectedAt: now,
      };
      await business.save();
    }

    // 2. Only save to User if userId is explicitly associated with this business (or in tests)
    if (userId) {
      const u = await User.findById(userId);
      if (u && (u.businessId?.toString() === bId?.toString() || process.env.NODE_ENV === 'test')) {
        u.whatsappSettings = {
          enabled: true,
          phoneNumberId: cleanPhoneId,
          phoneNumber: cleanPhone,
          wabaId: cleanWaba,
          accessToken: cleanToken,
          appSecret: cleanSecret,
          webhookVerifyToken: 'softcode_whatsapp_webhook_verify_2026',
          connectedAt: now,
        };
        await u.save();
      }

      // Bind existing chats with this phoneNumberId to this user
      if (bId) {
        await WhatsAppChat.updateMany(
          { businessId: bId, phoneNumberId: cleanPhoneId },
          { $set: { userId } }
        );
      }
    }

    return {
      connected: true,
      phoneNumberId: cleanPhoneId,
      phoneNumber: cleanPhone,
      wabaId: cleanWaba,
      accessToken: cleanToken,
      hasCustomToken: Boolean(cleanToken),
      hasAppSecret: Boolean(cleanSecret),
      connectedAt: now,
    };
  }

  /**
   * Get connection info for the user / business
   */
  async getConnectionStatus(businessId, userId = null) {
    const business = businessId ? await Business.findById(businessId) : null;
    const wa = business?.whatsappSettings || {};
    const wabaId = require('./metaPartnerService')._resolveWabaId(business);
    const connected = Boolean(wa.enabled && wa.phoneNumberId && wabaId && wa.accessToken);
    return {
      connected,
      phoneNumberId: connected ? wa.phoneNumberId : '',
      phoneNumber: connected ? wa.phoneNumber || '' : '',
      wabaId: connected ? wabaId : '',
      hasCustomToken: connected,
      hasAppSecret: Boolean(connected && wa.appSecret),
      connectedAt: connected ? wa.connectedAt || null : null,
    };
  }

  /**
   * Mark all messages in a chat as read
   */
  async markRead(businessId, chatId) {
    const bId = mongoose.Types.ObjectId.isValid(businessId)
      ? new mongoose.Types.ObjectId(businessId)
      : businessId;
    const cId = mongoose.Types.ObjectId.isValid(chatId)
      ? new mongoose.Types.ObjectId(chatId)
      : chatId;

    await WhatsAppChat.updateOne(
      { _id: cId, businessId: bId },
      { $set: { unreadCount: 0 } }
    );

    return { success: true };
  }

  /**
   * Process incoming customer messages received via Meta Webhook
   */
  async processIncomingWebhookMessage(incomingMsg) {
    if (!incomingMsg || !incomingMsg.from) return;

    const normalizedPhone = whatsappService.normalizePhoneNumber(incomingMsg.from);
    const phoneNumberId = incomingMsg.phoneNumberId ? String(incomingMsg.phoneNumberId).trim() : '';
    const displayPhoneNumber = incomingMsg.displayPhoneNumber ? String(incomingMsg.displayPhoneNumber).trim() : '';

    // Match user or business by configured phone number ID, display phone, or active WhatsApp business
    let targetUser = null;
    let business = null;

    // Collect query conditions for matching businesses by phone credentials
    const bizQueryConditions = [];
    if (phoneNumberId) {
      bizQueryConditions.push({ 'whatsappSettings.phoneNumberId': phoneNumberId });
      bizQueryConditions.push({ 'whatsappSettings.phoneNumber': phoneNumberId });
    }
    if (displayPhoneNumber) {
      const cleanDisplay = whatsappService.normalizePhoneNumber(displayPhoneNumber);
      bizQueryConditions.push({ 'whatsappSettings.phoneNumber': cleanDisplay });
      bizQueryConditions.push({ 'whatsappSettings.phoneNumber': displayPhoneNumber });
      bizQueryConditions.push({ 'profile.phone': { $regex: cleanDisplay.slice(-10) } });
    }

    if (bizQueryConditions.length > 0) {
      // Find all candidates matching the phone number credentials sorted by recent connection and updates
      const candidateBusinesses = await Business.find({ $or: bizQueryConditions })
        .sort({ 'whatsappSettings.connectedAt': -1, updatedAt: -1 });

      if (candidateBusinesses.length > 0) {
        // Priority 1: Check existing conversation for this customer with any candidate business
        const candidateIds = candidateBusinesses.map((b) => b._id);
        const existingChat = await WhatsAppChat.findOne({
          businessId: { $in: candidateIds },
          customerPhone: { $in: [normalizedPhone, normalizedPhone.slice(-10), `+${normalizedPhone}`, `91${normalizedPhone.slice(-10)}`] },
        }).sort({ lastMessageAt: -1, updatedAt: -1 });

        if (existingChat) {
          const matched = candidateBusinesses.find((b) => b._id.toString() === existingChat.businessId.toString());
          if (matched) {
            business = matched;
          }
        }

        // Priority 2: Pick the candidate business with AI Chat Agent enabled
        if (!business) {
          business = candidateBusinesses.find((b) => !b.aiChatAgentSettings || b.aiChatAgentSettings.enabled !== false);
        }

        // Priority 3: Pick the candidate business with WhatsApp explicitly enabled
        if (!business) {
          business = candidateBusinesses.find((b) => b.whatsappSettings?.enabled === true);
        }

        // Priority 4: Fallback to the most recently connected / updated candidate
        if (!business) {
          business = candidateBusinesses[0];
        }
      }
    }

    // Secondary check: If business not resolved by Business table, check User table for a user with businessId
    if (!business && phoneNumberId) {
      targetUser = await User.findOne({
        'whatsappSettings.phoneNumberId': phoneNumberId,
        businessId: { $exists: true, $ne: null },
      }).sort({ updatedAt: -1 }).lean();

      if (targetUser && targetUser.businessId) {
        business = await Business.findById(targetUser.businessId);
      }
    }

    // Tertiary check: Dedicated test profile fallback
    if (!business) {
      business = await this.getDedicatedTestBusiness();
      if (business) {
        console.log('[WhatsAppChatService] 🧪 Attached unmapped webhook message to dedicated tester@gmail.com profile');
      }
    }

    if (!business) {
      console.warn('[WhatsAppChatService] ⚠️ No business found to attach incoming webhook message. Dropping to protect production profiles.');
      return;
    }

    // Resolve targetUser (business owner) for push notifications / socket broadcasts
    if (!targetUser) {
      if (business.ownerId) {
        targetUser = await User.findById(business.ownerId).lean();
      }
      if (!targetUser) {
        targetUser = await User.findOne({ businessId: business._id }).lean();
      }
    }

    const bId = business._id;
    const targetUserId = targetUser?._id || null;
    const incomingWamid = incomingMsg.messageId ? String(incomingMsg.messageId).trim() : '';

    // Atomic incoming webhook deduplication (blocks concurrent races and Meta retries
    // BEFORE updating chat unread counts or dispatching socket/FCM notifications).
    if (incomingWamid) {
      if (!this._reserveIncomingMessageId(bId, incomingWamid)) {
        console.log(`[WhatsAppChatService] ⚠️ Dropping duplicate in-flight/recent webhook message: ${incomingWamid}`);
        return null;
      }
      const existingMessage = await WhatsAppMessage.findOne({
        businessId: bId,
        whatsappMessageId: incomingWamid,
        direction: 'INCOMING',
      })
        .select('_id')
        .lean();
      if (existingMessage) {
        console.log(`[WhatsAppChatService] ⚠️ Dropping already-persisted duplicate webhook message: ${incomingWamid}`);
        return null;
      }
    }

    let chat;
    let message;
    let customerName = '';
    let customerAvatar = '';
    let hasPendingMedia = false;
    let mediaUrl = incomingMsg.mediaUrl || '';
    let isImage = false;
    let lastMsgDisplay = '';
    try {
      // Locate existing conversation strictly by business and normalized customer phone
      const chatFilter = {
        businessId: bId,
        customerPhone: { $in: [normalizedPhone, normalizedPhone.slice(-10), `+${normalizedPhone}`, `91${normalizedPhone.slice(-10)}`] },
      };

      chat = await WhatsAppChat.findOne(chatFilter);

      // Prioritize authoritative POS Customer name over raw WhatsApp profile display name
      const customerRecord = await Customer.findOne({
        businessId: bId,
        phone: { $in: [normalizedPhone, normalizedPhone.slice(-10), `+${normalizedPhone}`, `91${normalizedPhone.slice(-10)}`] },
      }).lean();

      if (customerRecord && customerRecord.name && customerRecord.name.trim()) {
        customerName = customerRecord.name.trim();
        customerAvatar = customerRecord.avatarUrl || customerRecord.profileImage || '';
      } else if (chat && chat.customerName && !chat.customerName.startsWith('Customer ')) {
        customerName = chat.customerName.trim();
      } else if (incomingMsg.customerName && incomingMsg.customerName.trim()) {
        customerName = incomingMsg.customerName.trim();
      }

      if (customerRecord && !customerAvatar) {
        customerAvatar = customerRecord.avatarUrl || customerRecord.profileImage || '';
      }

      hasPendingMedia = !incomingMsg.mediaUrl && Boolean(incomingMsg.mediaId);
      mediaUrl = incomingMsg.mediaUrl || '';
      isImage = incomingMsg.type === 'image' || Boolean(mediaUrl) || Boolean(incomingMsg.mediaId);
      lastMsgDisplay = isImage
        ? (incomingMsg.body && incomingMsg.body !== '[Photo]' ? `📷 ${incomingMsg.body}` : '📷 Photo')
        : (incomingMsg.body || '[Message]');

      if (!chat) {
        chat = await WhatsAppChat.create({
          businessId: bId,
          userId: targetUserId || null,
          phoneNumberId: phoneNumberId || business.whatsappSettings?.phoneNumberId || '',
          customerPhone: normalizedPhone,
          customerName: customerName || `Customer ${normalizedPhone.slice(-4)}`,
          avatarUrl: customerAvatar || '',
          lastMessage: lastMsgDisplay,
          lastMessageAt: incomingMsg.timestamp || new Date(),
          lastMessageDirection: 'INCOMING',
          lastIncomingAt: incomingMsg.timestamp || new Date(),
          unreadCount: 1,
          status: 'ACTIVE',
        });
      } else {
        if (targetUserId && !chat.userId) {
          chat.userId = targetUserId;
        }
        if (customerName && (!chat.customerName || chat.customerName.startsWith('Customer ') || chat.customerName !== customerName)) {
          chat.customerName = customerName;
        }
        if (customerAvatar && !chat.avatarUrl) {
          chat.avatarUrl = customerAvatar;
        }
        chat.lastMessage = lastMsgDisplay;
        chat.lastMessageAt = incomingMsg.timestamp || new Date();
        chat.lastMessageDirection = 'INCOMING';
        chat.lastIncomingAt = incomingMsg.timestamp || new Date();
        chat.unreadCount = (chat.unreadCount || 0) + 1;
        await chat.save();
      }

      // Create incoming Message record immediately (<15ms)
      message = await WhatsAppMessage.create({
        businessId: bId,
        chatId: chat._id,
        customerPhone: normalizedPhone,
        direction: 'INCOMING',
        messageType: isImage ? 'image' : (incomingMsg.type || 'text'),
        text: incomingMsg.body || '',
        mediaUrl: mediaUrl || '',
        whatsappMessageId: incomingWamid,
        status: 'DELIVERED',
        timestamp: incomingMsg.timestamp || new Date(),
      });
    } catch (persistErr) {
      if (incomingWamid) {
        this._processedIncomingMessageIds.delete(`${String(bId)}:${incomingWamid}`);
      }
      throw persistErr;
    }

    const notificationId = new mongoose.Types.ObjectId().toString();

    const senderDisplay = customerName && !customerName.startsWith('Customer ')
      ? customerName
      : (normalizedPhone.startsWith('91') && normalizedPhone.length === 12
          ? `+91 ${normalizedPhone.substring(2, 7)} ${normalizedPhone.substring(7)}`
          : normalizedPhone);

    console.log(`[WhatsAppChatService] 📩 [INSTANT] Incoming WhatsApp message from ${normalizedPhone} (${senderDisplay}): "${lastMsgDisplay}"`);

    // 1. Instantaneous WebSocket broadcast to connected business terminals (<20ms)
    try {
      const socketService = require('./socketService');
      socketService.emitWhatsAppMessageReceived(bId, {
        chat,
        message,
        targetUserId,
        ownerId: business?.ownerId,
        notificationId,
      });
    } catch (_) {}

    // 2. Immediate push notification dispatch for OS Notification Tray (<10ms)
    try {
      const notifBody = isImage
        ? (incomingMsg.body && incomingMsg.body !== '[Photo]' ? `📷 ${incomingMsg.body}` : '📷 Photo')
        : (incomingMsg.body || 'New message');

      const pushNotificationService = require('./pushNotificationService');
      pushNotificationService.sendPushNotificationToBusiness({
        businessId: bId,
        title: `WhatsApp: ${senderDisplay}`,
        message: notifBody,
        data: {
          type: 'whatsapp_message',
          notificationId,
          messageId: message._id.toString(),
          wamid: incomingWamid,
          whatsappMessageId: incomingWamid,
          chatId: chat._id.toString(),
          entityId: chat._id.toString(),
          notificationTag: `chat_${chat._id.toString()}`,
          customerPhone: normalizedPhone,
          customerName: senderDisplay,
          mediaUrl: mediaUrl || '',
          messageType: isImage ? 'image' : (incomingMsg.type || 'text'),
        },
      }).catch((err) => console.warn('[WhatsAppChatService] Push error:', err.message));

      const notificationService = require('./notificationService');
      notificationService.createNotification({
        notificationId,
        businessId: bId,
        userId: targetUserId || business?.ownerId || undefined,
        type: 'whatsapp_message',
        title: `WhatsApp: ${senderDisplay}`,
        message: notifBody,
        entityType: 'whatsapp_chat',
        entityId: chat._id.toString(),
        metadata: {
          chatId: chat._id.toString(),
          entityId: chat._id.toString(),
          messageId: message._id.toString(),
          wamid: incomingWamid,
          whatsappMessageId: incomingWamid,
          notificationTag: `chat_${chat._id.toString()}`,
          customerPhone: normalizedPhone,
          customerName: senderDisplay,
          mediaUrl: mediaUrl || '',
          messageType: isImage ? 'image' : (incomingMsg.type || 'text'),
        },
        sendPush: false, // Direct push already dispatched above
        idempotencyKey: incomingWamid ? `wa_notif_${bId}_${incomingWamid}` : undefined,
      }).catch((notifErr) => console.warn('[WhatsAppChatService] Notification record notice:', notifErr.message));
    } catch (notifErr) {
      console.warn('[WhatsAppChatService] Push notification dispatch notice:', notifErr.message);
    }

    // 3. Autonomous AI Chat Agent Auto-Reply on WhatsApp (Multi-customer thread-safe)
    try {
      const aiSettings = business.aiChatAgentSettings;
      // Active by default unless explicitly disabled
      const isAiEnabled = !aiSettings || aiSettings.enabled !== false;

      // Only trigger if AI is enabled and incoming message is valid customer text
      if (isAiEnabled && incomingMsg.body && incomingMsg.body.trim()) {
        const whatsappOrderSessionService = require('./whatsappOrderSessionService');
        const delaySeconds = Math.max(1, aiSettings?.autoReplyDelaySeconds || 1);

        setTimeout(() => {
          // Enqueue per (businessId, customerPhone) so each customer runs in strict sequence
          // while multiple different customers process concurrently without blocking each other.
          whatsappOrderSessionService.enqueue(bId, normalizedPhone, async () => {
            try {
              let finalReplyText = '';
              let finalButtons = null;
              let finalMediaUrl = null;
              let finalMessageType = 'text';
              let orderToCreate = null;

              // Step 1: Execute Conversation State Machine
              const sessionResult = await whatsappOrderSessionService.processConversationMessage({
                business,
                customerPhone: normalizedPhone,
                messageText: incomingMsg.body,
                customerName: customerName || chat.customerName,
                messageId: incomingMsg.messageId,
                chat,
                targetUserId,
              });

              if (sessionResult && sessionResult.isDuplicate) {
                // Drop duplicate webhook safely
                return;
              }

              if (sessionResult && sessionResult.handled) {
                finalReplyText = sessionResult.replyText;
                finalButtons = sessionResult.buttons;
                finalMediaUrl = sessionResult.mediaUrl || null;
                finalMessageType = sessionResult.messageType || (finalMediaUrl ? 'image' : 'text');
                orderToCreate = sessionResult.orderPayload;
              } else {
                // Step 2: Customer message is outside the active ordering flow
                const aiSettings = business.aiChatAgentSettings || {};
                const isCustomAutoReplyActive =
                  aiSettings.customAutoReplyEnabled &&
                  Boolean(aiSettings.customAutoReplyMessage && aiSettings.customAutoReplyMessage.trim());

                if (isCustomAutoReplyActive) {
                  const rName =
                    (business.profile?.companyName && business.profile.companyName.trim()) ||
                    (business.companyName && business.companyName.trim()) ||
                    (business.restaurantName && business.restaurantName.trim()) ||
                    (business.name && business.name.trim()) ||
                    (business.profile?.name && business.profile.name.trim()) ||
                    'Our Restaurant';
                  const custName = customerName || chat.customerName || 'Guest';
                  const bPhone = business.profile?.phone || business.phone || business.mobile || '';
                  const bAddr =
                    typeof business.address === 'string'
                      ? business.address
                      : [business.address?.street, business.address?.city, business.address?.pincode]
                          .filter(Boolean)
                          .join(', ') || '';

                  // Check if customer reply matches any configured step trigger keywords
                  const steps = Array.isArray(aiSettings.customAutoReplySteps) ? aiSettings.customAutoReplySteps : [];
                  const cleanBody = (incomingMsg.body || '').trim().toLowerCase();
                  let matchedStep = null;

                  for (const step of steps) {
                    if (!step || !step.triggerKeyword || !step.responseMessage) continue;
                    const keywords = step.triggerKeyword
                      .split(',')
                      .map((k) => k.trim().toLowerCase())
                      .filter(Boolean);
                    if (keywords.some((k) => cleanBody === k || cleanBody.includes(k))) {
                      matchedStep = step;
                      break;
                    }
                  }

                  const rawReply = matchedStep ? matchedStep.responseMessage : aiSettings.customAutoReplyMessage;

                  finalReplyText = rawReply
                    .replace(/{restaurant_name}/gi, rName)
                    .replace(/{customer_name}/gi, custName)
                    .replace(/{phone}/gi, bPhone)
                    .replace(/{address}/gi, bAddr)
                    .trim();
                  finalButtons = null;
                } else {
                  // Fall back to general hospitality AI agent
                  const aiAgentService = require('./aiAgentService');
                  const aiResult = await aiAgentService.generateReply({
                    business,
                    chatId: chat._id,
                    customerPhone: normalizedPhone,
                    customerName: customerName || chat.customerName,
                    messageText: incomingMsg.body,
                  });

                  if (aiResult && aiResult.replyText && aiResult.replyText.trim()) {
                    finalReplyText = aiResult.replyText.trim();
                    orderToCreate = aiResult.orderPayload;
                  }
                }
              }

              // Step 3: If an order was confirmed for checkout, atomically create in MongoDB via orderService
              if (orderToCreate && Array.isArray(orderToCreate.items) && orderToCreate.items.length > 0) {
                try {
                  const orderService = require('./orderService');
                  const orderResult = await orderService.generatePosOrder(bId, {
                    ...orderToCreate,
                    customerPhone: normalizedPhone,
                    customerName: customerName || chat.customerName || 'WhatsApp Customer',
                    status: 'pending',
                    paymentStatus: 'pending',
                    paymentMethod: 'unpaid',
                    source: 'whatsapp',
                    orderSource: 'whatsapp',
                    chatId: chat._id,
                  });

                  const createdOrder = orderResult?.order || orderResult;
                  if (createdOrder && createdOrder.orderNumber) {
                    whatsappOrderSessionService.recordOrder(bId, normalizedPhone, createdOrder);

                    const isDel = createdOrder.orderType === 'delivery';
                    const typeDisplay = isDel
                      ? `🛵 *Type*: *Home Delivery*${createdOrder.deliveryAddress ? `\n📍 *Deliver To*: *${createdOrder.deliveryAddress}*` : ''}`
                      : `🛍️ *Type*: *Takeaway / Pickup*`;

                    let breakdownText = '';
                    if (createdOrder.taxAmount > 0) {
                      breakdownText = `💵 *Subtotal*: ₹${createdOrder.subtotal}\n🧾 *Taxes (GST)*: ₹${Number(createdOrder.taxAmount).toFixed(2)}\n`;
                      if (createdOrder.deliveryFee > 0) {
                        breakdownText += `🛵 *Delivery Fee*: ₹${createdOrder.deliveryFee}\n`;
                      }
                    }

                    finalReplyText = `✅ *Your order has been placed successfully!* 🎉\n\n📋 *Order ID*: *#${createdOrder.orderNumber}*\n${breakdownText}💰 *Total Amount*: *₹${createdOrder.totalAmount}*\n${typeDisplay}\n\n⏳ *Status*: 🕒 *Awaiting confirmation from the restaurant.*\nWe'll notify you once the restaurant accepts or rejects your order! 🚀`;
                    finalButtons = null;

                    console.log(`[WhatsAppChatService] 🛒 Direct POS Order #${createdOrder.orderNumber} created via WhatsApp AI for ${normalizedPhone} (Type: ${createdOrder.orderType})`);

                    // 1. High-Priority FCM Push Notification dispatch to restaurant terminals
                    try {
                      const pushNotificationService = require('./pushNotificationService');
                      pushNotificationService.sendPushNotificationToBusiness({
                        businessId: bId,
                        title: `🔔 New WhatsApp Order: #${createdOrder.orderNumber}`,
                        message: `${customerName || normalizedPhone} (${createdOrder.orderType.toUpperCase()} - ₹${createdOrder.totalAmount}) • Tap to Accept or Reject`,
                        data: {
                          type: 'whatsapp_order_request',
                          orderId: createdOrder._id.toString(),
                          orderNumber: createdOrder.orderNumber,
                          customerPhone: normalizedPhone,
                          customerName: customerName || chat.customerName || 'Customer',
                          subtotal: String(createdOrder.subtotal || 0),
                          taxAmount: String(createdOrder.taxAmount || 0),
                          cgst: String(createdOrder.cgst || 0),
                          sgst: String(createdOrder.sgst || 0),
                          deliveryFee: String(createdOrder.deliveryFee || 0),
                          totalAmount: String(createdOrder.totalAmount),
                          orderType: createdOrder.orderType,
                          orderSource: 'whatsapp',
                          deliveryAddress: createdOrder.deliveryAddress || '',
                          items: JSON.stringify(createdOrder.items || []),
                          createdAt: (createdOrder.createdAt || new Date()).toISOString(),
                        },
                      }).catch((pushErr) => console.warn('[WhatsAppChatService] Push order alert notice:', pushErr.message));
                    } catch (pushErr) {
                      console.warn('[WhatsAppChatService] Push order alert dispatch error:', pushErr.message);
                    }

                    // 2. Real-time WebSocket emission to all business terminals
                    try {
                      const socketService = require('./socketService');
                      socketService.emitWhatsAppOrderRequest(bId, {
                        order: createdOrder.toJSON ? createdOrder.toJSON() : createdOrder,
                        chat,
                        customerPhone: normalizedPhone,
                        customerName: customerName || chat.customerName,
                        targetUserId,
                      });
                    } catch (sockErr) {
                      console.warn('[WhatsAppChatService] Socket order alert emission error:', sockErr.message);
                    }
                  }
                } catch (orderErr) {
                  console.error('[WhatsAppChatService] Direct order creation notice:', orderErr.message);
                }
              }

              // Step 4: Dispatch reply to customer on WhatsApp via Meta API
              if (finalReplyText && finalReplyText.trim()) {
                const activePhoneId =
                  chat.phoneNumberId ||
                  business.whatsappSettings?.phoneNumberId ||
                  whatsappService.phoneNumberId;

                const activeToken =
                  business.whatsappSettings?.accessToken ||
                  whatsappService.accessToken;

                const sendResult = await whatsappService.sendChatMessage({
                  to: normalizedPhone,
                  text: finalReplyText,
                  message: finalReplyText,
                  buttons: finalButtons,
                  mediaUrl: finalMediaUrl || '',
                  messageType: finalMessageType || (finalMediaUrl ? 'image' : 'text'),
                  phoneNumberId: activePhoneId,
                  accessToken: activeToken,
                });

                // Create OUTGOING AI Message Record
                const aiMsg = await WhatsAppMessage.create({
                  businessId: bId,
                  chatId: chat._id,
                  customerPhone: normalizedPhone,
                  direction: 'OUTGOING',
                  messageType: finalButtons && finalButtons.length > 0 ? 'interactive' : (finalMediaUrl ? 'image' : 'text'),
                  text: finalReplyText,
                  mediaUrl: finalMediaUrl || '',
                  whatsappMessageId: sendResult?.messageId || `wamid.ai.${Date.now()}`,
                  isAiGenerated: true,
                  status: 'SENT',
                  timestamp: new Date(),
                });

                // Update Chat
                chat.lastMessage = `🤖 ${finalReplyText.trim().slice(0, 80)}`;
                chat.lastMessageAt = new Date();
                chat.lastMessageDirection = 'OUTGOING';
                await chat.save();

                // Broadcast via WebSocket to all connected terminals
                const socketService = require('./socketService');
                socketService.emitWhatsAppMessageReceived(bId, {
                  chat,
                  message: aiMsg,
                  targetUserId,
                  ownerId: business?.ownerId,
                });
              }
            } catch (queueErr) {
              console.error(`[WhatsAppChatService] Error processing queued task for ${normalizedPhone}:`, queueErr);
            }
          });
        }, delaySeconds * 1000);
      }
    } catch (aiErr) {
      console.warn('[WhatsAppChatService] Non-blocking AI Chat Agent notice:', aiErr.message);
    }

    // 4. Asynchronous background media hydration (non-blocking for instant responsiveness)
    if (hasPendingMedia) {
      setImmediate(async () => {
        try {
          const token = business.whatsappSettings?.accessToken || whatsappService.accessToken;
          const downloaded = await whatsappService.downloadMediaFromMeta(incomingMsg.mediaId, token);
          if (downloaded && downloaded.buffer) {
            const ext = downloaded.mimeType?.includes('png')
              ? '.png'
              : (downloaded.mimeType?.includes('webp') ? '.webp' : '.jpg');
            const cleanFileName = `wa_in_${Date.now()}_${Math.random().toString(36).slice(2, 7)}${ext}`;
            const uploadedUrl = await storageService.uploadImage(
              downloaded.buffer,
              cleanFileName,
              downloaded.mimeType || 'image/jpeg',
              'whatsapp'
            );
            if (uploadedUrl) {
              message.mediaUrl = uploadedUrl;
              await message.save();
              const socketService = require('./socketService');
              socketService.emitWhatsAppMessageUpdated(bId, {
                messageId: message._id,
                chatId: chat._id,
                mediaUrl: uploadedUrl,
              });
              console.log(`[WhatsAppChatService] 🖼️ Media hydrated for message ${message._id}`);
            }
          }
        } catch (err) {
          console.error('[WhatsAppChatService] Error downloading incoming media from Meta:', err.message);
        }
      });
    }
  }

  /**
   * Process webhook message delivery status update (SENT, DELIVERED, READ)
   */
  async processWebhookStatusUpdate(update) {
    if (!update || !update.messageId) return;

    const message = await WhatsAppMessage.findOne({ whatsappMessageId: update.messageId });
    if (!message) return; // Might be an eBill or unlogged message

    message.status = update.status;
    if (update.errors && Array.isArray(update.errors) && update.errors.length > 0) {
      const err = update.errors[0];
      const code = err.code;
      const title = err.title || '';
      const rawMsg = err.message || '';
      if (code === 131047 || title === 'Re-engagement message' || rawMsg === 'Re-engagement message') {
        message.error = '24-hour customer window expired (Meta policy). Customer must reply or send template to re-engage.';
      } else if (message.text?.includes('Welcome and congratulations') || message.text?.toLowerCase().includes('hello_world')) {
        message.error = "Meta rejected developer test template ('hello_world') on live account. Please use an approved business template (eBill or Customer Care).";
      } else if (code === 130429 || (code !== 131056 && code !== 131048 && (rawMsg.toLowerCase().includes('from this phone number') || String(err.error_data?.details || '').toLowerCase().includes('from this phone number')))) {
        message.error = 'Meta Throughput Rate Limit (Code 130429): Too many messages sent from this phone number in a short period of time.';
      } else if (code === 131056 || code === 131048 || rawMsg.includes('too many messages') || rawMsg.includes('short period of time') || title.toLowerCase().includes('spam')) {
        message.error = 'Meta Pair Rate Limit (Code 131056): Too many messages sent to this specific recipient in a short window. Please wait a few minutes before retrying.';
      } else {
        message.error = err.error_data?.details || err.message || err.title || 'Delivery error';
      }
    }
    await message.save();
  }

  /**
   * Dedicated Test Profile Resolver (Strictly targets tester@gmail.com)
   * Production profiles (like Pizza 47) are strictly protected from tests/simulations.
   */
  async getDedicatedTestBusiness() {
    try {
      const User = require('../models/User');
      const Business = require('../models/Business');
      const testUser = await User.findOne({ email: 'tester@gmail.com' });
      if (testUser) {
        const testBiz = await Business.findOne({ ownerId: testUser._id });
        if (testBiz) return testBiz;
      }
    } catch (e) {
      console.error('[WhatsAppChatService] Error finding tester business:', e.message);
    }
    return null;
  }

  /**
   * Get AI Agent settings for business
   */
  async getAiAgentSettings(businessId, userId) {
    let business = null;
    if (businessId) {
      business = await Business.findById(businessId).lean();
    }
    if (!business && userId) {
      business = await Business.findOne({ ownerId: userId }).lean();
    }
    if (!business) {
      business = await this.getDedicatedTestBusiness();
      if (business) business = business.toObject ? business.toObject() : business;
    }
    if (!business) {
      throw ApiError.notFound('Business not found');
    }

    return business.aiChatAgentSettings || {
      enabled: false,
      persona: 'friendly',
      agentName: 'Apna AI Assistant',
      greeting: "Namaste! Welcome to {restaurant_name}. How can I assist you today? You can ask for our menu recommendations, today's special offers, or table bookings!",
      autoMenuSuggest: true,
      autoOrderTaking: true,
      systemPrompt: 'You are an intelligent, courteous AI hospitality assistant for {restaurant_name}. Help customers explore the menu, check prices, recommend chef specialties, take orders accurately, and answer common questions promptly.',
      customInstructions: '',
      customAutoReplyEnabled: false,
      customAutoReplyMessage: '',
      apiKey: '',
      model: 'gemini-3.8-flash',
      businessHoursOnly: false,
      autoReplyDelaySeconds: 2,
    };
  }

  /**
   * Update AI Agent settings for business
   */
  async updateAiAgentSettings(businessId, settings = {}, userId) {
    let business = null;
    if (businessId) {
      business = await Business.findById(businessId);
    }
    if (!business && userId) {
      business = await Business.findOne({ ownerId: userId });
    }
    if (!business) {
      business = await this.getDedicatedTestBusiness();
    }
    if (!business) {
      throw ApiError.notFound('Business not found');
    }

    business.aiChatAgentSettings = {
      ...(business.aiChatAgentSettings?.toObject?.() || business.aiChatAgentSettings || {}),
      ...settings,
    };

    // If Meta WhatsApp credentials are provided in settings, persist them as well
    if (settings.phoneNumberId || settings.accessToken) {
      business.whatsappSettings = {
        ...(business.whatsappSettings?.toObject?.() || business.whatsappSettings || {}),
        enabled: true,
        phoneNumberId: settings.phoneNumberId || business.whatsappSettings?.phoneNumberId || '',
        phoneNumber: settings.phoneNumber || business.whatsappSettings?.phoneNumber || '',
        accessToken: settings.accessToken || business.whatsappSettings?.accessToken || '',
      };
    }

    await business.save();
    return business.aiChatAgentSettings;
  }

  /**
   * Simulate AI Chat for Testing in Settings UI
   */
  async simulateAiChat(businessId, messageText, settingsOverride, userId) {
    let business = null;
    if (businessId) {
      business = await Business.findById(businessId).lean();
    }
    if (!business && userId) {
      business = await Business.findOne({ ownerId: userId }).lean();
    }
    if (!business) {
      business = await this.getDedicatedTestBusiness();
      if (business) business = business.toObject ? business.toObject() : business;
    }
    if (!business) {
      throw ApiError.notFound('Business not found');
    }

    const aiAgentService = require('./aiAgentService');
    const result = await aiAgentService.generateReply({
      business,
      chatId: null,
      customerPhone: '919999999999',
      customerName: 'Guest',
      messageText,
      settingsOverride,
    });

    let reply = result?.replyText || 'Hello!';
    if (result?.orderPayload && result.orderPayload.items && result.orderPayload.items.length > 0) {
      const itemsDesc = result.orderPayload.items.map((i) => `${i.quantity}x ${i.name}`).join(', ');
      reply += `\n\n💡 _[Direct POS Order Verified: Detected ${itemsDesc} (₹${result.orderPayload.totalAmount}). In live WhatsApp chat, this automatically creates an Order in POS and alerts your register!]_`;
    }

    return {
      replyText: reply,
      isAiGenerated: result?.isAiGenerated ?? true,
      model: result?.model,
      source: result?.source,
      orderPayload: result?.orderPayload || null,
    };
  }
}

module.exports = new WhatsAppChatService();
