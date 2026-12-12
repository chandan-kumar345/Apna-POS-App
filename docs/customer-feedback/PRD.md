# Customer Feedback & Automated Review Engine — PRD

**Version:** 1.0 · **Date:** 13 December 2026 · **Owner:** Apna POS Product

---

## 1. Problem Statement

Restaurants using Apna POS collect thousands of monthly orders across Dine-In, Takeaway, Delivery, and Table QR, yet miss structured post-meal feedback, fail to intercept unhappy guests privately before public negative reviews happen, and lose repeat visits because incentive coupons and Google review requests are not automated upon billing.

Previously, mobile Campaign Studio also placed a generic three-dot `More` menu in the bottom navigation bar. Replacing `More` with **Feedback** elevates automated customer feedback, rewards, and review analytics into a single cohesive workflow.

---

## 2. Target Users & Goals

1. **Merchant / Restaurant Owner**: Configure a branded feedback campaign once in under 3 minutes, choose rewards + Google Review bonus, select the approved **Apna POSS WhatsApp API Header**, preview WhatsApp & Web forms, and monitor rating trends & responses.
2. **Dining / Online Customer**: Receive a crisp transactional WhatsApp UTILITY message post-billing showing the exact reward/Google review benefit, submit ratings in <20 seconds without logging in, and receive an instant redeemable reward coupon + one-tap Google Review bonus option.
3. **Cashier / Staff**: Settle POS bills normally with zero extra cashier clicks; redeem generated feedback coupons directly in POS / Storefront using existing Coupon validation.

---

## 3. Scope & Screen Inventory

| # | Screen | Primary Purpose | Key User Actions |
|---|---|---|---|
| 1 | **Customer Feedback Hub** | Module entry point (`Feedback` tab) | View benefits (`Customize Feedback Form`, `Give Rewards`, `Get Google Reviews`, `Automate via WhatsApp`), toggle active campaign, jump to Performance/Summary/Responses, start `+ Create Feedback Campaign` |
| 2 | **Campaign Design (Step 1)** | Visual customization | Set Campaign Name, upload/select Logo & Banner (`Share Your Experience`), pick Theme Color swatches & Text Color swatches, select Review Style (`Stars`, `Emoji`, `1-5 Scale`, `Thumbs`) |
| 3 | **Questions & Categories (Step 2)** | Structured survey setup | Select/reorder questions (`Staff Assistance`, `Overall Quality`, `Hygiene Standards`, `Venue Location`, `Worth the Price`), `+ Add Question`, tag Feedback Categories (`Service`, `Food`, `Ambience`, `Cleanliness`, `Value`, `Other`) |
| 4 | **Reward & Rules (Step 3)** | Incentive configuration | Pick Reward Type (`Percentage Discount`, `Flat Discount`, `Free Gift`, `BOGO`), configure Discount/Gift/Apply On (`Whole Bill`, `Category`, `Specific Item`), toggle Minimum Spend (`Min. Spend ₹`), edit Terms & Conditions, pick `Where did you discover us?` sources |
| 5 | **Automation & Timing (Step 4)** | Trigger & sender header | Choose `Instant` (right after checkout) vs `Scheduled` (delay in Minutes / Hours / Days), select Verified WhatsApp Header defaulting to **Apna POSS WhatsApp API Header** |
| 6 | **Google Review & AI (Step 5)** | Google link, AI & Bonus | Lookup/verify Google Review Link (`Find Link`), enable `Enable AI Features` (sentiment + smart reply), enable `Google Review Bonus` (`Discount`, `Flat`, `Gift`, `BOGO` + value) |
| 7 | **Feedback Preview** | Pre-publish verification | Toggle between **WhatsApp Preview** (verifying exact approved UTILITY copy + reward/Google amounts + banner + `Share Feedback` button) and **Web Form Preview** (live interactive test) |
| 8 | **Feedback Performance** | KPI & trend telemetry | Date range filter, 4 KPI cards (`Sent`, `Responses`, `Response Rate`, `Reward Given`), daily interactive `Feedback Trend` area line chart with peak marker |
| 9 | **Feedback Summary** | Sentiment & category health | Multi-segment donut gauge (`Positive`, `Neutral`, `Negative`), horizontal `Category Wise Rating` bars (`0–5.0`), and `Export Report` (CSV) |
| 10 | **Responses Inbox** | Individual guest review triage | Sentiment filters (`All`, `Positive`, `Neutral`, `Negative`), review cards with rating/stars/category tags/reward badge, and AI smart reply workflow |
| 11 | **Public Web Feedback Form** | Customer-facing link `/feedback/:token` | Submit style-matched review + custom questions + discovery source, unlock feedback coupon code, leave Google review & claim Google Review Bonus |

