import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/services/coupon_service.dart';
import '../domain/banner_templates.dart';
import '../domain/coupon_engine.dart';
import '../widgets/offer_graphics.dart';

class _OfferTypeMeta {
  final String id;
  final String title;
  final Color cardTint;
  final Color borderTint;
  final String asset;

  const _OfferTypeMeta({
    required this.id,
    required this.title,
    required this.cardTint,
    required this.borderTint,
    required this.asset,
  });
}

class CreateCouponWizardScreen extends StatefulWidget {
  final CouponModel? existingCoupon;
  final VoidCallback onSaved;

  const CreateCouponWizardScreen({
    super.key,
    this.existingCoupon,
    required this.onSaved,
  });

  @override
  State<CreateCouponWizardScreen> createState() =>
      _CreateCouponWizardScreenState();
}

class _CreateCouponWizardScreenState extends State<CreateCouponWizardScreen> {
  static const Color _primaryBlue = OfferUiTokens.primaryBlue;
  static const Color _inkDark = OfferUiTokens.inkDark;
  static const Color _inkMuted = OfferUiTokens.inkMuted;
  static const Color _cardBorder = OfferUiTokens.pillBorder;

  static const Map<String, Color> _cardBottomTints = {
    'percentage': Color(0xFFDDEBFF),
    'flat': Color(0xFFFFEFE3),
    'free_gift': Color(0xFFF5E6FA),
    'bogo': Color(0xFFEEEAFF),
    'promotional': Color(0xFFE6FAEE),
    'custom': Color(0xFFE1F3FF),
  };

  static const List<_OfferTypeMeta> _offerTypes = [
    _OfferTypeMeta(
      id: 'percentage',
      title: 'Percentage\nDiscount',
      cardTint: Color(0xFFF3F8FF),
      borderTint: Color(0xFFD2E4FF),
      asset: BannerTemplateCatalog.percent3dAsset,
    ),
    _OfferTypeMeta(
      id: 'flat',
      title: 'Flat\nDiscount',
      cardTint: Color(0xFFFFFBF7),
      borderTint: Color(0xFFFBE5D5),
      asset: BannerTemplateCatalog.flat3dAsset,
    ),
    _OfferTypeMeta(
      id: 'free_gift',
      title: 'Free Gift',
      cardTint: Color(0xFFFDF7FD),
      borderTint: Color(0xFFEED9F6),
      asset: BannerTemplateCatalog.gift3dAsset,
    ),
    _OfferTypeMeta(
      id: 'bogo',
      title: 'BOGO\n(Buy 1 Get 1)',
      cardTint: Color(0xFFFAF8FF),
      borderTint: Color(0xFFE5DEFB),
      asset: BannerTemplateCatalog.bogo3dAsset,
    ),
    _OfferTypeMeta(
      id: 'promotional',
      title: 'Promotional\nOffer',
      cardTint: Color(0xFFF6FEF9),
      borderTint: Color(0xFFD2F3DF),
      asset: BannerTemplateCatalog.promo3dAsset,
    ),
    _OfferTypeMeta(
      id: 'custom',
      title: 'Custom\nOffer',
      cardTint: Color(0xFFF4FBFF),
      borderTint: Color(0xFFCDE9FC),
      asset: BannerTemplateCatalog.custom3dAsset,
    ),
  ];

  final _couponService = CouponService();
  final _db = DatabaseService();
  final _detailsFormKey = GlobalKey<FormState>();
  final _dateFormat = DateFormat('dd MMM yyyy');

  int _currentStep = 0; // 0: Select, 1: Details, 2: Settings
  bool _isSaving = false;
  bool _titleManuallyEdited = false;

  late String _selectedType;
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _codeCtrl;
  late TextEditingController _discountValCtrl;
  late TextEditingController _maxDiscountCtrl;
  late TextEditingController _minOrderCtrl;
  late TextEditingController _giftNameCtrl;
  late TextEditingController _giftPriceCtrl;
  late TextEditingController _giftQtyCtrl;
  late TextEditingController _buyQtyCtrl;
  late TextEditingController _bogoPctCtrl;
  late TextEditingController _usagePerCustomerCtrl;
  late TextEditingController _totalUsageCtrl;
  late TextEditingController _termsCtrl;

  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  bool _isActive = true;

  // Step 3 settings
  bool _showInProfile = true;
  bool _feedbackOnly = false;
  String _rewardSource = 'manual';
  String _displayPosition = 'top_banner'; // 'top_banner' | 'offers_section'
  bool _allowOnlineOrders = true;
  bool _allowTableQrOrders = true;
  bool _allowPosOrders = true;

  // Type-specific & advanced rules
  String _promoMode = 'percentage'; // 'percentage' | 'flat' | 'announcement'
  String _customRuleMode = 'percentage'; // 'percentage' | 'flat' | 'tiered' | 'bogo' | 'free_gift'
  String _rewardScope = 'whole_bill'; // 'whole_bill' | 'chosen_products' | 'chosen_categories'
  String _giftProductId = '';
  String _buyProductId = '';
  String _buyProductName = '';
  List<CouponTierRule> _tieredRules = [];
  List<String> _orderTypes = ['dineIn', 'takeaway', 'delivery'];
  String _customerEligibility = 'all';
  int _customerMinOrders = 0;
  List<int> _validDays = [0, 1, 2, 3, 4, 5, 6];
  TimeOfDay? _slotStart;
  TimeOfDay? _slotEnd;
  Set<String> _selectedProducts = {};
  Set<String> _selectedCategories = {};
  bool _advancedExpanded = false;

