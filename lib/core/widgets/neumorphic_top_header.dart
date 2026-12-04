import 'package:flutter/material.dart';
import '../services/sound_service.dart';
import '../../features/notifications/screens/notifications_screen.dart';
import '../../features/notifications/services/notification_service.dart';

/// Shared palette tokens matching Option 5B light porcelain neumorphism.
abstract final class NeumorphicHeaderColors {
  static const Color pageBackground = Color(0xFFEDF3FA);
  static const Color capsuleTop = Color(0xFFFCFEFF);
  static const Color capsuleBottom = Color(0xFFEDF3FB);
  static const Color dockTop = Color(0xFFDBE7F5);
  static const Color dockBottom = Color(0xFFEAF2FA);
  static const Color pillTop = Color(0xFFFFFFFF);
  static const Color pillBottom = Color(0xFFF2F7FD);
  static const Color pillBorder = Color(0xFFD5E1F0);
  static const Color shadowDark = Color(0xFFA6B9D0);
  static const Color navyText = Color(0xFF071A38);
}

/// Formats a rupee balance cleanly with Indian comma grouping (e.g. `1,250` or `78.01`).
String formatHeaderWalletAmount(double balance) {
  final isNegative = balance < 0;
  final absVal = balance.abs();
  final bool hasFraction = (absVal - absVal.roundToDouble()).abs() >= 0.005;
  final raw = hasFraction ? absVal.toStringAsFixed(2) : absVal.round().toString();
  final parts = raw.split('.');
  final intPart = parts[0];

  final String formattedInt;
  if (intPart.length <= 3) {
    formattedInt = intPart;
  } else {
    final lastThree = intPart.substring(intPart.length - 3);
    final rest = intPart.substring(0, intPart.length - 3);
    final buf = StringBuffer();
    for (int i = 0; i < rest.length; i++) {
      final posFromRight = rest.length - i;
      if (i > 0 && posFromRight.isEven) {
        buf.write(',');
      }
      buf.write(rest[i]);
    }
    formattedInt = '${buf.toString()},$lastThree';
  }

  final joined = hasFraction ? '$formattedInt.${parts[1]}' : formattedInt;
  return isNegative ? '-$joined' : joined;
}

/// Option 5B full-pill floating porcelain neumorphic capsule used at the top of app screens.
class NeumorphicTopHeaderCapsule extends StatelessWidget {
  final Widget leadingLogo;
  final Widget brandBadge;
  final List<Widget> trailingActions;
  final VoidCallback? onLogoTap;
  final EdgeInsetsGeometry? margin;

  const NeumorphicTopHeaderCapsule({
    super.key,
    required this.leadingLogo,
    required this.brandBadge,
    this.trailingActions = const [],
    this.onLogoTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 390;
          final effectiveMargin =
              margin ?? EdgeInsets.symmetric(horizontal: isCompact ? 10 : 14, vertical: 6);
          final double logoSize = isCompact ? 42 : 44;

          return Container(
            width: double.infinity,
            margin: effectiveMargin,
            padding: EdgeInsets.symmetric(
              horizontal: isCompact ? 4.5 : 5.5,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  NeumorphicHeaderColors.capsuleTop,
                  NeumorphicHeaderColors.capsuleBottom,
                ],
              ),
              border: Border.all(
                color: Colors.white,
                width: 1.5,
              ),
              boxShadow: [
                const BoxShadow(
                  color: Colors.white,
                  offset: Offset(-4, -4),
                  blurRadius: 8,
                  spreadRadius: 0.5,
                ),
                BoxShadow(
                  color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.50),
                  offset: const Offset(4, 6),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Row(
              children: [
                // Keep logo InkWell first so sidebar drawer gestures/tests target it cleanly.
                InkWell(
                  onTap: onLogoTap,
                  borderRadius: BorderRadius.circular(logoSize / 2),
                  child: Container(
                    width: logoSize,
                    height: logoSize,
                    padding: const EdgeInsets.all(2.8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFFFFFFF),
                          Color(0xFFE9F1FA),
                        ],
                      ),
                      border: Border.all(color: Colors.white, width: 1.4),
                      boxShadow: [
                        const BoxShadow(
                          color: Colors.white,
                          offset: Offset(-2, -2),
                          blurRadius: 4,
                        ),
                        BoxShadow(
                          color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.52),
                          offset: const Offset(2, 3),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: ClipOval(child: leadingLogo),
                  ),
                ),
                SizedBox(width: isCompact ? 6 : 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: brandBadge,
                  ),
                ),
                if (trailingActions.isNotEmpty) ...[
                  SizedBox(width: isCompact ? 6 : 8),
                  NeumorphicSunkenActionWell(
                    children: trailingActions,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Recessed pill channel on the right side of the header housing raised action items.
class NeumorphicSunkenActionWell extends StatelessWidget {
  final List<Widget> children;

  const NeumorphicSunkenActionWell({
    super.key,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final spaced = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) spaced.add(const SizedBox(width: 6));
      spaced.add(children[i]);
    }

    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            NeumorphicHeaderColors.dockTop,
            NeumorphicHeaderColors.dockBottom,
          ],
        ),
        border: Border.all(
          color: const Color(0xFFC5D5E8),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFB5C7DD).withValues(alpha: 0.40),
            offset: const Offset(-1, -1.5),
            blurRadius: 2.5,
          ),
          const BoxShadow(
            color: Colors.white,
            offset: Offset(1, 1.5),
            blurRadius: 2.5,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: spaced,
      ),
    );
  }
}

/// Raised circular Khazana Wallet button inside the header dock; reveals balance on click.
class NeumorphicWalletBalancePill extends StatelessWidget {
  final double? balance;
  final bool isActive;
  final VoidCallback onTap;

