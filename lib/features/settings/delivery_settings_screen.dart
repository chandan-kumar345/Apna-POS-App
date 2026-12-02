import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/services/location_service.dart';
import '../../core/utils/delivery_calculator.dart';

/// Shared visual tokens matching the Light Porcelain Neumorphic Delivery UI.
class _DeliveryTheme {
  static const Color pageTop = Color(0xFFEDF3FA);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color headerSky = Color(0xFFEEF4FE);
  static const Color headerWaveTop = Color(0xFFFFFFFF);
  static const Color headerWaveBottom = Color(0xFFF6FAFF);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF5F9FF);

  static const Color insetBottom = Color(0xFFF8FBFF);
  static const Color insetBg = Color(0xFFF3F7FE);
  static const Color prefixBg = Color(0xFFE9F0FA);

  static const Color insetBorder = Color(0xFFDDE7F6);
  static const Color inputBorder = Color(0xFFD5E1F2);
  static const Color divider = Color(0xFFE1E9F6);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);

  static const Color cobaltStart = Color(0xFF0A66FF);
  static const Color cobaltEnd = Color(0xFF2889FF);
  static const Color brandBlue = Color(0xFF156EF5);
  static const Color brandBlueSoft = Color(0xFFE6F0FF);
  static const Color brandBlueSoftEnd = Color(0xFFDCEBFF);

  static const Color selectedCardTop = Color(0xFFEBF4FF);
  static const Color selectedCardBottom = Color(0xFFF7FBFF);
  static const Color selectedBorder = Color(0xFF2484F7);

  static const Color violet = Color(0xFF7C3AED);
  static const Color violetSoft = Color(0xFFEDE8FF);
  static const Color violetSoftEnd = Color(0xFFE3DBFF);

  static const Color green = Color(0xFF16A34A);
  static const Color greenDark = Color(0xFF15803D);
  static const Color greenSoft = Color(0xFFDCFCE7);
  static const Color greenTintBg = Color(0xFFF0FDF4);
  static const Color greenTintBorder = Color(0xFFBBF7D0);

  static List<BoxShadow> get cardShadows => [
        BoxShadow(
          color: const Color(0xFFB8CBE4).withValues(alpha: 0.42),
          blurRadius: 18,
          offset: const Offset(0, 7),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.95),
          blurRadius: 10,
          offset: const Offset(-3, -3),
        ),
      ];

  static List<BoxShadow> get softShadows => [
        BoxShadow(
          color: const Color(0xFFB9CCE6).withValues(alpha: 0.36),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.95),
          blurRadius: 6,
          offset: const Offset(-2, -2),
        ),
      ];
}

class DeliverySettingsScreen extends StatefulWidget {
  const DeliverySettingsScreen({super.key});

  @override
  State<DeliverySettingsScreen> createState() => _DeliverySettingsScreenState();
}

class _DeliverySettingsScreenState extends State<DeliverySettingsScreen> {
  final DatabaseService _db = DatabaseService();

  late final TextEditingController _baseChargeCtrl;
  late final TextEditingController _baseDistanceCtrl;
  late final TextEditingController _perKmChargeCtrl;
  late final TextEditingController _freeMinOrderCtrl;

  String _chargeMode = 'standard'; // 'standard' | 'free_all'
  bool _freeDeliveryEnabled = false;
  double _maxDistanceKm = 10.0;
  int _prepTimeMinutes = 20;
  String _estimatedDeliveryTime = '30 – 45 minutes';
  String _availabilityMode = 'all_days'; // 'all_days' | 'custom'
  List<String> _availableDays = List.of(DeliveryCalculator.allDays);
  String _startTime = '09:00 AM';
  String _endTime = '11:00 PM';
  double? _outletLat;
  double? _outletLng;

