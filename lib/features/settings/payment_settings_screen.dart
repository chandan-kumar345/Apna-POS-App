import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_service.dart';
import '../../core/models/payment_settings_model.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/utils/payment_settings_resolver.dart';
import '../../core/widgets/pos_screen_top_header.dart';

/// Multi-channel Payment Settings configuration screen for Profile Ordering
/// (Online Ordering / Website) and Table Ordering (QR) (Dine-in Table QR).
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
  bool _isSaving = false;
  bool _isLoadingRemote = false;
  String? _errorMessage;

  late final TextEditingController _codLimitCtrl;
  late final TextEditingController _codChargeCtrl;

  @override
  void initState() {
    super.initState();
    _codLimitCtrl = TextEditingController();
    _codChargeCtrl = TextEditingController();
    _hydrateFromRestaurant(_db.restaurant);
    _syncLatestFromServer();
  }

  @override
  void dispose() {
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
    _syncControllersFromCurrentChannel();
  }

  void _syncControllersFromCurrentChannel() {
    final cfg = _currentChannel;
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
    } finally {
      if (mounted) {
        setState(() => _isLoadingRemote = false);
      }
    }
  }

  void _commitCurrentControllers() {
    final parsedLimit = _parseAmount(_codLimitCtrl.text).clamp(0.0, 1000000.0);
    final parsedCharge = _parseAmount(_codChargeCtrl.text).clamp(0.0, 5000.0);
    _updateCurrentChannel(
      _currentChannel.copyWith(
        codLimit: parsedLimit,
        codChargeAmount: parsedCharge,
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

  Future<void> _openGatewayPickerSheet() async {
    final cfg = _currentChannel;
    final options = <String>{
      ..._settings.upiOptions,
      if (cfg.upiId.trim().isNotEmpty) cfg.upiId.trim(),
    }.toList();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'UPI / Payment Gateway',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Choose a merchant UPI VPA or payment gateway for online checkout.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 14),
                for (final vpa in options)
                  _buildGatewayOptionTile(
                    sheetCtx: sheetCtx,
                    icon: Icons.qr_code_2_rounded,
                    title: vpa,
                    subtitle: PaymentSettingsResolver.inferUpiProvider(vpa),
                    isSelected: cfg.gatewayType == 'upi' && cfg.upiId == vpa,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      setState(() {
                        _errorMessage = null;
                        _updateCurrentChannel(
                          cfg.copyWith(gatewayType: 'upi', upiId: vpa),
                        );
                      });
                    },
                  ),
                _buildGatewayOptionTile(
                  sheetCtx: sheetCtx,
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
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      _showAddUpiDialog();
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add / Edit UPI VPA ID'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4338CA),
                      side: const BorderSide(color: Color(0xFF818CF8)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGatewayOptionTile({
    required BuildContext sheetCtx,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF5F3FF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color:
                isSelected ? const Color(0xFF7C3AED) : const Color(0xFFE2E8F0),
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFFEDE9FE)
                    : const Color(0xFFE2E8F0).withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                icon,
                size: 18,
                color: isSelected
                    ? const Color(0xFF6D28D9)
                    : const Color(0xFF334155),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: isSelected
                  ? const Color(0xFF6D28D9)
                  : const Color(0xFF94A3B8),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddUpiDialog() async {
    final controller = TextEditingController(text: _currentChannel.upiId);
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: const Text(
                'Enter UPI VPA ID',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Customers paying online via UPI will pay directly to this VPA ID.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'e.g. 9709593705@ybl',
                      prefixIcon: const Icon(Icons.qr_code_2_rounded),
                      errorText: dialogError,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final check =
                        PaymentSettingsResolver.validateUpiVpa(controller.text);
                    if (!check.isValid) {
                      setDialogState(() => dialogError = check.message);
                      return;
                    }
                    Navigator.pop(dialogCtx);
                    setState(() {
                      _errorMessage = null;
                      _updateCurrentChannel(
                        _currentChannel.copyWith(
                          gatewayType: 'upi',
                          upiId: check.normalizedVpa,
                        ),
                      );
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF061A46),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Apply UPI ID'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      Future<void>.delayed(
        const Duration(milliseconds: 200),
        controller.dispose,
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
      setState(() => _errorMessage = 'COD Limit cannot be negative.');
      return;
    }

    if (cfg.codEnabled && cfg.applyCodCharges && cfg.codChargeAmount < 0) {
      setState(() => _errorMessage = 'COD charges cannot be negative.');
      return;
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

  @override
  Widget build(BuildContext context) {
    final storeTitle = _db.restaurant?.name;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: const Color(0xFF031024),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF031024),
              Color(0xFF072146),
              Color(0xFF0A2E5C),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PosScreenTopHeader(
                storeTitle: storeTitle,
                onLogoTap: () => Navigator.maybePop(context),
                onStoreTap: () => Navigator.maybePop(context),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFFFFFFFF),
                        Color(0xFFF3F7FD),
                      ],
                    ),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _buildSheetSubHeader(),
                      if (_isLoadingRemote)
                        const LinearProgressIndicator(
                          minHeight: 2,
                          color: Color(0xFF2563EB),
                          backgroundColor: Colors.transparent,
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            12,
                            8,
                            12,
                            10 + bottomInset,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 600),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_errorMessage != null) ...[
                                    _buildErrorBanner(_errorMessage!),
                                    const SizedBox(height: 8),
                                  ],
                                  _buildScopeSectionCard(),
                                  const SizedBox(height: 8),
                                  _buildPaymentMethodsCard(),
                                  const SizedBox(height: 8),
                                  _buildAdditionalSettingsCard(),
                                  const SizedBox(height: 10),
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
        ),
      ),
    );
  }

  Widget _buildSheetSubHeader() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE6EEF8), width: 1),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Tooltip(
                message: 'Back',
                child: Material(
                  color: const Color(0xFFF8FAFC),
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: () => Navigator.maybePop(context),
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Color(0xFF0F172A),
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Payment Settings',
                      style: TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1.15,
                      ),
                    ),
                    SizedBox(height: 1),
                    Text(
                      'Configure payment methods for your ordering profiles.',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF041434), Color(0xFF0A326E)],
                  ),
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF05163B).withValues(alpha: 0.16),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const PaymentSettingsHeaderGraphic(size: Size(60, 40)),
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

  Widget _buildSectionContainer({required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE6F7), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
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
    String? subtitle,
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
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.8,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.2,
                  height: 1.15,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.3,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                    height: 1.2,
                  ),
                ),
              ],
            ],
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
            iconBg: const Color(0xFFEDE9FE),
            iconColor: const Color(0xFF7C3AED),
            title: 'Apply Settings For',
            subtitle: 'Choose where these payment methods will be available.',
          ),
          const SizedBox(height: 7),
          LayoutBuilder(
            builder: (context, constraints) {
              final profileTile = _buildScopeOptionTile(
                scopeKey: 'profile',
                icon: Icons.shopping_cart_outlined,
                iconBg: const Color(0xFFF3EEFF),
                iconColor: const Color(0xFF7C3AED),
                title: 'Profile Ordering',
                subtitle: '(Online Ordering / Website)',
                isSelected: _activeScope == 'profile',
              );
              final qrTile = _buildScopeOptionTile(
                scopeKey: 'table_qr',
                icon: Icons.qr_code_scanner_rounded,
                iconBg: const Color(0xFFE0F2FE),
                iconColor: const Color(0xFF0284C7),
                title: 'Table Ordering (QR)',
                subtitle: '(Dine-in Table QR)',
                isSelected: _activeScope == 'table_qr',
              );

              if (constraints.maxWidth >= 300) {
                return Row(
                  children: [
                    Expanded(child: profileTile),
                    const SizedBox(width: 8),
                    Expanded(child: qrTile),
                  ],
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [profileTile, qrTile],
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
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool isSelected,
  }) {
    return InkWell(
      onTap: () => _switchScope(scopeKey),
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6.5),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF5F3FF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color:
                isSelected ? const Color(0xFF7C3AED) : const Color(0xFFE2E8F0),
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(icon, size: 14, color: iconColor),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.2,
                      height: 1.15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 9.2,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.1,
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 15,
              color: isSelected
                  ? const Color(0xFF6D28D9)
                  : const Color(0xFF94A3B8),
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
            iconBg: const Color(0xFFE0ECFF),
            iconColor: const Color(0xFF2563EB),
            title: 'Payment Methods',
            subtitle: 'Enable and configure the payment options for customers.',
          ),
          const SizedBox(height: 8),
          _buildMethodToggleHeader(
            icon: Icons.storefront_rounded,
            iconBg: const Color(0xFFE2FBE9),
            iconColor: const Color(0xFF16A34A),
            title: 'Pay at Store',
            subtitle:
                'Customer will pay at the outlet (e.g., Cash, Card, UPI).',
            value: cfg.payAtStoreEnabled,
            onChanged: (v) =>
                _toggleTopMethod(methodKey: 'pay_at_store', nextValue: v),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Divider(color: Color(0xFFE7EEF8), height: 1, thickness: 1),
          ),
          _buildMethodToggleHeader(
            icon: Icons.phone_android_rounded,
            iconBg: const Color(0xFFF1EAFF),
            iconColor: const Color(0xFF7C3AED),
            title: 'Online Payment',
            subtitle:
                'Allow customers to pay online (UPI, Cards, Net Banking, Wallets).',
            value: cfg.onlinePaymentEnabled,
            onChanged: (v) => _toggleTopMethod(
              methodKey: 'online_payment',
              nextValue: v,
            ),
            trailingExtra: InkWell(
              onTap: () => setState(() => _onlineExpanded = !_onlineExpanded),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Icon(
                  _onlineExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: const Color(0xFF475569),
                  size: 20,
                ),
              ),
            ),
          ),
          if (_onlineExpanded) ...[
            const SizedBox(height: 6),
            _buildMethodInsetBox(child: _buildOnlinePaymentDetails(cfg)),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Divider(color: Color(0xFFE7EEF8), height: 1, thickness: 1),
          ),
          _buildMethodToggleHeader(
            icon: Icons.local_shipping_outlined,
            iconBg: const Color(0xFFFFF3DE),
            iconColor: const Color(0xFFD97706),
            title: 'Cash on Delivery (COD)',
            subtitle: 'Allow customers to pay when the order is delivered.',
            value: cfg.codEnabled,
            onChanged: (v) => _toggleTopMethod(methodKey: 'cod', nextValue: v),
          ),
          if (cfg.codEnabled) ...[
            const SizedBox(height: 6),
            _buildMethodInsetBox(child: _buildCodConfigRow(cfg)),
          ],
        ],
      ),
    );
  }

  Widget _buildMethodInsetBox({required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFFE6EEF8)),
      ),
      child: child,
    );
  }

  Widget _buildMethodToggleHeader({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? trailingExtra,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 17, color: iconColor),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.2,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 10.3,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Transform.scale(
          scale: 0.78,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: const Color(0xFF16A34A),
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFCBD5E1),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        if (trailingExtra != null) trailingExtra,
      ],
    );
  }

  Widget _buildOnlinePaymentDetails(ChannelPaymentConfig cfg) {
    final gatewayText = cfg.gatewayType == 'razorpay'
        ? 'Razorpay Gateway'
        : (cfg.upiId.trim().isNotEmpty ? cfg.upiId.trim() : 'Set UPI VPA ID');

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: cfg.onlinePaymentEnabled ? 1.0 : 0.55,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isSideBySide = constraints.maxWidth >= 290;

          final gatewayColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'UPI / Payment Gateway',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 4),
              InkWell(
                onTap: _openGatewayPickerSheet,
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0xFFDCE4F2)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.qr_code_2_rounded,
                        size: 14,
                        color: Color(0xFF334155),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          gatewayText,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: Color(0xFF475569),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );

          final acceptedColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Flexible(
                    child: Text(
                      'Accepted Payment Methods',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message:
                        'Customers see only these checked online options during checkout.',
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: const Color(0xFF64748B).withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _buildCheckPill(
                    label: 'UPI',
                    checked: cfg.acceptedMethods.upi,
                    onTap: () => _toggleAcceptedOnlineMethod(
                      key: 'upi',
                      nextValue: !cfg.acceptedMethods.upi,
                    ),
                  ),
                  _buildCheckPill(
                    label: 'Cards',
                    checked: cfg.acceptedMethods.cards,
                    onTap: () => _toggleAcceptedOnlineMethod(
                      key: 'cards',
                      nextValue: !cfg.acceptedMethods.cards,
                    ),
                  ),
                  _buildCheckPill(
                    label: 'Net Banking',
                    checked: cfg.acceptedMethods.netBanking,
                    onTap: () => _toggleAcceptedOnlineMethod(
                      key: 'netBanking',
                      nextValue: !cfg.acceptedMethods.netBanking,
                    ),
                  ),
                  _buildCheckPill(
                    label: 'Wallets',
                    checked: cfg.acceptedMethods.wallets,
                    onTap: () => _toggleAcceptedOnlineMethod(
                      key: 'wallets',
                      nextValue: !cfg.acceptedMethods.wallets,
                    ),
                  ),
                ],
              ),
            ],
          );

          if (isSideBySide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 10, child: gatewayColumn),
                Container(
                  width: 1,
                  height: 52,
                  margin: const EdgeInsets.symmetric(horizontal: 7),
                  color: const Color(0xFFE5ECF6),
                ),
                Expanded(flex: 12, child: acceptedColumn),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              gatewayColumn,
              const SizedBox(height: 8),
              acceptedColumn,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCheckPill({
    required String label,
    required bool checked,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: checked ? const Color(0xFF6D28D9) : Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: checked
                      ? const Color(0xFF6D28D9)
                      : const Color(0xFF94A3B8),
                  width: 1.2,
                ),
              ),
              child: checked
                  ? const Icon(Icons.check_rounded, size: 10, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.2,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCodConfigRow(ChannelPaymentConfig cfg) {
    final codLimitSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'COD Limit',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message:
                  'Maximum order amount allowed for Cash on Delivery. Set 0 for unlimited.',
              child: Icon(
                Icons.info_outline_rounded,
                size: 13,
                color: const Color(0xFF64748B).withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _buildCurrencyInputBox(
          controller: _codLimitCtrl,
          enabled: cfg.codEnabled,
          onChanged: (_) => _commitCurrentControllers(),
        ),
      ],
    );

    final codChargesSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: InkWell(
                onTap: () {
                  _commitCurrentControllers();
                  setState(() {
                    _updateCurrentChannel(
                      cfg.copyWith(applyCodCharges: !cfg.applyCodCharges),
                    );
                  });
                },
                borderRadius: BorderRadius.circular(5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: cfg.applyCodCharges
                            ? const Color(0xFF6D28D9)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: cfg.applyCodCharges
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFF94A3B8),
                          width: 1.2,
                        ),
                      ),
                      child: cfg.applyCodCharges
                          ? const Icon(
                              Icons.check_rounded,
                              size: 10,
                              color: Colors.white,
                            )
                          : null,
                    ),
                    const SizedBox(width: 4),
                    const Flexible(
                      child: Text(
                        'Apply COD Charges',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 3),
            Tooltip(
              message:
                  'Optional handling fee added when customer chooses Cash on Delivery.',
              child: Icon(
                Icons.info_outline_rounded,
                size: 13,
                color: const Color(0xFF64748B).withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _buildCurrencyInputBox(
          controller: _codChargeCtrl,
          enabled: cfg.codEnabled && cfg.applyCodCharges,
          onChanged: (_) => _commitCurrentControllers(),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 280) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: codLimitSection),
              const SizedBox(width: 8),
              Expanded(child: codChargesSection),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            codLimitSection,
            const SizedBox(height: 8),
            codChargesSection,
          ],
        );
      },
    );
  }

  Widget _buildCurrencyInputBox({
    required TextEditingController controller,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    final currency = _db.restaurant?.currencySymbol ?? '₹';

    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFDCE4F2)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: double.infinity,
            decoration: const BoxDecoration(
              color: Color(0xFFF1F5FA),
              borderRadius: BorderRadius.horizontal(left: Radius.circular(8)),
              border: Border(right: BorderSide(color: Color(0xFFDCE4F2))),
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
                color: enabled
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF64748B),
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
      constraints: const BoxConstraints(minWidth: 128, maxWidth: 148),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFDCE4F2)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: currentDefault,
          isDense: true,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: Color(0xFF334155),
          ),
          style: const TextStyle(
            fontSize: 11.2,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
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
            icon: Icons.settings_outlined,
            iconBg: const Color(0xFFE0ECFF),
            iconColor: const Color(0xFF2563EB),
            title: 'Additional Settings',
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const defaultLabel = Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFE2FBE9),
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: Color(0xFF16A34A),
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Default Payment Method',
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            height: 1.15,
                          ),
                        ),
                        Text(
                          'Select the preferred payment method at checkout.',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF64748B),
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth >= 290) {
                return Row(
                  children: [
                    const Expanded(child: defaultLabel),
                    const SizedBox(width: 8),
                    defaultMethodPicker,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  defaultLabel,
                  const SizedBox(height: 6),
                  defaultMethodPicker,
                ],
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: Divider(color: Color(0xFFE7EEF8), height: 1, thickness: 1),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const showLabel = Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFF1EAFF),
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Icon(
                        Icons.assignment_outlined,
                        size: 16,
                        color: Color(0xFF7C3AED),
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Show Payment Options',
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            height: 1.15,
                          ),
                        ),
                        Text(
                          'Choose how to display payment options to customers.',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF64748B),
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final radioChoices = <Widget>[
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
                  label: 'Show Selected Only',
                  selected: cfg.showOptionsMode == 'selected_only',
                  onTap: () {
                    _commitCurrentControllers();
                    setState(() {
                      _updateCurrentChannel(
                        cfg.copyWith(showOptionsMode: 'selected_only'),
                      );
                    });
                  },
                ),
              ];

              if (constraints.maxWidth >= 310) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(child: showLabel),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        radioChoices[0],
                        const SizedBox(height: 4),
                        radioChoices[1],
                      ],
                    ),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  showLabel,
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: radioChoices,
                  ),
                ],
              );
            },
          ),
        ],
      ),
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
          Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(
                color: selected
                    ? const Color(0xFF6D28D9)
                    : const Color(0xFF94A3B8),
                width: selected ? 1.6 : 1.2,
              ),
            ),
            child: selected
                ? Center(
                    child: Container(
                      width: 7.5,
                      height: 7.5,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF6D28D9),
                      ),
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.8,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveButton() {
    return InkWell(
      onTap: _isSaving ? null : _handleSave,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color(0xFF031024),
              Color(0xFF072146),
              Color(0xFF0A2E5C),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF051842).withValues(alpha: 0.24),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 7),
                    Text(
                      'Save Payment Settings',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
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

/// Crisp vector illustration of a card, QR plaque, verified payment phone, and
/// gold coins for the Payment Settings dark navy header.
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

    // 1. Sparks top-left of QR card
    final sparkPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(px(0.06), py(0.32)), Offset(px(0.14), py(0.38)), sparkPaint);
    canvas.drawLine(Offset(px(0.11), py(0.18)), Offset(px(0.17), py(0.27)), sparkPaint);

    // 2. White QR Plaque tilted in center
    canvas.save();
    canvas.translate(px(0.45), py(0.33));
    canvas.rotate(-0.18);
    final qrRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.34, height: w * 0.34),
      const Radius.circular(6),
    );
    canvas.drawRRect(qrRect, Paint()..color = Colors.white);
    final qrDark = Paint()..color = const Color(0xFF0F172A);
    final qrSize = w * 0.34;
    final pad = qrSize * 0.17;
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
    canvas.drawRect(
      Rect.fromLTWH(-qrSize * 0.06, -qrSize * 0.05, box * 0.7, box * 0.7),
      qrDark,
    );
    canvas.drawRect(
      Rect.fromLTWH(qrSize * 0.10, qrSize * 0.12, box * 0.7, box * 0.7),
      qrDark,
    );
    canvas.restore();

    // 3. Purple Credit Card tilted lower-left
    canvas.save();
    canvas.translate(px(0.24), py(0.68));
    canvas.rotate(0.14);
    final cardRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.42, height: h * 0.38),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      cardRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
        ).createShader(cardRect.outerRect),
    );
    canvas.drawRect(
      Rect.fromLTWH(-w * 0.21, -h * 0.09, w * 0.42, h * 0.09),
      Paint()..color = const Color(0xFF1E1B4B).withValues(alpha: 0.7),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-w * 0.15, h * 0.05, w * 0.14, h * 0.06),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFDDD6FE),
    );
    canvas.restore();

    // 4. Smartphone with verified green checkmark on right
    canvas.save();
    canvas.translate(px(0.75), py(0.50));
    canvas.rotate(0.20);
    final phoneRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.31, height: h * 0.74),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      phoneRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF60A5FA), Color(0xFF2563EB)],
        ).createShader(phoneRect.outerRect),
    );
    final screenRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.25, height: h * 0.60),
      const Radius.circular(5),
    );
    canvas.drawRRect(screenRect, Paint()..color = Colors.white);
    canvas.drawCircle(
      Offset.zero,
      w * 0.085,
      Paint()..color = const Color(0xFF22C55E),
    );
    final checkPath = Path()
      ..moveTo(-w * 0.036, 0)
      ..lineTo(-w * 0.008, w * 0.03)
      ..lineTo(w * 0.042, -w * 0.025);
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    // 5. Two mini stacks of gold coins at bottom-right
    _drawCoinStack(canvas, Offset(px(0.68), py(0.84)), w * 0.13, 2);
    _drawCoinStack(canvas, Offset(px(0.84), py(0.80)), w * 0.14, 3);
  }

  void _drawCoinStack(Canvas canvas, Offset baseCenter, double width, int count) {
    final coinPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFDE047), Color(0xFFD97706)],
      ).createShader(Rect.fromCenter(center: baseCenter, width: width, height: 14));
    final rimPaint = Paint()
      ..color = const Color(0xFFB45309)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (int i = 0; i < count; i++) {
      final rect = Rect.fromCenter(
        center: baseCenter.translate(0, -i * 4.2),
        width: width,
        height: 5.5,
      );
      canvas.drawOval(rect, coinPaint);
      canvas.drawOval(rect, rimPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
