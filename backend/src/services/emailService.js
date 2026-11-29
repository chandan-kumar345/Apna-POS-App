const fs = require('fs');
const path = require('path');
const nodemailer = require('nodemailer');
const env = require('../config/env');

class EmailService {
  constructor() {
    this.transporter = null;
    this._initTransporter();
  }

  _getSmtpConfig() {
    const user = (process.env.SMTP_USER || env.SMTP_USER || '').trim();
    const pass = (process.env.SMTP_PASS || env.SMTP_PASS || '').trim();
    const host = (process.env.SMTP_HOST || env.SMTP_HOST || 'smtp.gmail.com').trim();
    const port = Number(process.env.SMTP_PORT || env.SMTP_PORT || 587);
    const secure = (process.env.SMTP_SECURE || String(env.SMTP_SECURE)) === 'true';
    return { user, pass, host, port, secure };
  }

  _buildTransport(host, port, secure, user, pass) {
    return nodemailer.createTransport({
      host,
      port,
      secure,
      auth: { user, pass },
      connectionTimeout: 15000,
      greetingTimeout: 12000,
      socketTimeout: 15000,
      tls: { rejectUnauthorized: false },
    });
  }

  _getTransporter() {
    const { user, pass, host, port, secure } = this._getSmtpConfig();
    if (user && pass) {
      return this._buildTransport(host, port, secure, user, pass);
    }
    return null;
  }

  _getTransportCandidates() {
    const { user, pass, host, port, secure } = this._getSmtpConfig();
    if (!user || !pass) return [];

    const candidates = [{ port, secure, label: `${host}:${port} (${secure ? 'SSL' : 'STARTTLS'})` }];
    if (host.toLowerCase().includes('gmail.com')) {
      const altPort = port === 465 ? 587 : 465;
      const altSecure = altPort === 465;
      candidates.push({
        port: altPort,
        secure: altSecure,
        label: `${host}:${altPort} (${altSecure ? 'SSL' : 'STARTTLS'} fallback)`,
      });
    }
    return candidates.map((c) => ({
      ...c,
      transporter: this._buildTransport(host, c.port, c.secure, user, pass),
    }));
  }

  _initTransporter() {
    this.transporter = this._getTransporter();
    const { user } = this._getSmtpConfig();
    if (this.transporter) {
      console.log(`[EmailService] SMTP Transporter ready for user: ${user}`);
    } else {
      console.log(`[EmailService] SMTP credentials (SMTP_USER/SMTP_PASS) not configured in .env. Real emails require Gmail App Password.`);
    }
  }

  _resolveLogoAttachment() {
    const candidatePaths = [
      path.resolve(__dirname, '../../public/apna_pos_logo.png'),
      path.resolve(__dirname, '../../../assets/images/apna_pos_new_logo.png'),
      path.resolve(__dirname, '../../../assets/images/apna_pos_brand_logo.png'),
      path.resolve(__dirname, '../../../assets/images/logo.png'),
      path.resolve(__dirname, '../../../assets/images/logoq.png'),
    ];
    for (const logoPath of candidatePaths) {
      try {
        if (fs.existsSync(logoPath)) {
          return {
            filename: 'apna_pos_logo.png',
            path: logoPath,
            cid: 'apna_pos_logo',
          };
        }
      } catch (_) {}
    }
    return null;
  }

  async _sendMailWithRetry(mailOptions) {
    const candidates = this._getTransportCandidates();
    if (!candidates.length) {
      return {
        sent: false,
        configured: false,
        error: 'SMTP credentials (SMTP_USER/SMTP_PASS) are not configured on the server.',
      };
    }

    let lastError = null;
    for (const candidate of candidates) {
      try {
        const info = await candidate.transporter.sendMail(mailOptions);
        console.log(`[EmailService] Sent via ${candidate.label} -> MessageId: ${info.messageId} to ${mailOptions.to}`);
        return {
          sent: true,
          configured: true,
          messageId: info.messageId,
          transport: candidate.label,
        };
      } catch (err) {
        lastError = err;
        console.warn(`[EmailService] ${candidate.label} failed: ${err.message}`);
      }
    }

    return {
      sent: false,
      configured: true,
      error: lastError?.message || 'Failed to deliver email via Gmail SMTP.',
    };
  }

