import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/services/upload_service.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';
import '../widgets/feedback_preview_widgets.dart';
import 'feedback_preview_screen.dart';

class FeedbackCampaignWizardScreen extends StatefulWidget {
  final FeedbackCampaignModel? existing;
  final String storeName;
  final String storeLogoUrl;
  final String currencySymbol;
  final List<Map<String, dynamic>> channels;
  final FeedbackApiService? api;

  const FeedbackCampaignWizardScreen({
    super.key,
    this.existing,
    this.storeName = 'Cafe de Feasto',
    this.storeLogoUrl = '',
    this.currencySymbol = '₹',
    this.channels = const [],
    this.api,
  });

  @override
  State<FeedbackCampaignWizardScreen> createState() =>
      _FeedbackCampaignWizardScreenState();
}

class _FeedbackCampaignWizardScreenState
    extends State<FeedbackCampaignWizardScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  late FeedbackCampaignModel _draft;

  /// Internal sub-pages 0..4 mapped cleanly across the 4 visual stepper phases:
  /// 0 -> Design (Stepper 0)
  /// 1 -> Questions & Categories (Stepper 1)
  /// 2 -> Reward & Campaign Settings (Stepper 1)
  /// 3 -> When to Send & WhatsApp Header (Stepper 2)
  /// 4 -> Google Review & AI Settings (Stepper 3 -> opens Preview screen)
  int _page = 0;
  bool _isUploadingBanner = false;
  bool _isUploadingLogo = false;
  bool _isLookingUpGoogle = false;
  Timer? _googleDelay;
  int _searchVersion = 0;
  List<Map<String, dynamic>> _places = const [];
  String? _searchNote;
  bool _isSubmittingTemplate = false;
  String? _templateSyncNote;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _headlineCtrl;
  late final TextEditingController _rewardValueCtrl;
  late final TextEditingController _minSpendCtrl;
  late final TextEditingController _giftCtrl;
  late final TextEditingController _googleSearchCtrl;
  late final TextEditingController _googleUrlCtrl;
  late final TextEditingController _googleBonusValCtrl;

  static const _themeSwatches = [
    '#0A66FF',
    '#8B5CF6',
    '#22C55E',
    '#FB923C',
    '#F43F5E',
  ];
  static const _textSwatches = [
    '#0D172A',
    '#FFFFFF',
    '#156EF5',
    '#16A34A',
    '#E11D48',
  ];
  static const _allCategories = [
    'Service',
    'Food',
    'Ambience',
    'Cleanliness',
    'Value',
    'Other',
  ];
  static const _allDiscovery = [
    'Social Platform',
    'Internet Search',
    'Close Contacts',
    'News Publication',
    'Walking By',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.existing != null
        ? widget.existing!.clone()
        : FeedbackCampaignModel(
            logoUrl: widget.storeLogoUrl,
            businessSearchQuery: widget.storeName,
            campaignName: '${widget.storeName} Feedback',
            googleReviewEnabled: false,
            googleBonusEnabled: false,
          );
    if (_draft.logoUrl.trim().isEmpty) _draft.logoUrl = widget.storeLogoUrl;
    // Older versions generated this placeholder without contacting Google.
    final oldSlug = widget.storeName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (_draft.googleReviewUrl == 'https://g.page/r/$oldSlug/review') {
      _draft.googleReviewUrl = '';
      _draft.googleReviewVerified = false;
    }

    _nameCtrl = TextEditingController(text: _draft.campaignName);
    _headlineCtrl = TextEditingController(text: _draft.bannerHeadline);
    _rewardValueCtrl = TextEditingController(
      text: _draft.discountValue % 1 == 0
          ? _draft.discountValue.toStringAsFixed(0)
          : _draft.discountValue.toString(),
    );
    _minSpendCtrl = TextEditingController(
      text: _draft.minSpendAmount > 0
          ? _draft.minSpendAmount.toStringAsFixed(0)
          : '500',
    );
    _giftCtrl = TextEditingController(text: _draft.giftItemName);
    _googleSearchCtrl = TextEditingController(
      text: _draft.businessSearchQuery.isNotEmpty
          ? _draft.businessSearchQuery
          : widget.storeName,
    );
    _googleUrlCtrl = TextEditingController(text: _draft.googleReviewUrl);
    _googleBonusValCtrl = TextEditingController(
      text: _draft.googleBonusDiscountValue % 1 == 0
          ? _draft.googleBonusDiscountValue.toStringAsFixed(0)
          : _draft.googleBonusDiscountValue.toString(),
    );
  }

  @override
  void dispose() {
    _googleDelay?.cancel();
    _nameCtrl.dispose();
    _headlineCtrl.dispose();
    _rewardValueCtrl.dispose();
    _minSpendCtrl.dispose();
    _giftCtrl.dispose();
    _googleSearchCtrl.dispose();
    _googleUrlCtrl.dispose();
    _googleBonusValCtrl.dispose();
    super.dispose();
  }

  int get _stepperIndex {
    if (_page == 0) return 0; // Design
    if (_page == 1 || _page == 2) return 1; // Settings
    if (_page == 3) return 2; // Review (Schedule + Header)
    return 3; // Preview / Google & AI
  }

  void _syncDraftFromControllers() {
    _draft.campaignName = _nameCtrl.text.trim().isEmpty
        ? 'Dine-in Feedback'
        : _nameCtrl.text.trim();
    _draft.bannerHeadline = _headlineCtrl.text.trim().isEmpty
        ? 'Share Your Experience'
        : _headlineCtrl.text.trim();
    _draft.discountValue = double.tryParse(_rewardValueCtrl.text.trim()) ?? 0;
    _draft.minSpendAmount = double.tryParse(_minSpendCtrl.text.trim()) ?? 0;
    _draft.giftItemName = _giftCtrl.text.trim();
    _draft.businessSearchQuery = _googleSearchCtrl.text.trim();
    _draft.googleReviewUrl = _googleUrlCtrl.text.trim();
    _draft.googleBonusDiscountValue =
        double.tryParse(_googleBonusValCtrl.text.trim()) ?? 0;
  }

  Future<void> _pickAndUploadImage({required bool isBanner}) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() {
      if (isBanner) {
        _isUploadingBanner = true;
      } else {
        _isUploadingLogo = true;
      }
    });

    try {
      final bytes = await picked.readAsBytes();
      final url = await UploadService().uploadImageBytes(
        bytes,
        fileName: picked.name,
        folder: 'feedback',
      );
      if (!mounted) return;
      setState(() {
        if (isBanner) {
          if (url != null && url.isNotEmpty) _draft.bannerUrl = url;
          _isUploadingBanner = false;
        } else {
          if (url != null && url.isNotEmpty) _draft.logoUrl = url;
          _isUploadingLogo = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploadingBanner = false;
        _isUploadingLogo = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Image upload skipped: $e')),
      );
    }
  }

  void _clearSearch() {
    _googleDelay?.cancel();
    _searchVersion++;
    _places = const [];
    _searchNote = null;
    _isLookingUpGoogle = false;
  }

  void _searchChanged(String value) {
    setState(() {
      _clearSearch();
      if (_draft.googleReviewVerified) {
        _googleUrlCtrl.clear();
        _draft.googleReviewVerified = false;
      }
    });
    if (value.trim().length >= 3) {
      _googleDelay = Timer(const Duration(milliseconds: 550), _findGoogleLink);
    }
  }

  Future<void> _findGoogleLink() async {
    if (!mounted || _page != 4) return;
    final query = _googleSearchCtrl.text.trim();
    setState(() {
      _clearSearch();
      _isLookingUpGoogle = query.isNotEmpty;
      if (query.isEmpty) _searchNote = 'Enter a business name and city.';
    });
    if (query.isEmpty) return;
    final version = _searchVersion;
    try {
      final result = await _api.lookupGoogleReviewLink(query);
      if (!mounted || version != _searchVersion || _page != 4) return;
      final matches = result['places'];
      if (matches is! List) {
        _searchNote = 'This server does not support Google listings yet. Paste your review link below.';
        return;
      }
      _places = matches.whereType<Map<String, dynamic>>()
          .where((p) => p['name'] is String && p['reviewUrl'] is String)
          .take(5).toList();
      if (_places.isEmpty) {
        _searchNote = result['message']?.toString() ??
            'No match for "$query". Try adding the area or city.';
      }
    } catch (_) {
      if (mounted && version == _searchVersion) {
        _searchNote = 'Google search unavailable. Retry or paste your review link.';
      }
    } finally {
      if (mounted && version == _searchVersion) {
        setState(() => _isLookingUpGoogle = false);
      }
    }
  }

  void _selectPlace(Map<String, dynamic> place) {
    FocusScope.of(context).unfocus();
    setState(() {
      _clearSearch();
      _googleUrlCtrl.text = place['reviewUrl'] as String;
      _googleSearchCtrl.text = [place['name'], place['address']]
          .whereType<String>().where((v) => v.isNotEmpty).join(', ');
      _draft.googleReviewVerified = true;
      _syncDraftFromControllers();
    });
  }

  Future<void> _approveUtilityTemplateNow() async {
    setState(() {
      _isSubmittingTemplate = true;
      _templateSyncNote = null;
    });
    try {
      final res = await _api.submitUtilityTemplate(
        channelType: _draft.channelType,
      );
      final status = (res['status'] ?? 'PENDING').toString();
      if (!mounted) return;
      setState(() {
        _draft.templateStatus = status;
        _isSubmittingTemplate = false;
        _templateSyncNote =
            'UTILITY template status on ${_draft.headerName}: $status';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmittingTemplate = false;
        _templateSyncNote = 'Template submission queued: $e';
      });
    }
  }

  Future<void> _openAddQuestionDialog() async {
    final qCtrl = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: FeedbackTheme.cardTop,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: FeedbackTheme.cardBorder),
        ),
        title: const Text(
          'Add Feedback Question',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: FeedbackInputField(
          controller: qCtrl,
          hintText: 'e.g. Portion Size or Music Vibe',
          prefixIcon: Icons.help_outline_rounded,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = qCtrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(ctx, text);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: FeedbackTheme.cobalt,
              foregroundColor: Colors.white,
            ),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    qCtrl.dispose();
    if (added != null && added.isNotEmpty) {
      setState(() {
        _draft.questions.add(
          FeedbackQuestion(
            id: 'q_${DateTime.now().millisecondsSinceEpoch}',
            text: added,
            enabled: true,
            sortOrder: _draft.questions.length,
          ),
        );
      });
    }
  }

  Future<void> _openCustomColorDialog() async {
    const palette = [
      '#0A66FF',
      '#2563EB',
      '#7C3AED',
      '#DB2777',
      '#E11D48',
      '#EA580C',
      '#D97706',
      '#16A34A',
      '#0D9488',
      '#0284C7',
      '#334155',
      '#0F172A',
    ];
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: FeedbackTheme.cardTop,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: FeedbackTheme.cardBorder),
        ),
        title: const Text(
          'Pick Brand Theme Color',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: palette.map((hex) {
            final col =
                FeedbackCampaignModel.hexToColor(hex, FeedbackTheme.cobalt);
            final active = _draft.themeColorHex.toUpperCase() == hex;
            return GestureDetector(
              onTap: () => Navigator.pop(ctx, hex),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: col,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active ? FeedbackTheme.ink : Colors.white,
                    width: active ? 2.5 : 2,
                  ),
                  boxShadow: FeedbackTheme.controlShadows,
                ),
                child: active
                    ? const Icon(Icons.check_rounded,
                        color: Colors.white, size: 18)
                    : null,
              ),
            );
          }).toList(),
        ),
      ),
    );
    if (picked != null) {
      setState(() => _draft.themeColorHex = picked);
    }
  }

  Future<void> _openEditTermsDialog() async {
    final ctrl = TextEditingController(
      text: _draft.termsAndConditions.join('\n'),
    );
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: FeedbackTheme.cardTop,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: FeedbackTheme.cardBorder),
        ),
        title: const Text(
          'Terms & Conditions',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: FeedbackInputField(
          controller: ctrl,
          hintText: 'One term per line',
          maxLines: 4,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: FeedbackTheme.cobalt,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null) {
      final lines = updated
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (lines.isNotEmpty) {
        setState(() => _draft.termsAndConditions = lines);
      }
    }
  }

  Future<void> _next() async {
    _syncDraftFromControllers();
    if (_page == 0 && _draft.campaignName.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a campaign name')),
      );
      return;
    }
    if (_page < 4) {
      setState(() => _page += 1);
      return;
    }

    _clearSearch();
    final link = Uri.tryParse(_draft.googleReviewUrl);
    final validLink = link != null && link.scheme == 'https' &&
        link.userInfo.isEmpty && link.port == 443 &&
        switch (link.host) {
          'g.page' => link.path.endsWith('/review') && link.pathSegments.length >= 2,
          'maps.app.goo.gl' => link.path.length > 1,
          'search.google.com' => link.path == '/local/writereview' &&
              (link.queryParameters['placeid'] ?? '').isNotEmpty,
          'google.com' || 'www.google.com' || 'maps.google.com' =>
            link.path.startsWith('/maps/') || link.path == '/local/writereview',
          _ => false,
        };
    if (_draft.googleReviewUrl.isNotEmpty && !validLink) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid HTTPS Google review link.')),
      );
      return;
    }
    _draft.googleReviewEnabled = _draft.googleReviewUrl.isNotEmpty;
    if (!_draft.googleReviewEnabled && _draft.googleBonusEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a Google review link or turn off the Google bonus.')),
      );
      return;
    }
    final published = await Navigator.push<FeedbackCampaignModel>(
      context,
      MaterialPageRoute(
        builder: (_) => FeedbackPreviewScreen(
          campaign: _draft.clone(),
          storeName: widget.storeName,
          currencySymbol: widget.currencySymbol,
          api: _api,
        ),
      ),
    );
    if (published != null && mounted) {
      Navigator.pop(context, published);
    }
  }

  void _goBack() {
    if (_page > 0) {
      _syncDraftFromControllers();
      setState(() => _page -= 1);
    } else {
      Navigator.maybePop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FeedbackScaffold(
      header: Column(
        children: [
          FeedbackTopBar(
            title: 'Create Feedback',
            leadingIcon: Icons.reviews_outlined,
            onBack: _goBack,
          ),
          FeedbackWizardStepper(
            activeStep: _stepperIndex,
            onStepTap: (step) {
              _syncDraftFromControllers();
              setState(() {
                if (step == 0) _page = 0;
                if (step == 1) _page = 1;
                if (step == 2) _page = 3;
                if (step == 3) _page = 4;
              });
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: switch (_page) {
          0 => _buildDesignStep(),
          1 => _buildQuestionsAndCategoriesStep(),
          2 => _buildRewardsAndDiscoveryStep(),
          3 => _buildScheduleAndHeaderStep(),
          _ => _buildGoogleAndAiStep(),
        },
      ),
      footer: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          MediaQuery.paddingOf(context).bottom > 0
              ? MediaQuery.paddingOf(context).bottom + 6
              : 14,
        ),
        decoration: const BoxDecoration(
          color: Color(0xF5F4F8FD),
          border: Border(top: BorderSide(color: FeedbackTheme.cardBorder)),
        ),
        child: FeedbackPrimaryButton(
          label: _page == 4 ? 'Preview & Activate' : 'Next',
          icon: _page == 4 ? Icons.visibility_rounded : Icons.arrow_forward_rounded,
          trailingIcon: true,
          onTap: _isLookingUpGoogle ? null : _next,
        ),
      ),
    );
  }

  // --- Screen 2: Step 1 Campaign Design ---
  Widget _buildDesignStep() {
    return FeedbackCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Campaign Design',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: FeedbackTheme.ink,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Campaign Name *',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          FeedbackInputField(
            controller: _nameCtrl,
            hintText: '${widget.storeName} Feedback',
            prefixIcon: Icons.chat_bubble_outline_rounded,
          ),
          const SizedBox(height: 16),
          const Text(
            'Branding & Theme',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              // Logo Box matching Screen 2 Chef Crest + corner edit badge
              InkWell(
                onTap: () => _pickAndUploadImage(isBanner: false),
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 88,
                  height: 88,
                  child: Stack(
                    children: [
                      Center(
                        child: _isUploadingLogo
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : ChefCrestLogo(
                                logoUrl: _draft.logoUrl,
                                storeName: widget.storeName,
                                size: 84,
                              ),
                      ),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: FeedbackTheme.cardBorder),
                          ),
                          child: const Icon(
                            Icons.edit_rounded,
                            size: 12,
                            color: FeedbackTheme.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Culinary Burger Banner matching Screen 2 & Screen 7
              Expanded(
                child: InkWell(
                  onTap: () => _pickAndUploadImage(isBanner: true),
                  borderRadius: BorderRadius.circular(14),
                  child: _isUploadingBanner
                      ? Container(
                          height: 88,
                          decoration: BoxDecoration(
                            color: const Color(0xFF450A0A),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        )
                      : FeedbackShareExperienceBanner(
                          campaign: _draft.clone()
                            ..bannerHeadline = _headlineCtrl.text.trim().isNotEmpty
                                ? _headlineCtrl.text.trim()
                                : 'Share Your Experience',
                          storeName: widget.storeName,
                          height: 88,
                          showEditBadge: true,
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FeedbackInputField(
            controller: _headlineCtrl,
            hintText: 'Banner headline (Share Your Experience)',
            prefixIcon: Icons.title_rounded,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          const Text(
            'Theme Color',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ..._themeSwatches.map((hex) {
                final sel = _draft.themeColorHex.toUpperCase() == hex;
                final col =
                    FeedbackCampaignModel.hexToColor(hex, FeedbackTheme.cobalt);
                return GestureDetector(
                  onTap: () => setState(() => _draft.themeColorHex = hex),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: sel ? FeedbackTheme.ink : Colors.white,
                        width: sel ? 2.5 : 2,
                      ),
                      boxShadow: FeedbackTheme.controlShadows,
                    ),
                    child: sel
                        ? const Icon(Icons.check_rounded,
                            color: Colors.white, size: 18)
                        : null,
                  ),
                );
              }),
              FeedbackRainbowWheelSwatch(
                size: 34,
                selected: !_themeSwatches
                    .contains(_draft.themeColorHex.toUpperCase()),
                onTap: _openCustomColorDialog,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Text Color',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: _textSwatches.map((hex) {
              final sel = _draft.textColorHex.toUpperCase() == hex;
              final col =
                  FeedbackCampaignModel.hexToColor(hex, FeedbackTheme.ink);
              return GestureDetector(
                onTap: () => setState(() => _draft.textColorHex = hex),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: col,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: sel
                          ? FeedbackTheme.cobalt
                          : FeedbackTheme.cardBorder,
                      width: sel ? 2.5 : 1.5,
                    ),
                    boxShadow: FeedbackTheme.controlShadows,
                  ),
                  child: sel
                      ? Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: hex == '#FFFFFF'
                              ? FeedbackTheme.ink
                              : Colors.white,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const Text(
            'Review Style *',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _reviewStyleTile('stars', 'Stars'),
              const SizedBox(width: 8),
              _reviewStyleTile('emoji', 'Emoji'),
              const SizedBox(width: 8),
              _reviewStyleTile('rating_1_5', 'Rating (1-5)'),
              const SizedBox(width: 8),
              _reviewStyleTile('thumbs', 'Thumbs'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reviewStyleTile(String styleKey, String label) {
    final selected = _draft.reviewStyle == styleKey;
    Widget artBadge;
    if (styleKey == 'stars') {
      artBadge = const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 24);
    } else if (styleKey == 'emoji') {
      artBadge = const Icon(
        Icons.sentiment_satisfied_alt_rounded,
        color: Color(0xFFF59E0B),
        size: 24,
      );
    } else if (styleKey == 'rating_1_5') {
      artBadge = const Padding(
        padding: EdgeInsets.symmetric(vertical: 2),
        child: Text(
          '1-5',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: FeedbackTheme.cobalt,
            letterSpacing: -0.5,
          ),
        ),
      );
    } else {
      artBadge = const Icon(Icons.thumb_up_rounded, color: FeedbackTheme.cobalt, size: 22);
    }

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _draft.reviewStyle = styleKey),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? FeedbackTheme.cobaltSoft
                : FeedbackTheme.sunkenSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? FeedbackTheme.cobalt
                  : FeedbackTheme.cardBorder,
              width: selected ? 1.6 : 1.1,
            ),
          ),
          child: Column(
            children: [
              artBadge,
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? FeedbackTheme.cobalt : FeedbackTheme.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Screen 3: Step 2a Questions & Categories ---
  Widget _buildQuestionsAndCategoriesStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Select Feedback Questions',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _openAddQuestionDialog,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add Question'),
                    style: TextButton.styleFrom(
                      foregroundColor: FeedbackTheme.cobalt,
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _draft.questions.length,
                onReorderItem: (oldIndex, newIndex) {
                  setState(() {
                    final item = _draft.questions.removeAt(oldIndex);
                    _draft.questions.insert(newIndex, item);
                    for (int i = 0; i < _draft.questions.length; i++) {
                      _draft.questions[i].sortOrder = i;
                    }
                  });
                },
                itemBuilder: (context, idx) {
                  final q = _draft.questions[idx];
                  return Container(
                    key: ValueKey(q.id),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: FeedbackTheme.sunkenSurface,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: FeedbackTheme.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: q.enabled,
                          activeColor: FeedbackTheme.cobalt,
                          onChanged: (val) =>
                              setState(() => q.enabled = val == true),
                        ),
                        Expanded(
                          child: Text(
                            q.text,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.menu_rounded,
                          color: FeedbackTheme.inkMuted,
                          size: 18,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Feedback Categories',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.35,
                children: _allCategories.map((cat) {
                  final selected = _draft.categories.contains(cat);
                  return InkWell(
                    onTap: () => setState(() {
                      if (selected) {
                        _draft.categories.remove(cat);
                      } else if (!_draft.categories.contains(cat)) {
                        _draft.categories.add(cat);
                      }
                    }),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? FeedbackTheme.cobaltSoft
                            : FeedbackTheme.sunkenSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? FeedbackTheme.cobalt
                              : FeedbackTheme.cardBorder,
                          width: selected ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 16,
                            color: selected
                                ? FeedbackTheme.cobalt
                                : FeedbackTheme.inkMuted,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              cat,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? FeedbackTheme.cobalt
                                    : FeedbackTheme.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- Screen 4: Step 2b Reward & Campaign Settings ---
  Widget _buildRewardsAndDiscoveryStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Reward & Campaign Settings',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Select Reward Type',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: FeedbackTheme.inkSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _rewardTypeTile('percentage', 'Percentage'),
                  const SizedBox(width: 8),
                  _rewardTypeTile('flat_discount', 'Flat'),
                  const SizedBox(width: 8),
                  _rewardTypeTile('free_gift', 'Free Gift'),
                  const SizedBox(width: 8),
                  _rewardTypeTile('bogo', 'BOGO'),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _draft.rewardType == 'percentage'
                              ? 'Discount (%)'
                              : _draft.rewardType == 'flat_discount'
                                  ? 'Flat Discount (${widget.currencySymbol})'
                                  : _draft.rewardType == 'free_gift'
                                      ? 'Free Gift Name'
                                      : 'BOGO Discount (%)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (_draft.rewardType == 'free_gift')
                          FeedbackInputField(
                            controller: _giftCtrl,
                            hintText: 'e.g. Choco Lava Cake',
                            prefixIcon: Icons.cake_outlined,
                          )
                        else
                          FeedbackInputField(
                            controller: _rewardValueCtrl,
                            hintText: '10',
                            prefixText: _draft.rewardType == 'flat_discount'
                                ? widget.currencySymbol
                                : '%',
                            keyboardType: TextInputType.number,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Apply On',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: FeedbackTheme.sunkenSurface,
                            borderRadius: BorderRadius.circular(13),
                            border:
                                Border.all(color: FeedbackTheme.fieldBorder),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              isExpanded: true,
                              value: _draft.applyOn,
                              items: const [
                                DropdownMenuItem(
                                    value: 'whole_bill',
                                    child: Text('Whole Bill')),
                                DropdownMenuItem(
                                    value: 'chosen_categories',
                                    child: Text('Category')),
                                DropdownMenuItem(
                                    value: 'chosen_products',
                                    child: Text('Specific Item')),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _draft.applyOn = val);
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Checkbox(
                    value: _draft.minSpendEnabled,
                    activeColor: FeedbackTheme.cobalt,
                    onChanged: (v) =>
                        setState(() => _draft.minSpendEnabled = v == true),
                  ),
                  const Expanded(
                    child: Text(
                      'Set minimum spend for redemption',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (_draft.minSpendEnabled) ...[
                const SizedBox(height: 6),
                FeedbackInputField(
                  controller: _minSpendCtrl,
                  hintText: '500',
                  prefixText: widget.currencySymbol,
                  keyboardType: TextInputType.number,
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'Terms & Conditions',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: _openEditTermsDialog,
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: FeedbackTheme.sunkenSurface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: FeedbackTheme.cardBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: FeedbackTheme.cobaltSoft,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(
                          Icons.edit_note_rounded,
                          color: FeedbackTheme.cobalt,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _draft.termsAndConditions
                              .map(
                                (t) => Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    '• $t',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: FeedbackTheme.inkSecondary,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      const Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: FeedbackTheme.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Where did you discover us? *',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 10,
                childAspectRatio: 3.4,
                children: _allDiscovery.map((opt) {
                  final sel = _draft.discoveryOptions.contains(opt);
                  final (icon, color, _) = FeedbackOptionIconResolver
                      .resolveCategoryVisual(opt, isDiscovery: true);
                  return InkWell(
                    onTap: () {
                      setState(() {
                        if (sel) {
                          _draft.discoveryOptions.remove(opt);
                        } else if (!_draft.discoveryOptions.contains(opt)) {
                          _draft.discoveryOptions.add(opt);
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: sel
                            ? FeedbackTheme.cobaltSoft
                            : FeedbackTheme.sunkenSurface,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: sel
                              ? FeedbackTheme.cobaltBorder
                              : FeedbackTheme.cardBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 18, color: color),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              opt,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: sel
                                    ? FeedbackTheme.cobalt
                                    : FeedbackTheme.ink,
                              ),
                            ),
                          ),
                          if (sel)
                            const Icon(Icons.check_circle, size: 15, color: FeedbackTheme.cobalt),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rewardTypeTile(
    String typeKey,
    String label, {
    bool isGoogleBonus = false,
  }) {
    final selected = isGoogleBonus
        ? _draft.googleBonusRewardType == typeKey
        : _draft.rewardType == typeKey;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() {
          if (isGoogleBonus) {
            _draft.googleBonusRewardType = typeKey;
          } else {
            _draft.rewardType = typeKey;
          }
        }),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? FeedbackTheme.cobaltSoft
                : FeedbackTheme.sunkenSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? FeedbackTheme.cobalt
                  : FeedbackTheme.cardBorder,
              width: selected ? 1.6 : 1.1,
            ),
          ),
          child: Column(
            children: [
              FeedbackRewardArtBadge(rewardType: typeKey, size: 30),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? FeedbackTheme.cobalt : FeedbackTheme.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Screen 5: Step 3 Schedule & WhatsApp Header ---
  Widget _buildScheduleAndHeaderStep() {
    final hasConnectedOwn = widget.channels.any(
      (c) => c['id'] == 'business_whatsapp' && c['isConnected'] == true,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Who should receive feedback requests?',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              for (final (key, title, detail) in const [
                ('new', 'New customers', 'Once, after their first paid or completed order.'),
                ('returning', 'Returning customers', 'Once, after a repeat order.'),
                ('recurring', 'Recurring', 'After each order until they earn the offer.'),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(_draft.audience == key
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                      color: FeedbackTheme.cobalt),
                  title: Text(title),
                  subtitle: Text(detail),
                  onTap: () => setState(() => _draft.audience = key),
                ),
              const Text('One offer per phone number for this campaign.',
                  style: TextStyle(fontSize: 12, color: FeedbackTheme.inkSecondary)),
              const Divider(height: 24),
              const Text(
                'When to Send Feedback? *',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _timingChoiceCard(
                      mode: 'instant',
                      title: 'Instant',
                      subtitle: 'Send right after checkout.',
                      icon: Icons.bolt_rounded,
                      iconColor: FeedbackTheme.amber,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _timingChoiceCard(
                      mode: 'scheduled',
                      title: 'Scheduled',
                      subtitle: 'Send after a delay.',
                      icon: Icons.schedule_rounded,
                      iconColor: FeedbackTheme.cobalt,
                    ),
                  ),
                ],
              ),
              if (_draft.scheduleMode == 'scheduled') ...[
                const SizedBox(height: 14),
                const Text(
                  'Delay',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: FeedbackTheme.sunkenSurface,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: FeedbackTheme.fieldBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: [1, 2, 4, 6, 12, 24, 30]
                                    .contains(_draft.delayValue)
                                ? _draft.delayValue
                                : 1,
                            items: const [1, 2, 4, 6, 12, 24, 30]
                                .map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text('$v'),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _draft.delayValue = v);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: FeedbackTheme.sunkenSurface,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: FeedbackTheme.fieldBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: _draft.delayUnit,
                            items: const [
                              DropdownMenuItem(
                                  value: 'minutes', child: Text('Minutes')),
                              DropdownMenuItem(
                                  value: 'hours', child: Text('Hours')),
                              DropdownMenuItem(
                                  value: 'days', child: Text('Days')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _draft.delayUnit = v);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select WhatsApp Header *',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: FeedbackTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: FeedbackTheme.fieldBorder),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _draft.channelType,
                    items: [
                      const DropdownMenuItem(
                        value: 'softcode_shared',
                        child: Row(
                          children: [
                            WhatsAppLogoBadge(size: 20),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Apna POSS',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Verified',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: FeedbackTheme.emerald,
                              ),
                            ),
                            SizedBox(width: 3),
                            Icon(
                              Icons.check_circle_rounded,
                              color: FeedbackTheme.emerald,
                              size: 14,
                            ),
                          ],
                        ),
                      ),
                      if (hasConnectedOwn)
                        DropdownMenuItem(
                          value: 'business_whatsapp',
                          child: Row(
                            children: [
                              const Icon(Icons.storefront_rounded,
                                  color: FeedbackTheme.cobalt, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${widget.storeName} (Connected WABA)',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _draft.channelType = v;
                          _draft.headerName = v == 'softcode_shared'
                              ? 'Apna POSS'
                              : widget.storeName;
                        });
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: FeedbackTheme.cobaltSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: FeedbackTheme.cobaltBorder),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline_rounded,
                        color: FeedbackTheme.cobalt, size: 17),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Uses approved Meta UTILITY template mentioning reward & Google Review bonus amounts whenever customer billing settles.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: FeedbackTheme.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _isSubmittingTemplate ? null : _approveUtilityTemplateNow,
                      icon: _isSubmittingTemplate
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.verified_rounded, size: 16),
                      label: Text(
                        'Verify / Approve UTILITY Template (${_draft.templateStatus})',
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: FeedbackTheme.cobalt,
                        side: const BorderSide(color: FeedbackTheme.cobaltBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_templateSyncNote != null) ...[
                const SizedBox(height: 6),
                Text(
                  _templateSyncNote!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: FeedbackTheme.emerald,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _timingChoiceCard({
    required String mode,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
  }) {
    final selected = _draft.scheduleMode == mode;
    return InkWell(
      onTap: () => setState(() => _draft.scheduleMode = mode),
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? FeedbackTheme.cobaltSoft
              : FeedbackTheme.sunkenSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? FeedbackTheme.cobalt : FeedbackTheme.cardBorder,
            width: selected ? 1.6 : 1.1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                const Spacer(),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected
                      ? FeedbackTheme.cobalt
                      : FeedbackTheme.inkMuted,
                  size: 20,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: FeedbackTheme.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Screen 6: Step 4 Google Review & AI Settings ---
  Widget _buildGoogleAndAiStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedbackCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  GoogleGLogo(size: 19),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Google Review Settings',
                      style:
                          TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Enter your business / shop name *',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FeedbackInputField(
                      controller: _googleSearchCtrl,
                      onChanged: _searchChanged,
                      hintText: '${widget.storeName}, city or area',
                      prefixIcon: Icons.storefront_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _isLookingUpGoogle ? null : _findGoogleLink,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: FeedbackTheme.cobalt,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(86, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: _isLookingUpGoogle
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Find Link',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                ],
              ),
              if (_searchNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_searchNote!, style: const TextStyle(fontSize: 12)),
                ),
              if (_places.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Choose a location • Google Maps',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                for (final place in _places)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.location_on_outlined,
                        color: FeedbackTheme.cobalt),
                    title: Text(place['name'] as String),
                    subtitle: Text(place['address']?.toString() ?? ''),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _selectPlace(place),
                  ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Google Review Link',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              FeedbackInputField(
                controller: _googleUrlCtrl,
                hintText: 'Paste the review link for ${widget.storeName}',
                onChanged: (_) => setState(() {
                  _clearSearch();
                  _draft.googleReviewVerified = false;
                }),
                prefixIcon: Icons.link_rounded,
                suffix: Icon(
                  Icons.check_circle_rounded,
                  color: _draft.googleReviewVerified
                      ? FeedbackTheme.emerald
                      : FeedbackTheme.inkMuted,
                ),
              ),
            ],
          ),
        ),
        FeedbackCard(
          child: Column(
            children: [
              Row(
                children: [
                  const FeedbackSparkleAiBadge(size: 36),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Enable AI Features',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Use AI to analyze feedback & craft personalized replies.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: FeedbackTheme.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: _draft.enableAiFeatures,
                    activeTrackColor: FeedbackTheme.cobalt,
                    onChanged: (v) =>
                        setState(() => _draft.enableAiFeatures = v),
                  ),
                ],
              ),
              const Divider(height: 20, color: FeedbackTheme.divider),
              Row(
                children: [
                  const FeedbackGoldStarBadge(size: 36),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Google Review Bonus',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    value: _draft.googleBonusEnabled,
                    activeTrackColor: FeedbackTheme.cobalt,
                    onChanged: (v) =>
                        setState(() => _draft.googleBonusEnabled = v),
                  ),
                ],
              ),
              if (_draft.googleBonusEnabled) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _rewardTypeTile('percentage', 'Discount',
                        isGoogleBonus: true),
                    const SizedBox(width: 8),
                    _rewardTypeTile('flat_discount', 'Flat',
                        isGoogleBonus: true),
                    const SizedBox(width: 8),
                    _rewardTypeTile('free_gift', 'Gift', isGoogleBonus: true),
                    const SizedBox(width: 8),
                    _rewardTypeTile('bogo', 'BOGO', isGoogleBonus: true),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _draft.googleBonusRewardType == 'flat_discount'
                        ? 'Google Bonus Amount (${widget.currencySymbol}) *'
                        : 'Discount (%) *',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                FeedbackInputField(
                  controller: _googleBonusValCtrl,
                  hintText: '10',
                  prefixText:
                      _draft.googleBonusRewardType == 'flat_discount'
                          ? widget.currencySymbol
                          : '%',
                  keyboardType: TextInputType.number,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
