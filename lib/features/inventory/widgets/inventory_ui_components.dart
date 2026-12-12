import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/widgets/neumorphic_top_header.dart';
import '../models/raw_material_model.dart';

/// Shared App-Matched Porcelain Neumorphic Palette & Typography Tokens for Inventory
abstract final class InventoryUiPalette {
  static const Color pageBg = NeumorphicHeaderColors.pageBackground; // 0xFFEDF3FA
  static const Color cardTop = NeumorphicHeaderColors.capsuleTop; // 0xFFFCFEFF
  static const Color cardBottom = NeumorphicHeaderColors.capsuleBottom; // 0xFFEDF3FB
  static const Color sunkenSurface = Color(0xFFE3ECF7);
  static const Color pillBorder = NeumorphicHeaderColors.pillBorder; // 0xFFD5E1F0
  static const Color shadowDark = NeumorphicHeaderColors.shadowDark; // 0xFFA6B9D0

  static const Color navyBrand = NeumorphicHeaderColors.navyText; // 0xFF071A38
  static const Color primaryBlue = Color(0xFF1D4ED8);
  static const Color brightBlue = Color(0xFF0052FF);
  static const Color skyBlue = Color(0xFF0284C7);

  static const Color textDark = Color(0xFF071A38);
  static const Color textBody = Color(0xFF1E293B);
  static const Color textMuted = Color(0xFF475569);
  static const Color inputBorder = Color(0xFFCBD5E1);

  static const Color emerald = Color(0xFF059669);
  static const Color emeraldBg = Color(0xFFECFDF5);
  static const Color emeraldBorder = Color(0xFFA7F3D0);

  static const Color amber = Color(0xFFD97706);
  static const Color amberBg = Color(0xFFFFFBEB);
  static const Color amberBorder = Color(0xFFFDE68A);

  static const Color rose = Color(0xFFDC2626);
  static const Color roseBg = Color(0xFFFEF2F2);
  static const Color roseBorder = Color(0xFFFECACA);

  static const Color purple = Color(0xFF7C3AED);
  static const Color purpleBg = Color(0xFFF5F3FF);
  static const Color purpleBorder = Color(0xFFDDD6FE);

  static const List<String> defaultCategories = [
    'Dairy',
    'Vegetables',
    'Meat & Poultry',
    'Spices',
    'Grains & Flour',
    'Oils & Fats',
    'Bakery',
    'Beverages',
    'Packaging',
    'Essentials',
    'General',
  ];

  static const List<String> baseUnits = ['g', 'ml', 'pcs'];
  static const List<String> purchaseUnits = ['kg', 'L', 'pcs', 'box', 'bag', 'pack'];

  static List<BoxShadow> get raisedShadows => [
        const BoxShadow(
          color: Color(0xEBFFFFFF),
          offset: Offset(-2.5, -2.5),
          blurRadius: 7,
        ),
        BoxShadow(
          color: shadowDark.withValues(alpha: 0.34),
          offset: const Offset(0, 5),
          blurRadius: 12,
        ),
      ];

  static List<BoxShadow> get softShadows => [
        const BoxShadow(
          color: Color(0xE0FFFFFF),
          offset: Offset(-1.5, -1.5),
          blurRadius: 4,
        ),
        BoxShadow(
          color: shadowDark.withValues(alpha: 0.28),
          offset: const Offset(0, 2.5),
          blurRadius: 6,
        ),
      ];

  static List<BoxShadow> accentShadows([Color accent = primaryBlue]) => [
        BoxShadow(
          color: accent.withValues(alpha: 0.26),
          offset: const Offset(0, 4),
          blurRadius: 10,
        ),
        const BoxShadow(
          color: Color(0x55FFFFFF),
          offset: Offset(-1, -1),
          blurRadius: 3,
        ),
      ];

  static BoxDecoration porcelainDecoration({
    double radius = 18,
    Color? borderColor,
    double borderWidth = 1.15,
    bool softShadow = false,
    List<Color>? gradientColors,
  }) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gradientColors ?? const [cardTop, cardBottom],
      ),
      border: Border.all(
        color: borderColor ?? Colors.white,
        width: borderWidth,
      ),
      boxShadow: softShadow ? softShadows : raisedShadows,
    );
  }
}

