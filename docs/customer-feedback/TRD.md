# Customer Feedback & Automated Review Engine — TRD

**Version:** 1.0 · **Date:** 13 December 2026 · **Owner:** Apna POS Engineering

---

## 1. Technical Architecture & Data Schema

### 1.1 MongoDB Models (`backend/src/models/`)

1. **`FeedbackCampaign.js`**
   - Indexed on `{ businessId: 1, isActive: 1, updatedAt: -1 }`.
   - Applies `tenantIsolationPlugin`.
   - Core embedded fields:
     - `campaignName` (String, required)
     - `status`: `'draft' | 'active' | 'paused'`
     - `isActive`: Boolean (only 1 primary active post-bill campaign per business at a time; activating a campaign automatically sets older active feedback campaigns for that tenant to `'paused'` unless multi-campaign targeting is enabled).
     - `branding`: `{ logoUrl, bannerUrl, bannerHeadline, themeColorHex, textColorHex, reviewStyle ('stars'|'emoji'|'rating_1_5'|'thumbs') }`
     - `questions`: `[{ id, text, required, enabled, sortOrder }]`
     - `categories`: `[String]` (`Service`, `Food`, `Ambience`, `Cleanliness`, `Value`, `Other`)
     - `discoveryOptions`: `[String]` (`Social Platform`, `Internet Search`, `News Publication`, `Walking By`)
     - `reward`: `{ enabled, rewardType ('percentage'|'flat_discount'|'free_gift'|'bogo'), discountValue, maxDiscountCap, giftItemName, applyOn ('whole_bill'|'chosen_categories'|'chosen_products'), applyTargetNames, minSpendEnabled, minSpendAmount, validityDays, termsAndConditions }`
     - `schedule`: `{ mode ('instant'|'scheduled'), delayValue, delayUnit ('minutes'|'hours'|'days') }`
     - `whatsappChannel`: `{ channelType ('softcode_shared'|'business_whatsapp'), headerName, phoneNumberId, wabaId, templateName ('apna_pos_order_feedback_utility'), templateStatus, metaTemplateId }`
     - `googleReview`: `{ enabled, businessSearchQuery, reviewUrl, verified }`
     - `aiSettings`: `{ enableAiSentiment, enableSmartReplies }`
     - `googleReviewBonus`: `{ enabled, rewardType ('percentage'|'flat_discount'|'free_gift'|'bogo'), discountValue, giftItemName, minSpendAmount }`
     - `stats`: `{ sentCount, deliveredCount, readCount, responseCount, totalRewardValueGiven }`

2. **`FeedbackDispatch.js`**
   - Unique compound index `{ businessId: 1, orderId: 1 }` (`unique: true`, `sparse: false`) — guarantees **at-most-once invite per bill**.
   - Unique index `{ token: 1 }` (`unique: true`) — 32-byte cryptographically random URL-safe hex token for `/feedback/:token`.
   - Worker index `{ status: 1, scheduledFor: 1 }`.
   - Fields: `businessId`, `campaignId`, `orderId`, `orderNumber`, `customerId`, `customerName`, `customerPhone`, `billAmount`, `rewardSummaryText`, `feedbackUrl`, `channelType`, `headerName`, `phoneNumberId`, `whatsappMessageId`, `status ('queued'|'processing'|'sent'|'delivered'|'read'|'submitted'|'failed'|'skipped')`, `scheduledFor`, `sentAt`, `deliveredAt`, `readAt`, `submittedAt`, `attempts`, `lastError`.

3. **`FeedbackResponse.js`**
   - Indexes: `{ businessId: 1, createdAt: -1 }`, `{ businessId: 1, sentiment: 1, createdAt: -1 }`, `{ campaignId: 1, createdAt: -1 }`.
   - Unique index `{ dispatchId: 1 }` (`unique: true`, `sparse: true`) — prevents double submission/reward farming.
   - Fields:
     - `reviewStyle`, `rawRatingValue` (`1..5`), `normalizedRating` (Number `1..5`)
     - `questionResponses`: `[{ questionId, questionText, score, answerText }]`
     - `selectedCategories`: `[String]`
     - `discoverySource`: String
     - `comment`: String
     - `sentiment`: `'Positive' | 'Neutral' | 'Negative'`
     - `sentimentScore`: Number (`-1.0 .. 1.0`)
     - `aiSummary`, `aiSuggestedReply`, `merchantReply`, `repliedAt`
     - `rewardIssued`: `{ issued, couponId, couponCode, rewardType, rewardValue, monetaryEstimate }`
     - `googleReviewClaimed`: Boolean, `googleBonusIssued`: `{ issued, couponId, couponCode, rewardType, rewardValue, monetaryEstimate }`

