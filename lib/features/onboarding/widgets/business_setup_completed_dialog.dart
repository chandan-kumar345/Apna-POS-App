import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Quick-action destination definition for the post-onboarding "What's Next?" list.
class SetupNextActionItem {
  final int tabIndex;
  final String title;
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String? badgeText;

  const SetupNextActionItem({
    required this.tabIndex,
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    this.badgeText,
  });
}

/// Dynamic celebration dialog shown after completing business onboarding setup.
class BusinessSetupCompletedDialog extends StatelessWidget {
  final String businessId;
  final String businessName;
  final bool isActive;
  final String? companyLogoPath;
  final List<String> services;
  final int tableCount;
  final String billingSummary;
  final String? upiId;
  final int menuItemCount;
  final ValueChanged<int> onNavigateToTab;
  final VoidCallback onLaunchPos;

  const BusinessSetupCompletedDialog({
    super.key,
    required this.businessId,
    required this.businessName,
    this.isActive = true,
    this.companyLogoPath,
    this.services = const ['Dine In'],
    this.tableCount = 0,
    this.billingSummary = '',
    this.upiId,
    this.menuItemCount = 0,
    required this.onNavigateToTab,
    required this.onLaunchPos,
  });

  List<SetupNextActionItem> _buildNextActions() {
    final serviceTag = services.isNotEmpty ? services.first : null;
    return [
      SetupNextActionItem(
        tabIndex: 1,
        title: 'Open POS & Start Billing',
        icon: Icons.desktop_windows_outlined,
        iconColor: const Color(0xFF2563EB),
        iconBgColor: const Color(0xFFDBEAFE),
        badgeText: serviceTag,
      ),
      SetupNextActionItem(
        tabIndex: 4,
        title: 'Add Menu / Products',
        icon: Icons.groups_outlined,
        iconColor: const Color(0xFF7C3AED),
        iconBgColor: const Color(0xFFF3E8FF),
        badgeText: menuItemCount > 0 ? '$menuItemCount' : null,
      ),
      SetupNextActionItem(
        tabIndex: 11,
        title: 'Configure Printers & Settings',
        icon: Icons.settings_outlined,
        iconColor: const Color(0xFF16A34A),
        iconBgColor: const Color(0xFFDCFCE7),
        badgeText: billingSummary.isNotEmpty ? billingSummary : null,
      ),
      const SetupNextActionItem(
        tabIndex: 9,
        title: 'Create Your First Campaign',
        icon: Icons.campaign_outlined,
        iconColor: Color(0xFFEA580C),
        iconBgColor: Color(0xFFFFEDD5),
      ),
    ];
  }

  String _buildOutletConfigSummary() {
    final parts = <String>[];
    if (services.isNotEmpty) {
      parts.add(services.join(' · '));
    }
    if (services.contains('Dine In') && tableCount > 0) {
      parts.add('$tableCount Tables');
    }
    if (billingSummary.isNotEmpty) {
      parts.add(billingSummary);
    }
    if (upiId != null && upiId!.trim().isNotEmpty) {
      parts.add('UPI Ready');
    }
    return parts.join('  •  ');
  }