/// Formats numbers using Indian comma grouping (e.g. `4,82,350` or `1,250.50`).
String formatInventoryNumber(double value, {int decimalsIfFraction = 2}) {
  final isNegative = value < 0;
  final absVal = value.abs();
  final hasFraction = decimalsIfFraction > 0 && (absVal - absVal.roundToDouble()).abs() >= 0.005;
  final raw = hasFraction
      ? absVal.toStringAsFixed(decimalsIfFraction).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : absVal.round().toString();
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

  final joined = parts.length > 1 ? '$formattedInt.${parts[1]}' : formattedInt;
  return isNegative ? '-$joined' : joined;
}

String formatInventoryCurrency(double amount, {String symbol = '₹'}) {
  if (amount < 0) {
    return '-$symbol${formatInventoryNumber(amount.abs())}';
  }
  return '$symbol${formatInventoryNumber(amount)}';
}

/// Reusable Porcelain Card matching Apna POS app UI
class InventoryPorcelainCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final VoidCallback? onTap;
  final List<Color>? gradientColors;
  final bool softShadow;

  const InventoryPorcelainCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    this.radius = 18,
    this.borderColor,
    this.borderWidth = 1.15,
    this.onTap,
    this.gradientColors,
    this.softShadow = false,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = InventoryUiPalette.porcelainDecoration(
      radius: radius,
      borderColor: borderColor,
      borderWidth: borderWidth,
      softShadow: softShadow,
      gradientColors: gradientColors,
    );

    if (onTap == null) {
      return Container(
        margin: margin,
        padding: padding,
        decoration: decoration,
        child: child,
      );
    }

    return Container(
      margin: margin,
      decoration: decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          onTap: () {
            SoundService.playButtonClick();
            onTap!();
          },
          borderRadius: BorderRadius.circular(radius),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// High-contrast Button matching the app's primary/secondary tactile porcelain controls
class InventoryActionButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color textColor;
  final bool isSecondary;
  final bool expand;
  final bool isLoading;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final double radius;

  const InventoryActionButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.backgroundColor = InventoryUiPalette.primaryBlue,
    this.textColor = Colors.white,
    this.isSecondary = false,
    this.expand = false,
    this.isLoading = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.fontSize = 13,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !isLoading;

    final Widget inner = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: fontSize + 2,
            height: fontSize + 2,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: isSecondary ? InventoryUiPalette.navyBrand : textColor,
            ),
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...[
          Icon(
            icon,
            size: fontSize + 3,
            color: isSecondary
                ? (enabled ? InventoryUiPalette.navyBrand : InventoryUiPalette.textMuted)
                : textColor,
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            softWrap: true,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              height: 1.2,
              color: isSecondary
                  ? (enabled ? InventoryUiPalette.navyBrand : InventoryUiPalette.textMuted)
                  : textColor,
            ),
          ),
        ),
      ],
    );

    final decoration = isSecondary
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [NeumorphicHeaderColors.pillTop, NeumorphicHeaderColors.pillBottom],
            ),
            border: Border.all(color: InventoryUiPalette.pillBorder, width: 1.2),
            boxShadow: InventoryUiPalette.softShadows,
          )
        : BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: enabled
                  ? [
                      backgroundColor,
                      Color.lerp(backgroundColor, InventoryUiPalette.navyBrand, 0.28) ?? backgroundColor,
                    ]
                  : [
                      backgroundColor.withValues(alpha: 0.45),
                      backgroundColor.withValues(alpha: 0.45),
                    ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1),
            boxShadow: enabled ? InventoryUiPalette.accentShadows(backgroundColor) : const [],
          );

    return DecoratedBox(
      decoration: decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          onTap: enabled
              ? () {
                  SoundService.playButtonClick();
                  onPressed!();
                }
              : null,
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            width: expand ? double.infinity : null,
            padding: padding,
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// Filter / Choice Chip that wraps cleanly and always keeps full text visible
class InventoryFilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color activeColor;
  final IconData? icon;
  final Color? dotColor;

  const InventoryFilterChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.activeColor = InventoryUiPalette.primaryBlue,
    this.icon,
    this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          SoundService.playButtonClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: isSelected ? activeColor : Colors.white,
            gradient: isSelected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      activeColor,
                      Color.lerp(activeColor, InventoryUiPalette.navyBrand, 0.25) ?? activeColor,
                    ],
                  )
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [NeumorphicHeaderColors.pillTop, NeumorphicHeaderColors.pillBottom],
                  ),
            border: Border.all(
              color: isSelected ? activeColor : InventoryUiPalette.pillBorder,
              width: 1.2,
            ),
            boxShadow: isSelected
                ? InventoryUiPalette.accentShadows(activeColor)
                : InventoryUiPalette.softShadows,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: isSelected ? Colors.white : InventoryUiPalette.navyBrand,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                    color: isSelected ? Colors.white : InventoryUiPalette.textDark,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Semantic status badge pill (In Stock / Low Stock / Out of Stock / Auto / Manual / Optimal)
class InventoryStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color backgroundColor;
  final Color borderColor;
  final IconData? icon;
  final bool showDot;

  const InventoryStatusBadge({
    super.key,
    required this.label,
    required this.color,
    required this.backgroundColor,
    required this.borderColor,
    this.icon,
    this.showDot = false,
  });

  factory InventoryStatusBadge.forMaterial(RawMaterialModel material) {
    if (material.isOutOfStock) {
      return const InventoryStatusBadge(
        label: 'Out of Stock',
        color: InventoryUiPalette.rose,
        backgroundColor: InventoryUiPalette.roseBg,
        borderColor: InventoryUiPalette.roseBorder,
        showDot: true,
      );
    }
    if (material.isLowStock) {
      return const InventoryStatusBadge(
        label: 'Low Stock',
        color: InventoryUiPalette.amber,
        backgroundColor: InventoryUiPalette.amberBg,
        borderColor: InventoryUiPalette.amberBorder,
        showDot: true,
      );
    }
    return const InventoryStatusBadge(
      label: 'In Stock',
      color: InventoryUiPalette.emerald,
      backgroundColor: InventoryUiPalette.emeraldBg,
      borderColor: InventoryUiPalette.emeraldBorder,
      showDot: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Overview KPI Card with responsive layout and clear non-clipped text
class InventoryKpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final double width;
  final VoidCallback? onTap;
  final bool highlightBorder;

  const InventoryKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.width,
    this.onTap,
    this.highlightBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: InventoryPorcelainCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        radius: 16,
        borderColor: highlightBorder ? accentColor.withValues(alpha: 0.55) : Colors.white,
        borderWidth: highlightBorder ? 1.4 : 1.15,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: accentColor.withValues(alpha: 0.25)),
                  ),
                  child: Icon(icon, size: 18, color: accentColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: InventoryUiPalette.textMuted,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: highlightBorder ? accentColor : InventoryUiPalette.textDark,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              softWrap: true,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: InventoryUiPalette.textMuted,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Option / Menu / Hub Navigation Card (used in Stock Operations, Reports Hub, and Inventory Hub)
class InventoryOptionRowCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color? badgeBgColor;
  final String? tagLabel;
  final VoidCallback onTap;

  const InventoryOptionRowCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    this.badgeBgColor,
    this.tagLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InventoryPorcelainCard(
      onTap: onTap,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: badgeBgColor ?? iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: iconColor.withValues(alpha: 0.25)),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: InventoryUiPalette.textDark,
                      ),
                    ),
                    if (tagLabel != null && tagLabel!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: iconColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tagLabel!,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: iconColor,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: InventoryUiPalette.textMuted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              shape: BoxShape.circle,
              border: Border.all(color: InventoryUiPalette.pillBorder),
            ),
            child: const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: InventoryUiPalette.navyBrand,
            ),
          ),
        ],
      ),
    );
  }
}

/// Safe Image / Icon Avatar for Raw Materials
class InventoryRawMaterialAvatar extends StatelessWidget {
  final RawMaterialModel material;
  final double size;
  final double borderRadius;

  const InventoryRawMaterialAvatar({
    super.key,
    required this.material,
    this.size = 48,
    this.borderRadius = 12,
  });

  static final Map<String, Uint8List> _base64Cache = {};

