import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/services/upload_service.dart';
import '../../storefront/models/storefront_model.dart';
import '../domain/banner_templates.dart';
import '../widgets/offer_graphics.dart';

class CreateBannerWizardScreen extends StatefulWidget {
  final StorefrontBanner? existingBanner;
  final List<CouponModel> availableCoupons;
  final ValueChanged<StorefrontBanner> onSave;

  const CreateBannerWizardScreen({
    super.key,
    this.existingBanner,
    required this.availableCoupons,
    required this.onSave,
  });

  @override
  State<CreateBannerWizardScreen> createState() =>
      _CreateBannerWizardScreenState();
}

class _CreateBannerWizardScreenState extends State<CreateBannerWizardScreen> {
  static const Color _primaryBlue = OfferUiTokens.primaryBlue;
  static const Color _inkDark = OfferUiTokens.inkDark;
  static const Color _inkMuted = OfferUiTokens.inkMuted;
  static const Color _cardBorder = OfferUiTokens.pillBorder;

  static const List<({String id, String label})> _categories = [
    (id: 'all', label: 'All'),
    (id: 'offer', label: 'Offer'),
    (id: 'new_menu', label: 'New Menu'),
    (id: 'event', label: 'Event'),
    (id: 'festive', label: 'Festive'),
  ];

  static const List<(int, int)> _gradientThemes = [
    (0xFFB91C1C, 0xFFDC2626), // Crimson Red
    (0xFFEA580C, 0xFFF59E0B), // Warm Amber
    (0xFF065F46, 0xFF16A34A), // Emerald Green
    (0xFF4C1D95, 0xFF7C3AED), // Royal Violet
    (0xFFDB2777, 0xFFF97316), // Pink Coral
    (0xFF0A4EE8, 0xFF0284C7), // Electric Blue
  ];

  final _db = DatabaseService();
  final _detailsFormKey = GlobalKey<FormState>();
  final _dateFormat = DateFormat('dd MMM yyyy');

  int _currentStep = 0; // 0: Template, 1: Details, 2: Publish
  String _selectedCategoryFilter = 'all';
  bool _isUploadingImage = false;
  bool _isPublishing = false;

  late String _selectedTemplateId;
  late String _bannerCategory;
  late String _imageUrl;
  late int _gradientStartHex;
  late int _gradientEndHex;
  late int _accentColorHex;
  late String _redirectType;
  String? _redirectTarget;
  String? _linkedCouponCode;
  late bool _isActive;
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;

  late TextEditingController _titleCtrl;
  late TextEditingController _discountBadgeCtrl;
  late TextEditingController _subtitleCtrl;

