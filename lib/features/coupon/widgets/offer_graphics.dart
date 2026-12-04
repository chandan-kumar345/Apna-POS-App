import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/network/api_endpoints.dart';
import '../../storefront/models/storefront_model.dart';
import '../domain/banner_templates.dart';

/// Shared design tokens, curved surfaces, and typography helpers matching the Coupons & Banners visual system.
class OfferUiTokens {
  const OfferUiTokens._();

  static const Color primaryBlue = Color(0xFF0B6EF6);
  static const Color primaryBlueLight = Color(0xFF2884FF);
  static const Color pageBgTop = Color(0xFFEBF2FF);
  static const Color pageBgMid = Color(0xFFF6F9FF);
  static const Color pageBgBottom = Color(0xFFE7EFFD);
  static const Color inkDark = Color(0xFF0F172A);
  static const Color inkBody = Color(0xFF334155);
  static const Color inkMuted = Color(0xFF64748B);
  static const Color pillBorder = Color(0xFFDCE6F5);

  static const LinearGradient pageGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [pageBgTop, pageBgMid, pageBgBottom],
    stops: [0.0, 0.45, 1.0],
  );

  static const LinearGradient primaryCtaGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryBlueLight, primaryBlue],
  );

  static BoxDecoration pillDecoration({
    Color color = Colors.white,
    Color borderColor = pillBorder,
    double borderWidth = 1.05,
    double radius = 24,
    bool elevated = true,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: borderWidth),
      boxShadow: elevated
          ? const [
              BoxShadow(
                color: Color(0x0D0F172A),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ]
          : null,
    );
  }

  static TextStyle inputTextStyle({double fontSize = 12.5}) => TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        color: inkDark,
      );

  static InputDecoration pillInputDecoration({
    String hint = '',
    Widget? prefixIcon,
    Widget? suffixIcon,
    EdgeInsetsGeometry contentPadding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    double radius = 24,
    double fontSize = 12.5,
  }) {
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: const BorderSide(color: pillBorder, width: 1.05),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: fontSize,
        color: const Color(0xFF94A3B8),
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: contentPadding,
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: primaryBlue, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
      ),
      errorStyle: const TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFFDC2626),
      ),
    );
  }
}

/// Light-surface Theme wrapper ensuring date pickers, sheets, popup menus, and dropdown popups
/// always render with crisp white curved surfaces and legible dark text even inside dark app themes.
class OfferThemeScope extends StatelessWidget {
  final Widget child;

  const OfferThemeScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.light(useMaterial3: true);
    return Theme(
      data: base.copyWith(
        canvasColor: Colors.white,
        cardColor: Colors.white,
        scaffoldBackgroundColor: OfferUiTokens.pageBgTop,
        colorScheme: base.colorScheme.copyWith(
          primary: OfferUiTokens.primaryBlue,
          onPrimary: Colors.white,
          surface: Colors.white,
          onSurface: OfferUiTokens.inkDark,
          outline: OfferUiTokens.pillBorder,
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
        datePickerTheme: DatePickerThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          headerBackgroundColor: OfferUiTokens.primaryBlue,
          headerForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        popupMenuTheme: PopupMenuThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: OfferUiTokens.pillBorder),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: OfferUiTokens.inkDark,
          ),
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: OfferUiTokens.primaryBlue,
          selectionColor: OfferUiTokens.primaryBlue.withValues(alpha: 0.18),
          selectionHandleColor: OfferUiTokens.primaryBlue,
        ),
      ),
      child: child,
    );
  }
}

/// Centers content cleanly on tablets/desktop while filling mobile widths without overflow.
class OfferResponsiveBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const OfferResponsiveBody({
    super.key,
    required this.child,
    this.maxWidth = 520,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(gradient: OfferUiTokens.pageGradient),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

/// Circular elevated white header button (`<-` or modal close).
class OfferCircleHeaderButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  const OfferCircleHeaderButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE6EEF9), width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Icon(icon, size: 17, color: OfferUiTokens.inkDark),
        ),
      ),
    );
  }
}

/// Shared clean top header with circular back button, compact typography, and trailing slot.
class OfferScreenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final Widget? trailing;
  final bool centerTitle;

  const OfferScreenHeader({
    super.key,
    required this.title,
    this.subtitle,
    required this.onBack,
    this.trailing,
    this.centerTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          OfferCircleHeaderButton(
            icon: Icons.arrow_back_rounded,
            onTap: onBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: centerTitle
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: OfferUiTokens.inkDark,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: OfferUiTokens.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else if (centerTitle)
            const SizedBox(width: 36),
        ],
      ),
    );
  }
}

/// Compact section title row with soft rounded blue badge icon (Panels 3, 4, 7, 8).
class OfferSectionHeading extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;

  const OfferSectionHeading({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: OfferUiTokens.primaryBlue.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 14, color: OfferUiTokens.primaryBlue),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: OfferUiTokens.inkDark,
              letterSpacing: -0.15,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Clean field label with optional red asterisk (`*`) or `(Optional)` suffix.
class OfferFieldLabel extends StatelessWidget {
  final String label;
  final bool requiredField;
  final String? optionalText;

  const OfferFieldLabel({
    super.key,
    required this.label,
    this.requiredField = false,
    this.optionalText,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 5),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: OfferUiTokens.inkBody,
            ),
          ),
          if (requiredField)
            const Text(
              ' *',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFFEF4444),
              ),
            ),
          if (optionalText != null)
            Text(
              ' $optionalText',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: OfferUiTokens.inkMuted,
              ),
            ),
        ],
      ),
    );
  }
}

/// Shadowed pill container for text inputs so fields match Panels 3 & 7 smoothly.
class OfferPillSurface extends StatelessWidget {
  final Widget child;
  final double radius;

