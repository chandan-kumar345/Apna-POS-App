import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_service.dart';

/// Shared Light-Porcelain Neumorphic design tokens matching the Security / Manager PIN UI.
abstract final class _SecurityTheme {
  static const Color pageTop = Color(0xFFEDF4FC);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF6FAFF);
  static const Color sunkenSurface = Color(0xFFEEF3FB);
  static const Color sunkenBorder = Color(0xFFD5E1F2);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);

  static const Color cobaltStart = Color(0xFF0A66FF);
  static const Color cobaltEnd = Color(0xFF2889FF);
  static const Color brandBlue = Color(0xFF156EF5);
  static const Color selectedTintTop = Color(0xFFEBF4FF);
  static const Color selectedTintBottom = Color(0xFFF7FBFF);
  static const Color selectedBorder = Color(0xFF3B82F6);

  static const Color lavenderBg = Color(0xFFF3EEFF);
  static const Color lavenderBorder = Color(0xFFE4D8FE);
  static const Color lavenderInk = Color(0xFF7C3AED);

  static const Color amberBg = Color(0xFFFFFBEB);
  static const Color amberBorder = Color(0xFFF5E6C8);
  static const Color amberBadgeBg = Color(0xFFFEF3C7);
  static const Color amberInk = Color(0xFFD97706);

  static const Color green = Color(0xFF16A34A);
  static const Color greenPillBg = Color(0xFFDCFCE7);
  static const Color greenDark = Color(0xFF15803D);

  static const Color dangerInk = Color(0xFFDC2626);
  static const Color dangerBg = Color(0xFFFEE2E2);

  static List<BoxShadow> get cardShadows => [
        BoxShadow(
          color: const Color(0xFFB8CBE4).withValues(alpha: 0.40),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.94),
          blurRadius: 8,
          offset: const Offset(-2, -2),
        ),
      ];

  static List<BoxShadow> get softShadows => [
        BoxShadow(
          color: const Color(0xFFB9CCE6).withValues(alpha: 0.34),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.96),
          blurRadius: 6,
          offset: const Offset(-2, -2),
        ),
      ];

  static List<BoxShadow> get cobaltShadows => [
        BoxShadow(
          color: cobaltStart.withValues(alpha: 0.30),
          blurRadius: 12,
          offset: const Offset(0, 5),
        ),
      ];

  static ThemeData lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: cobaltStart,
        brightness: Brightness.light,
        surface: Colors.white,
        onSurface: ink,
      ),
      scaffoldBackgroundColor: pageTop,
      canvasColor: Colors.white,
      cardColor: Colors.white,
      iconTheme: const IconThemeData(color: ink),
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        textStyle: TextStyle(
          color: ink,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AccessFeatureSpec {
  final String key;
  final String title;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;

  const _AccessFeatureSpec({
    required this.key,
    required this.title,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
  });
}

const List<_AccessFeatureSpec> _kAccessFeatureSpecs = [
  _AccessFeatureSpec(
    key: 'view_reports',
    title: 'View Reports',
    icon: Icons.bar_chart_rounded,
    iconBg: Color(0xFFE6F0FF),
    iconColor: Color(0xFF1D62E8),
  ),
  _AccessFeatureSpec(
    key: 'inventory_menu',
    title: 'Inventory & Menu',
    icon: Icons.inventory_2_outlined,
    iconBg: Color(0xFFF1EAFE),
    iconColor: Color(0xFF7C3AED),
  ),
  _AccessFeatureSpec(
    key: 'payments_settlement',
    title: 'Payments & Settlement',
    icon: Icons.currency_rupee_rounded,
    iconBg: Color(0xFFE4F8EB),
    iconColor: Color(0xFF16A34A),
  ),
  _AccessFeatureSpec(
    key: 'offers_discounts',
    title: 'Offers & Discounts',
    icon: Icons.local_offer_outlined,
    iconBg: Color(0xFFFCE8F3),
    iconColor: Color(0xFFDB2777),
  ),
  _AccessFeatureSpec(
    key: 'printer_settings',
    title: 'Printer Settings',
    icon: Icons.print_outlined,
    iconBg: Color(0xFFFFF3E0),
    iconColor: Color(0xFFD97706),
  ),
  _AccessFeatureSpec(
    key: 'void_refund',
    title: 'Void / Refund',
    icon: Icons.delete_outline_rounded,
    iconBg: Color(0xFFFEE8E8),
    iconColor: Color(0xFFDC2626),
  ),
  _AccessFeatureSpec(
    key: 'app_settings',
    title: 'App Settings',
    icon: Icons.settings_outlined,
    iconBg: Color(0xFFE6F4FE),
    iconColor: Color(0xFF0284C7),
  ),
  _AccessFeatureSpec(
    key: 'user_staff_management',
    title: 'User & Staff Management',
    icon: Icons.manage_accounts_outlined,
    iconBg: Color(0xFFF3EBFF),
    iconColor: Color(0xFF7C3AED),
  ),
];

/// Redesigned Light-Porcelain Neumorphism Security / Manager PIN screen
/// with responsive wrapped layout, PIN configuration, Biometric & Auto-Lock
/// preferences, module access control grid, role access test, and audit logs.
class SecurityPinSettingsScreen extends StatefulWidget {
  final DatabaseService? databaseService;

  const SecurityPinSettingsScreen({super.key, this.databaseService});

  @override
  State<SecurityPinSettingsScreen> createState() =>
      _SecurityPinSettingsScreenState();
}

class _SecurityPinSettingsScreenState extends State<SecurityPinSettingsScreen> {
  late final DatabaseService _db = widget.databaseService ?? DatabaseService();

  late final TextEditingController _pinCtrl;
  late final TextEditingController _verifyPinCtrl;
  final FocusNode _pinFocusNode = FocusNode();

  int _activeTab = 0; // 0: Set PIN, 1: Manage Access, 2: Access Logs
  String _pinType = 'auto'; // 'auto' | 'custom'
  bool _obscurePin = true;
  bool _biometricEnabled = true;
  int _autoLockMinutes = 5;
  late Map<String, bool> _accessControls;
  List<Map<String, dynamic>> _accessLogs = [];
  bool? _verifyResult;

  bool _isSaving = false;
  String? _errorMessage;

  static const List<(int, String)> _autoLockOptions = [
    (0, 'Off'),
    (1, '1 Min'),
    (5, '5 Min'),
    (15, '15 Min'),
    (30, '30 Min'),
  ];

  @override
  void initState() {
    super.initState();
    final sec = _db.getSecuritySettings();
    _pinType = sec['pinType'] == 'custom' ? 'custom' : 'auto';
    _biometricEnabled = sec['biometricEnabled'] != false;
    _autoLockMinutes = (sec['autoLockMinutes'] as num?)?.toInt() ?? 5;
    _accessControls = Map<String, bool>.from(
      (sec['accessControls'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v == true),
          ) ??
          DatabaseService.defaultPinAccessControls,
    );
    _accessLogs = _db.getSecurityAccessLogs();
    _pinCtrl = TextEditingController(text: _db.managerPin);
    _verifyPinCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _verifyPinCtrl.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  void _generateRandomPin() {
    final nextPin = (1000 + Random().nextInt(9000)).toString();
    setState(() {
      _pinType = 'auto';
      _pinCtrl.text = nextPin;
      _errorMessage = null;
    });
  }

  void _selectPinType(String type) {
    if (type == 'auto') {
      _generateRandomPin();
    } else {
      setState(() {
        _pinType = 'custom';
        _obscurePin = false;
        _errorMessage = null;
      });
      _pinFocusNode.requestFocus();
    }
  }

  void _handleChangePinTap() {
    if (_pinType == 'auto') {
      _generateRandomPin();
      _showToast('New random PIN generated. Tap Save Settings to apply.');
    } else {
      setState(() {
        _obscurePin = false;
        _errorMessage = null;
      });
      _pinCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _pinCtrl.text.length,
      );
      _pinFocusNode.requestFocus();
    }
  }

  Future<void> _saveSettings() async {
    if (_isSaving) return;
    final cleanPin = _pinCtrl.text.trim();
    if (cleanPin.length != 4 || int.tryParse(cleanPin) == null) {
      setState(() {
        _activeTab = 0;
        _errorMessage = 'PIN must be exactly 4 numeric digits';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final previousPin = _db.managerPin;
      await _db.updateManagerPin(cleanPin);
      await _db.saveSecuritySettings(
        pinType: _pinType,
        biometricEnabled: _biometricEnabled,
        autoLockMinutes: _autoLockMinutes,
        accessControls: _accessControls,
      );

      final protectedCount = _accessControls.values.where((v) => v).length;
      final pinDetail = previousPin != cleanPin
          ? 'PIN updated (${_pinType == 'auto' ? 'Auto Generate' : 'Custom'}) • $protectedCount/${_kAccessFeatureSpecs.length} modules protected'
          : 'Security settings updated • Biometric: ${_biometricEnabled ? 'ON' : 'OFF'}, Auto Lock: ${_autoLockLabel(_autoLockMinutes)}';

      await _db.recordSecurityAccessLog(
        action: previousPin != cleanPin ? 'Manager PIN Updated' : 'Security Policy Saved',
        detail: pinDetail,
        actorName: _db.currentUser?.name.trim().isNotEmpty == true
            ? _db.currentUser!.name.trim()
            : 'Owner / Manager',
        success: true,
      );

      if (!mounted) return;
      setState(() {
        _accessLogs = _db.getSecurityAccessLogs();
        _isSaving = false;
      });
      _showToast('Manager PIN & security settings saved!');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Unable to save security settings: $e';
      });
    }
  }

  String _autoLockLabel(int minutes) {
    for (final opt in _autoLockOptions) {
      if (opt.$1 == minutes) return opt.$2;
    }
    return '$minutes Min';
  }

  void _showToast(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor:
            isError ? _SecurityTheme.dangerInk : _SecurityTheme.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final pinBottomCta = screenHeight >= 480;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Theme(
        data: _SecurityTheme.lightTheme(),
        child: Scaffold(
          backgroundColor: _SecurityTheme.pageTop,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _SecurityTheme.pageTop,
                  _SecurityTheme.pageMid,
                  _SecurityTheme.pageBottom,
                ],
              ),
            ),
            child: Column(
              children: [
                _SecurityHeaderBanner(onBack: () => Navigator.maybePop(context)),
                Expanded(
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: Column(
                      children: [
                        if (pinBottomCta)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 620),
                                child: _buildSegmentedTabBar(),
                              ),
                            ),
                          ),
                        Expanded(
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: EdgeInsets.fromLTRB(
                              12,
                              pinBottomCta ? 8 : 10,
                              12,
                              pinBottomCta ? 12 : 18,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 620),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (!pinBottomCta) ...[
                                      _buildSegmentedTabBar(),
                                      const SizedBox(height: 12),
                                    ],
                                    if (_errorMessage != null) ...[
                                      _buildErrorBanner(_errorMessage!),
                                      const SizedBox(height: 10),
                                    ],
                                    if (_activeTab == 0) ...[
                                      _buildManagerPinCard(),
                                      const SizedBox(height: 11),
                                      _buildPreferencesRow(),
                                      const SizedBox(height: 11),
                                      _buildAccessControlCard(),
                                    ] else if (_activeTab == 1) ...[
                                      _buildManageAccessTab(),
                                    ] else ...[
                                      _buildAccessLogsTab(),
                                    ],
                                    if (!pinBottomCta) ...[
                                      const SizedBox(height: 14),
                                      _buildSaveSettingsButton(),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (pinBottomCta) _buildStickyBottomBar(context),
                      ],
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

  Widget _buildSegmentedTabBar() {
    final tabs = [
      (0, 'Set PIN', Icons.vpn_key_outlined),
      (1, 'Manage Access', Icons.groups_outlined),
      (2, 'Access Logs', Icons.assignment_outlined),
    ];

    Widget buildTabPill(int idx, String label, IconData icon) {
      final selected = _activeTab == idx;
      return InkWell(
        onTap: () => setState(() {
          _activeTab = idx;
          _errorMessage = null;
        }),
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: selected
                  ? const [_SecurityTheme.cobaltEnd, _SecurityTheme.cobaltStart]
                  : const [_SecurityTheme.cardTop, Color(0xFFF3F7FE)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? Colors.transparent : Colors.white,
              width: 1.3,
            ),
            boxShadow: selected
                ? _SecurityTheme.cobaltShadows
                : _SecurityTheme.softShadows,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? Colors.white : _SecurityTheme.inkSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : _SecurityTheme.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 310) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in tabs) buildTabPill(t.$1, t.$2, t.$3),
            ],
          );
        }
        return Row(
          children: [
            for (int i = 0; i < tabs.length; i++) ...[
              Expanded(child: buildTabPill(tabs[i].$1, tabs[i].$2, tabs[i].$3)),
              if (i < tabs.length - 1) const SizedBox(width: 8),
            ],
          ],
        );
      },
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _SecurityTheme.dangerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: _SecurityTheme.dangerInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF991B1B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(14, 14, 14, 14),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_SecurityTheme.cardTop, _SecurityTheme.cardBottom],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: _SecurityTheme.cardShadows,
      ),
      child: child,
    );
  }

  Widget _buildCardHeaderBadge({
    required IconData icon,
    required Color bgColor,
    required Color iconColor,
  }) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white, width: 1.2),
        boxShadow: _SecurityTheme.softShadows,
      ),
      child: Icon(icon, color: iconColor, size: 20),
    );
  }

  Widget _buildManagerPinCard() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildCardHeaderBadge(
                icon: Icons.lock_rounded,
                bgColor: const Color(0xFFE7EDFF),
                iconColor: const Color(0xFF315CE6),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Manager PIN',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _SecurityTheme.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(height: 1.5),
                    Text(
                      'Create or change the manager PIN to access secure features.',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: _SecurityTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'PIN Type',
            style: TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.w800,
              color: _SecurityTheme.ink,
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final columns = constraints.maxWidth >= 280 ? 2 : 1;
              final tileW =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  SizedBox(
                    width: tileW,
                    child: _PinTypeOptionPill(
                      label: 'Auto Generate',
                      icon: Icons.auto_awesome_outlined,
                      selected: _pinType == 'auto',
                      onTap: () => _selectPinType('auto'),
                    ),
                  ),
                  SizedBox(
                    width: tileW,
                    child: _PinTypeOptionPill(
                      label: 'Set Custom PIN',
                      icon: Icons.edit_outlined,
                      selected: _pinType == 'custom',
                      onTap: () => _selectPinType('custom'),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          const Text(
            'Enter 4-Digit PIN',
            style: TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.w800,
              color: _SecurityTheme.ink,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _SecurityTheme.sunkenSurface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: _SecurityTheme.sunkenBorder,
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  color: _SecurityTheme.inkSecondary,
                  size: 19,
                ),
                const SizedBox(width: 10),
                Container(
                  width: 1,
                  height: 22,
                  color: const Color(0xFFD2DCEB),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _pinCtrl,
                    focusNode: _pinFocusNode,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    obscureText: _obscurePin,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    onChanged: (_) {
                      if (_pinType == 'auto') {
                        setState(() => _pinType = 'custom');
                      } else if (_errorMessage != null) {
                        setState(() => _errorMessage = null);
                      }
                    },
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: _SecurityTheme.ink,
                      letterSpacing: 10,
                    ),
                    decoration: const InputDecoration(
                      counterText: '',
                      hintText: '••••',
                      hintStyle: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 20,
                        letterSpacing: 10,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                  onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _obscurePin
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19,
                    color: _SecurityTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
                decoration: BoxDecoration(
                  color: _SecurityTheme.greenPillBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(
                        color: _SecurityTheme.green,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 10.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Active PIN: ${_db.managerPin}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _SecurityTheme.greenDark,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: _handleChangePinTap,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Color(0xFFF2F7FE)],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFFD5E1F2),
                      width: 1.1,
                    ),
                    boxShadow: _SecurityTheme.softShadows,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sync_rounded,
                        size: 15,
                        color: _SecurityTheme.brandBlue,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Change PIN',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _SecurityTheme.brandBlue,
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

  Widget _buildPreferencesRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final twoCol = constraints.maxWidth >= 310;
        final cardW =
            twoCol ? (constraints.maxWidth - spacing) / 2 : constraints.maxWidth;

        final biometricCard = SizedBox(
          width: cardW,
          child: Container(
            constraints: const BoxConstraints(minHeight: 74),
            padding: EdgeInsets.symmetric(
              horizontal: twoCol ? 9 : 11,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFFFFF), Color(0xFFF8FAFF)],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white, width: 1.4),
              boxShadow: _SecurityTheme.softShadows,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: twoCol ? 30 : 34,
                  height: twoCol ? 30 : 34,
                  decoration: BoxDecoration(
                    color: _SecurityTheme.lavenderBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _SecurityTheme.lavenderBorder),
                  ),
                  child: Icon(
                    Icons.fingerprint_rounded,
                    color: _SecurityTheme.lavenderInk,
                    size: twoCol ? 17 : 19,
                  ),
                ),
                SizedBox(width: twoCol ? 6 : 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Biometric Login',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _SecurityTheme.ink,
                        ),
                      ),
                      SizedBox(height: 1.5),
                      Text(
                        'Allow fingerprint login (if supported).',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.8,
                          height: 1.2,
                          color: _SecurityTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                _PorcelainSecuritySwitch(
                  value: _biometricEnabled,
                  onChanged: (v) => setState(() => _biometricEnabled = v),
                ),
              ],
            ),
          ),
        );

        final autoLockCard = SizedBox(
          width: cardW,
          child: Container(
            constraints: const BoxConstraints(minHeight: 74),
            padding: EdgeInsets.symmetric(
              horizontal: twoCol ? 9 : 11,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFFFFF), _SecurityTheme.amberBg],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _SecurityTheme.amberBorder, width: 1.1),
              boxShadow: _SecurityTheme.softShadows,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: twoCol ? 30 : 34,
                  height: twoCol ? 30 : 34,
                  decoration: BoxDecoration(
                    color: _SecurityTheme.amberBadgeBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _SecurityTheme.amberBorder),
                  ),
                  child: Icon(
                    Icons.access_time_rounded,
                    color: _SecurityTheme.amberInk,
                    size: twoCol ? 16.5 : 18.5,
                  ),
                ),
                SizedBox(width: twoCol ? 6 : 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Auto Lock',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _SecurityTheme.ink,
                        ),
                      ),
                      SizedBox(height: 1.5),
                      Text(
                        'Automatically log out after inactivity.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.8,
                          height: 1.2,
                          color: _SecurityTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  constraints: BoxConstraints(maxWidth: twoCol ? 64 : 92),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFDCE5F2)),
                    boxShadow: _SecurityTheme.softShadows,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value:
                            _autoLockOptions.any((o) => o.$1 == _autoLockMinutes)
                                ? _autoLockMinutes
                                : 5,
                        isDense: true,
                        iconSize: 16,
                        dropdownColor: Colors.white,
                        iconEnabledColor: _SecurityTheme.inkSecondary,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: _SecurityTheme.ink,
                        ),
                        items: [
                          for (final opt in _autoLockOptions)
                            DropdownMenuItem<int>(
                              value: opt.$1,
                              child: Text(
                                opt.$2,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _SecurityTheme.ink,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (next) {
                          if (next != null) {
                            setState(() => _autoLockMinutes = next);
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [biometricCard, autoLockCard],
        );
      },
    );
  }

  Widget _buildAccessControlCard() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildCardHeaderBadge(
                icon: Icons.layers_rounded,
                bgColor: const Color(0xFFEEF2FF),
                iconColor: const Color(0xFF4F46E5),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PIN Access Control',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _SecurityTheme.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(height: 1.5),
                    Text(
                      'Choose which features require the manager PIN.',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: _SecurityTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 9.0;
              final cols = constraints.maxWidth >= 290 ? 2 : 1;
              final tileW =
                  (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final spec in _kAccessFeatureSpecs)
                    SizedBox(
                      width: tileW,
                      child: _AccessFeatureTile(
                        spec: spec,
                        checked: _accessControls[spec.key] == true,
                        onTap: () {
                          setState(() {
                            _accessControls[spec.key] =
                                !(_accessControls[spec.key] == true);
                          });
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildManageAccessTab() {
    final enabledCount = _accessControls.values.where((v) => v).length;
    final staff = _db.registeredUsers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _buildCardHeaderBadge(
                    icon: Icons.verified_user_rounded,
                    bgColor: const Color(0xFFE7EDFF),
                    iconColor: _SecurityTheme.cobaltStart,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Quick PIN Verification',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: _SecurityTheme.ink,
                          ),
                        ),
                        Text(
                          '$enabledCount of ${_kAccessFeatureSpecs.length} protected features require Manager PIN.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: _SecurityTheme.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 170,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: _SecurityTheme.sunkenSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _SecurityTheme.sunkenBorder),
                      ),
                      child: TextField(
                        controller: _verifyPinCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        obscureText: true,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _SecurityTheme.ink,
                          letterSpacing: 6,
                        ),
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: 'PIN',
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () async {
                      final entered = _verifyPinCtrl.text.trim();
                      final ok = _db.verifyManagerPin(entered);
                      await _db.recordSecurityAccessLog(
                        action: ok ? 'PIN Check Passed' : 'PIN Check Failed',
                        detail: ok
                            ? 'Verified Manager PIN cleanly from Manage Access'
                            : 'Invalid PIN attempt blocked',
                        success: ok,
                      );
                      if (!mounted) return;
                      setState(() {
                        _verifyResult = ok;
                        _accessLogs = _db.getSecurityAccessLogs();
                      });
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            _SecurityTheme.cobaltEnd,
                            _SecurityTheme.cobaltStart,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: _SecurityTheme.cobaltShadows,
                      ),
                      child: const Text(
                        'Verify PIN',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_verifyResult != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: _verifyResult!
                        ? _SecurityTheme.greenPillBg
                        : _SecurityTheme.dangerBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _verifyResult!
                        ? 'Authorized: Entered PIN matches active Manager PIN.'
                        : 'Denied: Entered PIN did not match active Manager PIN.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _verifyResult!
                          ? _SecurityTheme.greenDark
                          : _SecurityTheme.dangerInk,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 11),
        _buildSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  const Text(
                    'Role Override & Staff Access',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: _SecurityTheme.ink,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            for (final k in _accessControls.keys) {
                              _accessControls[k] = true;
                            }
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _SecurityTheme.brandBlue,
                          side: const BorderSide(
                            color: _SecurityTheme.sunkenBorder,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text(
                          'Lock All',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _accessControls = Map<String, bool>.from(
                              DatabaseService.defaultPinAccessControls,
                            );
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _SecurityTheme.inkSecondary,
                          side: const BorderSide(
                            color: _SecurityTheme.sunkenBorder,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text(
                          'Default Rules',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (staff.isEmpty)
                const Text(
                  'Owner & Managers hold the master PIN shown in Set PIN. Cashiers and billing staff are prompted for the Manager PIN whenever performing protected actions.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: _SecurityTheme.muted,
                  ),
                )
              else
                Column(
                  children: [
                    for (final member in staff.take(6))
                      Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: _SecurityTheme.sunkenSurface,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: _SecurityTheme.sunkenBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    member.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: _SecurityTheme.ink,
                                    ),
                                  ),
                                  Text(
                                    member.role,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: _SecurityTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _SecurityTheme.sunkenBorder,
                                ),
                              ),
                              child: Text(
                                member.role.toLowerCase().contains('owner') ||
                                        member.role
                                            .toLowerCase()
                                            .contains('admin')
                                    ? 'Full Access'
                                    : 'PIN Protected',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: _SecurityTheme.brandBlue,
                                ),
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
      ],
    );
  }

  Widget _buildAccessLogsTab() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildCardHeaderBadge(
                icon: Icons.history_rounded,
                bgColor: const Color(0xFFE7EDFF),
                iconColor: _SecurityTheme.brandBlue,
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Security & PIN Access Logs',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: _SecurityTheme.ink,
                      ),
                    ),
                    Text(
                      'Recent PIN updates and authorization checks.',
                      style: TextStyle(
                        fontSize: 11,
                        color: _SecurityTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_accessLogs.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _SecurityTheme.sunkenSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _SecurityTheme.sunkenBorder),
              ),
              child: const Column(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 28,
                    color: _SecurityTheme.muted,
                  ),
                  SizedBox(height: 6),
                  Text(
                    'No security activity logged yet',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: _SecurityTheme.ink,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Saving a new Manager PIN or verifying access will record events here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _SecurityTheme.muted,
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (final log in _accessLogs) ...[
                  _buildLogEntryCard(log),
                  const SizedBox(height: 8),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildLogEntryCard(Map<String, dynamic> log) {
    final success = log['success'] != false;
    final parsedTime = log['timestamp'] != null
        ? DateTime.tryParse(log['timestamp'].toString())
        : null;
    final timeStr = parsedTime != null
        ? DateFormat('dd MMM, hh:mm a').format(parsedTime.toLocal())
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: _SecurityTheme.sunkenSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _SecurityTheme.sunkenBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color:
                  success ? _SecurityTheme.greenPillBg : _SecurityTheme.dangerBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              success ? Icons.check_rounded : Icons.close_rounded,
              size: 16,
              color: success
                  ? _SecurityTheme.greenDark
                  : _SecurityTheme.dangerInk,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      log['action']?.toString() ?? 'Security Event',
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        color: _SecurityTheme.ink,
                      ),
                    ),
                    if (timeStr.isNotEmpty)
                      Text(
                        timeStr,
                        style: const TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.w600,
                          color: _SecurityTheme.muted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  log['detail']?.toString() ?? '',
                  style: const TextStyle(
                    fontSize: 11,
                    color: _SecurityTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBottomBar(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _SecurityTheme.pageMid.withValues(alpha: 0.0),
            _SecurityTheme.pageBottom.withValues(alpha: 0.94),
            _SecurityTheme.pageBottom,
          ],
        ),
      ),
      padding: EdgeInsets.fromLTRB(14, 6, 14, 12 + bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: _buildSaveSettingsButton(),
        ),
      ),
    );
  }

  Widget _buildSaveSettingsButton() {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_SecurityTheme.cobaltEnd, _SecurityTheme.cobaltStart],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: _SecurityTheme.cobaltShadows,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _isSaving ? null : _saveSettings,
          borderRadius: BorderRadius.circular(24),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isSaving)
                  const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                const SizedBox(width: 8),
                Text(
                  _isSaving ? 'Saving...' : 'Save Settings',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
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

/// Top curved Light-Porcelain Sky scenic banner matching the 3D shield artwork,
/// raised circular back button, crisp title/subtitle, and curved bottom corners.
class _SecurityHeaderBanner extends StatelessWidget {
  final VoidCallback onBack;

  const _SecurityHeaderBanner({required this.onBack});

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    const headerRadius = BorderRadius.vertical(bottom: Radius.circular(28));

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF6FAFF),
            Color(0xFFFFFFFF),
            Color(0xFFDCEBFE),
          ],
          stops: [0.0, 0.45, 1.0],
        ),
        borderRadius: headerRadius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.92),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFAEC5E2).withValues(alpha: 0.34),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        key: const ValueKey('security_header_banner_clip'),
        borderRadius: headerRadius,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth;
            final bool isNarrow = w < 350;
            final double contentHeight = isNarrow ? 92 : 98;
            final double totalHeight = topPad + contentHeight;
            final double artSize = isNarrow ? 72 : (w > 540 ? 96 : 86);
            final double horizontalInset = w > 660 ? (w - 620) / 2 : 14.0;
            final double textRightReserve = artSize + 18;

            return SizedBox(
              width: double.infinity,
              height: totalHeight,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _SecurityHeaderWavePainter(
                        topPad: topPad,
                        waveFlatEndX: w - artSize - 18,
                        waveTopEndX: w - artSize + 12,
                      ),
                    ),
                  ),
                  Positioned(
                    right: w > 660 ? horizontalInset : 10,
                    top: topPad + 4,
                    bottom: 4,
                    child: Center(
                      child: SizedBox(
                        key: const ValueKey('security_header_art_box'),
                        width: artSize,
                        height: artSize,
                        child: Image.asset(
                          'assets/images/security_shield_3d.png',
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, _, _) => Container(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              Icons.security_rounded,
                              size: 40,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: horizontalInset,
                    right: (w > 660 ? horizontalInset : 0) + textRightReserve,
                    top: topPad + 6,
                    bottom: 8,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Tooltip(
                          message: 'Back',
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const ValueKey('security_back_button'),
                              onTap: onBack,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFFFFFFFF),
                                      Color(0xFFF0F5FC),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.5,
                                  ),
                                  boxShadow: _SecurityTheme.softShadows,
                                ),
                                child: const Icon(
                                  Icons.arrow_back_rounded,
                                  color: _SecurityTheme.ink,
                                  size: 18.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Security / Manager PIN',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: _SecurityTheme.ink,
                                    letterSpacing: -0.35,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                              SizedBox(height: 3.5),
                              Text(
                                'Set and manage a secure PIN to access manager features.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: _SecurityTheme.inkSecondary,
                                  height: 1.24,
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
          },
        ),
      ),
    );
  }
}

