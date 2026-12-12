# Customer Feedback & Automated Review Engine — Workflow & System Design

**Version:** 1.0 · **Date:** 13 December 2026 · **Module:** Apna POS Marketing, WhatsApp Utility & Post-Bill Feedback

---

## 1. Executive Workflow Overview

Whenever a restaurant creates and activates a **Customer Feedback Campaign**, every subsequent **completed billing transaction** (POS Direct Bill Settle, Table QR Settlement, Takeaway/Delivery Payment Completion) automatically triggers an automated WhatsApp **UTILITY** feedback request from the verified **Apna POSS Official WhatsApp API Header** (`softcode_shared`, WABA `2525727467906581`) or the merchant's own connected Meta WABA (`business_whatsapp`).

The WhatsApp UTILITY message explicitly states:
1. Customer Name (`{{1}}`)
2. Store / Outlet Name (`{{2}}`)
3. Exact Reward Amount earned upon feedback + optional Google Review Bonus (`{{3}}`)
4. A dynamic **`Share Feedback`** URL button pointing to `https://apnaposs.vercel.app/feedback/<token>`.

---

## 2. End-to-End Business Workflow

```mermaid
flowchart TD
    A["Merchant opens Campaigns -> Feedback tab (replaces 3-dot More)"] --> B["Feedback Hub Screen"]
    B --> C["4-Step Feedback Wizard"]
    C --> C1["Step 1: Design (Name, Logo, Banner, Theme & Text Colors, Review Style)"]
    C1 --> C2["Step 2: Questions & Categories (Reorderable Prompts, Multi-Tag Categories)"]
    C2 --> C3["Step 3: Reward Rules (% / Flat / Gift / BOGO, Min Spend, Discovery Sources)"]
    C3 --> C4["Step 4: Automation & Header (Instant or Delay + Apna POSS WABA Header)"]
    C4 --> C5["Step 5: Google Review Link, AI Features & Google Review Bonus"]
    C5 --> D["Publish / Activate Campaign"]
    D --> E["Sync / Submit Meta UTILITY Template on Apna POSS WABA (2525727467906581)"]

    F["Customer Billing Settled (POS / Table QR / Online Order Completed)"] --> G{"Active Feedback Campaign & Valid Phone?"}
    G -- No --> H["Skip cleanly"]
    G -- Yes --> I["Create Idempotent FeedbackDispatch (unique orderId guard)"]
    I --> J{"Timing Mode?"}
    J -- Instant --> K["Dispatch Immediately via WhatsApp UTILITY Template"]
    J -- Scheduled --> L["Queue scheduledFor = settledAt + delay -> Cron Worker sends when due"]

    K --> M["Customer Receives WhatsApp UTILITY Message (Reward + Google Review Amount Stated)"]
    L --> M
    M --> N["Customer clicks 'Share Feedback' URL Button"]
    N --> O["Opens Branded Web Feedback Form (/feedback/:token)"]
    O --> P["Submits Rating, Questions, Categories, Discovery Source & Comment"]
    P --> Q["Backend Calculates Weighted Score & Runs Hybrid AI Sentiment + Reply Generation"]
    Q --> R["Issues Unique Redeemable Coupon in Coupons Collection"]
    R --> S{"Google Review Bonus Enabled?"}
    S -- Yes --> T["Displays Verified Google Review CTA & Claim Bonus Action"]
    S -- No --> U["Displays Earned Feedback Coupon Code"]
    T --> V["Customer Leaves Review & Claims Bonus -> Bonus Recorded + Stats Updated"]
    U --> W["Analytics Sync: Performance Trend, Summary Donut, Responses Inbox, CSV Export"]
    V --> W
```

---

## 3. Sequence Diagram: Billing -> WhatsApp UTILITY -> Web Submission -> Reward

```mermaid
sequenceDiagram
    autonumber
    participant POS as Apna POS / Storefront
    participant OrderSvc as orderService (settleOrder/generatePosOrder)
    participant FbSvc as feedbackService
    participant Meta as Meta Graph API (Apna POSS WABA)
    participant Cron as cronService (60s Worker)
    participant Cust as Customer Browser (/feedback/:token)
    participant CouponDB as MongoDB (Coupons & FeedbackResponses)

    POS->>OrderSvc: Complete Billing (isPaid=true, status='completed')
    OrderSvc-->>FbSvc: triggerPostBillingFeedback(businessId, order) [async non-blocking]
    FbSvc->>FbSvc: Resolve active campaign & check idempotency key (businessId + orderId)
    alt Instant Timing
        FbSvc->>Meta: POST /{phoneNumberId}/messages (apna_pos_order_feedback_utility)
        Meta-->>FbSvc: wamid + accepted status
    else Scheduled Delay
        FbSvc->>CouponDB: Save FeedbackDispatch(status='queued', scheduledFor=now+delay)
        Cron->>FbSvc: processDueFeedbackDispatches(now)
        FbSvc->>Meta: POST /{phoneNumberId}/messages
    end
    Meta->>Cust: Delivers WhatsApp UTILITY Message with [Share Feedback] URL
    Cust->>FbSvc: GET /api/v1/feedback/public/:token
    FbSvc-->>Cust: Theme, Logo, Banner, Review Style, Questions, Rewards, Google Link
    Cust->>FbSvc: POST /api/v1/feedback/public/:token/submit
    FbSvc->>FbSvc: Compute overallRating, sentiment, AI reply draft
    FbSvc->>CouponDB: Create redeemable Coupon (feedback reward) + Save FeedbackResponse
    FbSvc-->>Cust: Coupon Code + AI Thank-You + Google Review Bonus Button
    opt Customer clicks Claim Google Review Bonus
        Cust->>FbSvc: POST /api/v1/feedback/public/:token/google-claim
        FbSvc->>CouponDB: Issue/Activate Google Bonus Coupon + increment rewardGivenAmount
        FbSvc-->>Cust: Confirmed Google Review Bonus Coupon
    end
```