  const OfferPillSurface({
    super.key,
    required this.child,
    this.radius = 24,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0B0F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Item metadata for [OfferCurvedDropdown].
class OfferDropdownOption<T> {
  final T value;
  final String label;
  final Widget? leading;

  const OfferDropdownOption({
    required this.value,
    required this.label,
    this.leading,
  });
}

/// Curved white pill dropdown ensuring all menu options render inside a white curved popup box
/// with high-contrast dark text regardless of global dark theme.
class OfferCurvedDropdown<T> extends StatelessWidget {
  final T? value;
  final List<OfferDropdownOption<T>> options;
  final ValueChanged<T?> onChanged;
  final Widget? prefixIcon;
  final String? hintText;
  final FormFieldValidator<T>? validator;

  const OfferCurvedDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.prefixIcon,
    this.hintText,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return OfferPillSurface(
      child: Theme(
        data: Theme.of(context).copyWith(
          canvasColor: Colors.white,
          cardColor: Colors.white,
          hoverColor: const Color(0xFFEEF4FF),
          focusColor: const Color(0xFFE0ECFF),
        ),
        child: DropdownButtonFormField<T>(
          key: ValueKey(value),
          initialValue: value,
          isExpanded: true,
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(20),
          elevation: 6,
          menuMaxHeight: 340,
          itemHeight: 48,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 19,
            color: OfferUiTokens.inkBody,
          ),
          style: OfferUiTokens.inputTextStyle(fontSize: 12.5),
          hint: hintText != null
              ? Text(
                  hintText!,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF94A3B8),
                  ),
                )
              : null,
          decoration: OfferUiTokens.pillInputDecoration(
            prefixIcon: prefixIcon,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
          ),
          selectedItemBuilder: (ctx) => options.map((opt) {
            return Align(
              alignment: Alignment.centerLeft,
              child: Text(
                opt.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OfferUiTokens.inputTextStyle(fontSize: 12.5),
              ),
            );
          }).toList(),
          items: options.map((opt) {
            final isSelected = opt.value == value;
            return DropdownMenuItem<T>(
              value: opt.value,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFFEFF6FF)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    if (opt.leading != null) ...[
                      opt.leading!,
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                      child: Text(
                        opt.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected
                              ? OfferUiTokens.primaryBlue
                              : OfferUiTokens.inkDark,
                        ),
                      ),
                    ),
                    if (isSelected) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 15,
                        color: OfferUiTokens.primaryBlue,
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
          validator: validator,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Curved white date selector pill matching Start Date / End Date in Panels 3 & 7.
class OfferDatePickerPill extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  const OfferDatePickerPill({
    super.key,
    required this.label,
    required this.value,
    this.icon = Icons.calendar_today_rounded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OfferFieldLabel(label: label),
        OfferPillSurface(
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: OfferUiTokens.pillBorder, width: 1.05),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OfferUiTokens.inputTextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(icon, size: 15, color: OfferUiTokens.inkBody),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared curved bottom action bar for multi-step wizards (`<- Back` + primary gradient CTA).
class OfferBottomActionBar extends StatelessWidget {
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool showBack;
  final VoidCallback? onBack;
  final bool showCheckIcon;
  final bool isLoading;

  const OfferBottomActionBar({
    super.key,
    required this.primaryLabel,
    required this.onPrimary,
    this.showBack = false,
    this.onBack,
    this.showCheckIcon = false,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      decoration: const BoxDecoration(
        color: Colors.transparent,
      ),
      child: Row(
        children: [
          if (showBack && onBack != null) ...[
            DecoratedBox(
              decoration: OfferUiTokens.pillDecoration(radius: 26),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(26),
                child: InkWell(
                  onTap: onBack,
                  borderRadius: BorderRadius.circular(26),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.arrow_back_rounded,
                          size: 15,
                          color: OfferUiTokens.inkDark,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Back',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: OfferUiTokens.inkDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: OfferUiTokens.primaryCtaGradient,
                boxShadow: [
                  BoxShadow(
                    color: OfferUiTokens.primaryBlue.withValues(alpha: 0.34),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ElevatedButton(
                onPressed: isLoading ? null : onPrimary,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  disabledBackgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                  minimumSize: const Size(0, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                child: isLoading
                    ? const SizedBox(
                        height: 18,
                        child: Center(
                          child: SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (showCheckIcon) ...[
                              const Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              primaryLabel,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            if (!showCheckIcon) ...[
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Top-right 3D purple `%` overlapping price tag badge matching Panel 3 header.
class OfferDetailsTag3dIcon extends StatelessWidget {
  final double size;

  const OfferDetailsTag3dIcon({super.key, this.size = 38});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size + 8,
      height: size + 4,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned(
            right: 0,
            top: 4,
            child: Transform.rotate(
              angle: 0.24,
              child: Container(
                width: size * 0.72,
                height: size * 0.72,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFBBF24), Color(0xFFF97316)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x28F97316),
                      blurRadius: 6,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Transform.rotate(
            angle: -0.14,
            child: Container(
              width: size * 0.82,
              height: size * 0.82,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF9333EA), Color(0xFF6D28D9)],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.45),
                  width: 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x3D6D28D9),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(
                  Icons.percent_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Top-right 3D purple gear + white checkmark badge matching Panel 4 header.
class OfferSettingsGear3dIcon extends StatelessWidget {
  final double size;

  const OfferSettingsGear3dIcon({super.key, this.size = 38});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: CustomPaint(
        painter: _GearBadgePainter(),
      ),
    );
  }
}

class _GearBadgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.44;
    final innerR = size.width * 0.34;
    const teeth = 8;

    final path = Path();
    for (int i = 0; i < teeth * 2; i++) {
      final isTooth = i.isEven;
      final a1 = (i * math.pi) / teeth - 0.14;
      final a2 = (i * math.pi) / teeth + 0.14;
      final r = isTooth ? outerR : innerR;
      final p1 = Offset(center.dx + r * math.cos(a1), center.dy + r * math.sin(a1));
      final p2 = Offset(center.dx + r * math.cos(a2), center.dy + r * math.sin(a2));
      if (i == 0) {
        path.moveTo(p1.dx, p1.dy);
      } else {
        path.lineTo(p1.dx, p1.dy);
      }
      path.lineTo(p2.dx, p2.dy);
    }
    path.close();

    canvas.drawShadow(path, const Color(0xFF6D28D9), 5, false);

    final gearPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFA855F7), Color(0xFF6D28D9)],
      ).createShader(Rect.fromCircle(center: center, radius: outerR));
    canvas.drawPath(path, gearPaint);

    // White circular check center
    canvas.drawCircle(
      center,
      size.width * 0.22,
      Paint()..color = Colors.white,
    );

    final checkPath = Path()
      ..moveTo(center.dx - size.width * 0.10, center.dy)
      ..lineTo(center.dx - size.width * 0.02, center.dy + size.width * 0.08)
      ..lineTo(center.dx + size.width * 0.11, center.dy - size.width * 0.07);
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = const Color(0xFF7C3AED)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Radiating golden sparkle strokes seen flanking headers and preview phone (Panels 2, 6, 8).
class OfferBurstStrokes extends StatelessWidget {
  final bool flipRight;
  final double size;

  const OfferBurstStrokes({
    super.key,
    this.flipRight = false,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scaleX: flipRight ? -1 : 1,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _BurstStrokesPainter()),
      ),
    );
  }
}

class _BurstStrokesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFACC15), Color(0xFFF59E0B)],
      ).createShader(Offset.zero & size)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.7;

    canvas.drawLine(
      Offset(size.width * 0.35, size.height * 0.18),
      Offset(size.width * 0.78, size.height * 0.42),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.12, size.height * 0.52),
      Offset(size.width * 0.72, size.height * 0.58),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.28, size.height * 0.84),
      Offset(size.width * 0.76, size.height * 0.74),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Dashed border container matching Panel 6 "Create from Blank".
class OfferDashedBorderBox extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color borderColor;
  final Color backgroundColor;

  const OfferDashedBorderBox({
    super.key,
    required this.child,
    this.radius = 16,
    this.borderColor = const Color(0xFF6096F7),
    this.backgroundColor = const Color(0xFFF8FBFF),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedRRectPainter(
        radius: radius,
        color: borderColor,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final double radius;
  final Color color;

  const _DashedRRectPainter({required this.radius, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.75, 0.75, size.width - 1.5, size.height - 1.5),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35;

    const dashWidth = 5.5;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Renders the exact 3D asset graphic for an Offer Type with crisp sizing and fallback.
class OfferTypeGraphic extends StatelessWidget {
  final String offerType;
  final double size;

  const OfferTypeGraphic({
    super.key,
    required this.offerType,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    final asset = BannerTemplateCatalog.graphicForOfferType(offerType);
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.local_offer_rounded,
        size: size * 0.72,
        color: OfferUiTokens.primaryBlue,
      ),
    );
  }
}

/// Large HD "Boost Your Sales" hero showcase banner with layered violet waves,
/// golden sparkle stars, and the tight-cropped 3D megaphone + % bag cluster.
class OfferHeroSalesBanner extends StatelessWidget {
  const OfferHeroSalesBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final isCompactPhone = maxW < 345;
        final artWidth = isCompactPhone ? 136.0 : (maxW * 0.43).clamp(142.0, 178.0);
        final cardHeight = isCompactPhone ? 124.0 : 134.0;

        return Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: cardHeight),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF5D3AF7),
                Color(0xFF4F2EE8),
                Color(0xFF6B4BFF),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F2EE8).withValues(alpha: 0.30),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                // Layered diagonal wave hills matching reference purple hero
                Positioned.fill(
                  child: CustomPaint(painter: _HeroWaveHillsPainter()),
                ),

                // Golden 4-point sparkle stars
                Positioned(
                  right: artWidth + 4,
                  top: 22,
                  child: const _FourPointSparkleStar(size: 13),
                ),
                Positioned(
                  right: artWidth - 18,
                  bottom: 34,
                  child: const _FourPointSparkleStar(size: 15),
                ),
                const Positioned(
                  right: 16,
                  top: 14,
                  child: _FourPointSparkleStar(size: 11),
                ),

                // Big 3D megaphone + % shopping bag anchored prominently on right
                Positioned(
                  right: -2,
                  top: 4,
                  bottom: 2,
                  width: artWidth,
                  child: Image.asset(
                    BannerTemplateCatalog.heroSales3dAsset,
                    fit: BoxFit.contain,
                    alignment: Alignment.centerRight,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.campaign_rounded,
                      color: Color(0xFFFDE047),
                      size: 64,
                    ),
                  ),
                ),

                // Left headline + subtitle column
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    18,
                    artWidth - 2,
                    16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Boost Your ',
                              style: TextStyle(
                                fontSize: isCompactPhone ? 17 : 18.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.35,
                                height: 1.1,
                              ),
                            ),
                            TextSpan(
                              text: 'Sales',
                              style: TextStyle(
                                fontSize: isCompactPhone ? 18 : 19.5,
                                fontWeight: FontWeight.w900,
                                color: const Color(0xFFFFE42B),
                                letterSpacing: -0.35,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x55FACC15),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Create offers, coupons &\nbanners for your business.',
                        style: TextStyle(
                          fontSize: isCompactPhone ? 10.5 : 11.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.92),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeroWaveHillsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Upper soft luminous arc top-left
    canvas.drawCircle(
      Offset(size.width * 0.14, size.height * 0.12),
      size.height * 0.65,
      Paint()..color = Colors.white.withValues(alpha: 0.06),
    );

    // Mid rolling wave hill
    final midWave = Path()
      ..moveTo(0, size.height * 0.88)
      ..quadraticBezierTo(
        size.width * 0.34,
        size.height * 0.78,
        size.width * 0.62,
        size.height * 0.48,
      )
      ..quadraticBezierTo(
        size.width * 0.82,
        size.height * 0.25,
        size.width,
        size.height * 0.34,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      midWave,
      Paint()..color = const Color(0xFF7B57FF).withValues(alpha: 0.34),
    );

    // Lower front foreground wave hill
    final frontWave = Path()
      ..moveTo(size.width * 0.28, size.height)
      ..quadraticBezierTo(
        size.width * 0.56,
        size.height * 0.58,
        size.width * 0.82,
        size.height * 0.72,
      )
      ..quadraticBezierTo(
        size.width * 0.92,
        size.height * 0.78,
        size.width,
        size.height * 0.66,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      frontWave,
      Paint()..color = const Color(0xFF3E22C8).withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FourPointSparkleStar extends StatelessWidget {
  final double size;

  const _FourPointSparkleStar({required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _FourPointStarPainter()),
    );
  }
}

class _FourPointStarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final rOuter = size.width * 0.48;
    final rInner = size.width * 0.16;
    final star = Path()
      ..moveTo(c.dx, c.dy - rOuter)
      ..lineTo(c.dx + rInner, c.dy - rInner)
      ..lineTo(c.dx + rOuter, c.dy)
      ..lineTo(c.dx + rInner, c.dy + rInner)
      ..lineTo(c.dx, c.dy + rOuter)
      ..lineTo(c.dx - rInner, c.dy + rInner)
      ..lineTo(c.dx - rOuter, c.dy)
      ..lineTo(c.dx - rInner, c.dy - rInner)
      ..close();
    canvas.drawShadow(star, const Color(0xFFF59E0B), 3, false);
    canvas.drawPath(
      star,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFEF08A), Color(0xFFFACC15), Color(0xFFF59E0B)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Renders the glossy rounded-square offer badge used inside Coupon List cards (Panel 1)
/// and Storefront Phone Preview offer cards (Panel 8).
class OfferListIconBadge extends StatelessWidget {
  final String offerType;
  final double size;

  const OfferListIconBadge({
    super.key,
    required this.offerType,
    this.size = 52,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = offerType.trim().toLowerCase();
    if (normalized == 'percentage' || normalized == 'percent') {
      final innerSize = size * 0.73;
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFEEEBFF),
          borderRadius: BorderRadius.circular(size * 0.30),
        ),
        child: Center(
          child: Container(
            width: innerSize,
            height: innerSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(innerSize * 0.32),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFA855F7), Color(0xFF7C3AED), Color(0xFF5B21B6)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.45),
                width: 1.1,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x407C3AED),
                  blurRadius: 8,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                Icons.percent_rounded,
                size: innerSize * 0.58,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }

    if (normalized == 'free_gift') {
      return Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4DC),
          borderRadius: BorderRadius.circular(size * 0.30),
        ),
        child: Image.asset(
          BannerTemplateCatalog.giftGold3dAsset,
          width: size * 0.76,
          height: size * 0.76,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => OfferTypeGraphic(
            offerType: 'free_gift',
            size: size * 0.76,
          ),
        ),
      );
    }

    final bgTint = switch (normalized) {
      'flat' => const Color(0xFFFFF4E6),
      'bogo' => const Color(0xFFFFEEF0),
      'promotional' => const Color(0xFFECFDF3),
      _ => const Color(0xFFECF6FF),
    };

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.13),
      decoration: BoxDecoration(
        color: bgTint,
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: OfferTypeGraphic(offerType: offerType, size: size * 0.74),
    );
  }
}

/// Cartoon 3D storefront + front yellow discount bag matching the Step 1 illustration.
class OfferCartoonStorefrontGraphic extends StatelessWidget {
  final double height;

  const OfferCartoonStorefrontGraphic({
    super.key,
    this.height = 92,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: height * 1.56,
      height: height,
      child: CustomPaint(painter: _CartoonStorefrontPainter()),
    );
  }
}

class _CartoonStorefrontPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Main Blue Storefront Body
    final shopRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.10, h * 0.34, w * 0.65, h * 0.66),
      topLeft: Radius.circular(w * 0.06),
      topRight: Radius.circular(w * 0.06),
      bottomLeft: Radius.circular(w * 0.04),
      bottomRight: Radius.circular(w * 0.04),
    );
    canvas.drawRRect(
      shopRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF5CA3FF), Color(0xFF2B70F5), Color(0xFF1951D6)],
        ).createShader(shopRect.outerRect),
    );

    // Subtle light bevel inside left wall
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.38, w * 0.61, h * 0.05),
        Radius.circular(w * 0.02),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );

    // 2. Ice-Blue Display Window on Left
    final winRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.17, h * 0.56, w * 0.27, h * 0.29),
      Radius.circular(w * 0.045),
    );
    canvas.drawRRect(
      winRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFA1D4FF), Color(0xFF5DA9FF)],
        ).createShader(winRect.outerRect),
    );
    // Crisp top-left glass reflection glint
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.21, h * 0.57)
        ..lineTo(w * 0.31, h * 0.57)
        ..lineTo(w * 0.20, h * 0.77)
        ..lineTo(w * 0.18, h * 0.72)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.32),
    );

    // 3. Arched Royal-Blue Entrance Doorway
    final doorRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.49, h * 0.57, w * 0.18, h * 0.43),
      topLeft: Radius.circular(w * 0.055),
      topRight: Radius.circular(w * 0.055),
    );
    canvas.drawRRect(
      doorRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E4CC4), Color(0xFF143596)],
        ).createShader(doorRect.outerRect),
    );

    // 4. Awning Shadow Band on Wall
    canvas.drawRect(
      Rect.fromLTWH(w * 0.10, h * 0.38, w * 0.65, h * 0.11),
      Paint()..color = const Color(0xFF0F2D8A).withValues(alpha: 0.25),
    );

    // 5. Scalloped Red & Cream-White Cartoon Awning
    const stripeCount = 7;
    final topLeftX = w * 0.09;
    final topRightX = w * 0.76;
    final botLeftX = w * 0.02;
    final botRightX = w * 0.83;
    final topY = h * 0.12;
    final midY = h * 0.34;
    final scallopRadius = (botRightX - botLeftX) / (stripeCount * 2);

    // Rounded awning back-cap rim behind scallops
    for (int i = 0; i < stripeCount; i++) {
      final isRed = i.isEven;
      final t0 = i / stripeCount;
      final t1 = (i + 1) / stripeCount;

      final xTop0 = topLeftX + (topRightX - topLeftX) * t0;
      final xTop1 = topLeftX + (topRightX - topLeftX) * t1;
      final xBot0 = botLeftX + (botRightX - botLeftX) * t0;
      final xBot1 = botLeftX + (botRightX - botLeftX) * t1;

      final stripe = Path()
        ..moveTo(xTop0, topY)
        ..lineTo(xTop1, topY)
        ..lineTo(xBot1, midY)
        ..arcToPoint(
          Offset(xBot0, midY),
          radius: Radius.circular(scallopRadius),
          clockwise: true,
        )
        ..close();

      canvas.drawShadow(stripe, const Color(0xFF0F172A), 2.5, false);

      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isRed
              ? const [Color(0xFFFF4B5C), Color(0xFFDC2626)]
              : const [Color(0xFFFFFFFF), Color(0xFFE7EEF8)],
        ).createShader(Rect.fromLTWH(xBot0, topY, xBot1 - xBot0, midY - topY + scallopRadius));
      canvas.drawPath(stripe, paint);
    }

    // 6. Front-Right Cartoon Golden-Yellow Shopping Bag Overlapping Shop
    final bagLeft = w * 0.57;
    final bagRight = w * 0.93;
    final bagTop = h * 0.38;
    final bagBot = h * 0.99;

    // Soft cast shadow on wall behind bag
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(bagLeft - w * 0.025, bagTop + h * 0.02, bagRight - w * 0.02, bagBot),
        Radius.circular(w * 0.04),
      ),
      Paint()..color = const Color(0xFF0E2B7A).withValues(alpha: 0.28),
    );

    // Coral-pink arched bag handle
    final handleRect = Rect.fromCenter(
      center: Offset((bagLeft + bagRight) * 0.50, bagTop + h * 0.01),
      width: (bagRight - bagLeft) * 0.50,
      height: h * 0.34,
    );
    canvas.drawArc(
      handleRect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.036
        ..strokeCap = StrokeCap.round
        ..shader = const LinearGradient(
          colors: [Color(0xFFFB7185), Color(0xFFE11D48)],
        ).createShader(handleRect),
    );

    // Golden-yellow plump trapezoidal bag body
    final bagPath = Path()
      ..moveTo(bagLeft + w * 0.03, bagTop)
      ..lineTo(bagRight - w * 0.03, bagTop)
      ..lineTo(bagRight, bagBot - h * 0.06)
      ..quadraticBezierTo(bagRight, bagBot, bagRight - w * 0.04, bagBot)
      ..lineTo(bagLeft + w * 0.04, bagBot)
      ..quadraticBezierTo(bagLeft, bagBot, bagLeft, bagBot - h * 0.06)
      ..close();

    canvas.drawShadow(bagPath, const Color(0xFFB45309), 3, false);
    canvas.drawPath(
      bagPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFDE38), Color(0xFFFBBF24), Color(0xFFF59E0B)],
        ).createShader(Rect.fromLTRB(bagLeft, bagTop, bagRight, bagBot)),
    );

    // Top-lip golden bag fold rim
    canvas.drawLine(
      Offset(bagLeft + w * 0.035, bagTop + h * 0.025),
      Offset(bagRight - w * 0.035, bagTop + h * 0.025),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    // Crisp tilted white '%' discount emblem centered on yellow bag
    final bagCx = (bagLeft + bagRight) * 0.50;
    final bagCy = (bagTop + bagBot) * 0.53;
    final emblemSize = w * 0.14;
    final iconPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = w * 0.022
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(bagCx - emblemSize * 0.36, bagCy + emblemSize * 0.36),
      Offset(bagCx + emblemSize * 0.36, bagCy - emblemSize * 0.36),
      iconPaint,
    );
    canvas.drawCircle(
      Offset(bagCx - emblemSize * 0.26, bagCy - emblemSize * 0.26),
      emblemSize * 0.16,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(bagCx + emblemSize * 0.26, bagCy + emblemSize * 0.26),
      emblemSize * 0.16,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Plump cartoon 3D offer-type icons matching Step 1 ("Select Offer Type").
class OfferCartoonTypeIcon extends StatelessWidget {
  final String offerType;
  final double size;

  const OfferCartoonTypeIcon({
    super.key,
    required this.offerType,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CartoonOfferTypePainter(offerType.trim().toLowerCase()),
      ),
    );
  }
}

