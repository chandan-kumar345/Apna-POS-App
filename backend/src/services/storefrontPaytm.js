const crypto = require('crypto');
const checksum = require('paytmchecksum');
const Account = require('../models/StorefrontUpiAccount');
const env = require('../config/env');
const ApiError = require('../utils/ApiError');
const { validateUpiVpa } = require('./paymentSettingsService');

function environment(preferredEnv) {
  const candidate = String(preferredEnv || process.env.STOREFRONT_PAYTM_ENV || 'production').trim().toLowerCase();
  if (!['staging', 'production'].includes(candidate)) {
    return 'production';
  }
  return candidate;
}

function encryptionKey() {
  const hex = (process.env.STOREFRONT_PAYTM_ENCRYPTION_KEY || '').trim();
  if (/^[0-9a-f]{64}$/i.test(hex)) {
    return Buffer.from(hex, 'hex');
  }
  const secret = String(process.env.JWT_ACCESS_SECRET || env.JWT_ACCESS_SECRET || 'apna-pos-storefront-upi-key');
  return crypto.createHash('sha256').update(`paytm-upi:${secret}`).digest();
}

function callbackUrl(reqOrigin = '') {
  const configured = String(process.env.STOREFRONT_PAYTM_CALLBACK_URL || '').trim();
  if (/^https?:\/\//i.test(configured)) {
    return configured;
  }
  const base = String(
    process.env.META_PUBLIC_BASE_URL ||
    process.env.RENDER_EXTERNAL_URL ||
    process.env.API_PUBLIC_URL ||
    reqOrigin ||
    ''
  ).trim().replace(/\/+$/, '');
  if (/^https?:\/\//i.test(base)) {
    return `${base}/api/v1/storefront/paytm/callback`;
  }
  return 'https://apnapos.app/api/v1/storefront/paytm/callback';
}

function aad(account) {
  return Buffer.from([account.businessId, account.environment, account.mid, account.upiId].join('|'));
}

function packKey(account, merchantKey) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', encryptionKey(), iv);
  cipher.setAAD(aad(account));
  const ciphertext = Buffer.concat([cipher.update(merchantKey, 'utf8'), cipher.final()]);
  return Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64');
}

function unpackKey(account) {
  const blob = Buffer.from(account.encryptedKey, 'base64');
  const cipher = crypto.createDecipheriv('aes-256-gcm', encryptionKey(), blob.subarray(0, 12));
  cipher.setAAD(aad(account));
  cipher.setAuthTag(blob.subarray(12, 28));
  return Buffer.concat([cipher.update(blob.subarray(28)), cipher.final()]).toString('utf8');
}

function extractRawJsonValue(rawText, key) {
  if (typeof rawText !== 'string' || !rawText) return '';
  const match = new RegExp(`"${key}"\\s*:\\s*\\{`).exec(rawText);
  if (!match) return '';
  let idx = match.index + match[0].length - 1;
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = idx; i < rawText.length; i++) {
    const ch = rawText[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch === '\\') {
        escaped = true;
      } else if (ch === '"') {
        inString = false;
      }
      continue;
    }
    if (ch === '"') {
      inString = true;
      continue;
    }
    if (ch === '{') depth++;
    if (ch === '}') {
      depth--;
      if (depth === 0) {
        return rawText.slice(idx, i + 1);
      }
    }
  }
  return '';
}

function verifiedSignature(body, key, signature, rawBody = '') {
  if (typeof signature !== 'string' || !signature.trim()) return false;
  try {
    if (rawBody && checksum.verifySignature(rawBody, key, signature) === true) {
      return true;
    }
    if (typeof body === 'string') {
      return checksum.verifySignature(body, key, signature) === true;
    }
    if (body && typeof body === 'object') {
      if (checksum.verifySignature({ ...body }, key, signature) === true) {
        return true;
      }
      return checksum.verifySignature(JSON.stringify(body), key, signature) === true;
    }
  } catch (_) {
    return false;
  }
  return false;
}

async function post(url, head, body) {
  let rawText = '';
  let statusCode = 0;
  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ head, body }),
      signal: AbortSignal.timeout(12000),
      redirect: 'error',
    });
    statusCode = response.status;
    rawText = await response.text();
    const result = JSON.parse(rawText);
    if (response.ok && result && result.body) {
      result.__rawBody = extractRawJsonValue(rawText, 'body');
      return result;
    }
    const msg = result?.body?.resultInfo?.resultMsg;
    if (msg) {
      throw new ApiError(502, `Paytm error (${statusCode}): ${msg}`);
    }
  } catch (err) {
    if (err instanceof ApiError) throw err;
    /* Never leak gateway tokens or merchant credentials in errors. */
  }
  throw new ApiError(502, 'Paytm could not be reached. Please verify your MID, merchant key, and network.');
}

