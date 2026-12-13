import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_preview_widgets.dart';
import '../widgets/feedback_ui_components.dart';

class CustomerFeedbackWebScreen extends StatefulWidget {
  final String token;
  final FeedbackApiService? api;

  /// Optional standalone preview campaign when rendering inside FeedbackPreviewScreen
  final FeedbackCampaignModel? previewCampaign;
  final String? previewStoreName;
  final String? previewCurrency;

  /// 0 = Feedback Form (Page 1), 1 = Thank You & Scratch Reward (Page 2 preview)
  final int initialPageIndex;

  const CustomerFeedbackWebScreen({
    super.key,
    this.token = '',
    this.api,
    this.previewCampaign,
    this.previewStoreName,
    this.previewCurrency,
    this.initialPageIndex = 0,
  });

  @override
  State<CustomerFeedbackWebScreen> createState() =>
      _CustomerFeedbackWebScreenState();
}

class _CustomerFeedbackWebScreenState extends State<CustomerFeedbackWebScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  final TextEditingController _commentCtrl = TextEditingController();

  bool _loading = true;
  bool _submitting = false;
  bool _claimingGoogle = false;
  String? _error;

  String _restaurantName = 'Our Store';
  String _customerName = 'Guest';
  String _currency = '₹';
  FeedbackCampaignModel? _campaign;

  double _rating = 5;
  final Map<String, int> _questionScores = {};
  final Set<String> _selectedCategories = {};
  String _discoverySource = '';

  bool _submitted = false;
  bool _agreedToTerms = true;
  bool _scratchRevealed = false;
  String _couponCode = '';
  String _aiThankYou = '';
  bool _googleClaimed = false;
  String _googleBonusCouponCode = '';
  bool _demoFallbackMode = false;

  bool get _isEmbeddedPreview => widget.previewCampaign != null;
  bool get _isPreviewMode => _isEmbeddedPreview || _demoFallbackMode;

  bool _isDemoToken(String raw) {
    final lower = raw.trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'demo' ||
        lower == 'demo-feedback-token' ||
        lower == 'preview';
  }

  @override
  void initState() {
    super.initState();
    if (_isPreviewMode) {
      _campaign = widget.previewCampaign!;
      _restaurantName = widget.previewStoreName ?? 'Cafe de Feasto';
      _currency = widget.previewCurrency ?? '₹';
      for (final q in _campaign!.questions.where((q) => q.enabled)) {
        _questionScores[q.id] = 5;
      }
      if (widget.initialPageIndex == 1) {
        _submitted = true;
        _couponCode = 'FB-PREVIEW25';
      }
      _loading = false;
    } else {
      _loadPublicForm();
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPublicForm() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.fetchPublicForm(widget.token);
      final rawCamp =
          (data['campaign'] as Map?)?.cast<String, dynamic>() ?? {};
      final model = FeedbackCampaignModel.fromJson(rawCamp);
      final existing = (data['existingResponse'] as Map?)?.cast<String, dynamic>();
      final reward =
          (existing?['rewardIssued'] as Map?)?.cast<String, dynamic>() ?? {};
      final gBonus =
          (existing?['googleBonusIssued'] as Map?)?.cast<String, dynamic>() ??
              {};

      for (final q in model.questions.where((q) => q.enabled)) {
        _questionScores.putIfAbsent(q.id, () => 5);
      }

      if (!mounted) return;
      setState(() {
        _campaign = model;
        _restaurantName =
            (data['restaurantName'] ?? 'Our Restaurant').toString();
        _customerName = (data['customerFirstName'] ?? 'Guest').toString();
        _currency = (data['currencySymbol'] ?? '₹').toString();
        _submitted = data['alreadySubmitted'] == true;
        _couponCode = (reward['couponCode'] ?? '').toString();
        _aiThankYou = (existing?['aiSuggestedReply'] ?? '').toString();
        _googleClaimed = existing?['googleReviewClaimed'] == true;
        _googleBonusCouponCode = (gBonus['couponCode'] ?? '').toString();
        _loading = false;
      });
    } catch (e) {
      if (_isDemoToken(widget.token)) {
        final fallbackCampaign = FeedbackCampaignModel(
          rewardEnabled: true,
          rewardType: 'flat_discount',
          discountValue: 25,
          googleReviewEnabled: true,
          googleBonusEnabled: true,
          googleBonusRewardType: 'percentage',
          googleBonusDiscountValue: 10,
        );
        for (final q in fallbackCampaign.questions.where((q) => q.enabled)) {
          _questionScores.putIfAbsent(q.id, () => 5);
        }
        if (!mounted) return;
        setState(() {
          _demoFallbackMode = true;
          _campaign = fallbackCampaign;
          _restaurantName = widget.previewStoreName ?? 'Pizza Da Dabha';
          _customerName = 'Guest';
          _currency = widget.previewCurrency ?? '₹';
          _loading = false;
          _error = null;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _submit() async {
    final campaign = _campaign;
    if (campaign == null) return;
    if (!_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please accept Terms & Conditions to submit feedback.'),
          backgroundColor: FeedbackTheme.cobalt,
        ),
      );
      return;
    }

    if (_isPreviewMode) {
      setState(() {
        _submitted = true;
        _couponCode = 'FB-PREVIEW25';
        _aiThankYou = 'Your feedback has been recorded.';
      });
      return;
    }

    setState(() => _submitting = true);
    try {
      final qList = campaign.questions
          .where((q) => q.enabled)
          .map((q) => {
                'questionId': q.id,
                'questionText': q.text,
                'score': _questionScores[q.id] ?? 5,
              })
          .toList();

      final res = await _api.submitPublicForm(
        widget.token,
        rating: _rating,
        reviewStyle: campaign.reviewStyle,
        questionResponses: qList,
        selectedCategories: _selectedCategories.toList(),
        discoverySource: _discoverySource,
        comment: _commentCtrl.text.trim(),
      );

      final reward =
          (res['rewardCoupon'] as Map?)?.cast<String, dynamic>() ?? {};
      final resp = (res['response'] as Map?)?.cast<String, dynamic>() ?? {};

      if (!mounted) return;
      setState(() {
        _submitted = true;
        _submitting = false;
        _couponCode = (reward['couponCode'] ?? '').toString();
        _aiThankYou = (resp['aiSuggestedReply'] ?? '').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not submit feedback: $e'),
          backgroundColor: FeedbackTheme.rose,
        ),
      );
    }
  }

  Future<void> _handleGoogleBonus() async {
    final campaign = _campaign;
    if (campaign == null) return;

    final link = campaign.googleReviewUrl.trim();
    if (link.isNotEmpty) {
      final uri = Uri.tryParse(link);
      if (uri != null) {
        unawaitedLaunch(uri);
      }
    }

    if (_isPreviewMode) {
      setState(() {
        _googleClaimed = true;
        _googleBonusCouponCode = 'GR-PREVIEW';
      });
      return;
    }

    setState(() => _claimingGoogle = true);
    try {
      final res = await _api.claimGoogleReviewBonus(widget.token);
      final bonus =
          (res['bonusCoupon'] as Map?)?.cast<String, dynamic>() ?? {};
      final unlockedFb =
          (res['unlockedFeedbackReward'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _claimingGoogle = false;
        _googleClaimed = true;
        _googleBonusCouponCode = (bonus['couponCode'] ?? '').toString();
        if (_couponCode.isEmpty &&
            (unlockedFb['couponCode'] ?? '').toString().isNotEmpty) {
          _couponCode = unlockedFb['couponCode'].toString();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _claimingGoogle = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Google bonus update: $e')),
      );
    }
  }

  void unawaitedLaunch(Uri uri) {
    launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: FeedbackTheme.pageTop,
        body: const Center(
          child: CircularProgressIndicator(color: FeedbackTheme.cobalt),
        ),
      );
    }

    if (_error != null || _campaign == null) {
      return FeedbackScaffold(
        header: const FeedbackTopBar(title: 'Customer Feedback'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FeedbackCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.link_off_rounded,
                      size: 46, color: FeedbackTheme.inkMuted),
                  const SizedBox(height: 12),
                  const Text(
                    'Feedback Link Unavailable',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: FeedbackTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _error ?? 'Please check the link sent to your WhatsApp.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: FeedbackTheme.inkSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final c = _campaign!;
    final accent = c.themeColor;
    final textCol = c.textColor;
    final hasRewardCallout = c.rewardEnabled || c.googleBonusEnabled;
    final ratingScore = _rating.round().clamp(1, 5);
    final lockScratchUntilReview = c.googleReviewEnabled && !_googleClaimed;

    final formContent = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_submitted) ...[
                // Page 2 Box 1: Curved Compact Branded Header (No Overlaps!)
                FeedbackShareExperienceBanner(
                  campaign: c,
                  storeName: _restaurantName,
                  height: 102,
                  compactMode: true,
                  borderRadius: BorderRadius.circular(24),
                ),
                const SizedBox(height: 12),

                // Page 2 Box 2: Curved Emerald Thank You Card
                FeedbackCard(
                  borderRadius: 24,
                  borderColor: FeedbackTheme.emeraldBorder,
                  gradientColors: const [Colors.white, Color(0xFFF3FDF7)],
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFDCFCE7), Color(0xFFBBF7D0)],
                          ),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x2216A34A),
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.check_circle_rounded,
                          color: FeedbackTheme.emerald,
                          size: 32,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Thank You, $_customerName!',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: textCol,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _aiThankYou.isNotEmpty
                                  ? _aiThankYou
                                  : 'Your feedback has been recorded.',
                              style: const TextStyle(
                                color: FeedbackTheme.inkSecondary,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Review Us on Google Card (Gate to unlock Scratch Card Reward)
                if (c.googleReviewEnabled)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: FeedbackCard(
                      borderColor: FeedbackTheme.cobaltBorder,
                      gradientColors: const [
                        Colors.white,
                        Color(0xFFF3F8FF),
                      ],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 34,
                                          height: 34,
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: FeedbackTheme.cardBorder,
                                            ),
                                          ),
                                          child: const Center(
                                            child: GoogleGLogo(size: 19),
                                          ),
                                        ),
                                        const SizedBox(width: 9),
                                        const Expanded(
                                          child: Text(
                                            'Review Us on Google',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 15,
                                              color: FeedbackTheme.ink,
                                              letterSpacing: -0.2,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Help others know about us by sharing your experience on Google.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.35,
                                        color: FeedbackTheme.inkSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              const FeedbackGoogleMiniReviewArtwork(),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (_googleClaimed)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: FeedbackTheme.emeraldSoft,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: FeedbackTheme.emeraldBorder,
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.verified_rounded,
                                    color: FeedbackTheme.emerald,
                                    size: 18,
                                  ),
                                  SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Google Review Completed — Scratch Card Unlocked!',
                                      maxLines: 2,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: FeedbackTheme.emerald,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            SizedBox(
                              height: 46,
                              child: OutlinedButton.icon(
                                onPressed:
                                    _claimingGoogle ? null : _handleGoogleBonus,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: FeedbackTheme.cobalt,
                                  side: const BorderSide(
                                    color: FeedbackTheme.cobaltBorder,
                                    width: 1.4,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon: _claimingGoogle
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 17,
                                      ),
                                label: const Text(
                                  'Review on Google & Claim Bonus',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                // Claim Your Bonus! + Interactive Scratch Card (Exclusively for feedback+review customers)
                FeedbackCard(
                  margin: EdgeInsets.zero,
                  borderColor: FeedbackTheme.cobaltBorder,
                  gradientColors: const [
                    Color(0xFFF7FAFF),
                    Color(0xFFEEF5FF),
                  ],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: FeedbackTheme.cobaltBorder,
                              ),
                            ),
                            child: Image.asset(
                              'assets/images/coupon_gift_gold_3d.png',
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.card_giftcard_rounded,
                                color: FeedbackTheme.cobalt,
                                size: 26,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Claim Your Bonus!',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                    color: FeedbackTheme.ink,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lockScratchUntilReview
                                      ? 'Review on Google and scratch the card to get your exclusive reward.'
                                      : 'Scratch the card below to reveal your exclusive coupon!',
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    height: 1.3,
                                    color: FeedbackTheme.inkSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FeedbackScratchRewardCard(
                        primaryCouponCode:
                            _couponCode.isNotEmpty ? _couponCode : null,
                        bonusCouponCode: _googleBonusCouponCode.isNotEmpty
                            ? _googleBonusCouponCode
                            : null,
                        rewardHeadline:
                            '${FeedbackCampaignModel.formatSingleReward(enabled: c.rewardEnabled, rewardType: c.rewardType, value: c.discountValue, giftName: c.giftItemName, currency: _currency)} on your next visit',
                        bonusHeadline: c.googleBonusEnabled
                            ? '${FeedbackCampaignModel.formatSingleReward(enabled: true, rewardType: c.googleBonusRewardType, value: c.googleBonusDiscountValue, giftName: c.googleBonusGiftName, currency: _currency)} Google Review Bonus'
                            : '',
                        lockedUntilReview: lockScratchUntilReview,
                        isRevealed: _scratchRevealed,
                        onRevealed: () =>
                            setState(() => _scratchRevealed = true),
                        accent: accent,
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: FeedbackTheme.cardBorder),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: FeedbackTheme.cobalt,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'This coupon is applicable on your next visit. Valid for ${c.validityDays > 0 ? '${c.validityDays} days' : 'a limited time'} only.',
                                style: const TextStyle(
                                  fontSize: 11.2,
                                  height: 1.3,
                                  color: FeedbackTheme.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                if (_isPreviewMode) ...[
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _submitted = false;
                      _googleClaimed = false;
                      _scratchRevealed = false;
                      _googleBonusCouponCode = '';
                    }),
                    icon: const Icon(Icons.replay_rounded, size: 16),
                    label: const Text('Reset & Preview Form Again'),
                    style: TextButton.styleFrom(
                      foregroundColor: FeedbackTheme.cobalt,
                    ),
                  ),
                ],
              ] else ...[
                // Page 1 Box 1: Clean Curved Hero Banner (Zero Overlapping!)
                FeedbackShareExperienceBanner(
                  campaign: c,
                  storeName: _restaurantName,
                  height: 158,
                  borderRadius: BorderRadius.circular(24),
                ),

                if (hasRewardCallout) ...[
                  const SizedBox(height: 12),
                  // Page 1 Box 2: Dedicated Curved Reward Card
                  FeedbackGetRewardBannerCard(
                    rewardSummary: c.rewardEnabled
                        ? FeedbackCampaignModel.formatSingleReward(
                            enabled: true,
                            rewardType: c.rewardType,
                            value: c.discountValue,
                            giftName: c.giftItemName,
                            currency: _currency,
                          )
                        : FeedbackCampaignModel.formatSingleReward(
                            enabled: true,
                            rewardType: c.googleBonusRewardType,
                            value: c.googleBonusDiscountValue,
                            giftName: c.googleBonusGiftName,
                            currency: _currency,
                          ),
                    bonusSummary: c.rewardEnabled &&
                            c.googleReviewEnabled &&
                            c.googleBonusEnabled
                        ? '${FeedbackCampaignModel.formatSingleReward(enabled: true, rewardType: c.googleBonusRewardType, value: c.googleBonusDiscountValue, giftName: c.googleBonusGiftName, currency: _currency)} Google Review Bonus'
                        : null,
                    accent: accent,
                  ),
                ],
                const SizedBox(height: 12),

                // Main Feedback Card
                FeedbackCard(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'How was your overall experience at $_restaurantName?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: textCol,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Hi $_customerName, rate your visit to unlock ${c.buildRewardSummaryText(currency: _currency)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildRatingSelector(c.reviewStyle, accent),
                      const SizedBox(height: 8),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: FeedbackTheme.amberSoft,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFFFDE68A),
                            ),
                          ),
                          child: Text(
                            FeedbackOptionIconResolver.ratingDescriptor(
                              ratingScore,
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ),

                      if (c.questions.any((q) => q.enabled)) ...[
                        const SizedBox(height: 18),
                        const Divider(height: 1, color: FeedbackTheme.cardBorder),
                        const SizedBox(height: 14),
                        Text(
                          'Rate Key Highlights',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: textCol,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final q in c.questions.where((q) => q.enabled)) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: FeedbackTheme.sunkenSurface,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: FeedbackTheme.cardBorder),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    q.text,
                                    style: const TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w700,
                                      color: FeedbackTheme.ink,
                                    ),
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List.generate(5, (i) {
                                    final val = i + 1;
                                    final active =
                                        (_questionScores[q.id] ?? 5) >= val;
                                    return InkWell(
                                      onTap: () => setState(
                                        () => _questionScores[q.id] = val,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 1.5,
                                        ),
                                        child: Icon(
                                          active
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          color: active
                                              ? const Color(0xFFF59E0B)
                                              : FeedbackTheme.inkMuted,
                                          size: 20,
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],

                      if (c.categories.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Please share your feedback on the following:',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: textCol,
                          ),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.maxWidth;
                            const spacing = 8.0;
                            final cols = w >= 410 ? 3 : 3;
                            final tileW =
                                ((w - spacing * (cols - 1)) / cols)
                                    .clamp(80.0, 160.0);
                            return Wrap(
                              spacing: spacing,
                              runSpacing: 9,
                              children: c.categories.map((cat) {
                                final selected =
                                    _selectedCategories.contains(cat);
                                return SizedBox(
                                  width: tileW,
                                  child: FeedbackTileOptionCard(
                                    label: cat,
                                    selected: selected,
                                    accent: accent,
                                    onTap: () {
                                      setState(() {
                                        if (selected) {
                                          _selectedCategories.remove(cat);
                                        } else {
                                          _selectedCategories.add(cat);
                                        }
                                      });
                                    },
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        ),
                      ],

                      if (c.discoveryOptions.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text(
                          'Where did you discover us?',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: textCol,
                          ),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.maxWidth;
                            const spacing = 7.0;
                            final cols = w >= 390 ? 4 : 3;
                            final tileW =
                                ((w - spacing * (cols - 1)) / cols)
                                    .clamp(68.0, 130.0);
                            return Wrap(
                              spacing: spacing,
                              runSpacing: 8,
                              children: c.discoveryOptions.map((src) {
                                final sel = _discoverySource == src;
                                return SizedBox(
                                  width: tileW,
                                  child: FeedbackTileOptionCard(
                                    label: src,
                                    selected: sel,
                                    isDiscovery: true,
                                    accent: accent,
                                    minHeight: 72,
                                    onTap: () => setState(
                                      () => _discoverySource = sel ? '' : src,
                                    ),
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        ),
                      ],

                      const SizedBox(height: 18),
                      RichText(
                        text: TextSpan(
                          text: 'Any additional comments? ',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: textCol,
                          ),
                          children: const [
                            TextSpan(
                              text: '(Optional)',
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                color: FeedbackTheme.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: FeedbackTheme.sunkenSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: FeedbackTheme.cardBorder),
                        ),
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            TextField(
                              controller: _commentCtrl,
                              maxLines: 3,
                              maxLength: 300,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(
                                fontSize: 13,
                                color: FeedbackTheme.ink,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                counterText: '',
                                hintText:
                                    'Share your thoughts, suggestions or what you liked the most...',
                                hintStyle: TextStyle(
                                  fontSize: 12.2,
                                  color: FeedbackTheme.inkMuted,
                                ),
                              ),
                            ),
                            Text(
                              '${_commentCtrl.text.length}/300',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: FeedbackTheme.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Interactive Terms & Conditions row
                      Row(
                        children: [
                          InkWell(
                            onTap: () => setState(
                              () => _agreedToTerms = !_agreedToTerms,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: _agreedToTerms ? accent : Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _agreedToTerms
                                      ? accent
                                      : FeedbackTheme.cardBorder,
                                  width: 1.5,
                                ),
                              ),
                              child: _agreedToTerms
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 9),
                          const Text(
                            'I agree to the ',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: FeedbackTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Flexible(
                            child: GestureDetector(
                              onTap: () => _showTermsModal(c),
                              child: Text(
                                'Terms & Conditions',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: accent,
                                  fontWeight: FontWeight.w800,
                                  decoration: TextDecoration.underline,
                                  decorationColor: accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      FeedbackPrimaryButton(
                        label: 'Submit Feedback & Claim Reward',
                        icon: Icons.send_rounded,
                        loading: _submitting,
                        onTap: _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (_isEmbeddedPreview) {
      return Theme(
        data: FeedbackTheme.lightTheme(),
        child: Material(
          type: MaterialType.transparency,
          child: formContent,
        ),
      );
    }

    final canPop = Navigator.of(context).canPop();
    return FeedbackScaffold(
      header: canPop
          ? FeedbackTopBar(
              title: _restaurantName,
              showBack: true,
            )
          : const SizedBox(height: 6),
      body: formContent,
    );
  }

  void _showTermsModal(FeedbackCampaignModel c) {
    final terms = c.termsAndConditions.isNotEmpty
        ? c.termsAndConditions
        : <String>[
            'Reward coupon is exclusively unlocked after completing feedback${c.googleReviewEnabled ? ' and Google review' : ''}.',
            if (c.minSpendEnabled && c.minSpendAmount > 0)
              'Valid on minimum order spend of $_currency${c.minSpendAmount.toStringAsFixed(0)} on your next visit.',
            'Applicable once per customer bill and cannot be clubbed with public storefront promos.',
            if (c.validityDays > 0)
              'Valid for ${c.validityDays} days from date of issue.',
          ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Reward Terms & Conditions',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: FeedbackTheme.ink,
                ),
              ),
              const SizedBox(height: 10),
              for (final line in terms)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: FeedbackTheme.cobalt,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          line,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: FeedbackTheme.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRatingSelector(String style, Color accent) {
    if (style == 'thumbs') {
      final isUp = _rating >= 3;
      return Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _rating = 5),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: isUp
                      ? FeedbackTheme.emeraldSoft
                      : FeedbackTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isUp
                        ? FeedbackTheme.emerald
                        : FeedbackTheme.cardBorder,
                    width: isUp ? 1.6 : 1.1,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(Icons.thumb_up_rounded,
                        color: isUp
                            ? FeedbackTheme.emerald
                            : FeedbackTheme.inkSecondary,
                        size: 28),
                    const SizedBox(height: 4),
                    const Text('Loved It',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _rating = 1),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: !isUp
                      ? FeedbackTheme.roseSoft
                      : FeedbackTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color:
                        !isUp ? FeedbackTheme.rose : FeedbackTheme.cardBorder,
                    width: !isUp ? 1.6 : 1.1,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(Icons.thumb_down_rounded,
                        color: !isUp
                            ? FeedbackTheme.rose
                            : FeedbackTheme.inkSecondary,
                        size: 28),
                    const SizedBox(height: 4),
                    const Text('Needs Work',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (style == 'emoji') {
      const emojis = ['😡', '😕', '😐', '😊', '😍'];
      return Row(
        children: List.generate(5, (i) {
          final val = (i + 1).toDouble();
          final sel = _rating.round() == i + 1;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == 4 ? 0 : 7),
              child: InkWell(
                onTap: () => setState(() => _rating = val),
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: sel
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFEFF6FF), Color(0xFFDBEAFE)],
                          )
                        : const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white, Color(0xFFF6F9FF)],
                          ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: sel ? accent : FeedbackTheme.cardBorder,
                      width: sel ? 1.8 : 1.1,
                    ),
                    boxShadow: sel
                        ? [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.16),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [
                            BoxShadow(
                              color: Color(0x0A0F172A),
                              blurRadius: 5,
                              offset: Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Text(emojis[i], style: const TextStyle(fontSize: 25)),
                ),
              ),
            ),
          );
        }),
      );
    }

    if (style == 'rating_1_5') {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(5, (i) {
          final val = (i + 1).toDouble();
          final sel = _rating.round() == i + 1;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == 4 ? 0 : 8),
              child: InkWell(
                onTap: () => setState(() => _rating = val),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sel ? accent : FeedbackTheme.sunkenSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: sel ? accent : FeedbackTheme.cardBorder,
                    ),
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: sel ? Colors.white : FeedbackTheme.ink,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (i) {
        final val = (i + 1).toDouble();
        final active = _rating >= val;
        return IconButton(
          onPressed: () => setState(() => _rating = val),
          icon: Icon(
            active ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 36,
            color: active ? Colors.amber : FeedbackTheme.inkMuted,
          ),
        );
      }),
    );
  }
}