  Widget _buildBusinessEmblem() {
    final logo = companyLogoPath?.trim() ?? '';
    Widget? logoChild;
    if (logo.startsWith('http://') || logo.startsWith('https://')) {
      logoChild = ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.network(
          logo,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.storefront_outlined,
            color: Colors.white,
            size: 24,
          ),
        ),
      );
    } else if (!kIsWeb && logo.isNotEmpty && File(logo).existsSync()) {
      logoChild = ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.file(
          File(logo),
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.storefront_outlined,
            color: Colors.white,
            size: 24,
          ),
        ),
      );
    }

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: const Color(0xFF1D4E89).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: logoChild ??
          const Icon(
            Icons.storefront_outlined,
            color: Colors.white,
            size: 24,
          ),
    );
  }

  void _copyBusinessId(BuildContext context) {
    if (businessId.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: businessId));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF0F172A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF10B981), size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Business ID copied: $businessId',
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayName = businessName.trim().isNotEmpty ? businessName.trim() : 'Your Business';
    final outletConfigSummary = _buildOutletConfigSummary();
    final actions = _buildNextActions();

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF021B54).withValues(alpha: 0.28),
                blurRadius: 36,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SetupCardBackdropPainter(),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. 3D Storefront Hero with Confetti & Green Check Badge
                      const _StorefrontCelebrationHero(),
                      const SizedBox(height: 6),

                      // 2. Title ("🎉 Business Setup" / "Completed!")
                      const Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        children: [
                          Text(
                            '🎉',
                            style: TextStyle(fontSize: 21),
                          ),
                          Text(
                            'Business Setup',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0A1D42),
                              letterSpacing: -0.45,
                              height: 1.15,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                      const Text(
                        'Completed!',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF10A36C),
                          letterSpacing: -0.45,
                          height: 1.18,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),

                      // 3. Subtitle with subtle teal accent swipe under Apna POS
                      RichText(
                        textAlign: TextAlign.center,
                        text: const TextSpan(
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF475569),
                            height: 1.4,
                            fontWeight: FontWeight.w400,
                          ),
                          children: [
                            TextSpan(
                              text: 'Your business is now ready to manage\norders, billing and customer engagement\nwith ',
                            ),
                            TextSpan(
                              text: 'Apna POS.',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0A1D42),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 66,
                        height: 2.5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF34D399).withValues(alpha: 0.25),
                              const Color(0xFF10B981).withValues(alpha: 0.8),
                              const Color(0xFF38BDF8).withValues(alpha: 0.25),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 4. Midnight Navy Dynamic Business Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF04224A),
                              Color(0xFF021638),
                              Color(0xFF072B59),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.24),
                            width: 1.1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF021638).withValues(alpha: 0.26),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                _buildBusinessEmblem(),
                                const SizedBox(width: 12),
                                Container(
                                  width: 1,
                                  height: 36,
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'Business Name',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFFCBD5E1),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        displayName,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          letterSpacing: -0.3,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Dynamic Active Status Pill
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF10B981).withValues(alpha: 0.4),
                                        blurRadius: 10,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isActive ? Icons.check_rounded : Icons.schedule_rounded,
                                        size: 14,
                                        color: isActive
                                            ? const Color(0xFF0D9F61)
                                            : const Color(0xFFD97706),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isActive ? 'Active' : 'Pending',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: isActive
                                              ? const Color(0xFF0D9F61)
                                              : const Color(0xFFD97706),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (businessId.trim().isNotEmpty || outletConfigSummary.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF010E2A).withValues(alpha: 0.68),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        outletConfigSummary.isNotEmpty
                                            ? outletConfigSummary
                                            : 'ID: $businessId',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFFBAE6FD),
                                          fontWeight: FontWeight.w600,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (businessId.trim().isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () => _copyBusinessId(context),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: const [
                                              Icon(Icons.key_rounded, size: 11, color: Color(0xFF38BDF8)),
                                              SizedBox(width: 3),
                                              Text(
                                                'Copy ID',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF38BDF8),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 5. "What's Next?" Soft Ice-Blue Container with 4 Dynamic Action Rows
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(13, 13, 13, 13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F5FF).withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFFE0EAFF),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(left: 2, bottom: 10),
                              child: Text(
                                "What's Next?",
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0A1D42),
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            ...List.generate(actions.length, (idx) {
                              final item = actions[idx];
                              return Padding(
                                padding: EdgeInsets.only(bottom: idx < actions.length - 1 ? 8 : 0),
                                child: _NextActionTile(
                                  item: item,
                                  onTap: () => onNavigateToTab(item.tabIndex),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // 6. Vibrant Blue-to-Purple Gradient Pill Button ("Launch Apna POS Terminal ->")
                      Container(
                        width: double.infinity,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(25),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF0284C7),
                              Color(0xFF2563EB),
                              Color(0xFF7C3AED),
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF4F46E5).withValues(alpha: 0.36),
                              blurRadius: 16,
                              offset: const Offset(0, 7),
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(25),
                            onTap: onLaunchPos,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 18),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.rocket_launch_outlined, color: Colors.white, size: 19),
                                  SizedBox(width: 9),
                                  Flexible(
                                    child: Text(
                                      'Launch Apna POS Terminal',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.1,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                                ],
                              ),
                            ),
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
      ),
    );
  }
}

class _NextActionTile extends StatelessWidget {
  final SetupNextActionItem item;
  final VoidCallback onTap;

