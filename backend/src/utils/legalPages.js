const PAGES = {
  'privacy-policy': {
    title: 'Privacy Policy — Apna POS',
    heading: 'Privacy Policy',
    updated: 'December 1, 2026',
    intro:
      'Apna POS ("Platform Provider", "we", "us"), operated by Sooftcode, provides multi-tenant point-of-sale, billing, loyalty, and WhatsApp Business messaging software for restaurants and retail merchants.',
    sections: [
      {
        heading: '1. Data We Process',
        items: [
          'Merchant account details: business name, owner/staff name, email address, phone number, GSTIN, and outlet settings.',
          'WhatsApp Business integration data: WhatsApp Business Account (WABA) ID, Phone Number ID, display phone number, message templates, delivery statuses, and customer conversation threads initiated through Meta WhatsApp Cloud API.',
          'Operational POS data: orders, digital bills (eBills), loyalty balances, and customer phone numbers entered or messaged by the merchant.',
        ],
      },
      {
        heading: '2. How We Use Information',
        items: [
          'Authenticate merchant admins during Meta Embedded Signup and connect their own WhatsApp Business Account to their isolated Apna POS tenant.',
          'Send order confirmations, digital bill receipts, loyalty alerts, OTPs, and customer-authorized WhatsApp responses.',
          'Maintain service security, webhook signature verification, and statutory billing records.',
        ],
      },
      {
        heading: '3. Data Segregation & No Selling of Data',
        items: [
          'Each merchant operates inside an isolated tenant boundary scoped by authoritative business ID.',
          'Apna POS never sells, rents, licenses, or shares merchant or customer phone numbers, messages, or sales metrics with third-party advertisers or competing businesses.',
          'Meta API access tokens are stored server-side only and are never exposed in public browser pages or client status payloads.',
        ],
      },
      {
        heading: '4. Data Retention & Security',
        items: [
          'Traffic is encrypted in transit using HTTPS/TLS. Statutory tax/GST invoice archives follow applicable Indian retention laws.',
          'Compliance framework: Digital Personal Data Protection Act, 2023 (India DPDP Act) and Information Technology Act, 2000.',
        ],
      },
      {
        heading: '5. Contact & Data Protection Officer',
        items: [
          'Support email: sooftcode@gmail.com',
          'Data Protection Officer: Chandan Yaduvanshi (chandanyaduvanshi190@gmail.com), New Delhi, India',
        ],
      },
    ],
  },
  'terms-of-service': {
    title: 'Terms of Service — Apna POS',
    heading: 'Terms of Service',
    updated: 'December 1, 2026',
    intro:
      'By creating an Apna POS account or connecting a WhatsApp Business number via Meta Embedded Signup, the onboarded business ("Merchant", "you") agrees to these Terms of Service.',
    sections: [
      {
        heading: '1. Platform & WhatsApp Business Use',
        items: [
          'Apna POS provides restaurant billing, order management, loyalty, and official Meta WhatsApp Business Cloud API integration.',
          'Merchants connecting a WhatsApp number must comply with the WhatsApp Business Platform Terms, Meta Commerce Policy, and Meta Business Tools Terms.',
        ],
      },
      {
        heading: '2. Merchant Responsibilities',
        items: [
          'Obtain lawful customer consent before sending WhatsApp digital bills, order updates, loyalty alerts, or approved marketing templates.',
          'Use only Meta-approved message templates outside the 24-hour customer service reply window.',
          'Protect account credentials, manager security PINs, and two-step verification PINs for WhatsApp phone number registration.',
        ],
      },
      {
        heading: '3. Ownership & Tenant Isolation',
        items: [
          'Merchants retain full ownership of their menus, customer ledgers, sales records, and WhatsApp Business Account (WABA) assets.',
          'Disconnecting WhatsApp in Apna POS disables messaging and clears stored Meta access tokens without deleting the merchant\'s WABA inside Meta Business Manager.',
        ],
      },
      {
        heading: '4. Availability & Liability',
        items: [
          'Messaging delivery depends on Meta Cloud API availability, template approval status, and valid merchant credentials.',
          'Governing law: Republic of India, with exclusive jurisdiction in the competent courts of New Delhi, India.',
        ],
      },
      {
        heading: '5. Contact',
        items: ['Questions regarding these terms may be directed to sooftcode@gmail.com.'],
      },
    ],
  },
  'data-deletion': {
    title: 'User Data Deletion Instructions — Apna POS',
    heading: 'User Data Deletion Instructions',
    updated: 'December 1, 2026',
    intro:
      'Apna POS lets merchants disconnect their WhatsApp Business integration and request complete deletion of stored Meta credentials and personal data at any time.',
    sections: [
      {
        heading: '1. Disconnect Meta / WhatsApp Integration Immediately',
        items: [
          'Open Apna POS -> Settings -> WhatsApp Business (Meta Partner Channel) and select Disconnect.',
          'This immediately disables outbound WhatsApp messaging for your business and clears stored Meta access tokens, phone IDs, and WABA bindings from Apna POS.',
        ],
      },
      {
        heading: '2. Revoke App Access in Facebook / Meta',
        items: [
          'Open your Facebook Account Settings -> Security and Login -> Business Integrations.',
          'Locate "Apna POS" and click Remove to revoke any OAuth permissions granted during Embedded Signup.',
        ],
      },
      {
        heading: '3. Request Full Account or Customer Data Erasure',
        items: [
          'Email sooftcode@gmail.com or Data Protection Officer Chandan Yaduvanshi (chandanyaduvanshi190@gmail.com) from your registered business email with the subject "Data Deletion Request" and your Business Name / Registered Phone Number.',
          'We verify ownership and permanently delete or anonymize operational personal data within 30 days, subject only to statutory tax invoice retention laws.',
        ],
      },
    ],
  },
};

