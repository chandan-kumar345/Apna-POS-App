const crypto = require('crypto');
const path = require('path');
const fs = require('fs');
const whatsappConfig = require('../config/whatsapp.config');
const ApiError = require('../utils/ApiError');

class WhatsAppService {
  constructor() {
    this._phoneNumberId = null;
    this._accessToken = null;
    this.apiVersion = whatsappConfig.apiVersion || 'v21.0';
    this.webhookVerifyToken = whatsappConfig.webhookVerifyToken || 'softcode_whatsapp_webhook_verify_2026';
    this._appSecret = null;
    this.templateName = whatsappConfig.templateName || 'ebill_receipt';
    this._preferredTemplateCache = new Map();
  }

  get phoneNumberId() {
    return (process.env.WHATSAPP_PHONE_NUMBER_ID || this._phoneNumberId || whatsappConfig.phoneNumberId || '1284061438133660').trim();
  }
  set phoneNumberId(val) {
    this._phoneNumberId = val;
  }

  get accessToken() {
    return (process.env.WHATSAPP_ACCESS_TOKEN || this._accessToken || whatsappConfig.accessToken || '').trim();
  }
  set accessToken(val) {
    this._accessToken = val;
  }

  get appSecret() {
    return (process.env.WHATSAPP_APP_SECRET || this._appSecret || whatsappConfig.appSecret || '').trim();
  }
  set appSecret(val) {
    this._appSecret = val;
  }

