import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'feedback_ui_components.dart';

/// Resolves clean theme icons for feedback categories & discovery channels.
class FeedbackOptionIconResolver {
  static (IconData, Color, Color) resolveCategoryVisual(
    String rawLabel, {
    bool isDiscovery = false,
  }) {
    final key = rawLabel.toLowerCase();
    if (!isDiscovery) {
      if (key.contains('staff') ||
          key.contains('service') ||
          key.contains('hospitality') ||
          key.contains('behaviour')) {
        return (
          Icons.support_agent_rounded,
          const Color(0xFF0A66FF),
          const Color(0xFFEAF2FF),
        );
      }
      if (key.contains('quality') ||
          key.contains('food') ||
          key.contains('taste')) {
        return (
          Icons.workspace_premium_rounded,
          const Color(0xFFD97706),
          const Color(0xFFFFF4E3),
        );
      }
      if (key.contains('hygiene') ||
          key.contains('clean') ||
          key.contains('sanit')) {
        return (
          Icons.verified_user_rounded,
          const Color(0xFF16A34A),
          const Color(0xFFEAFBF0),
        );
      }
      if (key.contains('venue') ||
          key.contains('location') ||
          key.contains('ambience') ||
          key.contains('seating')) {
        return (
          Icons.location_on_rounded,
          const Color(0xFF2563EB),
          const Color(0xFFEFF6FF),
        );
      }
      if (key.contains('price') ||
          key.contains('value') ||
          key.contains('worth') ||
          key.contains('billing')) {
        return (
          Icons.monetization_on_rounded,
          const Color(0xFF0284C7),
          const Color(0xFFE0F2FE),
        );
      }
      if (key.contains('speed') ||
          key.contains('fast') ||
          key.contains('wait') ||
          key.contains('packaging') ||
          key.contains('delivery')) {
        return (
          Icons.bolt_rounded,
          const Color(0xFF0F4C81),
          const Color(0xFFEAF2FF),
        );
      }
      return (
        Icons.chat_bubble_outline_rounded,
        const Color(0xFF4F46E5),
        const Color(0xFFEEF2FF),
      );
    }

    if (key.contains('social') ||
        key.contains('insta') ||
        key.contains('facebook') ||
        key.contains('meta')) {
      return (
        Icons.camera_alt_outlined,
        const Color(0xFFDB2777),
        const Color(0xFFFDF2F8),
      );
    }
    if (key.contains('internet') ||
        key.contains('google') ||
        key.contains('search') ||
        key.contains('map') ||
        key.contains('site')) {
      return (
        Icons.public_rounded,
        const Color(0xFF156EF5),
        const Color(0xFFEAF2FF),
      );
    }
    if (key.contains('friend') ||
        key.contains('family') ||
        key.contains('contact') ||
        key.contains('word') ||
        key.contains('refer')) {
      return (
        Icons.groups_outlined,
        const Color(0xFF0284C7),
        const Color(0xFFE0F2FE),
      );
    }
    if (key.contains('news') ||
        key.contains('blog') ||
        key.contains('paper') ||
        key.contains('media')) {
      return (
        Icons.newspaper_rounded,
        const Color(0xFF4F46E5),
        const Color(0xFFEEF2FF),
      );
    }
    if (key.contains('walk') ||
        key.contains('pass') ||
        key.contains('street') ||
        key.contains('store')) {
      return (
        Icons.directions_walk_rounded,
        const Color(0xFF16A34A),
        const Color(0xFFEAFBF0),
      );
    }
    if (key.contains('zomato') ||
        key.contains('swiggy') ||
        key.contains('delivery') ||
        key.contains('app')) {
      return (
        Icons.delivery_dining_rounded,
        const Color(0xFFEA580C),
        const Color(0xFFFFF7ED),
      );
    }
    return (
      Icons.more_horiz_rounded,
      const Color(0xFF0A66FF),
      const Color(0xFFEAF2FF),
    );
  }

  static String ratingDescriptor(int score) {
    switch (score.clamp(1, 5)) {
      case 5:
        return '5 / 5 - Excellent';
      case 4:
        return '4 / 5 - Good';
      case 3:
        return '3 / 5 - Average';
      case 2:
        return '2 / 5 - Needs Improvement';
      default:
        return '1 / 5 - Poor';
    }
  }
}

/// Curved-corner reward card below the hero banner (no overlapping!)
class FeedbackGetRewardBannerCard extends StatelessWidget {
  final String rewardSummary;
  final String? bonusSummary;
  final Color accent;
  final String? headline;