  @override
  void initState() {
    super.initState();
    final b = widget.existingBanner;
    if (b != null) {
      _currentStep = 1; // Jump to Details when editing existing banner
      final preset = BannerTemplateCatalog.byId(b.templateId);
      _selectedTemplateId = b.templateId;
      _bannerCategory = b.category;
      _imageUrl = b.imageUrl.isNotEmpty ? b.imageUrl : preset.assetPath;
      _gradientStartHex = b.gradientStartHex ?? preset.gradientStartHex;
      _gradientEndHex = b.gradientEndHex ?? preset.gradientEndHex;
      _accentColorHex = b.accentColorHex;
      _redirectType = b.redirectType;
      _redirectTarget = b.redirectTarget;
      _linkedCouponCode = b.couponCode;
      _isActive = b.isActive;
      _startDate = b.startDate ?? DateTime.now();
      _endDate = b.endDate;
      _titleCtrl = TextEditingController(text: b.headline);
      _discountBadgeCtrl = TextEditingController(text: b.discountText ?? '');
      _subtitleCtrl = TextEditingController(text: b.subtitle);
    } else {
      final first = BannerTemplateCatalog.presets.first;
      final now = DateTime.now();
      _selectedTemplateId = first.id;
      _bannerCategory = first.category;
      _imageUrl = first.assetPath;
      _gradientStartHex = first.gradientStartHex;
      _gradientEndHex = first.gradientEndHex;
      _accentColorHex = first.accentColorHex;
      _redirectType = 'online_order';
      _isActive = true;
      _startDate = DateTime(now.year, now.month, now.day);
      _endDate = _startDate.add(const Duration(days: 30));
      _titleCtrl = TextEditingController(text: first.title);
      _discountBadgeCtrl = TextEditingController(text: first.defaultDiscountText);
      _subtitleCtrl = TextEditingController(text: first.defaultSubtitle);
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _discountBadgeCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  List<BannerTemplatePreset> get _filteredTemplates {
    if (_selectedCategoryFilter == 'all') {
      return BannerTemplateCatalog.presets;
    }
    return BannerTemplateCatalog.presets
        .where((p) => p.category == _selectedCategoryFilter)
        .toList();
  }

  StorefrontBanner _buildDraftBanner() {
    final preset = BannerTemplateCatalog.byId(_selectedTemplateId);
    return StorefrontBanner(
      id: widget.existingBanner?.id ??
          'banner_${DateTime.now().millisecondsSinceEpoch}',
      tag: preset.defaultTag,
      headline: _titleCtrl.text.trim().isNotEmpty
          ? _titleCtrl.text.trim()
          : 'Special Offer',
      subtitle: _subtitleCtrl.text.trim(),
      ctaText: preset.defaultCtaText,
      imageUrl: _imageUrl,
      accentColorHex: _accentColorHex,
      gradientStartHex: _gradientStartHex,
      gradientEndHex: _gradientEndHex,
      templateId: _selectedTemplateId,
      category: _bannerCategory,
      redirectType: _redirectType,
      redirectTarget: _redirectTarget,
      couponCode: _redirectType == 'coupon' ? _linkedCouponCode : null,
      discountText: _discountBadgeCtrl.text.trim().isNotEmpty
          ? _discountBadgeCtrl.text.trim()
          : null,
      isActive: _isActive,
      displayOrder: widget.existingBanner?.displayOrder ?? 0,
      startDate: _startDate,
      endDate: _endDate,
      createdAt: widget.existingBanner?.createdAt ?? DateTime.now(),
    );
  }

  void _selectPreset(BannerTemplatePreset preset) {
    setState(() {
      _selectedTemplateId = preset.id;
      _bannerCategory = preset.category;
      _imageUrl = preset.assetPath;
      _gradientStartHex = preset.gradientStartHex;
      _gradientEndHex = preset.gradientEndHex;
      _accentColorHex = preset.accentColorHex;
      if (widget.existingBanner == null) {
        _titleCtrl.text = preset.title;
        _discountBadgeCtrl.text = preset.defaultDiscountText;
        _subtitleCtrl.text = preset.defaultSubtitle;
      }
    });
  }

  void _selectBlank() {
    setState(() {
      _selectedTemplateId = 'blank';
      _bannerCategory = 'offer';
      _imageUrl = '';
      _gradientStartHex = 0xFF0A4EE8;
      _gradientEndHex = 0xFF0284C7;
      _accentColorHex = 0xFF0A4EE8;
      if (widget.existingBanner == null) {
        _titleCtrl.text = 'Special Deal';
        _discountBadgeCtrl.text = 'Flat 15% OFF';
        _subtitleCtrl.text = 'Order directly from our profile';
      }
    });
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

  Future<void> _uploadCustomBannerPhoto() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        imageQuality: 85,
      );
      if (picked == null) return;

      setState(() => _isUploadingImage = true);
      final bytes = await picked.readAsBytes();
      final remoteUrl = await UploadService().uploadImageBytes(
        bytes,
        fileName: picked.name,
        folder: 'outlets',
      );
      if (!mounted) return;
      setState(() {
        _isUploadingImage = false;
        if (remoteUrl != null && remoteUrl.isNotEmpty) {
          _imageUrl = remoteUrl;
        } else if (!kIsWeb && picked.path.isNotEmpty) {
          _imageUrl = picked.path;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingImage = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick image: $e')),
        );
      }
    }
  }

  void _openArtworkStudioSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return OfferThemeScope(
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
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
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Customize Banner Artwork',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _inkDark,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Upload Photo Button
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _uploadCustomBannerPhoto();
                          },
                          icon: const Icon(Icons.add_photo_alternate_rounded, size: 18, color: _primaryBlue),
                          label: const Text(
                            'Upload Custom Photo from Device',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _primaryBlue),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            side: const BorderSide(color: _primaryBlue),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text(
                        'Studio Food & Festive Graphics',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkMuted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 9,
                        runSpacing: 9,
                        children: [
                          for (final item in const [
                            (BannerTemplateCatalog.pizzaCutoutAsset, 'Pizza'),
                            (BannerTemplateCatalog.burgerCutoutAsset, 'Burger'),
                            (BannerTemplateCatalog.bowlCutoutAsset, 'Bowl'),
                            (BannerTemplateCatalog.drinkCutoutAsset, 'Drink'),
                            (BannerTemplateCatalog.gift3dAsset, 'Festive'),
                          ])
                            InkWell(
                              onTap: () {
                                setState(() => _imageUrl = item.$1);
                                setSheetState(() {});
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                width: 62,
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: _imageUrl == item.$1
                                      ? const Color(0xFFEEF4FF)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _imageUrl == item.$1 ? _primaryBlue : _cardBorder,
                                    width: _imageUrl == item.$1 ? 1.8 : 1,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Image.asset(item.$1, width: 36, height: 36, fit: BoxFit.contain),
                                    const SizedBox(height: 3),
                                    Text(
                                      item.$2,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: _inkDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      const Text(
                        'Background Gradient Theme',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkMuted),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: _gradientThemes.map((pair) {
                          final selected = _gradientStartHex == pair.$1;
                          return InkWell(
                            onTap: () {
                              setState(() {
                                _gradientStartHex = pair.$1;
                                _gradientEndHex = pair.$2;
                                _accentColorHex = pair.$2;
                              });
                              setSheetState(() {});
                            },
                            borderRadius: BorderRadius.circular(22),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [Color(pair.$1), Color(pair.$2)],
                                ),
                                border: Border.all(
                                  color: selected ? _inkDark : Colors.white,
                                  width: selected ? 3 : 2,
                                ),
                              ),
                              child: selected
                                  ? const Icon(Icons.check_rounded, color: Colors.white, size: 17)
                                  : null,
                            ),
                          );
                        }).toList(),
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

  void _handleNext() {
    if (_currentStep == 0) {
      setState(() => _currentStep = 1);
      return;
    }
    if (_currentStep == 1) {
      if (!(_detailsFormKey.currentState?.validate() ?? true)) return;
      setState(() => _currentStep = 2);
      return;
    }
    _publishBanner();
  }

  void _handleBack() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      Navigator.pop(context);
    }
  }

  void _publishBanner() {
    setState(() => _isPublishing = true);
    final banner = _buildDraftBanner();
    widget.onSave(banner);
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final headerTitle = _currentStep == 2
        ? 'Preview & Publish'
        : (widget.existingBanner != null ? 'Edit Banner' : 'Create Banner');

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
                    title: headerTitle,
                    onBack: _handleBack,
                    centerTitle: true,
                  ),

                  // Stepper
                  CouponWizardStepper(
                    currentStep: _currentStep,
                    labels: const ['Template', 'Details', 'Publish'],
                  ),

                  // Content
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _currentStep == 0
                          ? _buildStep1ChooseTemplate()
                          : _currentStep == 1
                              ? _buildStep2Details(keyboardOpen)
                              : _buildStep3PreviewPublish(),
                    ),
                  ),

                  // Bottom Bar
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
  // STEP 1: CHOOSE TEMPLATE (Panel 6)
  // ===========================================================================
  Widget _buildStep1ChooseTemplate() {
    final templates = _filteredTemplates;

    return SingleChildScrollView(
      key: const ValueKey('banner_step_template'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      child: Column(
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OfferBurstStrokes(size: 18),
              SizedBox(width: 6),
              Text(
                'Choose Template',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _inkDark,
                  letterSpacing: -0.2,
                ),
              ),
              SizedBox(width: 6),
              OfferBurstStrokes(flipRight: true, size: 18),
            ],
          ),
          const SizedBox(height: 11),

          // Category Filter Chips
          Align(
            alignment: Alignment.center,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _categories.map((cat) {
                  final selected = _selectedCategoryFilter == cat.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: InkWell(
                      onTap: () => setState(() => _selectedCategoryFilter = cat.id),
                      borderRadius: BorderRadius.circular(20),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                        decoration: BoxDecoration(
                          color: selected ? _primaryBlue : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected ? _primaryBlue : _cardBorder,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x070F172A),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          cat.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: selected ? Colors.white : _inkDark,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 2-Column Template Grid + Create from Blank (dashed outline)
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 500 ? 3 : 2;
              final itemCount = templates.length + 1;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: itemCount,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 11,
                  mainAxisSpacing: 11,
                  childAspectRatio: 1.54,
                ),
                itemBuilder: (context, index) {
                  if (index == templates.length) {
                    final isBlank = _selectedTemplateId == 'blank';
                    return InkWell(
                      onTap: _selectBlank,
                      borderRadius: BorderRadius.circular(16),
                      child: OfferDashedBorderBox(
                        radius: 16,
                        borderColor: isBlank ? _primaryBlue : const Color(0xFF6096F7),
                        backgroundColor: isBlank
                            ? const Color(0xFFEEF4FF)
                            : Colors.white.withValues(alpha: 0.72),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: _primaryBlue.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  color: _primaryBlue,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Create from Blank',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _inkDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  final preset = templates[index];
                  final selected = _selectedTemplateId == preset.id;
                  final previewBanner = preset.toInitialBanner();

                  return Stack(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected ? _primaryBlue : Colors.transparent,
                            width: 2.2,
                          ),
                        ),
                        child: BannerArtworkCard(
                          banner: previewBanner,
                          height: double.infinity,
                          borderRadius: 14,
                          compact: true,
                          onTap: () => _selectPreset(preset),
                        ),
                      ),
                      if (selected)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              color: _primaryBlue,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 1.5),
                              boxShadow: const [
                                BoxShadow(color: Color(0x33000000), blurRadius: 4),
                              ],
                            ),
                            child: const Icon(Icons.check_rounded, color: Colors.white, size: 12),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STEP 2: BANNER DETAILS & VALIDITY (Panel 7)
  // ===========================================================================
  Widget _buildStep2Details(bool keyboardOpen) {
    final draftBanner = _buildDraftBanner();

    return Form(
      key: _detailsFormKey,
      child: SingleChildScrollView(
        key: const ValueKey('banner_step_details'),
        padding: EdgeInsets.fromLTRB(16, 6, 16, keyboardOpen ? 260 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const OfferSectionHeading(
              icon: Icons.view_carousel_rounded,
              title: 'Banner Details',
            ),
            const SizedBox(height: 10),

            const OfferFieldLabel(label: 'Banner Title', requiredField: true),
            OfferPillSurface(
              child: TextFormField(
                controller: _titleCtrl,
                onChanged: (_) => setState(() {}),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Banner title is required' : null,
                style: _inputTextStyle(),
                decoration: _inputDecoration('e.g. Weekend Offer'),
              ),
            ),
            const SizedBox(height: 11),

            const OfferFieldLabel(label: 'Banner Image', requiredField: true),
            Stack(
              children: [
                BannerArtworkCard(
                  banner: draftBanner,
                  height: 112,
                  borderRadius: 18,
                  onTap: _openArtworkStudioSheet,
                ),
                if (_isUploadingImage)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    ),
                  ),
                Positioned(
                  right: 9,
                  bottom: 9,
                  child: OfferCircleHeaderButton(
                    icon: Icons.edit_rounded,
                    size: 32,
                    onTap: _openArtworkStudioSheet,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),

            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OfferFieldLabel(label: 'Offer Pill Text'),
                      OfferPillSurface(
                        child: TextFormField(
                          controller: _discountBadgeCtrl,
                          onChanged: (_) => setState(() {}),
                          style: _inputTextStyle(),
                          decoration: _inputDecoration('Flat 20% OFF'),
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
                      const OfferFieldLabel(label: 'Subtitle'),
                      OfferPillSurface(
                        child: TextFormField(
                          controller: _subtitleCtrl,
                          onChanged: (_) => setState(() {}),
                          style: _inputTextStyle(),
                          decoration: _inputDecoration('On Online Orders'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),

            const OfferFieldLabel(
              label: 'Link / Redirect',
              optionalText: '(Optional)',
            ),
            OfferCurvedDropdown<String>(
              value: _redirectType,
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: 12, right: 6),
                child: Icon(Icons.link_rounded, size: 17, color: _inkMuted),
              ),
              options: BannerTemplateCatalog.redirectOptions.map((opt) {
                return OfferDropdownOption<String>(
                  value: opt['id']!,
                  label: opt['label']!,
                  leading: const Icon(Icons.link_rounded, size: 16, color: _primaryBlue),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) setState(() => _redirectType = val);
              },
            ),

            if (_redirectType == 'coupon' && widget.availableCoupons.isNotEmpty) ...[
              const SizedBox(height: 10),
              const OfferFieldLabel(label: 'Select Coupon to Auto-Apply'),
              OfferCurvedDropdown<String>(
                value: _linkedCouponCode != null &&
                        widget.availableCoupons.any((c) => c.code == _linkedCouponCode)
                    ? _linkedCouponCode!
                    : widget.availableCoupons.first.code,
                options: widget.availableCoupons.map((c) {
                  return OfferDropdownOption<String>(
                    value: c.code,
                    label: '${c.code} • ${c.formattedDiscount}',
                  );
                }).toList(),
                onChanged: (v) => setState(() => _linkedCouponCode = v),
              ),
            ],

            if (_redirectType == 'category' && _db.categories.isNotEmpty) ...[
              const SizedBox(height: 10),
              const OfferFieldLabel(label: 'Target Menu Category'),
              OfferCurvedDropdown<String>(
                value: _redirectTarget != null &&
                        _db.categories.contains(_redirectTarget)
                    ? _redirectTarget!
                    : _db.categories.first,
                options: _db.categories.map((cat) {
                  return OfferDropdownOption<String>(value: cat, label: cat);
                }).toList(),
                onChanged: (v) => setState(() => _redirectTarget = v),
              ),
            ],

            const SizedBox(height: 16),
            const OfferSectionHeading(
              icon: Icons.verified_user_outlined,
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
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // STEP 3: PREVIEW & PUBLISH (Panel 8)
  // ===========================================================================
  Widget _buildStep3PreviewPublish() {
    final draft = _buildDraftBanner();
    final bizName = _db.restaurant?.name.trim().isNotEmpty == true
        ? _db.restaurant!.name.trim()
        : 'Your Business';

    return SingleChildScrollView(
      key: const ValueKey('banner_step_publish'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
      child: Column(
        children: [
          const OfferSectionHeading(
            icon: Icons.visibility_rounded,
            title: 'Profile Preview',
          ),
          const SizedBox(height: 12),

          StorefrontPhonePreviewMockup(
            businessName: bizName,
            banner: draft,
            offers: widget.availableCoupons,
          ),

          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: OfferUiTokens.pillDecoration(radius: 22),
            child: Row(
              children: [
                const Icon(Icons.rocket_launch_rounded, size: 17, color: Color(0xFF16A34A)),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Publish Live on Business Profile',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _inkDark),
                      ),
                      Text(
                        _isActive
                            ? 'Customers will see this banner per your validity dates'
                            : 'Saved as draft (hidden from storefront)',
                        style: const TextStyle(fontSize: 10, color: _inkMuted),
                      ),
                    ],
                  ),
                ),
                Transform.scale(
                  scale: 0.9,
                  child: CupertinoSwitch(
                    value: _isActive,
                    activeTrackColor: _primaryBlue,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isLast = _currentStep == 2;
    final showBack = _currentStep > 0;

    return OfferBottomActionBar(
      primaryLabel: isLast ? 'Publish' : 'Next',
      onPrimary: _handleNext,
      showBack: showBack,
      onBack: _handleBack,
      showCheckIcon: isLast,
      isLoading: _isPublishing,
    );
  }

  TextStyle _inputTextStyle() => OfferUiTokens.inputTextStyle(fontSize: 12.5);

  InputDecoration _inputDecoration(String hint) =>
      OfferUiTokens.pillInputDecoration(hint: hint, fontSize: 12.5);
}
