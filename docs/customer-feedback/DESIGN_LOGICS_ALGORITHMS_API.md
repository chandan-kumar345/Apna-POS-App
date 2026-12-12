# Customer Feedback — Design Spec, Business Logics, Algorithms & API Contract

**Version:** 1.0 · **Date:** 13 December 2026

---

## 1. Visual & UI Design Specification (Light-Porcelain Neumorphism)

All 10 merchant Feedback screens + the public Customer Web Form strictly use Apna POS's Light-Porcelain Neumorphism theme:

| Token | Hex Value | Usage |
|---|---|---|
| `pageTop / Mid / Bottom` | `#EDF4FC -> #F3F8FF -> #EAF1FA` | Full-screen ambient gradient backdrop |
| `cardTop / Bottom` | `#FFFFFF -> #F6FAFF` | Elevated 20px rounded porcelain cards |
| `cardBorder` | `#DCE6F3` | Crisp 1.2px card stroke + dual highlight/cool drop shadow (`0x28B8CBE4`) |
| `cobaltStart -> cobaltEnd` | `#2889FF -> #0A66FF` | Primary CTAs (`Next ->`, `+ Create Feedback Campaign`), selected toggles |
| `cobaltSoft / Border` | `#EAF2FF / #9AC5FF` | Active pills, selected swatches, soft containers |
| `ink / inkSecondary / inkMuted` | `#0D172A / #5D6B82 / #8392A7` | Dark ink hierarchy for readable WCAG contrast |
| `emerald / Soft` | `#16A34A / #EAFBF0` | Completed stepper steps, Positive sentiment (`85.4%`), Verified WABA badge |
| `amber / Soft` | `#D97706 / #FFF4E3` | Neutral sentiment (`9.1%`), 5-star accents, Google Bonus badge |
| `rose / Soft` | `#E11D48 / #FFEDF1` | Negative sentiment (`5.5%`), Reward Given card tint |
| `violet / Soft` | `#6366F1 / #FFEEECFF` | Hero banner tint & Sent card tint |

### 4-Step Progress Stepper
- Displayed cleanly under the back header on steps 1–5:
  - `(1) Design` -> `(2) Settings` -> `(3) Review` -> `(4) Preview`
  - Completed steps show a crisp `#16A34A` emerald checkmark circle & green connector line; active step shows `#0A66FF` cobalt filled circle with number; pending steps show white outline circles (`#CBD5E1`).

---

## 2. Core Business Logics & Mathematical Algorithms

### 2.1 Algorithm A: Meta UTILITY Message Benefit Text Formatter (`buildRewardBenefitSummary`)
**Goal**: Produce a concise, compliant, truthful string for `{{3}}` in `apna_pos_order_feedback_utility` that accurately mentions BOTH the feedback reward amount AND Google Review bonus amount when enabled.

Let:
- $F$ = feedback reward config `{ enabled, rewardType, discountValue, giftItemName }`
- $G$ = Google Review bonus config `{ enabled (only if googleReview.enabled), rewardType, discountValue, giftItemName }`
- $\text{sym}$ = currency symbol (`₹` default)

1. Format single reward $R$:
   - If `percentage` with $v > 0$: $\text{fmt}(v)\%\text{ off}$
   - If `flat_discount` with $v > 0$: $\text{sym}\,\text{fmt}(v)\text{ off}$
   - If `free_gift`: $\text{Free } (\text{giftItemName} \parallel \text{"Gift"})$
   - If `bogo`: $\text{"Buy 1 Get 1 Free"}$
2. Combine $F$ and $G$:
   - If $F$ present and $G$ present: `"$FText + $GText Google Review Bonus"`
   - Else if only $F$ present: `"$FText"`
   - Else if only $G$ present: `"$GText Google Review Bonus"`
   - Else fallback: `"priority customer rewards"`

*Matches screenshot behavior:* when Flat `₹25` feedback reward is active without Google bonus, `{{3}}` evaluates verbatim to **`"₹25 off"`**. When Google Bonus `₹20` is also active, `{{3}}` evaluates to **`"₹25 off + ₹20 off Google Review Bonus"`**.

---

### 2.2 Algorithm B: Normalized Rating & Hybrid Sentiment Classifier