  _escapeHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  /**
   * Build responsive, Gmail & Outlook compatible HTML template for OTP verification emails.
   */
  buildOtpEmailTemplate({ otp, recipientEmail, purpose = 'verification', senderEmail = 'sooftcode@gmail.com' }) {
    const cleanOtp = String(otp || '').trim();
    const safeRecipient = this._escapeHtml(recipientEmail);
    const safeSender = this._escapeHtml(senderEmail);
    const digits = cleanOtp.split('');
    const normalizedPurpose = String(purpose || 'verification').trim().toLowerCase();

    const isPasswordReset = normalizedPurpose.includes('forgot') || normalizedPurpose.includes('reset');
    const isRegistration = normalizedPurpose.includes('sign') || normalizedPurpose.includes('reg');

    const titleBadge = isPasswordReset
      ? 'PASSWORD RESET VERIFICATION'
      : isRegistration
        ? 'NEW ACCOUNT VERIFICATION'
        : 'SECURE VERIFICATION CODE';
    const heading = isPasswordReset
      ? 'Reset Your Apna POS Password'
      : isRegistration
        ? 'Verify Your Email Address'
        : 'Confirm Your Apna POS Action';
    const introCopy = isPasswordReset
      ? 'We received a password reset request for your <strong>Apna POS</strong> account. Enter the 4-digit security code below to set a new password.'
      : isRegistration
        ? 'Welcome to <strong>Apna POS</strong>! Enter the 4-digit verification code below to confirm your email address and activate your restaurant account.'
        : 'Please enter the 4-digit security code below in the <strong>Apna POS</strong> app to complete your verification.';
    const stepThree = isPasswordReset
      ? 'Create a strong new password to regain instant access to your POS.'
      : 'Complete your restaurant setup and start managing orders & billing.';

    const sentTime = new Date().toLocaleString('en-IN', {
      timeZone: 'Asia/Kolkata',
      dateStyle: 'medium',
      timeStyle: 'short',
    });

    const digitCells = digits
      .map(
        (d) => `
          <td align="center" style="padding: 0 6px;">
            <div style="width: 54px; height: 62px; line-height: 62px; background-color: #FFFFFF; border: 2px solid #2563EB; border-radius: 14px; font-family: 'Segoe UI', Roboto, Arial, sans-serif; font-size: 32px; font-weight: 800; color: #0B2559; text-align: center; box-shadow: 0 4px 12px rgba(37, 99, 235, 0.14);">${d}</div>
          </td>
        `
      )
      .join('');

    const logoAttachment = this._resolveLogoAttachment();
    const logoSrc = logoAttachment
      ? 'cid:apna_pos_logo'
      : 'https://img.icons8.com/fluency/96/point-of-sale.png';

    const subject = isPasswordReset
      ? `${cleanOtp} is your Apna POS password reset OTP`
      : `${cleanOtp} is your Apna POS verification OTP`;

    const text = `Your Apna POS verification code is ${cleanOtp}. It is valid for 5 minutes. Do not share this code with anyone. Sent from ${senderEmail}.`;

    const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${heading}</title>
</head>
<body style="margin: 0; padding: 0; background-color: #EEF2F7; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #0F172A;">
  <div style="display: none; max-height: 0; overflow: hidden; opacity: 0; mso-hide: all;">
    Your Apna POS verification code is ${cleanOtp}. Valid for 5 minutes.
  </div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#EEF2F7" style="background-color: #EEF2F7; padding: 28px 14px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width: 560px; background-color: #FFFFFF; border-radius: 22px; overflow: hidden; border: 1px solid #DBE3EF; box-shadow: 0 14px 36px rgba(15, 23, 42, 0.10);">
          <!-- Hero Brand Header -->
          <tr>
            <td bgcolor="#091D42" style="background: linear-gradient(135deg, #06132E 0%, #0D2D6B 55%, #1D4ED8 100%); padding: 28px 24px 24px 24px; text-align: center;">
              <table role="presentation" align="center" cellspacing="0" cellpadding="0" border="0" style="margin: 0 auto 14px auto;">
                <tr>
                  <td align="center" bgcolor="#FFFFFF" style="background-color: #FFFFFF; border-radius: 18px; padding: 12px 20px; border: 1px solid rgba(255,255,255,0.22); box-shadow: 0 6px 18px rgba(0, 0, 0, 0.20);">
                    <img src="${logoSrc}" alt="Apna POS" width="124" style="display: block; width: 124px; max-width: 100%; height: auto; border: 0;" />
                  </td>
                </tr>
              </table>
              <span style="display: inline-block; background-color: rgba(255, 255, 255, 0.14); border: 1px solid rgba(147, 197, 253, 0.45); color: #E0F2FE; font-size: 11px; font-weight: 800; letter-spacing: 1.4px; text-transform: uppercase; padding: 6px 14px; border-radius: 999px;">
                ${titleBadge}
              </span>
            </td>
          </tr>

          <!-- Main Body -->
          <tr>
            <td style="padding: 30px 28px 24px 28px;">
              <h1 style="margin: 0 0 10px 0; font-size: 22px; line-height: 1.3; font-weight: 800; color: #090D16; text-align: center;">
                ${heading}
              </h1>
              <p style="margin: 0 0 22px 0; font-size: 14.5px; line-height: 1.6; color: #475569; text-align: center;">
                ${introCopy}
              </p>

              <!-- Highlighted Split OTP Container -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#EFF6FF" style="background-color: #EFF6FF; border: 1.5px solid #BFDBFE; border-radius: 18px; margin-bottom: 24px;">
                <tr>
                  <td align="center" style="padding: 22px 16px;">
                    <div style="font-size: 11.5px; font-weight: 800; letter-spacing: 1.5px; text-transform: uppercase; color: #1D4ED8; margin-bottom: 14px;">
                      ONE-TIME PASSCODE (OTP)
                    </div>
                    <table role="presentation" align="center" cellspacing="0" cellpadding="0" border="0" style="margin: 0 auto 16px auto;">
                      <tr>
                        ${digitCells}
                      </tr>
                    </table>
                    <div style="font-size: 12px; color: #334155; font-weight: 600; margin-bottom: 12px;">
                      Code: <strong style="font-family: 'Courier New', Courier, monospace; font-size: 14px; color: #0F172A; letter-spacing: 2px;">${cleanOtp}</strong>
                    </div>
                    <span style="display: inline-block; background-color: #FEF3C7; border: 1px solid #FDE68A; color: #92400E; font-size: 12px; font-weight: 700; padding: 5px 14px; border-radius: 999px;">
                      &#9201; Valid for 5 minutes &bull; Single-use only
                    </span>
                  </td>
                </tr>
              </table>

              <!-- Account & Request Details Pill -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#F8FAFC" style="background-color: #F8FAFC; border: 1px solid #E2E8F0; border-radius: 12px; margin-bottom: 22px;">
                <tr>
                  <td align="left" style="padding: 12px 16px; font-size: 12.5px; color: #0F172A; font-weight: 700; border-bottom: 1px solid #E2E8F0;">
                    Account Email
                  </td>
                  <td align="right" style="padding: 12px 16px; font-size: 12.5px; color: #1D4ED8; font-weight: 700; border-bottom: 1px solid #E2E8F0; word-break: break-all;">
                    ${safeRecipient}
                  </td>
                </tr>
                <tr>
                  <td align="left" style="padding: 12px 16px; font-size: 12.5px; color: #0F172A; font-weight: 700;">
                    Requested At
                  </td>
                  <td align="right" style="padding: 12px 16px; font-size: 12.5px; color: #334155; font-weight: 600;">
                    ${sentTime} IST
                  </td>
                </tr>
              </table>

              <!-- Quick Steps -->
              <div style="font-size: 13.5px; font-weight: 800; color: #0F172A; margin-bottom: 10px;">
                How to verify:
              </div>
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin-bottom: 22px;">
                <tr>
                  <td width="30" valign="top" style="padding-bottom: 9px;">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">1</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155; padding-bottom: 9px;">
                    Return to the <strong>Apna POS</strong> verification screen.
                  </td>
                </tr>
                <tr>
                  <td width="30" valign="top" style="padding-bottom: 9px;">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">2</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155; padding-bottom: 9px;">
                    Type the 4-digit passcode <strong>${cleanOtp}</strong> and tap Verify.
                  </td>
                </tr>
                <tr>
                  <td width="30" valign="top">
                    <div style="width: 22px; height: 22px; line-height: 22px; background-color: #1D4ED8; color: #FFFFFF; border-radius: 50%; text-align: center; font-size: 11.5px; font-weight: 800;">3</div>
                  </td>
                  <td style="font-size: 13px; line-height: 1.5; color: #334155;">
                    ${stepThree}
                  </td>
                </tr>
              </table>

              <!-- Security Warning Banner -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" bgcolor="#FEF2F2" style="background-color: #FEF2F2; border-left: 4px solid #DC2626; border-radius: 10px; margin-bottom: 18px;">
                <tr>
                  <td style="padding: 13px 15px; font-size: 12.5px; line-height: 1.5; color: #991B1B;">
                    <strong>&#128274; Security Notice:</strong> Never share this code with anyone. Apna POS team members will never call, message, or email you asking for your OTP.
                  </td>
                </tr>
              </table>

              <p style="margin: 0; font-size: 12.5px; line-height: 1.55; color: #64748B; text-align: center;">
                Didn't request this email? You can safely ignore it or contact support at
                <a href="mailto:${safeSender}" style="color: #1D4ED8; font-weight: 700; text-decoration: none;">${safeSender}</a>.
              </p>
            </td>
          </tr>

          <!-- Footer -->
          <tr>
            <td bgcolor="#F8FAFC" style="background-color: #F8FAFC; border-top: 1px solid #E2E8F0; padding: 18px 24px; text-align: center;">
              <div style="font-size: 12px; color: #475569; font-weight: 600; margin-bottom: 4px;">
                Dispatched securely from <strong>${safeSender}</strong> &bull; Apna POS
              </div>
              <div style="font-size: 11px; color: #94A3B8;">
                &copy; ${new Date().getFullYear()} Apna POS Technologies. All rights reserved.
              </div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;

    return {
      subject,
      text,
      html,
      attachments: logoAttachment ? [logoAttachment] : [],
    };
  }