class _CartoonOfferTypePainter extends CustomPainter {
  final String offerType;

  const _CartoonOfferTypePainter(this.offerType);

  @override
  void paint(Canvas canvas, Size size) {
    switch (offerType) {
      case 'percentage':
      case 'percent':
        _paintPercentSphere(canvas, size);
        break;
      case 'flat':
        _paintFlatCoin(canvas, size);
        break;
      case 'free_gift':
        _paintFreeGift(canvas, size);
        break;
      case 'bogo':
        _paintBogoCart(canvas, size);
        break;
      case 'promotional':
        _paintMegaphone(canvas, size);
        break;
      case 'custom':
      default:
        _paintCustomSliders(canvas, size);
        break;
    }
  }

  void _paintPercentSphere(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.43;

    // Ground soft blue drop shadow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.96), width: r * 1.4, height: r * 0.34),
      Paint()
        ..color = const Color(0xFF1D4ED8).withValues(alpha: 0.20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // 3D glossy blue sphere
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.32, -0.35),
          radius: 0.95,
          colors: [Color(0xFF6BB7FF), Color(0xFF2175FF), Color(0xFF0A48D6)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Top gloss crescent
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.86),
      math.pi * 1.08,
      math.pi * 0.72,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.04
        ..strokeCap = StrokeCap.round,
    );