  @override
  void initState() {
    super.initState();
    final c = widget.existingCoupon;
    final isEdit = c != null;

    _selectedType = isEdit ? _normalizeOfferType(c.discountType) : 'percentage';
    _titleManuallyEdited = isEdit && c.title.trim().isNotEmpty;

    _titleCtrl = TextEditingController(
      text: c?.title ?? (isEdit ? '' : '20% OFF up to ₹200'),
    );
    _descCtrl = TextEditingController(
      text: c?.description ?? (isEdit ? '' : 'On orders above ₹1,000'),
    );
    _codeCtrl = TextEditingController(
      text: c?.code ??
          CouponEngine.smartGenerateCode(
            offerType: _selectedType,
            discountValue: 20,
            existingCodes: _couponService.cachedCoupons.map((e) => e.code).toSet(),
          ),
    );
    _discountValCtrl = TextEditingController(
      text: c != null
          ? _numStr(c.discountValue)
          : '20',
    );
    _maxDiscountCtrl = TextEditingController(
      text: c?.maxDiscountAmount != null
          ? _numStr(c!.maxDiscountAmount!)
          : (isEdit ? '' : '200'),
    );
    _minOrderCtrl = TextEditingController(
      text: c != null && c.minCartAmount > 0
          ? _numStr(c.minCartAmount)
          : (isEdit ? '' : '1000'),
    );
    _giftNameCtrl = TextEditingController(text: c?.freeGiftProductName ?? '');
    _giftPriceCtrl = TextEditingController(
      text: c != null && c.freeGiftProductPrice > 0
          ? _numStr(c.freeGiftProductPrice)
          : '',
    );
    _giftQtyCtrl = TextEditingController(text: '${c?.giftQuantity ?? 1}');
    _buyQtyCtrl = TextEditingController(text: '${c?.buyQuantity ?? 1}');
    _bogoPctCtrl = TextEditingController(
      text: _numStr(c?.bogoDiscountPercent ?? 100),
    );
    _usagePerCustomerCtrl = TextEditingController(
      text: '${c?.usageLimitPerCustomer ?? 1}',
    );
    _totalUsageCtrl = TextEditingController(
      text: '${c?.totalUsageLimit ?? 0}',
    );
    _termsCtrl = TextEditingController(
      text: c?.termsAndConditions.join('\n') ?? '',
    );

    if (c != null) {
      _currentStep = 1; // Jump directly to Details when editing existing coupon
      _startDate = c.startDate ?? DateTime.now();
      _endDate = c.endDate;
      _isActive = c.isActive;
      _showInProfile = c.feedbackOnly ? false : c.showInProfile;
      _feedbackOnly = c.feedbackOnly;
      _rewardSource = c.rewardSource;
      _displayPosition = c.displayPosition;
      _allowOnlineOrders = c.allowOnlineOrders;
      _allowTableQrOrders = c.allowTableQrOrders;
      _allowPosOrders = c.allowPosOrders;
      _promoMode = c.promoMode;
      _customRuleMode = c.customRuleMode;
      _rewardScope = c.rewardScope;
      _giftProductId = c.freeGiftProductId;
      _buyProductId = c.buyProductId;
      _buyProductName = c.buyProductName;
      _tieredRules = List.of(c.tieredRules);
      _orderTypes = List.of(c.orderTypes);
      _customerEligibility = c.customerEligibility;
      _customerMinOrders = c.customerMinOrders;
      _validDays = List.of(c.validDays);
      _selectedProducts = Set.of(c.applicableProducts);
      _selectedCategories = Set.of(c.applicableCategories);
      if (c.timeSlots.isNotEmpty) {
        final s = c.timeSlots.first.startTime.split(':');
        final e = c.timeSlots.first.endTime.split(':');
        if (s.length == 2) {
          _slotStart = TimeOfDay(
            hour: int.tryParse(s[0]) ?? 11,
            minute: int.tryParse(s[1]) ?? 0,
          );
        }
        if (e.length == 2) {
          _slotEnd = TimeOfDay(
            hour: int.tryParse(e[0]) ?? 23,
            minute: int.tryParse(e[1]) ?? 0,
          );
        }
      }
    } else {
      final now = DateTime.now();
      _startDate = DateTime(now.year, now.month, now.day);
      _endDate = _startDate.add(const Duration(days: 30));
    }
  }

  static String _normalizeOfferType(String raw) {
    final t = raw.trim().toLowerCase();
    if (t == 'percent' || t == 'cashback') return 'percentage';
    if (const {'percentage', 'flat', 'free_gift', 'bogo', 'promotional', 'custom'}
        .contains(t)) {
      return t;
    }
    return 'percentage';
  }

