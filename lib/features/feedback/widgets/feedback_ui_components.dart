import 'package:flutter/material.dart';
import '../../../core/widgets/pos_screen_top_header.dart' show SmoothBrandLogoWidget;
import 'package:flutter/services.dart';
import '../models/feedback_models.dart';

class FeedbackTheme {
  static const Color pageTop = Color(0xFFEDF4FC);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF6FAFF);
  static const Color cardBorder = Color(0xFFDCE6F3);

  static const Color sunkenSurface = Color(0xFFF8FBFF);
  static const Color fieldBorder = Color(0xFFCDE0F5);
  static const Color divider = Color(0xFFE2EAF4);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF5D6B82);
  static const Color inkMuted = Color(0xFF8392A7);

  static const Color cobalt = Color(0xFF156EF5);
  static const Color cobaltStart = Color(0xFF2889FF);
  static const Color cobaltEnd = Color(0xFF0A66FF);
  static const Color cobaltSoft = Color(0xFFEAF2FF);
  static const Color cobaltBorder = Color(0xFF9AC5FF);

  static const Color emerald = Color(0xFF16A34A);
  static const Color emeraldSoft = Color(0xFFEAFBF0);
  static const Color emeraldBorder = Color(0xFFBBF7D0);

  static const Color amber = Color(0xFFD97706);
  static const Color amberSoft = Color(0xFFFFF4E3);

  static const Color violet = Color(0xFF6366F1);
  static const Color violetSoft = Color(0xFFEEECFF);

  static const Color rose = Color(0xFFE11D48);
  static const Color roseSoft = Color(0xFFFFEDF1);

  static const Color teal = Color(0xFF0284C7);
  static const Color tealSoft = Color(0xFFE3F4FF);

  static const List<BoxShadow> cardShadows = [
    BoxShadow(
      color: Color(0x28B8CBE4),
      blurRadius: 16,
      offset: Offset(0, 7),
    ),
    BoxShadow(
      color: Color(0xF5FFFFFF),
      blurRadius: 12,
      offset: Offset(-3, -3),
    ),
  ];

  static const List<BoxShadow> controlShadows = [
    BoxShadow(
      color: Color(0x20B4C7E0),
      blurRadius: 10,
      offset: Offset(0, 4),
    ),
    BoxShadow(
      color: Color(0xF5FFFFFF),
      blurRadius: 8,
      offset: Offset(-2, -2),
    ),
  ];

  static ThemeData lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      brightness: Brightness.light,
      scaffoldBackgroundColor: pageTop,
      canvasColor: cardTop,
      colorScheme: base.colorScheme.copyWith(
        brightness: Brightness.light,
        primary: cobalt,
        onPrimary: Colors.white,
        surface: cardTop,
        onSurface: ink,
        outline: cardBorder,
      ),
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    );
  }
}

class FeedbackScaffold extends StatelessWidget {
  final Widget header;
  final Widget body;
  final Widget? footer;
  final double maxWidth;

  const FeedbackScaffold({
    super.key,
    required this.header,
    required this.body,
    this.footer,
    this.maxWidth = 620,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: FeedbackTheme.pageBottom,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: FeedbackTheme.lightTheme(),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: FeedbackTheme.pageTop,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  FeedbackTheme.pageTop,
                  FeedbackTheme.pageMid,
                  FeedbackTheme.pageBottom,
                ],
              ),
            ),
            child: SafeArea(
              bottom: footer == null,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    children: [
                      header,
                      Expanded(child: body),
                      ?footer,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FeedbackTopBar extends StatelessWidget {
  final String title;
  final IconData? leadingIcon;
  final Widget? leadingWidget;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool showBack;
  final bool centerTitle;

  const FeedbackTopBar({
    super.key,
    required this.title,
    this.leadingIcon,
    this.leadingWidget,
    this.onBack,
    this.trailing,
    this.showBack = true,
    this.centerTitle = false,
  });

  Widget? _buildTitleIcon() {
    if (leadingWidget != null) return leadingWidget!;
    if (leadingIcon == null) return null;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: FeedbackTheme.cobaltSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: FeedbackTheme.cobaltBorder),
      ),
      child: Icon(leadingIcon, color: FeedbackTheme.cobalt, size: 17),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titleIcon = _buildTitleIcon();
    final titleContent = Row(
      mainAxisSize: centerTitle ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (titleIcon != null) ...[
          titleIcon,
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: FeedbackTheme.ink,
              letterSpacing: -0.3,
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Row(
        children: [
          if (showBack) ...[
            InkWell(
              onTap: onBack ?? () => Navigator.maybePop(context),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: FeedbackTheme.cardBorder),
                  boxShadow: FeedbackTheme.controlShadows,
                ),
                child: const Icon(
                  Icons.arrow_back_rounded,
                  color: FeedbackTheme.ink,
                  size: 19,
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: centerTitle ? Center(child: titleContent) : titleContent,
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else if (centerTitle && showBack) ...[
            const SizedBox(width: 50),
          ],
        ],
      ),
    );
  }
}

class FeedbackCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? borderColor;
  final List<Color>? gradientColors;
  final double borderRadius;

  const FeedbackCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderColor,
    this.gradientColors,
    this.borderRadius = 24,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin ?? const EdgeInsets.only(bottom: 12),
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors ??
              const [FeedbackTheme.cardTop, FeedbackTheme.cardBottom],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? FeedbackTheme.cardBorder,
          width: 1.2,
        ),
        boxShadow: FeedbackTheme.cardShadows,
      ),
      child: child,
    );
  }
}

class FeedbackPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool trailingIcon;
  final bool loading;
  final VoidCallback? onTap;
  final bool warmAccent;

  const FeedbackPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.trailingIcon = false,
    this.loading = false,
    this.onTap,
    this.warmAccent = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !loading;
    return Container(
      width: double.infinity,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: enabled
              ? (warmAccent
                  ? const [Color(0xFFFF8A00), Color(0xFFF04400)]
                  : const [FeedbackTheme.cobaltStart, FeedbackTheme.cobaltEnd])
              : (warmAccent
                  ? const [Color(0xFFFFB45E), Color(0xFFFF8A52)]
                  : const [Color(0xFF93C5FD), Color(0xFF60A5FA)]),
        ),
        boxShadow: enabled
            ? (warmAccent
                ? const [
                    BoxShadow(
                      color: Color(0x33F04400),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ]
                : const [
                BoxShadow(
                  color: Color(0x3D0A66FF),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ])
            : null,
      ),
      child: ElevatedButton(
        onPressed: enabled ? onTap : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null && !trailingIcon) ...[
                    Icon(icon, color: Colors.white, size: 18),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (icon != null && trailingIcon) ...[
                    const SizedBox(width: 7),
                    Icon(icon, color: Colors.white, size: 18),
                  ],
                ],
              ),
      ),
    );
  }
}

class FeedbackInputField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final IconData? prefixIcon;
  final String? prefixText;
  final TextInputType? keyboardType;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;

  const FeedbackInputField({
    super.key,
    required this.controller,
    required this.hintText,
    this.prefixIcon,
    this.prefixText,
    this.keyboardType,
    this.maxLines = 1,
    this.onChanged,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    Widget? prefixWidget;
    if (prefixText != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 2, right: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 34,
              child: Center(
                child: Text(
                  prefixText!,
                  style: const TextStyle(
                    color: FeedbackTheme.cobalt,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            Container(width: 1, height: 20, color: FeedbackTheme.divider),
          ],
        ),
      );
    } else if (prefixIcon != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 2, right: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 34,
              child: Icon(
                prefixIcon,
                color: FeedbackTheme.inkSecondary,
                size: 17,
              ),
            ),
            Container(width: 1, height: 20, color: FeedbackTheme.divider),
          ],
        ),
      );
    }

    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: const TextStyle(
        color: FeedbackTheme.ink,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: FeedbackTheme.sunkenSurface,
        hintText: hintText,
        hintStyle: const TextStyle(
          color: FeedbackTheme.inkMuted,
          fontSize: 12.8,
          fontWeight: FontWeight.w500,
        ),
        prefixIcon: prefixWidget,
        prefixIconConstraints: prefixWidget != null
            ? const BoxConstraints(minWidth: 42, minHeight: 42)
            : null,
        suffixIcon: suffix,
        contentPadding: EdgeInsets.symmetric(
          horizontal: prefixWidget != null ? 10 : 13,
          vertical: maxLines > 1 ? 11 : 12,
        ),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: FeedbackTheme.fieldBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: FeedbackTheme.fieldBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: FeedbackTheme.cobalt, width: 1.5),
        ),
      ),
    );
  }
}