  const _NextActionTile({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5EDFC), width: 1),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E3A8A).withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: item.iconBgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(item.icon, size: 17, color: item.iconColor),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0A1D42),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (item.badgeText != null && item.badgeText!.trim().isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: item.iconBgColor.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item.badgeText!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: item.iconColor,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: Color(0xFF0F172A),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 3D Storefront shop hero with striped blue-white awning, glowing warm cafe interior,
/// potted plant, floating confetti ribbons, and white-halo green check badge.
class _StorefrontCelebrationHero extends StatelessWidget {
  const _StorefrontCelebrationHero();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      height: 118,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          const CustomPaint(
            size: Size(240, 118),
            painter: _StorefrontHeroPainter(),
          ),
          Positioned(
            right: 54,
            bottom: 4,
            child: Container(
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.34),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF22C55E), Color(0xFF16A34A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Center(
                  child: Icon(Icons.check_rounded, color: Colors.white, size: 24),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StorefrontHeroPainter extends CustomPainter {
  const _StorefrontHeroPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;

    // 1. Soft atmospheric sky-mint halo behind shop
    final auraRect = Rect.fromCenter(center: Offset(cx, 58), width: 170, height: 100);
    canvas.drawOval(
      auraRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFBAE6FD).withValues(alpha: 0.55),
            const Color(0xFFE0F2FE).withValues(alpha: 0.0),
          ],
        ).createShader(auraRect),
    );

    // 2. Ground plinth shadow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, 108), width: 126, height: 14),
      Paint()
        ..color = const Color(0xFF64748B).withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    // 3. Porch slab
    final slabRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 103), width: 112, height: 9),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      slabRRect,
      Paint()..color = const Color(0xFFE2E8F0),
    );

    // 4. Right side wall (subtle 3D perspective depth)
    final sideWall = Path()
      ..moveTo(cx + 32, 34)
      ..lineTo(cx + 48, 41)
      ..lineTo(cx + 48, 99)
      ..lineTo(cx + 32, 99)
      ..close();
    canvas.drawPath(
      sideWall,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFDDD6FE), Color(0xFFC7D2FE)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(cx + 32, 34, 18, 65)),
    );

    // 5. Front storefront wall frame (soft off-white)
    final frontWallRect = Rect.fromLTWH(cx - 42, 34, 74, 66);
    canvas.drawRect(
      frontWallRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFF8FAFC), Color(0xFFEFF6FF)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(frontWallRect),
    );

    // 6. Warm glowing interior window
    final windowRect = Rect.fromLTWH(cx - 34, 44, 58, 52);
    canvas.drawRRect(
      RRect.fromRectAndRadius(windowRect, const Radius.circular(6)),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFEF3C7), Color(0xFFFCD34D), Color(0xFFFB923C)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(windowRect),
    );

    // Mini warm interior furniture + pendant lights
    final warmSilhouette = Paint()..color = const Color(0xFF9A3412).withValues(alpha: 0.42);
    canvas.drawRect(Rect.fromLTWH(cx - 31, 83, 52, 13), warmSilhouette);
    // Two little hanging lamp drops
    final wirePaint = Paint()
      ..color = const Color(0xFF78350F).withValues(alpha: 0.5)
      ..strokeWidth = 1.2;
    for (final lx in [cx - 18.0, cx + 6.0]) {
      canvas.drawLine(Offset(lx, 44), Offset(lx, 56), wirePaint);
      canvas.drawCircle(Offset(lx, 58), 3.2, Paint()..color = const Color(0xFFFFFBEB));
    }

    // Blue storefront window mullions / frame
    final framePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..color = const Color(0xFF1D4ED8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(windowRect, const Radius.circular(6)),
      framePaint,
    );
    canvas.drawLine(
      Offset(cx - 5, 44),
      Offset(cx - 5, 96),
      Paint()
        ..color = const Color(0xFF2563EB)
        ..strokeWidth = 2.4,
    );

    // 7. Roof cornice & 3D Blue/White Striped Awning
    final roofTop = RRect.fromRectAndRadius(
      Rect.fromLTWH(cx - 43, 18, 86, 12),
      const Radius.circular(5),
    );
    canvas.drawRRect(roofTop, Paint()..color = const Color(0xFF1E40AF));

    const stripeCount = 6;
    const awningLeft = 74.0; // relative to center offset below
    final startX = cx - awningLeft * 0.62;
    const totalAwningWidth = 92.0;
    const stripeW = totalAwningWidth / stripeCount;

    for (int i = 0; i < stripeCount; i++) {
      final left = startX + i * stripeW;
      final slant = (i - (stripeCount - 1) / 2) * 1.4;
      final stripePath = Path()
        ..moveTo(left + 3, 25)
        ..lineTo(left + stripeW + 1, 25)
        ..lineTo(left + stripeW + slant, 45)
        ..lineTo(left + slant - 2, 45)
        ..close();

      final isBlue = i.isEven;
      canvas.drawPath(
        stripePath,
        Paint()
          ..color = isBlue ? const Color(0xFF2563EB) : const Color(0xFFFFFFFF),
      );
      canvas.drawCircle(
        Offset(left + stripeW * 0.5 + slant - 0.5, 45),
        stripeW * 0.52,
        Paint()
          ..color = isBlue ? const Color(0xFF1D4ED8) : const Color(0xFFE2E8F0),
      );
    }

    // 8. Potted Plant on Bottom-Left
    final potPath = Path()
      ..moveTo(cx - 52, 91)
      ..lineTo(cx - 39, 91)
      ..lineTo(cx - 41, 102)
      ..lineTo(cx - 50, 102)
      ..close();
    canvas.drawPath(potPath, Paint()..color = const Color(0xFFCBD5E1));
    final leafPaint = Paint()..color = const Color(0xFF16A34A);
    final leafLight = Paint()..color = const Color(0xFF4ADE80);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx - 48, 84), width: 10, height: 15), leafPaint);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx - 42, 85), width: 9, height: 14), leafLight);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx - 45, 79), width: 8, height: 12), leafPaint);

    // 9. Joyful Confetti Ribbons & Burst Rays
    void drawRibbon(Offset p0, Offset p1, Offset p2, Color color) {
      final path = Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo(p1.dx, p1.dy, p2.dx, p2.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );
    }

    drawRibbon(Offset(cx - 62, 22), Offset(cx - 56, 28), Offset(cx - 53, 35), const Color(0xFF22C55E));
    drawRibbon(Offset(cx - 72, 62), Offset(cx - 64, 59), Offset(cx - 59, 64), const Color(0xFF9333EA));
    drawRibbon(Offset(cx + 66, 48), Offset(cx + 72, 43), Offset(cx + 78, 46), const Color(0xFFF59E0B));
    drawRibbon(Offset(cx + 58, 70), Offset(cx + 65, 67), Offset(cx + 70, 72), const Color(0xFFA855F7));

    // Tiny confetti diamond & burst rays
    canvas.drawRect(
      Rect.fromCenter(center: Offset(cx - 66, 42), width: 6, height: 6),
      Paint()..color = const Color(0xFFFBBF24),
    );
    final rayPaint = Paint()
      ..color = const Color(0xFFFACC15)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx + 54, 24), Offset(cx + 60, 14), rayPaint);
    canvas.drawLine(Offset(cx + 61, 29), Offset(cx + 72, 24), rayPaint);
  }

  @override
  bool shouldRepaint(covariant _StorefrontHeroPainter oldDelegate) => false;
}

