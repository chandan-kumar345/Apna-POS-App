import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/services/upload_service.dart';
import '../../../core/utils/image_compress_helper.dart';
import '../../storefront/models/storefront_model.dart';
import '../domain/banner_templates.dart';
import '../widgets/offer_graphics.dart';

typedef PickedBannerImageResult = ({
  Uint8List bytes,
  String fileName,
  String? path,
});

class CreateBannerWizardScreen extends StatefulWidget {
  final StorefrontBanner? existingBanner;
  final List<CouponModel> availableCoupons;
  final ValueChanged<StorefrontBanner> onSave;
  final Future<PickedBannerImageResult?> Function()? onPickImageOverride;

  const CreateBannerWizardScreen({
    super.key,
    this.existingBanner,
    required this.availableCoupons,
    required this.onSave,
    this.onPickImageOverride,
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
  late bool _showInOnlineStore;
  late bool _showInTableQr;
  bool _showVisibilityError = false;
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
      _imageUrl = b.imageUrl.isNotEmpty
          ? b.imageUrl
          : (b.templateId == 'blank' ? '' : preset.assetPath);
      _gradientStartHex = b.gradientStartHex ?? preset.gradientStartHex;
      _gradientEndHex = b.gradientEndHex ?? preset.gradientEndHex;
      _accentColorHex = b.accentColorHex;
      _redirectType = b.redirectType;
      _redirectTarget = b.redirectTarget;
      _linkedCouponCode = b.couponCode;
      _isActive = b.isActive;
      _showInOnlineStore = b.showInOnlineStore;
      _showInTableQr = b.showInTableQr;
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
      _showInOnlineStore = true;
      _showInTableQr = true;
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

  bool get _hasCustomBlankImage =>
      _selectedTemplateId == 'blank' && _imageUrl.trim().isNotEmpty;

  StorefrontBanner _buildDraftBanner() {
    final preset = BannerTemplateCatalog.byId(_selectedTemplateId);
    final rawHeadline = _titleCtrl.text.trim();
    return StorefrontBanner(
      id: widget.existingBanner?.id ??
          'banner_${DateTime.now().millisecondsSinceEpoch}',
      tag: preset.defaultTag,
      headline: rawHeadline.isNotEmpty
          ? rawHeadline
          : (_hasCustomBlankImage ? '' : 'Special Offer'),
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
      showInOnlineStore: _showInOnlineStore,
      showInTableQr: _showInTableQr,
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
      final wasBlank = _selectedTemplateId == 'blank';
      _selectedTemplateId = 'blank';
      _bannerCategory = 'offer';
      if (!wasBlank) {
        _imageUrl = '';
      }
      _gradientStartHex = 0xFF0A4EE8;
      _gradientEndHex = 0xFF0284C7;
      _accentColorHex = 0xFF0A4EE8;
      if (widget.existingBanner == null && !wasBlank) {
        _titleCtrl.clear();
        _discountBadgeCtrl.clear();
        _subtitleCtrl.clear();
      }
      _currentStep = 1;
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

  Future<PickedBannerImageResult?> _pickCustomImageFromDevice() async {
    if (widget.onPickImageOverride != null) {
      return widget.onPickImageOverride!();
    }

    final useFilePickerDirectly =
        kIsWeb ||
        (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.linux ||
                defaultTargetPlatform == TargetPlatform.macOS));

    if (!useFilePickerDirectly) {
      try {
        final picker = ImagePicker();
        final picked = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1400,
          imageQuality: 85,
        );
        if (picked == null) return null;
        final bytes = await picked.readAsBytes();
        return (bytes: bytes, fileName: picked.name, path: picked.path);
      } catch (e) {
        debugPrint('[CreateBannerWizard] ImagePicker fallback to FilePicker: $e');
      }
    }

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    Uint8List? bytes = file.bytes;
    if ((bytes == null || bytes.isEmpty) && !kIsWeb && (file.path ?? '').isNotEmpty) {
      bytes = await XFile(file.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) return null;
    return (
      bytes: bytes,
      fileName: file.name.isNotEmpty ? file.name : 'banner.jpg',
      path: kIsWeb ? null : file.path,
    );
  }

  String _encodeBannerDataUri(Uint8List bytes, String fileName) {
    final lower = fileName.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<void> _uploadCustomBannerPhoto() async {
    try {
      final picked = await _pickCustomImageFromDevice();
      if (picked == null) return;

      setState(() => _isUploadingImage = true);

      final compressedBytes = await ImageCompressHelper.compressImageBytes(
        picked.bytes,
        maxWidth: 1200,
        maxHeight: 720,
        quality: 82,
      );

      String? remoteUrl;
      if (widget.onPickImageOverride == null) {
        remoteUrl = await UploadService().uploadImageBytes(
          compressedBytes,
          fileName: picked.fileName,
          folder: 'outlets',
          skipCompression: true,
        );
      }

      String resolvedImage;
      if (remoteUrl != null && remoteUrl.isNotEmpty) {
        resolvedImage = remoteUrl;
      } else {
        final compactBytes = await ImageCompressHelper.compressImageBytes(
          compressedBytes,
          maxWidth: 960,
          maxHeight: 540,
          quality: 74,
        );
        if (compactBytes.lengthInBytes <= 350 * 1024 ||
            kIsWeb ||
            (picked.path ?? '').isEmpty) {
          resolvedImage = _encodeBannerDataUri(compactBytes, picked.fileName);
        } else {
          resolvedImage = picked.path!;
        }
      }

      if (!mounted) return;
      setState(() {
        _isUploadingImage = false;
        _imageUrl = resolvedImage;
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

                      if (_imageUrl.trim().isNotEmpty) ...[
                        SizedBox(
                          width: double.infinity,
                          child: TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              setState(() {
                                _imageUrl = '';
                                _selectedTemplateId = 'blank';
                              });
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 17,
                              color: Color(0xFFDC2626),
                            ),
                            label: const Text(
                              'Clear Image (Use Blank / Solid Canvas)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],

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
      if (!_showInOnlineStore && !_showInTableQr) {
        setState(() => _showVisibilityError = true);
        return;
      }
      setState(() {
        _showVisibilityError = false;
        _currentStep = 2;
      });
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
                    return Stack(
                      children: [
                        InkWell(
                          onTap: _selectBlank,
                          borderRadius: BorderRadius.circular(16),
                          child: OfferDashedBorderBox(
                            radius: 16,
                            borderColor:
                                isBlank ? _primaryBlue : const Color(0xFF6096F7),
                            backgroundColor: isBlank
                                ? const Color(0xFFEEF4FF)
                                : Colors.white.withValues(alpha: 0.72),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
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
                                    const SizedBox(height: 5),
                                    const Text(
                                      'Create from Blank',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _inkDark,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      isBlank && _imageUrl.trim().isNotEmpty
                                          ? 'Custom photo added'
                                          : 'Add your own image',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: isBlank
                                            ? _primaryBlue
                                            : _inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (isBlank)
                          Positioned(
                            top: 7,
                            right: 7,
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: _primaryBlue,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: 12,
                              ),
                            ),
                          ),
                      ],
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
    final isBlankWithoutImage =
        _selectedTemplateId == 'blank' && _imageUrl.trim().isEmpty;
    final hasRemovableCustomImage = _imageUrl.trim().isNotEmpty &&
        (_selectedTemplateId == 'blank' ||
            !_imageUrl.trim().startsWith('assets/'));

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

            OfferFieldLabel(
              label: 'Banner Title',
              requiredField: !_hasCustomBlankImage,
              optionalText: _hasCustomBlankImage ? '(Optional for image)' : null,
            ),
            OfferPillSurface(
              child: TextFormField(
                controller: _titleCtrl,
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  if (_hasCustomBlankImage) return null;
                  if (v == null || v.trim().isEmpty) {
                    return 'Banner title is required';
                  }
                  return null;
                },
                style: _inputTextStyle(),
                decoration: _inputDecoration(
                  _selectedTemplateId == 'blank'
                      ? 'Optional if your uploaded photo has text'
                      : 'e.g. Weekend Offer',
                ),
              ),
            ),
            const SizedBox(height: 11),

            const OfferFieldLabel(label: 'Banner Image', requiredField: true),
            if (isBlankWithoutImage)
              InkWell(
                key: const ValueKey('blank_banner_upload_box'),
                onTap: _isUploadingImage ? null : _uploadCustomBannerPhoto,
                borderRadius: BorderRadius.circular(18),
                child: OfferDashedBorderBox(
                  radius: 18,
                  borderColor: _primaryBlue,
                  backgroundColor: const Color(0xFFF3F7FF),
                  child: SizedBox(
                    height: 122,
                    width: double.infinity,
                    child: _isUploadingImage
                        ? const Center(child: CircularProgressIndicator())
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: _primaryBlue.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.add_photo_alternate_rounded,
                                  color: _primaryBlue,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(height: 7),
                              const Text(
                                'Add Your Own Banner Image',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: _inkDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Tap to upload JPG, PNG or WEBP from your device',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: _inkMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              )
            else
              Stack(
                children: [
                  BannerArtworkCard(
                    banner: draftBanner,
                    height: 118,
                    borderRadius: 18,
                    onTap: _selectedTemplateId == 'blank'
                        ? _uploadCustomBannerPhoto
                        : _openArtworkStudioSheet,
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
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildBannerImageActionChip(
                  key: const ValueKey('upload_banner_image_btn'),
                  icon: Icons.upload_rounded,
                  label: _imageUrl.trim().isEmpty
                      ? 'Upload Image'
                      : 'Change Image',
                  primary: true,
                  onTap: _isUploadingImage ? null : _uploadCustomBannerPhoto,
                ),
                _buildBannerImageActionChip(
                  key: const ValueKey('studio_art_colors_btn'),
                  icon: Icons.palette_outlined,
                  label: 'Studio & Colors',
                  primary: false,
                  onTap: _openArtworkStudioSheet,
                ),
                if (hasRemovableCustomImage)
                  _buildBannerImageActionChip(
                    key: const ValueKey('remove_banner_image_btn'),
                    icon: Icons.delete_outline_rounded,
                    label: 'Remove',
                    primary: false,
                    destructive: true,
                    onTap: () => setState(() => _imageUrl = ''),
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

            const SizedBox(height: 15),
            const OfferSectionHeading(
              icon: Icons.devices_other_rounded,
              title: 'Visible In',
            ),
            const SizedBox(height: 5),
            const Text(
              'Select the profile(s) where customers will see this banner',
              style: TextStyle(
                fontSize: 11,
                color: _inkMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: _buildVisibilityToggleTile(
                    key: const ValueKey('visibility_online_store_tile'),
                    icon: Icons.storefront_rounded,
                    title: 'Online Store',
                    subtitle: 'Customer web & delivery storefront',
                    selected: _showInOnlineStore,
                    onTap: () => setState(() {
                      _showInOnlineStore = !_showInOnlineStore;
                      if (_showInOnlineStore || _showInTableQr) {
                        _showVisibilityError = false;
                      }
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildVisibilityToggleTile(
                    key: const ValueKey('visibility_table_qr_tile'),
                    icon: Icons.qr_code_2_rounded,
                    title: 'Table QR',
                    subtitle: 'Dine-in QR ordering banner',
                    selected: _showInTableQr,
                    onTap: () => setState(() {
                      _showInTableQr = !_showInTableQr;
                      if (_showInOnlineStore || _showInTableQr) {
                        _showVisibilityError = false;
                      }
                    }),
                  ),
                ),
              ],
            ),
            if (_showVisibilityError && !_showInOnlineStore && !_showInTableQr)
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'Select at least one profile (Online Store or Table QR).',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),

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

          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: OfferUiTokens.pillDecoration(radius: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.visibility_outlined, size: 16, color: _primaryBlue),
                    SizedBox(width: 7),
                    Text(
                      'Visible In',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _inkDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_showInOnlineStore)
                      _buildChannelBadge('Online Store', Icons.storefront_rounded),
                    if (_showInTableQr)
                      _buildChannelBadge('Table QR', Icons.qr_code_2_rounded),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),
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

  Widget _buildBannerImageActionChip({
    Key? key,
    required IconData icon,
    required String label,
    required bool primary,
    bool destructive = false,
    VoidCallback? onTap,
  }) {
    final fgColor = destructive
        ? const Color(0xFFDC2626)
        : (primary ? _primaryBlue : _inkDark);
    final bgColor = destructive
        ? const Color(0xFFFEF2F2)
        : (primary ? const Color(0xFFEEF4FF) : Colors.white);
    final borderColor = destructive
        ? const Color(0xFFFECACA)
        : (primary ? const Color(0xFFBFDBFE) : _cardBorder);

    return Material(
      key: key,
      color: bgColor,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fgColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVisibilityToggleTile({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: selected ? const Color(0xFFEEF4FF) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _primaryBlue : _cardBorder,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: selected
                      ? _primaryBlue.withValues(alpha: 0.14)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: selected ? _primaryBlue : _inkMuted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: selected ? _inkDark : _inkDark,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: _inkMuted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: selected ? _primaryBlue : const Color(0xFF94A3B8),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChannelBadge(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF4FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: _primaryBlue),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: _primaryBlue,
              ),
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