function escapeHtml(text) {
  return String(text)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function renderLegalPage(slug) {
  const page = PAGES[slug];
  if (!page) return null;

  const sectionsHtml = page.sections
    .map(
      (section) => `<section><h2>${escapeHtml(section.heading)}</h2><ul>${section.items
        .map((item) => `<li>${escapeHtml(item)}</li>`)
        .join('')}</ul></section>`
    )
    .join('');

  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escapeHtml(page.title)}</title>
<style>
  :root { color-scheme: light; }
  body { font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; margin: 0; background: #f4f7fc; color: #0f172a; line-height: 1.6; }
  main { max-width: 780px; margin: 40px auto; background: #fff; border: 1px solid #e2e8f0; border-radius: 18px; padding: 36px; box-sizing: border-box; }
  small { color: #075df2; font-weight: 700; letter-spacing: 1.5px; text-transform: uppercase; }
  h1 { margin: 8px 0 4px; font-size: 28px; }
  .meta { color: #53657d; font-size: 14px; margin-bottom: 24px; }
  h2 { font-size: 18px; margin-top: 24px; margin-bottom: 8px; color: #0f172a; }
  ul { padding-left: 20px; margin: 0; }
  li { margin-bottom: 6px; color: #334155; }
  nav { margin-top: 32px; padding-top: 16px; border-top: 1px solid #e2e8f0; display: flex; gap: 16px; flex-wrap: wrap; font-size: 14px; }
  a { color: #075df2; text-decoration: none; }
  a:hover { text-decoration: underline; }
</style>
</head>
<body>
<main>
  <small>Apna POS · Sooftcode</small>
  <h1>${escapeHtml(page.heading)}</h1>
  <p class="meta">Last updated: ${escapeHtml(page.updated)}</p>
  <p>${escapeHtml(page.intro)}</p>
  ${sectionsHtml}
  <nav>
    <a href="/privacy-policy">Privacy Policy</a>
    <a href="/terms-of-service">Terms of Service</a>
    <a href="/data-deletion">Data Deletion</a>
  </nav>
</main>
</body>
</html>`;
}

module.exports = { PAGES, renderLegalPage };