---

## 4. Functional Requirements

### 4.1 Post-Billing WhatsApp UTILITY Trigger
- **FR-1**: On any completed billing event (`status === 'completed'` / `isPaid === true`), if the restaurant has an active `FeedbackCampaign` and the order has a valid customer phone number, create a `FeedbackDispatch` record and queue/send a WhatsApp message.
- **FR-2**: Exactly **one** feedback invite shall be generated per order (`(businessId, orderId)` unique constraint). Re-settling or editing metadata must not trigger duplicate WhatsApp sends.
- **FR-3**: Feedback WhatsApp message must use Meta category **`UTILITY`** (`apna_pos_order_feedback_utility`), matching:
  - `Hi {{1}}, Your recent order with {{2}} has been successfully completed. You are eligible for {{3}} upon submitting feedback for this order. Please use the button below to submit your feedback. Thank you!`
  - Dynamic URL CTA button: `Share Feedback` -> `https://apnaposs.vercel.app/feedback/{{1}}`.
- **FR-4**: Parameter `{{3}}` must clearly state the feedback reward amount AND, if Google Review Bonus is enabled, include the Google Review bonus amount as well (e.g., `"₹25 off"` or `"₹25 off + ₹20 off on Google Review"`).

### 4.2 Approval from Apna POSS WhatsApp API Header
- **FR-5**: Merchants can activate feedback immediately using the platform-managed **Apna POSS Official Verified WhatsApp** header (`softcode_shared`), or choose their own connected Meta WABA header (`business_whatsapp`).
- **FR-6**: Backend provides automatic Meta `UTILITY` template submission and live status synchronization (`NOT_SUBMITTED | PENDING | APPROVED | REJECTED`) against Meta Graph API `{WABA_ID}/message_templates` on Apna POSS WABA (`2525727467906581` / `WHATSAPP_WABA_ID`).

### 4.3 Customer Web Submission & Coupons
- **FR-7**: Customers opening `/feedback/:token` can view the restaurant's custom theme, logo, banner, reward promise, and submit ratings without login.
- **FR-8**: Submissions cannot be replayed twice on the same bill token; reopening a submitted token returns the receipt view showing the already-issued coupon code and Google Review bonus option (if not yet claimed).
- **FR-9**: Upon submission, backend generates an active single-use `Coupon` (`allowPosOrders: true`, `allowOnlineOrders: true`) matching the configured discount/flat/gift/BOGO and minimum spend settings.

### 4.4 Navigation Change
- **FR-10**: Remove the three-dot `More` bottom tab (`more_horiz_rounded`, label `'More'`) in `MobileCampaignDashboard` and `MobileCustomersScreen` and replace it with `'Feedback'` (`Icons.rate_review_outlined` / `Icons.rate_review_rounded`).

---

## 5. Non-Goals (Out of Scope for v1.0)
- Automated Google Business Profile OAuth review verification scraping via private Google APIs (Google does not expose individual non-OAuth diner review completion receipts publicly; clicking + confirming Google Review from the branded review card claims the bonus safely under single-claim anti-abuse rules).
- Multi-language dynamic localized question banks per table.