    // Crisp bold white '%'
    final strokeW = size.width * 0.085;
    final slashPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(c.dx - r * 0.36, c.dy + r * 0.38),
      Offset(c.dx + r * 0.36, c.dy - r * 0.38),
      slashPaint,
    );

    final ringPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW * 0.78;
    canvas.drawCircle(Offset(c.dx - r * 0.32, c.dy - r * 0.28), r * 0.16, ringPaint);
    canvas.drawCircle(Offset(c.dx + r * 0.32, c.dy + r * 0.28), r * 0.16, ringPaint);
  }

  void _paintFlatCoin(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.43;

    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.96), width: r * 1.4, height: r * 0.34),
      Paint()
        ..color = const Color(0xFFEA580C).withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.30, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFFDC3C), Color(0xFFFF9B00), Color(0xFFEA580C)],
          stops: [0.0, 0.58, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    canvas.drawCircle(
      c,
      r * 0.88,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.025,
    );

    // Crisp white ₹ symbol
    final tp = TextPainter(
      text: TextSpan(
        text: '₹',
        style: TextStyle(
          fontSize: size.width * 0.50,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  void _paintFreeGift(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Soft shadow under box
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.50, h * 0.90), width: w * 0.64, height: h * 0.14),
      Paint()
        ..color = const Color(0xFFBE185D).withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // Box Base
    final baseRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.18, h * 0.42, w * 0.64, h * 0.45),
      bottomLeft: Radius.circular(w * 0.09),
      bottomRight: Radius.circular(w * 0.09),
    );
    canvas.drawRRect(
      baseRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF4C7A), Color(0xFFEC2156)],
        ).createShader(baseRect.outerRect),
    );

    // Lid shadow across top of base
    canvas.drawRect(
      Rect.fromLTWH(w * 0.18, h * 0.42, w * 0.64, h * 0.08),
      Paint()..color = const Color(0xFF9F1239).withValues(alpha: 0.22),
    );

    // Box Lid overhanging slightly
    final lidRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.29, w * 0.72, h * 0.17),
      Radius.circular(w * 0.06),
    );
    canvas.drawRRect(
      lidRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFF6D94), Color(0xFFF4285B)],
        ).createShader(lidRect.outerRect),
    );

    // Vertical Golden-Yellow Ribbon Strip
    final ribbonRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.435, h * 0.29, w * 0.13, h * 0.58),
      Radius.circular(w * 0.025),
    );
    canvas.drawRRect(
      ribbonRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFFDE047), Color(0xFFFBBF24), Color(0xFFF59E0B)],
        ).createShader(ribbonRect.outerRect),
    );

    // Cute Two-Loop Cartoon Gold Bow
    final bowPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final leftLoop = Path()
      ..moveTo(w * 0.48, h * 0.28)
      ..cubicTo(w * 0.28, h * 0.29, w * 0.24, h * 0.11, w * 0.40, h * 0.15)
      ..quadraticBezierTo(w * 0.48, h * 0.18, w * 0.49, h * 0.28);
    canvas.drawPath(leftLoop, bowPaint);

    final rightLoop = Path()
      ..moveTo(w * 0.52, h * 0.28)
      ..cubicTo(w * 0.72, h * 0.29, w * 0.76, h * 0.11, w * 0.60, h * 0.15)
      ..quadraticBezierTo(w * 0.52, h * 0.18, w * 0.51, h * 0.28);
    canvas.drawPath(rightLoop, bowPaint);

    // Center knot bead
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * 0.50, h * 0.27), width: w * 0.14, height: h * 0.10),
        Radius.circular(w * 0.05),
      ),
      Paint()..color = const Color(0xFFF59E0B),
    );
  }

  void _paintBogoCart(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final redGradient = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFFF3A4F), Color(0xFFDC1E37), Color(0xFFB91C1C)],
    ).createShader(Rect.fromLTWH(0, 0, w, h));

    // Handle & vertical frame extending from top-left
    final handlePaint = Paint()
      ..shader = redGradient
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final framePath = Path()
      ..moveTo(w * 0.13, h * 0.22)
      ..lineTo(w * 0.26, h * 0.22)
      ..lineTo(w * 0.37, h * 0.72)
      ..lineTo(w * 0.78, h * 0.72);
    canvas.drawPath(framePath, handlePaint);

    // Solid glossy crimson cartoon basket
    final basket = Path()
      ..moveTo(w * 0.29, h * 0.32)
      ..lineTo(w * 0.84, h * 0.32)
      ..quadraticBezierTo(w * 0.88, h * 0.32, w * 0.86, h * 0.38)
      ..lineTo(w * 0.79, h * 0.61)
      ..quadraticBezierTo(w * 0.78, h * 0.65, w * 0.73, h * 0.65)
      ..lineTo(w * 0.37, h * 0.65)
      ..quadraticBezierTo(w * 0.33, h * 0.65, w * 0.32, h * 0.60)
      ..close();

    canvas.drawShadow(basket, const Color(0xFF991B1B), 3.5, false);
    canvas.drawPath(basket, Paint()..shader = redGradient);

    // Top gloss highlight along basket lip
    canvas.drawLine(
      Offset(w * 0.33, h * 0.35),
      Offset(w * 0.82, h * 0.35),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.28)
        ..strokeWidth = w * 0.025
        ..strokeCap = StrokeCap.round,
    );

    // Two chunky 3D cartoon wheels
    for (final cx in [w * 0.43, w * 0.74]) {
      final center = Offset(cx, h * 0.82);
      canvas.drawCircle(center, w * 0.078, Paint()..color = const Color(0xFFDC1E37));
      canvas.drawCircle(center, w * 0.032, Paint()..color = const Color(0xFFFFD6DC));
    }

    // Bold crisp white '+' inside the red cart basket
    final plusCx = w * 0.585;
    final plusCy = h * 0.485;
    final plusArm = w * 0.095;
    final plusPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = w * 0.068
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(plusCx - plusArm, plusCy),
      Offset(plusCx + plusArm, plusCy),
      plusPaint,
    );
    canvas.drawLine(
      Offset(plusCx, plusCy - plusArm),
      Offset(plusCx, plusCy + plusArm),
      plusPaint,
    );
  }

  void _paintMegaphone(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.save();
    canvas.translate(w * 0.50, h * 0.50);
    canvas.rotate(-0.42);
    canvas.translate(-w * 0.50, -h * 0.50);

    // Bottom yellow grip handle
    final grip = Path()
      ..moveTo(w * 0.36, h * 0.58)
      ..lineTo(w * 0.45, h * 0.83)
      ..quadraticBezierTo(w * 0.36, h * 0.87, w * 0.31, h * 0.82)
      ..lineTo(w * 0.24, h * 0.57)
      ..close();
    canvas.drawPath(
      grip,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFBBF24), Color(0xFFD97706)],
        ).createShader(Rect.fromLTWH(w * 0.22, h * 0.55, w * 0.26, h * 0.32)),
    );

    // Mouth back cap
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.19, h * 0.47), width: w * 0.14, height: h * 0.18),
      Paint()..color = const Color(0xFFF59E0B),
    );

    // Flared Megaphone Cone Body
    final cone = Path()
      ..moveTo(w * 0.19, h * 0.37)
      ..quadraticBezierTo(w * 0.48, h * 0.34, w * 0.72, h * 0.19)
      ..lineTo(w * 0.72, h * 0.75)
      ..quadraticBezierTo(w * 0.48, h * 0.60, w * 0.19, h * 0.57)
      ..close();
    canvas.drawShadow(cone, const Color(0xFFB45309), 3.5, false);
    canvas.drawPath(
      cone,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE548), Color(0xFFFFAE00), Color(0xFFEA580C)],
        ).createShader(Rect.fromLTWH(w * 0.18, h * 0.19, w * 0.55, h * 0.56)),
    );

    // Specular highlight along top cone edge
    canvas.drawLine(
      Offset(w * 0.26, h * 0.38),
      Offset(w * 0.64, h * 0.25),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..strokeWidth = w * 0.03
        ..strokeCap = StrokeCap.round,
    );

    // Flared bell oval mouth & warm amber depth
    final mouthRect = Rect.fromCenter(
      center: Offset(w * 0.72, h * 0.47),
      width: w * 0.19,
      height: h * 0.56,
    );
    canvas.drawOval(
      mouthRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFB45309), Color(0xFFF59E0B)],
        ).createShader(mouthRect),
    );
    canvas.drawOval(
      mouthRect,
      Paint()
        ..color = const Color(0xFFFFD426)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045,
    );

    canvas.restore();
  }

  void _paintCustomSliders(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    void paintTrack(double yFraction, List<Color> trackColors, double knobXFraction) {
      final cy = h * yFraction;
      final trackH = h * 0.14;
      final trackRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * 0.50, cy), width: w * 0.76, height: trackH),
        Radius.circular(trackH / 2),
      );

      canvas.drawRRect(
        trackRect,
        Paint()
          ..shader = LinearGradient(colors: trackColors).createShader(trackRect.outerRect),
      );

      // Glossy 3D spherical blue knob
      final knobC = Offset(w * knobXFraction, cy);
      final knobR = h * 0.145;
      canvas.drawCircle(
        Offset(knobC.dx, knobC.dy + 2),
        knobR,
        Paint()
          ..color = const Color(0xFF1D4ED8).withValues(alpha: 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawCircle(
        knobC,
        knobR,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.35),
            radius: 0.9,
            colors: [Color(0xFF7CC2FF), Color(0xFF1C6FF5), Color(0xFF0A43BE)],
          ).createShader(Rect.fromCircle(center: knobC, radius: knobR)),
      );
    }

    paintTrack(
      0.34,
      const [Color(0xFFFACC15), Color(0xFFF59E0B)],
      0.58,
    );
    paintTrack(
      0.66,
      const [Color(0xFF34D399), Color(0xFF16A34A)],
      0.37,
    );
  }

  @override
  bool shouldRepaint(covariant _CartoonOfferTypePainter oldDelegate) =>
      oldDelegate.offerType != offerType;
}