class _SecurityHeaderWavePainter extends CustomPainter {
  final double topPad;
  final double waveFlatEndX;
  final double waveTopEndX;

  const _SecurityHeaderWavePainter({
    required this.topPad,
    required this.waveFlatEndX,
    required this.waveTopEndX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final flatY = size.height;
    final flatEnd = waveFlatEndX.clamp(80.0, size.width);
    final topEnd = waveTopEndX.clamp(flatEnd + 24, size.width);

    // Subtle sky-blue horizon wave beneath left/center
    final whiteWave = Path()
      ..moveTo(0, 0)
      ..lineTo(topEnd, 0)
      ..cubicTo(
        topEnd - 22,
        flatY * 0.36,
        flatEnd + 24,
        flatY,
        flatEnd,
        flatY,
      )
      ..lineTo(0, flatY)
      ..close();

    final wavePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFFFFF), Color(0xFFF6FAFF)],
      ).createShader(Rect.fromLTWH(0, 0, topEnd, flatY));
    canvas.drawPath(whiteWave, wavePaint);

    // Top-left vivid cobalt accent corner swoosh (matching mockup aesthetic)
    final cornerSwoosh = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.25, 0)
      ..cubicTo(
        size.width * 0.14,
        topPad + 14,
        size.width * 0.06,
        topPad + 22,
        0,
        topPad + 30,
      )
      ..close();

    final swooshPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0A66FF), Color(0xFF60A5FA)],
      ).createShader(Rect.fromLTWH(0, 0, size.width * 0.28, topPad + 32));
    canvas.drawPath(cornerSwoosh, swooshPaint);
  }

  @override
  bool shouldRepaint(covariant _SecurityHeaderWavePainter oldDelegate) {
    return oldDelegate.topPad != topPad ||
        oldDelegate.waveFlatEndX != waveFlatEndX ||
        oldDelegate.waveTopEndX != waveTopEndX;
  }
}