  /**
   * Send OTP Verification Email from configured sender (sooftcode@gmail.com)
   */
  async sendOtpEmail({ to, otp, purpose = 'verification' }) {
    const cleanRecipient = String(to || '').trim().toLowerCase();
    const { user } = this._getSmtpConfig();
    const senderEmail = user || 'sooftcode@gmail.com';
    const template = this.buildOtpEmailTemplate({
      otp,
      recipientEmail: cleanRecipient,
      purpose,
      senderEmail,
    });

    console.log(`[EmailService] Dispatching ${purpose} OTP email from ${senderEmail} to ${cleanRecipient}`);

    const result = await this._sendMailWithRetry({
      from: `Apna POS Security <${senderEmail}>`,
      replyTo: senderEmail,
      to: cleanRecipient,
      subject: template.subject,
      text: template.text,
      html: template.html,
      attachments: template.attachments,
    });

    return {
      ...result,
      sender: senderEmail,
      recipient: cleanRecipient,
    };
  }

  /**
   * Verify SMTP connection health
   */
  async testConnection() {
    const { user } = this._getSmtpConfig();
    const transporter = this._getTransporter();
    const recipient = process.env.LEAD_NOTIFICATION_EMAIL || env.LEAD_NOTIFICATION_EMAIL || 'sooftcode@gmail.com';
    if (!transporter) {
      return {
        configured: false,
        message: 'SMTP credentials missing. Set SMTP_USER and SMTP_PASS (Gmail 16-digit App Password) in backend/.env to receive real emails.',
        recipient,
      };
    }
    try {
      await transporter.verify();
      return {
        configured: true,
        verified: true,
        message: 'SMTP Connection Verified! Gmail SMTP is ready to deliver leads and OTP emails.',
        user,
        recipient,
      };
    } catch (err) {
      return {
        configured: true,
        verified: false,
        error: err.message,
        message: `SMTP Connection Failed: ${err.message}. Please check if 2-Step Verification is ON and you generated a 16-character Google App Password.`,
        recipient,
      };
    }
  }

