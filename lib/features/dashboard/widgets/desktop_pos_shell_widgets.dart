import 'package:flutter/material.dart';

import '../../../core/widgets/connection_status_badge.dart';
import '../../../core/widgets/neumorphic_top_header.dart';
import '../../notifications/services/notification_service.dart';

/// Website & Desktop design palette aligned with Apna POS cobalt & icy surfaces.
class DesktopPosColors {
  DesktopPosColors._();

  static const Color canvasBg = Color(0xFFEDF4FC);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color cardSoftSurface = Color(0xFFF6FAFF);
  static const Color cardBorder = Color(0xFFDCE7F6);
  static const Color cobaltStart = Color(0xFF2889FF);
  static const Color cobaltEnd = Color(0xFF0A66FF);
  static const Color cobaltSoft = Color(0xFFEAF2FF);
  static const Color cobaltBorder = Color(0xFFBBD6FF);
  static const Color inkPrimary = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF64748B);
  static const Color inkMuted = Color(0xFF94A3B8);
}

class DesktopNavRailItem {
  final int index;
  final String fullTitle;
  final String shortLabel;
  final IconData icon;
  final bool isPermitted;
  final String? badge;

  const DesktopNavRailItem({
    required this.index,
    required this.fullTitle,
    required this.shortLabel,
    required this.icon,
    required this.isPermitted,
    this.badge,
  });
}

/// Top Header Bar rendered ONLY on Website and Desktop Application viewports.
class DesktopPosTopBar extends StatelessWidget {
  final String userName;
  final String userRole;
  final String companyTitle;
  final bool isStaffDropdownOpen;
  final bool isWalletPopupOpen;
  final bool isFullScreen;
  final Widget profileAvatar;
  final VoidCallback onLogoTap;
  final VoidCallback onStoreDropdownTap;
  final VoidCallback onSearchTap;
  final VoidCallback onWalletTap;
  final VoidCallback onNotificationsTap;
  final VoidCallback onToggleFullScreen;
  final VoidCallback onProfileTap;

  const DesktopPosTopBar({
    super.key,
    required this.userName,
    required this.userRole,
    required this.companyTitle,
    required this.isStaffDropdownOpen,
    required this.isWalletPopupOpen,
    required this.isFullScreen,
    required this.profileAvatar,
    required this.onLogoTap,
    required this.onStoreDropdownTap,
    required this.onSearchTap,
    required this.onWalletTap,
    required this.onNotificationsTap,
    required this.onToggleFullScreen,
    required this.onProfileTap,
  });