/// Shared 4-Step Progress Stepper matching Design -> Settings -> Review -> Preview
class FeedbackWizardStepper extends StatelessWidget {
  final int activeStep; // 0..3
  final ValueChanged<int>? onStepTap;

  const FeedbackWizardStepper({
    super.key,
    required this.activeStep,
    this.onStepTap,
  });

  static const _labels = ['Design', 'Settings', 'Review', 'Preview'];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: List.generate(_labels.length * 2 - 1, (rawIdx) {
          if (rawIdx.isOdd) {
            final leftStep = rawIdx ~/ 2;
            final completed = leftStep < activeStep;
            return Expanded(
              child: Container(
                height: 2.5,
                margin: const EdgeInsets.only(bottom: 18),
                color: completed
                    ? FeedbackTheme.emerald
                    : const Color(0xFFD5E1F0),
              ),
            );
          }
          final idx = rawIdx ~/ 2;
          final isDone = idx < activeStep;
          final isCurrent = idx == activeStep;
          return GestureDetector(
            onTap: onStepTap != null ? () => onStepTap!(idx) : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: isDone
                        ? FeedbackTheme.emerald
                        : (isCurrent ? FeedbackTheme.cobalt : Colors.white),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDone
                          ? FeedbackTheme.emerald
                          : (isCurrent
                              ? FeedbackTheme.cobalt
                              : const Color(0xFFCBD5E1)),
                      width: 1.6,
                    ),
                    boxShadow: isCurrent
                        ? const [
                            BoxShadow(
                              color: Color(0x330A66FF),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: isDone
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 15,
                          )
                        : Text(
                            '${idx + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isCurrent
                                  ? Colors.white
                                  : FeedbackTheme.inkSecondary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _labels[idx],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isCurrent || isDone
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: isCurrent
                        ? FeedbackTheme.cobalt
                        : (isDone
                            ? FeedbackTheme.ink
                            : FeedbackTheme.inkSecondary),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

/// Authentic 4-color Google 'G' vector mark matching Screens 1, 6, 7, 11.
class GoogleGLogo extends StatelessWidget {
  final double size;
  const GoogleGLogo({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _GoogleGLogoPainter(),
    );
  }
}

class _GoogleGLogoPainter extends CustomPainter {
  const _GoogleGLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.42;
    final stroke = size.width * 0.20;
    final rect = Rect.fromCircle(center: c, radius: r);

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top-right/top-left
    canvas.drawArc(rect, -2.55, 1.85, false, arcPaint(const Color(0xFFEA4335)));
    // Yellow left
    canvas.drawArc(rect, 2.35, 1.45, false, arcPaint(const Color(0xFFFBBC05)));
    // Green bottom
    canvas.drawArc(rect, 0.72, 1.72, false, arcPaint(const Color(0xFF34A853)));
    // Blue bottom-right arc
    canvas.drawArc(rect, -0.18, 0.96, false, arcPaint(const Color(0xFF4285F4)));

    // Blue crossbar
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          c.dx - size.width * 0.02,
          c.dy - stroke * 0.45,
          r + stroke * 0.48,
          stroke * 0.9,
        ),
        const Radius.circular(2),
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Official green WhatsApp badge vector icon matching Screens 1, 5, 7.
class WhatsAppLogoBadge extends StatelessWidget {
  final double size;
  const WhatsAppLogoBadge({super.key, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _WhatsAppLogoPainter(),
    );
  }
}

class _WhatsAppLogoPainter extends CustomPainter {
  const _WhatsAppLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = Offset(s * 0.5, s * 0.48);
    final radius = s * 0.44;
    final bgPaint = Paint()..color = const Color(0xFF25D366);
    canvas.drawCircle(center, radius, bgPaint);

    final tail = Path()
      ..moveTo(s * 0.19, s * 0.74)
      ..lineTo(s * 0.11, s * 0.93)
      ..lineTo(s * 0.34, s * 0.86)
      ..close();
    canvas.drawPath(tail, bgPaint);

    // Crisp phone handset inside bubble
    final phone = Path()
      ..moveTo(s * 0.37, s * 0.31)
      ..quadraticBezierTo(s * 0.34, s * 0.34, s * 0.34, s * 0.40)
      ..quadraticBezierTo(s * 0.37, s * 0.56, s * 0.54, s * 0.65)
      ..quadraticBezierTo(s * 0.62, s * 0.67, s * 0.66, s * 0.62)
      ..lineTo(s * 0.69, s * 0.57)
      ..lineTo(s * 0.60, s * 0.52)
      ..lineTo(s * 0.56, s * 0.56)
      ..quadraticBezierTo(s * 0.48, s * 0.52, s * 0.44, s * 0.44)
      ..lineTo(s * 0.48, s * 0.40)
      ..lineTo(s * 0.43, s * 0.31)
      ..close();
    canvas.drawPath(phone, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Sleek Chef-Hat + Store crest square badge matching Screen 2 & Screen 7.
class ChefCrestLogo extends StatelessWidget {
  final String logoUrl;
  final String storeName;
  final double size;

  const ChefCrestLogo({
    super.key,
    this.logoUrl = '',
    this.storeName = 'Apna POSS',
    this.size = 46,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(logoUrl.isNotEmpty ? 2 : 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: FeedbackTheme.cardBorder, width: 1),
        boxShadow: FeedbackTheme.controlShadows,
      ),
      child: logoUrl.trim().isNotEmpty
          ? SmoothBrandLogoWidget(size: size - 4, logoPath: logoUrl, companyName: storeName)
          : _fallbackCrest(),
    );
  }

  Widget _fallbackCrest() {
    if (size < 42) {
      return Center(
        child: CustomPaint(
          size: Size(size * 0.54, size * 0.46),
          painter: const _ChefHatPainter(),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CustomPaint(
            size: Size(size * 0.54, size * 0.42),
            painter: const _ChefHatPainter(),
          ),
          const SizedBox(height: 1),
          SizedBox(
            width: size - 12,
            child: Text(
              storeName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (size * 0.145).clamp(6.5, 9.5),
                fontWeight: FontWeight.w800,
                color: const Color(0xFF111827),
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChefHatPainter extends CustomPainter {
  final Color color;
  const _ChefHatPainter({this.color = const Color(0xFF1E293B)});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    final hat = Path()
      ..moveTo(w * 0.22, h * 0.68)
      ..lineTo(w * 0.22, h * 0.50)
      ..cubicTo(w * 0.04, h * 0.44, w * 0.08, h * 0.16, w * 0.30, h * 0.20)
      ..cubicTo(w * 0.38, h * 0.02, w * 0.62, h * 0.02, w * 0.70, h * 0.20)
      ..cubicTo(w * 0.92, h * 0.16, w * 0.96, h * 0.44, w * 0.78, h * 0.50)
      ..lineTo(w * 0.78, h * 0.68)
      ..close();
    canvas.drawPath(hat, p);
    canvas.drawLine(Offset(w * 0.24, h * 0.58), Offset(w * 0.76, h * 0.58), p);

    // Subtle crossed fork/whisk stems below hat
    canvas.drawLine(Offset(w * 0.30, h * 0.80), Offset(w * 0.70, h * 0.95), p);
    canvas.drawLine(Offset(w * 0.70, h * 0.80), Offset(w * 0.30, h * 0.95), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Reusable 'Share Your Experience' graphic banner matching Screens 2 & 7.
class FeedbackShareExperienceBanner extends StatelessWidget {
  final FeedbackCampaignModel campaign;
  final String storeName;
  final double height;
  final bool showEditBadge;
  final bool compactMode;
  final bool warmFoodPalette;
  final BorderRadius? borderRadius;

  const FeedbackShareExperienceBanner({
    super.key,
    required this.campaign,
    this.storeName = 'Pizza Da Dabha',
    this.height = 96,
    this.showEditBadge = false,
    this.compactMode = false,
    this.warmFoodPalette = false,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final headline = campaign.bannerHeadline.trim().isNotEmpty
        ? campaign.bannerHeadline.trim()
        : 'Share Your Experience with Us!';
    final hasCustomBanner = campaign.bannerUrl.trim().isNotEmpty;
    final showRichLayout = height >= 120;
    final double captionHeight = warmFoodPalette ? (compactMode ? 82 : 98) : 0;
    final defaultPhoto = Image.asset(
      'assets/images/feedback_banner_burger.jpg',
      fit: BoxFit.cover,
      alignment: Alignment.centerRight,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: borderRadius ?? BorderRadius.circular(24),
        color: warmFoodPalette ? Colors.white : const Color(0xFF0B2242),
        boxShadow: warmFoodPalette ? null : const [
          BoxShadow(
            color: Color(0x280A49B8),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: captionHeight),
            child: hasCustomBanner
                ? Image.network(
                    campaign.bannerUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => defaultPhoto,
                  )
                : defaultPhoto,
          ),

          if (!warmFoodPalette)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: const [0.0, 0.56, 1.0],
                colors: [
                  const Color(0xF5081B38),
                  campaign.themeColorHex.toUpperCase() == '#0A66FF'
                          ? const Color(0xDC0A56D6)
                          : campaign.themeColor.withValues(alpha: 0.84),
                  Colors.transparent,
                ],
              ),
            ),
          ),

          if (warmFoodPalette)
            Positioned(
              left: 14,
              right: 14,
              bottom: 0,
              height: captionHeight,
              child: Row(
                children: [
                      Container(
                        width: 66,
                        height: 66,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFFFCF84), width: 2),
                        ),
                        child: campaign.logoUrl.trim().isEmpty
                            ? Center(child: CustomPaint(
                                size: const Size(36, 32),
                                painter: const _ChefHatPainter(color: Color(0xFF48251D)),
                              ))
                            : SmoothBrandLogoWidget(
                                size: 56, logoPath: campaign.logoUrl, companyName: storeName,
                              ),
                      ),
                      const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: Text(storeName, maxLines: compactMode ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: compactMode ? FeedbackTheme.ink : const Color(0xFFAB390E),
                              fontSize: compactMode ? 20 : 14, fontWeight: FontWeight.w800)),
                        ),
                        if (!compactMode) ...[
                          const SizedBox(height: 3),
                          Flexible(
                            flex: 2,
                            child: Text(headline, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: FeedbackTheme.ink, fontSize: 20,
                                fontWeight: FontWeight.w900, height: 1.1, letterSpacing: -.5)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 15,
              vertical: compactMode || height < 108 ? 6 : 12,
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 68,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Clean transparent restaurant emblem row
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (campaign.logoUrl.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: SmoothBrandLogoWidget(
                                    size: 36,
                                    logoPath: campaign.logoUrl,
                                    companyName: storeName,
                                  ),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(right: 7),
                                  child: CustomPaint(
                                    size: Size(
                                      compactMode ? 28 : 22,
                                      compactMode ? 24 : 19,
                                    ),
                                    painter: const _ChefHatPainter(
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      storeName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: compactMode ? 17 : 13.0,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.2,
                                        shadows: const [
                                          Shadow(
                                            color: Color(0x66000000),
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.only(top: 2),
                                      height: 2,
                                      width: compactMode ? 44 : 34,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFACC15),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (!compactMode) ...[
                            SizedBox(height: showRichLayout ? 7 : 3),
                            Text(
                              headline,
                              maxLines: showRichLayout ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: showRichLayout ? 16.5 : 12.5,
                                height: 1.15,
                                letterSpacing: -0.2,
                                shadows: const [
                                  Shadow(color: Color(0x66000000), blurRadius: 4),
                                ],
                              ),
                            ),
                          ],
                          if (!compactMode && showRichLayout) ...[
                            const SizedBox(height: 4),
                            const Text(
                              'Your feedback helps us serve you better',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(0xFFDBEAFE),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          SizedBox(height: showRichLayout ? 5 : 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(
                              5,
                              (_) => const Padding(
                                padding: EdgeInsets.only(right: 2),
                                child: Icon(
                                  Icons.star_rounded,
                                  color: Color(0xFFFACC15),
                                  size: 13.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Expanded(flex: 32, child: SizedBox.shrink()),
              ],
            ),
          ),

          if (showEditBadge)
            Positioned(
              right: 7,
              top: 7,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: FeedbackTheme.controlShadows,
                ),
                child: const Icon(
                  Icons.edit_rounded,
                  size: 13,
                  color: FeedbackTheme.ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Glossy illustrated reward badge matching Screens 1, 4 & 6.
class FeedbackRewardArtBadge extends StatelessWidget {
  final String rewardType; // 'percentage' | 'flat_discount' | 'free_gift' | 'bogo'
  final double size;

  const FeedbackRewardArtBadge({
    super.key,
    required this.rewardType,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    switch (rewardType) {
      case 'percentage':
        return Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x330284C7),
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Text(
              '%',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.54,
                height: 1.0,
              ),
            ),
          ),
        );
      case 'flat_discount':
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.30),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFA78BFA), Color(0xFF6366F1)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x336366F1),
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Text(
              '₹',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.54,
                height: 1.0,
              ),
            ),
          ),
        );
      case 'free_gift':
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFEDD5), Color(0xFFFED7AA)],
            ),
          ),
          child: Icon(
            Icons.card_giftcard_rounded,
            color: const Color(0xFFEA580C),
            size: size * 0.62,
          ),
        );
      case 'bogo':
      default:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFE4E6), Color(0xFFFECDD3)],
            ),
          ),
          child: Transform.rotate(
            angle: -0.22,
            child: Icon(
              Icons.local_offer_rounded,
              color: const Color(0xFFE11D48),
              size: size * 0.58,
            ),
          ),
        );
    }
  }
}

/// Rainbow multi-color wheel swatch matching the rightmost Theme Color dot on Screen 2.
class FeedbackRainbowWheelSwatch extends StatelessWidget {
  final double size;
  final bool selected;
  final VoidCallback onTap;

  const FeedbackRainbowWheelSwatch({
    super.key,
    this.size = 34,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const SweepGradient(
            colors: [
              Color(0xFFEF4444),
              Color(0xFFF59E0B),
              Color(0xFF10B981),
              Color(0xFF06B6D4),
              Color(0xFF3B82F6),
              Color(0xFFA855F7),
              Color(0xFFEF4444),
            ],
          ),
          border: Border.all(
            color: selected ? FeedbackTheme.ink : Colors.white,
            width: selected ? 2.5 : 2,
          ),
          boxShadow: FeedbackTheme.controlShadows,
        ),
        child: selected
            ? const Icon(Icons.check_rounded, color: Colors.white, size: 17)
            : Center(
                child: Container(
                  width: size * 0.34,
                  height: size * 0.34,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
      ),
    );
  }
}

/// Light-theme WhatsApp UTILITY message preview matching Screen 7 & exact Meta template.
class WhatsAppUtilityFeedbackPreview extends StatelessWidget {
  final FeedbackCampaignModel campaign;
  final String storeName;
  final String customerName;
  final String currencySymbol;
  final VoidCallback? onShareFeedbackTap;

  const WhatsAppUtilityFeedbackPreview({
    super.key,
    required this.campaign,
    this.storeName = 'Pizza Da Dabha',
    this.customerName = 'Rahul',
    this.currencySymbol = '₹',
    this.onShareFeedbackTap,
  });

  @override
  Widget build(BuildContext context) {
    final benefitText =
        campaign.buildRewardSummaryText(currency: currencySymbol);
    final senderHeader = campaign.headerName.trim().isNotEmpty
        ? campaign.headerName
        : 'Apna POSS';
    final googleBonusText = campaign.googleBonusEnabled
        ? FeedbackCampaignModel.formatSingleReward(
            enabled: true,
            rewardType: campaign.googleBonusRewardType,
            value: campaign.googleBonusDiscountValue,
            giftName: campaign.googleBonusGiftName,
            currency: currencySymbol,
          )
        : '';

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFEBE4DA),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: FeedbackTheme.cardBorder, width: 1.2),
        boxShadow: FeedbackTheme.cardShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean WhatsApp Official Business Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: const BoxDecoration(
              color: Color(0xFF075E54),
              borderRadius: BorderRadius.vertical(top: Radius.circular(21)),
            ),
            child: Row(
              children: [
                ChefCrestLogo(
                  logoUrl: campaign.logoUrl,
                  storeName: senderHeader,
                  size: 34,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          senderHeader,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.verified_rounded,
                        color: Color(0xFF4ADE80),
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Chat Wallpaper Canvas + Crisp White Bubble (Light Mode like Screen 7)
          Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(21),
                  ),
                  child: CustomPaint(
                    painter: const _WhatsAppDoodlePainter(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Rich "Share Your Experience" Food + Crest Banner inside WhatsApp card
                      FeedbackShareExperienceBanner(
                        campaign: campaign,
                        storeName: storeName,
                        height: 92,
                      ),

                      // Exact Meta UTILITY template copy with bright dark ink & highlighted reward
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 12, 6, 12),
                        child: RichText(
                          text: TextSpan(
                            style: const TextStyle(
                              color: Color(0xFF1F2937),
                              fontSize: 13.2,
                              height: 1.42,
                            ),
                            children: [
                              const TextSpan(text: 'Hi '),
                              TextSpan(
                                text: customerName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const TextSpan(text: ',\n\nYour recent order with '),
                              TextSpan(
                                text: storeName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const TextSpan(
                                text:
                                    ' has been successfully completed.\n\nYou are eligible for ',
                              ),
                              TextSpan(
                                text: benefitText,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0A66FF),
                                ),
                              ),
                              const TextSpan(
                                text:
                                    ' upon submitting feedback for this order.\n\nPlease use the button below to submit your feedback.\n\nThank you!',
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Primary Blue Rounded Pill CTA Button matching Screen 7
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: onShareFeedbackTap,
                          borderRadius: BorderRadius.circular(22),
                          child: Ink(
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  FeedbackTheme.cobaltStart,
                                  FeedbackTheme.cobaltEnd,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x330A66FF),
                                  blurRadius: 8,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.star_rounded,
                                  color: Color(0xFFFACC15),
                                  size: 18,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Share Feedback',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      if (campaign.googleReviewEnabled) ...[
                        const SizedBox(height: 11),
                        const Divider(height: 1, color: Color(0xFFE5E7EB)),
                        const SizedBox(height: 9),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const GoogleGLogo(size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                googleBonusText.isNotEmpty
                                    ? 'Share your review on Google & get $googleBonusText on your next visit!'
                                    : 'Share your experience with $storeName on Google Reviews!',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 4),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '2:12 pm',
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WhatsAppDoodlePainter extends CustomPainter {
  const _WhatsAppDoodlePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFD6CEC2).withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    const step = 46.0;
    for (double y = 16; y < size.height; y += step) {
      for (double x = 14; x < size.width; x += step) {
        final phase = ((x + y) ~/ step) % 3;
        if (phase == 0) {
          canvas.drawCircle(Offset(x, y), 6, p);
        } else if (phase == 1) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, y), width: 12, height: 10),
              const Radius.circular(3),
            ),
            p,
          );
        } else {
          final tri = Path()
            ..moveTo(x, y - 6)
            ..lineTo(x + 6, y + 5)
            ..lineTo(x - 6, y + 5)
            ..close();
          canvas.drawPath(tri, p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Decorative AI sparkle wand icon for Screen 6.
class FeedbackSparkleAiBadge extends StatelessWidget {
  final double size;
  const FeedbackSparkleAiBadge({super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEDE9FE), Color(0xFFE0E7FF)],
        ),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFFDDD6FE)),
      ),
      child: Icon(
        Icons.auto_fix_high_rounded,
        color: FeedbackTheme.violet,
        size: size * 0.54,
      ),
    );
  }
}

/// Decorative star badge for Google Review Bonus on Screen 6.
class FeedbackGoldStarBadge extends StatelessWidget {
  final double size;
  const FeedbackGoldStarBadge({super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
        ),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFFFCD34D)),
      ),
      child: Icon(
        Icons.stars_rounded,
        color: const Color(0xFFD97706),
        size: size * 0.58,
      ),
    );
  }
}