function paise(value) {
  if (value == null) return null;
  if (!/^\d{1,10}(?:\.\d{1,2})?$/.test(String(value))) return null;
  return Math.round(Number(value) * 100);
}

function validatePaytmUpiUri(uriString, expectedAmountPaise) {
  let uri;
  try {
    uri = new URL(uriString);
  } catch (_) {
    throw new ApiError(502, 'Invalid Paytm UPI link returned by gateway.');
  }
  const param = (key) => (uri.searchParams.getAll(key).length === 1 ? uri.searchParams.get(key) : null);
  const pa = param('pa');
  const vpaCheck = validateUpiVpa(pa || '');
  const linkAmount = paise(param('am'));
  if (
    uri.protocol !== 'upi:' ||
    uri.host !== 'pay' ||
    uri.username ||
    uri.password ||
    uri.pathname ||
    !vpaCheck.valid ||
    (linkAmount !== null && linkAmount !== expectedAmountPaise) ||
    (param('cu') && param('cu').toUpperCase() !== 'INR')
  ) {
    throw ApiError.conflict('The Paytm UPI payment link failed integrity validation.');
  }
  return {
    paymentUri: uriString,
    gatewayVpa: vpaCheck.normalizedVpa,
  };
}

async function createLink(account, key, orderId, amount, customerId, { reqOrigin = '' } = {}) {
  const staging = account.environment === 'staging';
  const secureBase = staging ? 'https://securestage.paytmpayments.com' : 'https://secure.paytmpayments.com';
  const gwBase = staging ? 'https://securegw-stage.paytmpayments.in' : 'https://securegw.paytmpayments.in';
  const mid = account.mid;
  const query = '?' + new URLSearchParams({ mid, orderId });
  const body = {
    requestType: 'Payment',
    mid,
    orderId,
    websiteName: staging ? 'WEBSTAGING' : 'DEFAULT',
    txnAmount: { value: (amount / 100).toFixed(2), currency: 'INR' },
    userInfo: { custId: String(customerId) },
    callbackUrl: callbackUrl(reqOrigin),
  };
  const init = await post(
    secureBase + '/theia/api/v1/initiateTransaction' + query,
    { signature: await checksum.generateSignature(JSON.stringify(body), key) },
    body
  );
  if (
    init.body.resultInfo?.resultStatus !== 'S' ||
    !init.body.txnToken ||
    !verifiedSignature(init.body, key, init.head?.signature, init.__rawBody)
  ) {
    const reason = init.body.resultInfo?.resultMsg ? ` (${init.body.resultInfo.resultMsg})` : '';
    throw new ApiError(502, `Paytm could not verify the merchant credentials${reason}.`);
  }

  // 1. Primary path: Paytm Native UPI Intent deep link
  try {
    const processResult = await post(
      secureBase + '/theia/api/v1/processTransaction' + query,
      { txnToken: init.body.txnToken, channelId: 'WAP' },
      { requestType: 'NATIVE', mid, orderId, paymentMode: 'UPI_INTENT' }
    );
    const info = processResult.body?.deepLinkInfo;
    if (info?.deepLink && (!info.orderId || info.orderId === orderId)) {
      const validated = validatePaytmUpiUri(info.deepLink, amount);
      return {
        paymentUri: validated.paymentUri,
        gatewayVpa: validated.gatewayVpa,
        gatewayQrId: orderId,
        qrImageUrl: '',
      };
    }
  } catch (_) {
    // Fall through to Paytm Dynamic QR API for merchants enabled on QR solutions.
  }

  // 2. Fallback path: Paytm Dynamic QR Code API
  const qrBody = {
    mid,
    orderId,
    amount: (amount / 100).toFixed(2),
    businessType: 'UPI_QR_CODE',
    posId: 'STOREFRONT',
  };
  const qrResult = await post(
    gwBase + '/paymentservices/qr/create',
    {
      clientId: 'C11',
      version: 'v1',
      requestTimestamp: String(Date.now()),
      channelId: 'WEB',
      signature: await checksum.generateSignature(JSON.stringify(qrBody), key),
    },
    qrBody
  );
  if (
    qrResult.body?.resultInfo?.resultStatus === 'S' &&
    verifiedSignature(qrResult.body, key, qrResult.head?.signature, qrResult.__rawBody) &&
    qrResult.body?.qrData
  ) {
    const validated = validatePaytmUpiUri(qrResult.body.qrData, amount);
    const rawImg = String(qrResult.body.image || '').trim();
    return {
      paymentUri: validated.paymentUri,
      gatewayVpa: validated.gatewayVpa,
      gatewayQrId: String(qrResult.body.qrCodeId || orderId),
      qrImageUrl: rawImg
        ? (rawImg.startsWith('data:') ? rawImg : `data:image/png;base64,${rawImg}`)
        : '',
    };
  }

  throw new ApiError(502, 'Paytm did not return a UPI intent link or dynamic QR for this merchant account.');
}