  static ({IconData icon, Color color, Color bg}) categoryVisual(String category) {
    final c = category.toLowerCase();
    if (c.contains('dairy') || c.contains('milk') || c.contains('cheese')) {
      return (icon: Icons.egg_alt_rounded, color: const Color(0xFF0284C7), bg: const Color(0xFFE0F2FE));
    }
    if (c.contains('veg') || c.contains('fruit') || c.contains('produce')) {
      return (icon: Icons.eco_rounded, color: const Color(0xFF16A34A), bg: const Color(0xFFDCFCE7));
    }
    if (c.contains('meat') || c.contains('poultry') || c.contains('fish')) {
      return (icon: Icons.set_meal_rounded, color: const Color(0xFFDC2626), bg: const Color(0xFFFEE2E2));
    }
    if (c.contains('spice') || c.contains('herb') || c.contains('masala')) {
      return (icon: Icons.local_fire_department_rounded, color: const Color(0xFFEA580C), bg: const Color(0xFFFFEDD5));
    }
    if (c.contains('oil') || c.contains('fat') || c.contains('ghee')) {
      return (icon: Icons.opacity_rounded, color: const Color(0xFFD97706), bg: const Color(0xFFFEF3C7));
    }
    if (c.contains('grain') || c.contains('flour') || c.contains('bakery')) {
      return (icon: Icons.bakery_dining_rounded, color: const Color(0xFFA16207), bg: const Color(0xFFFEF9C3));
    }
    if (c.contains('bev') || c.contains('drink') || c.contains('coffee') || c.contains('tea')) {
      return (icon: Icons.local_cafe_rounded, color: const Color(0xFF7C3AED), bg: const Color(0xFFF3E8FF));
    }
    if (c.contains('pack') || c.contains('box')) {
      return (icon: Icons.inventory_2_rounded, color: const Color(0xFF475569), bg: const Color(0xFFF1F5F9));
    }
    return (icon: Icons.kitchen_rounded, color: InventoryUiPalette.primaryBlue, bg: const Color(0xFFEFF6FF));
  }

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisual(material.category);
    final raw = material.imageUrl.trim();
    Widget? imageChild;

    if (raw.isNotEmpty) {
      if (raw.startsWith('data:image') || raw.startsWith('data:')) {
        try {
          Uint8List? bytes = _base64Cache[raw];
          if (bytes == null) {
            final comma = raw.indexOf(',');
            final clean = comma != -1 ? raw.substring(comma + 1) : raw;
            bytes = base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim());
            if (_base64Cache.length > 100) _base64Cache.clear();
            _base64Cache[raw] = bytes;
          }
          imageChild = Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _fallback(visual),
          );
        } catch (_) {}
      } else {
        final resolved = ApiEndpoints.resolveMediaUrl(raw);
        if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
          imageChild = Image.network(
            resolved,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _fallback(visual),
          );
        } else if (!kIsWeb && resolved.isNotEmpty) {
          final file = File(resolved);
          if (file.existsSync()) {
            imageChild = Image.file(
              file,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallback(visual),
            );
          }
        }
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: visual.bg,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: visual.color.withValues(alpha: 0.25)),
        ),
        child: imageChild ?? _fallback(visual),
      ),
    );
  }

  Widget _fallback(({IconData icon, Color color, Color bg}) visual) {
    return Center(
      child: Icon(visual.icon, size: size * 0.52, color: visual.color),
    );
  }
}

/// Safe Image / Icon Avatar for POS Menu Item in Recipes
class InventoryMenuProductAvatar extends StatelessWidget {
  final MenuItemModel? menuItem;
  final String fallbackName;
  final double size;
  final double borderRadius;

  const InventoryMenuProductAvatar({
    super.key,
    this.menuItem,
    this.fallbackName = '',
    this.size = 50,
    this.borderRadius = 12,
  });

  static final Map<String, Uint8List> _base64Cache = {};

