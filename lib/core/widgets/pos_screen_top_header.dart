import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../database/database_service.dart';
import '../services/wallet_service.dart';
import '../widgets/glass_company_name_badge.dart';
import '../widgets/neumorphic_top_header.dart';
import '../../features/dashboard/main_layout.dart';
import '../../features/notifications/screens/notifications_screen.dart';

class SmoothBrandLogoWidget extends StatelessWidget {
  final double size;
  final String? logoPath;
  final String companyName;

  const SmoothBrandLogoWidget({
    super.key,
    required this.size,
    this.logoPath,
    this.companyName = 'Apna POS',
  });

  static final Map<String, Uint8List> _base64Cache = {};

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
        ),
        child: ClipOval(
          child: _buildImageContent(),
        ),
      ),
    );
  }

  Widget _buildImageContent() {
    final path = logoPath?.trim();
    if (path != null && path.isNotEmpty) {
      if (path.startsWith('data:image') ||
          path.startsWith('data:') ||
          (path.length > 60 && !path.startsWith('http') && !path.startsWith('assets/'))) {
        try {
          Uint8List? bytes = _base64Cache[path];
          if (bytes == null) {
            final clean = path.contains(',') ? path.split(',').last : path;
            bytes = base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim());
            _base64Cache[path] = bytes;
          }
          return Image.memory(
            bytes,
            key: ValueKey('mem_${path.hashCode}'),
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => _buildFallback(),
          );
        } catch (_) {}
      } else if (path.startsWith('http://') || path.startsWith('https://')) {
        return Image.network(
          path,
          key: ValueKey('net_$path'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _buildFallback(),
        );
      } else if (path.startsWith('assets/')) {
        return Image.asset(
          path,
          key: ValueKey('asset_$path'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _buildFallback(),
        );
      } else if (!kIsWeb && !path.contains('_selected')) {
        try {
          final f = File(path);
          if (f.existsSync()) {
            return Image.file(
              f,
              key: ValueKey('file_$path'),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => _buildFallback(),
            );
          }
        } catch (_) {}
      }
    }

    return _buildFallback();
  }

  Widget _buildFallback() {
    return Image.asset(
      'assets/images/logo.png',
      key: const ValueKey('default_brand_logo_png'),
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => _buildInitialFallback(),
    );
  }

  Widget _buildInitialFallback() {
    String initial = 'P';
    if (companyName.trim().isNotEmpty) {
      initial = companyName.trim()[0].toUpperCase();
    }
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF0F3E57), Color(0xFF08253A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.44,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class PosScreenTopHeader extends StatelessWidget {
  final VoidCallback? onLogoTap;
  final VoidCallback? onStoreTap;
  final VoidCallback? onNotificationTap;
  final String? storeTitle;
  final bool showStatusBadge;
  final bool showWallet;
  final bool showNotifications;

  const PosScreenTopHeader({
    super.key,
    this.onLogoTap,
    this.onStoreTap,
    this.onNotificationTap,
    this.storeTitle,
    this.showStatusBadge = true,
    this.showWallet = true,
    this.showNotifications = true,
  });

  @override
  Widget build(BuildContext context) {
    final db = DatabaseService();
    final rest = db.restaurant;
    final user = db.currentUser;
    final companyTitle = storeTitle ?? rest?.name ?? user?.companyName ?? 'Pizza 47';
    final effectiveLogoTap =
        onLogoTap ?? onStoreTap ?? () => _handleLogoOrStoreTap(context, companyTitle);
    final effectiveStoreTap =
        onStoreTap ?? onLogoTap ?? () => _handleLogoOrStoreTap(context, companyTitle);

    return NeumorphicTopHeaderCapsule(
      onLogoTap: effectiveLogoTap,
      leadingLogo: SmoothBrandLogoWidget(
        size: 38,
        logoPath: db.companyLogoPath,
        companyName: companyTitle,
      ),
      brandBadge: GlassCompanyNameBadge(
        name: companyTitle,
        hasDropdown: false,
        isDropdownOpen: false,
        isNeumorphic: true,
        showConnectionStatus: showStatusBadge,
        onTap: effectiveStoreTap,
      ),
      trailingActions: [
        if (showWallet)
          NeumorphicWalletBalancePill(
            onTap: () => _showWalletInfo(context),
          ),
        if (showNotifications)
          NeumorphicNotificationBellButton(
            onTap: () {
              if (onNotificationTap != null) {
                onNotificationTap!();
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const NotificationsScreen(),
                  ),
                );
              }
            },
          ),
      ],
    );
  }

  void _handleLogoOrStoreTap(BuildContext context, String companyTitle) {
    try {
      MainLayout.toggleSidebar(context);
    } catch (_) {
      try {
        Scaffold.maybeOf(context)?.openDrawer();
      } catch (_) {
        _showStoreInfoSheet(context, companyTitle);
      }
    }
  }

  void _showStoreInfoSheet(BuildContext context, String companyTitle) {
    final db = DatabaseService();
    final user = db.currentUser;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SmoothBrandLogoWidget(
                  size: 44,
                  logoPath: db.companyLogoPath,
                  companyName: companyTitle,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        companyTitle,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F2B48),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user != null
                            ? 'Logged in as ${user.name} (${user.role})'
                            : 'Apna POS Active Session',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showWalletInfo(BuildContext context) {
    WalletService().getWalletDetails().then((_) {}, onError: (_) {});
    final balance = WalletService().balance;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Khazana Wallet Balance: \u20B9${balance.toStringAsFixed(2)}',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