  const FeedbackGetRewardBannerCard({
    super.key,
    required this.rewardSummary,
    this.bonusSummary,
    this.accent = FeedbackTheme.cobalt,
    this.headline,
  });

  @override
  Widget build(BuildContext context) {
    final cleanSummary =
        rewardSummary.trim().isEmpty ? 'Special Reward' : rewardSummary.trim();
    final cleanBonus = bonusSummary?.trim() ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFF3F8FF)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: FeedbackTheme.cobaltBorder.withValues(alpha: 0.75),
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140A66FF),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFEAF2FF), Color(0xFFD6E7FF)],
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: FeedbackTheme.cobaltBorder.withValues(alpha: 0.8),
              ),
            ),
            child: Image.asset(
              'assets/images/coupon_gift_gold_3d.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.card_giftcard_rounded,
                color: FeedbackTheme.cobalt,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline ?? 'Get Reward!',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: FeedbackTheme.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    const Text(
                      'Share feedback & get',
                      style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: FeedbackTheme.inkSecondary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            FeedbackTheme.cobaltStart,
                            accent,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.25),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        cleanSummary.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    const Text(
                      'on next visit!',
                      style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: FeedbackTheme.inkSecondary,
                      ),
                    ),
                  ],
                ),
                if (cleanBonus.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: FeedbackTheme.emeraldSoft,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: FeedbackTheme.emeraldBorder),
                    ),
                    child: Text(
                      '+ $cleanBonus',
                      style: const TextStyle(
                        fontSize: 10.2,
                        fontWeight: FontWeight.w800,
                        color: FeedbackTheme.emerald,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon + label neumorphic grid tile with top-right check badge matching
/// Page 1 feedback category & discovery selectors in Apna POS cobalt palette.
class FeedbackTileOptionCard extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool isDiscovery;
  final Color accent;
  final double minHeight;

  const FeedbackTileOptionCard({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.isDiscovery = false,
    this.accent = FeedbackTheme.cobalt,
    this.minHeight = 76,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, iconColor, iconBg) =
        FeedbackOptionIconResolver.resolveCategoryVisual(
      label,
      isDiscovery: isDiscovery,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              constraints: BoxConstraints(minHeight: minHeight),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: selected
                      ? [
                          const Color(0xFFEFF6FF),
                          const Color(0xFFE0ECFF),
                        ]
                      : const [
                          Colors.white,
                          Color(0xFFF7FAFF),
                        ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? accent : FeedbackTheme.cardBorder,
                  width: selected ? 1.45 : 1.0,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.14),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : const [
                        BoxShadow(
                          color: Color(0x0A0F172A),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isDiscovery || !selected ? iconBg : accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      icon,
                      size: isDiscovery ? 20 : 17,
                      color: isDiscovery || !selected ? iconColor : accent,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.6,
                      height: 1.18,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                      color: selected ? FeedbackTheme.ink : const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (selected)
          Positioned(
            top: -5,
            right: -4,
            child: Container(
              width: 19,
              height: 19,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.3),
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 11.5,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

/// Decorative mini Google review card artwork displayed on the Page 2
/// "Review Us on Google" panel.
class FeedbackGoogleMiniReviewArtwork extends StatelessWidget {
  const FeedbackGoogleMiniReviewArtwork({super.key});

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: 0.08,
      child: Container(
        width: 86,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFEEF5FF)],
          ),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: FeedbackTheme.cobaltBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x180A66FF),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Google',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: FeedbackTheme.cobalt,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                5,
                (_) => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 0.5),
                  child: Icon(
                    Icons.star_rounded,
                    size: 11,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 5,
              width: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFD6E4FA),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              height: 5,
              width: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFE2ECF9),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              height: 5,
              width: 50,
              decoration: BoxDecoration(
                color: const Color(0xFFE2ECF9),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive Apna POS Cobalt Scratch-Off Reward Card shown on Page 2.
/// Keeps coupon code hidden until feedback + Google review conditions are met
/// AND the customer scratches (or taps to reveal) the silver foil overlay.
class FeedbackScratchRewardCard extends StatefulWidget {
  final String? primaryCouponCode;
  final String? bonusCouponCode;
  final String rewardHeadline;
  final String bonusHeadline;
  final bool lockedUntilReview;
  final bool isRevealed;
  final VoidCallback? onRevealed;
  final Color accent;

  const FeedbackScratchRewardCard({
    super.key,
    required this.primaryCouponCode,
    this.bonusCouponCode,
    required this.rewardHeadline,
    this.bonusHeadline = '',
    this.lockedUntilReview = false,
    this.isRevealed = false,
    this.onRevealed,
    this.accent = FeedbackTheme.cobalt,
  });

  @override
  State<FeedbackScratchRewardCard> createState() =>
      _FeedbackScratchRewardCardState();
}

class _FeedbackScratchRewardCardState extends State<FeedbackScratchRewardCard> {
  static const int _gridCols = 12;
  static const int _gridRows = 5;
  static const int _revealCellThreshold = 26;

  final List<Offset?> _strokes = <Offset?>[];
  final Set<int> _scratchedBuckets = <int>{};
  late bool _revealed;
  bool _showSwipeHint = false;
  Size _canvasSize = const Size(300, 158);
  String? _copiedCode;

  @override
  void initState() {
    super.initState();
    _revealed = widget.isRevealed && !widget.lockedUntilReview;
  }

  @override
  void didUpdateWidget(covariant FeedbackScratchRewardCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRevealed && !widget.lockedUntilReview && !_revealed) {
      _revealed = true;
    }
    if (widget.lockedUntilReview && _revealed) {
      _revealed = false;
      _strokes.clear();
      _scratchedBuckets.clear();
    }
  }

  void _recordScratchPoint(Offset localPos) {
    if (widget.lockedUntilReview || _revealed) return;
    setState(() {
      _showSwipeHint = false;
      _strokes.add(localPos);
      if (_canvasSize.width > 0 && _canvasSize.height > 0) {
        final col = ((localPos.dx / _canvasSize.width) * _gridCols)
            .floor()
            .clamp(0, _gridCols - 1);
        final row = ((localPos.dy / _canvasSize.height) * _gridRows)
            .floor()
            .clamp(0, _gridRows - 1);
        for (var dr = -1; dr <= 1; dr++) {
          for (var dc = -1; dc <= 1; dc++) {
            final nr = row + dr;
            final nc = col + dc;
            if (nr >= 0 && nr < _gridRows && nc >= 0 && nc < _gridCols) {
              _scratchedBuckets.add(nr * _gridCols + nc);
            }
          }
        }
      }
    });

    if (_scratchedBuckets.length >= _revealCellThreshold) {
      _completeReveal();
    }
  }

  void _completeReveal() {
    if (widget.lockedUntilReview || _revealed) return;
    setState(() => _revealed = true);
    widget.onRevealed?.call();
  }

  double get _scratchProgress =>
      (_scratchedBuckets.length / _revealCellThreshold).clamp(0.0, 1.0);

  void _copyCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    setState(() => _copiedCode = code);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Coupon "$code" copied!'),
        backgroundColor: FeedbackTheme.cobalt,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String? get _effectiveCode {
    final bonus = widget.bonusCouponCode?.trim() ?? '';
    final primary = widget.primaryCouponCode?.trim() ?? '';
    if (bonus.isNotEmpty) return bonus;
    if (primary.isNotEmpty) return primary;
    return null;
  }

  String get _effectiveHeadline {
    final hasBonus = (widget.bonusCouponCode?.trim().isNotEmpty ?? false) &&
        widget.bonusHeadline.trim().isNotEmpty;
    if (hasBonus) return widget.bonusHeadline.trim();
    return widget.rewardHeadline.trim().isNotEmpty
        ? widget.rewardHeadline.trim()
        : 'Exclusive Customer Reward';
  }

  @override
  Widget build(BuildContext context) {
    final code = _effectiveCode;
    final primary = widget.primaryCouponCode?.trim() ?? '';
    final bonus = widget.bonusCouponCode?.trim() ?? '';
    final showSecondaryCode =
        bonus.isNotEmpty && primary.isNotEmpty && bonus != primary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Color(0x260A66FF),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipPath(
            clipper: const _ScratchTicketClipper(),
            child: CustomPaint(
              foregroundPainter: const _ScratchTicketBorderPainter(),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 164),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF0A2458),
                      Color(0xFF156EF5),
                      Color(0xFF0A49B8),
                    ],
                  ),
                ),
                child: Stack(
                  children: [
                    // Corner watermark gift icons matching reference ticket card
                    const Positioned(
                      top: 12,
                      left: 16,
                      child: Icon(
                        Icons.card_giftcard_rounded,
                        size: 24,
                        color: Color(0x1EFFFFFF),
                      ),
                    ),
                    const Positioned(
                      top: 12,
                      right: 16,
                      child: Icon(
                        Icons.card_giftcard_rounded,
                        size: 24,
                        color: Color(0x1EFFFFFF),
                      ),
                    ),
                    const Positioned(
                      bottom: 12,
                      left: 16,
                      child: Icon(
                        Icons.card_giftcard_rounded,
                        size: 24,
                        color: Color(0x1EFFFFFF),
                      ),
                    ),
                    const Positioned(
                      bottom: 12,
                      right: 16,
                      child: Icon(
                        Icons.card_giftcard_rounded,
                        size: 24,
                        color: Color(0x1EFFFFFF),
                      ),
                    ),

                    // Unlocked coupon layer underneath foil (NEVER rendered while locked!)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 18,
                      ),
                      child: Center(
                        child: widget.lockedUntilReview
                            ? const SizedBox(height: 126)
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0x26FFFFFF),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: const Color(0x55FFFFFF),
                                      ),
                                    ),
                                    child: Text(
                                      _effectiveHeadline.toUpperCase(),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFE0F2FE),
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  if (code != null) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(14),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x22000000),
                                            blurRadius: 8,
                                            offset: Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: SelectableText(
                                              code,
                                              style: const TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w900,
                                                color: FeedbackTheme.ink,
                                                letterSpacing: 1.1,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          InkWell(
                                            onTap: () => _copyCode(code),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: FeedbackTheme.cobaltSoft,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    _copiedCode == code
                                                        ? Icons.check_rounded
                                                        : Icons.copy_rounded,
                                                    size: 13,
                                                    color: FeedbackTheme.cobalt,
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Text(
                                                    _copiedCode == code
                                                        ? 'Copied'
                                                        : 'Copy',
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          FeedbackTheme.cobalt,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (showSecondaryCode) ...[
                                      const SizedBox(height: 6),
                                      GestureDetector(
                                        onTap: () => _copyCode(primary),
                                        child: Text(
                                          'Feedback Reward Code: $primary (Tap to copy)',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFDBEAFE),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ] else ...[
                                    const Text(
                                      'Thank you! Your reward is registered.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ),

            // Locked overlay OR Interactive Silver Scratch Overlay
            if (widget.lockedUntilReview)
              Positioned.fill(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        const Color(0xFF1E3A8A).withValues(alpha: 0.92),
                        const Color(0xFF0A49B8).withValues(alpha: 0.94),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.lock_outline_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Complete Google Review Above',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Submit feedback & Google review to unlock this scratch card',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFDBEAFE),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (!_revealed)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _canvasSize =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    return Semantics(
                      label: 'Scratch Here to Reveal Your Coupon',
                      hint: 'Swipe across card to scratch silver foil',
                      child: RawGestureDetector(
                        key: const ValueKey('scratch_reward_gesture_area'),
                        behavior: HitTestBehavior.opaque,
                        gestures: {
                          _ImmediatePanGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                  _ImmediatePanGestureRecognizer>(
                            () => _ImmediatePanGestureRecognizer(),
                            (_ImmediatePanGestureRecognizer instance) {
                              instance.onStart =
                                  (d) => _recordScratchPoint(d.localPosition);
                              instance.onUpdate =
                                  (d) => _recordScratchPoint(d.localPosition);
                              instance.onEnd =
                                  (_) => setState(() => _strokes.add(null));
                            },
                          ),
                          TapGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                  TapGestureRecognizer>(
                            () => TapGestureRecognizer(),
                            (TapGestureRecognizer instance) {
                              instance.onTap = () {
                                if (!_revealed && !widget.lockedUntilReview) {
                                  setState(() => _showSwipeHint = true);
                                }
                              };
                            },
                          ),
                        },
                        child: CustomPaint(
                          painter: _ScratchFoilPainter(
                            strokes: _strokes,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  ),
),
if (!widget.lockedUntilReview && !_revealed) ...[
  const SizedBox(height: 8),
  Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: _showSwipeHint
          ? const Color(0xFFFFF4E3)
          : Colors.white.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: _showSwipeHint
            ? const Color(0xFFFDE68A)
            : FeedbackTheme.cobaltBorder,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.gesture_rounded,
          size: 15,
          color: _showSwipeHint ? FeedbackTheme.amber : FeedbackTheme.cobalt,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _scratchedBuckets.isEmpty
                ? 'Scratch Here — Swipe across foil to reveal your coupon'
                : 'Scratching... ${(_scratchProgress * 100).round()}% revealed',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
              color: _showSwipeHint
                  ? const Color(0xFFB45309)
                  : FeedbackTheme.cobalt,
            ),
          ),
        ),
      ],
    ),
  ),
],
      ],
    );
  }
}