function maskMid(mid) {
  const s = String(mid || '').trim();
  if (s.length <= 6) return s;
  return `${s.slice(0, 4)}***${s.slice(-3)}`;
}

async function connect(businessId, { mid, merchantKey, upiId, environment: requestedEnv } = {}, { reqOrigin = '' } = {}) {
  const vpa = validateUpiVpa(upiId);
  const cleanMid = String(mid || '').trim();
  const cleanKey = String(merchantKey || '').trim();
  if (
    !vpa.valid ||
    !/^[A-Za-z0-9_-]{4,32}$/.test(cleanMid) ||
    Buffer.byteLength(cleanKey, 'utf8') !== 16
  ) {
    throw ApiError.badRequest('Enter a valid merchant UPI ID, Paytm MID, and 16-character merchant key.');
  }
  const targetEnv = environment(requestedEnv);
  const account = { businessId, mid: cleanMid, upiId: vpa.normalizedVpa, environment: targetEnv };
  const encryptedKey = packKey(account, cleanKey);
  // Verify live MID + checksum key pairing with a ₹1 setup link (never displayed or charged).
  const link = await createLink(
    account,
    cleanKey,
    'SETUP' + crypto.randomBytes(12).toString('hex'),
    100,
    businessId,
    { reqOrigin }
  );
  await Account.updateMany({ businessId, environment: { $ne: targetEnv } }, { $set: { isActive: false } });
  await Account.findOneAndUpdate(
    account,
    { $set: { encryptedKey, provider: 'paytm', gatewayVpa: link.gatewayVpa || '', isActive: true } },
    { upsert: true, new: true }
  );
  return {
    upiId: account.upiId,
    gatewayVpa: link.gatewayVpa || '',
    midMasked: maskMid(cleanMid),
    environment: targetEnv,
    provider: 'paytm',
    connected: true,
  };
}

async function statusInfo(businessId) {
  const account = await Account.findOne({ businessId, isActive: { $ne: false } }).sort({ updatedAt: -1 }).lean();
  if (!account) {
    return {
      connected: false,
      provider: 'paytm',
      environment: environment(),
      midMasked: '',
      upiId: '',
      gatewayVpa: '',
    };
  }
  return {
    connected: true,
    provider: account.provider || 'paytm',
    environment: account.environment,
    midMasked: maskMid(account.mid),
    upiId: account.upiId,
    gatewayVpa: account.gatewayVpa || '',
  };
}

async function disconnect(businessId) {
  await Account.deleteMany({ businessId });
  return {
    connected: false,
    provider: 'paytm',
    environment: environment(),
    midMasked: '',
    upiId: '',
    gatewayVpa: '',
  };
}

async function status(account, orderId, amount) {
  const key = unpackKey(account);
  const base = account.environment === 'staging' ? 'https://securegw-stage.paytmpayments.in' : 'https://securegw.paytmpayments.in';
  const request = { mid: account.mid, orderId };
  const response = await post(
    base + '/v3/order/status',
    { signature: await checksum.generateSignature(JSON.stringify(request), key) },
    request
  );
  const body = response.body;
  if (!verifiedSignature(body, key, response.head?.signature, response.__rawBody)) {
    throw new ApiError(502, 'Payment confirmation could not be authenticated.');
  }
  const state = body.resultInfo?.resultStatus;
  if (state === 'NO_RECORD_FOUND') return { status: 'unpaid' };
  if (body.orderId !== orderId || body.mid !== account.mid) {
    throw new ApiError(502, 'Payment confirmation did not match this merchant and order.');
  }
  if (state === 'PENDING') return { status: 'pending' };
  if (state === 'TXN_FAILURE') return { status: 'failed' };
  const modeOk = !body.paymentMode || /^(UPI|QR)/i.test(String(body.paymentMode));
  if (
    state !== 'TXN_SUCCESS' ||
    !modeOk ||
    paise(body.txnAmount) !== amount ||
    (body.currency && body.currency !== 'INR') ||
    (body.refundAmt && paise(body.refundAmt) !== 0) ||
    typeof body.txnId !== 'string' ||
    !body.txnId.trim()
  ) {
    throw new ApiError(502, 'Paytm has not confirmed the full UPI payment for this order.');
  }
  return {
    status: 'paid',
    transactionId: body.txnId.trim(),
    bankTxnId: typeof body.bankTxnId === 'string' ? body.bankTxnId.trim() : '',
    vpa: account.gatewayVpa || account.upiId || '',
  };
}

module.exports = {
  connect,
  disconnect,
  statusInfo,
  environment,
  status,
  verifiedSignature,
  unpackKey,
  createLink,
  maskMid,
};