  static String _numStr(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _codeCtrl.dispose();
    _discountValCtrl.dispose();
    _maxDiscountCtrl.dispose();
    _minOrderCtrl.dispose();
    _giftNameCtrl.dispose();
    _giftPriceCtrl.dispose();
    _giftQtyCtrl.dispose();
    _buyQtyCtrl.dispose();
    _bogoPctCtrl.dispose();
    _usagePerCustomerCtrl.dispose();
    _totalUsageCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  void _onSelectOfferType(String typeId) {
    setState(() {
      _selectedType = typeId;
      if (typeId == 'custom' && _tieredRules.isEmpty) {
        _tieredRules = [
          const CouponTierRule(minSpend: 500, discountType: 'percentage', discountValue: 10, maxDiscountAmount: 100),
          const CouponTierRule(minSpend: 1000, discountType: 'percentage', discountValue: 20, maxDiscountAmount: 250),
        ];
      }
      if (!_titleManuallyEdited && widget.existingCoupon == null) {
        _applySmartTemplateDefaults(typeId);
      }
    });
  }

  void _applySmartTemplateDefaults(String typeId) {
    final existingCodes = _couponService.cachedCoupons.map((e) => e.code).toSet();
    switch (typeId) {
      case 'flat':
        _discountValCtrl.text = '100';
        _maxDiscountCtrl.clear();
        _minOrderCtrl.text = '599';
        _titleCtrl.text = 'Flat ₹100 OFF';
        _descCtrl.text = 'On orders above ₹599';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'flat',
          discountValue: 100,
          existingCodes: existingCodes,
        );
        break;
      case 'free_gift':
        _discountValCtrl.text = '99';
        _maxDiscountCtrl.clear();
        _minOrderCtrl.text = '499';
        _giftNameCtrl.text = _giftNameCtrl.text.isEmpty ? 'Free Dessert' : _giftNameCtrl.text;
        _giftPriceCtrl.text = '99';
        _titleCtrl.text = 'Free ${_giftNameCtrl.text}';
        _descCtrl.text = 'Complimentary treat on orders above ₹499';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'free_gift',
          existingCodes: existingCodes,
        );
        break;
      case 'bogo':
        _buyQtyCtrl.text = '1';
        _giftQtyCtrl.text = '1';
        _bogoPctCtrl.text = '100';
        _discountValCtrl.text = '100';
        _minOrderCtrl.text = '0';
        _titleCtrl.text = 'Buy 1 Get 1 Free';
        _descCtrl.text = 'Lowest priced eligible item is free';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'bogo',
          existingCodes: existingCodes,
        );
        break;
      case 'promotional':
        _promoMode = 'percentage';
        _discountValCtrl.text = '15';
        _maxDiscountCtrl.text = '150';
        _minOrderCtrl.text = '499';
        _titleCtrl.text = 'Weekend Promo 15% OFF';
        _descCtrl.text = 'Limited-time promotional deal';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'promotional',
          discountValue: 15,
          existingCodes: existingCodes,
        );
        break;
      case 'custom':
        _customRuleMode = 'tiered';
        _discountValCtrl.text = '20';
        _minOrderCtrl.text = '500';
        _titleCtrl.text = 'Spend & Save Up to 20%';
        _descCtrl.text = 'Unlock bigger savings on higher orders';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'custom',
          discountValue: 20,
          existingCodes: existingCodes,
        );
        break;
      case 'percentage':
      default:
        _discountValCtrl.text = '20';
        _maxDiscountCtrl.text = '200';
        _minOrderCtrl.text = '1000';
        _titleCtrl.text = '20% OFF up to ₹200';
        _descCtrl.text = 'On orders above ₹1,000';
        _codeCtrl.text = CouponEngine.smartGenerateCode(
          offerType: 'percentage',
          discountValue: 20,
          existingCodes: existingCodes,
        );
        break;
    }
  }

  void _regenerateCode() {
    final val = double.tryParse(_discountValCtrl.text.trim()) ?? 0;
    final generated = CouponEngine.smartGenerateCode(
      offerType: _selectedType,
      discountValue: val,
      title: _titleCtrl.text,
      existingCodes: _couponService.cachedCoupons.map((e) => e.code).toSet(),
    );
    setState(() => _codeCtrl.text = generated);
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart
        ? _startDate
        : (_endDate ?? _startDate.add(const Duration(days: 30)));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: isStart ? DateTime(2020) : _startDate,
      lastDate: DateTime(2035),
      builder: (ctx, child) => OfferThemeScope(child: child!),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
          if (_endDate != null && _endDate!.isBefore(_startDate)) {
            _endDate = _startDate.add(const Duration(days: 7));
          }
        } else {
          _endDate = picked;
        }
      });
    }
  }

  Future<void> _pickTimeSlot(bool isStart) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart
          ? (_slotStart ?? const TimeOfDay(hour: 11, minute: 0))
          : (_slotEnd ?? const TimeOfDay(hour: 22, minute: 0)),
      builder: (ctx, child) => OfferThemeScope(child: child!),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _slotStart = picked;
        } else {
          _slotEnd = picked;
        }
      });
    }
  }

  void _handleNext() {
    if (_currentStep == 0) {
      setState(() => _currentStep = 1);
      return;
    }
    if (_currentStep == 1) {
      if (!(_detailsFormKey.currentState?.validate() ?? true)) return;
      final err = _validateStep2Rules();
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      setState(() => _currentStep = 2);
      return;
    }
    _saveCoupon();
  }

  void _handleBack() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      Navigator.pop(context);
    }
  }

  String? _validateStep2Rules() {
    final effectiveMode = _selectedType == 'custom'
        ? _customRuleMode
        : (_selectedType == 'promotional' ? _promoMode : _selectedType);
    final val = double.tryParse(_discountValCtrl.text.trim()) ?? 0;

    if (effectiveMode == 'percentage') {
      if (val <= 0 || val > 100) {
        return 'Percentage discount must be between 1% and 100%.';
      }
    } else if (effectiveMode == 'flat') {
      if (val <= 0) {
        return 'Flat discount amount must be greater than ₹0.';
      }
    } else if (effectiveMode == 'tiered') {
      if (_tieredRules.isEmpty) {
        return 'Add at least one spend tier for tiered custom offer.';
      }
    }
    return null;
  }

  Future<void> _saveCoupon() async {
    final err = _validateStep2Rules();
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }

    setState(() => _isSaving = true);

    final code = _codeCtrl.text.trim().toUpperCase();
    final val = double.tryParse(_discountValCtrl.text.trim()) ?? 0.0;
    final maxCap = double.tryParse(_maxDiscountCtrl.text.trim());
    final minCart = double.tryParse(_minOrderCtrl.text.trim()) ?? 0.0;

    final coupon = CouponModel(
      id: widget.existingCoupon?.id ?? '',
      campaignId: widget.existingCoupon?.campaignId,
      code: code,
      title: _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : code,
      description: _descCtrl.text.trim(),
      discountType: _selectedType,
      rewardScope: _rewardScope,
      discountValue: val,
      maxDiscountAmount: (maxCap != null && maxCap > 0) ? maxCap : null,
      minCartAmount: minCart,
      startDate: _startDate,
      endDate: _endDate,
      isActive: _isActive,
      orderTypes: _orderTypes.isNotEmpty ? _orderTypes : const ['dineIn', 'takeaway', 'delivery'],
      applicableCategories: _rewardScope == 'chosen_categories' ? _selectedCategories.toList() : const [],
      applicableProducts: _rewardScope == 'chosen_products' ? _selectedProducts.toList() : const [],
      customerEligibility: _customerEligibility,
      customerMinOrders: _customerMinOrders,
      usageLimitPerCustomer: int.tryParse(_usagePerCustomerCtrl.text.trim()) ?? 1,
      totalUsageLimit: int.tryParse(_totalUsageCtrl.text.trim()) ?? 0,
      totalTimesUsed: widget.existingCoupon?.totalTimesUsed ?? 0,
      validDays: _validDays,
      timeSlots: (_slotStart != null && _slotEnd != null)
          ? [
              CouponTimeSlot(
                startTime: '${_slotStart!.hour.toString().padLeft(2, '0')}:${_slotStart!.minute.toString().padLeft(2, '0')}',
                endTime: '${_slotEnd!.hour.toString().padLeft(2, '0')}:${_slotEnd!.minute.toString().padLeft(2, '0')}',
              ),
            ]
          : const [],
      termsAndConditions: _termsCtrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      showInProfile: _feedbackOnly ? false : _showInProfile,
      feedbackOnly: _feedbackOnly,
      rewardSource: _feedbackOnly && _rewardSource == 'manual' ? 'feedback' : (_feedbackOnly ? _rewardSource : 'manual'),
      displayPosition: _displayPosition,
      allowOnlineOrders: _allowOnlineOrders,
      allowTableQrOrders: _allowTableQrOrders,
      allowPosOrders: _allowPosOrders,
      freeGiftProductId: _giftProductId,
      freeGiftProductName: _giftNameCtrl.text.trim(),
      freeGiftProductPrice: double.tryParse(_giftPriceCtrl.text.trim()) ?? 0.0,
      giftQuantity: int.tryParse(_giftQtyCtrl.text.trim()) ?? 1,
      buyProductId: _buyProductId,
      buyProductName: _buyProductName,
      buyQuantity: int.tryParse(_buyQtyCtrl.text.trim()) ?? 1,
      bogoDiscountPercent: double.tryParse(_bogoPctCtrl.text.trim()) ?? 100.0,
      promoMode: _promoMode,
      customRuleMode: _customRuleMode,
      tieredRules: _tieredRules,
    );

    try {
      if (widget.existingCoupon == null) {
        await _couponService.createCoupon(coupon);
      } else {
        await _couponService.updateCoupon(coupon.id, coupon);
      }
      widget.onSaved();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.existingCoupon == null
                  ? 'Coupon "${coupon.code}" created!'
                  : 'Coupon "${coupon.code}" updated!',
            ),
            backgroundColor: _primaryBlue,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        _showSnack('Could not save coupon: $e', isError: true);
      }
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : _primaryBlue,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final isEdit = widget.existingCoupon != null;

    return PopScope(
      canPop: _currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentStep > 0) {
          _handleBack();
        }
      },
      child: OfferThemeScope(
        child: Scaffold(
          backgroundColor: OfferUiTokens.pageBgTop,
          resizeToAvoidBottomInset: false,
          body: OfferResponsiveBody(
            maxWidth: 540,
            child: SafeArea(
              child: Column(
                children: [
                  // Header
                  OfferScreenHeader(
                    title: isEdit ? 'Edit Coupon' : 'Create Coupon',
                    onBack: _handleBack,
                    centerTitle: false,
                    trailing: _currentStep == 1
                        ? const OfferDetailsTag3dIcon(size: 34)
                        : _currentStep == 2
                            ? const OfferSettingsGear3dIcon(size: 34)
                            : const SizedBox(width: 36),
                  ),

                  // Stepper
                  CouponWizardStepper(
                    currentStep: _currentStep,
                    labels: const ['Select', 'Details', 'Settings'],
                  ),

                  // Step Content
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _currentStep == 0
                          ? _buildStep1SelectOfferType()
                          : _currentStep == 1
                              ? _buildStep2Details(keyboardOpen)
                              : _buildStep3Settings(),
                    ),
                  ),

                  // Bottom Action Bar (hidden when soft keyboard is open so layout stays stable)
                  if (!keyboardOpen) _buildBottomBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // STEP 1: SELECT OFFER TYPE (Single Non-Scrollable Screen, Zero Overlap)
  // ===========================================================================
  Widget _buildStep1SelectOfferType() {
    return Padding(
      key: const ValueKey('step_select'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          final maxH = constraints.maxHeight;
          final cols = maxW >= 500 ? 3 : 2;
          final rowCount = cols == 3 ? 2 : 3;

          final titleFont = (maxH * 0.028).clamp(14.5, 16.5);
          final headingBlockH = titleFont * 1.2 + 8;
          final storefrontH = (maxH * 0.145).clamp(52.0, 84.0);
          final midGap = (maxH * 0.022).clamp(8.0, 16.0);
          final vGap = (maxH * 0.016).clamp(7.0, 11.0);
          const hGap = 11.0;

          final gridAvailH = (maxH - headingBlockH - storefrontH - midGap - 8).clamp(150.0, 560.0);
          final rawCardH = (gridAvailH - (rowCount - 1) * vGap) / rowCount;
          final cardH = rawCardH.clamp(46.0, 102.0);
          final gridMaxW = cols == 3 ? 430.0 : 320.0;
          final iconSize = (cardH * 0.42).clamp(26.0, 44.0);
          final cardFont = (cardH * 0.115).clamp(10.5, 11.8);
          final burstSize = (storefrontH * 0.25).clamp(15.0, 21.0);

          return Column(
            children: [
              Text(
                'Select Offer Type',
                style: TextStyle(
                  fontSize: titleFont,
                  fontWeight: FontWeight.w800,
                  color: _inkDark,
                  letterSpacing: -0.3,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),

              // Storefront graphic sits completely above the cards (zero overlap)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: storefrontH * 0.24),
                    child: OfferBurstStrokes(size: burstSize),
                  ),
                  const SizedBox(width: 8),
                  OfferCartoonStorefrontGraphic(height: storefrontH),
                  const SizedBox(width: 8),
                  Padding(
                    padding: EdgeInsets.only(bottom: storefrontH * 0.24),
                    child: OfferBurstStrokes(flipRight: true, size: burstSize),
                  ),
                ],
              ),
              SizedBox(height: midGap),

              // Offer Type Cards Grid cleanly separated below the graphic
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: gridMaxW),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int r = 0; r < rowCount; r++) ...[
                      if (r > 0) SizedBox(height: vGap),
                      SizedBox(
                        height: cardH,
                        child: Row(
                          children: [
                            for (int c = 0; c < cols; c++) ...[
                              if (c > 0) const SizedBox(width: hGap),
                              Expanded(
                                child: _buildOfferTypeCard(
                                  _offerTypes[r * cols + c],
                                  iconSize: iconSize,
                                  fontSize: cardFont,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildOfferTypeCard(
    _OfferTypeMeta meta, {
    required double iconSize,
    required double fontSize,
  }) {
    final isSelected = _selectedType == meta.id;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        InkWell(
          onTap: () => _onSelectOfferType(meta.id),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: double.infinity,
            height: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  meta.cardTint,
                  _cardBottomTints[meta.id] ?? meta.cardTint,
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? _primaryBlue : meta.borderTint,
                width: isSelected ? 2.0 : 1.15,
              ),
              boxShadow: [
                BoxShadow(
                  color: isSelected
                      ? _primaryBlue.withValues(alpha: 0.18)
                      : const Color(0x0B0F172A),
                  blurRadius: isSelected ? 14 : 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OfferCartoonTypeIcon(
                  offerType: meta.id,
                  size: iconSize,
                ),
                SizedBox(height: (iconSize * 0.13).clamp(4.0, 8.0)),
                Flexible(
                  child: Text(
                    meta.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      color: _inkDark,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isSelected)
          Positioned(
            top: -6,
            right: -5,
            child: Container(
              width: 23,
              height: 23,
              decoration: BoxDecoration(
                color: _primaryBlue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: _primaryBlue.withValues(alpha: 0.32),
                    blurRadius: 7,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 13,
              ),
            ),
          ),
      ],
    );
  }

  // ===========================================================================
  // STEP 2: OFFER DETAILS & VALIDITY (Panel 3)
  // ===========================================================================
  Widget _buildStep2Details(bool keyboardOpen) {
    final effectiveMode = _selectedType == 'custom'
        ? _customRuleMode
        : (_selectedType == 'promotional' ? _promoMode : _selectedType);

    return Form(
      key: _detailsFormKey,
      child: SingleChildScrollView(
        key: const ValueKey('step_details'),
        padding: EdgeInsets.fromLTRB(16, 6, 16, keyboardOpen ? 260 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const OfferSectionHeading(
              icon: Icons.work_outline_rounded,
              title: 'Offer Details',
            ),
            const SizedBox(height: 10),

            const OfferFieldLabel(label: 'Coupon Title', requiredField: true),
            OfferPillSurface(
              child: TextFormField(
                controller: _titleCtrl,
                onChanged: (_) => _titleManuallyEdited = true,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Coupon title is required' : null,
                style: _inputTextStyle(),
                decoration: _inputDecoration('e.g. 20% OFF up to ₹200'),
              ),
            ),
            const SizedBox(height: 10),

            const OfferFieldLabel(label: 'Description'),
            OfferPillSurface(
              child: TextFormField(
                controller: _descCtrl,
                style: _inputTextStyle(),
                decoration: _inputDecoration('e.g. On orders above ₹1,000'),
              ),
            ),
            const SizedBox(height: 10),

            const OfferFieldLabel(label: 'Coupon Code', requiredField: true),
            OfferPillSurface(
              child: TextFormField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_-]')),
                ],
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Coupon code is required' : null,
                style: _inputTextStyle().copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
                decoration: _inputDecoration('e.g. SAVE20').copyWith(
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Auto-generate smart code',
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 17, color: _primaryBlue),
                        onPressed: _regenerateCode,
                      ),
                      IconButton(
                        tooltip: 'Copy code',
                        icon: const Icon(Icons.copy_rounded, size: 16, color: _primaryBlue),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _codeCtrl.text.trim().toUpperCase()));
                          _showSnack('Copied ${_codeCtrl.text.trim().toUpperCase()}');
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            const OfferFieldLabel(label: 'Discount Type'),
            OfferCurvedDropdown<String>(
              value: _selectedType,
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 10, right: 6),
                child: OfferCartoonTypeIcon(
                  offerType: _selectedType,
                  size: 22,
                ),
              ),
              options: _offerTypes.map((t) {
                return OfferDropdownOption<String>(
                  value: t.id,
                  label: t.title.replaceAll('\n', ' '),
                  leading: OfferCartoonTypeIcon(offerType: t.id, size: 22),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) _onSelectOfferType(val);
              },
            ),
            const SizedBox(height: 10),

            // Promotional sub-mode selector
            if (_selectedType == 'promotional') ...[
              const OfferFieldLabel(label: 'Promotional Reward Mode'),
              _buildSegmentedPills(
                options: const [
                  ('percentage', 'Percentage %'),
                  ('flat', 'Flat ₹'),
                  ('announcement', 'Promo Highlight'),
                ],
                selected: _promoMode,
                onChanged: (val) => setState(() => _promoMode = val),
              ),
              const SizedBox(height: 10),
            ],

            // Custom sub-mode selector
            if (_selectedType == 'custom') ...[
              const OfferFieldLabel(label: 'Custom Rule Engine'),
              _buildSegmentedPills(
                options: const [
                  ('percentage', '% Off'),
                  ('flat', 'Flat ₹'),
                  ('tiered', 'Tiered Slabs'),
                  ('bogo', 'BOGO'),
                  ('free_gift', 'Free Gift'),
                ],
                selected: _customRuleMode,
                onChanged: (val) => setState(() => _customRuleMode = val),
              ),
              const SizedBox(height: 10),
            ],

            // Adaptive Value Row
            if (effectiveMode == 'percentage') ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const OfferFieldLabel(label: 'Discount Value', requiredField: true),
                        OfferPillSurface(
                          child: TextFormField(
                            controller: _discountValCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: _inputTextStyle(),
                            decoration: _inputDecoration('20').copyWith(
                              suffixText: '%',
                              suffixStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                    child: Text(
                      '+',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const OfferFieldLabel(label: 'Max Discount'),
                        OfferPillSurface(
                          child: TextFormField(
                            controller: _maxDiscountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: _inputTextStyle(),
                            decoration: _inputDecoration('200').copyWith(
                              prefixText: '₹ ',
                              prefixStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ] else if (effectiveMode == 'flat') ...[
              const OfferFieldLabel(label: 'Flat Discount Value', requiredField: true),
              OfferPillSurface(
                child: TextFormField(
                  controller: _discountValCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: _inputTextStyle(),
                  decoration: _inputDecoration('100').copyWith(
                    prefixText: '₹ ',
                    prefixStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _inkDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ] else if (effectiveMode == 'free_gift') ...[
              _buildFreeGiftFields(),
              const SizedBox(height: 10),
            ] else if (effectiveMode == 'bogo') ...[
              _buildBogoFields(),
              const SizedBox(height: 10),
            ] else if (effectiveMode == 'tiered') ...[
              _buildTieredSlabsEditor(),
              const SizedBox(height: 10),
            ],

            if (effectiveMode != 'tiered') ...[
              const OfferFieldLabel(label: 'Minimum Order Value'),
              OfferPillSurface(
                child: TextFormField(
                  controller: _minOrderCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: _inputTextStyle(),
                  decoration: _inputDecoration('1,000').copyWith(
                    prefixText: '₹ ',
                    prefixStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _inkMuted,
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),
            const OfferSectionHeading(
              icon: Icons.calendar_month_rounded,
              title: 'Validity',
            ),
            const SizedBox(height: 9),

            Row(
              children: [
                Expanded(
                  child: OfferDatePickerPill(
                    label: 'Start Date',
                    value: _dateFormat.format(_startDate),
                    onTap: () => _pickDate(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OfferDatePickerPill(
                    label: 'End Date',
                    value: _endDate != null
                        ? _dateFormat.format(_endDate!)
                        : 'No Expiry',
                    onTap: () => _pickDate(false),
                  ),
                ),
              ],
            ),
            if (_endDate != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _endDate = null),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Set as No Expiry',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _primaryBlue),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFreeGiftFields() {
    final menuItems = _db.menuItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (menuItems.isNotEmpty) ...[
          const OfferFieldLabel(
            label: 'Select Complimentary Menu Item',
            optionalText: '(Optional)',
          ),
          OfferCurvedDropdown<String>(
            value: _giftProductId.isNotEmpty &&
                    menuItems.any((m) => m.id == _giftProductId)
                ? _giftProductId
                : '',
            options: [
              const OfferDropdownOption<String>(
                value: '',
                label: 'Custom Gift Item',
              ),
              ...menuItems.map(
                (item) => OfferDropdownOption<String>(
                  value: item.id,
                  label: '${item.name} (₹${_numStr(item.effectivePrice)})',
                ),
              ),
            ],
            onChanged: (val) {
              setState(() {
                _giftProductId = val ?? '';
                if (_giftProductId.isNotEmpty) {
                  final match = menuItems.firstWhere((m) => m.id == _giftProductId);
                  _giftNameCtrl.text = match.name;
                  _giftPriceCtrl.text = _numStr(match.effectivePrice);
                  _discountValCtrl.text = _numStr(match.effectivePrice);
                }
              });
            },
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Gift Item Name', requiredField: true),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _giftNameCtrl,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Enter gift name' : null,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('e.g. Choco Lava Cake'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Gift Worth'),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _giftPriceCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('99').copyWith(prefixText: '₹'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 62,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Qty'),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _giftQtyCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('1'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBogoFields() {
    final menuItems = _db.menuItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Buy Qty'),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _buyQtyCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('1'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Get Qty'),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _giftQtyCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('1'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const OfferFieldLabel(label: 'Get Off %'),
                  OfferPillSurface(
                    child: TextFormField(
                      controller: _bogoPctCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(),
                      decoration: _inputDecoration('100').copyWith(suffixText: '%'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (menuItems.isNotEmpty) ...[
          const SizedBox(height: 10),
          const OfferFieldLabel(label: 'Qualifying Product (Leave "Any Item" for Cart-Wide BOGO)'),
          OfferCurvedDropdown<String>(
            value: _buyProductId.isNotEmpty &&
                    menuItems.any((m) => m.id == _buyProductId)
                ? _buyProductId
                : '',
            options: [
              const OfferDropdownOption<String>(
                value: '',
                label: 'Any Eligible Cart Item (Cheapest Free)',
              ),
              ...menuItems.map(
                (item) => OfferDropdownOption<String>(
                  value: item.id,
                  label: item.name,
                ),
              ),
            ],
            onChanged: (val) {
              setState(() {
                _buyProductId = val ?? '';
                if (_buyProductId.isNotEmpty) {
                  final m = menuItems.firstWhere((e) => e.id == _buyProductId);
                  _buyProductName = m.name;
                  if (_giftProductId.isEmpty) {
                    _giftProductId = m.id;
                    _giftNameCtrl.text = m.name;
                  }
                } else {
                  _buyProductName = '';
                }
              });
            },
          ),
        ],
      ],
    );
  }

  Widget _buildTieredSlabsEditor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const OfferFieldLabel(label: 'Spend Tiers (Auto-Unlocks Highest Tier)'),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  final nextSpend = _tieredRules.isEmpty
                      ? 500.0
                      : _tieredRules.last.minSpend + 500.0;
                  _tieredRules.add(
                    CouponTierRule(
                      minSpend: nextSpend,
                      discountType: 'percentage',
                      discountValue: 15,
                      maxDiscountAmount: 200,
                    ),
                  );
                });
              },
              icon: const Icon(Icons.add_circle_outline_rounded, size: 15),
              label: const Text('Add Tier', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        for (int i = 0; i < _tieredRules.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: OfferUiTokens.pillDecoration(radius: 18),
            child: Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: _numStr(_tieredRules[i].minSpend),
                    keyboardType: TextInputType.number,
                    style: _inputTextStyle(),
                    decoration: _inputDecoration('Min ₹').copyWith(
                      labelText: 'Min Spend ₹',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final n = double.tryParse(v) ?? 0;
                      _tieredRules[i] = CouponTierRule(
                        minSpend: n,
                        discountType: _tieredRules[i].discountType,
                        discountValue: _tieredRules[i].discountValue,
                        maxDiscountAmount: _tieredRules[i].maxDiscountAmount,
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: _numStr(_tieredRules[i].discountValue),
                    keyboardType: TextInputType.number,
                    style: _inputTextStyle(),
                    decoration: _inputDecoration('Value').copyWith(
                      labelText: _tieredRules[i].discountType == 'flat' ? 'Flat ₹' : 'Off %',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final n = double.tryParse(v) ?? 0;
                      _tieredRules[i] = CouponTierRule(
                        minSpend: _tieredRules[i].minSpend,
                        discountType: _tieredRules[i].discountType,
                        discountValue: n,
                        maxDiscountAmount: _tieredRules[i].maxDiscountAmount,
                      );
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                  onPressed: _tieredRules.length > 1
                      ? () => setState(() => _tieredRules.removeAt(i))
                      : null,
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ===========================================================================
  // STEP 3: SETTINGS (Panel 4)
  // ===========================================================================
  Widget _buildStep3Settings() {
    return SingleChildScrollView(
      key: const ValueKey('step_settings'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const OfferSectionHeading(
            icon: Icons.visibility_rounded,
            title: 'Show in Profile',
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: OfferUiTokens.pillDecoration(radius: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Only for Feedback & Review Customers',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _inkDark,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Hidden from Storefront & public offers; unlocked only after customer submits feedback & review.',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Transform.scale(
                      scale: 0.9,
                      child: CupertinoSwitch(
                        value: _feedbackOnly,
                        activeTrackColor: _primaryBlue,
                        onChanged: (v) => setState(() {
                          _feedbackOnly = v;
                          if (v) _showInProfile = false;
                        }),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: OfferUiTokens.pillDecoration(radius: 24),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Display on Business Profile',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _feedbackOnly ? const Color(0xFF94A3B8) : _inkDark,
                    ),
                  ),
                ),
                Transform.scale(
                  scale: 0.9,
                  child: CupertinoSwitch(
                    value: _feedbackOnly ? false : _showInProfile,
                    activeTrackColor: _primaryBlue,
                    onChanged: _feedbackOnly
                        ? null
                        : (v) => setState(() => _showInProfile = v),
                  ),
                ),
              ],
            ),
          ),

          if (_showInProfile && !_feedbackOnly) ...[
            const SizedBox(height: 16),
            const Text(
              'Display Position',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: _inkDark,
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: OfferDisplayPositionCard(
                    selected: _displayPosition == 'top_banner',
                    title: 'Top Banner\n(Highlight)',
                    isTopBanner: true,
                    onTap: () => setState(() => _displayPosition = 'top_banner'),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: OfferDisplayPositionCard(
                    selected: _displayPosition == 'offers_section',
                    title: 'In Offers\nSection',
                    isTopBanner: false,
                    onTap: () => setState(() => _displayPosition = 'offers_section'),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 16),
          const OfferSectionHeading(
            icon: Icons.settings_rounded,
            title: 'Additional Settings',
          ),
          const SizedBox(height: 8),

          _SwitchSettingPill(
            icon: Icons.shopping_cart_outlined,
            iconColor: _primaryBlue,
            label: 'Allow on Online Orders',
            value: _allowOnlineOrders,
            onChanged: (v) => setState(() => _allowOnlineOrders = v),
          ),
          const SizedBox(height: 9),
          _SwitchSettingPill(
            icon: Icons.qr_code_2_rounded,
            iconColor: _primaryBlue,
            label: 'Allow on Table QR Orders',
            value: _allowTableQrOrders,
            onChanged: (v) => setState(() => _allowTableQrOrders = v),
          ),
          const SizedBox(height: 9),
          _SwitchSettingPill(
            icon: Icons.point_of_sale_rounded,
            iconColor: const Color(0xFF7C3AED),
            label: 'Allow on POS Counter',
            value: _allowPosOrders,
            onChanged: (v) => setState(() => _allowPosOrders = v),
          ),

          const SizedBox(height: 11),
          // Collapsible Advanced Targeting & Usage Limits
          Container(
            decoration: OfferUiTokens.pillDecoration(radius: 20),
            child: Column(
              children: [
                InkWell(
                  onTap: () => setState(() => _advancedExpanded = !_advancedExpanded),
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(
                      children: [
                        const Icon(Icons.tune_rounded, size: 17, color: _primaryBlue),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'Advanced Targeting, Scope & Usage Limits',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _inkDark,
                            ),
                          ),
                        ),
                        Icon(
                          _advancedExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 19,
                          color: _inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_advancedExpanded) ...[
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const OfferFieldLabel(label: 'Coupon Status'),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            _isActive ? 'Active / Scheduled' : 'Paused',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          value: _isActive,
                          onChanged: (v) => setState(() => _isActive = v),
                        ),
                        const SizedBox(height: 8),

                        const OfferFieldLabel(label: 'Allowed Order Types'),
                        Wrap(
                          spacing: 7,
                          runSpacing: 6,
                          children: [
                            for (final entry in const [
                              ('dineIn', 'Dine-In'),
                              ('takeaway', 'Takeaway'),
                              ('delivery', 'Delivery'),
                            ])
                              FilterChip(
                                label: Text(
                                  entry.$2,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _orderTypes.contains(entry.$1) ? _primaryBlue : _inkDark,
                                  ),
                                ),
                                selected: _orderTypes.contains(entry.$1),
                                backgroundColor: const Color(0xFFF8FAFE),
                                selectedColor: const Color(0xFFEEF4FF),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                onSelected: (sel) {
                                  setState(() {
                                    if (sel) {
                                      if (!_orderTypes.contains(entry.$1)) {
                                        _orderTypes.add(entry.$1);
                                      }
                                    } else if (_orderTypes.length > 1) {
                                      _orderTypes.remove(entry.$1);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        const OfferFieldLabel(label: 'Customer Eligibility'),
                        _buildSegmentedPills(
                          options: const [
                            ('all', 'All'),
                            ('new', 'New'),
                            ('repeat', 'Repeat'),
                          ],
                          selected: _customerEligibility,
                          onChanged: (val) => setState(() => _customerEligibility = val),
                        ),
                        const SizedBox(height: 10),

                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const OfferFieldLabel(label: 'Per Customer Limit (0=∞)'),
                                  OfferPillSurface(
                                    child: TextFormField(
                                      controller: _usagePerCustomerCtrl,
                                      keyboardType: TextInputType.number,
                                      style: _inputTextStyle(),
                                      decoration: _inputDecoration('1'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const OfferFieldLabel(label: 'Total Usage Cap (0=∞)'),
                                  OfferPillSurface(
                                    child: TextFormField(
                                      controller: _totalUsageCtrl,
                                      keyboardType: TextInputType.number,
                                      style: _inputTextStyle(),
                                      decoration: _inputDecoration('0'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        const OfferFieldLabel(label: 'Happy Hour Time Window (Optional)'),
                        Row(
                          children: [
                            Expanded(
                              child: OfferDatePickerPill(
                                label: 'From',
                                value: _slotStart != null ? _slotStart!.format(context) : 'Anytime',
                                icon: Icons.access_time_rounded,
                                onTap: () => _pickTimeSlot(true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OfferDatePickerPill(
                                label: 'To',
                                value: _slotEnd != null ? _slotEnd!.format(context) : 'Anytime',
                                icon: Icons.access_time_rounded,
                                onTap: () => _pickTimeSlot(false),
                              ),
                            ),
                          ],
                        ),
                        if (_slotStart != null || _slotEnd != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => setState(() {
                                _slotStart = null;
                                _slotEnd = null;
                              }),
                              child: const Text('Clear Time Window', style: TextStyle(fontSize: 11)),
                            ),
                          ),
                        const SizedBox(height: 8),

                        const OfferFieldLabel(label: 'Scope'),
                        _buildSegmentedPills(
                          options: const [
                            ('whole_bill', 'Whole Bill'),
                            ('chosen_products', 'Specific Items'),
                            ('chosen_categories', 'Categories'),
                          ],
                          selected: _rewardScope,
                          onChanged: (val) => setState(() => _rewardScope = val),
                        ),
                        if (_rewardScope == 'chosen_products' && _db.menuItems.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _db.menuItems.take(24).map((item) {
                              final sel = _selectedProducts.contains(item.id);
                              return FilterChip(
                                label: Text(item.name, style: const TextStyle(fontSize: 11)),
                                selected: sel,
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      _selectedProducts.add(item.id);
                                    } else {
                                      _selectedProducts.remove(item.id);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ] else if (_rewardScope == 'chosen_categories' && _db.categories.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _db.categories
                                .where((c) => c != 'All')
                                .map((cat) {
                              final sel = _selectedCategories.contains(cat);
                              return FilterChip(
                                label: Text(cat, style: const TextStyle(fontSize: 11)),
                                selected: sel,
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      _selectedCategories.add(cat);
                                    } else {
                                      _selectedCategories.remove(cat);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ],

                        const SizedBox(height: 10),
                        const OfferFieldLabel(label: 'Terms & Conditions (One per line)'),
                        OfferPillSurface(
                          radius: 18,
                          child: TextFormField(
                            controller: _termsCtrl,
                            maxLines: 2,
                            style: _inputTextStyle(),
                            decoration: OfferUiTokens.pillInputDecoration(
                              hint: 'e.g. Valid once per user',
                              radius: 18,
                            ),
                          ),
                        ),
                      ],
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

  // ===========================================================================
  // SHARED BOTTOM CTA BAR
  // ===========================================================================
  Widget _buildBottomBar() {
    final isLast = _currentStep == 2;
    final showBackBtn = _currentStep > 0;
    final isEdit = widget.existingCoupon != null;

    return OfferBottomActionBar(
      primaryLabel: isLast ? (isEdit ? 'Save Coupon' : 'Create Coupon') : 'Next',
      onPrimary: _handleNext,
      showBack: showBackBtn,
      onBack: _handleBack,
      showCheckIcon: isLast,
      isLoading: _isSaving,
    );
  }

  // ===========================================================================
  // UI HELPERS
  // ===========================================================================
  TextStyle _inputTextStyle() => OfferUiTokens.inputTextStyle(fontSize: 12.5);

  InputDecoration _inputDecoration(String hint) =>
      OfferUiTokens.pillInputDecoration(hint: hint, fontSize: 12.5);

  Widget _buildSegmentedPills({
    required List<(String, String)> options,
    required String selected,
    required ValueChanged<String> onChanged,
  }) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: options.map((opt) {
        final isSel = selected == opt.$1;
        return InkWell(
          onTap: () => onChanged(opt.$1),
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
            decoration: BoxDecoration(
              color: isSel ? _primaryBlue : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSel ? _primaryBlue : _cardBorder,
              ),
            ),
            child: Text(
              opt.$2,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSel ? Colors.white : const Color(0xFF334155),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _SwitchSettingPill extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchSettingPill({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: OfferUiTokens.pillDecoration(radius: 24),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: OfferUiTokens.inkDark,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.9,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: OfferUiTokens.primaryBlue,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
