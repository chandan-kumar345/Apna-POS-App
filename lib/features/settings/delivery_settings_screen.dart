import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/services/location_service.dart';
import '../../core/utils/delivery_calculator.dart';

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
            backgroundColor: const Color(0xFF15803D),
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
          'Enter a minimum order amount above ₹0 for Free Delivery Above.');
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
          backgroundColor: Color(0xFF15803D),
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
    return Scaffold(
      backgroundColor: const Color(0xFF031239),
      body: Column(
        children: [
          _DeliveryHeaderBanner(
            onBack: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Container(
              decoration: const BoxDecoration(
                color: Color(0xFFF2F6FC),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  if (_isLoadingRemote)
                    const LinearProgressIndicator(
                      minHeight: 2.5,
                      backgroundColor: Color(0xFFE2E8F0),
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Color(0xFF7C3AED)),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_errorMessage != null) ...[
                                _buildErrorBanner(_errorMessage!),
                                const SizedBox(height: 12),
                              ],
                              _buildEnableDeliveryCard(),
                              const SizedBox(height: 12),
                              AnimatedOpacity(
                                duration: const Duration(milliseconds: 220),
                                opacity: _enabled ? 1.0 : 0.62,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildDeliveryChargesCard(),
                                    const SizedBox(height: 12),
                                    _buildMaxDistanceCard(),
                                    const SizedBox(height: 12),
                                    _buildOrderTimeCard(),
                                    const SizedBox(height: 12),
                                    _buildAvailabilityCard(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                              _buildSaveButton(),
                            ],
                          ),
                        ),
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

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF991B1B),
                fontSize: 12.5,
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
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECF5), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildSectionTitleRow({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    Widget? trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(child: Icon(icon, color: iconColor, size: 22)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              letterSpacing: -0.25,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );
  }

  Widget _buildEnableDeliveryCard() {
    return _buildSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      child: _buildSectionTitleRow(
        icon: Icons.delivery_dining_rounded,
        iconBg: const Color(0xFFDCFCE7),
        iconColor: const Color(0xFF16A34A),
        title: 'Enable Delivery',
        trailing: Transform.scale(
          scale: 0.92,
          child: Switch(
            key: const ValueKey('delivery_enable_switch'),
            value: _enabled,
            activeTrackColor: const Color(0xFF16A34A),
            activeThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFCBD5E1),
            inactiveThumbColor: Colors.white,
            trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
            onChanged: (val) => setState(() => _enabled = val),
          ),
        ),
      ),
    );
  }

  Widget _buildDeliveryChargesCard() {
    final isStandard = _chargeMode == 'standard';
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionTitleRow(
            icon: Icons.layers_rounded,
            iconBg: const Color(0xFFEDE9FE),
            iconColor: const Color(0xFF7C3AED),
            title: 'Delivery Charges',
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 330;
              final stdCard = _buildChargeModePill(
                optionKey: const ValueKey('delivery_mode_standard'),
                selected: isStandard,
                icon: Icons.local_shipping_outlined,
                title: 'Standard Delivery',
                onTap: () => setState(() => _chargeMode = 'standard'),
              );
              final freeCard = _buildChargeModePill(
                optionKey: const ValueKey('delivery_mode_free_all'),
                selected: !isStandard,
                icon: Icons.card_giftcard_rounded,
                title: 'Free Delivery on All Orders',
                onTap: () => setState(() => _chargeMode = 'free_all'),
              );
              if (stackCards) {
                return Column(
                  children: [stdCard, const SizedBox(height: 9), freeCard],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 10, child: stdCard),
                    const SizedBox(width: 9),
                    Expanded(flex: 11, child: freeCard),
                  ],
                ),
              );
            },
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: isStandard
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                const Divider(color: Color(0xFFEFF3F9), height: 1),
                const SizedBox(height: 11),
                _buildBaseFeeRow(),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(color: Color(0xFFEFF3F9), height: 1),
                ),
                _buildPerKmRow(),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(color: Color(0xFFEFF3F9), height: 1),
                ),
                _buildFreeAboveRow(),
              ],
            ),
            secondChild: Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 17,
                    color: Color(0xFF16A34A),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'All delivery orders within coverage get ₹0 delivery fee.',
                      style: TextStyle(
                        fontSize: 12,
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

  Widget _buildChargeModePill({
    required Key optionKey,
    required bool selected,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: optionKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF6F2FF) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? const Color(0xFF8B5CF6) : const Color(0xFFD5DDE9),
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 19,
              height: 19,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? const Color(0xFF6D28D9) : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF6D28D9)
                      : const Color(0xFF94A3B8),
                  width: 1.5,
                ),
              ),
              child: selected
                  ? const Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 12.5,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
            Icon(
              icon,
              size: 18,
              color: const Color(0xFF7C3AED),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineLabel({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Icon(icon, size: 18, color: iconColor),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactNumericField({
    required Key fieldKey,
    required TextEditingController controller,
    String? prefixText,
    String? suffixText,
    double width = 82,
    bool enabled = true,
  }) {
    return Container(
      width: width,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: enabled ? const Color(0xFFD5DCE8) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          if (prefixText != null) ...[
            Text(
              prefixText,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: enabled
                    ? const Color(0xFF475569)
                    : const Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              ],
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: enabled
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF94A3B8),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
              ),
            ),
          ),
          if (suffixText != null) ...[
            const SizedBox(width: 4),
            Text(
              suffixText,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: const Color(0xFFE2E8F0),
    );
  }

  Widget _buildBaseFeeRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 430;
        final inputs = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildCompactNumericField(
              fieldKey: const ValueKey('delivery_base_charge_input'),
              controller: _baseChargeCtrl,
              prefixText: '₹',
              width: 82,
            ),
            const Text(
              'for first',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
            _buildCompactNumericField(
              fieldKey: const ValueKey('delivery_base_distance_input'),
              controller: _baseDistanceCtrl,
              suffixText: 'km',
              width: 82,
            ),
          ],
        );

        final header = _buildInlineLabel(
          icon: Icons.moped_rounded,
          iconBg: const Color(0xFFE0F2FE),
          iconColor: const Color(0xFF0284C7),
          title: 'Base Fee',
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const SizedBox(height: 9),
              Padding(padding: const EdgeInsets.only(left: 44), child: inputs),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: header),
            _buildVerticalDivider(),
            inputs,
          ],
        );
      },
    );
  }

  Widget _buildPerKmRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 380;
        final input = _buildCompactNumericField(
          fieldKey: const ValueKey('delivery_per_km_input'),
          controller: _perKmChargeCtrl,
          prefixText: '₹',
          suffixText: '/ km',
          width: 118,
        );
        final header = _buildInlineLabel(
          icon: Icons.route_rounded,
          iconBg: const Color(0xFFEDE9FE),
          iconColor: const Color(0xFF7C3AED),
          title: 'Per KM Charge',
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const SizedBox(height: 9),
              Padding(padding: const EdgeInsets.only(left: 44), child: input),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: header),
            _buildVerticalDivider(),
            input,
          ],
        );
      },
    );
  }

  Widget _buildFreeAboveRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 430;
        final controls = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildCompactNumericField(
              fieldKey: const ValueKey('delivery_free_min_input'),
              controller: _freeMinOrderCtrl,
              prefixText: '₹',
              width: 118,
              enabled: _freeDeliveryEnabled,
            ),
            const SizedBox(width: 12),
            Transform.scale(
              scale: 0.9,
              child: Switch(
                key: const ValueKey('delivery_free_above_switch'),
                value: _freeDeliveryEnabled,
                activeTrackColor: const Color(0xFF16A34A),
                activeThumbColor: Colors.white,
                inactiveTrackColor: const Color(0xFFCBD5E1),
                inactiveThumbColor: Colors.white,
                trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
                onChanged: (val) => setState(() => _freeDeliveryEnabled = val),
              ),
            ),
          ],
        );
        final header = _buildInlineLabel(
          icon: Icons.card_giftcard_rounded,
          iconBg: const Color(0xFFDCFCE7),
          iconColor: const Color(0xFF16A34A),
          title: 'Free Delivery Above',
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const SizedBox(height: 9),
              Padding(padding: const EdgeInsets.only(left: 44), child: controls),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: header),
            _buildVerticalDivider(),
            controls,
          ],
        );
      },
    );
  }

  Widget _buildMaxDistanceCard() {
    final hasPin = _outletLat != null && _outletLng != null;
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionTitleRow(
            icon: Icons.location_on_outlined,
            iconBg: const Color(0xFFE0F2FE),
            iconColor: const Color(0xFF0284C7),
            title: 'Max Delivery Distance',
            trailing: Tooltip(
              message: hasPin
                  ? 'Outlet GPS pinned (${_outletLat!.toStringAsFixed(4)}, ${_outletLng!.toStringAsFixed(4)})'
                  : 'Pin outlet GPS coordinates for KM distance pricing',
              child: InkWell(
                onTap: _isDetectingGps ? null : _detectOutletGps,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: hasPin
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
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
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF475569),
                        ),
                      const SizedBox(width: 4),
                      Text(
                        hasPin ? 'GPS Pin ✓' : 'Pin GPS',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: hasPin
                              ? const Color(0xFF15803D)
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 5.5,
                    activeTrackColor: const Color(0xFF7C3AED),
                    inactiveTrackColor: const Color(0xFFDDE3EE),
                    thumbColor: Colors.white,
                    overlayColor:
                        const Color(0xFF7C3AED).withValues(alpha: 0.14),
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
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE9FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_maxDistanceKm.round()} km',
                  key: const ValueKey('delivery_max_distance_badge'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF6D28D9),
                  ),
                ),
              ),
            ],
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
          _buildSectionTitleRow(
            icon: Icons.access_time_rounded,
            iconBg: const Color(0xFFFEF3C7),
            iconColor: const Color(0xFFD97706),
            title: 'Order Time',
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 360;
              final prepSelector = _buildInlineTimeDropdown<int>(
                dropdownKey: const ValueKey('delivery_prep_time_dropdown'),
                icon: Icons.soup_kitchen_outlined,
                iconBg: const Color(0xFFEDE9FE),
                iconColor: const Color(0xFF7C3AED),
                label: 'Preparation Time',
                value: _prepTimeMinutes,
                items: DeliveryCalculator.preparationTimeOptions
                    .map(
                      (m) => DropdownMenuItem<int>(
                        value: m,
                        child: Text(
                          '$m minutes',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _prepTimeMinutes = v);
                },
              );

              final etaSelector = _buildInlineTimeDropdown<String>(
                dropdownKey: const ValueKey('delivery_eta_dropdown'),
                icon: Icons.delivery_dining_rounded,
                iconBg: const Color(0xFFDCFCE7),
                iconColor: const Color(0xFF16A34A),
                label: 'Delivery Time',
                value: _estimatedDeliveryTime,
                items: DeliveryCalculator.estimatedDeliveryTimeOptions
                    .map(
                      (eta) => DropdownMenuItem<String>(
                        value: eta,
                        child: Text(
                          eta,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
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
                    const SizedBox(height: 12),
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
                      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      color: const Color(0xFFE2E8F0),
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

  Widget _buildInlineTimeDropdown<T>({
    required Key dropdownKey,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          width: 34,
          height: 36,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(child: Icon(icon, size: 18, color: iconColor)),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 5),
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFD5DCE8)),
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
                      size: 19,
                    ),
                    items: items,
                    onChanged: onChanged,
                  ),
                ),
              ),
            ],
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
          _buildSectionTitleRow(
            icon: Icons.calendar_today_rounded,
            iconBg: const Color(0xFFDBEAFE),
            iconColor: const Color(0xFF2563EB),
            title: 'Delivery Availability',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _buildRadioChoice(
                choiceKey: const ValueKey('delivery_avail_all'),
                selected: !isCustom,
                label: 'All Days (24/7)',
                onTap: () => setState(() => _availabilityMode = 'all_days'),
              ),
              _buildRadioChoice(
                choiceKey: const ValueKey('delivery_avail_custom'),
                selected: isCustom,
                label: 'Custom Days & Time',
                onTap: () => setState(() => _availabilityMode = 'custom'),
              ),
            ],
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: isCustom
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 13),
                const Divider(color: Color(0xFFEFF3F8), height: 1),
                const SizedBox(height: 11),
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
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildQuickPresetLink('All', () {
                            setState(() => _availableDays =
                                List.of(DeliveryCalculator.allDays));
                          }),
                          _buildQuickPresetLink('Weekdays', () {
                            setState(() => _availableDays = [
                                  'Mon',
                                  'Tue',
                                  'Wed',
                                  'Thu',
                                  'Fri'
                                ]);
                          }),
                          _buildQuickPresetLink('Weekends', () {
                            setState(() => _availableDays = ['Sat', 'Sun']);
                          }),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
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
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active
                                ? const Color(0xFF6D28D9)
                                : const Color(0xFFD5DCE8),
                          ),
                        ),
                        child: Text(
                          day,
                          style: TextStyle(
                            fontSize: 12,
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildTimeButton(
                        buttonKey: const ValueKey('delivery_start_time_btn'),
                        label: 'Open From',
                        timeText: _startTime,
                        onTap: () => _pickScheduleTime(isStart: true),
                      ),
                    ),
                    const SizedBox(width: 10),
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
            secondChild: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildRadioChoice({
    required Key choiceKey,
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: choiceKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF7C3AED)
                      : const Color(0xFF94A3B8),
                  width: selected ? 2.0 : 1.5,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF7C3AED),
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF334155),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickPresetLink(String title, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF6D28D9),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: const Color(0xFFD5DCE8)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.schedule_rounded,
              size: 16,
              color: Color(0xFF2563EB),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  Text(
                    timeText,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.edit_outlined,
              size: 14,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSaveButton() {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF051842), Color(0xFF0B2863)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A1E4A).withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('delivery_save_button'),
          onTap: _isSaving ? null : _handleSave,
          borderRadius: BorderRadius.circular(16),
          child: Center(
            child: _isSaving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_rounded, color: Colors.white, size: 21),
                      SizedBox(width: 8),
                      Text(
                        'Save Settings',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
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
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF031239),
            Color(0xFF061E54),
            Color(0xFF082463),
          ],
        ),
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          // Right-aligned 3D vector scooter delivery artwork blended softly on the left edge
          Positioned(
            right: 0,
            top: 2,
            bottom: 0,
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                ],
                stops: [0.0, 0.24, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: Image.asset(
                'assets/images/delivery_header_art.png',
                fit: BoxFit.fitHeight,
                alignment: Alignment.bottomRight,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 124, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const ValueKey('delivery_back_button'),
                      onPressed: onBack,
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Expanded(
                      child: Text(
                        'Delivery Settings',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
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