/// Renders a live rich promotional banner card with real food cutouts or uploaded photo.
class BannerArtworkCard extends StatelessWidget {
  final StorefrontBanner banner;
  final double height;
  final double borderRadius;
  final bool compact;
  final VoidCallback? onTap;
  final Widget? overlayAction;

  const BannerArtworkCard({
    super.key,
    required this.banner,
    this.height = 104,
    this.borderRadius = 16,
    this.compact = false,
    this.onTap,
    this.overlayAction,
  });

  @override
  Widget build(BuildContext context) {
    final preset = BannerTemplateCatalog.byId(banner.templateId);
    final startColor = banner.gradientStartHex != null
        ? Color(banner.gradientStartHex!)
        : (banner.templateId == 'blank'
            ? Color(banner.accentColorHex)
            : preset.gradientStart);
    final endColor = banner.gradientEndHex != null
        ? Color(banner.gradientEndHex!)
        : (banner.templateId == 'blank'
            ? Color.lerp(Color(banner.accentColorHex), Colors.black, 0.25)!
            : preset.gradientEnd);

    final rawImage = banner.imageUrl.trim();
    final isAssetCutout = rawImage.startsWith('assets/');
    final isRemoteOrLocal = rawImage.isNotEmpty && !isAssetCutout;
    final hasCustomArtworkOnly =
        banner.templateId == 'blank' &&
        isRemoteOrLocal &&
        banner.headline.trim().isEmpty &&
        (banner.discountText ?? '').trim().isEmpty &&
        banner.subtitle.trim().isEmpty;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(borderRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: SizedBox(
          height: height.isFinite ? height : null,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final resolvedHeight = height.isFinite
                  ? height
                  : (constraints.hasBoundedHeight
                      ? constraints.maxHeight
                      : 104.0);
              final resolvedWidth = constraints.hasBoundedWidth
                  ? constraints.maxWidth
                  : 280.0;
              final cutoutWidth =
                  (resolvedHeight * (compact ? 0.88 : 0.98))
                      .clamp(44.0, resolvedWidth * 0.45);

              return Container(
                height: resolvedHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(borderRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [startColor, endColor],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: startColor.withValues(alpha: 0.20),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(borderRadius),
                  child: Stack(
                    children: [
                      // Bottom soft luminous wave hill matching reference cards
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: resolvedHeight * 0.36,
                        child: CustomPaint(painter: _BannerWavePainter()),
                      ),

                      // Subtle decorative ambient glows
                      Positioned(
                        right: -16,
                        top: -16,
                        child: Container(
                          width: resolvedHeight * 0.85,
                          height: resolvedHeight * 0.85,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                      ),

                      // Full-bleed uploaded photo + scrim if custom remote/file URL
                      if (isRemoteOrLocal) ...[
                        Positioned.fill(
                          child: _buildPhotoImage(rawImage, startColor),
                        ),
                        if (!hasCustomArtworkOnly)
                          Positioned.fill(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.78),
                                    Colors.black.withValues(alpha: 0.42),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.0, 0.55, 1.0],
                                ),
                              ),
                            ),
                          ),
                      ],

                      // Real studio food/3D PNG cutout anchored neatly on right side
                      if (isAssetCutout)
                        Positioned(
                          right: compact ? 4 : 8,
                          top: compact ? 4 : 6,
                          bottom: compact ? 4 : 6,
                          width: cutoutWidth,
                          child: Image.asset(
                            rawImage,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),

                      // Crisp left-aligned promotional typography
                      if (!hasCustomArtworkOnly)
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              compact ? 10 : 14,
                              compact ? 7 : 10,
                              isAssetCutout ? (cutoutWidth + 4) : 16,
                              compact ? 7 : 10,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    banner.headline.trim().isNotEmpty
                                        ? banner.headline.trim()
                                        : 'Special Offer',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: compact ? 11.5 : 14.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                      height: 1.12,
                                      letterSpacing: -0.2,
                                      shadows: const [
                                        Shadow(
                                          color: Color(0x40000000),
                                          blurRadius: 4,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if ((banner.discountText ?? '')
                                    .trim()
                                    .isNotEmpty) ...[
                                  SizedBox(height: compact ? 4 : 5),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compact ? 6.5 : 9,
                                      vertical: compact ? 2 : 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: preset.pillBg,
                                      borderRadius: BorderRadius.circular(20),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x22000000),
                                          blurRadius: 4,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      banner.discountText!.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: compact ? 8.5 : 10,
                                        fontWeight: FontWeight.w900,
                                        color: preset.pillText,
                                      ),
                                    ),
                                  ),
                                ],
                                if (!compact &&
                                    banner.subtitle.trim().isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    banner.subtitle.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(alpha: 0.92),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                      ?overlayAction,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoImage(String url, Color fallbackColor) {
    return BannerResolvedImage(
      imageUrl: url,
      fallback: ColoredBox(color: fallbackColor),
      fit: BoxFit.cover,
    );
  }
}

/// Shared image resolver supporting base64 data URIs, local files, asset paths, and network URLs.
class BannerResolvedImage extends StatelessWidget {
  final String imageUrl;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;

  const BannerResolvedImage({
    super.key,
    required this.imageUrl,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return fallback;

    if (trimmed.startsWith('data:image')) {
      final commaIdx = trimmed.indexOf(',');
      if (commaIdx != -1) {
        try {
          final bytes = base64Decode(trimmed.substring(commaIdx + 1));
          return Image.memory(
            bytes,
            width: width,
            height: height,
            fit: fit,
            alignment: alignment,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallback,
          );
        } catch (_) {
          return fallback;
        }
      }
    }

    if (trimmed.startsWith('assets/')) {
      return Image.asset(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    final resolved = ApiEndpoints.resolveMediaUrl(trimmed);
    if (!kIsWeb &&
        (resolved.startsWith('/') ||
            resolved.startsWith('/storage/') ||
            resolved.startsWith('/data/') ||
            RegExp(r'^[A-Za-z]:[\\/]').hasMatch(resolved)) &&
        !resolved.startsWith('/uploads/')) {
      return Image.file(
        File(resolved),
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return Image.network(
      resolved,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _BannerWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.65)
      ..quadraticBezierTo(
        size.width * 0.35,
        size.height * 0.15,
        size.width * 0.68,
        size.height * 0.55,
      )
      ..quadraticBezierTo(
        size.width * 0.85,
        size.height * 0.72,
        size.width,
        size.height * 0.35,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 3-Step clean circular stepper header matching Panels 2, 3, 4, 6, 7, 8.
class CouponWizardStepper extends StatelessWidget {
  final int currentStep; // 0, 1, 2
  final List<String> labels;

  const CouponWizardStepper({
    super.key,
    required this.currentStep,
    required this.labels,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 15, left: 4, right: 4),
                  decoration: BoxDecoration(
                    color: i <= currentStep
                        ? OfferUiTokens.primaryBlue
                        : const Color(0xFFD5E0EF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            _buildNode(i),
          ],
        ],
      ),
    );
  }

  Widget _buildNode(int index) {
    final isDone = index < currentStep;
    final isActive = index == currentStep;
    const primary = OfferUiTokens.primaryBlue;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 21,
          height: 21,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (isDone || isActive) ? primary : const Color(0xFFC5D0E0),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.28),
                      blurRadius: 7,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: isDone
                ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
                : Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          labels[index],
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            color: isActive || isDone
                ? OfferUiTokens.inkDark
                : const Color(0xFF94A3B8),
          ),
        ),
      ],
    );
  }
}

/// Reusable status badge pill (`Active`, `Scheduled`, `Expired`, `Paused`).
class OfferStatusPill extends StatelessWidget {
  final String label;
  final Color textColor;
  final Color bgColor;
  final Color borderColor;

  const OfferStatusPill({
    super.key,
    required this.label,
    required this.textColor,
    required this.bgColor,
    required this.borderColor,
  });

  factory OfferStatusPill.fromCoupon(CouponLifecycleStatus status) {
    switch (status) {
      case CouponLifecycleStatus.active:
        return const OfferStatusPill(
          label: 'Active',
          textColor: Color(0xFF15803D),
          bgColor: Color(0xFFDCFCE7),
          borderColor: Color(0xFFBBF7D0),
        );
      case CouponLifecycleStatus.scheduled:
        return const OfferStatusPill(
          label: 'Scheduled',
          textColor: Color(0xFFB45309),
          bgColor: Color(0xFFFEF3C7),
          borderColor: Color(0xFFFDE68A),
        );
      case CouponLifecycleStatus.expired:
        return const OfferStatusPill(
          label: 'Expired',
          textColor: Color(0xFFDC2626),
          bgColor: Color(0xFFFEE2E2),
          borderColor: Color(0xFFFECACA),
        );
      case CouponLifecycleStatus.paused:
        return const OfferStatusPill(
          label: 'Paused',
          textColor: Color(0xFF475569),
          bgColor: Color(0xFFF1F5F9),
          borderColor: Color(0xFFE2E8F0),
        );
    }
  }

  factory OfferStatusPill.fromBanner(BannerLifecycleStatus status) {
    switch (status) {
      case BannerLifecycleStatus.active:
        return const OfferStatusPill(
          label: 'Active',
          textColor: Color(0xFF15803D),
          bgColor: Color(0xFFDCFCE7),
          borderColor: Color(0xFFBBF7D0),
        );
      case BannerLifecycleStatus.scheduled:
        return const OfferStatusPill(
          label: 'Scheduled',
          textColor: Color(0xFFB45309),
          bgColor: Color(0xFFFEF3C7),
          borderColor: Color(0xFFFDE68A),
        );
      case BannerLifecycleStatus.expired:
        return const OfferStatusPill(
          label: 'Expired',
          textColor: Color(0xFF475569),
          bgColor: Color(0xFFEAEEF6),
          borderColor: Color(0xFFD8E0EC),
        );
      case BannerLifecycleStatus.draft:
        return const OfferStatusPill(
          label: 'Draft',
          textColor: Color(0xFF475569),
          bgColor: Color(0xFFF1F5F9),
          borderColor: Color(0xFFE2E8F0),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: textColor,
        ),
      ),
    );
  }
}

/// Top Banner vs In Offers visual selection card matching Panel 4 exactly.
class OfferDisplayPositionCard extends StatelessWidget {
  final bool selected;
  final String title;
  final bool isTopBanner;
  final VoidCallback onTap;

  const OfferDisplayPositionCard({
    super.key,
    required this.selected,
    required this.title,
    required this.isTopBanner,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const primary = OfferUiTokens.primaryBlue;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF4F8FF) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? primary : OfferUiTokens.pillBorder,
            width: selected ? 1.6 : 1.0,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A0F172A),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            // Graphic preview matching Panel 4
            Container(
              height: 62,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFF6F8FC),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0xFFE6EDF7)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: isTopBanner
                    ? const _TopBannerMountainGraphic()
                    : const _InOffersSkeletonGraphic(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? primary : const Color(0xFFB5C3D6),
                      width: 1.8,
                    ),
                  ),
                  child: selected
                      ? Center(
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: OfferUiTokens.inkDark,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBannerMountainGraphic extends StatelessWidget {
  const _TopBannerMountainGraphic();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          flex: 6,
          child: Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
              ),
            ),
            child: CustomPaint(painter: _MountainBannerPainter()),
          ),
        ),
        Expanded(
          flex: 4,
          child: Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 3.5,
                  width: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFF7FA6EE),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 3,
                  width: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFB8CEFA),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MountainBannerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Blue-white mountain peak left
    final blueMountain = Path()
      ..moveTo(size.width * 0.24, size.height)
      ..lineTo(size.width * 0.45, size.height * 0.30)
      ..lineTo(size.width * 0.66, size.height)
      ..close();
    canvas.drawPath(
      blueMountain,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF93C5FD), Color(0xFF2563EB)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // Golden-orange mountain peak right
    final goldMountain = Path()
      ..moveTo(size.width * 0.48, size.height)
      ..lineTo(size.width * 0.72, size.height * 0.22)
      ..lineTo(size.width * 0.94, size.height)
      ..close();
    canvas.drawPath(
      goldMountain,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // Sparkle star top-left
    final c = Offset(size.width * 0.24, size.height * 0.34);
    final star = Path()
      ..moveTo(c.dx, c.dy - 4)
      ..lineTo(c.dx + 1.4, c.dy - 1.4)
      ..lineTo(c.dx + 4, c.dy)
      ..lineTo(c.dx + 1.4, c.dy + 1.4)
      ..lineTo(c.dx, c.dy + 4)
      ..lineTo(c.dx - 1.4, c.dy + 1.4)
      ..lineTo(c.dx - 4, c.dy)
      ..lineTo(c.dx - 1.4, c.dy - 1.4)
      ..close();
    canvas.drawPath(star, Paint()..color = const Color(0xFFE0E7FF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _InOffersSkeletonGraphic extends StatelessWidget {
  const _InOffersSkeletonGraphic();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _skeletonRow(isCircle: false),
          _skeletonRow(isCircle: true),
        ],
      ),
    );
  }

  Widget _skeletonRow({required bool isCircle}) {
    return Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: const Color(0xFF93C5FD),
            shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: isCircle ? null : BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 3.5,
                width: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFF6096F7),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 3.5),
              Container(
                height: 3,
                width: 58,
                decoration: BoxDecoration(
                  color: const Color(0xFFBFDBFE),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Realistic mobile Business Profile mockup preview for Step 3 of Create Banner (Panel 8).
class StorefrontPhonePreviewMockup extends StatelessWidget {
  final String businessName;
  final StorefrontBanner banner;
  final List<CouponModel> offers;

  const StorefrontPhonePreviewMockup({
    super.key,
    required this.businessName,
    required this.banner,
    required this.offers,
  });

  @override
  Widget build(BuildContext context) {
    final visibleOffers = offers
        .where((c) => c.showInProfile && !c.isExpired && c.isActive)
        .take(2)
        .toList();

    final displayOffers = visibleOffers.isNotEmpty
        ? visibleOffers
        : const [
            CouponModel(
              id: 'sample_1',
              code: 'SAVE20',
              title: '20% OFF up to ₹200',
              description: 'On orders above ₹1,000',
              discountType: 'percentage',
              discountValue: 20,
              maxDiscountAmount: 200,
            ),
            CouponModel(
              id: 'sample_2',
              code: 'GIFT210',
              title: '10% OFF up to ₹210',
              description: 'On selected items',
              discountType: 'free_gift',
              discountValue: 10,
              maxDiscountAmount: 210,
            ),
          ];

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Flexible(
          flex: 0,
          child: Padding(
            padding: EdgeInsets.only(bottom: 72),
            child: OfferBurstStrokes(size: 22),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 274),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: const Color(0xFF1E293B), width: 6),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x280F172A),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(23),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Phone Status Bar + Notch
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(14, 7, 14, 5),
                    child: Row(
                      children: [
                        const Text(
                          '9:41',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: OfferUiTokens.inkDark,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 52,
                          height: 12,
                          decoration: BoxDecoration(
                            color: OfferUiTokens.inkDark,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.signal_cellular_alt_rounded,
                          size: 11,
                          color: OfferUiTokens.inkDark,
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.wifi_rounded,
                          size: 11,
                          color: OfferUiTokens.inkDark,
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.battery_full_rounded,
                          size: 12,
                          color: OfferUiTokens.inkDark,
                        ),
                      ],
                    ),
                  ),

                  // Store Profile Header matching Panel 8
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFE2E8F0),
                              width: 1.2,
                            ),
                          ),
                          child: const Icon(
                            Icons.storefront_outlined,
                            size: 17,
                            color: Color(0xFFFACC15),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                businessName.trim().isNotEmpty
                                    ? businessName.trim()
                                    : 'Your Business',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                  color: OfferUiTokens.inkDark,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                height: 3.5,
                                width: 88,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                height: 3.5,
                                width: 58,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEDF2F7),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Body Content
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BannerArtworkCard(
                          banner: banner,
                          height: 86,
                          borderRadius: 13,
                          compact: false,
                        ),
                        const SizedBox(height: 10),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Offers for you',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: OfferUiTokens.inkDark,
                              ),
                            ),
                            Text(
                              'See All',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: OfferUiTokens.primaryBlue,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            for (int i = 0; i < displayOffers.length; i++) ...[
                              if (i > 0) const SizedBox(width: 7),
                              Expanded(
                                child: _PreviewOfferTile(coupon: displayOffers[i]),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        const Flexible(
          flex: 0,
          child: Padding(
            padding: EdgeInsets.only(bottom: 72),
            child: OfferBurstStrokes(flipRight: true, size: 22),
          ),
        ),
      ],
    );
  }
}

class _PreviewOfferTile extends StatelessWidget {
  final CouponModel coupon;
  const _PreviewOfferTile({required this.coupon});

  @override
  Widget build(BuildContext context) {
    final bgColor = coupon.isFreeGift
        ? const Color(0xFFFFF6EB)
        : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFEDF2FA), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          OfferListIconBadge(offerType: coupon.discountType, size: 32),
          const SizedBox(height: 5),
          Text(
            coupon.title.isNotEmpty ? coupon.title : coupon.formattedDiscount,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: OfferUiTokens.inkDark,
              height: 1.18,
            ),
          ),
        ],
      ),
    );
  }
}