  @override
  Widget build(BuildContext context) {
    String? rawUrl;
    if (menuItem != null) {
      if (menuItem!.imageUrl.trim().isNotEmpty) {
        rawUrl = menuItem!.imageUrl.trim();
      } else if (menuItem!.images.isNotEmpty) {
        rawUrl = menuItem!.images.firstWhere((e) => e.trim().isNotEmpty, orElse: () => '');
      }
    }

    Widget? img;
    if (rawUrl != null && rawUrl.isNotEmpty) {
      if (rawUrl.startsWith('data:image') || rawUrl.startsWith('data:')) {
        try {
          Uint8List? bytes = _base64Cache[rawUrl];
          if (bytes == null) {
            final comma = rawUrl.indexOf(',');
            final clean = comma != -1 ? rawUrl.substring(comma + 1) : rawUrl;
            bytes = base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim());
            if (_base64Cache.length > 100) _base64Cache.clear();
            _base64Cache[rawUrl] = bytes;
          }
          img = Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _fallback(),
          );
        } catch (_) {}
      } else {
        final resolved = ApiEndpoints.resolveMediaUrl(rawUrl);
        if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
          img = Image.network(
            resolved,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _fallback(),
          );
        } else if (resolved.startsWith('assets/')) {
          img = Image.asset(
            resolved,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _fallback(),
          );
        }
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: InventoryUiPalette.pillBorder),
        ),
        child: img ?? _fallback(),
      ),
    );
  }

  Widget _fallback() {
    return Center(
      child: Icon(
        Icons.restaurant_menu_rounded,
        size: size * 0.48,
        color: InventoryUiPalette.primaryBlue,
      ),
    );
  }
}

/// Stock Health Donut Chart Card (matching mockup Screen 1 + Reports donut aesthetics)
class StockHealthDonutCard extends StatelessWidget {
  final int inStockCount;
  final int lowStockCount;
  final int outOfStockCount;
  final ValueChanged<String>? onSelectStatus;

  const StockHealthDonutCard({
    super.key,
    required this.inStockCount,
    required this.lowStockCount,
    required this.outOfStockCount,
    this.onSelectStatus,
  });