class _ImmediatePanGestureRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _ScratchTicketClipper extends CustomClipper<Path> {
  const _ScratchTicketClipper();

  static Path buildTicketPath(Size size) {
    const cornerRadius = 22.0;
    const notchRadius = 11.0;
    final midY = size.height / 2;

    final path = Path()
      ..moveTo(cornerRadius, 0)
      ..lineTo(size.width - cornerRadius, 0)
      ..quadraticBezierTo(size.width, 0, size.width, cornerRadius)
      ..lineTo(size.width, midY - notchRadius)
      ..arcToPoint(
        Offset(size.width, midY + notchRadius),
        radius: const Radius.circular(notchRadius),
        clockwise: false,
      )
      ..lineTo(size.width, size.height - cornerRadius)
      ..quadraticBezierTo(
        size.width,
        size.height,
        size.width - cornerRadius,
        size.height,
      )
      ..lineTo(cornerRadius, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - cornerRadius)
      ..lineTo(0, midY + notchRadius)
      ..arcToPoint(
        Offset(0, midY - notchRadius),
        radius: const Radius.circular(notchRadius),
        clockwise: false,
      )
      ..lineTo(0, cornerRadius)
      ..quadraticBezierTo(0, 0, cornerRadius, 0)
      ..close();
    return path;
  }