#### 1) Normalized 5-Star Score ($\hat{r} \in [1.0, 5.0]$)
- **`stars` / `rating_1_5`**: direct value clamped to $[1, 5]$.
- **`thumbs`**: Up $\mapsto 5.0$, Down $\mapsto 1.0$.
- **`emoji`**: `[😡: 1.0, 😕: 2.0, 😐: 3.0, 😊: 4.0, 😍: 5.0]`.
- **Aggregate score from main rating ($r_{\text{main}}$) and question scores ($q_1 \dots q_k$)**:
  - If customer submitted both $r_{\text{main}}$ and question ratings:
    $$\hat{r} = \text{round}_1\big(0.60 \cdot r_{\text{main}} + 0.40 \cdot \bar{q}\big)$$
  - Else if only $r_{\text{main}}$ provided: $\hat{r} = r_{\text{main}}$.

#### 2) Deterministic Sentiment Score ($S \in [-1.0, +1.0]$)
When AI Features are enabled (`GEMINI_API_KEY` present), Gemini 2.5 Flash returns `{ sentiment, sentimentScore, summary, suggestedReply }` validated against JSON schema; otherwise (or as instant fallback) the heuristic NLP engine computes:
1. Rating baseline: $S_{\text{rating}} = \frac{\hat{r} - 3.0}{2.0} \in [-1, +1]$.
2. Text polarity shift $S_{\text{text}}$ using weighted hospitality lexicon tokens (e.g. `great, loved, quick, delicious, fresh, clean, polite` $\to +0.18$; `slow, cold, salty, late, rude, stale, worst, wait` $\to -0.22$) divided cleanly and bounded to $[-0.35, +0.35]$.
3. Combined score:
   $$S = \text{clamp}(0.75 \cdot S_{\text{rating}} + S_{\text{text}}, -1.0, 1.0)$$
4. Label thresholding:
   - $S \ge 0.25$ and $\hat{r} \ge 3.5 \implies \textbf{Positive}$
   - $S \le -0.15$ or $\hat{r} \le 2.3 \implies \textbf{Negative}$
   - Otherwise $\implies \textbf{Neutral}$

---

### 2.3 Algorithm C: Schedule Timing Calculation
$$\text{scheduledFor} = \begin{cases}
t_{\text{bill}}, & \text{if mode = instant} \\
t_{\text{bill}} + \text{delay} \times u_{\text{ms}}, & \text{if mode = scheduled}
\end{cases}$$
where $u_{\text{ms}} = 60\,000$ (`minutes`), $3\,600\,000$ (`hours`), or $86\,400\,000$ (`days`), clamped cleanly to $1 \le \text{delay} \le 720$.

---

### 2.4 Algorithm D: Category-Wise Rating & Performance KPI Aggregation
1. **Response Rate**:
   $$\text{ResponseRate}(\%) = \begin{cases} 0.0, & \text{if Sent} = 0 \\ \text{round}_1\left(\frac{\text{Responses}}{\text{Sent}} \times 100\right), & \text{if Sent} > 0 \end{cases}$$
2. **Reward Given Value ($\text{INR}$ / Currency)**:
   - Flat Discount / Free Gift Value: exact monetary amount issued or estimated retail value;
   - Percentage Reward: estimated via $billAmount \times \frac{\text{pct}}{100}$ capped by `maxDiscountCap` if set, or exact redeemed discount once redeemed on `CouponRedemption`.
3. **Trend Time Series (`Last 7 Days` / `Last 30 Days` / Custom)**:
   - Generates continuous daily calendar buckets from `startDate..endDate`, zero-filling missing dates so trend charts always have smooth contiguous X-axis points.
4. **Category Wise Average Rating**:
   - Attributes each response's `normalizedRating` (or matching question score where question text contains category keyword such as `Staff`, `Quality`, `Hygiene`, `Price/Value`) to selected/campaign categories and computes weighted mean $\in [1.0, 5.0]$.

---

## 3. Complete REST API Specification

Base Prefix: `/api/v1/feedback`

### 3.1 Authenticated Merchant Endpoints (`authenticated` + `entitlement.subscription`)

