import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/services/onboarding_service.dart';
import '../dashboard/main_layout.dart';
import 'widgets/business_setup_completed_dialog.dart';

/// Shared visual tokens matching the Light Porcelain Neumorphic Settings UI.
abstract final class _OrderTheme {
  static const Color pageTop = Color(0xFFEDF4FC);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color headerSky = Color(0xFFE8F1FE);
  static const Color headerWaveTop = Color(0xFFFFFFFF);
  static const Color headerWaveBottom = Color(0xFFF4F8FF);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF7FAFF);

  static const Color insetBottom = Color(0xFFF9FBFF);
  static const Color insetBg = Color(0xFFF2F6FD);
  static const Color prefixBg = Color(0xFFE9F0FA);

  static const Color insetBorder = Color(0xFFDDE7F6);
  static const Color inputBorder = Color(0xFFD5E1F2);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);

  static const Color cobaltStart = Color(0xFF0B6BFF);
  static const Color cobaltEnd = Color(0xFF2386FF);
  static const Color brandBlue = Color(0xFF156EF5);
  static const Color brandBlueSoft = Color(0xFFE6F0FF);
  static const Color brandBlueSoftEnd = Color(0xFFDCEBFF);

  static const Color selectedCardTop = Color(0xFFEBF4FF);
  static const Color selectedCardBottom = Color(0xFFF7FBFF);
  static const Color selectedBorder = Color(0xFF2484F7);

  static const Color violet = Color(0xFF5B4AF5);
  static const Color violetSoft = Color(0xFFEDE8FF);
  static const Color violetSoftEnd = Color(0xFFE3DBFF);

  static const Color green = Color(0xFF16A34A);
  static const Color greenDark = Color(0xFF15803D);
  static const Color greenSoft = Color(0xFFDCFCE7);
  static const Color greenSoftEnd = Color(0xFFD1FAE5);
  static const Color greenTintBg = Color(0xFFF0FDF4);

  static const Color red = Color(0xFFDC2626);

  static const Color amber = Color(0xFFB45309);
  static const Color amberSoft = Color(0xFFFEF3C7);
  static const Color amberSoftEnd = Color(0xFFFDE68A);

  static List<BoxShadow> get cardShadows => [
        BoxShadow(
          color: const Color(0xFFB8CBE4).withValues(alpha: 0.40),
          blurRadius: 18,
          offset: const Offset(0, 7),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.96),
          blurRadius: 10,
          offset: const Offset(-3, -3),
        ),
      ];

  static List<BoxShadow> get softShadows => [
        BoxShadow(
          color: const Color(0xFFB9CCE6).withValues(alpha: 0.34),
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

/// Order & Business Configuration screen shared between onboarding setup (`isFromOnboarding = true`)
/// and Settings Hub management (`isFromOnboarding = false`).
class BusinessSettingsScreen extends StatefulWidget {
  final bool isFromOnboarding;

  const BusinessSettingsScreen({
    super.key,
    this.isFromOnboarding = true,
  });

  @override
  State<BusinessSettingsScreen> createState() => _BusinessSettingsScreenState();
}

class _BusinessSettingsScreenState extends State<BusinessSettingsScreen> {
  final DatabaseService _db = DatabaseService();

  static const List<double> _standardGstOptions = [0.0, 5.0, 12.0, 18.0, 28.0];
  static const List<int> _tableQuickPresets = [5, 10, 12, 15, 20, 30];
  static const List<String> _upiHandles = [
    '@oksbi',
    '@okicici',
    '@ybl',
    '@paytm',
    '@okaxis',
  ];
  static final RegExp _gstinPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
  );

  late final TextEditingController _gstNumberController;
  late final TextEditingController _tableCountController;
  late final TextEditingController _upiIdController;

  Set<String> _selectedServices = {'Dine In'};
  String _billingType = 'GST'; // 'GST' | 'Non-GST'
  double _gstPercentage = 5.0;
  bool _isCustomGstSelected = false;
  String _restaurantType = 'Both'; // 'Veg' | 'Non-Veg' | 'Both'
  int _tableCount = 12;

  bool _isLoading = false;
  bool _isLoadingRemote = false;
  bool _hasDirtyEdit = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _gstNumberController = TextEditingController();
    _tableCountController = TextEditingController();
    _upiIdController = TextEditingController();

    if (widget.isFromOnboarding) {
      _db.saveOnboardingProgress(route: 'business_settings', step: 7);
    }

    _hydrateFromRestaurant(_db.restaurant);
    if (!widget.isFromOnboarding) {
      _syncLatestFromServer();
    }
  }

  @override
  void dispose() {
    _gstNumberController.dispose();
    _tableCountController.dispose();
    _upiIdController.dispose();
    super.dispose();
  }

  void _hydrateFromRestaurant(RestaurantModel? rest) {
    if (rest != null) {
      final normalizedServices = RestaurantModel.normalizeServicesList(
        rest.services,
      );
      _selectedServices = normalizedServices.isNotEmpty
          ? normalizedServices.toSet()
          : {'Dine In'};
      _billingType = RestaurantModel.normalizeBillingType(rest.billingType);
      _gstNumberController.text = rest.gstNumber.trim().toUpperCase();
      if (_billingType == 'GST') {
        _gstPercentage = rest.taxRate >= 0 ? rest.taxRate : 5.0;
      } else {
        _gstPercentage = rest.taxRate > 0 ? rest.taxRate : 5.0;
      }
      _isCustomGstSelected = !_standardGstOptions.contains(_gstPercentage);
      _restaurantType = RestaurantModel.normalizeRestaurantType(
        rest.restaurantType,
      );
      _tableCount = rest.tableCount > 0 ? rest.tableCount : 12;

      final primaryUpi = rest.upiId.trim();
      final channelUpi = rest.paymentSettings.profile.upiId.trim();
      if (primaryUpi.isNotEmpty &&
          !primaryUpi.toLowerCase().contains('apnapos')) {
        _upiIdController.text = primaryUpi;
      } else if (channelUpi.isNotEmpty &&
          !channelUpi.toLowerCase().contains('apnapos')) {
        _upiIdController.text = channelUpi;
      } else {
        _upiIdController.text = '';
      }
    } else {
      _selectedServices = {'Dine In'};
      _billingType = 'GST';
      _gstNumberController.text = '';
      _gstPercentage = 5.0;
      _isCustomGstSelected = false;
      _restaurantType = 'Both';
      _tableCount = 12;
      _upiIdController.text = '';
    }
    _tableCountController.text = '$_tableCount';
  }

  Future<void> _syncLatestFromServer() async {
    if (!mounted) return;
    setState(() => _isLoadingRemote = true);
    try {
      final latest = await _db.fetchOrderSettings();
      if (!mounted) return;
      if (latest != null && !_hasDirtyEdit) {
        setState(() => _hydrateFromRestaurant(latest));
      }
    } catch (_) {
      // Keep local snapshot silently on network errors
    } finally {
      if (mounted) setState(() => _isLoadingRemote = false);
    }
  }

  String _formatPercent(double val) {
    return val % 1 == 0 ? val.toInt().toString() : val.toStringAsFixed(1);
  }

  void _toggleServiceChannel(String channel) {
    if (_selectedServices.contains(channel)) {
      if (_selectedServices.length <= 1) {
        setState(() {
          _errorMessage = 'Keep at least one order channel active.';
        });
        return;
      }
      setState(() {
        _hasDirtyEdit = true;
        _errorMessage = null;
        _selectedServices.remove(channel);
      });
    } else {
      setState(() {
        _hasDirtyEdit = true;
        _errorMessage = null;
        _selectedServices.add(channel);
      });
    }
  }

  void _updateTableCount(int nextCount) {
    final clamped = nextCount.clamp(1, 200);
    setState(() {
      _hasDirtyEdit = true;
      _errorMessage = null;
      _tableCount = clamped;
      _tableCountController.value = TextEditingValue(
        text: '$clamped',
        selection: TextSelection.collapsed(offset: '$clamped'.length),
      );
    });
  }

  void _applyUpiHandle(String handle) {
    final current = _upiIdController.text.trim();
    final atIdx = current.indexOf('@');
    final prefix = atIdx >= 0 ? current.substring(0, atIdx) : current;
    final nextText = prefix.isEmpty ? 'merchant$handle' : '$prefix$handle';
    setState(() {
      _hasDirtyEdit = true;
      _errorMessage = null;
      _upiIdController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
    });
  }

  Future<void> _showCustomGstDialog() async {
    final customValue = await showDialog<double>(
      context: context,
      barrierColor: const Color(0xFF04132C).withValues(alpha: 0.48),
      builder: (_) => _CustomGstDialog(
        initialRate: _isCustomGstSelected ? _gstPercentage : null,
      ),
    );
    if (customValue != null && mounted) {
      setState(() {
        _hasDirtyEdit = true;
        _errorMessage = null;
        _gstPercentage = customValue;
        _isCustomGstSelected = !_standardGstOptions.contains(customValue);
      });
    }
  }

  void _showFieldInfoDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: _OrderTheme.ink,
          ),
        ),
        content: Text(
          body,
          style: const TextStyle(
            fontSize: 13.5,
            color: _OrderTheme.inkSecondary,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSaveSettings() async {
    if (_selectedServices.isEmpty) {
      setState(() {
        _errorMessage = 'Please select at least one order channel.';
      });
      return;
    }

    final cleanGstNumber = _gstNumberController.text.trim().toUpperCase();
    if (_billingType == 'GST' && cleanGstNumber.length < 3) {
      setState(() {
        _errorMessage =
            'Please enter your GSTIN number (min 3 characters) or switch to Non-GST.';
      });
      return;
    }

    final parsedTableInput = int.tryParse(_tableCountController.text.trim());
    final effectiveTableInput = parsedTableInput ?? _tableCount;
    if (_selectedServices.contains('Dine In') && effectiveTableInput <= 0) {
      setState(() {
        _errorMessage = 'Please specify at least 1 dining table for Dine-In.';
      });
      return;
    }
    if (effectiveTableInput > 0 && effectiveTableInput != _tableCount) {
      _tableCount = effectiveTableInput.clamp(1, 200);
    }

    final upiText = _upiIdController.text.trim();
    if (upiText.isNotEmpty && !upiText.contains('@')) {
      setState(() {
        _errorMessage =
            'Enter a valid UPI ID (e.g. name@upi) or leave it blank.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final String restTypeToken = _restaurantType.toLowerCase() == 'veg'
          ? 'pure_veg'
          : (_restaurantType.toLowerCase() == 'non-veg' ? 'non_veg' : 'both');

      final int effectiveCount =
          _selectedServices.contains('Dine In') ? _tableCount : 0;
      final existingPm = _db.restaurant?.paymentSettings;
      final preserveCard = existingPm?.profile.acceptedMethods.cards ?? false;
      final isAuthenticated = await _db.hasAuthenticatedSession();

      if (widget.isFromOnboarding || isAuthenticated) {
        await OnboardingService().saveOrderSettings(
          services: {
            'dineIn': _selectedServices.contains('Dine In'),
            'takeaway': _selectedServices.contains('Takeaway'),
            'delivery': _selectedServices.contains('Delivery'),
          },
          taxType: _billingType == 'GST' ? 'gst' : 'no_gst',
          gstNumber: _billingType == 'GST' ? cleanGstNumber : '',
          taxPercentage: _billingType == 'GST' ? _gstPercentage : null,
          restaurantType: restTypeToken,
          paymentMethods: {
            'cash': existingPm?.profile.payAtStoreEnabled ?? true,
            'upi': upiText.isNotEmpty,
            'card': preserveCard,
          },
          upiId: upiText,
          tableCount: effectiveCount,
          isFromOnboarding: widget.isFromOnboarding,
        );
      } else {
        await _db.applyLocalOrderSettings(
          services: _selectedServices.toList(),
          billingType: _billingType,
          gstNumber: cleanGstNumber,
          taxRate: _billingType == 'GST' ? _gstPercentage : 0.0,
          restaurantType: _restaurantType,
          upiId: upiText,
          tableCount: effectiveCount,
          deliveryEnabled: _selectedServices.contains('Delivery'),
        );
      }

      await _db.syncTableCount(effectiveCount);

      if (widget.isFromOnboarding) {
        final completeData = await OnboardingService().completeOnboarding();
        await _db.saveOnboardingProgress(route: 'completed', step: 8);

        final activeBizId = completeData['businessId']?.toString() ??
            (completeData['business'] is Map
                ? completeData['business']['_id']?.toString()
                : null) ??
            _db.currentBusinessId;

        if (!mounted) return;
        setState(() => _isLoading = false);

        await _showOnboardingSuccessDialog(
          activeBizId,
          completeData: completeData,
        );
      } else {
        if (!mounted) return;
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _OrderTheme.greenDark,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            content: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Order settings updated successfully!',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _resolveCompletedBusinessName(Map<String, dynamic>? completeData) {
    final business = completeData?['business'];
    if (business is Map) {
      final profile = business['profile'];
      if (profile is Map) {
        final companyName = profile['companyName']?.toString().trim() ?? '';
        if (companyName.isNotEmpty) return companyName;
        final profileName = profile['name']?.toString().trim() ?? '';
        if (profileName.isNotEmpty) return profileName;
      }
      final topName = business['name']?.toString().trim() ?? '';
      if (topName.isNotEmpty) return topName;
    }

    final user = completeData?['user'];
    if (user is Map) {
      final userCompany = user['companyName']?.toString().trim() ?? '';
      if (userCompany.isNotEmpty) return userCompany;
    }

    final restaurantName = _db.restaurant?.name.trim() ?? '';
    if (restaurantName.isNotEmpty) return restaurantName;

    final currentUserCompany = _db.currentUser?.companyName?.trim() ?? '';
    if (currentUserCompany.isNotEmpty) return currentUserCompany;

    return 'Your Business';
  }

  bool _resolveOnboardingActiveStatus(
    Map<String, dynamic>? completeData,
    String businessId,
  ) {
    if (completeData != null &&
        completeData.containsKey('onboardingCompleted')) {
      return completeData['onboardingCompleted'] == true;
    }
    return (_db.restaurant?.isOnboarded ?? false) ||
        businessId.trim().isNotEmpty;
  }

  Future<void> _showOnboardingSuccessDialog(
    String businessId, {
    Map<String, dynamic>? completeData,
  }) async {
    final businessName = _resolveCompletedBusinessName(completeData);
    final isActive = _resolveOnboardingActiveStatus(completeData, businessId);
    final gstText = _formatPercent(_gstPercentage);
    final billingSummary =
        _billingType == 'GST' ? 'GST $gstText%' : 'Non-GST';
    final upiText = _upiIdController.text.trim();

    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xFF04132C).withValues(alpha: 0.72),
      builder: (BuildContext dialogContext) {
        void launchMainLayout({int? tabIndex}) {
          Navigator.of(dialogContext).pop();
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => MainLayout(initialTabIndex: tabIndex),
            ),
            (route) => false,
          );
        }

        return BusinessSetupCompletedDialog(
          businessId: businessId,
          businessName: businessName,
          isActive: isActive,
          companyLogoPath: _db.companyLogoPath,
          services: _selectedServices.toList(),
          tableCount: _selectedServices.contains('Dine In') ? _tableCount : 0,
          billingSummary: billingSummary,
          upiId: upiText.isNotEmpty ? upiText : null,
          menuItemCount: _db.menuItems.length,
          onNavigateToTab: (tabIndex) => launchMainLayout(tabIndex: tabIndex),
          onLaunchPos: () => launchMainLayout(),
        );
      },
    );
  }

  void _handleBackNavigation() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const MainLayout()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final pinSaveBar = viewportHeight >= 520;
    final companyName = _db.restaurant?.companyName.trim().isNotEmpty == true
        ? _db.restaurant!.companyName.trim()
        : (_db.restaurant?.name.trim().isNotEmpty == true
            ? _db.restaurant!.name.trim()
            : (_db.currentUser?.companyName?.trim().isNotEmpty == true
                ? _db.currentUser!.companyName!.trim()
                : 'Your Restaurant'));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _OrderTheme.pageTop,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _OrderTheme.pageTop,
                _OrderTheme.pageMid,
                _OrderTheme.pageBottom,
              ],
            ),
          ),
          child: Column(
            children: [
              _OrderHeaderBanner(
                onBack: _handleBackNavigation,
                subtitle: widget.isFromOnboarding
                    ? '$companyName • Configure order channels, GST & tables.'
                    : 'Configure order channels, GST billing, menu & tables.',
              ),
              if (_isLoadingRemote)
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _OrderTheme.brandBlue,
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
                          8,
                          14,
                          (pinSaveBar ? 14 : 20) +
                              MediaQuery.viewInsetsOf(context).bottom,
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
                                _buildServicesSection(),
                                const SizedBox(height: 12),
                                _buildBillingGstSection(),
                                const SizedBox(height: 12),
                                _buildRestaurantTypeSection(),
                                AnimatedCrossFade(
                                  duration: const Duration(milliseconds: 220),
                                  sizeCurve: Curves.easeOutCubic,
                                  crossFadeState:
                                      _selectedServices.contains('Dine In')
                                          ? CrossFadeState.showFirst
                                          : CrossFadeState.showSecond,
                                  firstChild: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const SizedBox(height: 12),
                                      _buildTablesSection(),
                                    ],
                                  ),
                                  secondChild: const SizedBox.shrink(),
                                ),
                                const SizedBox(height: 12),
                                _buildPaymentMethodsSection(),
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
            _OrderTheme.pageMid.withValues(alpha: 0.0),
            _OrderTheme.pageBottom.withValues(alpha: 0.94),
            _OrderTheme.pageBottom,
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
          IconButton(
            onPressed: () => setState(() => _errorMessage = null),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Color(0xFF991B1B),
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
          colors: [_OrderTheme.cardTop, _OrderTheme.cardBottom],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: _OrderTheme.cardShadows,
      ),
      child: child,
    );
  }

  Widget _buildInsetBox({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(11, 9, 11, 9),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_OrderTheme.insetBg, _OrderTheme.insetBottom],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _OrderTheme.insetBorder, width: 1.0),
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
        boxShadow: _OrderTheme.softShadows,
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
                  color: _OrderTheme.ink,
                  letterSpacing: -0.3,
                  height: 1.15,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    color: _OrderTheme.muted,
                    height: 1.25,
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
                colors: [_OrderTheme.cobaltStart, _OrderTheme.cobaltEnd],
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
                  color: _OrderTheme.cobaltStart.withValues(alpha: 0.35),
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

  // SECTION 1: Order Channels (Multi-Select)
  Widget _buildServicesSection() {
    final activeCount = _selectedServices.length;
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.room_service_rounded,
            iconBg: _OrderTheme.brandBlueSoft,
            iconBgEnd: _OrderTheme.brandBlueSoftEnd,
            iconColor: _OrderTheme.brandBlue,
            title: 'Order Channels',
            subtitle: 'Select the service types available at your outlet.',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _OrderTheme.brandBlueSoft,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: const Color(0xFFCCE0FF)),
              ),
              child: Text(
                '$activeCount Active',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _OrderTheme.brandBlue,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 290;
              final compact = constraints.maxWidth < 360;
              final dineInTile = _buildChannelTile(
                tileKey: const ValueKey('order_channel_dine_in'),
                title: 'Dine In',
                subtitle: 'Table service',
                icon: Icons.restaurant_rounded,
                selected: _selectedServices.contains('Dine In'),
                compact: compact,
                onTap: () => _toggleServiceChannel('Dine In'),
              );
              final takeawayTile = _buildChannelTile(
                tileKey: const ValueKey('order_channel_takeaway'),
                title: 'Takeaway',
                subtitle: 'Self pickup',
                icon: Icons.takeout_dining_rounded,
                selected: _selectedServices.contains('Takeaway'),
                compact: compact,
                onTap: () => _toggleServiceChannel('Takeaway'),
              );
              final deliveryTile = _buildChannelTile(
                tileKey: const ValueKey('order_channel_delivery'),
                title: 'Delivery',
                subtitle: 'Home orders',
                icon: Icons.two_wheeler_rounded,
                selected: _selectedServices.contains('Delivery'),
                compact: compact,
                onTap: () => _toggleServiceChannel('Delivery'),
              );

              if (stackCards) {
                return Column(
                  children: [
                    dineInTile,
                    const SizedBox(height: 8),
                    takeawayTile,
                    const SizedBox(height: 8),
                    deliveryTile,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: dineInTile),
                    const SizedBox(width: 8),
                    Expanded(child: takeawayTile),
                    const SizedBox(width: 8),
                    Expanded(child: deliveryTile),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildChannelTile({
    required Key tileKey,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required bool compact,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: tileKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 11,
          ),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      _OrderTheme.cobaltStart,
                      _OrderTheme.cobaltEnd,
                    ],
                  )
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [_OrderTheme.insetBg, _OrderTheme.insetBottom],
                  ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? const Color(0xFF7BB4FF) : Colors.white,
              width: selected ? 1.5 : 1.3,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _OrderTheme.cobaltStart.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : _OrderTheme.softShadows,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.22)
                          : _OrderTheme.brandBlueSoft,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      icon,
                      size: 16,
                      color: selected ? Colors.white : _OrderTheme.brandBlue,
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 17,
                    color: selected
                        ? Colors.white
                        : const Color(0xFF94A3B8),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 12.2 : 13,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : _OrderTheme.ink,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 9.8 : 10.4,
                    fontWeight: FontWeight.w500,
                    color: selected
                        ? Colors.white.withValues(alpha: 0.88)
                        : _OrderTheme.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // SECTION 2: Billing Type & GST
  Widget _buildBillingGstSection() {
    final isGst = _billingType == 'GST';
    final cleanGst = _gstNumberController.text.trim().toUpperCase();
    final isValidFormat = _gstinPattern.hasMatch(cleanGst);

    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.receipt_long_rounded,
            iconBg: _OrderTheme.violetSoft,
            iconBgEnd: _OrderTheme.violetSoftEnd,
            iconColor: _OrderTheme.violet,
            title: 'Billing & GST',
            subtitle: 'Choose tax invoice mode and default GST rate.',
            trailing: InkWell(
              onTap: () => _showFieldInfoDialog(
                'Billing & GST Rules',
                'Select GST Billing to include GSTIN and tax breakup (CGST + SGST) on receipts, POS bills, and storefront invoices. Select Non-GST Billing for simple bills with 0% tax.',
              ),
              borderRadius: BorderRadius.circular(12),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: _OrderTheme.muted,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 290;
              final compactText = constraints.maxWidth < 360;
              final gstCard = _buildBillingModeTile(
                optionKey: const ValueKey('order_billing_gst'),
                selected: isGst,
                icon: Icons.verified_rounded,
                title: 'GST Billing',
                subtitle: 'Tax invoice + GST%',
                compact: compactText,
                onTap: () => setState(() {
                  _hasDirtyEdit = true;
                  _errorMessage = null;
                  _billingType = 'GST';
                }),
              );
              final nonGstCard = _buildBillingModeTile(
                optionKey: const ValueKey('order_billing_non_gst'),
                selected: !isGst,
                icon: Icons.description_outlined,
                title: 'Non-GST Billing',
                subtitle: 'Simple bill (0% tax)',
                compact: compactText,
                onTap: () => setState(() {
                  _hasDirtyEdit = true;
                  _errorMessage = null;
                  _billingType = 'Non-GST';
                }),
              );
              if (stackCards) {
                return Column(
                  children: [
                    gstCard,
                    const SizedBox(height: 9),
                    nonGstCard,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: gstCard),
                    const SizedBox(width: 9),
                    Expanded(child: nonGstCard),
                  ],
                ),
              );
            },
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
            crossFadeState:
                isGst ? CrossFadeState.showFirst : CrossFadeState.showSecond,
            firstChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                _buildInsetBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'GSTIN Number *',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _OrderTheme.inkSecondary,
                              ),
                            ),
                          ),
                          if (cleanGst.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isValidFormat
                                        ? _OrderTheme.greenSoft
                                        : _OrderTheme.amberSoft,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    isValidFormat
                                        ? '15-char GSTIN ✓'
                                        : '${cleanGst.length}/15 chars',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: isValidFormat
                                          ? _OrderTheme.greenDark
                                          : _OrderTheme.amber,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _OrderTheme.inputBorder,
                            width: 1.1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: double.infinity,
                              decoration: const BoxDecoration(
                                color: _OrderTheme.prefixBg,
                                borderRadius: BorderRadius.horizontal(
                                  left: Radius.circular(11),
                                ),
                                border: Border(
                                  right: BorderSide(
                                    color: _OrderTheme.inputBorder,
                                  ),
                                ),
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.verified_user_rounded,
                                  size: 16,
                                  color: _OrderTheme.brandBlue,
                                ),
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                key: const ValueKey('order_gst_number_input'),
                                controller: _gstNumberController,
                                textCapitalization:
                                    TextCapitalization.characters,
                                inputFormatters: [
                                  LengthLimitingTextInputFormatter(15),
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'[A-Za-z0-9]'),
                                  ),
                                ],
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: _OrderTheme.ink,
                                  letterSpacing: 0.7,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'e.g. 07AAAAA0000A1Z5',
                                  hintStyle: TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                onChanged: (_) => setState(() {
                                  _hasDirtyEdit = true;
                                  _errorMessage = null;
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                const Text(
                  'Default GST Rate (%)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _OrderTheme.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  key: const ValueKey('order_gst_rate_slider'),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      for (final rate in _standardGstOptions) ...[
                        _buildRateChip(
                          chipKey: ValueKey('order_gst_rate_${rate.toInt()}'),
                          label: '${rate.toInt()}% GST',
                          selected:
                              !_isCustomGstSelected && _gstPercentage == rate,
                          onTap: () => setState(() {
                            _hasDirtyEdit = true;
                            _errorMessage = null;
                            _isCustomGstSelected = false;
                            _gstPercentage = rate;
                          }),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _buildRateChip(
                        chipKey: const ValueKey('order_gst_rate_custom'),
                        label: _isCustomGstSelected
                            ? 'Custom ${_formatPercent(_gstPercentage)}%'
                            : 'Custom %',
                        selected: _isCustomGstSelected,
                        onTap: _showCustomGstDialog,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            secondChild: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildBillingModeTile({
    required Key optionKey,
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool compact,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: optionKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 11,
            vertical: compact ? 10 : 12,
          ),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      _OrderTheme.selectedCardTop,
                      _OrderTheme.selectedCardBottom,
                    ],
                  )
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white, Color(0xFFF9FBFF)],
                  ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? _OrderTheme.selectedBorder
                  : _OrderTheme.inputBorder,
              width: selected ? 1.7 : 1.1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _OrderTheme.brandBlue.withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : _OrderTheme.softShadows,
          ),
          child: Row(
            children: [
              _buildPorcelainRadio(selected: selected),
              SizedBox(width: compact ? 6 : 8),
              Container(
                width: compact ? 28 : 32,
                height: compact ? 28 : 32,
                decoration: BoxDecoration(
                  color: selected
                      ? _OrderTheme.brandBlueSoft
                      : const Color(0xFFEFF4FC),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  color: selected ? _OrderTheme.brandBlue : _OrderTheme.muted,
                  size: compact ? 16 : 18,
                ),
              ),
              SizedBox(width: compact ? 6 : 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 12.2 : 13.2,
                        fontWeight: FontWeight.w800,
                        color: _OrderTheme.ink,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 9.8 : 10.6,
                        fontWeight: FontWeight.w500,
                        color: _OrderTheme.muted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRateChip({
    required Key chipKey,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: chipKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7.5),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [_OrderTheme.green, _OrderTheme.greenDark],
                  )
                : null,
            color: selected ? null : Colors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? const Color(0xFF4ADE80)
                  : _OrderTheme.inputBorder,
              width: selected ? 1.4 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: _OrderTheme.green.withValues(alpha: 0.24),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.8,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : _OrderTheme.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  // SECTION 3: Menu & Dietary Type
  Widget _buildRestaurantTypeSection() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.restaurant_menu_rounded,
            iconBg: _OrderTheme.greenSoft,
            iconBgEnd: _OrderTheme.greenSoftEnd,
            iconColor: _OrderTheme.greenDark,
            title: 'Menu & Dietary Type',
            subtitle: 'Helps label your storefront & kitchen profile.',
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackCards = constraints.maxWidth < 290;
              final compact = constraints.maxWidth < 360;
              final vegTile = _buildDietOptionTile(
                tileKey: const ValueKey('order_diet_veg'),
                title: 'Pure Veg',
                subtitle: '100% vegetarian',
                accent: _OrderTheme.greenDark,
                softBg: _OrderTheme.greenTintBg,
                selected: _restaurantType == 'Veg',
                compact: compact,
                markBuilder: () => const _DietaryMarkBadge(mode: 'veg'),
                onTap: () => setState(() {
                  _hasDirtyEdit = true;
                  _errorMessage = null;
                  _restaurantType = 'Veg';
                }),
              );
              final nonVegTile = _buildDietOptionTile(
                tileKey: const ValueKey('order_diet_non_veg'),
                title: 'Non-Veg',
                subtitle: 'Meat & seafood',
                accent: _OrderTheme.red,
                softBg: const Color(0xFFFEF2F2),
                selected: _restaurantType == 'Non-Veg',
                compact: compact,
                markBuilder: () => const _DietaryMarkBadge(mode: 'non_veg'),
                onTap: () => setState(() {
                  _hasDirtyEdit = true;
                  _errorMessage = null;
                  _restaurantType = 'Non-Veg';
                }),
              );
              final bothTile = _buildDietOptionTile(
                tileKey: const ValueKey('order_diet_both'),
                title: 'Both',
                subtitle: 'Veg & Non-Veg',
                accent: _OrderTheme.brandBlue,
                softBg: _OrderTheme.selectedCardTop,
                selected: _restaurantType == 'Both',
                compact: compact,
                markBuilder: () => const _DietaryMarkBadge(mode: 'both'),
                onTap: () => setState(() {
                  _hasDirtyEdit = true;
                  _errorMessage = null;
                  _restaurantType = 'Both';
                }),
              );

              if (stackCards) {
                return Column(
                  children: [
                    vegTile,
                    const SizedBox(height: 8),
                    nonVegTile,
                    const SizedBox(height: 8),
                    bothTile,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: vegTile),
                    const SizedBox(width: 8),
                    Expanded(child: nonVegTile),
                    const SizedBox(width: 8),
                    Expanded(child: bothTile),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDietOptionTile({
    required Key tileKey,
    required String title,
    required String subtitle,
    required Color accent,
    required Color softBg,
    required bool selected,
    required bool compact,
    required Widget Function() markBuilder,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: tileKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 7 : 10,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: selected ? softBg : Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? accent : _OrderTheme.inputBorder,
              width: selected ? 1.6 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.16),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : _OrderTheme.softShadows,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              markBuilder(),
              const SizedBox(height: 7),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 11.8 : 12.6,
                  fontWeight: FontWeight.w800,
                  color: selected ? accent : _OrderTheme.ink,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 9.5 : 10.2,
                  fontWeight: FontWeight.w500,
                  color: _OrderTheme.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // SECTION 4: Dining Tables Setup
  Widget _buildTablesSection() {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.table_restaurant_rounded,
            iconBg: _OrderTheme.amberSoft,
            iconBgEnd: _OrderTheme.amberSoftEnd,
            iconColor: _OrderTheme.amber,
            title: 'Dining Tables',
            subtitle: 'Auto-generate tables and Table QR codes.',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _OrderTheme.amberSoft,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                '$_tableCount Tables',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _OrderTheme.amber,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildInsetBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: _OrderTheme.inputBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            key: const ValueKey('order_table_minus'),
                            onTap: _tableCount > 1
                                ? () => _updateTableCount(_tableCount - 1)
                                : null,
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.all(9),
                              child: Icon(
                                Icons.remove_rounded,
                                size: 18,
                                color: _tableCount > 1
                                    ? _OrderTheme.brandBlue
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: TextField(
                              key: const ValueKey('order_table_input'),
                              controller: _tableCountController,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(3),
                              ],
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: _OrderTheme.ink,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                              ),
                              onChanged: (val) {
                                final parsed = int.tryParse(val.trim());
                                if (parsed != null && parsed > 0) {
                                  setState(() {
                                    _hasDirtyEdit = true;
                                    _errorMessage = null;
                                    _tableCount = parsed.clamp(1, 200);
                                  });
                                } else {
                                  _hasDirtyEdit = true;
                                }
                              },
                            ),
                          ),
                          InkWell(
                            key: const ValueKey('order_table_plus'),
                            onTap: _tableCount < 200
                                ? () => _updateTableCount(_tableCount + 1)
                                : null,
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.all(9),
                              child: Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: _tableCount < 200
                                    ? _OrderTheme.brandBlue
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'T-1 to T-$_tableCount',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: _OrderTheme.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Distributed cleanly across floors & QR links',
                            style: TextStyle(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w500,
                              color: _OrderTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: _tableQuickPresets.map((preset) {
                    final selected = _tableCount == preset;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: ValueKey('order_table_preset_$preset'),
                        onTap: () => _updateTableCount(preset),
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5.5,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? _OrderTheme.brandBlue
                                : Colors.white,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: selected
                                  ? _OrderTheme.brandBlue
                                  : _OrderTheme.inputBorder,
                            ),
                          ),
                          child: Text(
                            '$preset tables',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? Colors.white
                                  : _OrderTheme.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // SECTION 5: Instant UPI ID
  Widget _buildPaymentMethodsSection() {
    final hasText = _upiIdController.text.trim().isNotEmpty;
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHeader(
            icon: Icons.qr_code_2_rounded,
            iconBg: _OrderTheme.brandBlueSoft,
            iconBgEnd: _OrderTheme.brandBlueSoftEnd,
            iconColor: _OrderTheme.brandBlue,
            title: 'Instant UPI ID (Optional)',
            subtitle: 'Used for QR standees, invoices & quick online pay.',
          ),
          const SizedBox(height: 12),
          Container(
            height: 45,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: _OrderTheme.inputBorder, width: 1.1),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: double.infinity,
                  decoration: const BoxDecoration(
                    color: _OrderTheme.prefixBg,
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(12),
                    ),
                    border: Border(
                      right: BorderSide(color: _OrderTheme.inputBorder),
                    ),
                  ),
                  child: const Center(
                    child: Text(
                      'UPI',
                      style: TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w900,
                        color: _OrderTheme.brandBlue,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('order_upi_input'),
                    controller: _upiIdController,
                    keyboardType: TextInputType.emailAddress,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _OrderTheme.ink,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'e.g. merchant@upi or 9876543210@paytm',
                      hintStyle: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 10,
                      ),
                    ),
                    onChanged: (_) => setState(() {
                      _hasDirtyEdit = true;
                      _errorMessage = null;
                    }),
                  ),
                ),
                if (hasText)
                  IconButton(
                    key: const ValueKey('order_upi_clear_btn'),
                    onPressed: () {
                      setState(() {
                        _hasDirtyEdit = true;
                        _errorMessage = null;
                        _upiIdController.clear();
                      });
                    },
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: _OrderTheme.muted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: _upiHandles.map((handle) {
              return InkWell(
                onTap: () => _applyUpiHandle(handle),
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: _OrderTheme.insetBg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: _OrderTheme.insetBorder),
                  ),
                  child: Text(
                    handle,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _OrderTheme.brandBlue,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveButton() {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_OrderTheme.cobaltStart, _OrderTheme.cobaltEnd],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: _OrderTheme.cobaltStart.withValues(alpha: 0.34),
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
          key: const ValueKey('order_save_button'),
          onTap: _isLoading ? null : _handleSaveSettings,
          borderRadius: BorderRadius.circular(999),
          child: Center(
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.3,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.isFromOnboarding
                            ? Icons.rocket_launch_rounded
                            : Icons.save_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 9),
                      Text(
                        widget.isFromOnboarding
                            ? 'Save & Launch POS'
                            : 'Save Settings',
                        style: const TextStyle(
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

/// FSSAI-inspired crisp vector dietary indicator badge (pure veg / non-veg / both).
class _DietaryMarkBadge extends StatelessWidget {
  final String mode; // 'veg' | 'non_veg' | 'both'

  const _DietaryMarkBadge({required this.mode});

  @override
  Widget build(BuildContext context) {
    if (mode == 'both') {
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SingleFssaiBox(color: _OrderTheme.greenDark, isTriangle: false),
          SizedBox(width: 4),
          _SingleFssaiBox(color: _OrderTheme.red, isTriangle: true),
        ],
      );
    }
    return _SingleFssaiBox(
      color: mode == 'veg' ? _OrderTheme.greenDark : _OrderTheme.red,
      isTriangle: mode == 'non_veg',
    );
  }
}

class _SingleFssaiBox extends StatelessWidget {
  final Color color;
  final bool isTriangle;

  const _SingleFssaiBox({required this.color, required this.isTriangle});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color, width: 1.6),
      ),
      child: Center(
        child: isTriangle
            ? Icon(Icons.change_history_rounded, size: 12, color: color)
            : Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                ),
              ),
      ),
    );
  }
}

/// Self-contained Custom GST Rate dialog that owns and disposes its controller cleanly.
class _CustomGstDialog extends StatefulWidget {
  final double? initialRate;

  const _CustomGstDialog({this.initialRate});

  @override
  State<_CustomGstDialog> createState() => _CustomGstDialogState();
}

class _CustomGstDialogState extends State<_CustomGstDialog> {
  late final TextEditingController _rateCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rateCtrl = TextEditingController(
      text: widget.initialRate != null
          ? (widget.initialRate! % 1 == 0
              ? widget.initialRate!.toInt().toString()
              : widget.initialRate!.toString())
          : '',
    );
  }

  @override
  void dispose() {
    _rateCtrl.dispose();
    super.dispose();
  }

  void _apply() {
    final parsed = double.tryParse(_rateCtrl.text.trim());
    if (parsed == null || parsed < 0 || parsed > 100) {
      setState(() => _error = 'Enter a valid GST % between 0 and 100.');
      return;
    }
    Navigator.pop(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_OrderTheme.cardTop, _OrderTheme.cardBottom],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: _OrderTheme.cardShadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: _OrderTheme.violetSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.percent_rounded,
                    color: _OrderTheme.violet,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Custom GST Percentage',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: _OrderTheme.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _OrderTheme.inputBorder, width: 1.2),
              ),
              child: TextField(
                key: const ValueKey('order_custom_gst_input'),
                controller: _rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autofocus: true,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _OrderTheme.ink,
                ),
                decoration: const InputDecoration(
                  hintText: 'e.g. 2.5 or 18',
                  hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                  suffixText: '% GST',
                  suffixStyle: TextStyle(
                    color: _OrderTheme.brandBlue,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                  border: InputBorder.none,
                ),
                onSubmitted: (_) => _apply(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  color: _OrderTheme.red,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      color: _OrderTheme.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const ValueKey('order_custom_gst_apply'),
                  onPressed: _apply,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _OrderTheme.cobaltStart,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                  ),
                  child: const Text(
                    'Apply',
                    style: TextStyle(fontWeight: FontWeight.w800),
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

class _OrderHeaderBanner extends StatelessWidget {
  final VoidCallback onBack;
  final String subtitle;

  const _OrderHeaderBanner({
    required this.onBack,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    const headerRadius = BorderRadius.vertical(bottom: Radius.circular(26));

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_OrderTheme.headerSky, _OrderTheme.pageTop],
        ),
        borderRadius: headerRadius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.92),
          width: 1.2,
        ),
        boxShadow: _OrderTheme.cardShadows,
      ),
      child: ClipRRect(
        key: const ValueKey('order_header_banner_clip'),
        borderRadius: headerRadius,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth;
            final bool isNarrow = w < 350;
            final double graphicWidth = isNarrow ? 104 : (w > 540 ? 138 : 124);
            final double horizontalInset = w > 660 ? (w - 620) / 2 : 14.0;
            final double textRightReserve = graphicWidth + 6;

            return SizedBox(
              width: double.infinity,
              height: topPad + 94,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // 1. Pastel porcelain 3D order cloche & KOT graphic on right
                  Positioned(
                    right: w > 660 ? horizontalInset : 4,
                    top: topPad + 2,
                    bottom: 2,
                    child: SizedBox(
                      width: graphicWidth,
                      child: Image.asset(
                        'assets/images/order_header_porcelain.png',
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomRight,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(
                            Icons.receipt_long_rounded,
                            color: _OrderTheme.brandBlue,
                            size: 34,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 2. Smooth curved inner porcelain wave separating text & graphic
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _OrderHeaderWavePainter(
                        waveFlatEndX: w - graphicWidth - (w > 660 ? horizontalInset : 10),
                        waveTopEndX: w - graphicWidth + (w > 660 ? 12 : 24),
                      ),
                    ),
                  ),

                  // 3. Circular back button, title & subtitle
                  Positioned(
                    left: horizontalInset,
                    right: (w > 660 ? horizontalInset : 0) + textRightReserve,
                    top: topPad + 4,
                    bottom: 4,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: const ValueKey('order_back_button'),
                            onTap: onBack,
                            customBorder: const CircleBorder(),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Colors.white,
                                    Color(0xFFF2F6FD),
                                  ],
                                ),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                                boxShadow: _OrderTheme.softShadows,
                              ),
                              child: const Icon(
                                Icons.arrow_back_rounded,
                                color: _OrderTheme.ink,
                                size: 19,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Order Settings',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    color: _OrderTheme.ink,
                                    fontSize: isNarrow ? 17.5 : 19.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.35,
                                    height: 1.12,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _OrderTheme.muted,
                                  fontSize: isNarrow ? 10.2 : 11,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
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

class _OrderHeaderWavePainter extends CustomPainter {
  final double waveFlatEndX;
  final double waveTopEndX;

  const _OrderHeaderWavePainter({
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

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_OrderTheme.headerWaveTop, _OrderTheme.headerWaveBottom],
      ).createShader(Rect.fromLTWH(0, 0, topEnd, flatY));

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _OrderHeaderWavePainter oldDelegate) {
    return oldDelegate.waveFlatEndX != waveFlatEndX ||
        oldDelegate.waveTopEndX != waveTopEndX;
  }
}