/// Atmospheric mint-blue corner glows inside the dialog matching the reference mockup.
class _SetupCardBackdropPainter extends CustomPainter {
  const _SetupCardBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    canvas.drawRect(full, Paint()..color = Colors.white);

    // Top-right soft mint-cyan corner curve
    final topRight = Path()
      ..moveTo(size.width * 0.56, 0)
      ..cubicTo(
        size.width * 0.65,
        size.height * 0.14,
        size.width * 0.80,
        size.height * 0.25,
        size.width,
        size.height * 0.30,
      )
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(
      topRight,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFA7F3D0).withValues(alpha: 0.45),
            const Color(0xFFBFDBFE).withValues(alpha: 0.40),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ).createShader(full),
    );

    // Soft left edge cool sky-blue wash
    final leftWash = Path()
      ..moveTo(0, size.height * 0.08)
      ..cubicTo(
        size.width * 0.24,
        size.height * 0.18,
        size.width * 0.18,
        size.height * 0.45,
        0,
        size.height * 0.60,
      )
      ..close();
    canvas.drawPath(
      leftWash,
      Paint()..color = const Color(0xFFE0F2FE).withValues(alpha: 0.55),
    );

    // Bottom corner gentle mint & ice-blue wave
    final bottomWave = Path()
      ..moveTo(0, size.height * 0.88)
      ..cubicTo(
        size.width * 0.32,
        size.height * 0.98,
        size.width * 0.66,
        size.height * 0.86,
        size.width,
        size.height * 0.93,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      bottomWave,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFA7F3D0).withValues(alpha: 0.45),
            const Color(0xFFBFDBFE).withValues(alpha: 0.55),
          ],
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
        ).createShader(full),
    );
  }

  @override
  bool shouldRepaint(covariant _SetupCardBackdropPainter oldDelegate) => false;
}