---

## 2. Meta WhatsApp `UTILITY` Template Approval Pipeline

### 2.1 Apna POSS Central WABA (`softcode_shared`) vs Business WABA (`business_whatsapp`)
- **Apna POSS Official Header** (`softcode_shared`):
  - Uses `WHATSAPP_WABA_ID` (fallback `'2525727467906581'`) and platform sender `WHATSAPP_PHONE_NUMBER_ID` (`'1284061438133660'`) + `WHATSAPP_ACCESS_TOKEN` + `WHATSAPP_APP_SECRET`.
- **Template Registration Payload** submitted to `POST https://graph.facebook.com/{apiVersion}/{wabaId}/message_templates`:
  ```json
  {
    "name": "apna_pos_order_feedback_utility",
    "language": "en_US",
    "category": "UTILITY",
    "allow_category_change": false,
    "components": [
      {
        "type": "BODY",
        "text": "Hi {{1}},\n\nYour recent order with {{2}} has been successfully completed.\n\nYou are eligible for {{3}} upon submitting feedback for this order.\n\nPlease use the button below to submit your feedback.\n\nThank you!",
        "example": {
          "body_text": [[
            "Rahul",
            "Pizza Da Dabha",
            "₹25 off & ₹20 Google Review Bonus"
          ]]
        }
      },
      {
        "type": "BUTTONS",
        "buttons": [
          {
            "type": "URL",
            "text": "Share Feedback",
            "url": "https://apnaposs.vercel.app/feedback/{{1}}",
            "example": ["https://apnaposs.vercel.app/feedback/demo12345"]
          }
        ]
      }
    ]
  }
  ```
- **Why Meta Approves This as `UTILITY`**:
  1. Anchored explicitly to a specific completed transaction (`"Your recent order with {{2}} has been successfully completed"`).
  2. Uses clean factual transactional language without upselling unrelated products.
  3. Parameter `{{3}}` carries exact post-transaction reward & Google review incentive values transparently.
- **Submission & Fallback Behavior**:
  - Live `GET /{wabaId}/message_templates?name=apna_pos_order_feedback_utility` checks current status (`APPROVED | PENDING | REJECTED`).
  - If absent, submits `POST /{wabaId}/message_templates`.
  - Also registered in `metaPartnerService.js` template catalog so merchants syncing templates onto their own WABA receive the exact same approved `UTILITY` template.
  - Also supports `en` and `en_US` language fallback candidates at send time, plus sandbox simulation mode when `NODE_ENV === 'test'`.

---

## 3. Billing Triggers, Worker Concurrency & Fault Isolation

1. **Billing Completion Hook (`orderService.js`)**:
   - Invoked asynchronously (via `.catch(...)` promise isolation so billing latency or WhatsApp errors **never** fail POS checkout or receipt printing) at every billing completion path:
     - `generatePosOrder` (both creating paid order & settling existing KOT order)
     - `updateOrderStatus` when `status === 'completed'`
     - `payOrder`
     - `settleOrder`
   - Skips cancelled/void/unpaid orders and orders lacking valid 10–15 digit international phone numbers.
2. **Atomic Cron Dispatch (`cronService.js`)**:
   - Every 60s interval runs `feedbackService.processDueFeedbackDispatches(now)`.
   - Uses `FeedbackDispatch.findOneAndUpdate({ status: 'queued', scheduledFor: { $lte: now } }, { $set: { status: 'processing', lockedAt: now } }, { sort: { scheduledFor: 1 }, new: true })` in a bounded batch loop (`limit = 25` per tick) so concurrent horizontal workers never double-send.
   - Exponential backoff on transient errors (`attempts < 3`: `scheduledFor = now + 2^attempts * 2 minutes`, status returned to `'queued'`; `attempts >= 3` -> `'failed'`).
3. **Webhook Status Synchronization (`whatsappWebhookController.js`)**:
   - Routes `sent | delivered | read | failed` status webhook updates matching `FeedbackDispatch.whatsappMessageId` to keep `sentCount`, `deliveredCount`, `readCount` 100% accurate.

---

## 4. Security & Rate-Limiting Considerations

- Public feedback token routes (`/api/v1/feedback/public/:token*`) require **zero** merchant auth, expose **only** safe storefront styling & masked customer first name (never raw phone numbers or business secrets), and reject expired/tampered tokens cleanly (`404`).
- Coupon creation uses collision-resistant `FB-{RANDOM6}` / `GR-{RANDOM6}` codes bound to `businessId` and optionally `customerPhone` eligibility checks.
- All merchant routes require `authenticated` + `entitlement.subscription` middleware and enforce `req.businessId` strict tenant isolation.
