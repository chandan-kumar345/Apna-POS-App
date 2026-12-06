import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_service.dart';
import '../../core/models/payment_settings_model.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/utils/payment_settings_resolver.dart';

/// Shared palette matching the light ice-blue scenic Payment Settings UI.
class _PaymentTheme {
  static const Color bgTop = Color(0xFFF3F7FF);
  static const Color bgMid = Color(0xFFECF2FE);
  static const Color bgBottom = Color(0xFFE5EEFD);

  static const Color cardBorder = Color(0xFFDDE7F9);
  static const Color subCardBorder = Color(0xFFE5EDFA);
  static const Color inputBorder = Color(0xFFD7E2F6);
  static const Color insetBg = Color(0xFFEEF4FF);
  static const Color insetBorder = Color(0xFFDCE7FA);
  static const Color prefixBg = Color(0xFFEFF4FC);
  static const Color divider = Color(0xFFEAF0FA);

  static const Color ink = Color(0xFF0F172A);
  static const Color inkMuted = Color(0xFF64748B);

  static const Color blue = Color(0xFF1D6BFF);
  static const Color blueStart = Color(0xFF1D74FF);
  static const Color blueEnd = Color(0xFF0A54EC);
  static const Color blueSoft = Color(0xFFE6EFFF);
  static const Color blueTint = Color(0xFFF3F8FF);

  static const Color green = Color(0xFF16A34A);
  static const Color greenSoft = Color(0xFFDCFCE7);

  static const Color orange = Color(0xFFEA580C);
  static const Color orangeSoft = Color(0xFFFFF1E6);
}

/// Multi-channel Payment Settings configuration screen for Online Order
/// (`profile`) and Table QR Order (`table_qr`).
class PaymentSettingsScreen extends StatefulWidget {
  final DatabaseService? databaseService;
  final Future<RestaurantModel?> Function()? onFetchSettings;
  final Future<RestaurantModel> Function(PaymentSettingsModel settings)?
      onSaveSettings;

  const PaymentSettingsScreen({
    super.key,
    this.databaseService,
    this.onFetchSettings,
    this.onSaveSettings,
  });

  @override
  State<PaymentSettingsScreen> createState() => _PaymentSettingsScreenState();
}

class _PaymentSettingsScreenState extends State<PaymentSettingsScreen> {
  late final DatabaseService _db = widget.databaseService ?? DatabaseService();

  late PaymentSettingsModel _settings;
  String _activeScope = 'profile';
  bool _onlineExpanded = true;
  bool _codExpanded = true;
  bool _isSaving = false;
  bool _isLoadingRemote = false;
  String? _errorMessage;
  bool _paytmConnected = false;
  String _paytmMidMasked = '';
  String _paytmEnv = 'production';

  late final TextEditingController _upiCtrl;
  late final TextEditingController _minOnlineCtrl;
  late final TextEditingController _codLimitCtrl;
  late final TextEditingController _codChargeCtrl;

  @override
  void initState() {
    super.initState();
    _upiCtrl = TextEditingController();
    _minOnlineCtrl = TextEditingController();
    _codLimitCtrl = TextEditingController();
    _codChargeCtrl = TextEditingController();
    _hydrateFromRestaurant(_db.restaurant);
    _syncLatestFromServer();
  }

  @override
  void dispose() {
    _upiCtrl.dispose();
    _minOnlineCtrl.dispose();
    _codLimitCtrl.dispose();
    _codChargeCtrl.dispose();
    super.dispose();
  }

  ChannelPaymentConfig get _currentChannel => _settings.forScope(_activeScope);

  void _hydrateFromRestaurant(RestaurantModel? restaurant) {
    final basePs = restaurant?.paymentSettings ?? const PaymentSettingsModel();
    final legacyUpi = (restaurant?.upiId ?? '').trim();
    final cleanLegacyUpi = legacyUpi == 'apnapos@upi' ? '' : legacyUpi;

    var hydrated = basePs;
    if (cleanLegacyUpi.isNotEmpty) {
      final options = List<String>.from(hydrated.upiOptions);
      if (!options.contains(cleanLegacyUpi)) options.insert(0, cleanLegacyUpi);
      final pCfg = hydrated.profile.upiId.isEmpty
          ? hydrated.profile.copyWith(upiId: cleanLegacyUpi)
          : hydrated.profile;
      final tCfg = hydrated.tableQr.upiId.isEmpty
          ? hydrated.tableQr.copyWith(upiId: cleanLegacyUpi)
          : hydrated.tableQr;
      hydrated = hydrated.copyWith(
        upiOptions: options,
        profile: pCfg,
        tableQr: tCfg,
      );
    }

    _settings = hydrated;
    _activeScope = hydrated.activeScope == 'table_qr' ? 'table_qr' : 'profile';
    _paytmConnected = restaurant?.paytmConnected ?? false;
    _syncControllersFromCurrentChannel();
  }

  void _syncControllersFromCurrentChannel() {
    final cfg = _currentChannel;
    _upiCtrl.text = cfg.upiId.trim();
    _minOnlineCtrl.text = _formatNumberInput(cfg.minOnlinePaymentValue);
    _codLimitCtrl.text = _formatNumberInput(cfg.codLimit);
    _codChargeCtrl.text = _formatNumberInput(cfg.codChargeAmount);
  }

  String _formatNumberInput(double value) {
    if (value <= 0) return '0';
    if (value % 1 == 0) {
      return NumberFormat('#,##0', 'en_IN').format(value.toInt());
    }
    return value.toStringAsFixed(2);
  }

  double _parseAmount(String text) {
    final cleaned = text.replaceAll(',', '').trim();
    if (cleaned.isEmpty) return 0.0;
    return double.tryParse(cleaned) ?? 0.0;
  }