  const NeumorphicWalletBalancePill({
    super.key,
    this.balance,
    this.isActive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Khazana Wallet',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            SoundService.playButtonClick();
            onTap();
          },
          customBorder: const CircleBorder(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: isActive
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFEFF6FF), Color(0xFFDBEAFE)],
                    )
                  : const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        NeumorphicHeaderColors.pillTop,
                        NeumorphicHeaderColors.pillBottom,
                      ],
                    ),
              border: Border.all(
                color: isActive
                    ? const Color(0xFF3B82F6)
                    : NeumorphicHeaderColors.pillBorder,
                width: isActive ? 1.35 : 1.0,
              ),
              boxShadow: [
                const BoxShadow(
                  color: Colors.white,
                  offset: Offset(-1.5, -1.5),
                  blurRadius: 3,
                ),
                BoxShadow(
                  color: isActive
                      ? const Color(0xFF3B82F6).withValues(alpha: 0.25)
                      : NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.44),
                  offset: const Offset(1.5, 2.5),
                  blurRadius: 5,
                ),
              ],
            ),
            child: Image.asset(
              'assets/images/wallet_icon.png',
              width: 21,
              height: 21,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.account_balance_wallet_rounded,
                color: NeumorphicHeaderColors.navyText,
                size: 19,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Raised circular notification button inside the Option 5B dock with a 3D navy-and-gold bell.
class NeumorphicNotificationBellButton extends StatelessWidget {
  final VoidCallback? onTap;

  const NeumorphicNotificationBellButton({
    super.key,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NotificationService(),
      builder: (context, _) {
        final unreadCount = NotificationService().unreadCount;
        final hasNotification =
            unreadCount > 0 || NotificationService().notifications.any((n) => !n.isRead);

        return Tooltip(
          message: hasNotification ? 'Notifications ($unreadCount unread)' : 'Notifications',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap ??
                  () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
              customBorder: const CircleBorder(),
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      NeumorphicHeaderColors.pillTop,
                      NeumorphicHeaderColors.pillBottom,
                    ],
                  ),
                  border: Border.all(
                    color: NeumorphicHeaderColors.pillBorder,
                    width: 1.0,
                  ),
                  boxShadow: [
                    const BoxShadow(
                      color: Colors.white,
                      offset: Offset(-1.5, -1.5),
                      blurRadius: 3,
                    ),
                    BoxShadow(
                      color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.44),
                      offset: const Offset(1.5, 2.5),
                      blurRadius: 5,
                    ),
                  ],
                ),
                child: NeumorphicBell3dIcon(
                  size: 21,
                  hasNotification: hasNotification,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Raised circular porcelain button used inside header capsules (Back, Refresh, etc.).
class NeumorphicHeaderCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const NeumorphicHeaderCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 36,
    this.iconSize = 18.5,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  NeumorphicHeaderColors.pillTop,
                  NeumorphicHeaderColors.pillBottom,
                ],
              ),
              border: Border.all(
                color: NeumorphicHeaderColors.pillBorder,
                width: 1.0,
              ),
              boxShadow: [
                const BoxShadow(
                  color: Colors.white,
                  offset: Offset(-1.5, -1.5),
                  blurRadius: 3,
                ),
                BoxShadow(
                  color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.44),
                  offset: const Offset(1.5, 2.5),
                  blurRadius: 5,
                ),
              ],
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: iconColor ?? NeumorphicHeaderColors.navyText,
            ),
          ),
        ),
      ),
    );
  }
}