---

## 4. Navigation Replacement Architecture

- **Removed**: The mobile three-dot `... More` tab (`Icons.more_horiz_rounded`, `label: 'More'`) from the persistent bottom navigation bar of `MobileCampaignDashboard` and `MobileCustomersScreen`.
- **Added**: Direct **`Feedback`** tab (`Icons.rate_review_outlined` / `Icons.rate_review_rounded`, `label: 'Feedback'`) alongside `Home`, `Campaigns`, and `Customers`.
- **Utility Retention**: Manual refresh remains accessible via the compact refresh icon button in the `Customers` header, pull-to-refresh (`RefreshIndicator`), and explicit error retry controls, ensuring zero loss of functionality while elevating Customer Feedback to a first-class 1-tap module.

---

## 5. System Architecture & Component Boundaries

### 5.1 Backend Layers (`backend/src/`)
1. **Models**:
   - `FeedbackCampaign`: Merchant branding, question bank, categories, reward rules, discovery sources, delay automation, selected Meta channel (`softcode_shared` / `business_whatsapp`), Meta UTILITY template metadata, Google Review URL & bonus configuration, AI toggles.
   - `FeedbackDispatch`: Tracks every post-bill invite with unique `(businessId, orderId)` index, cryptographic URL `token`, `scheduledFor`, `status` (`queued | processing | sent | delivered | read | submitted | failed | skipped`), Meta `whatsappMessageId`, and exact `rewardSummaryText` injected into `{{3}}`.
   - `FeedbackResponse`: Customer submission payload (normalized 1–5 rating, native style selection, per-question scores, categories, discovery sources, comment, computed sentiment, AI reply, issued coupon codes, Google Review bonus status).
2. **Services**:
   - `whatsappService.js`: Resolves Apna POSS platform WABA (`2525727467906581`), submits/syncs Meta `UTILITY` template **`apna_pos_order_feedback_utility`** (`ensureFeedbackUtilityTemplate`, `getFeedbackUtilityTemplateStatus`), and dispatches `sendFeedbackUtilityMessage` (`{{1}}`, `{{2}}`, `{{3}}` + `Share Feedback` URL button).
   - `feedbackService.js`: Campaign CRUD, Meta channel/header lookup (`resolveWhatsAppChannelContext`), idempotent dispatch queueing (`triggerPostBillingFeedback`), worker delivery (`processDueFeedbackDispatches`), hybrid Gemini + lexicon sentiment engine, coupon generation (`FB-*`, `GR-*`), performance KPI & trend aggregation, category rating matrix, responses inbox filtering, AI reply assist, and CSV export.
3. **Schedulers & Webhooks**:
   - `cronService`: Polls `FeedbackDispatch` every 60s for `status: 'queued'` and `scheduledFor <= now`, claims rows atomically to avoid double-sends across workers, and retries transient failures up to 3 times with exponential backoff.
   - `whatsappWebhookController`: Processes delivery/read/failed webhook events into `FeedbackDispatch.status`.

### 5.2 Frontend Modules (`lib/features/feedback/`)
- Shared Light-Porcelain Neumorphism theme (`FeedbackTheme` in `lib/features/feedback/widgets/feedback_ui_components.dart`) matching Printer Settings, Security PIN, Order Settings, and Add Product screens.
- Dedicated screens for all 10 merchant workflows + Customer Public Web Form:
  1. `FeedbackHubScreen` (Overview + active campaign status + quick links)
  2. `FeedbackCampaignWizardScreen` (5 structured stages mapped across the 4-step stepper bar)
  3. `FeedbackPreviewScreen` (`WhatsApp` & `Web Form` live interactive tabs)
  4. `FeedbackPerformanceScreen` (Date filter, 4 KPI cards, custom `CustomPaint` Trend Chart)
  5. `FeedbackSummaryScreen` (Custom Donut Sentiment Ring, Category Bars, Export CSV Report)
  6. `FeedbackResponsesScreen` (Sentiment filter pills, Inbox cards, AI reply modal)
  7. `CustomerFeedbackWebScreen` (Public URL entry via `/feedback/:token`)

---

## 6. Entity Relationship Diagram

```mermaid
erDiagram
    BUSINESS ||--o{ FEEDBACK_CAMPAIGN : "configures"
    FEEDBACK_CAMPAIGN ||--o{ FEEDBACK_DISPATCH : "triggers"
    ORDER ||--o| FEEDBACK_DISPATCH : "one_invite_per_bill"
    FEEDBACK_DISPATCH ||--o| FEEDBACK_RESPONSE : "collects"
    FEEDBACK_RESPONSE ||--o| COUPON : "issues_feedback_coupon"
    FEEDBACK_RESPONSE ||--o| COUPON : "issues_google_bonus_coupon"
```
