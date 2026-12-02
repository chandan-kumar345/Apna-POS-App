import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/meta_partner_service.dart';

class MetaPartnerChannelScreen extends StatefulWidget {
  final MetaPartnerService? service;
  const MetaPartnerChannelScreen({super.key, this.service});

  @override
  State<MetaPartnerChannelScreen> createState() =>
      _MetaPartnerChannelScreenState();
}

class _MetaPartnerChannelScreenState extends State<MetaPartnerChannelScreen>
    with WidgetsBindingObserver {
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF52657D);
  static const _blue = Color(0xFF0A5CE5);
  static const _metaBlue = Color(0xFF0B66FF);
  static const _emeraldCta = Color(0xFF0A7E46);
  static const _line = Color(0xFFDDE7F4);
  static const _porcelainBgTop = Color(0xFFEAF1FA);
  static const _porcelainBgMid = Color(0xFFF3F8FF);
  static const _porcelainBgBottom = Color(0xFFECF3FC);

  late final MetaPartnerService _service =
      widget.service ?? MetaPartnerService();
  final ScrollController _scrollController = ScrollController();

  MetaPartnerStatus? _status;
  List<MetaChannelItem> _channels = [];
  List<MetaTemplateItem> _templates = [];
  MetaPartnerAnalytics? _analytics;
  String? _error, _notice;
  bool _loading = true, _busy = false;
  int _tab = 0;

  MetaChannelItem? get _primary => _channels
      .where(
        (c) =>
            c.phoneNumberId.isNotEmpty &&
            c.phoneNumberId == _status?.phoneNumberId,
      )
      .firstOrNull;
  bool get _connected => _status?.phoneNumberId.isNotEmpty == true;

  bool _useAndroidDesign(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width < 600 ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  void _scrollToFeedbackBanner() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients && _scrollController.offset > 0) {
        _scrollController.jumpTo(0);
      }
    });
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _service.getStatus(),
        _service.getChannels(),
      ]);
      if (!mounted) return;
      final status = results[0] as MetaPartnerStatus?;
      if (status == null) {
        throw StateError('Could not load the WhatsApp connection.');
      }
      setState(() {
        _status = status;
        _channels = results[1] as List<MetaChannelItem>;
      });
      if (_tab == 1) await _loadTemplates();
      if (_tab == 0 && status.canSend) {
        try {
          final analytics = await _service.getAnalytics();
          if (mounted) setState(() => _analytics = analytics);
        } catch (_) {
          if (mounted) setState(() => _analytics = null);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _status = null;
          _channels = [];
          _analytics = null;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadTemplates() async {
    final templates = await _service.getTemplates();
    if (mounted) setState(() => _templates = templates);
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _notice = success);
      _scrollToFeedbackBanner();
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
        _scrollToFeedbackBanner();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signup() => _run(() async {
    final uri = await _service.startSignup();
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open Meta. Try again from your browser.');
    }
  }, 'Finish signup in Meta, then return here and refresh.');

  BoxDecoration _porcelainCardDecoration({
    Color topColor = Colors.white,
    Color bottomColor = const Color(0xFFF1F6FE),
    Color borderColor = Colors.white,
    Color shadowTint = const Color(0xFF9EB3CE),
    double radius = 24,
    double shadowAlpha = 0.34,
  }) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [topColor, bottomColor],
    ),
    border: Border.all(color: borderColor, width: 1.2),
    boxShadow: [
      const BoxShadow(
        color: Color(0xEAFFFFFF),
        blurRadius: 14,
        offset: Offset(-5, -5),
      ),
      BoxShadow(
        color: shadowTint.withValues(alpha: shadowAlpha),
        blurRadius: 18,
        offset: const Offset(6, 8),
      ),
    ],
  );

  BoxDecoration _porcelainPillDecoration({
    Color topColor = Colors.white,
    Color bottomColor = const Color(0xFFF0F6FE),
    Color borderColor = Colors.white,
    double radius = 999,
    double blur = 12,
  }) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [topColor, bottomColor],
    ),
    border: Border.all(color: borderColor, width: 1.2),
    boxShadow: [
      const BoxShadow(
        color: Color(0xF0FFFFFF),
        blurRadius: 10,
        offset: Offset(-3, -3),
      ),
      BoxShadow(
        color: const Color(0xFF9EB3CE).withValues(alpha: 0.32),
        blurRadius: blur,
        offset: const Offset(4, 5),
      ),
    ],
  );

  ThemeData _pageTheme(BuildContext context, {bool androidStyle = false}) {
    final family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final ctaPrimary = androidStyle ? _emeraldCta : _blue;
    final accentPrimary = androidStyle ? _metaBlue : _blue;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accentPrimary,
          brightness: Brightness.light,
          surface: Colors.white,
        ).copyWith(
          primary: accentPrimary,
          onPrimary: Colors.white,
          onSurface: _ink,
          onSurfaceVariant: _muted,
          outline: const Color(0xFFB8C4D5),
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(androidStyle ? 28 : 12),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: family,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: _ink, displayColor: _ink),
      iconTheme: const IconThemeData(color: _ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ctaPrimary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE9EEF5),
          disabledForegroundColor: const Color(0xFF475569),
          minimumSize: Size(48, androidStyle ? 54 : 48),
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: androidStyle ? 15 : 14,
          ),
          textStyle: TextStyle(
            fontFamily: family,
            fontSize: androidStyle ? 15.5 : 14,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accentPrimary,
          disabledForegroundColor: const Color(0xFF475569),
          minimumSize: const Size(48, 46),
          side: const BorderSide(color: Color(0xFFBDCEE8)),
          textStyle: TextStyle(
            fontFamily: family,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentPrimary,
          disabledForegroundColor: const Color(0xFF475569),
          textStyle: TextStyle(
            fontFamily: family,
            fontSize: 14,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: TextStyle(
          fontFamily: family,
          color: _ink,
          fontSize: 21,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          fontFamily: family,
          color: _ink,
          fontSize: 15,
          height: 1.5,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF4F7FB),
        labelStyle: TextStyle(
          fontFamily: family,
          color: const Color(0xFF465873),
          fontSize: 15,
        ),
        hintStyle: TextStyle(fontFamily: family, color: _muted, fontSize: 15),
        errorStyle: TextStyle(
          fontFamily: family,
          color: const Color(0xFFB42335),
          fontSize: 14,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFBDCADB)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accentPrimary, width: 1.5),
        ),
      ),
    );
  }

  String _statusLabel(MetaPartnerStatus status) => switch (status.partnerStatus) {
    'ACTIVE' => 'Connected',
    'SETUP_REQUIRED' => 'Finish setup',
    'RECONNECT_REQUIRED' => 'Reconnect required',
    'CHECK_FAILED' => 'Could not verify connection',
    _ => 'Not connected',
  };

  bool _useDockedAndroidCta(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16.0;
    return _useAndroidDesign(context) &&
        _status != null &&
        _tab == 0 &&
        size.height >= 540 &&
        textScale < 1.8;
  }

  @override
  Widget build(BuildContext context) {
    final isAndroidUi = _useAndroidDesign(context);
    final useDockedCta = _useDockedAndroidCta(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16.0;

    final scaledTitle = MediaQuery.textScalerOf(context).scale(18);
    return Theme(
      data: _pageTheme(context, androidStyle: isAndroidUi),
      child: Scaffold(
        backgroundColor: isAndroidUi
            ? _porcelainBgTop
            : const Color(0xFFF1F5FB),
        appBar: AppBar(
          toolbarHeight: scaledTitle > 24 ? scaledTitle * 2.8 + 24 : 60,
          backgroundColor: isAndroidUi ? _porcelainBgTop : _porcelainBgMid,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          automaticallyImplyLeading: false,
          leadingWidth: 66,
          centerTitle: true,
          leading: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Center(
              child: _porcelainIconCircle(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ),
          title: Container(
            width: double.infinity,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: _porcelainPillDecoration(radius: 26),
            child: const Text(
              'WhatsApp Business',
              maxLines: 2,
              softWrap: true,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _ink,
                fontSize: 17,
                height: 1.15,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: _porcelainIconCircle(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Refresh connection',
                  onPressed: _loading || _busy ? null : _load,
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: useDockedCta
            ? _buildAndroidBottomCtaBar(_status!)
            : null,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_porcelainBgTop, _porcelainBgMid, _porcelainBgBottom],
              stops: [0.0, 0.45, 1.0],
            ),
          ),
          child: RefreshIndicator(
            onRefresh: _load,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isAndroidUi ? 620 : 840,
                ),
                child: ListView(
                  controller: _scrollController,
                  padding: EdgeInsets.symmetric(
                    horizontal: width < 360 ? 14 : (width < 600 ? 16 : 28),
                    vertical: isAndroidUi ? 10 : 24,
                  ),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (isAndroidUi)
                      _buildAndroidHero(width: width, textScale: textScale)
                    else
                      ..._buildDesktopHeader(),
                    if (_busy || _loading)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: LinearProgressIndicator(minHeight: 3),
                      ),
                    if (_error != null) _message(_error!, error: true),
                    if (_notice != null) _message(_notice!),
                    if (isAndroidUi) ...[
                      if (_status != null)
                        _buildAndroidStatusBanner(
                          _status!,
                          _statusLabel(_status!),
                          _status!.canSend,
                        ),
                      const SizedBox(height: 12),
                      _buildAndroidTabs(),
                    ] else ...[
                      const SizedBox(height: 4),
                      _buildDesktopTabs(),
                    ],
                    const SizedBox(height: 14),
                    if (_status != null) ...[
                      if (_tab == 0)
                        ...(isAndroidUi
                            ? _androidConnection(
                                width: width,
                                includeInlineCta: !useDockedCta,
                              )
                            : _connection()),
                      if (_tab == 1) _templateList(),
                      if (_tab == 2) _profile(),
                    ] else if (!_loading)
                      _unavailableCard(),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDesktopHeader() => [
    const Text(
      'Connect with your customers',
      style: TextStyle(
        color: _ink,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        height: 1.2,
        letterSpacing: -0.4,
      ),
    ),
    const SizedBox(height: 8),
    const Text(
      'Manage WhatsApp chats, orders and receipts.',
      style: TextStyle(color: _muted, height: 1.5, fontSize: 15),
    ),
    const SizedBox(height: 20),
  ];

  Widget _porcelainIconCircle({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) => Container(
    width: 42,
    height: 42,
    decoration: _porcelainPillDecoration(radius: 999, blur: 10),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
      icon: Icon(
        icon,
        size: 20,
        color: onPressed == null ? const Color(0xFF94A3B8) : _ink,
      ),
    ),
  );

  Widget _buildAndroidHero({
    required double width,
    required double textScale,
  }) {
    final showBadgeIllustration = width >= 330 && textScale < 1.5;
    final artSize = width >= 375 ? 110.0 : 94.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: _porcelainPillDecoration(radius: 999, blur: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 13,
                      child: CustomPaint(
                        painter: _MetaInfinityPainter(color: _metaBlue),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Flexible(
                      child: Text(
                        'Meta',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: _porcelainPillDecoration(radius: 999, blur: 10),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_user_rounded,
                      size: 14,
                      color: Color(0xFF1264F2),
                    ),
                    SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Business Partner',
                        style: TextStyle(
                          color: Color(0xFF1E293B),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'Meta Partner',
                      style: TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        letterSpacing: -0.6,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Connect your WhatsApp Business API and run campaigns, send bulk messages and automate customer engagement.',
                      style: TextStyle(
                        color: Color(0xFF4B5E78),
                        fontSize: 12.5,
                        height: 1.32,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (showBadgeIllustration) ...[
                const SizedBox(width: 8),
                _MetaWhatsAppHeroGraphic(size: artSize),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAndroidStatusBanner(
    MetaPartnerStatus status,
    String label,
    bool ready,
  ) {
    final isIssue =
        status.partnerStatus == 'RECONNECT_REQUIRED' ||
        status.partnerStatus == 'CHECK_FAILED';
    final isPendingSetup = status.partnerStatus == 'SETUP_REQUIRED';

    final Color topTint = isIssue
        ? const Color(0xFFFFF8F8)
        : (isPendingSetup
              ? const Color(0xFFFFFCF5)
              : (ready ? const Color(0xFFF6FEFA) : Colors.white));
    final Color bottomTint = isIssue
        ? const Color(0xFFFCEEEF)
        : (isPendingSetup
              ? const Color(0xFFFBF3E4)
              : (ready ? const Color(0xFFE9FBF1) : const Color(0xFFF0F5FC)));
    final Color borderTint = isIssue
        ? const Color(0xFFF7D6DA)
        : (isPendingSetup
              ? const Color(0xFFF5DFC0)
              : (ready ? const Color(0xFFD5F6E3) : Colors.white));
    final Color shadowTint = isIssue
        ? const Color(0xFFD47C84)
        : (isPendingSetup
              ? const Color(0xFFD1A46A)
              : (ready ? const Color(0xFF6FB992) : const Color(0xFF9EB3CE)));

    final Color pillBg = isIssue
        ? const Color(0xFFFCE2E5)
        : (isPendingSetup
              ? const Color(0xFFFEF0D4)
              : (ready ? const Color(0xFFD5FAE3) : const Color(0xFFEAF0F7)));
    final Color dotColor = isIssue
        ? const Color(0xFFDC2626)
        : (isPendingSetup
              ? const Color(0xFFD97706)
              : (ready ? const Color(0xFF16A34A) : const Color(0xFF64748B)));
    final Color statusTextColor = isIssue
        ? const Color(0xFF9F1239)
        : (isPendingSetup
              ? const Color(0xFF92400E)
              : (ready ? const Color(0xFF14532D) : const Color(0xFF334155)));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: _busy ? null : _load,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: _porcelainCardDecoration(
            topColor: topTint,
            bottomColor: bottomTint,
            borderColor: borderTint,
            shadowTint: shadowTint,
            radius: 22,
            shadowAlpha: 0.28,
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF36EC7A), Color(0xFF0FA949)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.72),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF16A34A).withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Image.asset(
                    'assets/images/whatsapp_logo.png',
                    fit: BoxFit.contain,
                    frameBuilder: (context, child, frame, syncLoaded) =>
                        (syncLoaded || frame != null)
                        ? child
                        : const Icon(
                            Icons.chat_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.chat_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 44,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF94A3B8).withValues(alpha: 0.04),
                      const Color(0xFF94A3B8).withValues(alpha: 0.28),
                      const Color(0xFF94A3B8).withValues(alpha: 0.04),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WhatsApp API Status',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: dotColor.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: dotColor,
                              boxShadow: [
                                BoxShadow(
                                  color: dotColor.withValues(alpha: 0.45),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              label,
                              style: TextStyle(
                                color: statusTextColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (status.phoneNumber.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        status.verifiedName.isNotEmpty
                            ? '${status.phoneNumber} · ${status.verifiedName}'
                            : status.phoneNumber,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (ready)
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF28D16C), Color(0xFF119F4C)],
                    ),
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF16A34A).withValues(alpha: 0.34),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                )
              else
                Container(
                  width: 34,
                  height: 34,
                  decoration: _porcelainPillDecoration(radius: 999, blur: 8),
                  child: const Icon(
                    Icons.chevron_right_rounded,
                    color: _ink,
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAndroidTabs() {
    const items = [
      (label: 'Connection', icon: Icons.link_rounded, flex: 10),
      (label: 'Templates', icon: Icons.layers_outlined, flex: 10),
      (label: 'Business profile', icon: Icons.person_outline_rounded, flex: 13),
    ];
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: _porcelainPillDecoration(
        topColor: const Color(0xFFF6F9FE),
        bottomColor: const Color(0xFFEAF1FB),
        borderColor: Colors.white,
        radius: 999,
        blur: 14,
      ),
      child: Row(
        children: [
          for (int i = 0; i < items.length; i++)
            Expanded(
              flex: items[i].flex,
              child: GestureDetector(
                onTap: _busy ? null : () => _selectTab(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 8,
                  ),
                  decoration: _tab == i
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF288CFF), Color(0xFF0A5EE6)],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.45),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0A5EE6)
                                  .withValues(alpha: 0.36),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        )
                      : BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: Colors.transparent,
                        ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          items[i].icon,
                          size: 16,
                          color: _tab == i ? Colors.white : _muted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          items[i].label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          style: TextStyle(
                            color: _tab == i
                                ? Colors.white
                                : const Color(0xFF1E293B),
                            fontWeight: _tab == i
                                ? FontWeight.w700
                                : FontWeight.w600,
                            fontSize: 12.5,
                          ),
                        ),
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

  Widget _buildDesktopTabs() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final entry in [
        'Connection',
        'Templates',
        'Business profile',
      ].asMap().entries)
        ChoiceChip(
          label: Text(entry.value),
          selected: _tab == entry.key,
          showCheckmark: false,
          selectedColor: const Color(0xFFE6EFFF),
          side: BorderSide(
            color: _tab == entry.key ? const Color(0xFFB7D0FF) : _line,
          ),
          labelStyle: TextStyle(
            color: _tab == entry.key ? _blue : _muted,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
          onSelected: _busy ? null : (_) => _selectTab(entry.key),
        ),
    ],
  );

  Future<void> _selectTab(int index) async {
    setState(() {
      _tab = index;
      _error = null;
    });
    if (_tab == 1 && _status != null) {
      try {
        await _loadTemplates();
      } catch (error) {
        if (mounted) {
          setState(() => _error = error.toString());
        }
      }
    }
  }

  Widget _buildAndroidBottomCtaBar(MetaPartnerStatus status) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xF5EFF5FD), Color(0xFFEAF1FB)],
      ),
      border: Border(
        top: BorderSide(color: Colors.white.withValues(alpha: 0.85), width: 1.2),
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x149EB3CE),
          blurRadius: 16,
          offset: Offset(0, -5),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _androidPrimaryMetaButton(),
                if (status.canSend) ...[
                  const SizedBox(height: 10),
                  _androidSecondaryTestButton(),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _androidSecondaryTestButton() => DecoratedBox(
    decoration: _porcelainPillDecoration(
      topColor: Colors.white,
      bottomColor: const Color(0xFFF1F6FE),
      borderColor: Colors.white,
      radius: 999,
      blur: 14,
    ),
    child: SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _testMessage,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF0A5EE6),
          backgroundColor: Colors.transparent,
          side: BorderSide.none,
          minimumSize: const Size(48, 52),
          shape: const StadiumBorder(),
        ),
        icon: const Icon(
          Icons.send_outlined,
          size: 19,
          color: Color(0xFF0A5EE6),
        ),
        label: const Text(
          'Test Connection',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );

  Widget _androidPrimaryMetaButton() => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      gradient: LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: _busy
            ? const [Color(0xFFE9EEF5), Color(0xFFE9EEF5)]
            : const [Color(0xFF21C469), Color(0xFF098548)],
      ),
      border: Border.all(
        color: _busy
            ? const Color(0xFFD5DFEC)
            : Colors.white.withValues(alpha: 0.42),
        width: 1.2,
      ),
      boxShadow: _busy
          ? null
          : [
              const BoxShadow(
                color: Color(0x99FFFFFF),
                blurRadius: 10,
                offset: Offset(-3, -3),
              ),
              BoxShadow(
                color: const Color(0xFF0A8548).withValues(alpha: 0.34),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
    ),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _busy ? null : _signup,
        style: FilledButton.styleFrom(
          backgroundColor: _busy ? null : Colors.transparent,
          shadowColor: Colors.transparent,
          minimumSize: const Size(48, 54),
          shape: const StadiumBorder(),
        ),
        icon: SizedBox(
          width: 24,
          height: 15,
          child: CustomPaint(
            painter: _MetaInfinityPainter(
              color: _busy ? const Color(0xFF475569) : Colors.white,
            ),
          ),
        ),
        label: Text(
          _connected ? 'Reconnect with Meta' : 'Connect with Meta',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );

  List<Widget> _androidConnection({
    required double width,
    required bool includeInlineCta,
  }) {
    final status = _status!;
    final ready = status.canSend;
    final checklistCount = [
      _connected && status.metaPartnerVerified,
      status.pinRegistered,
      status.webhookSubscribed,
    ].where((complete) => complete).length;

    final benefitsSection = <Widget>[
      const Text(
        'Why Connect with Meta?',
        style: TextStyle(
          color: _ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 8),
      _benefitCard(
        icon: Icons.verified_user_outlined,
        title: 'Official & Secure',
        subtitle: "Use Meta's official WhatsApp Business API.",
      ),
      const SizedBox(height: 7),
      _benefitCard(
        icon: Icons.bolt_rounded,
        title: 'Better Reach',
        subtitle: 'Send bulk & automated messages to customers.',
      ),
      const SizedBox(height: 7),
      _benefitCard(
        icon: Icons.bar_chart_rounded,
        title: 'Business Growth',
        subtitle: 'Run promotions, offers and get higher engagement.',
      ),
    ];

    return [
      if (status.healthMessage.isNotEmpty) ...[
        _message(status.healthMessage, error: true),
      ],
      if (!_connected && !status.signupAvailable && _error == null)
        _serverConfigNotice(status),
      if (!_connected) ...[
        ...benefitsSection,
        const SizedBox(height: 14),
        _setupChecklistCard(status, checklistCount),
      ] else ...[
        _setupChecklistCard(status, checklistCount),
        if (_analytics != null && ready) ...[
          const SizedBox(height: 14),
          _analyticsCard(),
        ],
        const SizedBox(height: 14),
        ...benefitsSection,
      ],
      if (includeInlineCta) ...[
        const SizedBox(height: 14),
        _androidPrimaryMetaButton(),
        if (ready) ...[
          const SizedBox(height: 8),
          _androidSecondaryTestButton(),
        ],
      ],
      const SizedBox(height: 10),
      _advancedConnectionSection(),
    ];
  }

  Widget _benefitCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: _porcelainCardDecoration(radius: 18, shadowAlpha: 0.24),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: _porcelainCardDecoration(
            topColor: const Color(0xFFF3F7FF),
            bottomColor: const Color(0xFFE7EFFD),
            radius: 12,
            shadowAlpha: 0.20,
          ),
          child: Icon(icon, color: const Color(0xFF1D64F2), size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFF4B5E78),
                  fontSize: 12.5,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _serverConfigNotice(MetaPartnerStatus status) {
    final missing = status.missingSignupConfig.isEmpty
        ? 'META_APP_SECRET & META_PUBLIC_BASE_URL'
        : status.missingSignupConfig.join(' & ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: _porcelainCardDecoration(
        topColor: const Color(0xFFFFFDF7),
        bottomColor: const Color(0xFFFBF3E4),
        borderColor: const Color(0xFFF5DFC0),
        shadowTint: const Color(0xFFD1A46A),
        radius: 16,
        shadowAlpha: 0.22,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFFB45309),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Server setup needed for 1-click Meta login: configure $missing on the backend, or expand Advanced connection below to link existing Cloud API IDs.',
              style: const TextStyle(
                color: Color(0xFF78350F),
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unavailableCard() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Connection unavailable',
          style: TextStyle(color: _ink, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Check your connection and try again.',
          style: TextStyle(color: _muted),
        ),
        TextButton(onPressed: _load, child: const Text('Retry')),
      ],
    ),
  );

  Widget _connectionCard(MetaPartnerStatus status, String label, bool ready) =>
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF1FF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: _blue,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Business number',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 18,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (ready)
                  const Icon(
                    Icons.check_circle,
                    color: Color(0xFF087B57),
                    size: 24,
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              status.phoneNumber.isEmpty
                  ? 'Add your WhatsApp number'
                  : status.phoneNumber,
              style: TextStyle(
                color: _ink,
                fontSize: status.phoneNumber.isEmpty ? 20 : 25,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              status.verifiedName.isEmpty
                  ? 'Use the number your customers know.'
                  : status.verifiedName,
              style: const TextStyle(
                color: Color(0xFF475A74),
                fontSize: 15,
                height: 1.4,
              ),
            ),
            if (status.healthMessage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _message(status.healthMessage, error: true),
              ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _signup,
                icon: Icon(
                  _connected ? Icons.link_rounded : Icons.add_rounded,
                  size: 20,
                ),
                label: Text(
                  _connected ? 'Reconnect with Meta' : 'Connect with Meta',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            if (ready) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _testMessage,
                  icon: const Icon(Icons.send_outlined, size: 18),
                  label: const Text('Test connection'),
                ),
              ),
            ],
          ],
        ),
      );

  List<Widget> _connection() {
    final status = _status!;
    final ready = status.canSend;
    final label = _statusLabel(status);
    final checklistCount = [
      _connected && status.metaPartnerVerified,
      status.pinRegistered,
      status.webhookSubscribed,
    ].where((complete) => complete).length;

    return [
      _connectionCard(status, label, ready),
      const SizedBox(height: 16),
      _setupChecklistCard(status, checklistCount),
      if (_analytics != null && ready) ...[
        const SizedBox(height: 16),
        _analyticsCard(),
      ],
      const SizedBox(height: 14),
      _advancedConnectionSection(),
    ];
  }

  Widget _setupChecklistCard(MetaPartnerStatus status, int completeCount) {
    final steps = [
      (
        number: 1,
        title: 'Connect your Meta account',
        detail: 'Choose your business and WhatsApp number.',
        done: _connected && status.metaPartnerVerified,
        action: 'Connect',
        callback: _signup as VoidCallback?,
      ),
      (
        number: 2,
        title: 'Register your number',
        detail: 'Secure your number with a six-digit PIN.',
        done: status.pinRegistered,
        action: 'Register',
        callback: _primary == null ? null : _register,
      ),
      (
        number: 3,
        title: 'Enable incoming messages',
        detail: 'Receive customer chats and delivery updates.',
        done: status.webhookSubscribed,
        action: 'Enable',
        callback: _primary == null
            ? null
            : () => _run(() async {
                if (!await _service.subscribeWebhook(
                  channelId: _primary!.channelId,
                )) {
                  throw StateError('Could not enable incoming messages.');
                }
              }, 'Incoming messages enabled.'),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _porcelainCardDecoration(radius: 26, shadowAlpha: 0.30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: _porcelainCardDecoration(
                  topColor: const Color(0xFFF3F8FF),
                  bottomColor: const Color(0xFFE7EFFD),
                  radius: 14,
                  shadowAlpha: 0.24,
                ),
                child: const Icon(
                  Icons.assignment_outlined,
                  color: _metaBlue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Setup Checklist',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$completeCount of 3 steps complete',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _ChecklistProgressRing(completeCount: completeCount, total: 3),
            ],
          ),
          const SizedBox(height: 22),
          for (int i = 0; i < steps.length; i++)
            _step(
              steps[i].number,
              steps[i].title,
              steps[i].detail,
              steps[i].done,
              steps[i].action,
              steps[i].callback,
              isFirst: i == 0,
              isLast: i == steps.length - 1,
              prevDone: i > 0 ? steps[i - 1].done : false,
            ),
        ],
      ),
    );
  }

  Widget _analyticsCard() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Today’s chat activity',
          style: TextStyle(
            color: _ink,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            _metric('Sent', '${_analytics!.sentToday}'),
            _metric('Delivered', _analytics!.deliveredRate),
            _metric('Failed', '${_analytics!.failedCount}'),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Recorded Apna POS chats · India time',
          style: TextStyle(color: _muted, fontSize: 13.5),
        ),
      ],
    ),
  );

  Widget _advancedConnectionSection() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: _porcelainCardDecoration(
      topColor: const Color(0xFFF9FBFF),
      bottomColor: const Color(0xFFEFF5FD),
      radius: 20,
      shadowAlpha: 0.22,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          shape: const Border(),
          collapsedShape: const Border(),
          title: const Text(
            'Advanced connection',
            style: TextStyle(
              color: _ink,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'For administrators with existing WhatsApp Cloud API credentials.',
                style: TextStyle(color: _muted, fontSize: 13.5),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : _manualConnect,
                child: const Text('Connect using account IDs'),
              ),
            ),
          ],
        ),
        if (_connected)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy ? null : _disconnect,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFB83F47),
              ),
              child: const Text('Disconnect this number'),
            ),
          ),
      ],
    ),
  );

  Widget _step(
    int number,
    String title,
    String detail,
    bool done,
    String action,
    VoidCallback? callback, {
    bool isFirst = true,
    bool isLast = true,
    bool prevDone = false,
  }) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 34,
          child: Column(
            children: [
              SizedBox(
                height: 4,
                child: isFirst
                    ? null
                    : Container(
                        width: 2.5,
                        color: (prevDone && done)
                            ? const Color(0xFF6EE7A0)
                            : const Color(0xFFD8E3F0),
                      ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: done
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFDCFCE7), Color(0xFFB8F5CC)],
                        )
                      : const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Colors.white, Color(0xFFEEF4FC)],
                        ),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: done
                          ? const Color(0xFF22C55E).withValues(alpha: 0.25)
                          : const Color(0xFF9EB3CE).withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: done
                      ? Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF34D399), Color(0xFF16A34A)],
                            ),
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          '$number',
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Center(
                    child: Container(
                      width: 2.5,
                      color: done
                          ? const Color(0xFF6EE7A0)
                          : const Color(0xFFD8E3F0),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: isLast ? 2 : 18, top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                if (!done)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: OutlinedButton(
                      onPressed: _busy ? null : callback,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFFF7FAFF),
                        side: const BorderSide(color: Color(0xFFD6E3F4)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        minimumSize: const Size(92, 42),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(action),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _metric(String title, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(
          color: _ink,
          fontWeight: FontWeight.w800,
          fontSize: 23,
        ),
      ),
      Text(title, style: const TextStyle(color: _muted, fontSize: 14)),
    ],
  );

  Widget _templateList() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Message templates',
          style: TextStyle(
            color: _ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Meta approval is required before a template can be used.',
          style: TextStyle(color: _muted, fontSize: 14),
        ),
        const SizedBox(height: 16),
        if (_templates.isEmpty)
          const Text('No templates loaded.', style: TextStyle(color: _muted)),
        for (final template in _templates)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.description_outlined, color: _blue, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        template.displayName,
                        style: const TextStyle(
                          color: _ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        '${template.language} · ${template.status.replaceAll('_', ' ').toLowerCase()}',
                        style: const TextStyle(color: _muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                if (template.isLiveSynced && template.status == 'APPROVED')
                  const Icon(
                    Icons.check_circle_outline,
                    color: Color(0xFF158662),
                    size: 20,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: !_connected || _busy
              ? null
              : () => _run(
                  () async {
                    if (!await _service.syncTemplates()) {
                      throw StateError('Template submission failed.');
                    }
                  },
                  'Templates submitted for review. Refresh to check their status.',
                ),
          child: const Text('Submit starter templates'),
        ),
      ],
    ),
  );

  Widget _profile() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Business profile',
          style: TextStyle(
            color: _ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        _detail('Business name', _status!.verifiedName),
        _detail('Phone', _status!.phoneNumber),
        _detail('About', _status!.aboutBio),
        _detail('Address', _status!.address),
        _detail('Website', _status!.website),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _connected && !_busy ? _editProfile : null,
          child: const Text('Edit business profile'),
        ),
      ],
    ),
  );

  Widget _detail(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: const TextStyle(color: _muted, fontSize: 14)),
        const SizedBox(height: 3),
        SelectableText(
          value.isEmpty ? 'Not provided' : value,
          style: const TextStyle(color: _ink, fontSize: 14),
        ),
      ],
    ),
  );

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(20),
    decoration: _porcelainCardDecoration(radius: 24, shadowAlpha: 0.28),
    child: child,
  );

  Widget _message(String message, {bool error = false}) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: _porcelainCardDecoration(
      topColor: error ? const Color(0xFFFFF8F8) : const Color(0xFFF3FDF8),
      bottomColor: error ? const Color(0xFFFDECEF) : const Color(0xFFE7F9EF),
      borderColor: error ? const Color(0xFFF7CCD2) : const Color(0xFFC3EED8),
      shadowTint: error ? const Color(0xFFD47C84) : const Color(0xFF6FB992),
      radius: 18,
      shadowAlpha: 0.22,
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? const Color(0xFF9F1239) : const Color(0xFF14532D),
        fontSize: 14,
        height: 1.45,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Future<Map<String, String>?> _form(
    String title,
    Map<String, String> fields, {
    String? secret,
    String? help,
  }) async {
    final androidStyle = _useAndroidDesign(context);
    final values = Map<String, String>.from(fields);
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => Theme(
        data: _pageTheme(this.context, androidStyle: androidStyle),
        child: AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (help != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          help,
                          style: const TextStyle(color: _muted, fontSize: 14),
                        ),
                      ),
                    for (final entry in fields.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: TextFormField(
                          initialValue: entry.value,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 16,
                            height: 1.4,
                          ),
                          cursorColor: _blue,
                          onChanged: (value) => values[entry.key] = value,
                          obscureText: entry.key == secret,
                          autocorrect: false,
                          keyboardType: entry.key == 'PIN'
                              ? TextInputType.number
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: entry.key,
                            border: const OutlineInputBorder(),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return [
                                    'About',
                                    'Address',
                                    'Website',
                                  ].contains(entry.key)
                                  ? null
                                  : 'Required';
                            }
                            if (entry.key == 'Website' &&
                                ![
                                  'http',
                                  'https',
                                ].contains(Uri.tryParse(value)?.scheme)) {
                              return 'Use a full https:// website address';
                            }
                            if (entry.key == 'PIN' &&
                                !RegExp(r'^\d{6}$').hasMatch(value)) {
                              return 'Enter six digits';
                            }
                            if (entry.key.endsWith('ID') &&
                                !RegExp(r'^\d+$').hasMatch(value)) {
                              return 'Use the numeric Meta ID';
                            }
                            if (entry.key == 'Recipient' &&
                                !RegExp(
                                  r'^\+?[1-9]\d{7,14}$',
                                ).hasMatch(value.replaceAll(' ', ''))) {
                              return 'Include the country code';
                            }
                            return null;
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(
                    context,
                    values.map((key, value) => MapEntry(key, value.trim())),
                  );
                }
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _manualConnect() async {
    final values = await _form(
      'Connect Cloud API',
      {'WABA ID': '', 'Phone Number ID': '', 'Access token': ''},
      secret: 'Access token',
      help:
          'Use credentials belonging to this business. Apna POS verifies the number with Meta.',
    );
    if (values == null || !mounted) return;
    await _run(() async {
      final result = await _service.connectWaba(
        wabaId: values['WABA ID']!,
        phoneNumberId: values['Phone Number ID']!,
        phoneNumber: '',
        accessToken: values['Access token']!,
        onboardingType: 'direct',
      );
      if (result == null || result['success'] == false) {
        throw StateError('Connection could not be verified.');
      }
    }, 'Account verified. Complete the remaining setup steps.');
  }

  Future<void> _register() async {
    final values = await _form(
      'Register your number',
      {'PIN': ''},
      secret: 'PIN',
      help:
          'Enter or choose the six-digit two-step verification PIN for this number.',
    );
    if (values == null || !mounted || _primary == null) return;
    await _run(() async {
      if (!await _service.registerPin(
        channelId: _primary!.channelId,
        pin: values['PIN']!,
      )) {
        throw StateError('Meta did not confirm registration.');
      }
    }, 'Number registered.');
  }

  Future<void> _testMessage() async {
    final values = await _form(
      'Test connection',
      {'Recipient': ''},
      help:
          'Use your own number with country code. Message the business on WhatsApp first to open a 24-hour reply window.',
    );
    if (values == null || !mounted) return;
    await _run(
      () async {
        final result = await _service.sendTestMessage(
          recipientPhone: values['Recipient']!,
        );
        if (result == null) {
          throw StateError('Meta did not confirm the test message.');
        }
      },
      'Test accepted by Meta. Delivery is confirmed by incoming status updates.',
    );
  }

  Future<void> _editProfile() async {
    final values = await _form('Business profile', {
      'About': _status!.aboutBio,
      'Address': _status!.address,
      'Website': _status!.website,
    });
    if (values == null || !mounted) return;
    await _run(() async {
      if (!await _service.updateProfile(
        aboutBio: values['About'],
        address: values['Address'],
        website: values['Website'],
      )) {
        throw StateError('Profile update failed.');
      }
    }, 'Profile updated with Meta.');
  }

  Future<void> _disconnect() async {
    final androidStyle = _useAndroidDesign(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Theme(
        data: _pageTheme(this.context, androidStyle: androidStyle),
        child: AlertDialog(
          title: const Text('Disconnect WhatsApp?'),
          content: const Text(
            'Chats and automated sends from this number will stop. Existing conversation history is kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep connected'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Disconnect'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      if (!await _service.disconnect()) {
        throw StateError('Could not disconnect.');
      }
    }, 'WhatsApp disconnected.');
  }
}

class _MetaWhatsAppHeroGraphic extends StatelessWidget {
  final double size;
  const _MetaWhatsAppHeroGraphic({this.size = 118});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        'assets/images/meta_partner_hero_3d.png',
        fit: BoxFit.contain,
        frameBuilder: (context, child, frame, syncLoaded) =>
            (syncLoaded || frame != null) ? child : _VectorFallbackHero(size: size),
        errorBuilder: (_, _, _) => _VectorFallbackHero(size: size),
      ),
    );
  }
}