/// Raised bordered title pill used inside secondary screens (`Notifications`, `AI Chat`, etc.).
class NeumorphicHeaderTitlePill extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leadingDot;

  const NeumorphicHeaderTitlePill({
    super.key,
    required this.title,
    this.subtitle,
    this.leadingDot,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 13,
        vertical: subtitle == null ? 8.5 : 6.0,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            NeumorphicHeaderColors.pillTop,
            NeumorphicHeaderColors.pillBottom,
          ],
        ),
        border: Border.all(
          color: NeumorphicHeaderColors.pillBorder,
          width: 1.15,
        ),
        boxShadow: [
          const BoxShadow(
            color: Colors.white,
            offset: Offset(-2, -2),
            blurRadius: 4,
            spreadRadius: 0.5,
          ),
          BoxShadow(
            color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.45),
            offset: const Offset(2, 3),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingDot != null) ...[
            leadingDot!,
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: NeumorphicHeaderColors.navyText,
                    letterSpacing: -0.25,
                    height: 1.15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                      height: 1.15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Sculpted 3D navy-and-gold notification bell icon matching Option 5B.
class NeumorphicBell3dIcon extends StatelessWidget {
  final double size;
  final bool hasNotification;

  const NeumorphicBell3dIcon({
    super.key,
    this.size = 21,
    this.hasNotification = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _Bell3dPainter(hasNotification: hasNotification),
      ),
    );
  }
}

class _Bell3dPainter extends CustomPainter {
  final bool hasNotification;

  const _Bell3dPainter({required this.hasNotification});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    // Subtle soft ambient drop shadow beneath the bell body
    final shadowPath = _bellBodyPath().shift(const Offset(0, 0.9));
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = const Color(0xFF071A38).withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.0),
    );

    // Golden clapper bead at bottom center
    final goldGradient = const RadialGradient(
      center: Alignment(-0.35, -0.35),
      radius: 0.9,
      colors: [Color(0xFFFFF0A8), Color(0xFFF59E0B), Color(0xFFB45309)],
    );
    final clapperRect = Rect.fromCircle(center: const Offset(11.6, 19.6), radius: 2.15);
    canvas.drawOval(clapperRect, Paint()..shader = goldGradient.createShader(clapperRect));

    // Golden top mounting knob
    final knobRect = Rect.fromCircle(center: const Offset(11.6, 4.1), radius: 1.3);
    canvas.drawOval(knobRect, Paint()..shader = goldGradient.createShader(knobRect));

    // Main sculpted deep-navy 3D bell body
    final bodyPath = _bellBodyPath();
    final bodyBounds = bodyPath.getBounds();
    const navyGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF3E68A6), Color(0xFF0E2C59), Color(0xFF05142E)],
      stops: [0.0, 0.45, 1.0],
    );
    canvas.drawPath(
      bodyPath,
      Paint()..shader = navyGradient.createShader(bodyBounds),
    );

    // Specular sheen highlight down left shoulder
    final glossPath = Path()
      ..moveTo(9.8, 6.2)
      ..quadraticBezierTo(7.4, 7.2, 7.3, 10.6)
      ..lineTo(7.1, 14.3)
      ..lineTo(6.3, 15.6)
      ..lineTo(8.5, 15.6)
      ..lineTo(8.6, 10.8)
      ..quadraticBezierTo(8.8, 7.6, 10.4, 6.1)
      ..close();
    canvas.drawPath(
      glossPath,
      Paint()..color = Colors.white.withValues(alpha: 0.42),
    );

    // Rim highlight line
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(5.2, 15.8, 12.8, 0.75), const Radius.circular(0.4)),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );

    // Glossy 3D coral-red unread badge dot on upper right shoulder
    if (hasNotification) {
      const badgeCenter = Offset(17.6, 6.5);
      canvas.drawCircle(
        badgeCenter,
        3.4,
        Paint()..color = const Color(0xFFF8FBFF),
      );
      final badgeRect = Rect.fromCircle(center: badgeCenter, radius: 2.55);
      const badgeGradient = RadialGradient(
        center: Alignment(-0.35, -0.35),
        radius: 0.85,
        colors: [Color(0xFFFF8A8A), Color(0xFFEF4444), Color(0xFFB91C1C)],
      );
      canvas.drawCircle(
        badgeCenter,
        2.55,
        Paint()..shader = badgeGradient.createShader(badgeRect),
      );
      canvas.drawCircle(
        const Offset(16.8, 5.7),
        0.7,
        Paint()..color = Colors.white.withValues(alpha: 0.75),
      );
    }

    canvas.restore();
  }

  Path _bellBodyPath() {
    return Path()
      ..moveTo(11.6, 4.7)
      ..cubicTo(8.4, 4.7, 6.1, 7.0, 6.1, 10.3)
      ..lineTo(6.1, 14.0)
      ..lineTo(4.6, 15.9)
      ..cubicTo(4.2, 16.4, 4.6, 17.0, 5.2, 17.0)
      ..lineTo(18.0, 17.0)
      ..cubicTo(18.6, 17.0, 19.0, 16.4, 18.6, 15.9)
      ..lineTo(17.1, 14.0)
      ..lineTo(17.1, 10.3)
      ..cubicTo(17.1, 7.0, 14.8, 4.7, 11.6, 4.7)
      ..close();
  }

  @override
  bool shouldRepaint(covariant _Bell3dPainter oldDelegate) =>
      oldDelegate.hasNotification != hasNotification;
}