  Future<void> _syncLatestFromServer() async {
    setState(() => _isLoadingRemote = true);
    try {
      final latest = widget.onFetchSettings != null
          ? await widget.onFetchSettings!()
          : await _db.fetchPaymentSettings();
      if (!mounted) return;
      if (latest != null && latest.paymentSettings.configured) {
        setState(() {
          _hydrateFromRestaurant(latest);
        });
      }
      if (widget.onFetchSettings == null) {
        try {
          final paytmInfo = await _db.fetchPaytmGatewayStatus();
          if (mounted) {
            setState(() {
              _paytmConnected = paytmInfo['connected'] == true;
              _paytmMidMasked = (paytmInfo['midMasked'] ?? '').toString();
              final envStr = (paytmInfo['environment'] ?? '').toString();
              if (envStr.isNotEmpty) _paytmEnv = envStr;
            });
          }
        } catch (_) {}
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingRemote = false);
      }
    }
  }

  void _commitCurrentControllers() {
    final cfg = _currentChannel;
    final parsedLimit = _parseAmount(_codLimitCtrl.text).clamp(0.0, 1000000.0);
    final parsedCharge = _parseAmount(_codChargeCtrl.text).clamp(0.0, 5000.0);
    final rawMinOnline = _parseAmount(_minOnlineCtrl.text);
    final maxMinOnline =
        cfg.minOnlinePaymentType == 'percent' ? 100.0 : 100000.0;
    final parsedMinOnline = rawMinOnline.clamp(0.0, maxMinOnline);

    _updateCurrentChannel(
      cfg.copyWith(
        upiId: _upiCtrl.text.trim().toLowerCase(),
        codLimit: parsedLimit,
        codChargeAmount: parsedCharge,
        minOnlinePaymentValue: parsedMinOnline,
      ),
    );
  }

  void _updateCurrentChannel(ChannelPaymentConfig next) {
    final repaired = next.copyWith(defaultMethod: next.resolvedDefaultMethod);
    _settings = _settings.withChannelUpdated(_activeScope, repaired);
  }

  void _switchScope(String nextScope) {
    if (nextScope == _activeScope) return;
    _commitCurrentControllers();
    setState(() {
      _activeScope = nextScope;
      _settings = _settings.copyWith(activeScope: nextScope);
      _errorMessage = null;
      _syncControllersFromCurrentChannel();
    });
  }

  void _toggleTopMethod({
    required String methodKey,
    required bool nextValue,
  }) {
    _commitCurrentControllers();
    final cfg = _currentChannel;
    final nextPayAtStore =
        methodKey == 'pay_at_store' ? nextValue : cfg.payAtStoreEnabled;
    final nextOnline =
        methodKey == 'online_payment' ? nextValue : cfg.onlinePaymentEnabled;
    final nextCod = methodKey == 'cod' ? nextValue : cfg.codEnabled;

    if (!nextPayAtStore && !nextOnline && !nextCod) {
      _showFeedback(
        'Keep at least one payment method enabled.',
        isError: true,
      );
      return;
    }

    setState(() {
      _errorMessage = null;
      _updateCurrentChannel(
        cfg.copyWith(
          payAtStoreEnabled: nextPayAtStore,
          onlinePaymentEnabled: nextOnline,
          codEnabled: nextCod,
        ),
      );
      if (methodKey == 'online_payment' && nextValue) {
        _onlineExpanded = true;
      }
      if (methodKey == 'cod' && nextValue) {
        _codExpanded = true;
      }
    });
  }

  void _toggleAcceptedOnlineMethod({
    required String key,
    required bool nextValue,
  }) {
    final cfg = _currentChannel;
    final acc = cfg.acceptedMethods;
    final updated = switch (key) {
      'upi' => acc.copyWith(upi: nextValue),
      'cards' => acc.copyWith(cards: nextValue),
      'netBanking' => acc.copyWith(netBanking: nextValue),
      'wallets' => acc.copyWith(wallets: nextValue),
      _ => acc,
    };

    if (!updated.hasAny) {
      _showFeedback(
        'Select at least one online payment method.',
        isError: true,
      );
      return;
    }

    setState(() {
      _errorMessage = null;
      _updateCurrentChannel(cfg.copyWith(acceptedMethods: updated));
    });
  }

  Future<void> _openOnlineOptionsSheet() async {
    _commitCurrentControllers();
    final options = <String>{
      ..._settings.upiOptions,
      if (_currentChannel.upiId.trim().isNotEmpty) _currentChannel.upiId.trim(),
    }.toList();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return Theme(
          data: _buildLightScreenTheme(sheetCtx),
          child: StatefulBuilder(
            builder: (context, setModalState) {
              final cfg = _currentChannel;
              return SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Gateway & Accepted Online Methods',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: _PaymentTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Select accepted online instruments or pick a saved merchant UPI ID.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: _PaymentTheme.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _buildFilterChipToggle(
                            label: 'UPI',
                            selected: cfg.acceptedMethods.upi,
                            onTap: () {
                              _toggleAcceptedOnlineMethod(
                                key: 'upi',
                                nextValue: !cfg.acceptedMethods.upi,
                              );
                              setModalState(() {});
                            },
                          ),
                          _buildFilterChipToggle(
                            label: 'Cards',
                            selected: cfg.acceptedMethods.cards,
                            onTap: () {
                              _toggleAcceptedOnlineMethod(
                                key: 'cards',
                                nextValue: !cfg.acceptedMethods.cards,
                              );
                              setModalState(() {});
                            },
                          ),
                          _buildFilterChipToggle(
                            label: 'Net Banking',
                            selected: cfg.acceptedMethods.netBanking,
                            onTap: () {
                              _toggleAcceptedOnlineMethod(
                                key: 'netBanking',
                                nextValue: !cfg.acceptedMethods.netBanking,
                              );
                              setModalState(() {});
                            },
                          ),
                          _buildFilterChipToggle(
                            label: 'Wallets',
                            selected: cfg.acceptedMethods.wallets,
                            onTap: () {
                              _toggleAcceptedOnlineMethod(
                                key: 'wallets',
                                nextValue: !cfg.acceptedMethods.wallets,
                              );
                              setModalState(() {});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final vpa in options)
                        _buildGatewayOptionTile(
                          icon: Icons.qr_code_2_rounded,
                          title: vpa,
                          subtitle: PaymentSettingsResolver.inferUpiProvider(vpa),
                          isSelected:
                              cfg.gatewayType == 'upi' && cfg.upiId == vpa,
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            setState(() {
                              _errorMessage = null;
                              _upiCtrl.text = vpa;
                              _updateCurrentChannel(
                                cfg.copyWith(gatewayType: 'upi', upiId: vpa),
                              );
                            });
                          },
                        ),
                      _buildGatewayOptionTile(
                        icon: Icons.verified_user_outlined,
                        title: 'Paytm Business (0% UPI Verification)',
                        subtitle: _paytmConnected
                            ? 'Connected${_paytmMidMasked.isNotEmpty ? ' • $_paytmMidMasked' : ''} ($_paytmEnv)'
                            : 'Connect MID & Merchant Key to auto-verify storefront UPI',
                        isSelected: _paytmConnected && cfg.gatewayType != 'razorpay',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _openPaytmConnectDialog();
                        },
                      ),
                      _buildGatewayOptionTile(
                        icon: Icons.account_balance_rounded,
                        title: 'Razorpay Payment Gateway',
                        subtitle: 'Automated UPI, Cards, Net Banking & Wallets',
                        isSelected: cfg.gatewayType == 'razorpay',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          setState(() {
                            _errorMessage = null;
                            _updateCurrentChannel(
                              cfg.copyWith(gatewayType: 'razorpay'),
                            );
                          });
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _openPaytmConnectDialog() async {
    _commitCurrentControllers();
    final cfg = _currentChannel;
    final initialUpi =
        cfg.upiId.trim().isNotEmpty ? cfg.upiId.trim() : _upiCtrl.text.trim();

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => _PaytmConnectDialog(
        db: _db,
        initialUpi: initialUpi,
        initiallyConnected: _paytmConnected,
        initialMidMasked: _paytmMidMasked,
        initialEnvironment: _paytmEnv,
        onConnected: (vpa, midMasked, selectedEnv) {
          if (!mounted) return;
          setState(() {
            _paytmConnected = true;
            _paytmMidMasked = midMasked;
            _paytmEnv = selectedEnv;
            _upiCtrl.text = vpa;
            _updateCurrentChannel(
              _currentChannel.copyWith(
                onlinePaymentEnabled: true,
                gatewayType: 'upi',
                upiId: vpa,
              ),
            );
          });
          _showFeedback('Paytm Business connected & verified!');
        },
        onDisconnected: () {
          if (!mounted) return;
          setState(() {
            _paytmConnected = false;
            _paytmMidMasked = '';
          });
          _showFeedback('Paytm verification disconnected.');
        },
      ),
    );
  }

  Widget _buildFilterChipToggle({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? _PaymentTheme.blueTint : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _PaymentTheme.blue : _PaymentTheme.inputBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 16,
              color: selected ? _PaymentTheme.blue : _PaymentTheme.inkMuted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? _PaymentTheme.blueEnd : _PaymentTheme.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGatewayOptionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? _PaymentTheme.blueTint : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color:
                  isSelected ? _PaymentTheme.blue : const Color(0xFFE2E8F0),
              width: isSelected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isSelected
                      ? _PaymentTheme.blueSoft
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: isSelected
                      ? _PaymentTheme.blue
                      : const Color(0xFF334155),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _PaymentTheme.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: _PaymentTheme.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 19,
                color:
                    isSelected ? _PaymentTheme.blue : const Color(0xFF94A3B8),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCodFeeDialog() async {
    _commitCurrentControllers();
    final cfg = _currentChannel;
    var applyCharges = cfg.applyCodCharges;
    final feeCtrl = TextEditingController(
      text: _formatNumberInput(cfg.codChargeAmount),
    );

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Theme(
          data: _buildLightScreenTheme(dialogCtx),
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: _PaymentTheme.cardBorder),
                ),
                title: const Text(
                  'Extra COD Handling Fee',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _PaymentTheme.ink,
                  ),
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Apply COD Charges',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: _PaymentTheme.ink,
                        ),
                      ),
                      value: applyCharges,
                      activeTrackColor: _PaymentTheme.green,
                      onChanged: (val) =>
                          setDialogState(() => applyCharges = val),
                    ),
                    const SizedBox(height: 8),
                    _buildCurrencyInputBox(
                      controller: feeCtrl,
                      enabled: applyCharges,
                      onChanged: (_) {},
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: _PaymentTheme.inkMuted,
                    ),
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      final parsed =
                          _parseAmount(feeCtrl.text).clamp(0.0, 5000.0);
                      Navigator.pop(dialogCtx);
                      setState(() {
                        _codChargeCtrl.text = _formatNumberInput(parsed);
                        _updateCurrentChannel(
                          _currentChannel.copyWith(
                            applyCodCharges: applyCharges,
                            codChargeAmount: parsed,
                          ),
                        );
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _PaymentTheme.blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('Apply'),
                  ),
                ],
              );
            },
          ),
        );
      },
    ).whenComplete(() {
      Future<void>.delayed(
        const Duration(milliseconds: 200),
        feeCtrl.dispose,
      );
    });
  }

  Future<void> _handleSave() async {
    FocusScope.of(context).unfocus();
    _commitCurrentControllers();
    setState(() => _errorMessage = null);

    final cfg = _currentChannel;
    if (cfg.onlinePaymentEnabled) {
      if (!cfg.acceptedMethods.hasAny) {
        setState(() {
          _errorMessage = 'Select at least one accepted online payment method.';
        });
        return;
      }
      if (cfg.gatewayType == 'upi' && cfg.acceptedMethods.upi) {
        final vpaCheck = PaymentSettingsResolver.validateUpiVpa(cfg.upiId);
        if (!vpaCheck.isValid) {
          setState(() => _errorMessage = vpaCheck.message);
          return;
        }
      }
    }

    if (cfg.codEnabled && cfg.codLimit < 0) {
      setState(() => _errorMessage = 'Max COD Limit cannot be negative.');
      return;
    }

    if (cfg.codEnabled && cfg.codPaymentMode == 'partial') {
      if (cfg.minOnlinePaymentValue <= 0) {
        setState(() {
          _errorMessage =
              'Minimum Online Payment must be greater than 0 for partial COD.';
        });
        return;
      }
      if (cfg.minOnlinePaymentType == 'percent' &&
          cfg.minOnlinePaymentValue > 100) {
        setState(() {
          _errorMessage =
              'Minimum Online Payment percentage cannot exceed 100%.';
        });
        return;
      }
    }

    setState(() => _isSaving = true);
    try {
      final toSave = _settings.copyWith(
        configured: true,
        activeScope: _activeScope,
      );
      if (widget.onSaveSettings != null) {
        await widget.onSaveSettings!(toSave);
      } else {
        await _db.updatePaymentSettings(toSave);
      }
      if (!mounted) return;
      _showFeedback('Payment settings saved successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not save payment settings: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF15803D),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  ThemeData _buildLightScreenTheme(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      brightness: Brightness.light,
      canvasColor: Colors.white,
      cardColor: Colors.white,
      scaffoldBackgroundColor: const Color(0xFFEEF4FF),
      dividerColor: _PaymentTheme.divider,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _PaymentTheme.blue,
        brightness: Brightness.light,
        surface: Colors.white,
        onSurface: _PaymentTheme.ink,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFD5E2F8), width: 1.2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Theme(
      data: _buildLightScreenTheme(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: _PaymentTheme.bgTop,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: _PaymentTheme.bgBottom,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
        backgroundColor: const Color(0xFFEEF4FF),
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFF2F6FF),
                Color(0xFFE4EEFE),
                _PaymentTheme.bgMid,
                _PaymentTheme.bgBottom,
              ],
              stops: [0.0, 0.12, 0.35, 1.0],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 112,
                  child: CustomPaint(painter: _LightHeaderWavePainter()),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPinnedHeader(),
                    Expanded(
                      child: Container(
                        key: const ValueKey('payment_curved_sheet'),
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(26),
                          ),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFFF7FAFF),
                              _PaymentTheme.bgMid,
                              _PaymentTheme.bgBottom,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF1D4ED8)
                                  .withValues(alpha: 0.11),
                              blurRadius: 16,
                              offset: const Offset(0, -3),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_isLoadingRemote)
                              const LinearProgressIndicator(
                                minHeight: 2.5,
                                color: _PaymentTheme.blue,
                                backgroundColor: Colors.transparent,
                              ),
                            Expanded(
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  14 + bottomInset,
                                ),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 600),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (_errorMessage != null) ...[
                                          _buildErrorBanner(_errorMessage!),
                                          const SizedBox(height: 8),
                                        ],
                                        _buildScopeSectionCard(),
                                        const SizedBox(height: 9),
                                        _buildPaymentMethodsCard(),
                                        const SizedBox(height: 9),
                                        _buildCodCard(),
                                        const SizedBox(height: 9),
                                        _buildAdditionalSettingsCard(),
                                        const SizedBox(height: 11),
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
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildPinnedHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 3),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
                  Tooltip(
                    message: 'Back',
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: () => Navigator.maybePop(context),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFE2EBF9)),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.06),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            color: _PaymentTheme.ink,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Payment Settings',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: _PaymentTheme.ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.35,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    key: const ValueKey('payment_header_art_box'),
                    width: 98,
                    height: 64,
                    child: Image.asset(
                      'assets/images/payment_header_light_art.png',
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomRight,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) =>
                          const PaymentSettingsHeaderGraphic(
                        size: Size(88, 58),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFB91C1C),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionContainer({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(10, 10, 10, 11),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _PaymentTheme.cardBorder, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.055),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16.5, color: iconColor),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 13.8,
                  fontWeight: FontWeight.w800,
                  color: _PaymentTheme.ink,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScopeSectionCard() {
    return _buildSectionContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.layers_rounded,
            iconBg: _PaymentTheme.blueSoft,
            iconColor: _PaymentTheme.blue,
            title: 'Apply Settings For',
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final onlineTile = _buildScopeOptionTile(
                scopeKey: 'profile',
                icon: Icons.shopping_cart_outlined,
                title: 'Online Order',
                isSelected: _activeScope == 'profile',
              );
              final qrTile = _buildScopeOptionTile(
                scopeKey: 'table_qr',
                icon: Icons.qr_code_scanner_rounded,
                title: 'Table QR Order',
                isSelected: _activeScope == 'table_qr',
              );

              if (constraints.maxWidth >= 280) {
                return Row(
                  children: [
                    Expanded(child: onlineTile),
                    const SizedBox(width: 7),
                    Expanded(child: qrTile),
                  ],
                );
              }
              return Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [onlineTile, qrTile],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildScopeOptionTile({
    required String scopeKey,
    required IconData icon,
    required String title,
    required bool isSelected,
  }) {
    return InkWell(
      onTap: () => _switchScope(scopeKey),
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          gradient: isSelected
              ? const LinearGradient(
                  colors: [_PaymentTheme.blueStart, _PaymentTheme.blueEnd],
                )
              : null,
          color: isSelected ? null : Colors.white,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color:
                isSelected ? Colors.transparent : const Color(0xFFDCE6F7),
            width: 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: _PaymentTheme.blue.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.18)
                    : _PaymentTheme.blueSoft,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                icon,
                size: 14,
                color: isSelected ? Colors.white : _PaymentTheme.blue,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : _PaymentTheme.ink,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color:
                  isSelected ? Colors.white : const Color(0xFFCBD5E1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodsCard() {
    final cfg = _currentChannel;

    return _buildSectionContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.credit_card_rounded,
            iconBg: const Color(0xFFE7EEFF),
            iconColor: const Color(0xFF2563EB),
            title: 'Payment Methods',
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFCFDFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _PaymentTheme.subCardBorder),
            ),
            child: _buildMethodToggleHeader(
              leadingWidget: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: _PaymentTheme.greenSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  size: 16,
                  color: _PaymentTheme.green,
                ),
              ),
              title: 'Pay at Store',
              value: cfg.payAtStoreEnabled,
              onChanged: (v) =>
                  _toggleTopMethod(methodKey: 'pay_at_store', nextValue: v),
            ),
          ),
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 9),
            decoration: BoxDecoration(
              color: const Color(0xFFFCFDFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _PaymentTheme.subCardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMethodToggleHeader(
                  leadingWidget: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF5EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: const _UpiChevronMark(size: 15),
                  ),
                  title: 'Online Payment',
                  value: cfg.onlinePaymentEnabled,
                  onChanged: (v) => _toggleTopMethod(
                    methodKey: 'online_payment',
                    nextValue: v,
                  ),
                  trailingExtra: InkWell(
                    onTap: () =>
                        setState(() => _onlineExpanded = !_onlineExpanded),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Icon(
                        _onlineExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: const Color(0xFF334155),
                        size: 20,
                      ),
                    ),
                  ),
                ),
                if (_onlineExpanded) ...[
                  const SizedBox(height: 7),
                  Container(
                    padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                    decoration: BoxDecoration(
                      color: _PaymentTheme.insetBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: _PaymentTheme.insetBorder),
                    ),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: cfg.onlinePaymentEnabled ? 1.0 : 0.55,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    text: 'UPI ID ',
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                    children: [
                                      TextSpan(
                                        text: '*',
                                        style: TextStyle(
                                          color: Color(0xFFEF4444),
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 13,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                color: const Color(0xFFD0DCF3),
                              ),
                              if (cfg.gatewayType != 'razorpay') ...[
                                InkWell(
                                  key: const ValueKey('payment_paytm_connect_pill'),
                                  onTap: cfg.onlinePaymentEnabled ? _openPaytmConnectDialog : null,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _paytmConnected
                                              ? Icons.verified_rounded
                                              : Icons.verified_user_outlined,
                                          size: 13.5,
                                          color: _paytmConnected
                                              ? const Color(0xFF16A34A)
                                              : _PaymentTheme.blue,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          _paytmConnected ? 'Paytm OK' : 'Verify 0%',
                                          style: TextStyle(
                                            fontSize: 10.6,
                                            fontWeight: FontWeight.w700,
                                            color: _paytmConnected
                                                ? const Color(0xFF16A34A)
                                                : _PaymentTheme.blue,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 13,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 5),
                                  color: const Color(0xFFD0DCF3),
                                ),
                              ],
                              Tooltip(
                                message: 'Gateway & Accepted Methods',
                                child: InkWell(
                                  onTap: _openOnlineOptionsSheet,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.tune_rounded,
                                          size: 13.5,
                                          color: _PaymentTheme.blue,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          cfg.gatewayType == 'razorpay'
                                              ? 'Razorpay'
                                              : 'Options',
                                          style: const TextStyle(
                                            fontSize: 10.8,
                                            fontWeight: FontWeight.w700,
                                            color: _PaymentTheme.blue,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _PaymentTheme.inputBorder,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                const _UpiChevronMark(size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey('payment_upi_input'),
                                    controller: _upiCtrl,
                                    enabled: cfg.onlinePaymentEnabled,
                                    keyboardType: TextInputType.emailAddress,
                                    onChanged: (v) {
                                      setState(() {
                                        _errorMessage = null;
                                        _updateCurrentChannel(
                                          _currentChannel.copyWith(
                                            gatewayType: 'upi',
                                            upiId: v.trim().toLowerCase(),
                                          ),
                                        );
                                      });
                                    },
                                    style: const TextStyle(
                                      fontSize: 12.8,
                                      fontWeight: FontWeight.w600,
                                      color: _PaymentTheme.ink,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                      hintText: 'yourbusiness@upi',
                                      hintStyle: TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF94A3B8),
                                      ),
                                      contentPadding: EdgeInsets.symmetric(
                                        vertical: 8,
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
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodCard() {
    final cfg = _currentChannel;
    final isPartial = cfg.codPaymentMode == 'partial';

    return _buildSectionContainer(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMethodToggleHeader(
            leadingWidget: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: _PaymentTheme.orangeSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.local_shipping_rounded,
                size: 16,
                color: _PaymentTheme.orange,
              ),
            ),
            title: 'Cash on Delivery (COD)',
            value: cfg.codEnabled,
            onChanged: (v) => _toggleTopMethod(methodKey: 'cod', nextValue: v),
            trailingExtra: InkWell(
              onTap: () => setState(() => _codExpanded = !_codExpanded),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Icon(
                  _codExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: const Color(0xFF334155),
                  size: 20,
                ),
              ),
            ),
          ),
          if (_codExpanded) ...[
            const SizedBox(height: 7),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: cfg.codEnabled ? 1.0 : 0.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final fullTile = _buildCodModeOption(
                        label: 'Full Payment Only',
                        selected: !isPartial,
                        enabled: cfg.codEnabled,
                        onTap: () {
                          _commitCurrentControllers();
                          setState(() {
                            _updateCurrentChannel(
                              cfg.copyWith(codPaymentMode: 'full'),
                            );
                          });
                        },
                      );
                      final partialTile = _buildCodModeOption(
                        label: 'Allow Partial Payment',
                        selected: isPartial,
                        enabled: cfg.codEnabled,
                        onTap: () {
                          _commitCurrentControllers();
                          setState(() {
                            _updateCurrentChannel(
                              cfg.copyWith(codPaymentMode: 'partial'),
                            );
                          });
                        },
                      );

                      if (constraints.maxWidth >= 280) {
                        return Row(
                          children: [
                            Expanded(child: fullTile),
                            const SizedBox(width: 7),
                            Expanded(child: partialTile),
                          ],
                        );
                      }
                      return Wrap(
                        spacing: 7,
                        runSpacing: 6,
                        children: [fullTile, partialTile],
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final minOnlineCol = AnimatedOpacity(
                        duration: const Duration(milliseconds: 160),
                        opacity: cfg.codEnabled && isPartial ? 1.0 : 0.65,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(
                                  TextSpan(
                                    text: 'Minimum Online Payment ',
                                    style: TextStyle(
                                      fontSize: 10.6,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1E293B),
                                    ),
                                    children: [
                                      TextSpan(
                                        text: '*',
                                        style: TextStyle(
                                          color: Color(0xFFEF4444),
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                _buildMinOnlineUnitToggle(
                                  type: cfg.minOnlinePaymentType,
                                  enabled: cfg.codEnabled && isPartial,
                                  onChanged: (nextType) {
                                    _commitCurrentControllers();
                                    setState(() {
                                      _updateCurrentChannel(
                                        cfg.copyWith(
                                          codPaymentMode: 'partial',
                                          minOnlinePaymentType: nextType,
                                        ),
                                      );
                                    });
                                  },
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _buildMinOnlineInput(
                                    controller: _minOnlineCtrl,
                                    isPercent:
                                        cfg.minOnlinePaymentType == 'percent',
                                    enabled: cfg.codEnabled && isPartial,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );

                      final limitCol = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Max COD Limit',
                                      style: TextStyle(
                                        fontSize: 10.6,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
                                      ),
                                      maxLines: 1,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: cfg.codEnabled ? _openCodFeeDialog : null,
                                borderRadius: BorderRadius.circular(6),
                                child: Text(
                                  cfg.applyCodCharges && cfg.codChargeAmount > 0
                                      ? '+₹${cfg.codChargeAmount.toStringAsFixed(0)} fee'
                                      : '+ Fee',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: _PaymentTheme.blue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          _buildCurrencyInputBox(
                            fieldKey: const ValueKey('payment_cod_limit_input'),
                            controller: _codLimitCtrl,
                            enabled: cfg.codEnabled,
                            onChanged: (_) => _commitCurrentControllers(),
                          ),
                        ],
                      );

                      if (constraints.maxWidth >= 280) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 13, child: minOnlineCol),
                            Container(
                              width: 1,
                              height: 50,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              color: _PaymentTheme.divider,
                            ),
                            Expanded(flex: 10, child: limitCol),
                          ],
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          minOnlineCol,
                          const SizedBox(height: 8),
                          limitCol,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCodModeOption({
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7.5),
        decoration: BoxDecoration(
          color: selected ? _PaymentTheme.blueTint : Colors.white,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? _PaymentTheme.blue : _PaymentTheme.inputBorder,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            _buildRadioDot(selected: selected),
            const SizedBox(width: 5),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.2,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: _PaymentTheme.ink,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinOnlineUnitToggle({
    required String type,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    final currency = _db.restaurant?.currencySymbol ?? '₹';
    return Container(
      height: 36,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: _PaymentTheme.prefixBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _PaymentTheme.inputBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildUnitChip(
            label: '%',
            active: type == 'percent',
            enabled: enabled,
            onTap: () => onChanged('percent'),
          ),
          _buildUnitChip(
            label: currency,
            active: type == 'fixed',
            enabled: enabled,
            onTap: () => onChanged('fixed'),
          ),
        ],
      ),
    );
  }

  Widget _buildUnitChip({
    required String label,
    required bool active,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 30,
        height: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  colors: [_PaymentTheme.blueStart, _PaymentTheme.blueEnd],
                )
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: active ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildMinOnlineInput({
    required TextEditingController controller,
    required bool isPercent,
    required bool enabled,
  }) {
    final currency = _db.restaurant?.currencySymbol ?? '₹';
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF6F9FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _PaymentTheme.inputBorder),
      ),
      child: Row(
        children: [
          if (!isPercent) ...[
            Text(
              currency,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: TextField(
              key: const ValueKey('payment_min_online_input'),
              controller: controller,
              enabled: enabled,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onChanged: (_) => _commitCurrentControllers(),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: enabled ? _PaymentTheme.ink : _PaymentTheme.inkMuted,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 6),
              ),
            ),
          ),
          if (isPercent)
            const Text(
              '%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMethodToggleHeader({
    required Widget leadingWidget,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? trailingExtra,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        leadingWidget,
        const SizedBox(width: 9),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 13.2,
                  fontWeight: FontWeight.w800,
                  color: _PaymentTheme.ink,
                ),
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Transform.scale(
          scale: 0.78,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: _PaymentTheme.green,
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFCBD5E1),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        ?trailingExtra,
      ],
    );
  }

  Widget _buildCurrencyInputBox({
    Key? fieldKey,
    required TextEditingController controller,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    final currency = _db.restaurant?.currencySymbol ?? '₹';

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _PaymentTheme.inputBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: double.infinity,
            decoration: const BoxDecoration(
              color: _PaymentTheme.prefixBg,
              borderRadius: BorderRadius.horizontal(left: Radius.circular(9)),
              border:
                  Border(right: BorderSide(color: _PaymentTheme.inputBorder)),
            ),
            alignment: Alignment.center,
            child: Text(
              currency,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF475569),
              ),
            ),
          ),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onChanged: onChanged,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: enabled ? _PaymentTheme.ink : _PaymentTheme.inkMuted,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdditionalSettingsCard() {
    final cfg = _currentChannel;
    final enabledKeys = cfg.enabledMethodKeys;
    final currentDefault = enabledKeys.contains(cfg.resolvedDefaultMethod)
        ? cfg.resolvedDefaultMethod
        : enabledKeys.first;

    final defaultMethodPicker = Container(
      height: 34,
      constraints: const BoxConstraints(minWidth: 132, maxWidth: 152),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F9FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _PaymentTheme.inputBorder),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: currentDefault,
          isDense: true,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 17,
            color: Color(0xFF334155),
          ),
          style: const TextStyle(
            fontSize: 11.4,
            fontWeight: FontWeight.w700,
            color: _PaymentTheme.ink,
          ),
          items: enabledKeys.map((key) {
            return DropdownMenuItem<String>(
              value: key,
              child: Text(
                PaymentSettingsResolver.methodLabel(key),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (next) {
            if (next == null) return;
            _commitCurrentControllers();
            setState(() {
              _updateCurrentChannel(cfg.copyWith(defaultMethod: next));
            });
          },
        ),
      ),
    );

    return _buildSectionContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.settings_rounded,
            iconBg: _PaymentTheme.blueSoft,
            iconColor: _PaymentTheme.blue,
            title: 'Additional Settings',
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const label = Row(
                children: [
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _PaymentTheme.greenSoft,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Icon(
                        Icons.check_box_rounded,
                        size: 15,
                        color: _PaymentTheme.green,
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Default Payment Method',
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w700,
                            color: _PaymentTheme.ink,
                          ),
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth >= 285) {
                return Row(
                  children: [
                    const Expanded(child: label),
                    const SizedBox(width: 8),
                    defaultMethodPicker,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  label,
                  const SizedBox(height: 6),
                  defaultMethodPicker,
                ],
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Divider(color: _PaymentTheme.divider, height: 1, thickness: 1),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const label = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _PaymentTheme.blueSoft,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Icon(
                        Icons.visibility_rounded,
                        size: 15,
                        color: _PaymentTheme.blue,
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Show Payment Options',
                        style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: _PaymentTheme.ink,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ],
              );

              final radios = Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  _buildRadioChoice(
                    label: 'Show All Enabled',
                    selected: cfg.showOptionsMode == 'all_enabled',
                    onTap: () {
                      _commitCurrentControllers();
                      setState(() {
                        _updateCurrentChannel(
                          cfg.copyWith(showOptionsMode: 'all_enabled'),
                        );
                      });
                    },
                  ),
                  _buildRadioChoice(
                    label: 'Show as Dropdown',
                    selected: cfg.showOptionsMode == 'dropdown',
                    onTap: () {
                      _commitCurrentControllers();
                      setState(() {
                        _updateCurrentChannel(
                          cfg.copyWith(showOptionsMode: 'dropdown'),
                        );
                      });
                    },
                  ),
                ],
              );

              if (constraints.maxWidth >= 340) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    label,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: radios,
                      ),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: 6),
                  radios,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRadioDot({required bool selected}) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(
          color: selected ? _PaymentTheme.blue : const Color(0xFF94A3B8),
          width: selected ? 1.8 : 1.3,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: _PaymentTheme.blue,
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildRadioChoice({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildRadioDot(selected: selected),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.6,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: _PaymentTheme.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveButton() {
    return InkWell(
      key: const ValueKey('payment_save_button'),
      onTap: _isSaving ? null : _handleSave,
      borderRadius: BorderRadius.circular(23),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(23),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              _PaymentTheme.blueStart,
              _PaymentTheme.blueEnd,
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: _PaymentTheme.blue.withValues(alpha: 0.30),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Center(
          child: _isSaving
              ? const SizedBox(
                  width: 19,
                  height: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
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
                        fontSize: 14.8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Soft pastel sky-blue wave background swoop behind the pinned Payment Settings
/// light header matching the scenic mockup aesthetic without hard cut edges.
class _LightHeaderWavePainter extends CustomPainter {
  const _LightHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFE3EEFF),
          Color(0xFFD5E5FE),
          Color(0xFFC8DCFC),
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final p = Path()
      ..moveTo(0, size.height * 0.44)
      ..cubicTo(
        size.width * 0.28,
        size.height * 0.56,
        size.width * 0.50,
        size.height * 0.18,
        size.width,
        size.height * 0.12,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(p, wavePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Crisp BHIM UPI double-chevron emblem displayed inside the Online Payment row and UPI field.
class _UpiChevronMark extends StatelessWidget {
  final double size;

  const _UpiChevronMark({this.size = 16});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _UpiChevronPainter()),
    );
  }
}

class _UpiChevronPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final orangeChevron = Path()
      ..moveTo(w * 0.12, h * 0.14)
      ..lineTo(w * 0.56, h * 0.50)
      ..lineTo(w * 0.12, h * 0.86)
      ..lineTo(w * 0.24, h * 0.50)
      ..close();
    canvas.drawPath(orangeChevron, Paint()..color = const Color(0xFFF97316));

    final greenChevron = Path()
      ..moveTo(w * 0.44, h * 0.14)
      ..lineTo(w * 0.88, h * 0.50)
      ..lineTo(w * 0.44, h * 0.86)
      ..lineTo(w * 0.56, h * 0.50)
      ..close();
    canvas.drawPath(greenChevron, Paint()..color = const Color(0xFF16A34A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Fallback vector illustration rendered if the light PNG header asset fails to load.
class PaymentSettingsHeaderGraphic extends StatelessWidget {
  final Size size;

  const PaymentSettingsHeaderGraphic({
    super.key,
    this.size = const Size(102, 68),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size.width,
      height: size.height,
      child: CustomPaint(painter: _PaymentSettingsHeaderPainter()),
    );
  }
}

class _PaymentSettingsHeaderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    double px(double x) => w * x;
    double py(double y) => h * y;

    canvas.save();
    canvas.translate(px(0.68), py(0.38));
    canvas.rotate(-0.14);
    final qrRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.32, height: w * 0.32),
      const Radius.circular(6),
    );
    canvas.drawRRect(qrRect, Paint()..color = Colors.white);
    final qrDark = Paint()..color = const Color(0xFF0F172A);
    final qrSize = w * 0.32;
    final pad = qrSize * 0.18;
    final box = qrSize * 0.22;
    canvas.drawRect(
      Rect.fromLTWH(-qrSize / 2 + pad, -qrSize / 2 + pad, box, box),
      qrDark,
    );
    canvas.drawRect(
      Rect.fromLTWH(qrSize / 2 - pad - box, -qrSize / 2 + pad, box, box),
      qrDark,
    );
    canvas.drawRect(
      Rect.fromLTWH(-qrSize / 2 + pad, qrSize / 2 - pad - box, box, box),
      qrDark,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(px(0.36), py(0.48));
    canvas.rotate(0.10);
    final phoneRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.36, height: h * 0.80),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      phoneRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3B82F6), Color(0xFF1E3A8A)],
        ).createShader(phoneRect.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w * 0.30, height: h * 0.68),
        const Radius.circular(6),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(0, h * 0.12),
      w * 0.085,
      Paint()..color = const Color(0xFF22C55E),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PaytmConnectDialog extends StatefulWidget {
  final DatabaseService db;
  final String initialUpi;
  final bool initiallyConnected;
  final String initialMidMasked;
  final String initialEnvironment;
  final void Function(String vpa, String midMasked, String selectedEnv) onConnected;
  final VoidCallback onDisconnected;

  const _PaytmConnectDialog({
    required this.db,
    required this.initialUpi,
    required this.initiallyConnected,
    required this.initialMidMasked,
    required this.initialEnvironment,
    required this.onConnected,
    required this.onDisconnected,
  });

  @override
  State<_PaytmConnectDialog> createState() => _PaytmConnectDialogState();
}

class _PaytmConnectDialogState extends State<_PaytmConnectDialog> {
  late final TextEditingController _upiCtrl;
  final TextEditingController _midCtrl = TextEditingController();
  final TextEditingController _keyCtrl = TextEditingController();
  late String _selectedEnv;
  bool _obscureKey = true;
  bool _submitting = false;
  String? _dialogError;

  @override
  void initState() {
    super.initState();
    _upiCtrl = TextEditingController(text: widget.initialUpi);
    _selectedEnv = widget.initialEnvironment == 'staging' ? 'staging' : 'production';
  }

  @override
  void dispose() {
    _upiCtrl.dispose();
    _midCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vpa = _upiCtrl.text.trim().toLowerCase();
    final vpaCheck = PaymentSettingsResolver.validateUpiVpa(vpa);
    if (!vpaCheck.isValid) {
      setState(() => _dialogError = vpaCheck.message);
      return;
    }
    final mid = _midCtrl.text.trim();
    final mKey = _keyCtrl.text.trim();
    if (mid.length < 4 || mKey.length != 16) {
      setState(
        () => _dialogError = 'Enter a valid Paytm MID and 16-character Merchant Key.',
      );
      return;
    }
    setState(() {
      _submitting = true;
      _dialogError = null;
    });
    try {
      final res = await widget.db.connectPaytmGateway(
        upiId: vpa,
        mid: mid,
        merchantKey: mKey,
        environment: _selectedEnv,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onConnected(
        vpa,
        (res['midMasked'] ?? '').toString(),
        _selectedEnv,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _dialogError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _disconnect() async {
    setState(() {
      _submitting = true;
      _dialogError = null;
    });
    try {
      await widget.db.disconnectPaytmGateway();
      if (!mounted) return;
      Navigator.pop(context);
      widget.onDisconnected();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _dialogError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = widget.initiallyConnected;
    final lightTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: Colors.white,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _PaymentTheme.blue,
        brightness: Brightness.light,
        surface: Colors.white,
        onSurface: _PaymentTheme.ink,
      ),
    );

    return Theme(
      data: lightTheme,
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: _PaymentTheme.cardBorder, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Polished light header strip
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFF3F8FF), Color(0xFFEAF2FF)],
                    ),
                    border: Border(
                      bottom: BorderSide(color: _PaymentTheme.cardBorder),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: connected
                              ? _PaymentTheme.greenSoft
                              : _PaymentTheme.blueSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: connected
                                ? const Color(0xFFBBF7D0)
                                : const Color(0xFFBFDBFE),
                          ),
                        ),
                        child: Icon(
                          connected
                              ? Icons.verified_rounded
                              : Icons.qr_code_2_rounded,
                          color: connected
                              ? _PaymentTheme.green
                              : _PaymentTheme.blue,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              connected
                                  ? 'Paytm Business Connected'
                                  : 'Connect Paytm UPI (0% MDR)',
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: _PaymentTheme.ink,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: connected
                                    ? _PaymentTheme.greenSoft
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: connected
                                      ? const Color(0xFF86EFAC)
                                      : const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Text(
                                connected
                                    ? 'Active${widget.initialMidMasked.isNotEmpty ? ' • ${widget.initialMidMasked}' : ''}'
                                    : 'Free Direct UPI Verification',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: connected
                                      ? _PaymentTheme.green
                                      : _PaymentTheme.blueEnd,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        visualDensity: VisualDensity.compact,
                        onPressed:
                            _submitting ? null : () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          connected
                              ? 'Storefront UPI payments go to your UPI ID and are cryptographically verified via Paytm before an order is created.'
                              : 'Enter your Paytm Business MID and 16-character Merchant Key. Credentials are encrypted on the server and used only to verify customer UPI payments before creating orders.',
                          style: const TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF334155),
                            height: 1.38,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      _buildDialogField(
                        label: 'Vendor UPI ID *',
                        controller: _upiCtrl,
                        fieldKey: const ValueKey('paytm_connect_upi_input'),
                        hintText: 'merchant@paytm or phone@ybl',
                        prefixWidget: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: _UpiChevronMark(size: 16),
                        ),
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),

                      _buildDialogField(
                        label: connected
                            ? 'New Paytm MID (to update) *'
                            : 'Paytm MID *',
                        controller: _midCtrl,
                        fieldKey: const ValueKey('paytm_connect_mid_input'),
                        hintText: 'e.g. DIY12386875555473161',
                        prefixIcon: Icons.badge_outlined,
                      ),
                      const SizedBox(height: 12),

                      _buildDialogField(
                        label: connected
                            ? 'New 16-char Merchant Key *'
                            : '16-char Merchant Key *',
                        controller: _keyCtrl,
                        fieldKey: const ValueKey('paytm_connect_key_input'),
                        hintText: 'Enter 16-character key',
                        prefixIcon: Icons.vpn_key_outlined,
                        obscureText: _obscureKey,
                        suffixWidget: IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setState(() => _obscureKey = !_obscureKey),
                          icon: Icon(
                            _obscureKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ),
                      const SizedBox(height: 13),

                      const Text(
                        'Gateway Environment',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildEnvToggleButton(
                                label: 'Production (Live)',
                                selected: _selectedEnv == 'production',
                                onTap: _submitting
                                    ? null
                                    : () => setState(
                                          () => _selectedEnv = 'production',
                                        ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildEnvToggleButton(
                                label: 'Staging (Test)',
                                selected: _selectedEnv == 'staging',
                                onTap: _submitting
                                    ? null
                                    : () => setState(
                                          () => _selectedEnv = 'staging',
                                        ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (_dialogError != null) ...[
                        const SizedBox(height: 11),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 16,
                                color: Color(0xFFDC2626),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _dialogError!,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFFB91C1C),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _submitting
                                  ? null
                                  : () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                foregroundColor: const Color(0xFF334155),
                                side: const BorderSide(
                                  color: Color(0xFFCBD5E1),
                                ),
                                backgroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Cancel',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              key: const ValueKey('paytm_connect_submit_btn'),
                              onPressed: _submitting ? null : _submit,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                backgroundColor: _PaymentTheme.blue,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: const Color(0xFF93C5FD),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: _submitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      connected
                                          ? 'Update Credentials'
                                          : 'Verify & Connect',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),

                      if (connected) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton.icon(
                            onPressed: _submitting ? null : _disconnect,
                            icon: const Icon(
                              Icons.link_off_rounded,
                              size: 16,
                              color: Color(0xFFDC2626),
                            ),
                            label: const Text(
                              'Disconnect Paytm Account',
                              style: TextStyle(
                                fontSize: 12.2,
                                color: Color(0xFFDC2626),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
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

  Widget _buildDialogField({
    required String label,
    required TextEditingController controller,
    required Key fieldKey,
    required String hintText,
    IconData? prefixIcon,
    Widget? prefixWidget,
    Widget? suffixWidget,
    bool obscureText = false,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const Color(0xFFCBD5E1), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x080F172A),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            children: [
              if (prefixWidget != null)
                prefixWidget
              else if (prefixIcon != null)
                Padding(
                  padding: const EdgeInsets.only(left: 11, right: 8),
                  child: Icon(
                    prefixIcon,
                    size: 18,
                    color: _PaymentTheme.blue,
                  ),
                ),
              Expanded(
                child: TextField(
                  key: fieldKey,
                  controller: controller,
                  obscureText: obscureText,
                  keyboardType: keyboardType,
                  cursorColor: _PaymentTheme.blue,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _PaymentTheme.ink,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: hintText,
                    hintStyle: const TextStyle(
                      fontSize: 12.8,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF94A3B8),
                    ),
                    contentPadding: EdgeInsets.fromLTRB(
                      (prefixWidget == null && prefixIcon == null) ? 12 : 0,
                      11,
                      suffixWidget == null ? 12 : 4,
                      11,
                    ),
                  ),
                ),
              ),
              ?suffixWidget,
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEnvToggleButton({
    required String label,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? _PaymentTheme.blue : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x221D6BFF),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.8,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF334155),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