  bool _isLoadingRemote = false;
  bool _isSaving = false;
  bool _isDetectingGps = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _baseChargeCtrl = TextEditingController();
    _baseDistanceCtrl = TextEditingController();
    _perKmChargeCtrl = TextEditingController();
    _freeMinOrderCtrl = TextEditingController();
    _hydrateFromRestaurant(_db.restaurant);
    _syncLatestFromServer();
  }

  @override
  void dispose() {
    _baseChargeCtrl.dispose();
    _baseDistanceCtrl.dispose();
    _perKmChargeCtrl.dispose();
    _freeMinOrderCtrl.dispose();
    super.dispose();
  }

  String get _currencySymbol {
    final raw = _db.restaurant?.currencySymbol.trim() ?? '';
    return raw.isNotEmpty ? raw : '₹';
  }

  String _formatCleanNumber(double value) {
    if (value % 1 == 0) return value.toInt().toString();
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _normalizeEtaOption(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '30 – 45 minutes';
    final normalized = trimmed
        .replaceAll(RegExp(r'\s*-\s*'), ' – ')
        .replaceAll(RegExp(r'\bmins\b', caseSensitive: false), 'minutes');
    if (DeliveryCalculator.estimatedDeliveryTimeOptions.contains(normalized)) {
      return normalized;
    }
    return '30 – 45 minutes';
  }

  void _hydrateFromRestaurant(RestaurantModel? rest) {
    if (rest == null) {
      _baseChargeCtrl.text = '30';
      _baseDistanceCtrl.text = '5';
      _perKmChargeCtrl.text = '10';
      _freeMinOrderCtrl.text = '499';
      return;
    }

    final configured = rest.deliverySettingsConfigured;
    final hasAnyRate =
        rest.deliveryBaseCharge > 0 ||
        rest.deliveryChargePerKm > 0 ||
        rest.freeDeliveryEnabled;

    _chargeMode =
        rest.deliveryChargeMode == 'free_all' ? 'free_all' : 'standard';
    _freeDeliveryEnabled = rest.freeDeliveryEnabled;
    _maxDistanceKm = rest.maxDeliveryDistanceKm.clamp(1.0, 50.0);

    final baseChargeVal =
        (!configured && !hasAnyRate && rest.deliveryBaseCharge == 0)
            ? 30.0
            : rest.deliveryBaseCharge;
    final baseDistVal =
        (!configured && !hasAnyRate && rest.deliveryBaseDistanceKm == 0)
            ? 5.0
            : rest.deliveryBaseDistanceKm;
    final perKmVal =
        (!configured && !hasAnyRate && rest.deliveryChargePerKm == 0)
            ? 10.0
            : rest.deliveryChargePerKm;
    final freeMinVal =
        rest.freeDeliveryMinOrder > 0 ? rest.freeDeliveryMinOrder : 499.0;

    _baseChargeCtrl.text = _formatCleanNumber(baseChargeVal);
    _baseDistanceCtrl.text = _formatCleanNumber(baseDistVal);
    _perKmChargeCtrl.text = _formatCleanNumber(perKmVal);
    _freeMinOrderCtrl.text = _formatCleanNumber(freeMinVal);

    _prepTimeMinutes = DeliveryCalculator.preparationTimeOptions
            .contains(rest.deliveryPrepTimeMinutes)
        ? rest.deliveryPrepTimeMinutes
        : 20;

    _estimatedDeliveryTime = _normalizeEtaOption(rest.deliveryEstimatedTime);

    _availabilityMode =
        rest.deliveryAvailabilityMode == 'custom' ? 'custom' : 'all_days';
    _availableDays = rest.deliveryAvailableDays.isNotEmpty
        ? List.of(rest.deliveryAvailableDays)
        : List.of(DeliveryCalculator.allDays);
    _startTime = rest.deliveryStartTime.trim().isNotEmpty
        ? rest.deliveryStartTime.trim()
        : '09:00 AM';
    _endTime = rest.deliveryEndTime.trim().isNotEmpty
        ? rest.deliveryEndTime.trim()
        : '11:00 PM';
    _outletLat = rest.outletLatitude;
    _outletLng = rest.outletLongitude;
  }

  Future<void> _syncLatestFromServer() async {
    setState(() => _isLoadingRemote = true);
    try {
      final latest = await _db.fetchDeliverySettings();
      if (!mounted) return;
      if (latest != null && latest.deliverySettingsConfigured) {
        setState(() {
          _hydrateFromRestaurant(latest);
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingRemote = false);
    }
  }

  Future<void> _pickScheduleTime({required bool isStart}) async {
    final currentStr = isStart ? _startTime : _endTime;
    final totalMins = DeliveryCalculator.parseTimeToMinutes(currentStr) ??
        (isStart ? 9 * 60 : 23 * 60);
    final initial = TimeOfDay(hour: totalMins ~/ 60, minute: totalMins % 60);

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked == null || !mounted) return;
    final formatted = DeliveryCalculator.formatMinutesTo12h(
      picked.hour * 60 + picked.minute,
    );
    setState(() {
      if (isStart) {
        _startTime = formatted;
      } else {
        _endTime = formatted;
      }
    });
  }

  Future<void> _detectOutletGps() async {
    setState(() {
      _isDetectingGps = true;
      _errorMessage = null;
    });
    try {
      final res = await LocationService.getCurrentLocationAddress();
      if (!mounted) return;
      if (res.latitude != null &&
          res.longitude != null &&
          (res.latitude != 0 || res.longitude != 0)) {
        setState(() {
          _outletLat = res.latitude;
          _outletLng = res.longitude;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Outlet location pinned (${res.latitude!.toStringAsFixed(4)}, ${res.longitude!.toStringAsFixed(4)})',
            ),
            backgroundColor: _DeliveryTheme.greenDark,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() {
          _errorMessage = 'Could not read GPS coordinates for your outlet.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Location permission or GPS service is unavailable.';
        });
      }
    } finally {
      if (mounted) setState(() => _isDetectingGps = false);
    }
  }

  Future<void> _handleSave() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMessage = null);

    final baseCharge = double.tryParse(_baseChargeCtrl.text.trim()) ?? 0.0;
    final baseDistanceKm =
        double.tryParse(_baseDistanceCtrl.text.trim()) ?? 0.0;
    final chargePerKm = double.tryParse(_perKmChargeCtrl.text.trim()) ?? 0.0;
    final freeMinOrder = double.tryParse(_freeMinOrderCtrl.text.trim()) ?? 0.0;

    if (baseCharge < 0 || chargePerKm < 0 || baseDistanceKm < 0) {
      setState(() => _errorMessage =
          'Delivery fee and distance values cannot be negative.');
      return;
    }
    if (baseDistanceKm > 100) {
      setState(() => _errorMessage = 'Base distance cannot exceed 100 km.');
      return;
    }
    if (_chargeMode == 'standard' &&
        _freeDeliveryEnabled &&
        freeMinOrder <= 0) {
      setState(() => _errorMessage =
          'Enter a minimum order amount above $_currencySymbol'
          '0 for Free Delivery Above.');
      return;
    }
    if (_availabilityMode == 'custom' && _availableDays.isEmpty) {
      setState(() => _errorMessage =
          'Select at least one day for Custom Days & Time.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _db.updateDeliverySettings(
        enabled: true,
        chargeMode: _chargeMode,
        baseCharge: baseCharge,
        baseDistanceKm: baseDistanceKm,
        chargePerKm: chargePerKm,
        freeDeliveryEnabled: _freeDeliveryEnabled,
        freeDeliveryMinOrder: freeMinOrder,
        maxDistanceKm: _maxDistanceKm,
        preparationTimeMinutes: _prepTimeMinutes,
        estimatedDeliveryTime: _estimatedDeliveryTime,
        availabilityMode: _availabilityMode,
        availableDays: _availableDays,
        startTime: _startTime,
        endTime: _endTime,
        outletLatitude: _outletLat,
        outletLongitude: _outletLng,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Delivery settings saved successfully!'),
          backgroundColor: _DeliveryTheme.greenDark,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _errorMessage = cleanMsg.isNotEmpty
            ? cleanMsg
            : 'Unable to save delivery settings right now.';
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final pinSaveBar = viewportHeight >= 520;
    final isStandard = _chargeMode == 'standard';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _DeliveryTheme.pageTop,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _DeliveryTheme.pageTop,
                _DeliveryTheme.pageMid,
                _DeliveryTheme.pageBottom,
              ],
            ),
          ),
          child: Column(
            children: [
              _DeliveryHeaderBanner(
                onBack: () => Navigator.maybePop(context),
              ),
              if (_isLoadingRemote)
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _DeliveryTheme.brandBlue,
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          14,
                          10,
                          14,
                          pinSaveBar ? 14 : 20,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 620),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_errorMessage != null) ...[
                                  _buildErrorBanner(_errorMessage!),
                                  const SizedBox(height: 12),
                                ],
                                _buildChargeTypeCard(),
                                AnimatedCrossFade(
                                  duration: const Duration(milliseconds: 220),
                                  sizeCurve: Curves.easeOutCubic,
                                  crossFadeState: isStandard
                                      ? CrossFadeState.showFirst
                                      : CrossFadeState.showSecond,
                                  firstChild: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const SizedBox(height: 12),
                                      _buildDeliveryChargesCard(),
                                      const SizedBox(height: 12),
                                      _buildFreeAboveCard(),
                                    ],
                                  ),
                                  secondChild: const SizedBox.shrink(),
                                ),
                                const SizedBox(height: 12),
                                _buildMaxDistanceCard(),
                                const SizedBox(height: 12),
                                _buildOrderTimeCard(),
                                const SizedBox(height: 12),
                                _buildAvailabilityCard(),
                                if (!pinSaveBar) ...[
                                  const SizedBox(height: 16),
                                  _buildSaveButton(),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (pinSaveBar) _buildStickySaveBar(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStickySaveBar(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _DeliveryTheme.pageMid.withValues(alpha: 0.0),
            _DeliveryTheme.pageBottom.withValues(alpha: 0.92),
            _DeliveryTheme.pageBottom,
          ],
        ),
      ),
      padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: _buildSaveButton(),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF991B1B),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(14, 13, 14, 14),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_DeliveryTheme.cardTop, _DeliveryTheme.cardBottom],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: _DeliveryTheme.cardShadows,
      ),
      child: child,
    );
  }

  Widget _buildInsetBox({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(11, 10, 11, 10),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_DeliveryTheme.insetBg, _DeliveryTheme.insetBottom],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _DeliveryTheme.insetBorder, width: 1.0),
      ),
      child: child,
    );
  }

  Widget _buildPorcelainIconTile({
    required IconData icon,
    required Color iconColor,
    required Color tintTop,
    required Color tintBottom,
    double size = 40,
    double iconSize = 20,
    double radius = 13,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tintTop, tintBottom],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white, width: 1.4),
        boxShadow: _DeliveryTheme.softShadows,
      ),
      child: Center(child: Icon(icon, color: iconColor, size: iconSize)),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color iconBg,
    Color? iconBgEnd,
    required Color iconColor,
    required String title,
    String? subtitle,
    Widget? trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildPorcelainIconTile(
          icon: icon,
          iconColor: iconColor,
          tintTop: iconBg,
          tintBottom: iconBgEnd ?? iconBg,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: _DeliveryTheme.ink,
                  letterSpacing: -0.3,
                  height: 1.15,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _DeliveryTheme.muted,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );
  }

  Widget _buildPorcelainToggle({
    required Key switchKey,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Semantics(
      toggled: value,
      button: true,
      child: InkWell(
        key: switchKey,
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(99),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 54,
          height: 30,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: value
                  ? const [
                      _DeliveryTheme.cobaltStart,
                      _DeliveryTheme.cobaltEnd,
                    ]
                  : const [Color(0xFFCBD5E1), Color(0xFFD8E2EE)],
            ),
            boxShadow: [
              BoxShadow(
                color: value
                    ? _DeliveryTheme.cobaltStart.withValues(alpha: 0.34)
                    : const Color(0xFF94A3B8).withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.16),
                    blurRadius: 4,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPorcelainRadio({required bool selected}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: selected
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_DeliveryTheme.cobaltStart, _DeliveryTheme.cobaltEnd],
              )
            : null,
        color: selected ? null : Colors.white,
        border: Border.all(
          color: selected ? Colors.transparent : const Color(0xFFCBD5E1),
          width: 1.5,
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: _DeliveryTheme.cobaltStart.withValues(alpha: 0.35),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: selected
          ? Center(
              child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildChargeTypeCard() {
    final isStandard = _chargeMode == 'standard';
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.layers_rounded,
            iconBg: _DeliveryTheme.violetSoft,
            iconBgEnd: _DeliveryTheme.violetSoftEnd,
            iconColor: _DeliveryTheme.violet,
            title: 'Delivery Type',
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 280;
              final compactText = constraints.maxWidth < 340;
              final stdCard = _buildChargeModeTile(
                optionKey: const ValueKey('delivery_mode_standard'),
                selected: isStandard,
                icon: Icons.local_shipping_outlined,
                title: 'Standard Delivery',
                compact: compactText,
                onTap: () => setState(() => _chargeMode = 'standard'),
              );
              final freeCard = _buildChargeModeTile(
                optionKey: const ValueKey('delivery_mode_free_all'),
                selected: !isStandard,
                icon: Icons.card_giftcard_rounded,
                title: 'Free Delivery',
                compact: compactText,
                onTap: () => setState(() => _chargeMode = 'free_all'),
              );
              if (stackCards) {
                return Column(
                  children: [stdCard, const SizedBox(height: 8), freeCard],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 11, child: stdCard),
                    const SizedBox(width: 9),
                    Expanded(flex: 10, child: freeCard),
                  ],
                ),
              );
            },
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: isStandard
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: const SizedBox.shrink(),
            secondChild: Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8.5),
              decoration: BoxDecoration(
                color: _DeliveryTheme.greenTintBg,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _DeliveryTheme.greenTintBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: _DeliveryTheme.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'All delivery orders within coverage get ${_currencySymbol}0 delivery fee.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF166534),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChargeModeTile({
    required Key optionKey,
    required bool selected,
    required IconData icon,
    required String title,
    bool compact = false,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: optionKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 11,
            vertical: 11,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: selected
                  ? const [
                      _DeliveryTheme.selectedCardTop,
                      _DeliveryTheme.selectedCardBottom,
                    ]
                  : const [_DeliveryTheme.cardTop, _DeliveryTheme.insetBg],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? _DeliveryTheme.selectedBorder
                  : _DeliveryTheme.insetBorder,
              width: selected ? 1.5 : 1.1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _DeliveryTheme.selectedBorder
                          .withValues(alpha: 0.16),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: const Color(0xFFBFD0EA).withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildPorcelainRadio(selected: selected),
              SizedBox(width: compact ? 6 : 8),
              Icon(
                icon,
                size: compact ? 17 : 19,
                color: _DeliveryTheme.brandBlue,
              ),
              Container(
                width: 1,
                height: 20,
                margin: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
                color: selected
                    ? const Color(0xFF9AC5FF)
                    : _DeliveryTheme.divider,
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11.4 : 12.6,
                    fontWeight: FontWeight.w800,
                    color: _DeliveryTheme.ink,
                    letterSpacing: -0.2,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeliveryChargesCard() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.paid_outlined,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconBgEnd: _DeliveryTheme.brandBlueSoftEnd,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Delivery Charges',
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 285;
              final leftColWidth = (constraints.maxWidth - 19) * (15 / 24);
              final baseColumn = _buildBaseFeeColumn(
                availableWidth:
                    sideBySide ? leftColWidth : constraints.maxWidth,
              );
              final perKmColumn = _buildPerKmColumn();

              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 15, child: baseColumn),
                    Container(
                      width: 1,
                      height: 60,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 2,
                      ),
                      color: _DeliveryTheme.divider,
                    ),
                    Expanded(flex: 9, child: perKmColumn),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  baseColumn,
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(
                      color: _DeliveryTheme.divider,
                      height: 1,
                    ),
                  ),
                  perKmColumn,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBaseFeeColumn({required double availableWidth}) {
    final compact = availableWidth < 210;
    final chargeWidth = ((availableWidth - 54) * 0.52).clamp(56.0, 92.0);
    final distWidth = ((availableWidth - 54) * 0.48).clamp(56.0, 88.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Base Fee',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: compact ? 5 : 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: chargeWidth,
              child: _buildNumericBox(
                fieldKey: const ValueKey('delivery_base_charge_input'),
                controller: _baseChargeCtrl,
                prefixText: _currencySymbol,
                splitPrefix: false,
              ),
            ),
            Text(
              'for first',
              style: TextStyle(
                fontSize: compact ? 10.6 : 11.4,
                fontWeight: FontWeight.w600,
                color: _DeliveryTheme.inkSecondary,
              ),
            ),
            SizedBox(
              width: distWidth,
              child: _buildNumericBox(
                fieldKey: const ValueKey('delivery_base_distance_input'),
                controller: _baseDistanceCtrl,
                suffixText: 'km',
                splitSuffix: true,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPerKmColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Per KM Charge',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 8),
        _buildNumericBox(
          fieldKey: const ValueKey('delivery_per_km_input'),
          controller: _perKmChargeCtrl,
          prefixText: _currencySymbol,
          suffixText: '/ km',
          splitPrefix: false,
        ),
      ],
    );
  }

  Widget _buildNumericBox({
    required Key fieldKey,
    required TextEditingController controller,
    String? prefixText,
    String? suffixText,
    bool splitPrefix = true,
    bool splitSuffix = false,
    double height = 38,
    double borderRadius = 11,
    double fontSize = 13.5,
    bool enabled = true,
  }) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: enabled
              ? const [_DeliveryTheme.insetBg, Colors.white]
              : const [Color(0xFFEDF2F8), Color(0xFFF4F7FB)],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: enabled ? _DeliveryTheme.inputBorder : const Color(0xFFE2E8F0),
        ),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: const Color(0xFFB9CCE6).withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          if (prefixText != null)
            Container(
              width: splitPrefix ? 42 : 24,
              height: double.infinity,
              decoration: BoxDecoration(
                color: splitPrefix
                    ? (enabled
                        ? _DeliveryTheme.prefixBg
                        : const Color(0xFFE8EEF6))
                    : Colors.transparent,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(borderRadius - 1),
                ),
                border: splitPrefix
                    ? const Border(
                        right: BorderSide(color: _DeliveryTheme.insetBorder),
                      )
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                prefixText,
                style: TextStyle(
                  fontSize: splitPrefix ? 14 : 12,
                  fontWeight: FontWeight.w700,
                  color: enabled
                      ? _DeliveryTheme.muted
                      : const Color(0xFF94A3B8),
                ),
              ),
            ),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              textAlignVertical: TextAlignVertical.center,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              ],
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                color: enabled ? _DeliveryTheme.ink : const Color(0xFF94A3B8),
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.only(
                  left: splitPrefix
                      ? 12
                      : (prefixText != null ? 2 : 9),
                  right: suffixText != null ? 4 : 8,
                  top: 7,
                  bottom: 7,
                ),
              ),
            ),
          ),
          if (suffixText != null)
            Container(
              height: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: splitSuffix ? 8 : 7),
              decoration: splitSuffix
                  ? BoxDecoration(
                      color: enabled
                          ? _DeliveryTheme.prefixBg.withValues(alpha: 0.72)
                          : const Color(0xFFE8EEF6),
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(borderRadius - 1),
                      ),
                    )
                  : null,
              alignment: Alignment.center,
              child: Text(
                suffixText,
                style: const TextStyle(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w600,
                  color: _DeliveryTheme.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFreeAboveCard() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.card_giftcard_rounded,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconBgEnd: _DeliveryTheme.brandBlueSoftEnd,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Free Delivery Above',
            trailing: _buildPorcelainToggle(
              switchKey: const ValueKey('delivery_free_above_switch'),
              value: _freeDeliveryEnabled,
              onChanged: (val) => setState(() => _freeDeliveryEnabled = val),
            ),
          ),
          const SizedBox(height: 12),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: _freeDeliveryEnabled ? 1.0 : 0.56,
            child: _buildNumericBox(
              fieldKey: const ValueKey('delivery_free_min_input'),
              controller: _freeMinOrderCtrl,
              prefixText: _currencySymbol,
              splitPrefix: true,
              height: 44,
              borderRadius: 13,
              fontSize: 15,
              enabled: _freeDeliveryEnabled,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaxDistanceCard() {
    final hasPin = _outletLat != null && _outletLng != null;
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.location_on_outlined,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconBgEnd: _DeliveryTheme.brandBlueSoftEnd,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Max Delivery Distance',
            subtitle: 'Set the maximum distance for delivery.',
            trailing: Tooltip(
              message: hasPin
                  ? 'Outlet GPS pinned (${_outletLat!.toStringAsFixed(4)}, ${_outletLng!.toStringAsFixed(4)})'
                  : 'Pin outlet GPS coordinates for KM distance pricing',
              child: InkWell(
                onTap: _isDetectingGps ? null : _detectOutletGps,
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: hasPin
                        ? _DeliveryTheme.greenSoft
                        : _DeliveryTheme.prefixBg,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: hasPin
                          ? _DeliveryTheme.greenTintBorder
                          : _DeliveryTheme.insetBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isDetectingGps)
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        )
                      else
                        Icon(
                          hasPin
                              ? Icons.gps_fixed_rounded
                              : Icons.my_location_rounded,
                          size: 13,
                          color: hasPin
                              ? _DeliveryTheme.green
                              : _DeliveryTheme.brandBlue,
                        ),
                      const SizedBox(width: 4),
                      Text(
                        hasPin ? 'GPS Pin ✓' : 'Pin GPS',
                        style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w700,
                          color: hasPin
                              ? _DeliveryTheme.greenDark
                              : _DeliveryTheme.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _buildInsetBox(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 5.5,
                          activeTrackColor: _DeliveryTheme.brandBlue,
                          inactiveTrackColor: const Color(0xFFD5E1F2),
                          thumbColor: Colors.white,
                          overlayColor:
                              _DeliveryTheme.brandBlue.withValues(alpha: 0.14),
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 9,
                            elevation: 3,
                          ),
                        ),
                        child: Slider(
                          key: const ValueKey('delivery_max_distance_slider'),
                          value: _maxDistanceKm.clamp(1.0, 50.0),
                          min: 1.0,
                          max: 50.0,
                          divisions: 49,
                          onChanged: (v) =>
                              setState(() => _maxDistanceKm = v.roundToDouble()),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white, _DeliveryTheme.insetBg],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Text(
                        '${_maxDistanceKm.round()} km',
                        key: const ValueKey('delivery_max_distance_badge'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: _DeliveryTheme.brandBlue,
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      const Text(
                        '1 km',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: _DeliveryTheme.muted,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          hasPin
                              ? 'Pinned: ${_outletLat!.toStringAsFixed(4)}, ${_outletLng!.toStringAsFixed(4)}'
                              : 'Tap Pin GPS for exact distance checks',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: _DeliveryTheme.muted,
                          ),
                        ),
                      ),
                      const Text(
                        '50 km',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: _DeliveryTheme.muted,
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
    );
  }

  Widget _buildOrderTimeCard() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.access_time_rounded,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconBgEnd: _DeliveryTheme.brandBlueSoftEnd,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Order Time',
            subtitle: 'Set kitchen preparation and estimated delivery duration.',
          ),
          const SizedBox(height: 11),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 290;
              final prepSelector = _buildTimeDropdownColumn<int>(
                dropdownKey: const ValueKey('delivery_prep_time_dropdown'),
                icon: Icons.soup_kitchen_outlined,
                iconColor: _DeliveryTheme.violet,
                label: 'Preparation Time',
                value: _prepTimeMinutes,
                items: DeliveryCalculator.preparationTimeOptions
                    .map(
                      (m) => DropdownMenuItem<int>(
                        value: m,
                        child: Text(
                          '$m minutes',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: _DeliveryTheme.ink,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _prepTimeMinutes = v);
                },
              );

              final etaSelector = _buildTimeDropdownColumn<String>(
                dropdownKey: const ValueKey('delivery_eta_dropdown'),
                icon: Icons.delivery_dining_rounded,
                iconColor: _DeliveryTheme.brandBlue,
                label: 'Delivery Time',
                value: _estimatedDeliveryTime,
                items: DeliveryCalculator.estimatedDeliveryTimeOptions
                    .map(
                      (eta) => DropdownMenuItem<String>(
                        value: eta,
                        child: Text(
                          eta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: _DeliveryTheme.ink,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _estimatedDeliveryTime = v);
                },
              );

              if (stack) {
                return Column(
                  children: [
                    prepSelector,
                    const SizedBox(height: 10),
                    etaSelector,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 10, child: prepSelector),
                    Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 2,
                      ),
                      color: _DeliveryTheme.divider,
                    ),
                    Expanded(flex: 11, child: etaSelector),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTimeDropdownColumn<T>({
    required Key dropdownKey,
    required IconData icon,
    required Color iconColor,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.4,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_DeliveryTheme.insetBg, Colors.white],
            ),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: _DeliveryTheme.inputBorder),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              key: dropdownKey,
              value: value,
              isDense: true,
              isExpanded: true,
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: _DeliveryTheme.inkSecondary,
                size: 18,
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAvailabilityCard() {
    final isCustom = _availabilityMode == 'custom';
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.calendar_today_rounded,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconBgEnd: _DeliveryTheme.brandBlueSoftEnd,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Delivery Availability',
            subtitle: 'Choose days and hours when delivery is open.',
          ),
          const SizedBox(height: 11),
          LayoutBuilder(
            builder: (context, constraints) {
              final allChoice = _buildAvailabilityOptionTile(
                choiceKey: const ValueKey('delivery_avail_all'),
                selected: !isCustom,
                label: 'All Days (24/7)',
                onTap: () => setState(() => _availabilityMode = 'all_days'),
              );
              final customChoice = _buildAvailabilityOptionTile(
                choiceKey: const ValueKey('delivery_avail_custom'),
                selected: isCustom,
                label: 'Custom Days & Time',
                onTap: () => setState(() => _availabilityMode = 'custom'),
              );
              if (constraints.maxWidth < 290) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    allChoice,
                    const SizedBox(height: 8),
                    customChoice,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: allChoice),
                  const SizedBox(width: 9),
                  Expanded(child: customChoice),
                ],
              );
            },
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: isCustom
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _buildInsetBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Select Delivery Days',
                            style: TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              _buildQuickPresetChip('All', () {
                                setState(() => _availableDays =
                                    List.of(DeliveryCalculator.allDays));
                              }),
                              _buildQuickPresetChip('Weekdays', () {
                                setState(() => _availableDays = [
                                      'Mon',
                                      'Tue',
                                      'Wed',
                                      'Thu',
                                      'Fri'
                                    ]);
                              }),
                              _buildQuickPresetChip('Weekends', () {
                                setState(() => _availableDays = ['Sat', 'Sun']);
                              }),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: DeliveryCalculator.allDays.map((day) {
                        final active = _availableDays.contains(day);
                        return InkWell(
                          key: ValueKey('delivery_day_$day'),
                          onTap: () {
                            setState(() {
                              if (active && _availableDays.length > 1) {
                                _availableDays.remove(day);
                              } else if (!active) {
                                _availableDays.add(day);
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6.5,
                            ),
                            decoration: BoxDecoration(
                              gradient: active
                                  ? const LinearGradient(
                                      colors: [
                                        _DeliveryTheme.cobaltStart,
                                        _DeliveryTheme.cobaltEnd,
                                      ],
                                    )
                                  : null,
                              color: active ? null : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active
                                    ? Colors.transparent
                                    : _DeliveryTheme.inputBorder,
                              ),
                            ),
                            child: Text(
                              day,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: active
                                    ? Colors.white
                                    : _DeliveryTheme.inkSecondary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTimeButton(
                            buttonKey:
                                const ValueKey('delivery_start_time_btn'),
                            label: 'Open From',
                            timeText: _startTime,
                            onTap: () => _pickScheduleTime(isStart: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTimeButton(
                            buttonKey: const ValueKey('delivery_end_time_btn'),
                            label: 'Until',
                            timeText: _endTime,
                            onTap: () => _pickScheduleTime(isStart: false),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            secondChild: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildAvailabilityOptionTile({
    required Key choiceKey,
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: choiceKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: selected
                  ? const [
                      _DeliveryTheme.selectedCardTop,
                      _DeliveryTheme.selectedCardBottom,
                    ]
                  : const [_DeliveryTheme.cardTop, _DeliveryTheme.insetBg],
            ),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? _DeliveryTheme.selectedBorder
                  : _DeliveryTheme.insetBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              _buildPorcelainRadio(selected: selected),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected
                        ? _DeliveryTheme.ink
                        : _DeliveryTheme.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickPresetChip(String title, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: _DeliveryTheme.brandBlueSoft,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: _DeliveryTheme.brandBlue,
          ),
        ),
      ),
    );
  }

  Widget _buildTimeButton({
    required Key buttonKey,
    required String label,
    required String timeText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: buttonKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: _DeliveryTheme.inputBorder),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.schedule_rounded,
              size: 15,
              color: _DeliveryTheme.brandBlue,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: _DeliveryTheme.muted,
                    ),
                  ),
                  Text(
                    timeText,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _DeliveryTheme.ink,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.edit_outlined,
              size: 13.5,
              color: _DeliveryTheme.muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSaveButton() {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            _DeliveryTheme.cobaltStart,
            _DeliveryTheme.cobaltEnd,
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: _DeliveryTheme.cobaltStart.withValues(alpha: 0.34),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.7),
            blurRadius: 6,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('delivery_save_button'),
          onTap: _isSaving ? null : _handleSave,
          borderRadius: BorderRadius.circular(999),
          child: Center(
            child: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.3,
                      color: Colors.white,
                    ),
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.save_outlined, color: Colors.white, size: 20),
                      SizedBox(width: 9),
                      Text(
                        'Save Settings',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.1,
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

class _DeliveryHeaderBanner extends StatelessWidget {
  final VoidCallback onBack;

  const _DeliveryHeaderBanner({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Container(
              width: double.infinity,
              height: 84,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_DeliveryTheme.headerSky, _DeliveryTheme.pageTop],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: _DeliveryTheme.cardShadows,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22.5),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double w = constraints.maxWidth;
                    final bool isNarrow = w < 350;
                    final double graphicWidth = isNarrow ? 104 : 122;

                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // 1. Light porcelain 3D scooter delivery illustration
                        Positioned(
                          right: 2,
                          top: 2,
                          bottom: 0,
                          child: SizedBox(
                            width: graphicWidth,
                            child: Image.asset(
                              'assets/images/delivery_header_porcelain.png',
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomRight,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) => const Center(
                                child: Icon(
                                  Icons.delivery_dining_rounded,
                                  color: _DeliveryTheme.brandBlue,
                                  size: 30,
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 2. Smooth curved inner porcelain wave blending into the sky pocket
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _DeliveryHeaderWavePainter(
                              waveFlatEndX: w - graphicWidth - 8,
                              waveTopEndX: w - graphicWidth + 24,
                            ),
                          ),
                        ),

                        // 3. Back button & full non-truncated Delivery Settings title
                        Positioned(
                          left: 12,
                          right: graphicWidth - 4,
                          top: 0,
                          bottom: 0,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: const ValueKey('delivery_back_button'),
                                  onTap: onBack,
                                  borderRadius: BorderRadius.circular(13),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Colors.white,
                                          Color(0xFFF2F6FD),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 1.4,
                                      ),
                                      boxShadow: _DeliveryTheme.softShadows,
                                    ),
                                    child: const Icon(
                                      Icons.arrow_back_rounded,
                                      color: _DeliveryTheme.ink,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Delivery Settings',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        color: _DeliveryTheme.ink,
                                        fontSize: isNarrow ? 17.5 : 19,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.35,
                                        height: 1.15,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeliveryHeaderWavePainter extends CustomPainter {
  final double waveFlatEndX;
  final double waveTopEndX;

  const _DeliveryHeaderWavePainter({
    required this.waveFlatEndX,
    required this.waveTopEndX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final flatY = size.height;
    final flatEnd = waveFlatEndX.clamp(40.0, size.width);
    final topEnd = waveTopEndX.clamp(flatEnd + 16, size.width);

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(topEnd, 0)
      ..cubicTo(
        topEnd - 16,
        flatY * 0.30,
        flatEnd + 22,
        flatY,
        flatEnd,
        flatY,
      )
      ..lineTo(0, flatY)
      ..close();

    final shadowPaint = Paint()
      ..color = const Color(0xFFB3C7E3).withValues(alpha: 0.32)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.save();
    canvas.translate(2, 0);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _DeliveryTheme.headerWaveTop,
          _DeliveryTheme.headerWaveBottom,
        ],
      ).createShader(Rect.fromLTWH(0, 0, topEnd, flatY));

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _DeliveryHeaderWavePainter oldDelegate) {
    return oldDelegate.waveFlatEndX != waveFlatEndX ||
        oldDelegate.waveTopEndX != waveTopEndX;
  }
}
