import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';

class CustomerFeedbackWebScreen extends StatefulWidget {
  final String token;
  final FeedbackApiService? api;

  /// Optional standalone preview campaign when rendering inside FeedbackPreviewScreen
  final FeedbackCampaignModel? previewCampaign;
  final String? previewStoreName;
  final String? previewCurrency;

  const CustomerFeedbackWebScreen({
    super.key,
    this.token = '',
    this.api,
    this.previewCampaign,
    this.previewStoreName,
    this.previewCurrency,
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
  String _couponCode = '';
  String _aiThankYou = '';
  bool _googleClaimed = false;
  String _googleBonusCouponCode = '';

  bool get _isPreviewMode => widget.previewCampaign != null;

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

    if (_isPreviewMode) {
      setState(() {
        _submitted = true;
        _couponCode = 'FB-PREVIEW25';
        _aiThankYou =
            'Thank you for testing the web feedback form! Your coupon unlocks automatically after billing.';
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
      if (!mounted) return;
      setState(() {
        _claimingGoogle = false;
        _googleClaimed = true;
        _googleBonusCouponCode = (bonus['couponCode'] ?? '').toString();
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

    final formContent = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Branded Banner Card matching Screen 2 & Screen 7 culinary design
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: FeedbackShareExperienceBanner(
              campaign: c,
              storeName: _restaurantName,
              height: 108,
            ),
          ),

          if (_submitted) ...[
            FeedbackCard(
              borderColor: FeedbackTheme.emeraldBorder,
              child: Column(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: const BoxDecoration(
                      color: FeedbackTheme.emeraldSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: FeedbackTheme.emerald,
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Thank You, $_customerName!',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _aiThankYou.isNotEmpty
                        ? _aiThankYou
                        : 'Your feedback means a lot to our team.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: FeedbackTheme.inkSecondary,
                      fontSize: 13,
                    ),
                  ),
                  if (_couponCode.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: FeedbackTheme.cobaltSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: FeedbackTheme.cobaltBorder),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'YOUR FEEDBACK REWARD COUPON',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: FeedbackTheme.cobalt,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            _couponCode,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: FeedbackTheme.ink,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${FeedbackCampaignModel.formatSingleReward(enabled: c.rewardEnabled, rewardType: c.rewardType, value: c.discountValue, giftName: c.giftItemName, currency: _currency)} on your next visit',
                            style: const TextStyle(
                              fontSize: 12,
                              color: FeedbackTheme.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            if (c.googleReviewEnabled &&
                (c.googleReviewUrl.isNotEmpty || c.googleBonusEnabled))
              FeedbackCard(
                borderColor: const Color(0xFFFDE68A),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: FeedbackTheme.cardBorder),
                          ),
                          child: const Center(child: GoogleGLogo(size: 20)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Google Review Bonus',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                  color: FeedbackTheme.ink,
                                ),
                              ),
                              Text(
                                c.googleBonusEnabled
                                    ? 'Leave a quick review on Google & unlock ${FeedbackCampaignModel.formatSingleReward(enabled: true, rewardType: c.googleBonusRewardType, value: c.googleBonusDiscountValue, giftName: c.googleBonusGiftName, currency: _currency)}'
                                    : 'Share your experience on Google Maps',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FeedbackTheme.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_googleClaimed && _googleBonusCouponCode.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: FeedbackTheme.emeraldSoft,
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: FeedbackTheme.emeraldBorder),
                        ),
                        child: Text(
                          'Bonus Unlocked: $_googleBonusCouponCode',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: FeedbackTheme.emerald,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      FeedbackPrimaryButton(
                        label: 'Review on Google & Claim Bonus',
                        icon: Icons.open_in_new_rounded,
                        loading: _claimingGoogle,
                        onTap: _handleGoogleBonus,
                      ),
                  ],
                ),
              ),
          ] else ...[
            // Rating Card matching Review Style
            FeedbackCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hi $_customerName, how was your experience?',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Complete feedback to unlock ${c.buildRewardSummaryText(currency: _currency)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildRatingSelector(c.reviewStyle, accent),
                ],
              ),
            ),

            if (c.questions.any((q) => q.enabled))
              FeedbackCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Rate Key Highlights',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final q in c.questions.where((q) => q.enabled)) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                q.text,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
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
                                      () => _questionScores[q.id] = val),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 2),
                                    child: Icon(
                                      active
                                          ? Icons.star_rounded
                                          : Icons.star_outline_rounded,
                                      color: active
                                          ? Colors.amber
                                          : FeedbackTheme.inkMuted,
                                      size: 22,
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
                ),
              ),

            if (c.categories.isNotEmpty)
              FeedbackCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'What stood out?',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: c.categories.map((cat) {
                        final selected = _selectedCategories.contains(cat);
                        return ChoiceChip(
                          label: Text(cat),
                          selected: selected,
                          selectedColor: accent.withValues(alpha: 0.16),
                          labelStyle: TextStyle(
                            color: selected ? accent : FeedbackTheme.ink,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) {
                            setState(() {
                              if (selected) {
                                _selectedCategories.remove(cat);
                              } else {
                                _selectedCategories.add(cat);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

            if (c.discoveryOptions.isNotEmpty)
              FeedbackCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Where did you discover us?',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: c.discoveryOptions.map((src) {
                        final sel = _discoverySource == src;
                        return ChoiceChip(
                          label: Text(src),
                          selected: sel,
                          selectedColor: accent.withValues(alpha: 0.16),
                          labelStyle: TextStyle(
                            color: sel ? accent : FeedbackTheme.ink,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) =>
                              setState(() => _discoverySource = src),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

            FeedbackCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Anything else you would like to share?',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FeedbackInputField(
                    controller: _commentCtrl,
                    hintText: 'Tell us what you loved or what we can improve...',
                    maxLines: 3,
                  ),
                ],
              ),
            ),

            FeedbackPrimaryButton(
              label: 'Submit Feedback & Claim Reward',
              icon: Icons.check_circle_outline_rounded,
              loading: _submitting,
              onTap: _submit,
            ),
          ],
        ],
      ),
    );

    if (_isPreviewMode) {
      return formContent;
    }

    return FeedbackScaffold(
      header: FeedbackTopBar(
        title: _restaurantName,
        leadingIcon: Icons.rate_review_rounded,
      ),
      body: formContent,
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(5, (i) {
          final val = (i + 1).toDouble();
          final sel = _rating.round() == i + 1;
          return InkWell(
            onTap: () => setState(() => _rating = val),
            borderRadius: BorderRadius.circular(14),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: sel
                    ? accent.withValues(alpha: 0.14)
                    : FeedbackTheme.sunkenSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: sel ? accent : FeedbackTheme.cardBorder,
                  width: sel ? 1.6 : 1,
                ),
              ),
              child: Text(emojis[i], style: const TextStyle(fontSize: 26)),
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
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sel ? accent : FeedbackTheme.sunkenSurface,
                    borderRadius: BorderRadius.circular(12),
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