  /**
   * Normalize customer phone number to WhatsApp international standard (e.g. 919876543210)
   * Strips all non-digit characters, leading zeros, or '+'
   * If 10 digits (standard Indian mobile), automatically prepends '91'
   */
  normalizePhoneNumber(rawPhone) {
    if (!rawPhone) return '';
    let digits = rawPhone.toString().replace(/\D/g, '');
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    } else if (digits.startsWith('0') && digits.length === 11) {
      digits = digits.substring(1);
    }
    // Handle case where phone was entered as 910XXXXXXXXXX (13 digits with unnecessary 0)
    if (digits.startsWith('910') && digits.length === 13) {
      digits = `91${digits.substring(3)}`;
    }
    // Standard Indian 10-digit mobile number check
    if (digits.length === 10) {
      digits = `91${digits}`;
    }
    return digits;
  }

  /**
   * Validate whether phone number format is supported.
   * Rejects MongoDB ObjectIds and alphabetic strings so hex characters (a-f)
   * are never stripped into bogus phone numbers.
   */
  isValidPhoneNumber(phone) {
    if (!phone) return false;
    const raw = phone.toString().trim();
    if (!raw) return false;
    if (/^[0-9a-fA-F]{24}$/.test(raw) || /[a-zA-Z]/.test(raw)) {
      return false;
    }
    const normalized = this.normalizePhoneNumber(raw);
    // WhatsApp international numbers are typically between 10 and 15 digits
    return normalized.length >= 10 && normalized.length <= 15;
  }

  /**
   * Compute HMAC-SHA256 appsecret_proof for Meta Graph API calls.
   * Required by Meta when "Require App Secret" is enabled in App Dashboard > Settings > Advanced.
   */
  getAppSecretProof(accessToken = null, appSecret = null) {
    const token = (accessToken !== null && accessToken !== undefined ? accessToken : (this.accessToken || '')).trim();
    const secret = (appSecret !== null && appSecret !== undefined ? appSecret : (this.appSecret || '')).trim();
    if (!token || !secret) return null;
    return crypto.createHmac('sha256', secret).update(token).digest('hex');
  }

  /**
   * Construct Meta Graph API URL with optional appsecret_proof and query parameters.
   */
  buildGraphUrl(pathOrEndpoint, { accessToken = null, appSecret = null, queryParams = {} } = {}) {
    const cleanPath = pathOrEndpoint.startsWith('http')
      ? pathOrEndpoint
      : `https://graph.facebook.com/${this.apiVersion}/${pathOrEndpoint.replace(/^\/+/, '')}`;

    const urlObj = new URL(cleanPath);

    if (queryParams && typeof queryParams === 'object') {
      for (const [key, val] of Object.entries(queryParams)) {
        if (val !== undefined && val !== null) {
          urlObj.searchParams.set(key, String(val));
        }
      }
    }

    const proof = this.getAppSecretProof(accessToken, appSecret);
    if (proof && !urlObj.searchParams.has('appsecret_proof')) {
      urlObj.searchParams.set('appsecret_proof', proof);
    }

    return urlObj.toString();
  }

  /**
   * Helper to format descriptive, actionable error message if Meta rejects with appsecret_proof error
   */
  formatCampaignFailure(error) {
    const reason = error?.error_data?.details || error?.error_user_msg || error?.message || error?.title || 'WhatsApp did not provide a failure reason.';
    return error?.code != null ? `${reason} (WhatsApp code ${error.code})` : reason;
  }

  formatMetaErrorMessage(data, fallbackMessage = 'WhatsApp API request failed') {
    const userMsg = data?.error?.error_user_msg || data?.error?.error_user_title;
    const metaMsg = userMsg ? `${userMsg} (${data?.error?.message || ''})` : (data?.error?.message || fallbackMessage);
    const isAppSecretProofError =
      data?.error?.code === 100 &&
      (metaMsg.includes('appsecret_proof') || metaMsg.includes('App Secret') || metaMsg.includes('app secret'));

    if (isAppSecretProofError || metaMsg.includes('appsecret_proof is required')) {
      return (
        "Meta Security Policy: 'appsecret_proof' is required for this API call. " +
        "To resolve this permanently, either: " +
        "1) Provide your Meta App Secret in .env (WHATSAPP_APP_SECRET) or in WhatsApp Connection Settings in the app, OR " +
        "2) In Meta Developer Portal (developers.facebook.com), open your App > App Settings > Advanced > Security > 'Require App Secret' and toggle it OFF."
      );
    }

    if (
      data?.error?.code === 130429 ||
      (!data?.error?.code && metaMsg.toLowerCase().includes('from this phone number'))
    ) {
      return (
        "Meta Rate Limit (Code 130429): Too many messages sent from this phone number in a short period of time. " +
        "Pause high-volume sends or check whether another app/business is sharing this phone number."
      );
    }

    if (
      data?.error?.code === 131042 ||
      metaMsg.toLowerCase().includes('eligibility payment') ||
      metaMsg.toLowerCase().includes('payment issue')
    ) {
      return (
        "Meta Payment / Funds Issue (Code 131042): WhatsApp paid template delivery is blocked due to missing funds or a billing issue. " +
        "Add funds or verify your payment method in Meta Business Suite > Billing & Payments."
      );
    }

    if (data?.error?.code === 131026) {
      return "Recipient number is not on WhatsApp or could not receive messages (WhatsApp code 131026).";
    }

    if (
      data?.error?.code === 131056 ||
      data?.error?.code === 131048 ||
      metaMsg.includes('too many messages') ||
      metaMsg.includes('short period of time')
    ) {
      return (
        "Meta Rate Limit (Code 131056): Too many messages sent in a short period. " +
        "Meta has temporarily throttled sending for this phone number. " +
        "Please wait 15-60 minutes for the cooldown to reset, or complete Business Verification in Meta Business Suite to raise your daily/hourly sending limit."
      );
    }

    return metaMsg;
  }

  /**
   * Send eBill receipt via Meta WhatsApp Cloud API
   * Supports both template message and text summary
   */
  /**
   * Internal helper to dispatch eBill message to Meta Cloud API
   */
  async _dispatchEbillToMeta({
    phoneNumberId,
    accessToken,
    appSecret = null,
    normalizedPhone,
    customerName,
    businessName,
    billNumber,
    totalAmount,
    currency,
    receiptText,
  }) {
    const url = this.buildGraphUrl(`${phoneNumberId}/messages`, {
      accessToken,
      appSecret: appSecret || this.appSecret,
    });

    let payload;
    if (this.templateName && this.templateName !== 'none') {
      // Standard WhatsApp Business Template format
      payload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'template',
        template: {
          name: this.templateName,
          language: { code: 'en' },
          components: [
            {
              type: 'body',
              parameters: [
                { type: 'text', text: customerName || 'Valued Customer' },
                { type: 'text', text: businessName || 'Our Store' },
                { type: 'text', text: String(billNumber || '') },
                { type: 'text', text: `${currency} ${Number(totalAmount || 0).toFixed(2)}` },
              ],
            },
          ],
        },
      };
    } else {
      // Direct formatted text message (within 24-hr service window or dev sandbox)
      const bodyText = receiptText ||
        `*${businessName.toUpperCase()}*\nBill Receipt: #${billNumber}\nTotal Amount: ${currency} ${Number(totalAmount).toFixed(2)}\nThank you for your visit!`;
      payload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'text',
        text: { preview_url: true, body: bodyText },
      };
    }

    const cleanToken = (accessToken || '').toString().trim().replace(/^Bearer\s+/i, '');
    let response = await fetch(url, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${cleanToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
    });

    let data = await response.json().catch(() => ({}));

    // If template was rejected because of translation or missing template, attempt en_US then text fallback
    if (!response.ok && payload.type === 'template') {
      const code = data?.error?.code;
      if (code === 132000 || code === 132001) {
        console.warn(`[WhatsAppService] Template '${this.templateName}' unavailable in en. Attempting fallback to en_US...`);
        payload.template.language = { code: 'en_US' };
        response = await fetch(url, {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify(payload),
        });
        data = await response.json().catch(() => ({}));

        if (!response.ok) {
          console.warn(`[WhatsAppService] Template '${this.templateName}' unavailable. Falling back to direct formatted receipt text...`);
          const bodyText = receiptText ||
            `*${businessName.toUpperCase()}*\nBill Receipt: #${billNumber}\nTotal Amount: ${currency} ${Number(totalAmount).toFixed(2)}\nThank you for your visit!`;
          const textPayload = {
            messaging_product: 'whatsapp',
            recipient_type: 'individual',
            to: normalizedPhone,
            type: 'text',
            text: { preview_url: true, body: bodyText },
          };
          response = await fetch(url, {
            method: 'POST',
            headers: {
              'Authorization': `Bearer ${accessToken}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify(textPayload),
          });
          data = await response.json().catch(() => ({}));
        }
      }
    }

    if (!response.ok) {
      let errorMsg = this.formatMetaErrorMessage(data, `WhatsApp API error: ${response.statusText}`);
      const errorCode = data?.error?.code || 'WHATSAPP_API_ERROR';
      if (errorCode === 131030) {
        errorMsg = `Meta WhatsApp Sandbox Restriction: Customer number (${normalizedPhone}) is not added to your Meta Developer Allowed Phone Numbers list. In Development Mode, messages can only be sent to numbers added in Meta Console. Switch the app to Live Mode or add this number to the test list.`;
      }
      console.error('[WhatsAppService] Send failed:', data?.error || data);
      throw ApiError.badRequest(errorMsg, null, errorCode);
    }

    return data;
  }

  /**
   * Send eBill receipt via Meta WhatsApp Cloud API
   * Supports custom WhatsApp credentials (if integrated) with graceful fallback to default WhatsApp
   */
  async sendEbillReceipt({
    to,
    customerName = 'Customer',
    businessName = 'Apna POS Store',
    billNumber,
    totalAmount,
    currency = 'INR',
    receiptText = '',
    documentUrl = null,
    customPhoneNumberId = null,
    customAccessToken = null,
    customAppSecret = null,
  }) {
    const normalizedPhone = this.normalizePhoneNumber(to);
    if (!this.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(
        `Invalid customer WhatsApp phone number: ${to}`,
        null,
        'INVALID_PHONE_NUMBER'
      );
    }

    // 1. Attempt sending via custom WhatsApp if user/business has integrated their WhatsApp API
    if (customPhoneNumberId && customAccessToken) {
      try {
        if (
          process.env.NODE_ENV === 'test' ||
          customAccessToken === 'mock_token' ||
          customAccessToken === 'test_token'
        ) {
          const mockMessageId = `wamid.HBg${Date.now()}${Math.floor(Math.random() * 1000000)}==`;
          return {
            success: true,
            messageId: mockMessageId,
            whatsappPhoneNumberId: customPhoneNumberId,
            recipient: normalizedPhone,
            isCustomApi: true,
            isSimulated: true,
          };
        }

        const data = await this._dispatchEbillToMeta({
          phoneNumberId: customPhoneNumberId,
          accessToken: customAccessToken,
          appSecret: customAppSecret || this.appSecret,
          normalizedPhone,
          customerName,
          businessName,
          billNumber,
          totalAmount,
          currency,
          receiptText,
        });

        const messageId = data?.messages?.[0]?.id || `wamid.unknown.${Date.now()}`;
        return {
          success: true,
          messageId,
          whatsappPhoneNumberId: customPhoneNumberId,
          recipient: normalizedPhone,
          isCustomApi: true,
          isSimulated: false,
        };
      } catch (customErr) {
        console.warn(`[WhatsAppService] Custom WhatsApp dispatch failed (${customErr.message}). Falling back to default Apna POS WhatsApp channel.`);
        // Fall back to default WhatsApp below
      }
    }

    // 2. Default Apna POS WhatsApp
    if (
      process.env.NODE_ENV === 'test' ||
      !this.accessToken ||
      this.accessToken === 'mock_token' ||
      this.accessToken === 'test_token'
    ) {
      console.warn(`[WhatsAppService] ⚠️ SIMULATION MODE: WHATSAPP_ACCESS_TOKEN is not configured in .env. Real message was not sent to ${normalizedPhone}. Generated mock messageId.`);
      const mockMessageId = `wamid.HBg${Date.now()}${Math.floor(Math.random() * 1000000)}==`;
      return {
        success: true,
        messageId: mockMessageId,
        whatsappPhoneNumberId: this.phoneNumberId,
        recipient: normalizedPhone,
        isCustomApi: false,
        isSimulated: true,
      };
    }

    const data = await this._dispatchEbillToMeta({
      phoneNumberId: this.phoneNumberId,
      accessToken: this.accessToken,
      appSecret: this.appSecret,
      normalizedPhone,
      customerName,
      businessName,
      billNumber,
      totalAmount,
      currency,
      receiptText,
    });

    const messageId = data?.messages?.[0]?.id || `wamid.unknown.${Date.now()}`;
    return {
      success: true,
      messageId,
      whatsappPhoneNumberId: this.phoneNumberId,
      recipient: normalizedPhone,
      isCustomApi: false,
      isSimulated: false,
    };
  }

  /**
   * Verify Meta Webhook Verification Request (GET /api/whatsapp/webhook)
   */
  verifyWebhookChallenge(query) {
    const mode = query['hub.mode'];
    const token = query['hub.verify_token'];
    const challenge = query['hub.challenge'];

    if (mode === 'subscribe' && token === this.webhookVerifyToken) {
      return challenge;
    }
    return null;
  }

  /**
   * Verify HMAC signature for Meta Webhook events (POST /api/whatsapp/webhook)
   */
  verifyWebhookSignature(signatureHeader, rawBody) {
    if (process.env.NODE_ENV === 'test' && !signatureHeader) return true;
    if (!this.appSecret) return true; // Bypass if secret is not set
    if (!signatureHeader) return false;

    const parts = signatureHeader.split('=');
    if (parts.length !== 2 || parts[0] !== 'sha256') return false;

    const signature = parts[1];
    const expectedSignature = crypto
      .createHmac('sha256', this.appSecret)
      .update(rawBody || '')
      .digest('hex');

    const sigBuf = Buffer.from(signature, 'hex');
    const expBuf = Buffer.from(expectedSignature, 'hex');
    if (sigBuf.length !== expBuf.length) return false;

    return crypto.timingSafeEqual(sigBuf, expBuf);
  }

  /**
   * Parse status updates from WhatsApp webhook payload
   */
  extractStatusesFromPayload(payload) {
    const updates = [];
    if (!payload?.entry || !Array.isArray(payload.entry)) return updates;

    for (const entry of payload.entry) {
      if (!entry.changes || !Array.isArray(entry.changes)) continue;
      for (const change of entry.changes) {
        if (change.value && Array.isArray(change.value.statuses)) {
          for (const statusObj of change.value.statuses) {
            updates.push({
              messageId: statusObj.id,
              status: (statusObj.status || '').toUpperCase(), // SENT, DELIVERED, READ, FAILED
              recipientId: statusObj.recipient_id,
              timestamp: statusObj.timestamp ? new Date(Number(statusObj.timestamp) * 1000) : new Date(),
              errors: statusObj.errors || null,
            });
          }
        }
      }
    }
    return updates;
  }

  /**
   * Split long text into safe WhatsApp chunks (<= maxChunkSize chars)
   * preserving paragraph breaks and lines cleanly
   */
  splitTextIntoSafeChunks(text, maxChunkSize = 3500) {
    if (!text || text.length <= maxChunkSize) return [text];
    const chunks = [];
    let remaining = text.toString();

    while (remaining.length > 0) {
      if (remaining.length <= maxChunkSize) {
        chunks.push(remaining);
        break;
      }

      // 1. Try splitting at double newline (paragraph boundary)
      let splitIdx = remaining.lastIndexOf('\n\n', maxChunkSize);
      // 2. Try splitting at single newline
      if (splitIdx === -1 || splitIdx < maxChunkSize * 0.35) {
        splitIdx = remaining.lastIndexOf('\n', maxChunkSize);
      }
      // 3. Try splitting at sentence or space
      if (splitIdx === -1 || splitIdx < maxChunkSize * 0.35) {
        splitIdx = remaining.lastIndexOf(' ', maxChunkSize);
      }
      // 4. Hard cut if no clean separator found
      if (splitIdx === -1) {
        splitIdx = maxChunkSize;
      }

      const chunk = remaining.slice(0, splitIdx).trim();
      if (chunk) chunks.push(chunk);
      remaining = remaining.slice(splitIdx).trim();
    }

    return chunks.length > 0 ? chunks : [text];
  }

  /**
   * Send direct text reply message to customer via Meta WhatsApp Cloud API
   */
  async sendChatMessage({
    to,
    text,
    message,
    messageType = 'text',
    mediaUrl = '',
    buttons = [],
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const normalizedPhone = this.normalizePhoneNumber(to);
    if (!this.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(
        `Invalid customer WhatsApp phone number: ${to}`,
        null,
        'INVALID_PHONE_NUMBER'
      );
    }

    const messageContent = (text !== undefined && text !== null ? text : message) || '';

    const activePhoneNumberId = phoneNumberId || this.phoneNumberId;
    const activeAccessToken = accessToken || this.accessToken;
    const activeAppSecret = appSecret || this.appSecret;
    const isImage = (messageType === 'image' || Boolean(mediaUrl)) && Boolean(mediaUrl);

    if (
      process.env.NODE_ENV === 'test' ||
      !activeAccessToken ||
      activeAccessToken === 'mock_token' ||
      activeAccessToken === 'test_token'
    ) {
      console.warn(`[WhatsAppService] ⚠️ SIMULATION MODE: Real chat message was not sent to ${normalizedPhone}. Generated mock messageId.`);
      const mockMessageId = `wamid.HBg${Date.now()}${Math.floor(Math.random() * 1000000)}==`;
      return {
        success: true,
        messageId: mockMessageId,
        whatsappPhoneNumberId: activePhoneNumberId,
        recipient: normalizedPhone,
        isSimulated: true,
        buttonsSent: buttons,
        mediaUrl: isImage ? mediaUrl : undefined,
      };
    }

    // Automatic chunking for messages exceeding Meta WhatsApp 4096 character limit
    if (!isImage && messageContent.toString().length > 3800) {
      console.log(`[WhatsAppService] 📏 Long message detected (${messageContent.toString().length} chars). Chunking safely for Meta API...`);
      const chunks = this.splitTextIntoSafeChunks(messageContent.toString(), 3500);
      let lastResult = null;
      for (let i = 0; i < chunks.length; i++) {
        const chunkText = chunks.length > 1
          ? (i === 0 ? `${chunks[i]}\n\n_(Part 1 of ${chunks.length})_` : `_(Part ${i + 1} of ${chunks.length})_\n\n${chunks[i]}`)
          : chunks[i];

        lastResult = await this.sendChatMessage({
          to: normalizedPhone,
          text: chunkText,
          phoneNumberId: activePhoneNumberId,
          accessToken: activeAccessToken,
          appSecret: activeAppSecret,
        });

        if (i < chunks.length - 1) {
          await new Promise((resolve) => setTimeout(resolve, 300));
        }
      }
      return lastResult;
    }

    const url = this.buildGraphUrl(`${activePhoneNumberId}/messages`, {
      accessToken: activeAccessToken,
      appSecret: activeAppSecret,
    });
    if (!isImage && !messageContent.toString().trim()) {
      throw ApiError.badRequest('WhatsApp text message body cannot be empty', null, 'EMPTY_MESSAGE_TEXT');
    }

    let imagePayload = null;
    if (isImage) {
      let isLocalOrPrivate = false;
      let localDiskPath = null;

      // Check if mediaUrl is a local disk file path
      if (fs.existsSync(mediaUrl)) {
        isLocalOrPrivate = true;
        localDiskPath = mediaUrl;
      } else if (typeof mediaUrl === 'string' && (mediaUrl.startsWith('/uploads/') || mediaUrl.includes('/uploads/'))) {
        const relPath = mediaUrl.substring(mediaUrl.indexOf('/uploads/'));
        const diskPath = path.join(__dirname, '../../public', relPath);
        if (fs.existsSync(diskPath)) {
          isLocalOrPrivate = true;
          localDiskPath = diskPath;
        }
      } else if (typeof mediaUrl === 'string' && /^(https?:\/\/)?(localhost|127\.0\.0\.1|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|10\.)/i.test(mediaUrl)) {
        isLocalOrPrivate = true;
      }

      if (isLocalOrPrivate) {
        try {
          let buffer = null;
          let mime = 'image/jpeg';
          let name = 'image.jpg';

          if (localDiskPath && fs.existsSync(localDiskPath)) {
            buffer = fs.readFileSync(localDiskPath);
            name = path.basename(localDiskPath);
            const ext = path.extname(name).toLowerCase();
            if (ext === '.png') mime = 'image/png';
            else if (ext === '.webp') mime = 'image/webp';
          } else if (typeof mediaUrl === 'string' && mediaUrl.startsWith('http')) {
            const res = await fetch(mediaUrl);
            const arrayBuf = await res.arrayBuffer();
            buffer = Buffer.from(arrayBuf);
          }

          if (buffer) {
            const metaMediaId = await this.uploadMediaToMeta({
              fileBuffer: buffer,
              mimeType: mime,
              fileName: name,
              phoneNumberId: activePhoneNumberId,
              accessToken: activeAccessToken,
            });
            imagePayload = { id: metaMediaId };
          }
        } catch (uploadErr) {
          console.warn('[WhatsAppService] Direct Meta media upload attempt failed, falling back to link:', uploadErr.message);
        }
      }

      if (!imagePayload) {
        imagePayload = { link: mediaUrl };
      }

      if (messageContent && messageContent.toString().trim()) {
        imagePayload.caption = messageContent.toString().trim();
      }
    }

    const hasButtons = Array.isArray(buttons) && buttons.length > 0 && buttons.length <= 3;
    const isInteractive = hasButtons;

    let payload;
    if (isInteractive) {
      const interactiveObj = {
        type: 'button',
        body: { text: messageContent.toString().slice(0, 1024) },
        action: {
          buttons: buttons.map((b, idx) => ({
            type: 'reply',
            reply: {
              id: b.id || `btn_${idx + 1}`,
              title: String(b.title || b.text || `Option ${idx + 1}`).trim().slice(0, 20),
            },
          })),
        },
      };

      if (isImage && imagePayload) {
        // Meta WhatsApp Cloud API allows header of type 'image' in interactive button messages
        interactiveObj.header = {
          type: 'image',
          image: imagePayload.id ? { id: imagePayload.id } : { link: imagePayload.link },
        };
      }

      payload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'interactive',
        interactive: interactiveObj,
      };
    } else if (isImage) {
      payload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'image',
        image: imagePayload,
      };
    } else {
      payload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'text',
        text: { preview_url: false, body: messageContent.toString() },
      };
    }

    let response = await fetch(url, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${activeAccessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
    });

    let data = await response.json().catch(() => ({}));

    // If Meta failed on interactive button dispatch with image header, retry without image header
    if (!response.ok && isInteractive && isImage) {
      console.warn(`[WhatsAppService] Interactive buttons with image header notice (${data?.error?.message || response.statusText}). Retrying without image header...`);
      return this.sendChatMessage({
        to: normalizedPhone,
        text: messageContent.toString(),
        buttons,
        messageType: 'text',
        mediaUrl: '',
        phoneNumberId: activePhoneNumberId,
        accessToken: activeAccessToken,
        appSecret: activeAppSecret,
      });
    }

    // If Meta failed on interactive button dispatch, gracefully fall back to formatted text
    if (!response.ok && isInteractive) {
      console.warn(`[WhatsAppService] Interactive buttons dispatch notice (${data?.error?.message || response.statusText}). Falling back to text options...`);
      return this.sendChatMessage({
        to: normalizedPhone,
        text: messageContent.toString(),
        phoneNumberId: activePhoneNumberId,
        accessToken: activeAccessToken,
        appSecret: activeAppSecret,
      });
    }

    // If Meta failed on link download, attempt fallback via direct Meta Media API upload
    if (!response.ok && isImage && imagePayload?.link && !imagePayload?.id) {
      try {
        console.log('[WhatsAppService] Retrying image send via direct Meta Media API upload...');
        const fetchRes = await fetch(mediaUrl);
        if (fetchRes.ok) {
          const arrayBuf = await fetchRes.arrayBuffer();
          const buffer = Buffer.from(arrayBuf);
          const metaMediaId = await this.uploadMediaToMeta({
            fileBuffer: buffer,
            mimeType: fetchRes.headers.get('content-type') || 'image/jpeg',
            fileName: 'whatsapp_image.jpg',
            phoneNumberId: activePhoneNumberId,
            accessToken: activeAccessToken,
            appSecret: activeAppSecret,
          });

          const retryPayload = {
            messaging_product: 'whatsapp',
            recipient_type: 'individual',
            to: normalizedPhone,
            type: 'image',
            image: {
              id: metaMediaId,
              ...(text && text.trim() ? { caption: text.trim() } : {}),
            },
          };

          const retryResponse = await fetch(url, {
            method: 'POST',
            headers: {
              'Authorization': `Bearer ${activeAccessToken}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify(retryPayload),
          });

          if (retryResponse.ok) {
            response = retryResponse;
            data = await retryResponse.json().catch(() => ({}));
          }
        }
      } catch (retryErr) {
        console.warn('[WhatsAppService] Media retry failed:', retryErr.message);
      }
    }

    if (!response.ok) {
      const errorCode = data?.error?.code || 'WHATSAPP_API_ERROR';
      let errorMsg = this.formatMetaErrorMessage(data, `WhatsApp API error: ${response.statusText}`);

      // 1. Error 131047: Customer is outside 24-hour customer service window
      // Attempt sending an approved Meta Template (e.g. hello_world or ebill_receipt) to re-engage
      if (errorCode === 131047) {
        console.warn(`[WhatsAppService] Customer ${normalizedPhone} is outside the 24-hour window. Attempting re-engagement template dispatch...`);
        const templateCandidates = ['customer_support_reopen', 'order_update_reconnect', this.templateName].filter(Boolean);
        for (const tName of templateCandidates) {
          try {
            const templatePayload = {
              messaging_product: 'whatsapp',
              recipient_type: 'individual',
              to: normalizedPhone,
              type: 'template',
              template: {
                name: tName,
                language: { code: tName === 'hello_world' ? 'en_US' : 'en' },
              },
            };
            const templateRes = await fetch(url, {
              method: 'POST',
              headers: {
                'Authorization': `Bearer ${activeAccessToken}`,
                'Content-Type': 'application/json',
              },
              body: JSON.stringify(templatePayload),
            });
            const templateData = await templateRes.json().catch(() => ({}));
            if (templateRes.ok) {
              console.log(`[WhatsAppService] ✅ Re-engagement template '${tName}' sent successfully to ${normalizedPhone}`);
              const messageId = templateData?.messages?.[0]?.id || `wamid.template.${Date.now()}`;
              return {
                success: true,
                messageId,
                whatsappPhoneNumberId: activePhoneNumberId,
                recipient: normalizedPhone,
                isSimulated: false,
                isTemplateFallback: true,
              };
            }
          } catch (tErr) {
            console.warn(`[WhatsAppService] Template candidate '${tName}' dispatch notice:`, tErr.message);
          }
        }
        errorMsg = `Meta 24-Hour Policy Window: Customer (${normalizedPhone}) has not messaged you in the last 24 hours. Under Meta WhatsApp policies, a conversation must be re-opened with an approved template message before sending free-form text. Please use the Template Picker dialog to select and send an approved template.`;
      } else if (errorCode === 131030) {
        errorMsg = `Meta WhatsApp Sandbox Restriction: Customer number (${normalizedPhone}) is not added to your Meta Developer Allowed Phone Numbers list. In Development Mode, add this number in Meta Console (WhatsApp > API Setup > To), or switch the app to Live Mode to send to all customer numbers.`;
      }

      console.error('[WhatsAppService] Send chat message failed:', data?.error || data);
      throw ApiError.badRequest(errorMsg, null, errorCode);
    }

    const messageId = data?.messages?.[0]?.id || `wamid.unknown.${Date.now()}`;
    return {
      success: true,
      messageId,
      whatsappPhoneNumberId: activePhoneNumberId,
      recipient: normalizedPhone,
      isSimulated: false,
    };
  }

  /**
   * Send Authentication OTP via Meta WhatsApp Cloud API
   * Uses approved AUTHENTICATION template ('apna_pos_auth_otp') or UTILITY template ('loyalty_redemption_otp')
   * with fallback to direct text message if 24-hr customer window is open
   */
  /**
   * Resolve and sanitize WhatsApp dispatch credentials while guarding partial store overrides.
   */
  _resolveDispatchCredentials({ phoneNumberId = null, accessToken = null, appSecret = null } = {}) {
    const cleanOverridePhoneId = phoneNumberId ? String(phoneNumberId).trim() : '';
    const cleanOverrideToken = accessToken ? String(accessToken).trim().replace(/^Bearer\s+/i, '') : '';
    const cleanOverrideSecret = appSecret ? String(appSecret).trim() : '';

    const hasPartialOverride =
      (Boolean(cleanOverridePhoneId) && !cleanOverrideToken) ||
      (!cleanOverridePhoneId && Boolean(cleanOverrideToken));

    const activePhoneNumberId = cleanOverridePhoneId || this.phoneNumberId;
    const activeAccessToken = (cleanOverrideToken || this.accessToken || '').trim().replace(/^Bearer\s+/i, '');
    const activeAppSecret = cleanOverrideSecret || this.appSecret;

    return {
      cleanOverridePhoneId,
      cleanOverrideToken,
      hasPartialOverride,
      activePhoneNumberId,
      activeAccessToken,
      activeAppSecret,
    };
  }

  /**
   * Execute template dispatch candidates in order, stopping early on fatal Meta errors
   * and falling back to direct text only when inside the 24-hour customer window.
   */
  async _dispatchMetaTemplatesAndText({
    url,
    activePhoneNumberId,
    activeAccessToken,
    normalizedPhone,
    templateCandidates,
    buildTemplatePayload,
    textBody,
    logLabel = 'Message',
    preferTextWindowOnMissingTemplate = false,
  }) {
    const attemptErrors = [];
    const fatalMetaCodes = new Set([10, 190, 200, 131042, 131048, 131056, 130429, 131026]);
    let stopRetriesEarly = false;

    const canUseTemplateCache =
      process.env.NODE_ENV !== 'test' && process.env.JEST_WORKER_ID === undefined;
    const cacheKey = `${activePhoneNumberId}:${logLabel}:${templateCandidates.map((c) => `${c.name}:${c.lang}`).join(',')}`;
    let orderedCandidates = templateCandidates;
    if (canUseTemplateCache) {
      const cachedPref = this._preferredTemplateCache?.get(cacheKey);
      if (cachedPref && cachedPref.expiresAt > Date.now()) {
        const hitIdx = templateCandidates.findIndex(
          (c) => c.name === cachedPref.name && c.lang === cachedPref.lang
        );
        if (hitIdx > 0) {
          orderedCandidates = [
            templateCandidates[hitIdx],
            ...templateCandidates.slice(0, hitIdx),
            ...templateCandidates.slice(hitIdx + 1),
          ];
        }
      }
    }

    const buildFetchSignal = () =>
      typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function'
        ? AbortSignal.timeout(12000)
        : undefined;

    for (const t of orderedCandidates) {
      try {
        const templatePayload = buildTemplatePayload(t);
        const signal = buildFetchSignal();
        const res = await fetch(url, {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${activeAccessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify(templatePayload),
          ...(signal ? { signal } : {}),
        });

        const data = await res.json().catch(() => ({}));
        if (res.ok && data?.messages?.[0]?.id) {
          if (canUseTemplateCache) {
            this._preferredTemplateCache.set(cacheKey, {
              name: t.name,
              lang: t.lang,
              expiresAt: Date.now() + 15 * 60 * 1000,
            });
          }
          console.log(`[WhatsAppService] ✅ ${logLabel} sent via template '${t.name}' (${t.lang}) to ${normalizedPhone}`);
          return {
            success: true,
            messageId: data.messages[0].id,
            recipient: normalizedPhone,
            viaTemplate: true,
            viaText: false,
            via: 'template',
            templateName: `${t.name}:${t.lang}`,
            whatsappPhoneNumberId: activePhoneNumberId,
            attempts: attemptErrors,
          };
        }

        const metaErr = data?.error || {};
        const numericCode = Number(metaErr.code);
        const errorCode = metaErr.code != null ? String(metaErr.code) : (res.status ? `HTTP_${res.status}` : 'TEMPLATE_SEND_FAILED');
        const rawDetail = metaErr?.error_data?.details || metaErr?.error_user_msg || metaErr?.message || `HTTP ${res.status}`;
        const formattedErr = data?.error ? this.formatMetaErrorMessage(data, rawDetail) : rawDetail;

        attemptErrors.push({
          channel: 'template',
          template: `${t.name}:${t.lang}`,
          httpStatus: res.status || null,
          code: errorCode,
          subcode: metaErr.error_subcode != null ? String(metaErr.error_subcode) : '',
          message: formattedErr,
          rawMessage: metaErr?.message || rawDetail,
        });

        console.warn(`[WhatsAppService] Template '${t.name}' (${t.lang}) failed (code ${errorCode}):`, rawDetail);

        const isAppSecretErr = numericCode === 100 && String(metaErr?.message || '').toLowerCase().includes('appsecret_proof');
        if (fatalMetaCodes.has(numericCode) || isAppSecretErr) {
          stopRetriesEarly = true;
          break;
        }
      } catch (err) {
        attemptErrors.push({
          channel: 'template',
          template: `${t.name}:${t.lang}`,
          code: err.code || 'NETWORK_ERROR',
          message: err.message || 'Network request failed',
        });
        console.warn(`[WhatsAppService] ${logLabel} template dispatch notice (${t.name}):`, err.message);
      }
    }

    if (!stopRetriesEarly && textBody) {
      const textPayload = {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'text',
        text: { preview_url: false, body: textBody },
      };

      try {
        const textSignal = buildFetchSignal();
        const textRes = await fetch(url, {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${activeAccessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify(textPayload),
          ...(textSignal ? { signal: textSignal } : {}),
        });

        const textData = await textRes.json().catch(() => ({}));
        if (textRes.ok && textData?.messages?.[0]?.id) {
          console.log(`[WhatsAppService] ✅ ${logLabel} sent via direct text to ${normalizedPhone}`);
          return {
            success: true,
            messageId: textData.messages[0].id,
            recipient: normalizedPhone,
            viaTemplate: false,
            viaText: true,
            via: 'text',
            templateName: '',
            whatsappPhoneNumberId: activePhoneNumberId,
            attempts: attemptErrors,
          };
        }

        const textErr = textData?.error || {};
        const textCode = textErr.code != null ? String(textErr.code) : (textRes.status ? `HTTP_${textRes.status}` : 'TEXT_SEND_FAILED');
        const textRawDetail = textErr?.error_data?.details || textErr?.error_user_msg || textErr?.message || `HTTP ${textRes.status}`;
        let textFormatted = textData?.error ? this.formatMetaErrorMessage(textData, textRawDetail) : textRawDetail;
        if (preferTextWindowOnMissingTemplate && Number(textErr.code) === 131047) {
          textFormatted = `Meta WhatsApp 24-Hour Policy: To receive an OTP, please first send 'Hi' to +91 73036 32949 on WhatsApp, or wait for Meta to approve the authentication template.`;
        }

        attemptErrors.push({
          channel: 'text',
          template: '',
          httpStatus: textRes.status || null,
          code: textCode,
          subcode: textErr.error_subcode != null ? String(textErr.error_subcode) : '',
          message: textFormatted,
          rawMessage: textErr?.message || textRawDetail,
        });
      } catch (e) {
        attemptErrors.push({
          channel: 'text',
          template: '',
          code: e.code || 'NETWORK_ERROR',
          message: e.message || 'Direct text request failed',
        });
        console.warn(`[WhatsAppService] Direct text message failed: ${e.message}`);
      }
    }

    // Never let a 24-hour text fallback error (131047) mask a concrete Meta template failure (130429, 131042, 132000, 190, etc.)
    const concreteTemplateError = attemptErrors.find(
      (a) => a.channel === 'template' && a.code && a.code !== '132001'
    );
    const textWindowError = preferTextWindowOnMissingTemplate
      ? attemptErrors.find((a) => a.channel === 'text' && a.code === '131047')
      : null;
    const firstTemplateError = attemptErrors.find((a) => a.channel === 'template');
    const primaryFailure = concreteTemplateError || textWindowError || firstTemplateError || attemptErrors[0] || {
      code: 'WHATSAPP_DELIVERY_FAILED',
      message: 'WhatsApp message delivery failed',
    };

    const errorSummary =
      primaryFailure.code &&
      primaryFailure.code !== '131047' &&
      !String(primaryFailure.message).includes(String(primaryFailure.code))
        ? `${primaryFailure.message} (Meta code ${primaryFailure.code})`
        : primaryFailure.message;

    return {
      success: false,
      recipient: normalizedPhone,
      error: errorSummary || 'WhatsApp message delivery failed',
      errorCode: String(primaryFailure.code || 'WHATSAPP_DELIVERY_FAILED'),
      whatsappPhoneNumberId: activePhoneNumberId,
      attempts: attemptErrors,
    };
  }

  async sendOtpMessage({
    to,
    otpCode,
    otp,
    purpose = 'auth',
    amount = null,
    discountAmount = null,
    businessName = 'Apna POS',
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const code = (otpCode || otp || '').toString().trim();
    if (!code) {
      throw ApiError.badRequest('OTP code is required', null, 'INVALID_OTP');
    }

    const finalAmount = amount != null ? amount : discountAmount;
    const normalizedPhone = this.normalizePhoneNumber(to);
    if (!this.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(
        `Invalid customer WhatsApp phone number: ${to}`,
        null,
        'INVALID_PHONE_NUMBER'
      );
    }

    const {
      cleanOverridePhoneId,
      hasPartialOverride,
      activePhoneNumberId,
      activeAccessToken,
      activeAppSecret,
    } = this._resolveDispatchCredentials({ phoneNumberId, accessToken, appSecret });

    // Check if the recipient is the same as the Apna POS sender phone number (e.g. 917303632949)
    if (normalizedPhone === '917303632949') {
      throw ApiError.badRequest(
        'Cannot send WhatsApp OTP to the Apna POS WhatsApp business number (+91 73036 32949). Meta WhatsApp API does not allow a business number to send messages to itself. Please test with a different phone number.',
        null,
        'SELF_MESSAGE_NOT_ALLOWED'
      );
    }

    if (
      process.env.NODE_ENV === 'test' ||
      !activeAccessToken ||
      activeAccessToken === 'mock_token' ||
      activeAccessToken === 'test_token'
    ) {
      console.warn(`[WhatsAppService] ⚠️ SIMULATION MODE: OTP ${code} (purpose: ${purpose}) simulated for ${normalizedPhone}`);
      return {
        success: true,
        messageId: `wamid.HBg${Date.now()}${Math.floor(Math.random() * 1000000)}==`,
        recipient: normalizedPhone,
        isSimulated: true,
        via: 'simulated',
        whatsappPhoneNumberId: activePhoneNumberId || '',
      };
    }

    if (hasPartialOverride) {
      throw ApiError.badRequest(
        'Store WhatsApp credentials are incomplete: both Phone Number ID and Access Token are required.',
        null,
        'INCOMPLETE_WHATSAPP_CREDENTIALS'
      );
    }

    if (!activePhoneNumberId) {
      throw ApiError.badRequest(
        'WhatsApp Phone Number ID is not configured.',
        null,
        'MISSING_PHONE_NUMBER_ID'
      );
    }

    const url = this.buildGraphUrl(`${activePhoneNumberId}/messages`, {
      accessToken: activeAccessToken,
      appSecret: activeAppSecret,
    });

    const cleanBusinessName = this._sanitizeTemplateParam(businessName, 'Apna POS');
    const cleanAmount = this._sanitizeTemplateParam(finalAmount || 'cashback', 'cashback');

    // Try the approved AUTHENTICATION template ('apna_pos_auth_otp', language 'en') first so we do not burn
    // Meta API quota on non-existent templates, while keeping fallbacks for stores with custom templates.
    const templateCandidates = purpose === 'loyalty_redemption'
      ? [
          { name: 'apna_pos_auth_otp', lang: 'en' },
          { name: 'loyalty_redemption_otp', lang: 'en' },
          { name: 'loyalty_redemption_otp', lang: 'en_US' },
          { name: 'apna_pos_auth_otp', lang: 'en_US' },
        ]
      : [
          { name: 'apna_pos_auth_otp', lang: 'en' },
          { name: 'apna_pos_auth_otp', lang: 'en_US' },
        ];

    const textBody = purpose === 'loyalty_redemption'
      ? `*${cleanBusinessName} - Loyalty Cashback Redemption*\n\nYour OTP to redeem *₹${cleanAmount}* cashback on your order is: *${code}*\n\nThis OTP is valid for 10 minutes. Please share this code with the cashier to apply your cashback discount.`
      : `*Apna POS Verification Code*\n\nYour login verification OTP is: *${code}*\n\nThis OTP is valid for 5 minutes. Do not share this code with anyone.`;

    const result = await this._dispatchMetaTemplatesAndText({
      url,
      activePhoneNumberId: cleanOverridePhoneId || activePhoneNumberId,
      activeAccessToken,
      normalizedPhone,
      templateCandidates,
      logLabel: 'OTP',
      preferTextWindowOnMissingTemplate: true,
      textBody,
      buildTemplatePayload: (t) => {
        const isAuthTemplate = t.name === 'apna_pos_auth_otp';
        return {
          messaging_product: 'whatsapp',
          recipient_type: 'individual',
          to: normalizedPhone,
          type: 'template',
          template: {
            name: t.name,
            language: { code: t.lang },
            components: isAuthTemplate
              ? [
                  {
                    type: 'body',
                    parameters: [{ type: 'text', text: code }],
                  },
                  {
                    type: 'button',
                    sub_type: 'url',
                    index: '0',
                    parameters: [{ type: 'text', text: code }],
                  },
                ]
              : [
                  {
                    type: 'body',
                    parameters: [
                      { type: 'text', text: cleanAmount },
                      { type: 'text', text: cleanBusinessName },
                      { type: 'text', text: code },
                    ],
                  },
                ],
          },
        };
      },
    });

    if (result.success) {
      return result;
    }

    throw ApiError.badRequest(
      result.error || 'Failed to dispatch WhatsApp OTP',
      null,
      result.errorCode || 'OTP_DISPATCH_FAILED'
    );
  }

  _sanitizeTemplateParam(value, fallback = 'N/A') {
    if (value === undefined || value === null) return fallback;
    const cleaned = String(value)
      .replace(/[\r\n\t]+/g, ' ')
      .replace(/ {2,}/g, ' ')
      .trim();
    return cleaned || fallback;
  }

  _formatCashbackAmountText(value) {
    const num = Number(value || 0);
    if (!Number.isFinite(num)) return '0';
    return Number.isInteger(num) ? String(num) : num.toFixed(2).replace(/\.?0+$/, '');
  }

  async _dispatchCashbackUtilityMessage({
    to,
    templateName,
    templateParams,
    textBody,
    logLabel,
    simulatedLog,
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const normalizedPhone = this.normalizePhoneNumber(to);
    if (!this.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(`Invalid customer WhatsApp phone number: ${to}`, null, 'INVALID_PHONE_NUMBER');
    }

    const {
      cleanOverridePhoneId,
      hasPartialOverride,
      activePhoneNumberId,
      activeAccessToken,
      activeAppSecret,
    } = this._resolveDispatchCredentials({ phoneNumberId, accessToken, appSecret });

    if (
      process.env.NODE_ENV === 'test' ||
      !activeAccessToken ||
      activeAccessToken === 'mock_token' ||
      activeAccessToken === 'test_token'
    ) {
      console.log(`[WhatsAppService] ⚠️ SIMULATION MODE: ${simulatedLog(normalizedPhone)}`);
      return {
        success: true,
        messageId: `wamid.HBg${Date.now()}${Math.floor(Math.random() * 1000000)}==`,
        recipient: normalizedPhone,
        isSimulated: true,
        via: 'simulated',
        templateName,
        whatsappPhoneNumberId: activePhoneNumberId || '',
      };
    }

    if (hasPartialOverride) {
      return {
        success: false,
        recipient: normalizedPhone,
        errorCode: 'INCOMPLETE_WHATSAPP_CREDENTIALS',
        error: 'Store WhatsApp credentials are incomplete: both Phone Number ID and Access Token are required.',
        whatsappPhoneNumberId: cleanOverridePhoneId || '',
        attempts: [],
      };
    }

    if (!activePhoneNumberId) {
      return {
        success: false,
        recipient: normalizedPhone,
        errorCode: 'MISSING_PHONE_NUMBER_ID',
        error: 'WhatsApp Phone Number ID is not configured.',
        whatsappPhoneNumberId: '',
        attempts: [],
      };
    }

    const url = this.buildGraphUrl(`${activePhoneNumberId}/messages`, {
      accessToken: activeAccessToken,
      appSecret: activeAppSecret,
    });

    const templateCandidates = ['en_US', 'en'].map((lang) => ({
      name: templateName,
      lang,
      parameters: templateParams,
    }));

    return this._dispatchMetaTemplatesAndText({
      url,
      activePhoneNumberId,
      activeAccessToken,
      normalizedPhone,
      templateCandidates,
      logLabel,
      preferTextWindowOnMissingTemplate: false,
      textBody,
      buildTemplatePayload: (t) => ({
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'template',
        template: {
          name: t.name,
          language: { code: t.lang },
          components: [
            {
              type: 'body',
              parameters: t.parameters,
            },
          ],
        },
      }),
    });
  }

  /**
   * Send Loyalty Cashback Earned notification message via Meta UTILITY template ('loyalty_cashback_earned')
   */
  async sendLoyaltyCashbackEarnedMessage({
    to,
    customerName = 'Valued Customer',
    businessName = 'Apna POS',
    cashbackEarned = 0,
    availableBalance = 0,
    orderNumber = '',
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const cleanCustomerName = this._sanitizeTemplateParam(customerName, 'Valued Customer');
    const cleanBusinessName = this._sanitizeTemplateParam(businessName, 'Apna POS');
    const earnedText = this._formatCashbackAmountText(cashbackEarned);
    const balanceText = this._formatCashbackAmountText(availableBalance);
    const cleanOrderNumber = this._sanitizeTemplateParam(orderNumber, '');

    const earnedParams = [
      { type: 'text', text: cleanCustomerName },
      { type: 'text', text: earnedText },
      { type: 'text', text: cleanBusinessName },
      { type: 'text', text: balanceText },
    ];

    const textBody = `Hi ${cleanCustomerName},\n\nCashback has been credited for your recent purchase${cleanOrderNumber ? ` (#${cleanOrderNumber})` : ''} at *${cleanBusinessName}*.\n\nCashback Earned: *₹ ${earnedText}*\nUpdated Balance: *₹ ${balanceText}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!`;

    return this._dispatchCashbackUtilityMessage({
      to,
      templateName: 'loyalty_cashback_earned',
      templateParams: earnedParams,
      textBody,
      logLabel: 'Loyalty cashback earned notification',
      simulatedLog: (phone) =>
        `Loyalty cashback notification simulated for ${phone}: ₹${cashbackEarned} earned, ₹${availableBalance} balance`,
      phoneNumberId,
      accessToken,
      appSecret,
    });
  }

  /**
   * Send Loyalty Cashback Redeemed notification message via Meta UTILITY template ('loyalty_cashback_redeemed')
   */
  async sendLoyaltyCashbackRedeemedMessage({
    to,
    businessName = 'Apna POS',
    cashbackRedeemed = 0,
    cashbackEarned = 0,
    availableBalance = 0,
    orderNumber = '',
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const cleanBusinessName = this._sanitizeTemplateParam(businessName, 'Apna POS');
    const redeemedText = this._formatCashbackAmountText(cashbackRedeemed);
    const earnedText = this._formatCashbackAmountText(cashbackEarned);
    const balanceText = this._formatCashbackAmountText(availableBalance);
    const cleanOrderNumber = this._sanitizeTemplateParam(orderNumber, '');

    const templateParams = [
      { type: 'text', text: cleanBusinessName },
      { type: 'text', text: redeemedText },
      { type: 'text', text: earnedText },
      { type: 'text', text: balanceText },
    ];

    const textBody = `Hi,\n\nYour cashback redeemed for your recent purchase${cleanOrderNumber ? ` (#${cleanOrderNumber})` : ''} at *${cleanBusinessName}*.\n\nCashback Redeemed: *₹ ${redeemedText}*\nCashback Earned: *₹ ${earnedText}*\nUpdated Balance: *₹ ${balanceText}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!`;

    return this._dispatchCashbackUtilityMessage({
      to,
      templateName: 'loyalty_cashback_redeemed',
      templateParams,
      textBody,
      logLabel: 'Loyalty cashback redeemed notification',
      simulatedLog: (phone) =>
        `Loyalty cashback redeemed notification simulated for ${phone}: ₹${cashbackRedeemed} redeemed, ₹${cashbackEarned} earned, ₹${availableBalance} balance`,
      phoneNumberId,
      accessToken,
      appSecret,
    });
  }

  getPlatformWabaId() {
    return (
      process.env.WHATSAPP_WABA_ID ||
      process.env.META_WABA_ID ||
      '2525727467906581'
    ).trim();
  }

  getFeedbackUtilityTemplateSpec({
    templateName = 'apna_pos_order_feedback_utility',
    publicBaseUrl = '',
  } = {}) {
    const cleanBase = String(
      publicBaseUrl ||
        process.env.FEEDBACK_PUBLIC_BASE_URL ||
        process.env.STOREFRONT_BASE_URL ||
        'https://apnaposs.vercel.app'
    )
      .trim()
      .replace(/\/+$/, '');
    const bodyText =
      'Hi {{1}},\n\nYour recent order with {{2}} has been successfully completed.\n\nYou are eligible for {{3}} upon submitting feedback for this order.\n\nPlease use the button below to submit your feedback.\n\nThank you!';
    const urlTemplate = `${cleanBase}/feedback/{{1}}`;
    return {
      name: String(templateName || 'apna_pos_order_feedback_utility').trim(),
      category: 'UTILITY',
      language: 'en_US',
      allowCategoryChange: false,
      bodyText,
      buttonText: 'Share Feedback',
      buttonUrlTemplate: urlTemplate,
      components: [
        {
          type: 'BODY',
          text: bodyText,
          example: {
            body_text: [
              [
                'Rahul',
                'Pizza Da Dabha',
                '₹25 off & ₹20 Google Review Bonus',
              ],
            ],
          },
        },
        {
          type: 'BUTTONS',
          buttons: [
            {
              type: 'URL',
              text: 'Share Feedback',
              url: urlTemplate,
              example: [`${cleanBase}/feedback/demo-feedback-token`],
            },
          ],
        },
      ],
    };
  }

  async getFeedbackUtilityTemplateStatus({
    wabaId = '',
    accessToken = '',
    appSecret = '',
    templateName = 'apna_pos_order_feedback_utility',
  } = {}) {
    const activeWabaId = String(wabaId || this.getPlatformWabaId()).trim();
    const activeToken = String(accessToken || this.accessToken || '').trim();
    const activeSecret = String(appSecret || this.appSecret || '').trim();

    if (
      process.env.NODE_ENV === 'test' ||
      !activeToken ||
      activeToken === 'mock_token' ||
      activeToken === 'test_token'
    ) {
      return {
        success: true,
        name: templateName,
        category: 'UTILITY',
        language: 'en_US',
        status: 'APPROVED',
        wabaId: activeWabaId,
        isSimulated: true,
      };
    }

    const url = this.buildGraphUrl(`${activeWabaId}/message_templates`, {
      accessToken: activeToken,
      appSecret: activeSecret,
      queryParams: {
        name: templateName,
        fields: 'id,name,status,category,language,components',
        limit: 20,
      },
    });
    const res = await fetch(url, {
      method: 'GET',
      signal: AbortSignal.timeout(10000),
      headers: { Authorization: `Bearer ${activeToken}` },
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new ApiError(
        res.status === 401 ? 409 : 502,
        this.formatMetaErrorMessage(data, 'Could not fetch Meta template status.')
      );
    }
    const list = Array.isArray(data?.data) ? data.data : [];
    const matched =
      list.find((t) => t.name === templateName && t.language === 'en_US') ||
      list.find((t) => t.name === templateName && t.language === 'en') ||
      list[0] ||
      null;

    return {
      success: true,
      id: matched?.id || '',
      name: matched?.name || templateName,
      category: matched?.category || 'UTILITY',
      language: matched?.language || 'en_US',
      status: matched?.status || 'NOT_SUBMITTED',
      wabaId: activeWabaId,
      isSimulated: false,
    };
  }

  /**
   * Ensure the Meta UTILITY template 'apna_pos_order_feedback_utility' is registered
   * on the selected WABA (defaults to Apna POSS Official WABA 2525727467906581).
   */
  async ensureFeedbackUtilityTemplate({
    wabaId = '',
    accessToken = '',
    appSecret = '',
    templateName = 'apna_pos_order_feedback_utility',
  } = {}) {
    const activeWabaId = String(wabaId || this.getPlatformWabaId()).trim();
    const activeToken = String(accessToken || this.accessToken || '').trim();
    const activeSecret = String(appSecret || this.appSecret || '').trim();

    if (
      process.env.NODE_ENV === 'test' ||
      !activeToken ||
      activeToken === 'mock_token' ||
      activeToken === 'test_token'
    ) {
      return {
        success: true,
        id: `tpl_sim_${Date.now()}`,
        name: templateName,
        category: 'UTILITY',
        language: 'en_US',
        status: 'APPROVED',
        wabaId: activeWabaId,
        action: 'simulated_approved',
        isSimulated: true,
      };
    }

    const existing = await this.getFeedbackUtilityTemplateStatus({
      wabaId: activeWabaId,
      accessToken: activeToken,
      appSecret: activeSecret,
      templateName,
    });
    if (existing.status && existing.status !== 'NOT_SUBMITTED') {
      return { ...existing, action: 'existing' };
    }

    const spec = this.getFeedbackUtilityTemplateSpec({ templateName });
    const url = this.buildGraphUrl(`${activeWabaId}/message_templates`, {
      accessToken: activeToken,
      appSecret: activeSecret,
    });
    const res = await fetch(url, {
      method: 'POST',
      signal: AbortSignal.timeout(12000),
      headers: {
        Authorization: `Bearer ${activeToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        name: spec.name,
        language: spec.language,
        category: 'UTILITY',
        allow_category_change: false,
        components: spec.components,
      }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data?.id) {
      throw new ApiError(
        502,
        this.formatMetaErrorMessage(
          data,
          'Meta rejected feedback UTILITY template submission.'
        )
      );
    }

    return {
      success: true,
      id: data.id,
      name: spec.name,
      category: data.category || 'UTILITY',
      language: spec.language,
      status: data.status || 'PENDING',
      wabaId: activeWabaId,
      action: 'submitted',
      isSimulated: false,
    };
  }

  /**
   * Dispatch post-billing Feedback Request via Meta UTILITY template
   * ('apna_pos_order_feedback_utility') with dynamic reward & Google Review bonus amount
   * and 'Share Feedback' URL button.
   */
  async sendFeedbackUtilityMessage({
    to,
    customerName = 'Valued Customer',
    businessName = 'Apna POS',
    rewardBenefitText = 'priority customer rewards',
    feedbackToken = '',
    feedbackUrl = '',
    templateName = 'apna_pos_order_feedback_utility',
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const normalizedPhone = this.normalizePhoneNumber(to);
    if (!this.isValidPhoneNumber(normalizedPhone)) {
      throw ApiError.badRequest(
        `Invalid customer WhatsApp phone number: ${to}`,
        null,
        'INVALID_PHONE_NUMBER'
      );
    }

    const cleanCustomerName = this._sanitizeTemplateParam(
      customerName,
      'Valued Customer'
    );
    const cleanBusinessName = this._sanitizeTemplateParam(
      businessName,
      'Apna POS'
    );
    const cleanRewardText = this._sanitizeTemplateParam(
      rewardBenefitText,
      'exclusive rewards'
    );
    const cleanToken = String(feedbackToken || '').trim();
    const resolvedLink =
      String(feedbackUrl || '').trim() ||
      `https://apnaposs.vercel.app/feedback/${cleanToken}`;

    const {
      cleanOverridePhoneId,
      hasPartialOverride,
      activePhoneNumberId,
      activeAccessToken,
      activeAppSecret,
    } = this._resolveDispatchCredentials({
      phoneNumberId,
      accessToken,
      appSecret,
    });

    if (
      process.env.NODE_ENV === 'test' ||
      !activeAccessToken ||
      activeAccessToken === 'mock_token' ||
      activeAccessToken === 'test_token'
    ) {
      return {
        success: true,
        messageId: `wamid.fb${Date.now()}${Math.floor(Math.random() * 100000)}==`,
        recipient: normalizedPhone,
        isSimulated: true,
        via: 'simulated',
        templateName,
        whatsappPhoneNumberId: activePhoneNumberId || '',
      };
    }

    if (hasPartialOverride) {
      return {
        success: false,
        recipient: normalizedPhone,
        errorCode: 'INCOMPLETE_WHATSAPP_CREDENTIALS',
        error:
          'Store WhatsApp credentials are incomplete: both Phone Number ID and Access Token are required.',
        whatsappPhoneNumberId: cleanOverridePhoneId || '',
        attempts: [],
      };
    }

    if (!activePhoneNumberId) {
      return {
        success: false,
        recipient: normalizedPhone,
        errorCode: 'MISSING_PHONE_NUMBER_ID',
        error: 'WhatsApp Phone Number ID is not configured.',
        whatsappPhoneNumberId: '',
        attempts: [],
      };
    }

    const url = this.buildGraphUrl(`${activePhoneNumberId}/messages`, {
      accessToken: activeAccessToken,
      appSecret: activeAppSecret,
    });

    const bodyParams = [
      { type: 'text', text: cleanCustomerName },
      { type: 'text', text: cleanBusinessName },
      { type: 'text', text: cleanRewardText },
    ];

    const textBody = `Hi ${cleanCustomerName},\n\nYour recent order with ${cleanBusinessName} has been successfully completed.\n\nYou are eligible for ${cleanRewardText} upon submitting feedback for this order.\n\nShare Feedback: ${resolvedLink}\n\nThank you!`;

    const templateCandidates = ['en_US', 'en'].map((lang) => ({
      name: templateName,
      lang,
      parameters: bodyParams,
      buttonToken: cleanToken,
    }));

    return this._dispatchMetaTemplatesAndText({
      url,
      activePhoneNumberId,
      activeAccessToken,
      normalizedPhone,
      templateCandidates,
      logLabel: 'Post-billing feedback UTILITY request',
      preferTextWindowOnMissingTemplate: false,
      textBody,
      buildTemplatePayload: (t) => ({
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: normalizedPhone,
        type: 'template',
        template: {
          name: t.name,
          language: { code: t.lang },
          components: [
            {
              type: 'body',
              parameters: t.parameters,
            },
            ...(t.buttonToken
              ? [
                  {
                    type: 'button',
                    sub_type: 'url',
                    index: '0',
                    parameters: [{ type: 'text', text: t.buttonToken }],
                  },
                ]
              : []),
          ],
        },
      }),
    });
  }

  /**
   * Upload image buffer directly to Meta WhatsApp Cloud API Media endpoint
   * POST https://graph.facebook.com/v21.0/{phone_number_id}/media
   */
  async uploadMediaToMeta({
    fileBuffer,
    mimeType = 'image/jpeg',
    fileName = 'image.jpg',
    phoneNumberId = null,
    accessToken = null,
    appSecret = null,
  }) {
    const activePhoneNumberId = phoneNumberId || this.phoneNumberId;
    const activeAccessToken = accessToken || this.accessToken;
    const activeAppSecret = appSecret || this.appSecret;

    const formData = new FormData();
    formData.append('messaging_product', 'whatsapp');
    formData.append('type', mimeType);
    const blob = new Blob([fileBuffer], { type: mimeType });
    formData.append('file', blob, fileName);

    const uploadUrl = this.buildGraphUrl(`${activePhoneNumberId}/media`, {
      accessToken: activeAccessToken,
      appSecret: activeAppSecret,
    });
    const res = await fetch(uploadUrl, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${activeAccessToken}`,
      },
      body: formData,
    });

    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      console.error('[WhatsAppService] Meta media upload failed:', data);
      throw new Error(this.formatMetaErrorMessage(data, `Meta media upload failed: ${res.statusText}`));
    }

    return data.id;
  }

  /**
   * Download a media file (image/document/video) from Meta WhatsApp Cloud API using its mediaId
   * Step 1: GET https://graph.facebook.com/v21.0/{mediaId} to obtain the temporary direct download URL
   * Step 2: GET {directUrl} with Bearer token authorization to get raw binary buffer
   */
  async downloadMediaFromMeta(mediaId, accessToken = null, appSecret = null) {
    const token = accessToken || this.accessToken;
    const secret = appSecret || this.appSecret;
    if (!mediaId || !token || token === 'mock_token' || token === 'test_token') {
      return null;
    }

    try {
      // Step 1: Query Meta Graph API for media object metadata
      const metaUrl = this.buildGraphUrl(mediaId, {
        accessToken: token,
        appSecret: secret,
      });
      const metaRes = await fetch(metaUrl, {
        headers: {
          'Authorization': `Bearer ${token}`,
        },
      });

      if (!metaRes.ok) {
        const errText = await metaRes.text().catch(() => '');
        console.error(`[WhatsAppService] Failed to query media metadata for ${mediaId}:`, errText);
        return null;
      }

      const metaData = await metaRes.json();
      const directUrl = metaData.url;
      if (!directUrl) {
        console.error(`[WhatsAppService] No download URL returned for mediaId ${mediaId}`);
        return null;
      }

      // Step 2: Download raw binary bytes from Meta lookaside URL
      const downloadRes = await fetch(directUrl, {
        headers: {
          'Authorization': `Bearer ${token}`,
          'User-Agent': 'curl/7.68.0',
        },
      });

      if (!downloadRes.ok) {
        console.error(`[WhatsAppService] Failed to download media binary for ${mediaId}:`, downloadRes.statusText);
        return null;
      }

      const arrayBuffer = await downloadRes.arrayBuffer();
      return {
        buffer: Buffer.from(arrayBuffer),
        mimeType: metaData.mime_type || 'image/jpeg',
        fileSize: metaData.file_size,
        mediaId,
      };
    } catch (err) {
      console.error(`[WhatsAppService] Exception in downloadMediaFromMeta:`, err.message);
      return null;
    }
  }

  /**
   * Parse incoming messages from WhatsApp webhook payload
   */
  extractMessagesFromPayload(payload) {
    const incomingMessages = [];
    const seenMessageIds = new Set();
    if (!payload?.entry || !Array.isArray(payload.entry)) return incomingMessages;

    for (const entry of payload.entry) {
      if (!entry.changes || !Array.isArray(entry.changes)) continue;
      for (const change of entry.changes) {
        const val = change.value;
        if (!val) continue;

        const metadata = val.metadata || {};
        const phoneNumberId = metadata.phone_number_id || '';
        const displayPhoneNumber = metadata.display_phone_number || '';
        const contactsMap = {};
        if (Array.isArray(val.contacts)) {
          for (const c of val.contacts) {
            contactsMap[c.wa_id] = c.profile?.name || '';
          }
        }

        if (Array.isArray(val.messages)) {
          for (const msg of val.messages) {
            const rawMsgId = msg.id ? String(msg.id).trim() : '';
            if (rawMsgId) {
              if (seenMessageIds.has(rawMsgId)) continue;
              seenMessageIds.add(rawMsgId);
            }
            let bodyText = '';
            let mediaId = '';
            let mimeType = '';
            if (msg.type === 'text') {
              bodyText = msg.text?.body || '';
            } else if (msg.type === 'button') {
              bodyText = msg.button?.text || '';
            } else if (msg.type === 'interactive') {
              bodyText = msg.interactive?.button_reply?.title || msg.interactive?.list_reply?.title || '';
            } else if (msg.type === 'image') {
              bodyText = msg.image?.caption || '[Photo]';
              mediaId = msg.image?.id || '';
              mimeType = msg.image?.mime_type || 'image/jpeg';
            } else if (msg.type === 'document') {
              bodyText = msg.document?.caption || msg.document?.filename || '[Document]';
              mediaId = msg.document?.id || '';
              mimeType = msg.document?.mime_type || 'application/pdf';
            } else if (msg.type === 'audio' || msg.type === 'voice') {
              bodyText = '[Voice note]';
              mediaId = (msg.audio || msg.voice)?.id || '';
              mimeType = (msg.audio || msg.voice)?.mime_type || 'audio/ogg';
            } else if (msg.type === 'video') {
              bodyText = msg.video?.caption || '[Video]';
              mediaId = msg.video?.id || '';
              mimeType = msg.video?.mime_type || 'video/mp4';
            } else if (msg.type === 'location') {
              bodyText = `[Location: ${msg.location?.latitude}, ${msg.location?.longitude}]`;
            } else if (msg.type === 'reaction') {
              bodyText = msg.reaction?.emoji || '[Reaction]';
            } else {
              bodyText = `[${msg.type || 'Message'}]`;
            }

            incomingMessages.push({
              phoneNumberId,
              displayPhoneNumber,
              from: msg.from, // e.g. "919709593705"
              customerName: contactsMap[msg.from] || '',
              messageId: msg.id,
              timestamp: msg.timestamp ? new Date(Number(msg.timestamp) * 1000) : new Date(),
              type: msg.type || 'text',
              body: bodyText,
              mediaId,
              mimeType,
            });
          }
        }
      }
    }
    return incomingMessages;
  }
}

module.exports = new WhatsAppService();