/// Raised circular white-porcelain icon button used inside light-porcelain sub-screen headers.
class NeumorphicCircleActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const NeumorphicCircleActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 42,
    this.iconSize = 20,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final Color fg =
        iconColor ?? (enabled ? NeumorphicHeaderColors.navyText : const Color(0xFF94A3B8));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  NeumorphicHeaderColors.pillTop,
                  NeumorphicHeaderColors.capsuleBottom,
                ],
              ),
              border: Border.all(color: Colors.white, width: 1.4),
              boxShadow: [
                const BoxShadow(
                  color: Colors.white,
                  offset: Offset(-3, -3),
                  blurRadius: 7,
                ),
                BoxShadow(
                  color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.44),
                  offset: const Offset(3, 5),
                  blurRadius: 10,
                ),
              ],
            ),
            child: Icon(icon, size: iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Raised white-porcelain capsule displaying a scaled centered screen title.
class NeumorphicTitleCapsule extends StatelessWidget {
  final String title;
  final TextStyle? style;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  const NeumorphicTitleCapsule({
    super.key,
    required this.title,
    this.style,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.minHeight = 42,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            NeumorphicHeaderColors.capsuleTop,
            NeumorphicHeaderColors.capsuleBottom,
          ],
        ),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          const BoxShadow(
            color: Colors.white,
            offset: Offset(-3, -3),
            blurRadius: 8,
          ),
          BoxShadow(
            color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.42),
            offset: const Offset(4, 5),
            blurRadius: 11,
          ),
        ],
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.center,
            style: style ??
                const TextStyle(
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: NeumorphicHeaderColors.navyText,
                  letterSpacing: -0.3,
                ),
          ),
        ),
      ),
    );
  }
}

/// Reusable light-porcelain neumorphic sub-screen header bar matching the app design.
class NeumorphicSubScreenHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final String backTooltip;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const NeumorphicSubScreenHeader({
    super.key,
    required this.title,
    this.onBack,
    this.backTooltip = 'Back',
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(14, 8, 14, 10),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          NeumorphicCircleActionButton(
            icon: Icons.arrow_back_rounded,
            tooltip: backTooltip,
            onPressed: onBack ?? () => Navigator.maybePop(context),
          ),
          const SizedBox(width: 10),
          Expanded(child: NeumorphicTitleCapsule(title: title)),
          const SizedBox(width: 10),
          trailing ?? const SizedBox(width: 42, height: 42),
        ],
      ),
    );
  }
}
