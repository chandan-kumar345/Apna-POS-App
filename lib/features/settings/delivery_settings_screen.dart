import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/services/location_service.dart';
import '../../core/utils/delivery_calculator.dart';

/// Shared visual tokens matching the Apna POS Midnight Navy & ice-blue card UI.
class _DeliveryTheme {
  static const Color headerNavyStart = Color(0xFF031024);
  static const Color headerNavyMid = Color(0xFF072146);
  static const Color headerNavyEnd = Color(0xFF0A2E5C);

  static const Color sheetTop = Color(0xFFFFFFFF);
  static const Color sheetBottom = Color(0xFFF2F6FD);
  static const Color insetBg = Color(0xFFF8FAFC);
  static const Color prefixBg = Color(0xFFF1F5FA);

  static const Color cardBorder = Color(0xFFDCE6F7);
  static const Color insetBorder = Color(0xFFE6EEF8);
  static const Color inputBorder = Color(0xFFD6E0F0);
  static const Color divider = Color(0xFFE9EFF8);

  static const Color ink = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);

  static const Color brandBlue = Color(0xFF2563EB);
  static const Color brandBlueSoft = Color(0xFFE0ECFF);
  static const Color skyBlue = Color(0xFF0284C7);
  static const Color skyBlueSoft = Color(0xFFE0F2FE);

  static const Color violet = Color(0xFF7C3AED);
  static const Color violetDark = Color(0xFF6D28D9);
  static const Color violetSoft = Color(0xFFEDE9FE);
  static const Color violetTintBg = Color(0xFFF5F3FF);

  static const Color green = Color(0xFF16A34A);
  static const Color greenDark = Color(0xFF15803D);
  static const Color greenSoft = Color(0xFFDCFCE7);
  static const Color greenTintBg = Color(0xFFF0FDF4);
  static const Color greenTintBorder = Color(0xFFBBF7D0);

  static const Color amber = Color(0xFFD97706);
  static const Color amberSoft = Color(0xFFFEF3C7);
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

  bool _enabled = true;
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

    _enabled = configured
        ? (rest.deliveryEnabled && rest.services.contains('Delivery'))
        : (rest.deliveryEnabled &&
            (rest.services.contains('Delivery') ||
                hasAnyRate ||
                rest.services.length <= 1));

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
        enabled: _enabled,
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
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: _DeliveryTheme.headerNavyStart,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _DeliveryTheme.headerNavyStart,
                _DeliveryTheme.headerNavyMid,
                _DeliveryTheme.headerNavyEnd,
              ],
            ),
          ),
          child: Column(
            children: [
              _DeliveryHeaderBanner(
                onBack: () => Navigator.maybePop(context),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        _DeliveryTheme.sheetTop,
                        _DeliveryTheme.sheetBottom,
                      ],
                    ),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(26),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      if (_isLoadingRemote)
                        const LinearProgressIndicator(
                          minHeight: 2.5,
                          backgroundColor: Colors.transparent,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _DeliveryTheme.brandBlue,
                          ),
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            12,
                            12,
                            12,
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
                                    const SizedBox(height: 10),
                                  ],
                                  _buildEnableDeliveryCard(),
                                  const SizedBox(height: 10),
                                  AnimatedOpacity(
                                    duration: const Duration(milliseconds: 220),
                                    opacity: _enabled ? 1.0 : 0.62,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _buildChargeTypeCard(),
                                        AnimatedCrossFade(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          sizeCurve: Curves.easeOutCubic,
                                          crossFadeState: isStandard
                                              ? CrossFadeState.showFirst
                                              : CrossFadeState.showSecond,
                                          firstChild: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              const SizedBox(height: 10),
                                              _buildDeliveryChargesCard(),
                                              const SizedBox(height: 10),
                                              _buildFreeAboveCard(),
                                            ],
                                          ),
                                          secondChild: const SizedBox.shrink(),
                                        ),
                                        const SizedBox(height: 10),
                                        _buildMaxDistanceCard(),
                                        const SizedBox(height: 10),
                                        _buildOrderTimeCard(),
                                        const SizedBox(height: 10),
                                        _buildAvailabilityCard(),
                                      ],
                                    ),
                                  ),
                                  if (!pinSaveBar) ...[
                                    const SizedBox(height: 14),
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
        color: Colors.white,
        border: const Border(
          top: BorderSide(color: _DeliveryTheme.insetBorder, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: _DeliveryTheme.ink.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + bottomInset),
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
        borderRadius: BorderRadius.circular(12),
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
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(13, 11, 13, 12),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _DeliveryTheme.cardBorder, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: _DeliveryTheme.ink.withValues(alpha: 0.035),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildInsetBox({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(10, 9, 10, 9),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _DeliveryTheme.insetBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _DeliveryTheme.insetBorder),
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    String? subtitle,
    Widget? trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Center(child: Icon(icon, color: iconColor, size: 18)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: _DeliveryTheme.ink,
                  letterSpacing: -0.25,
                  height: 1.15,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.8,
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

  Widget _buildCompactSwitch({
    required Key switchKey,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Transform.scale(
      scale: 0.84,
      child: Switch(
        key: switchKey,
        value: value,
        activeTrackColor: _DeliveryTheme.green,
        activeThumbColor: Colors.white,
        inactiveTrackColor: const Color(0xFFCBD5E1),
        inactiveThumbColor: Colors.white,
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onChanged: onChanged,
      ),
    );
  }

  Widget _buildEnableDeliveryCard() {
    return _buildSectionCard(
      padding: const EdgeInsets.fromLTRB(13, 10, 11, 10),
      child: _buildSectionHeader(
        icon: Icons.delivery_dining_rounded,
        iconBg: _DeliveryTheme.greenSoft,
        iconColor: _DeliveryTheme.green,
        title: 'Enable Delivery',
        subtitle: 'Allow customers to place delivery orders.',
        trailing: _buildCompactSwitch(
          switchKey: const ValueKey('delivery_enable_switch'),
          value: _enabled,
          onChanged: (val) => setState(() => _enabled = val),
        ),
      ),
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
            iconColor: _DeliveryTheme.violet,
            title: 'Delivery Charges Type',
            subtitle: 'Choose how you want to charge for delivery.',
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 305;
              final stdCard = _buildChargeModeTile(
                optionKey: const ValueKey('delivery_mode_standard'),
                selected: isStandard,
                icon: Icons.local_shipping_outlined,
                title: 'Standard Delivery',
                subtitle: 'Set base fee and per km charge.',
                onTap: () => setState(() => _chargeMode = 'standard'),
              );
              final freeCard = _buildChargeModeTile(
                optionKey: const ValueKey('delivery_mode_free_all'),
                selected: !isStandard,
                icon: Icons.card_giftcard_rounded,
                title: 'Free Delivery on All Orders',
                subtitle: 'No delivery charges.',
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
                    Expanded(flex: 10, child: stdCard),
                    const SizedBox(width: 8),
                    Expanded(flex: 11, child: freeCard),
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
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: optionKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? _DeliveryTheme.violetTintBg : _DeliveryTheme.insetBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? _DeliveryTheme.violet
                : const Color(0xFFDDE5F2),
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? _DeliveryTheme.violetDark : Colors.white,
                border: Border.all(
                  color: selected
                      ? _DeliveryTheme.violetDark
                      : const Color(0xFF94A3B8),
                  width: 1.4,
                ),
              ),
              child: selected
                  ? const Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
            Icon(
              icon,
              size: 17,
              color: selected ? _DeliveryTheme.violet : _DeliveryTheme.muted,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w800,
                      color: _DeliveryTheme.ink,
                      letterSpacing: -0.15,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 9.8,
                      fontWeight: FontWeight.w500,
                      color: _DeliveryTheme.muted,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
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
            icon: Icons.payments_outlined,
            iconBg: _DeliveryTheme.brandBlueSoft,
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Delivery Charges',
            subtitle: 'Set base fee and additional charge per km.',
          ),
          const SizedBox(height: 10),
          _buildInsetBox(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final sideBySide = constraints.maxWidth >= 275;
                final leftColWidth = (constraints.maxWidth - 13) * (15 / 24);
                final baseColumn = _buildBaseFeeColumn(
                  availableWidth: sideBySide ? leftColWidth : constraints.maxWidth,
                );
                final perKmColumn = _buildPerKmColumn();

                if (sideBySide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 15, child: baseColumn),
                      Container(
                        width: 1,
                        height: 54,
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        color: const Color(0xFFE2E8F0),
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
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(
                        color: Color(0xFFE2E8F0),
                        height: 1,
                      ),
                    ),
                    perKmColumn,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldLabelWithInfo(String label, String tooltip) {
    return Row(
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: tooltip,
          child: Icon(
            Icons.info_outline_rounded,
            size: 13.5,
            color: _DeliveryTheme.muted.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }

  Widget _buildBaseFeeColumn({required double availableWidth}) {
    final fieldWidth = ((availableWidth - 54) / 2).clamp(56.0, 96.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildFieldLabelWithInfo(
          'Base Fee',
          'Flat delivery fee covering up to the initial base km distance.',
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: fieldWidth,
              child: _buildNumericBox(
                fieldKey: const ValueKey('delivery_base_charge_input'),
                controller: _baseChargeCtrl,
                prefixText: _currencySymbol,
              ),
            ),
            const Text(
              'for first',
              style: TextStyle(
                fontSize: 10.8,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
            SizedBox(
              width: fieldWidth,
              child: _buildNumericBox(
                fieldKey: const ValueKey('delivery_base_distance_input'),
                controller: _baseDistanceCtrl,
                suffixText: 'km',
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
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _buildFieldLabelWithInfo(
          'Per KM Charge',
          'Extra delivery fee charged per km beyond the base distance.',
        ),
        const SizedBox(height: 6),
        _buildNumericBox(
          fieldKey: const ValueKey('delivery_per_km_input'),
          controller: _perKmChargeCtrl,
          prefixText: _currencySymbol,
          suffixText: '/ km',
        ),
      ],
    );
  }

  Widget _buildNumericBox({
    required Key fieldKey,
    required TextEditingController controller,
    String? prefixText,
    String? suffixText,
    bool enabled = true,
  }) {
    return Container(
      height: 35,
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: enabled ? _DeliveryTheme.inputBorder : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          if (prefixText != null)
            Container(
              width: 22,
              height: double.infinity,
              decoration: BoxDecoration(
                color: enabled ? _DeliveryTheme.prefixBg : const Color(0xFFE8EEF6),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(8),
                ),
                border: const Border(
                  right: BorderSide(color: _DeliveryTheme.inputBorder),
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                prefixText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: enabled
                      ? const Color(0xFF475569)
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
                fontSize: 12.8,
                fontWeight: FontWeight.w800,
                color: enabled ? _DeliveryTheme.ink : const Color(0xFF94A3B8),
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.only(
                  left: prefixText != null ? 5 : 7,
                  right: suffixText != null ? 2 : 5,
                  top: 7,
                  bottom: 7,
                ),
              ),
            ),
          ),
          if (suffixText != null)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Text(
                suffixText,
                style: const TextStyle(
                  fontSize: 10.5,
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
            iconBg: _DeliveryTheme.greenSoft,
            iconColor: _DeliveryTheme.green,
            title: 'Free Delivery Above',
            subtitle: 'Make delivery free for orders above a certain amount.',
            trailing: _buildCompactSwitch(
              switchKey: const ValueKey('delivery_free_above_switch'),
              value: _freeDeliveryEnabled,
              onChanged: (val) => setState(() => _freeDeliveryEnabled = val),
            ),
          ),
          const SizedBox(height: 9),
          _buildInsetBox(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 290;
                final inputBox = SizedBox(
                  width: narrow ? double.infinity : 122,
                  child: _buildNumericBox(
                    fieldKey: const ValueKey('delivery_free_min_input'),
                    controller: _freeMinOrderCtrl,
                    prefixText: _currencySymbol,
                    enabled: _freeDeliveryEnabled,
                  ),
                );
                final statusPill = ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _freeMinOrderCtrl,
                  builder: (context, value, _) {
                    final raw = value.text.trim();
                    final amountText = raw.isNotEmpty ? raw : '0';
                    final active = _freeDeliveryEnabled;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? _DeliveryTheme.greenTintBg
                            : Colors.white,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: active
                              ? _DeliveryTheme.greenTintBorder
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            active
                                ? Icons.check_circle_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 14.5,
                            color: active
                                ? _DeliveryTheme.green
                                : _DeliveryTheme.muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              active
                                  ? 'Free delivery on orders ≥ $_currencySymbol$amountText'
                                  : 'Enable switch to waive fee on large orders',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight:
                                    active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? _DeliveryTheme.greenDark
                                    : _DeliveryTheme.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );

                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      inputBox,
                      const SizedBox(height: 7),
                      statusPill,
                    ],
                  );
                }
                return Row(
                  children: [
                    inputBox,
                    const SizedBox(width: 8),
                    Expanded(child: statusPill),
                  ],
                );
              },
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
            iconBg: _DeliveryTheme.skyBlueSoft,
            iconColor: _DeliveryTheme.skyBlue,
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
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: hasPin
                        ? _DeliveryTheme.greenSoft
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: hasPin
                          ? _DeliveryTheme.greenTintBorder
                          : const Color(0xFFDDE5F2),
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
                              : const Color(0xFF475569),
                        ),
                      const SizedBox(width: 4),
                      Text(
                        hasPin ? 'GPS Pin ✓' : 'Pin GPS',
                        style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w700,
                          color: hasPin
                              ? _DeliveryTheme.greenDark
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          _buildInsetBox(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 5,
                          activeTrackColor: _DeliveryTheme.brandBlue,
                          inactiveTrackColor: const Color(0xFFD8E2F0),
                          thumbColor: Colors.white,
                          overlayColor:
                              _DeliveryTheme.brandBlue.withValues(alpha: 0.14),
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 8.5,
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
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Text(
                        '${_maxDistanceKm.round()} km',
                        key: const ValueKey('delivery_max_distance_badge'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1D4ED8),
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
            iconBg: _DeliveryTheme.amberSoft,
            iconColor: _DeliveryTheme.amber,
            title: 'Order Time',
            subtitle: 'Set kitchen preparation and estimated delivery duration.',
          ),
          const SizedBox(height: 10),
          _buildInsetBox(
            child: LayoutBuilder(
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
                  iconColor: _DeliveryTheme.green,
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
                        color: const Color(0xFFE2E8F0),
                      ),
                      Expanded(flex: 11, child: etaSelector),
                    ],
                  ),
                );
              },
            ),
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
                  fontSize: 11.2,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          height: 35,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(9),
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
                color: Color(0xFF475569),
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
            iconColor: _DeliveryTheme.brandBlue,
            title: 'Delivery Availability',
            subtitle: 'Choose days and hours when delivery is open.',
          ),
          const SizedBox(height: 10),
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
                  const SizedBox(width: 8),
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
            firstChild: Container(
              margin: const EdgeInsets.only(top: 10),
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
                          borderRadius: BorderRadius.circular(9),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6.5,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? _DeliveryTheme.violetDark
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: active
                                    ? _DeliveryTheme.violetDark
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
                                    : const Color(0xFF475569),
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
    return InkWell(
      key: choiceKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? _DeliveryTheme.violetTintBg : _DeliveryTheme.insetBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected
                ? _DeliveryTheme.violet
                : const Color(0xFFDDE5F2),
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? _DeliveryTheme.violetDark : Colors.white,
                border: Border.all(
                  color: selected
                      ? _DeliveryTheme.violetDark
                      : const Color(0xFF94A3B8),
                  width: 1.4,
                ),
              ),
              child: selected
                  ? const Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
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
    );
  }

  Widget _buildQuickPresetChip(String title, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: _DeliveryTheme.violetSoft.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: _DeliveryTheme.violetDark,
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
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
      height: 48,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            _DeliveryTheme.headerNavyStart,
            _DeliveryTheme.headerNavyMid,
            _DeliveryTheme.headerNavyEnd,
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF051842).withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('delivery_save_button'),
          onTap: _isSaving ? null : _handleSave,
          borderRadius: BorderRadius.circular(14),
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
                      Icon(Icons.save_outlined, color: Colors.white, size: 19),
                      SizedBox(width: 8),
                      Text(
                        'Save Settings',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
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
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 644),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Material(
                  color: Colors.white.withValues(alpha: 0.14),
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('delivery_back_button'),
                    onTap: onBack,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Delivery Settings',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.35,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        'Configure delivery options, charges and coverage for online orders.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11.2,
                          fontWeight: FontWeight.w500,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 80,
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0052FF).withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.asset(
                      'assets/images/delivery_header_art.png',
                      fit: BoxFit.cover,
                      alignment: const Alignment(0.15, 0.1),
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.delivery_dining_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    ),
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