  static String _greetingPeriod(DateTime now) {
    final h = now.hour;
    if (h < 12) return 'Good Morning';
    if (h < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  static String _compactUserName(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return 'Owner';
    final parts = clean.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first;
    final initial = parts[1].isNotEmpty ? '${parts[1][0].toUpperCase()}.' : '';
    return '${parts.first} $initial'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = _greetingPeriod(now);
    final shortName = _compactUserName(userName);

    return Container(
      height: 70,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      color: DesktopPosColors.canvasBg,
      child: Row(
        children: [
          // 1. Apna POS 3D Logo Brand Pill
          InkWell(
            onTap: onLogoTap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: DesktopPosColors.cardBorder),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x100A66FF),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Image.asset(
                'assets/images/apna_pos_logo_3d.png',
                height: 44,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.point_of_sale_rounded,
                      color: DesktopPosColors.cobaltEnd,
                      size: 24,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Apna POS',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: DesktopPosColors.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // 2. Greeting Card with Glossy Cobalt Wave Accent
          Expanded(
            child: Container(
              height: 54,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: DesktopPosColors.cardBorder),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x100A66FF),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const Positioned.fill(
                    child: CustomPaint(painter: _HeaderCobaltWavePainter()),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Icon(
                            now.hour < 18
                                ? Icons.wb_sunny_rounded
                                : Icons.nights_stay_rounded,
                            color: const Color(0xFFF59E0B),
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RichText(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                text: TextSpan(
                                  text: '$greeting, ',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    color: DesktopPosColors.inkPrimary,
                                    letterSpacing: -0.2,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: '$shortName \u{1F44B}',
                                      style: const TextStyle(
                                        color: DesktopPosColors.cobaltEnd,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Text(
                                "Here's your restaurant in action today!",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: DesktopPosColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),

          // 3. Outlet Switcher Pill
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onStoreDropdownTap,
              borderRadius: BorderRadius.circular(24),
              child: Container(
                height: 44,
                constraints: const BoxConstraints(maxWidth: 210),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isStaffDropdownOpen
                        ? DesktopPosColors.cobaltEnd
                        : DesktopPosColors.cardBorder,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x100A66FF),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.storefront_rounded,
                      color: DesktopPosColors.cobaltEnd,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    const ConnectionStatusDot(size: 7.5, showTooltip: false),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        companyTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: DesktopPosColors.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isStaffDropdownOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: DesktopPosColors.inkSecondary,
                      size: 19,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // 4. Utility Icon Circles (Search, Khazana Wallet, Notifications, Fullscreen)
          _TopCircleIconButton(
            icon: Icons.search_rounded,
            tooltip: 'Quick Search Menu',
            onTap: onSearchTap,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Khazana Wallet',
            child: InkWell(
              onTap: onWalletTap,
              borderRadius: BorderRadius.circular(22),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isWalletPopupOpen
                      ? DesktopPosColors.cobaltSoft
                      : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isWalletPopupOpen
                        ? DesktopPosColors.cobaltEnd
                        : DesktopPosColors.cardBorder,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x100A66FF),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: DesktopPosColors.cobaltEnd,
                  size: 19,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: NotificationService(),
            builder: (context, _) {
              final int unreadCount = NotificationService().unreadCount;
              return Tooltip(
                message: 'Notifications',
                child: InkWell(
                  onTap: onNotificationsTap,
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: DesktopPosColors.cardBorder),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x100A66FF),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        NeumorphicBell3dIcon(
                          size: 20,
                          hasNotification: unreadCount > 0,
                        ),
                        if (unreadCount > 0)
                          Positioned(
                            top: 8,
                            right: 9,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          _TopCircleIconButton(
            icon: isFullScreen
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
            tooltip: isFullScreen ? 'Exit Focus Mode' : 'Focus Mode',
            onTap: onToggleFullScreen,
          ),
          const SizedBox(width: 10),

          // 5. Profile Capsule
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onProfileTap,
              borderRadius: BorderRadius.circular(24),
              child: Container(
                height: 44,
                padding: const EdgeInsets.fromLTRB(5, 4, 12, 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: DesktopPosColors.cardBorder),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x100A66FF),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: 34, height: 34, child: profileAvatar),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: Text(
                            shortName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: DesktopPosColors.inkPrimary,
                              height: 1.1,
                            ),
                          ),
                        ),
                        Text(
                          userRole,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: DesktopPosColors.inkSecondary,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: DesktopPosColors.inkSecondary,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopCircleIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TopCircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: DesktopPosColors.cardBorder),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x100A66FF),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Icon(icon, color: DesktopPosColors.inkPrimary, size: 19),
          ),
        ),
      ),
    );
  }
}

class _HeaderCobaltWavePainter extends CustomPainter {
  const _HeaderCobaltWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final backWave = Path()
      ..moveTo(size.width * 0.42, size.height)
      ..cubicTo(
        size.width * 0.56,
        size.height * 0.68,
        size.width * 0.66,
        size.height * 0.05,
        size.width * 0.84,
        0,
      )
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();

    final backPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [
          Color(0xFF0A66FF),
          Color(0xFF60A5FA),
          Color(0xFFDBEAFE),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(backWave, backPaint);

    final rightFade = Path()
      ..moveTo(size.width * 0.64, size.height)
      ..cubicTo(
        size.width * 0.72,
        size.height * 0.48,
        size.width * 0.80,
        size.height * 0.12,
        size.width,
        0,
      )
      ..lineTo(size.width, size.height)
      ..close();

    final fadePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xFFD6E9FF), Colors.white],
      ).createShader(Offset.zero & size);
    canvas.drawPath(rightFade, fadePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Floating Left Vertical Navigation Rail for Website & Desktop Application.
class DesktopPosNavRail extends StatelessWidget {
  final List<DesktopNavRailItem> items;
  final int selectedIndex;
  final ValueChanged<DesktopNavRailItem> onItemTap;
  final VoidCallback onLogoutTap;

  const DesktopPosNavRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onItemTap,
    required this.onLogoutTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 88,
      margin: const EdgeInsets.fromLTRB(12, 4, 4, 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFF6FAFF)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: DesktopPosColors.cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140A66FF),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: items.map((item) {
                  final selected = item.index == selectedIndex;
                  return Padding(
                    key: ValueKey('nav_item_${item.index}'),
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Tooltip(
                      message: item.isPermitted
                          ? item.fullTitle
                          : '${item.fullTitle} (Restricted)',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => onItemTap(item),
                          borderRadius: BorderRadius.circular(16),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              gradient: selected
                                  ? const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        DesktopPosColors.cobaltStart,
                                        DesktopPosColors.cobaltEnd,
                                      ],
                                    )
                                  : null,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: selected
                                  ? [
                                      BoxShadow(
                                        color: DesktopPosColors.cobaltEnd
                                            .withValues(alpha: 0.28),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 20,
                                      color: selected
                                          ? Colors.white
                                          : (item.isPermitted
                                              ? DesktopPosColors.inkPrimary
                                              : DesktopPosColors.inkMuted),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      item.shortLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: selected
                                            ? Colors.white
                                            : (item.isPermitted
                                                ? const Color(0xFF334155)
                                                : DesktopPosColors.inkMuted),
                                      ),
                                    ),
                                  ],
                                ),
                                if (item.badge != null &&
                                    item.badge != '0' &&
                                    item.badge != 'PRO' &&
                                    item.index != 1)
                                  Positioned(
                                    top: -2,
                                    right: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? Colors.white
                                            : DesktopPosColors.cobaltEnd,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        item.badge!,
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w900,
                                          color: selected
                                              ? DesktopPosColors.cobaltEnd
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: DesktopPosColors.cardBorder),
          const SizedBox(height: 8),
          Tooltip(
            message: 'Logout',
            child: InkWell(
              onTap: onLogoutTap,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: 46,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xFFEF4444),
                  size: 19,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