| Method | Path | Description |
|---|---|---|
| `GET` | `/overview` | Hub overview: capabilities metadata, active campaign, quick KPIs, connected WhatsApp channels (`Apna POSS` + business WABA) |
| `GET` | `/campaigns` | List all feedback campaigns for `businessId` |
| `GET` | `/campaigns/:id` | Get full single feedback campaign config |
| `POST` | `/campaigns` | Create or save feedback campaign draft; if active, deactivates older feedback campaign and auto-submits/verifies Meta UTILITY template |
| `PUT` | `/campaigns/:id` | Update existing feedback campaign config |
| `PATCH` | `/campaigns/:id/status` | Toggle campaign active/paused (`{ isActive: true/false }`) |
| `DELETE` | `/campaigns/:id` | Archive/delete a feedback campaign |
| `GET` | `/whatsapp-template/status` | Live check Meta UTILITY template status on **Apna POSS WABA (`2525727467906581`)** or merchant WABA |
| `POST` | `/whatsapp-template/submit` | Submit/sync `apna_pos_order_feedback_utility` template to Meta Graph API under Apna POSS WhatsApp API Header |
| `POST` | `/google-review/lookup` | Build/verify Google Review URL suggestions from business name / place link |
| `GET` | `/performance` | KPI cards (`sent`, `responses`, `responseRate`, `rewardGiven`) + filled daily `trend` series (`?from=&to=&range=7d|30d`) |
| `GET` | `/summary` | Total responses, Positive/Neutral/Negative counts & percentages, `categoryRatings` averages |
| `GET` | `/responses` | Paginated customer responses (`?sentiment=all|positive|neutral|negative&search=&page=&limit=`) |
| `POST` | `/responses/:id/ai-reply` | Generate personalized smart reply via Gemini / deterministic fallback |
| `POST` | `/responses/:id/reply` | Persist merchant reply & optionally send follow-up WhatsApp chat message if within window |
| `GET` | `/export` | Download/export UTF-8 CSV report (with BOM + injection escaping `=,+,-,@`) |

### 3.2 Public Customer Web Form Endpoints (Token-Authenticated, No Staff Login Required)

| Method | Path | Description |
|---|---|---|
| `GET` | `/public/:token` | Resolve active dispatch token (`FeedbackDispatch` -> restaurant name, logo, banner, colors, reviewStyle, questions, categories, discoveryOptions, reward preview, googleReviewLink, alreadySubmitted receipt state) |
| `POST` | `/public/:token/submit` | Submit feedback (`rating`, `questionResponses`, `selectedCategories`, `discoverySource`, `comment`); runs sentiment & AI summary, marks dispatch `'submitted'`, generates redeemable `Coupon`, returns `{ alreadySubmitted, response, rewardCoupon, googleReview, googleReviewBonus }` |
| `POST` | `/public/:token/google-claim` | Mark Google Review click/completion and unlock/issue Google Review Bonus `Coupon` (`idempotent` per response), returns `{ alreadyClaimed, bonusCoupon, reviewUrl }` |

---

## 4. Sample Request & Response Payloads

### Create & Activate Feedback Campaign (`POST /api/v1/feedback/campaigns`)
```json
{
  "campaignName": "Dine-in Feedback",
  "isActive": true,
  "branding": {
    "logoUrl": "https://cdn.example.com/logo.png",
    "bannerUrl": "https://cdn.example.com/banner.jpg",
    "bannerHeadline": "Share Your Experience",
    "themeColorHex": "#0A66FF",
    "textColorHex": "#0D172A",
    "reviewStyle": "stars"
  },
  "questions": [
    { "id": "q_staff", "text": "Staff Assistance", "enabled": true, "sortOrder": 0 },
    { "id": "q_quality", "text": "Overall Quality", "enabled": true, "sortOrder": 1 },
    { "id": "q_hygiene", "text": "Hygiene Standards", "enabled": true, "sortOrder": 2 },
    { "id": "q_value", "text": "Worth the Price", "enabled": true, "sortOrder": 3 }
  ],
  "categories": ["Service", "Food"],
  "discoveryOptions": ["Social Platform", "Internet Search"],
  "reward": {
    "enabled": true,
    "rewardType": "flat_discount",
    "discountValue": 25,
    "applyOn": "whole_bill",
    "minSpendEnabled": true,
    "minSpendAmount": 500,
    "termsAndConditions": [
      "Valid only on your next visit.",
      "Discount is non-transferable."
    ]
  },
  "schedule": {
    "mode": "instant",
    "delayValue": 1,
    "delayUnit": "hours"
  },
  "whatsappChannel": {
    "channelType": "softcode_shared",
    "headerName": "Apna POSS"
  },
  "googleReview": {
    "enabled": true,
    "businessSearchQuery": "Pizza Da Dabha",
    "reviewUrl": "https://g.page/r/PizzaDaDabha/review",
    "verified": true
  },
  "aiSettings": {
    "enableAiSentiment": true,
    "enableSmartReplies": true
  },
  "googleReviewBonus": {
    "enabled": true,
    "rewardType": "flat_discount",
    "discountValue": 20
  }
}
```