  /**
   * Send Lead Notification Email to sooftcode@gmail.com
   */
  async sendLeadNotificationEmail(lead) {
    const recipientEmail = env.LEAD_NOTIFICATION_EMAIL || 'sooftcode@gmail.com';
    const cleanPhone = String(lead.phone || '').replace(/\D/g, '');
    const waPhone = cleanPhone.length === 10 ? `91${cleanPhone}` : cleanPhone;
    const receivedTime = new Date().toLocaleString('en-IN', {
      timeZone: 'Asia/Kolkata',
      dateStyle: 'full',
      timeStyle: 'medium',
    });

    const subject = `🚀 [Apna POS Lead] ${lead.restaurantName} is interested in ${lead.selectedPlan}`;
    const logoAttachment = this._resolveLogoAttachment();
    const logoSrc = logoAttachment
      ? 'cid:apna_pos_logo'
      : 'https://img.icons8.com/fluency/96/point-of-sale.png';

    const htmlContent = `
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #F1F5F9; margin: 0; padding: 24px; color: #1E293B; }
    .card { max-width: 620px; margin: 0 auto; background: #FFFFFF; border-radius: 16px; overflow: hidden; box-shadow: 0 10px 25px -5px rgba(0, 0, 0, 0.1), 0 8px 10px -6px rgba(0, 0, 0, 0.1); border: 1px solid #E2E8F0; }
    .header { background: linear-gradient(135deg, #0F172A 0%, #1E3A8A 50%, #0369A1 100%); padding: 32px 28px; text-align: center; color: #FFFFFF; }
    .header-logo { display: inline-block; background: #FFFFFF; border-radius: 16px; padding: 10px 18px; margin-bottom: 14px; box-shadow: 0 6px 16px rgba(0, 0, 0, 0.2); }
    .header h1 { margin: 0; font-size: 24px; font-weight: 800; letter-spacing: -0.5px; }
    .header p { margin: 8px 0 0; font-size: 14px; opacity: 0.9; }
    .badge { display: inline-block; background: #22C55E; color: #FFFFFF; padding: 4px 12px; border-radius: 9999px; font-size: 12px; font-weight: 700; text-transform: uppercase; margin-top: 12px; }
    .content { padding: 28px; }
    .lead-box { background: #F8FAFC; border-radius: 12px; border: 1px solid #E2E8F0; padding: 20px; margin-bottom: 24px; }
    .row { display: flex; justify-content: space-between; padding: 10px 0; border-bottom: 1px solid #E2E8F0; font-size: 14px; }
    .row:last-child { border-bottom: none; }
    .label { font-weight: 600; color: #64748B; width: 38%; }
    .val { font-weight: 700; color: #0F172A; width: 62%; text-align: right; word-break: break-word; }
    .cta-container { display: flex; gap: 12px; margin-top: 24px; }
    .btn { display: inline-block; flex: 1; text-align: center; padding: 14px 20px; border-radius: 10px; font-weight: 700; font-size: 14px; text-decoration: none; }
    .btn-wa { background: #25D366; color: #FFFFFF; }
    .btn-call { background: #0284C7; color: #FFFFFF; }
    .footer { padding: 20px 28px; background: #F8FAFC; border-top: 1px solid #E2E8F0; text-align: center; font-size: 12px; color: #94A3B8; }
  </style>
</head>
<body>
  <div class="card">
    <div class="header">
      <div class="header-logo">
        <img src="${logoSrc}" alt="Apna POS" width="112" style="display: block; width: 112px; max-width: 100%; height: auto; border: 0;" />
      </div>
      <h1>🚀 New Subscription Inquiry!</h1>
      <p>A restaurant owner just clicked <strong>"I'm Interested"</strong> on Apna POS</p>
      <div class="badge">Hot Lead • Respond Quickly</div>
    </div>
    
    <div class="content">
      <div class="lead-box">
        <div class="row">
          <div class="label">🏢 Restaurant / Business:</div>
          <div class="val">${lead.restaurantName || 'N/A'}</div>
        </div>
        <div class="row">
          <div class="label">👤 Contact Person:</div>
          <div class="val">${lead.contactPerson || 'N/A'}</div>
        </div>
        <div class="row">
          <div class="label">📞 Mobile Number:</div>
          <div class="val"><a href="tel:${lead.phone}" style="color: #0284C7; text-decoration: none;">${lead.phone}</a></div>
        </div>
        <div class="row">
          <div class="label">✉️ Email ID:</div>
          <div class="val">${lead.email || 'Not Provided'}</div>
        </div>
        <div class="row">
          <div class="label">💎 Selected Plan:</div>
          <div class="val" style="color: #0284C7;">${lead.selectedPlan || 'Growth / Pro Plan'}</div>
        </div>
        <div class="row">
          <div class="label">🔄 Billing Cycle:</div>
          <div class="val" style="text-transform: capitalize;">${lead.billingCycle || 'Annual'}</div>
        </div>
        <div class="row">
          <div class="label">🎯 Inquired From:</div>
          <div class="val" style="text-transform: uppercase;">${lead.sourceFeature || 'SUBSCRIPTION_SCREEN'}</div>
        </div>
        ${lead.notes ? `
        <div class="row">
          <div class="label">📝 Customer Notes:</div>
          <div class="val" style="font-weight: 500;">${lead.notes}</div>
        </div>
        ` : ''}
        <div class="row">
          <div class="label">⏰ Time of Lead:</div>
          <div class="val" style="font-size: 12px; font-weight: 500;">${receivedTime}</div>
        </div>
      </div>

      <table width="100%" cellpadding="0" cellspacing="0" style="margin-top: 16px;">
        <tr>
          <td width="48%" align="center">
            <a href="https://wa.me/${waPhone}?text=Hello%20${encodeURIComponent(lead.contactPerson || lead.restaurantName)}%2C%20thank%20you%20for%20your%20interest%20in%20Apna%20POS%20${encodeURIComponent(lead.selectedPlan)}.%20How%20can%20I%20help%20you%20today%3F" style="display: block; background: #25D366; color: #FFFFFF; text-decoration: none; padding: 12px 18px; border-radius: 8px; font-weight: bold; font-size: 13px; text-align: center;">💬 WhatsApp Lead</a>
          </td>
          <td width="4%"></td>
          <td width="48%" align="center">
            <a href="tel:${lead.phone}" style="display: block; background: #0284C7; color: #FFFFFF; text-decoration: none; padding: 12px 18px; border-radius: 8px; font-weight: bold; font-size: 13px; text-align: center;">📞 Call Customer</a>
          </td>
        </tr>
      </table>
    </div>

    <div class="footer">
      This lead was automatically generated from Apna POS Application for <strong>${recipientEmail}</strong>.<br>
      © ${new Date().getFullYear()} Apna POS Technologies. All rights reserved.
    </div>
  </div>
</body>
</html>
    `;

    console.log(`[EmailService] Dispatching lead email for "${lead.restaurantName}" to: ${recipientEmail}`);

    const { user } = this._getSmtpConfig();
    const fromAddress = process.env.SMTP_FROM || env.SMTP_FROM || `Apna POS Leads <${user || 'sooftcode@gmail.com'}>`;
    const result = await this._sendMailWithRetry({
      from: fromAddress,
      to: recipientEmail,
      subject,
      html: htmlContent,
      attachments: logoAttachment ? [logoAttachment] : [],
    });

    if (result.sent) {
      return { sent: true, messageId: result.messageId, recipient: recipientEmail };
    }
    if (!result.configured) {
      console.log(`[EmailService] Simulated Email Dispatched (SMTP credentials not configured in .env):`);
      console.log(`To: ${recipientEmail}`);
      console.log(`Subject: ${subject}`);
      console.log(`Phone: ${lead.phone} | Plan: ${lead.selectedPlan} | Source: ${lead.sourceFeature}`);
      return { sent: true, simulated: true, recipient: recipientEmail };
    }
    return { sent: false, error: result.error, recipient: recipientEmail };
  }
}

module.exports = new EmailService();