/// Shared 4-tab bottom nav matching Home | Campaigns | Customers | Feedback
class FeedbackBottomNavBar extends StatelessWidget {
  final VoidCallback onHome;
  final VoidCallback onCampaigns;
  final VoidCallback onCustomers;
  final VoidCallback onFeedback;
  final int activeIndex; // 0=Home, 1=Campaigns, 2=Customers, 3=Feedback

  const FeedbackBottomNavBar({
    super.key,
    required this.onHome,
    required this.onCampaigns,
    required this.onCustomers,
    required this.onFeedback,
    this.activeIndex = 3,
  });

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 4, 12, bottomPad > 0 ? bottomPad + 4 : 10),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0B2545).withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          _item(
            label: 'Home',
            icon: Icons.home_outlined,
            selected: activeIndex == 0,
            onTap: onHome,
          ),
          _item(
            label: 'Campaigns',
            icon: Icons.campaign_outlined,
            selected: activeIndex == 1,
            onTap: onCampaigns,
          ),
          _item(
            label: 'Customers',
            icon: Icons.people_alt_outlined,
            selected: activeIndex == 2,
            onTap: onCustomers,
          ),
          _item(
            label: 'Feedback',
            icon: Icons.rate_review_rounded,
            selected: activeIndex == 3,
            onTap: onFeedback,
          ),
        ],
      ),
    );
  }

  Widget _item({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          height: 50,
          decoration: selected
              ? BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0C86B8), Color(0xFF025E8C)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x30025E8C),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 19,
                color: selected ? Colors.white : const Color(0xFF49617A),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? Colors.white : const Color(0xFF49617A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