class _PinTypeOptionPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PinTypeOptionPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: selected
                ? const [
                    _SecurityTheme.selectedTintTop,
                    _SecurityTheme.selectedTintBottom,
                  ]
                : const [_SecurityTheme.cardTop, Color(0xFFF3F7FE)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? _SecurityTheme.selectedBorder
                : const Color(0xFFD5E1F2),
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: _SecurityTheme.softShadows,
        ),
        child: Row(
          children: [
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? _SecurityTheme.brandBlue
                      : const Color(0xFF94A3B8),
                  width: 1.8,
                ),
                color: Colors.white,
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: _SecurityTheme.brandBlue,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
            Icon(
              icon,
              size: 16,
              color: selected
                  ? _SecurityTheme.brandBlue
                  : _SecurityTheme.inkSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: _SecurityTheme.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccessFeatureTile extends StatelessWidget {
  final _AccessFeatureSpec spec;
  final bool checked;
  final VoidCallback onTap;

  const _AccessFeatureTile({
    required this.spec,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFFFFF), Color(0xFFF3F7FE)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: checked ? const Color(0xFFD6E4FA) : const Color(0xFFE2E8F0),
            width: 1.1,
          ),
          boxShadow: _SecurityTheme.softShadows,
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: spec.iconBg,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(spec.icon, color: spec.iconColor, size: 16.5),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                spec.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.4,
                  fontWeight: FontWeight.w700,
                  height: 1.18,
                  color: _SecurityTheme.ink,
                ),
              ),
            ),
            const SizedBox(width: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: checked ? _SecurityTheme.brandBlue : Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: checked
                      ? _SecurityTheme.brandBlue
                      : const Color(0xFFCBD5E1),
                  width: 1.5,
                ),
              ),
              child: checked
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _PorcelainSecuritySwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PorcelainSecuritySwitch({
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 42,
        height: 24,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: value
                ? const [_SecurityTheme.cobaltEnd, _SecurityTheme.cobaltStart]
                : const [Color(0xFFDCE5F2), Color(0xFFE9F0FA)],
          ),
          border: Border.all(
            color: value ? Colors.transparent : const Color(0xFFCBD5E1),
            width: 0.9,
          ),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 18,
            height: 18,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