class _VectorFallbackHero extends StatelessWidget {
  final double size;
  const _VectorFallbackHero({required this.size});

  @override
  Widget build(BuildContext context) {
    final scale = size / 96.0;
    return SizedBox(
      width: size,
      height: 88 * scale,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            bottom: 0,
            right: 4 * scale,
            child: Container(
              width: 78 * scale,
              height: 18 * scale,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [Color(0xFFDCE7FE), Color(0xFFEFF5FF)],
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1E3B82F6),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 2 * scale,
            child: Container(
              width: 54 * scale,
              height: 54 * scale,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF47EB84), Color(0xFF16A34A)],
                ),
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x3316A34A),
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Padding(
                padding: EdgeInsets.all(11 * scale),
                child: Image.asset(
                  'assets/images/whatsapp_logo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.chat_rounded,
                    color: Colors.white,
                    size: 26 * scale,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 6 * scale,
            right: 8 * scale,
            child: Transform.rotate(
              angle: 0.08,
              child: Container(
                width: 48 * scale,
                height: 44 * scale,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF2196F3), Color(0xFF0866FF)],
                  ),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x380866FF),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: SizedBox(
                    width: 26 * scale,
                    height: 16 * scale,
                    child: CustomPaint(
                      painter: _MetaInfinityPainter(color: Colors.white),
                    ),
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

class _MetaInfinityPainter extends CustomPainter {
  final Color color;
  const _MetaInfinityPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, h * 0.21)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(w * 0.5, h * 0.5)
      ..cubicTo(w * 0.34, h * 0.05, w * 0.05, h * 0.08, w * 0.08, h * 0.52)
      ..cubicTo(w * 0.11, h * 0.94, w * 0.36, h * 0.92, w * 0.5, h * 0.5)
      ..cubicTo(w * 0.64, h * 0.08, w * 0.89, h * 0.06, w * 0.92, h * 0.5)
      ..cubicTo(w * 0.95, h * 0.94, w * 0.66, h * 0.92, w * 0.5, h * 0.5);

    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _MetaInfinityPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ChecklistProgressRing extends StatelessWidget {
  final int completeCount;
  final int total;

  const _ChecklistProgressRing({
    required this.completeCount,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final progress = total <= 0 ? 0.0 : (completeCount / total).clamp(0.0, 1.0);
    final isComplete = completeCount >= total;
    return SizedBox(
      width: 54,
      height: 54,
      child: CustomPaint(
        painter: _ProgressRingPainter(
          progress: progress,
          activeColor: isComplete
              ? const Color(0xFF18B857)
              : const Color(0xFF0A66FF),
          trackColor: const Color(0xFFDCE6F2),
        ),
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white, Color(0xFFF1F6FE)],
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x1F9EB3CE),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.all(6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isComplete ? Icons.check_rounded : Icons.schedule_rounded,
                  size: 16,
                  color: isComplete
                      ? const Color(0xFF159B49)
                      : const Color(0xFF0A66FF),
                ),
                Text(
                  '$completeCount/$total',
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 11.5,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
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

class _ProgressRingPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;

  const _ProgressRingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 3.6;
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawOval(rect, trackPaint);

    if (progress <= 0) return;
    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, activePaint);
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}
