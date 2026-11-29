import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/sound_service.dart';
import '../services/wallet_service.dart';
import '../../features/wallet/wallet_screen.dart';

/// Sleek frosted glass Available Balance popover anchored beneath the header wallet button.
/// Plays spring-eased opening and smooth closing transitions and animates live balance updates.
class LiquidWalletBalancePopup extends StatefulWidget {
  final double balance;
  final VoidCallback onClose;
  final bool? isOpen;
  final double? topOffset;
  final double? rightOffset;

  const LiquidWalletBalancePopup({
    super.key,
    required this.balance,
    required this.onClose,
    this.isOpen,
    this.topOffset,
    this.rightOffset,
  });

  @override
  State<LiquidWalletBalancePopup> createState() =>
      LiquidWalletBalancePopupState();
}

class LiquidWalletBalancePopupState extends State<LiquidWalletBalancePopup>
    with SingleTickerProviderStateMixin {
  static const double _caretHeight = 7.0;
  static const double _cardRadius = 18.0;
  static const double _arrowCenterFromRight = 65.0;

  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _contentFadeAnimation;
  late final Animation<double> _barrierFadeAnimation;

  late double _fromBalance;
  bool _isClosing = false;

  @override
  void initState() {
    super.initState();
    _fromBalance = widget.balance;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 200),
    );

    _scaleAnimation = Tween<double>(begin: 0.64, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Cubic(0.18, 1.10, 0.32, 1.0),
        reverseCurve: Curves.easeInCubic,
      ),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -14),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
        reverseCurve: const Interval(0.15, 1.0, curve: Curves.easeIn),
      ),
    );

    _contentFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.12, 0.96, curve: Curves.easeOut),
        reverseCurve: const Interval(0.25, 1.0, curve: Curves.easeIn),
      ),
    );

    _barrierFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
      ),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && mounted) {
        setState(() => _isClosing = false);
      }
    });

    if (widget.isOpen != false) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant LiquidWalletBalancePopup oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.balance != widget.balance) {
      _fromBalance = _controller.isDismissed ? widget.balance : oldWidget.balance;
    }

    if (widget.isOpen != null && widget.isOpen != oldWidget.isOpen) {
      if (widget.isOpen!) {
        _isClosing = false;
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  Future<void> _handleClose() async {
    if (_isClosing) return;
    _isClosing = true;
    try {
      await _controller.reverse();
    } catch (_) {}
    if (mounted) {
      _isClosing = false;
      widget.onClose();
    }
  }

  Future<void> _navigateToWalletScreen() async {
    if (_isClosing) return;
    _isClosing = true;
    SoundService.playButtonClick();
    try {
      await _controller.reverse();
    } catch (_) {}
    widget.onClose();
    _isClosing = false;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const WalletScreen(),
      ),
    );
    WalletService().getWalletDetails().then((_) {}, onError: (_) {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isClosed =
        widget.isOpen == false && _controller.isDismissed && !_isClosing;

    if (isClosed) {
      return const SizedBox.shrink();
    }

    final top = widget.topOffset ?? 50.0;
    final right = widget.rightOffset ?? 12.0;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxWidth = math.min(192.0, math.max(162.0, screenWidth - right - 12));
    final minWidth = math.min(162.0, maxWidth);

    return Stack(
      children: [
        // Transparent dismiss barrier with soft tint during open transition
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _barrierFadeAnimation,
            builder: (context, _) {
              if (_controller.value == 0) return const SizedBox.shrink();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleClose,
                child: ColoredBox(
                  color: const Color(0xFF031024).withValues(
                    alpha: 0.08 * _barrierFadeAnimation.value.clamp(0.0, 1.0),
                  ),
                ),
              );
            },
          ),
        ),

        // Popover capsule anchored to the top wallet button caret tip
        Positioned(
          top: top,
          right: right,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Transform.translate(
                offset: _slideAnimation.value,
                child: Transform.scale(
                  scale: _scaleAnimation.value,
                  alignment: const Alignment(0.28, -1.0),
                  child: Opacity(
                    opacity: _fadeAnimation.value.clamp(0.0, 1.0),
                    child: child,
                  ),
                ),
              );
            },
            child: CustomPaint(
              painter: const _LiquidPopoverShellPainter(
                arrowCenterFromRight: _arrowCenterFromRight,
                caretHeight: _caretHeight,
                radius: _cardRadius,
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: _caretHeight),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_cardRadius),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _navigateToWalletScreen,
                        borderRadius: BorderRadius.circular(_cardRadius),
                        splashColor: const Color(0x14007AFF),
                        highlightColor: const Color(0x0A007AFF),
                        child: Container(
                          constraints: BoxConstraints(
                            minWidth: minWidth,
                            maxWidth: maxWidth,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(_cardRadius),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFAFFFFFF),
                                Color(0xF6F8FBFF),
                                Color(0xF2EEF6FF),
                              ],
                              stops: [0.0, 0.55, 1.0],
                            ),
                          ),
                          child: FadeTransition(
                            opacity: _contentFadeAnimation,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 9, 9, 9),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _WalletBadgeIcon(),
                                  const SizedBox(width: 9),
                                  Flexible(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Available Balance',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Color(0xFF64748B),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.05,
                                            height: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        TweenAnimationBuilder<double>(
                                          tween: Tween<double>(
                                            begin: _fromBalance,
                                            end: widget.balance,
                                          ),
                                          duration: const Duration(milliseconds: 280),
                                          curve: Curves.easeOutCubic,
                                          builder: (context, animatedBalance, _) {
                                            return Text(
                                              '₹${animatedBalance.toStringAsFixed(2)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFF0A1D42),
                                                fontSize: 18.5,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: -0.45,
                                                height: 1.12,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 12,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WalletBadgeIcon extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFECFDF5),
            Color(0xFFD1FAE5),
            Color(0xFFA7F3D0),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF6EE7B7).withValues(alpha: 0.75),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withValues(alpha: 0.18),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Image.asset(
        'assets/images/wallet_icon.png',
        width: 24,
        height: 24,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// Paints the unified popover shell with a rounded top caret pointing to the wallet icon.
class _LiquidPopoverShellPainter extends CustomPainter {
  final double arrowCenterFromRight;
  final double caretHeight;
  final double radius;

  const _LiquidPopoverShellPainter({
    required this.arrowCenterFromRight,
    required this.caretHeight,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, caretHeight, size.width, size.height - caretHeight);
    final path = _buildPopoverPath(rect, size.width - arrowCenterFromRight);

    canvas.drawShadow(
      path.shift(const Offset(0, 6)),
      const Color(0xFF04132C).withValues(alpha: 0.24),
      16,
      true,
    );

    final fillPaint = Paint()
      ..color = const Color(0xFAFFFFFF)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.96)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, borderPaint);
  }

  Path _buildPopoverPath(Rect rect, double arrowCenterX) {
    const double arrowHalfWidth = 7.0;
    final double cx = arrowCenterX.clamp(rect.left + radius + arrowHalfWidth, rect.right - radius - arrowHalfWidth);
    final double leftX = cx - arrowHalfWidth;
    final double rightX = cx + arrowHalfWidth;
    final double topY = rect.top;

    return Path()
      ..moveTo(rect.left + radius, topY)
      ..lineTo(leftX - 2, topY)
      ..quadraticBezierTo(leftX + 2, topY, cx - 1.5, 1.5)
      ..quadraticBezierTo(cx, 0, cx + 1.5, 1.5)
      ..quadraticBezierTo(rightX - 2, topY, rightX + 2, topY)
      ..lineTo(rect.right - radius, topY)
      ..arcToPoint(
        Offset(rect.right, topY + radius),
        radius: Radius.circular(radius),
      )
      ..lineTo(rect.right, rect.bottom - radius)
      ..arcToPoint(
        Offset(rect.right - radius, rect.bottom),
        radius: Radius.circular(radius),
      )
      ..lineTo(rect.left + radius, rect.bottom)
      ..arcToPoint(
        Offset(rect.left, rect.bottom - radius),
        radius: Radius.circular(radius),
      )
      ..lineTo(rect.left, topY + radius)
      ..arcToPoint(
        Offset(rect.left + radius, topY),
        radius: Radius.circular(radius),
      )
      ..close();
  }

  @override
  bool shouldRepaint(covariant _LiquidPopoverShellPainter oldDelegate) {
    return oldDelegate.arrowCenterFromRight != arrowCenterFromRight ||
        oldDelegate.caretHeight != caretHeight ||
        oldDelegate.radius != radius;
  }
}