  @override
  Widget build(BuildContext context) {
    final total = inStockCount + lowStockCount + outOfStockCount;
    double pct(int count) => total > 0 ? (count / total) * 100 : 0.0;

    return InventoryPorcelainCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: InventoryUiPalette.primaryBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.donut_large_rounded, size: 18, color: InventoryUiPalette.primaryBlue),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Stock Health',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: InventoryUiPalette.textDark,
                      ),
                    ),
                    Text(
                      'Tap any status to view matching materials',
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: InventoryUiPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final isStacked = constraints.maxWidth < 340;
              final donutWidget = SizedBox(
                width: 132,
                height: 132,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(132, 132),
                      painter: _StockHealthDonutPainter(
                        inStock: inStockCount,
                        lowStock: lowStockCount,
                        outOfStock: outOfStockCount,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatInventoryNumber(total.toDouble(), decimalsIfFraction: 0),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: InventoryUiPalette.textDark,
                          ),
                        ),
                        const Text(
                          'Items',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: InventoryUiPalette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              final legendWidget = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _legendRow(
                    label: 'In Stock',
                    count: inStockCount,
                    pct: pct(inStockCount),
                    color: InventoryUiPalette.emerald,
                    onTap: onSelectStatus != null ? () => onSelectStatus!('In Stock') : null,
                  ),
                  const SizedBox(height: 8),
                  _legendRow(
                    label: 'Low Stock',
                    count: lowStockCount,
                    pct: pct(lowStockCount),
                    color: InventoryUiPalette.amber,
                    onTap: onSelectStatus != null ? () => onSelectStatus!('Low Stock') : null,
                  ),
                  const SizedBox(height: 8),
                  _legendRow(
                    label: 'Out of Stock',
                    count: outOfStockCount,
                    pct: pct(outOfStockCount),
                    color: InventoryUiPalette.rose,
                    onTap: onSelectStatus != null ? () => onSelectStatus!('Out of Stock') : null,
                  ),
                ],
              );

              if (isStacked) {
                return Column(
                  children: [
                    Center(child: donutWidget),
                    const SizedBox(height: 16),
                    legendWidget,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  donutWidget,
                  const SizedBox(width: 18),
                  Expanded(child: legendWidget),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _legendRow({
    required String label,
    required int count,
    required double pct,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: InventoryUiPalette.pillBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: InventoryUiPalette.textDark,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$count  (${pct.round()}%)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockHealthDonutPainter extends CustomPainter {
  final int inStock;
  final int lowStock;
  final int outOfStock;

  _StockHealthDonutPainter({
    required this.inStock,
    required this.lowStock,
    required this.outOfStock,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = inStock + lowStock + outOfStock;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 10;
    const strokeWidth = 18.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = const Color(0xFFDCE6F2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (total <= 0) return;

    final segments = [
      (count: inStock, color: const Color(0xFF10B981)),
      (count: lowStock, color: const Color(0xFFF59E0B)),
      (count: outOfStock, color: const Color(0xFFEF4444)),
    ].where((s) => s.count > 0).toList();

    double startAngle = -math.pi / 2;
    final gap = segments.length > 1 ? 0.05 : 0.0;

    for (final seg in segments) {
      final fullSweep = (seg.count / total) * (2 * math.pi);
      final sweep = math.max(0.02, fullSweep - gap);
      final paint = Paint()
        ..color = seg.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle + gap / 2, sweep, false, paint);
      startAngle += fullSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _StockHealthDonutPainter oldDelegate) {
    return oldDelegate.inStock != inStock ||
        oldDelegate.lowStock != lowStock ||
        oldDelegate.outOfStock != outOfStock;
  }
}

class ConsumptionTrendPoint {
  final String label;
  final double value;
  final double quantity;

  const ConsumptionTrendPoint({
    required this.label,
    required this.value,
    required this.quantity,
  });
}

/// Interactive Consumption Trend Bar Chart Card (matching Mockup Screen 1)
class ConsumptionTrendChartCard extends StatefulWidget {
  final List<ConsumptionTrendPoint> points;
  final String selectedRange;
  final ValueChanged<String> onRangeChanged;
  final String currencySymbol;

  const ConsumptionTrendChartCard({
    super.key,
    required this.points,
    required this.selectedRange,
    required this.onRangeChanged,
    this.currencySymbol = '₹',
  });

  @override
  State<ConsumptionTrendChartCard> createState() => _ConsumptionTrendChartCardState();
}

class _ConsumptionTrendChartCardState extends State<ConsumptionTrendChartCard> {
  int? _selectedIdx;

  @override
  Widget build(BuildContext context) {
    final double totalPeriodValue = widget.points.fold(0.0, (s, p) => s + p.value);
    final double maxVal = widget.points.fold(0.0, (m, p) => math.max(m, p.value));

    return InventoryPorcelainCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: InventoryUiPalette.skyBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.bar_chart_rounded, size: 18, color: InventoryUiPalette.skyBlue),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Consumption Trend',
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: InventoryUiPalette.textDark,
                          ),
                        ),
                        Text(
                          'Total: ${formatInventoryCurrency(totalPeriodValue, symbol: widget.currencySymbol)}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: InventoryUiPalette.primaryBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: InventoryUiPalette.pillBorder),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: widget.selectedRange,
                    isDense: true,
                    dropdownColor: Colors.white,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: InventoryUiPalette.navyBrand),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: InventoryUiPalette.textDark,
                    ),
                    items: const [
                      DropdownMenuItem(value: '7d', child: Text('Last 7 Days')),
                      DropdownMenuItem(value: '14d', child: Text('Last 14 Days')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _selectedIdx = null);
                        widget.onRangeChanged(v);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (widget.points.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No consumption movements recorded yet in this period.',
                  style: TextStyle(fontSize: 12.5, color: InventoryUiPalette.textMuted),
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 148,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(widget.points.length, (i) {
                  final point = widget.points[i];
                  final ratio = maxVal > 0 ? (point.value / maxVal).clamp(0.0, 1.0) : 0.0;
                  final isSelected = _selectedIdx == i;
                  final barHeight = maxVal > 0 ? math.max(8.0, ratio * 106.0) : 8.0;

                  return Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _selectedIdx = isSelected ? null : i),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              height: barHeight,
                              width: widget.points.length > 10 ? 12 : 20,
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(6), bottom: Radius.circular(3)),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: isSelected
                                      ? const [InventoryUiPalette.brightBlue, InventoryUiPalette.navyBrand]
                                      : point.value > 0
                                          ? const [Color(0xFF38BDF8), Color(0xFF2563EB)]
                                          : const [Color(0xFFD6E2F0), Color(0xFFD6E2F0)],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              point.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: widget.points.length > 10 ? 10 : 11,
                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                color: isSelected ? InventoryUiPalette.primaryBlue : InventoryUiPalette.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            if (_selectedIdx != null && _selectedIdx! < widget.points.length) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: InventoryUiPalette.navyBrand,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      widget.points[_selectedIdx!].label,
                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Consumed: ${formatInventoryCurrency(widget.points[_selectedIdx!].value, symbol: widget.currencySymbol)}',
                      style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Recommended Inventory Process Strip (matching Mockup bottom guide strip)
class InventoryProcessFlowCard extends StatelessWidget {
  final ValueChanged<int> onStepTap; // 0=Materials, 1=Recipes, 2=Purchase, 3=Issue, 4=Reports

  const InventoryProcessFlowCard({super.key, required this.onStepTap});

  @override
  Widget build(BuildContext context) {
    final steps = [
      (step: '1', title: 'Add Raw Materials', subtitle: 'Ingredients & alerts', icon: Icons.inventory_2_rounded, color: InventoryUiPalette.primaryBlue, id: 0),
      (step: '2', title: 'Create Recipes', subtitle: 'BOM & costing', icon: Icons.menu_book_rounded, color: InventoryUiPalette.purple, id: 1),
      (step: '3', title: 'Purchase Stock', subtitle: 'GRN from supplier', icon: Icons.add_shopping_cart_rounded, color: InventoryUiPalette.emerald, id: 2),
      (step: '4', title: 'Use in Cooking', subtitle: 'POS auto / Issue', icon: Icons.soup_kitchen_rounded, color: InventoryUiPalette.amber, id: 3),
      (step: '5', title: 'Track & Analyze', subtitle: 'Reports & audit', icon: Icons.analytics_rounded, color: InventoryUiPalette.skyBlue, id: 4),
    ];

    return InventoryPorcelainCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: InventoryUiPalette.primaryBlue,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Recommended Flow',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Tap any stage to open',
                  softWrap: true,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: InventoryUiPalette.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 880
                  ? 5
                  : w >= 540
                      ? 3
                      : 2;
              final cardW = (w - ((cols - 1) * 8)) / cols;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: steps.map((s) {
                  return SizedBox(
                    width: cardW,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(13),
                      child: InkWell(
                        onTap: () => onStepTap(s.id),
                        borderRadius: BorderRadius.circular(13),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: InventoryUiPalette.pillBorder),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: s.color.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Icon(s.icon, size: 17, color: s.color),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${s.step}. ${s.title}',
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: InventoryUiPalette.textDark,
                                      ),
                                    ),
                                    Text(
                                      s.subtitle,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: InventoryUiPalette.textMuted,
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
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Shared Input & Dropdown styling helper with clear readable typography
InputDecoration inventoryInputDecoration({
  String? hint,
  Widget? prefixIcon,
  Widget? suffixIcon,
  String? suffixText,
}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(
      fontSize: 13,
      color: Color(0xFF94A3B8),
      fontWeight: FontWeight.w500,
    ),
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    suffixText: suffixText,
    suffixStyle: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: InventoryUiPalette.textMuted,
    ),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: InventoryUiPalette.inputBorder, width: 1.2),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: InventoryUiPalette.inputBorder, width: 1.2),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: InventoryUiPalette.primaryBlue, width: 1.6),
    ),
  );
}

class InventoryLabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  final String? helperText;

  const InventoryLabeledField({
    super.key,
    required this.label,
    required this.child,
    this.helperText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          softWrap: true,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: InventoryUiPalette.textBody,
          ),
        ),
        const SizedBox(height: 6),
        child,
        if (helperText != null && helperText!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            helperText!,
            softWrap: true,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: InventoryUiPalette.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Reusable Screen Wrapper for pushed sub-screens: uses app NeumorphicSubScreenHeader + centered maxWidth
class InventorySubScreenScaffold extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? trailing;
  final Widget? bottomBar;
  final bool isLoading;

  const InventorySubScreenScaffold({
    super.key,
    required this.title,
    required this.body,
    this.trailing,
    this.bottomBar,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: InventoryUiPalette.pageBg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: true,
        child: Column(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: NeumorphicSubScreenHeader(
                  title: title,
                  trailing: trailing,
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: body,
                    ),
                  ),
                  if (isLoading)
                    Container(
                      color: Colors.black.withValues(alpha: 0.12),
                      child: const Center(
                        child: CircularProgressIndicator(color: InventoryUiPalette.primaryBlue),
                      ),
                    ),
                ],
              ),
            ),
            if (bottomBar != null)
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  border: const Border(top: BorderSide(color: InventoryUiPalette.pillBorder)),
                  boxShadow: [
                    BoxShadow(
                      color: InventoryUiPalette.shadowDark.withValues(alpha: 0.2),
                      offset: const Offset(0, -3),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: bottomBar!,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