  @override
  Path getClip(Size size) => buildTicketPath(size);

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _ScratchTicketBorderPainter extends CustomPainter {
  const _ScratchTicketBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = _ScratchTicketClipper.buildTicketPath(size);
    final borderPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFDE68A),
          Color(0xFF9AC5FF),
          Color(0xFFFDE68A),
        ],
      ).createShader(Offset.zero & size)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ScratchFoilPainter extends CustomPainter {
  final List<Offset?> strokes;

  const _ScratchFoilPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());

    final foilRect = rect.deflate(10);
    final rrect = RRect.fromRectAndRadius(
      foilRect,
      const Radius.circular(18),
    );
    final foilPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFE7EFFA),
          Color(0xFFC5D5E8),
          Color(0xFFF4F8FF),
          Color(0xFFBBD0E8),
        ],
      ).createShader(foilRect);
    canvas.drawRRect(rrect, foilPaint);

    // Subtle shimmer lines across the silver foil
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 1.6;
    canvas.save();
    canvas.clipRRect(rrect);
    for (double x = -size.height; x < size.width + size.height; x += 26) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height * 0.48, size.height),
        linePaint,
      );
    }
    canvas.restore();

    // Paint the "Scratch Here / to Reveal Your Coupon" directly ON the foil layer
    // so customer strokes physically scratch off both foil & prompt!
    final cx = size.width / 2;
    final cy = size.height / 2;

    // Subtle sparkle + swipe badge strokes in cobalt ink
    final badgeCirclePaint = Paint()
      ..color = const Color(0xFF0A66FF).withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx, cy - 26), 17, badgeCirclePaint);

    final sparklePaint = Paint()
      ..color = const Color(0xFF0A66FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Clean touch/finger outline emblem
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy - 28), radius: 9),
      3.5,
      2.4,
      false,
      sparklePaint,
    );
    final handPath = Path()
      ..moveTo(cx, cy - 30)
      ..lineTo(cx, cy - 17)
      ..moveTo(cx - 4.5, cy - 22)
      ..lineTo(cx - 4.5, cy - 17)
      ..moveTo(cx + 4.5, cy - 22)
      ..lineTo(cx + 4.5, cy - 17);
    canvas.drawPath(handPath, sparklePaint);

    final titlePainter = TextPainter(
      text: const TextSpan(
        text: 'Scratch Here',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w900,
          color: Color(0xFF0D172A),
          letterSpacing: -0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 40);
    titlePainter.paint(
      canvas,
      Offset(cx - titlePainter.width / 2, cy - 4),
    );

    final subPainter = TextPainter(
      text: const TextSpan(
        text: 'to Reveal Your Coupon',
        style: TextStyle(
          fontSize: 12.2,
          fontWeight: FontWeight.w700,
          color: Color(0xFF334155),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 40);
    subPainter.paint(
      canvas,
      Offset(cx - subPainter.width / 2, cy + 18),
    );

    // Clear foil pixels along user scratch path
    final clearPaint = Paint()
      ..blendMode = BlendMode.clear
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 36
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < strokes.length; i++) {
      final p1 = strokes[i];
      if (p1 == null) continue;
      final p2 = (i + 1 < strokes.length) ? strokes[i + 1] : null;
      if (p2 != null) {
        canvas.drawLine(p1, p2, clearPaint);
      } else {
        canvas.drawCircle(p1, 18, clearPaint..style = PaintingStyle.fill);
        clearPaint.style = PaintingStyle.stroke;
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScratchFoilPainter oldDelegate) =>
      oldDelegate.strokes.length != strokes.length;
}
