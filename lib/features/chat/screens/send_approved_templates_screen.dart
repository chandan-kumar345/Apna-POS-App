import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/database/database_service.dart';
import '../../../core/services/whatsapp_chat_service.dart';
import '../../../core/widgets/field_tap_focus_wrapper.dart';
import '../../../core/widgets/neumorphic_top_header.dart';

/// Full-featured, wrapped Light Porcelain Neumorphism screen for browsing,
/// configuring, previewing, and sending Meta-approved WhatsApp templates.
class SendApprovedTemplatesScreen extends StatefulWidget {
  final WhatsAppChatModel? chat;
  final String? customerPhone;
  final String? customerName;
  final String businessName;
  final List<WhatsAppChatModel> availableChats;
  final bool embedded;
  final bool autoLoad;
  final List<WhatsAppTemplateModel>? initialTemplates;
  final Function(WhatsAppMessageModel message)? onTemplateSent;
  final Function(
    String renderedText,
    WhatsAppTemplateModel template,
    List<String> parameters,
  )? onTemplateSelected;
  final Function(WhatsAppChatModel chat)? onStandaloneChatReady;

  const SendApprovedTemplatesScreen({
    super.key,
    this.chat,
    this.customerPhone,
    this.customerName,
    required this.businessName,
    this.availableChats = const [],
    this.embedded = false,
    this.autoLoad = true,
    this.initialTemplates,
    this.onTemplateSent,
    this.onTemplateSelected,
    this.onStandaloneChatReady,
  });

  static Future<void> show({
    required BuildContext context,
    required WhatsAppChatModel chat,
    required String businessName,
    required Function(WhatsAppMessageModel message) onTemplateSent,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SendApprovedTemplatesScreen(
          chat: chat,
          businessName: businessName,
          onTemplateSent: onTemplateSent,
        ),
      ),
    );
  }

  static Future<void> openStandalone({
    required BuildContext context,
    required String businessName,
    List<WhatsAppChatModel> availableChats = const [],
    Function(WhatsAppChatModel chat)? onChatReady,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SendApprovedTemplatesScreen(
          businessName: businessName,
          availableChats: availableChats,
          onStandaloneChatReady: onChatReady,
        ),
      ),
    );
  }

  static Future<void> pick({
    required BuildContext context,
    String? customerPhone,
    String? customerName,
    required String businessName,
    required Function(
      String renderedText,
      WhatsAppTemplateModel template,
      List<String> parameters,
    ) onSelected,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SendApprovedTemplatesScreen(
          customerPhone: customerPhone,
          customerName: customerName,
          businessName: businessName,
          onTemplateSelected: onSelected,
        ),
      ),
    );
  }

  @override
  State<SendApprovedTemplatesScreen> createState() =>
      _SendApprovedTemplatesScreenState();
}

class _SendApprovedTemplatesScreenState
    extends State<SendApprovedTemplatesScreen> {
  final WhatsAppChatService _chatService = WhatsAppChatService();
  final DatabaseService _db = DatabaseService();

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _recipientPhoneCtrl = TextEditingController();
  final TextEditingController _recipientNameCtrl = TextEditingController();
  final Map<String, TextEditingController> _paramControllers = {};

  StreamSubscription<List<WhatsAppTemplateModel>>? _templatesSub;

  List<WhatsAppTemplateModel> _templates = [];
  WhatsAppTemplateModel? _selectedTemplate;
  WhatsAppChatModel? _selectedStandaloneChat;

  String _searchQuery = '';
  String _selectedCategory = 'ALL'; // ALL | UTILITY | MARKETING | AUTH
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isSending = false;
  String? _errorMessage;

  bool get _isPickMode => widget.onTemplateSelected != null;
  bool get _isStandaloneMode =>
      widget.chat == null && widget.onTemplateSelected == null;

  @override
  void initState() {
    super.initState();
    _selectedStandaloneChat = widget.chat ??
        (widget.availableChats.isNotEmpty ? widget.availableChats.first : null);
    if (_selectedStandaloneChat != null) {
      _recipientPhoneCtrl.text = _selectedStandaloneChat!.customerPhone;
      _recipientNameCtrl.text = _selectedStandaloneChat!.customerName;
    } else {
      _recipientPhoneCtrl.text = widget.customerPhone ?? '';
      _recipientNameCtrl.text = widget.customerName ?? '';
    }

    final seeded = widget.initialTemplates ?? _chatService.cachedTemplates;
    if (seeded != null && seeded.isNotEmpty) {
      _applyTemplatesList(seeded);
      _isLoading = false;
    }

    _templatesSub = _chatService.onTemplatesUpdated.listen((updated) {
      if (!mounted) return;
      _applyTemplatesList(updated);
    });

    if (widget.autoLoad) {
      _loadTemplates(forceRefresh: false, showFullSpinner: seeded == null);
    } else {
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _templatesSub?.cancel();
    _searchCtrl.dispose();
    _recipientPhoneCtrl.dispose();
    _recipientNameCtrl.dispose();
    for (final c in _paramControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyTemplatesList(List<WhatsAppTemplateModel> rawList) {
    final valid = rawList
        .where((t) => t.name.toLowerCase() != 'hello_world')
        .toList();
    final effectiveList = valid.isNotEmpty ? valid : rawList;

    WhatsAppTemplateModel? nextSelected;
    if (_selectedTemplate != null) {
      nextSelected = effectiveList
          .where((t) => t.id == _selectedTemplate!.id || t.name == _selectedTemplate!.name)
          .firstOrNull;
    }
    nextSelected ??= effectiveList.isNotEmpty
        ? effectiveList.firstWhere(
            (t) =>
                t.name == 'customer_support_reopen' ||
                t.name == 'order_update_reconnect' ||
                t.name == 'ebill_receipt',
            orElse: () => effectiveList.first,
          )
        : null;

    final shouldReinit =
        nextSelected != null && nextSelected.name != _selectedTemplate?.name;
    setState(() {
      _templates = effectiveList;
      _isLoading = false;
      _isRefreshing = false;
      if (nextSelected != null) {
        _selectedTemplate = nextSelected;
        if (shouldReinit) {
          _initParamControllers(nextSelected);
        }
      }
    });
  }

  Future<void> _loadTemplates({
    bool forceRefresh = false,
    bool showFullSpinner = false,
  }) async {
    setState(() {
      if (showFullSpinner && _templates.isEmpty) {
        _isLoading = true;
      } else {
        _isRefreshing = true;
      }
      _errorMessage = null;
    });

    try {
      final list = await _chatService.getApprovedTemplates(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      _applyTemplatesList(list);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
        _errorMessage = 'Could not load Meta templates: $e';
      });
    }
  }

  void _selectTemplate(WhatsAppTemplateModel tmpl) {
    setState(() {
      _selectedTemplate = tmpl;
      _initParamControllers(tmpl);
    });
  }

  String _resolvedRecipientName() {
    if (_selectedStandaloneChat?.customerName.isNotEmpty == true) {
      return _selectedStandaloneChat!.customerName;
    }
    if (_recipientNameCtrl.text.trim().isNotEmpty) {
      return _recipientNameCtrl.text.trim();
    }
    if (widget.chat?.customerName.isNotEmpty == true) {
      return widget.chat!.customerName;
    }
    if (widget.customerName?.isNotEmpty == true) {
      return widget.customerName!;
    }
    return 'Valued Customer';
  }

  void _initParamControllers(WhatsAppTemplateModel tmpl) {
    for (final c in _paramControllers.values) {
      c.dispose();
    }
    _paramControllers.clear();

    final now = DateTime.now();
    final defaultDate = DateFormat('dd MMM yyyy').format(now);
    final invSuffix = now.millisecondsSinceEpoch.toString();
    final defaultInv =
        'INV-${invSuffix.length >= 6 ? invSuffix.substring(invSuffix.length - 6) : invSuffix}';
    final effectiveCustName = _resolvedRecipientName();
    final storeName =
        widget.businessName.isNotEmpty ? widget.businessName : 'Our Store';

    for (int i = 0; i < tmpl.parameters.length; i++) {
      final p = tmpl.parameters[i];
      final key = p.key.isNotEmpty ? p.key : (i + 1).toString();
      String defaultValue = '';

      if (tmpl.name == 'apna_pos_auth_otp') {
        defaultValue = p.example.isNotEmpty ? p.example : '123456';
      } else if (tmpl.name == 'order_update_reconnect') {
        defaultValue = i == 0 ? effectiveCustName : (i == 1 ? storeName : '');
      } else if (tmpl.name == 'special_discount_offer') {
        if (i == 0) defaultValue = effectiveCustName;
        if (i == 1) defaultValue = '20';
        if (i == 2) defaultValue = storeName;
        if (i == 3) defaultValue = 'SAVE20';
      } else if (tmpl.name == 'loyalty_cashback_earned') {
        if (i == 0) defaultValue = effectiveCustName;
        if (i == 1) defaultValue = '25';
        if (i == 2) defaultValue = storeName;
        if (i == 3) defaultValue = '30.85';
      } else if (tmpl.name == 'loyalty_cashback_redeemed') {
        if (i == 0) defaultValue = storeName;
        if (i == 1) defaultValue = '60';
        if (i == 2) defaultValue = '20';
        if (i == 3) defaultValue = '58.81';
      } else if (tmpl.name == 'ebill_receipt') {
        if (i == 0) defaultValue = effectiveCustName;
        if (i == 1) defaultValue = storeName;
        if (i == 2) defaultValue = defaultInv;
        if (i == 3) defaultValue = defaultDate;
        if (i == 4) defaultValue = '250.00';
        if (i == 5) defaultValue = 'Paid';
        if (i == 6) defaultValue = 'UPI';
      } else {
        if (p.example.isNotEmpty) {
          defaultValue = p.example;
        } else if (i == 0 &&
            effectiveCustName.isNotEmpty &&
            effectiveCustName != 'Valued Customer') {
          defaultValue = effectiveCustName;
        } else if (i == 1 && storeName.isNotEmpty) {
          defaultValue = storeName;
        }
      }

      final controller = TextEditingController(text: defaultValue);
      controller.addListener(() {
        if (mounted) setState(() {});
      });
      _paramControllers[key] = controller;
    }
  }

  String _renderPreviewBody(WhatsAppTemplateModel tmpl) {
    String text = tmpl.body;
    _paramControllers.forEach((key, controller) {
      final val =
          controller.text.trim().isNotEmpty ? controller.text.trim() : '{{$key}}';
      text = text.replaceAll('{{$key}}', val);
    });
    return text;
  }

  String _normalizedCategory(String raw) {
    final upper = raw.toUpperCase().trim();
    if (upper == 'AUTHENTICATION' || upper == 'AUTH' || upper == 'OTP') {
      return 'AUTH';
    }
    if (upper == 'MARKETING') return 'MARKETING';
    return 'UTILITY';
  }

  List<WhatsAppTemplateModel> get _filteredTemplates {
    final q = _searchQuery.trim().toLowerCase();
    return _templates.where((t) {
      if (_selectedCategory != 'ALL' &&
          _normalizedCategory(t.category) != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return t.name.toLowerCase().contains(q) ||
          t.body.toLowerCase().contains(q) ||
          t.category.toLowerCase().contains(q);
    }).toList();
  }

  void _syncSelectionAfterFilter() {
    final filtered = _filteredTemplates;
    if (filtered.isEmpty) return;
    final stillVisible = _selectedTemplate != null &&
        filtered.any((t) =>
            t.id == _selectedTemplate!.id || t.name == _selectedTemplate!.name);
    if (!stillVisible) {
      _selectedTemplate = filtered.first;
      _initParamControllers(filtered.first);
    }
  }

  Future<void> _sendOrSelectTemplate() async {
    if (_selectedTemplate == null || _isSending) return;

    final params = <String>[];
    for (int i = 0; i < _selectedTemplate!.parameters.length; i++) {
      final p = _selectedTemplate!.parameters[i];
      final key = p.key.isNotEmpty ? p.key : (i + 1).toString();
      final val = _paramControllers[key]?.text.trim() ?? '';
      params.add(
        val.isNotEmpty ? val : (p.example.isNotEmpty ? p.example : '-'),
      );
    }

    if (_isPickMode) {
      final rendered = _renderPreviewBody(_selectedTemplate!);
      widget.onTemplateSelected!(rendered, _selectedTemplate!, params);
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    try {
      WhatsAppChatModel? targetChat = widget.chat ?? _selectedStandaloneChat;

      if (targetChat == null) {
        final rawPhone = _recipientPhoneCtrl.text.trim();
        if (rawPhone.isEmpty) {
          setState(() {
            _isSending = false;
            _errorMessage =
                'Select a customer chat or enter a recipient WhatsApp number.';
          });
          return;
        }
        var digits = rawPhone.replaceAll(RegExp(r'\D'), '');
        if (digits.startsWith('0') && digits.length == 11) {
          digits = digits.substring(1);
        }
        final formattedPhone = digits.length == 10 ? '91$digits' : digits;
        final createdChat = await _chatService.startNewChat(
          customerPhone: formattedPhone,
          customerName: _recipientNameCtrl.text.trim(),
          initialMessage: _renderPreviewBody(_selectedTemplate!),
          templateName: _selectedTemplate!.name,
          languageCode: _selectedTemplate!.language,
          parameters: params,
        );
        if (!mounted) return;
        setState(() => _isSending = false);
        if (createdChat != null) {
          widget.onStandaloneChatReady?.call(createdChat);
          Navigator.of(context).pop();
        } else {
          setState(() {
            _errorMessage =
                'Template dispatch was not accepted by Meta. Please check connection.';
          });
        }
        return;
      }

      final sent = await _chatService.sendTemplateMessage(
        chatId: targetChat.id,
        templateName: _selectedTemplate!.name,
        languageCode: _selectedTemplate!.language,
        parameters: params,
      );

      if (!mounted) return;
      setState(() => _isSending = false);

      if (sent != null) {
        widget.onTemplateSent?.call(sent);
        if (widget.chat == null) {
          widget.onStandaloneChatReady?.call(targetChat);
        }
        Navigator.of(context).pop();
      } else {
        setState(() {
          _errorMessage =
              'Template dispatch was not accepted by Meta. Please check connection.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString().replaceAll('Exception:', '').trim();
      String userFriendlyMsg = raw;
      if (raw.toLowerCase().contains('appsecret_proof') ||
          raw.toLowerCase().contains('app secret')) {
        userFriendlyMsg =
            "Meta 'appsecret_proof' required: Provide your Meta App Secret under WhatsApp Connection Settings, or toggle OFF 'Require App Secret' in Meta Developer Console.";
      } else if (raw.toLowerCase().contains('too many messages') ||
          raw.toLowerCase().contains('short period') ||
          raw.contains('131056') ||
          raw.contains('131048')) {
        userFriendlyMsg =
            'Meta Rate Limit Hit (131056): Too many messages sent in a short period. Please wait 15-60 mins for Meta cooldown, or verify your business in Meta Business Suite.';
      }
      setState(() {
        _isSending = false;
        _errorMessage = userFriendlyMsg;
      });
    }
  }

  // --- Shared Light Porcelain Neumorphism Decorations ---

  BoxDecoration _raisedSurface({
    double radius = 20,
    bool highlighted = false,
  }) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: highlighted
            ? const [Color(0xFFECFDF5), Color(0xFFD9FBE8)]
            : const [
                NeumorphicHeaderColors.capsuleTop,
                NeumorphicHeaderColors.capsuleBottom,
              ],
      ),
      border: Border.all(
        color: highlighted ? const Color(0xFF10B981) : Colors.white,
        width: highlighted ? 1.5 : 1.3,
      ),
      boxShadow: [
        const BoxShadow(
          color: Colors.white,
          offset: Offset(-3, -3),
          blurRadius: 7,
        ),
        BoxShadow(
          color: highlighted
              ? const Color(0xFF10B981).withValues(alpha: 0.22)
              : NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.42),
          offset: const Offset(3, 5),
          blurRadius: 11,
        ),
      ],
    );
  }

  BoxDecoration _sunkenSurface({double radius = 14}) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFE3ECF7),
          Color(0xFFF3F8FE),
        ],
      ),
      border: Border.all(
        color: NeumorphicHeaderColors.pillBorder,
        width: 1.1,
      ),
      boxShadow: [
        BoxShadow(
          color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.28),
          offset: const Offset(1, 2),
          blurRadius: 4,
        ),
        const BoxShadow(
          color: Colors.white,
          offset: Offset(-1, -1),
          blurRadius: 3,
        ),
      ],
    );
  }

  Widget _buildCategoryBadge(String category) {
    final cat = _normalizedCategory(category);
    Color bg;
    Color border;
    Color text;
    IconData icon;
    String label;

    switch (cat) {
      case 'MARKETING':
        bg = const Color(0xFFFEF3C7);
        border = const Color(0xFFFDE68A);
        text = const Color(0xFFB45309);
        icon = Icons.campaign_rounded;
        label = 'MARKETING';
        break;
      case 'AUTH':
        bg = const Color(0xFFF3E8FF);
        border = const Color(0xFFE9D5FF);
        text = const Color(0xFF7E22CE);
        icon = Icons.lock_outline_rounded;
        label = 'AUTH';
        break;
      case 'UTILITY':
      default:
        bg = const Color(0xFFE0F2FE);
        border = const Color(0xFFBAE6FD);
        text = const Color(0xFF0369A1);
        icon = Icons.tune_rounded;
        label = 'UTILITY';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10.5, color: text),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: text,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      children: [
        _buildTopHeader(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxContentWidth =
                  constraints.maxWidth > 900 ? 860.0 : constraints.maxWidth;
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: maxContentWidth,
                  child: _isLoading
                      ? _buildNeumorphicSkeletonLoader()
                      : SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_errorMessage != null) ...[
                                _buildErrorBanner(_errorMessage!),
                                const SizedBox(height: 12),
                              ],
                              _build24HrPolicyCard(),
                              const SizedBox(height: 14),
                              if (_isStandaloneMode) ...[
                                _buildStandaloneRecipientCard(),
                                const SizedBox(height: 14),
                              ],
                              _buildSearchAndCategoryBar(),
                              const SizedBox(height: 14),
                              _buildSectionTitle(
                                'SELECT APPROVED TEMPLATE',
                                badge: '${_filteredTemplates.length}',
                              ),
                              const SizedBox(height: 10),
                              _buildWrappedTemplateGrid(),
                              if (_selectedTemplate != null &&
                                  _selectedTemplate!.parameters.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                _buildSectionTitle(
                                  'FILL TEMPLATE VARIABLES',
                                  badge: '${_selectedTemplate!.parameters.length}',
                                ),
                                const SizedBox(height: 10),
                                _buildWrappedParameterFields(_selectedTemplate!),
                              ],
                              if (_selectedTemplate != null) ...[
                                const SizedBox(height: 18),
                                _buildSectionTitle('MESSAGE PREVIEW (AS CUSTOMER SEES IT)'),
                                const SizedBox(height: 10),
                                _buildLivePreviewCard(_selectedTemplate!),
                              ],
                            ],
                          ),
                        ),
                ),
              );
            },
          ),
        ),
        _buildWrappedBottomActions(),
      ],
    );

    if (widget.embedded) {
      return Container(
        decoration: BoxDecoration(
          color: NeumorphicHeaderColors.pageBackground,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white, width: 1.4),
        ),
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: NeumorphicHeaderColors.pageBackground,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: content,
      ),
    );
  }

  Widget _buildTopHeader() {
    final recipient = _resolvedRecipientName();
    final subtitle = _isStandaloneMode
        ? 'Pick customer & send template'
        : (recipient.isNotEmpty ? 'Send to $recipient' : 'Meta Cloud Templates');

    return NeumorphicTopHeaderCapsule(
      onLogoTap: () => Navigator.of(context).pop(),
      leadingLogo: const Center(
        child: Icon(
          Icons.arrow_back_rounded,
          color: NeumorphicHeaderColors.navyText,
          size: 19,
        ),
      ),
      brandBadge: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Send Approved Templates',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: NeumorphicHeaderColors.navyText,
              letterSpacing: -0.2,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF059669),
            ),
          ),
        ],
      ),
      trailingActions: [
        if (_isRefreshing)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF059669),
              ),
            ),
          ),
        NeumorphicHeaderCircleButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Sync Approved Templates',
          onTap: () => _loadTemplates(forceRefresh: true),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF991B1B),
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _build24HrPolicyCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _raisedSurface(radius: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF10B981), Color(0xFF059669)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.verified_rounded, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Meta Approved Template Dispatch',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: NeumorphicHeaderColors.navyText,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1FAE5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF6EE7B7)),
                      ),
                      child: const Text(
                        '24h Window Bypass',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                const Text(
                  'Meta WhatsApp allows sending approved templates at any time, even outside the 24-hour service window. Once the customer replies, normal free-form messaging re-opens automatically.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF475569),
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandaloneRecipientCard() {
    final recentChats = widget.availableChats.take(8).toList();
    final savedCustomers = _db.customers.take(8).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _raisedSurface(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('RECIPIENT CUSTOMER'),
          const SizedBox(height: 10),
          if (recentChats.isNotEmpty || savedCustomers.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...recentChats.map((c) {
                  final isSelected = _selectedStandaloneChat?.id == c.id;
                  final label = c.displayName;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedStandaloneChat = c;
                        _recipientPhoneCtrl.text = c.customerPhone;
                        _recipientNameCtrl.text = c.customerName;
                        if (_selectedTemplate != null) {
                          _initParamControllers(_selectedTemplate!);
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: _raisedSurface(radius: 20, highlighted: isSelected),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.chat_bubble_rounded,
                            size: 13,
                            color: isSelected
                                ? const Color(0xFF059669)
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isSelected
                                    ? const Color(0xFF065F46)
                                    : NeumorphicHeaderColors.navyText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                ...savedCustomers
                    .where(
                      (cust) => !recentChats.any(
                        (c) => c.customerPhone.endsWith(
                          cust.phone.replaceAll(RegExp(r'\D'), ''),
                        ),
                      ),
                    )
                    .map((cust) {
                  final cleanPhone = cust.phone.replaceAll(RegExp(r'\D'), '');
                  final isSelected = _selectedStandaloneChat == null &&
                      _recipientPhoneCtrl.text.replaceAll(RegExp(r'\D'), '').endsWith(cleanPhone) &&
                      cleanPhone.isNotEmpty;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedStandaloneChat = null;
                        _recipientPhoneCtrl.text = cust.phone;
                        _recipientNameCtrl.text = cust.name;
                        if (_selectedTemplate != null) {
                          _initParamControllers(_selectedTemplate!);
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: _raisedSurface(radius: 20, highlighted: isSelected),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.person_outline_rounded, size: 13, color: Color(0xFF475569)),
                          const SizedBox(width: 5),
                          Text(
                            cust.name.isNotEmpty ? cust.name : cust.phone,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: NeumorphicHeaderColors.navyText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 500;
              final fieldWidth =
                  twoCol ? (constraints.maxWidth - 10) / 2 : constraints.maxWidth;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: fieldWidth,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                      decoration: _sunkenSurface(radius: 14),
                      child: TextField(
                        controller: _recipientPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) {
                          if (_selectedStandaloneChat != null) {
                            setState(() => _selectedStandaloneChat = null);
                          }
                        },
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: NeumorphicHeaderColors.navyText,
                        ),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.phone_rounded, size: 17, color: Color(0xFF059669)),
                          hintText: 'Customer WhatsApp (+91...)',
                          hintStyle: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: fieldWidth,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                      decoration: _sunkenSurface(radius: 14),
                      child: TextField(
                        controller: _recipientNameCtrl,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: NeumorphicHeaderColors.navyText,
                        ),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.badge_outlined, size: 17, color: Color(0xFF475569)),
                          hintText: 'Customer Name (Optional)',
                          hintStyle: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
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

  Widget _buildSearchAndCategoryBar() {
    int countFor(String cat) => cat == 'ALL'
        ? _templates.length
        : _templates.where((t) => _normalizedCategory(t.category) == cat).length;

    final categories = [
      ('ALL', 'All', Icons.apps_rounded),
      ('UTILITY', 'Utility', Icons.tune_rounded),
      ('MARKETING', 'Marketing', Icons.campaign_rounded),
      ('AUTH', 'Auth', Icons.lock_outline_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _raisedSurface(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldTapFocusWrapper(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: _sunkenSurface(radius: 16),
              child: Row(
                children: [
                  const Icon(Icons.search_rounded, size: 19, color: Color(0xFF475569)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() {
                        _searchQuery = v;
                        _syncSelectionAfterFilter();
                      }),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: NeumorphicHeaderColors.navyText,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Search approved templates...',
                        hintStyle: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  if (_searchQuery.isNotEmpty)
                    InkWell(
                      onTap: () {
                        _searchCtrl.clear();
                        setState(() {
                          _searchQuery = '';
                          _syncSelectionAfterFilter();
                        });
                      },
                      child: const Icon(Icons.clear_rounded, size: 17, color: Color(0xFF64748B)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: categories.map((entry) {
              final key = entry.$1;
              final label = entry.$2;
              final icon = entry.$3;
              final isSelected = _selectedCategory == key;
              final count = countFor(key);
              return InkWell(
                onTap: () => setState(() {
                  _selectedCategory = key;
                  _syncSelectionAfterFilter();
                }),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: _raisedSurface(radius: 20, highlighted: isSelected),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 14,
                        color: isSelected
                            ? const Color(0xFF047857)
                            : const Color(0xFF475569),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '$label ($count)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected
                              ? const Color(0xFF065F46)
                              : NeumorphicHeaderColors.navyText,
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
    );
  }

  Widget _buildSectionTitle(String title, {String? badge}) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF475569),
            letterSpacing: 0.7,
          ),
        ),
        if (badge != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFD1FAE5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF6EE7B7)),
            ),
            child: Text(
              badge,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF065F46),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWrappedTemplateGrid() {
    final list = _filteredTemplates;
    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: _raisedSurface(radius: 20),
        child: Column(
          children: [
            const Icon(Icons.widgets_outlined, size: 32, color: Color(0xFF64748B)),
            const SizedBox(height: 8),
            Text(
              _searchQuery.isNotEmpty
                  ? 'No templates match "$_searchQuery".'
                  : 'No approved templates found in your Meta Business Account.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCol = constraints.maxWidth >= 620;
        final itemWidth =
            twoCol ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: list.map((tmpl) {
            final isSelected = _selectedTemplate?.id == tmpl.id ||
                _selectedTemplate?.name == tmpl.name;
            return SizedBox(
              width: itemWidth,
              child: InkWell(
                onTap: () => _selectTemplate(tmpl),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.all(14),
                  decoration: _raisedSurface(radius: 20, highlighted: isSelected),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF00A884)
                                    : const Color(0xFF94A3B8),
                                width: isSelected ? 5.5 : 1.6,
                              ),
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            tmpl.name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: NeumorphicHeaderColors.navyText,
                            ),
                          ),
                          _buildCategoryBadge(tmpl.category),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFBFF2DE)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              tmpl.language.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: isSelected
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                          if (tmpl.parameters.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFBFDBFE)),
                              ),
                              child: Text(
                                '${tmpl.parameters.length} vars',
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1D4ED8),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (tmpl.body.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          tmpl.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF475569),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildWrappedParameterFields(WhatsAppTemplateModel tmpl) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _raisedSurface(radius: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoCol = constraints.maxWidth >= 520;
          final fieldWidth =
              twoCol ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;

          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: tmpl.parameters.asMap().entries.map((entry) {
              final idx = entry.key;
              final p = entry.value;
              final key = p.key.isNotEmpty ? p.key : (idx + 1).toString();
              final controller = _paramControllers[key];

              return SizedBox(
                width: fieldWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: NeumorphicHeaderColors.navyText,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: _sunkenSurface(radius: 12),
                      child: TextField(
                        controller: controller,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: NeumorphicHeaderColors.navyText,
                        ),
                        decoration: InputDecoration(
                          hintText: p.example.isNotEmpty ? p.example : 'Enter value',
                          hintStyle: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF94A3B8),
                          ),
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Widget _buildLivePreviewCard(WhatsAppTemplateModel tmpl) {
    final previewText = _renderPreviewBody(tmpl);
    final footerText = tmpl.footer.isNotEmpty
        ? tmpl.footer
        : (widget.businessName.isNotEmpty ? widget.businessName : 'APNA POS');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _raisedSurface(radius: 20, highlighted: true),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF25D366), Color(0xFF059669)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 17),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildCategoryBadge(tmpl.category),
                    Text(
                      tmpl.name,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: NeumorphicHeaderColors.navyText,
                      ),
                    ),
                  ],
                ),
                if (tmpl.header.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    tmpl.header,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: NeumorphicHeaderColors.navyText,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _buildFormattedPreview(tmpl, previewText),
                if (tmpl.buttons.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: tmpl.buttons.map((btn) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              btn.type == 'URL'
                                  ? Icons.open_in_new_rounded
                                  : Icons.reply_rounded,
                              size: 13,
                              color: const Color(0xFF059669),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              btn.text,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF047857),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  footerText,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF475569),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormattedPreview(WhatsAppTemplateModel tmpl, String text) {
    if (tmpl.name.contains('otp')) {
      final match = RegExp(r'[“"״]?(\d{4,8})[”"״]?').firstMatch(text);
      if (match != null) {
        final code = match.group(1)!;
        final parts = text.split(match.group(0)!);
        return RichText(
          text: TextSpan(
            style: const TextStyle(
              fontSize: 12.5,
              color: NeumorphicHeaderColors.navyText,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
            children: [
              if (parts.isNotEmpty) TextSpan(text: parts[0]),
              TextSpan(
                text: '“$code”',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF047857),
                  fontSize: 13,
                ),
              ),
              if (parts.length > 1) TextSpan(text: parts[1]),
            ],
          ),
        );
      }
    }

    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: NeumorphicHeaderColors.navyText,
        height: 1.4,
      ),
    );
  }

  Widget _buildWrappedBottomActions() {
    final safeBottom = MediaQuery.paddingOf(context).bottom > 10
        ? MediaQuery.paddingOf(context).bottom
        : 12.0;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, safeBottom),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            NeumorphicHeaderColors.capsuleTop,
            NeumorphicHeaderColors.capsuleBottom,
          ],
        ),
        border: const Border(top: BorderSide(color: Colors.white, width: 1.4)),
        boxShadow: [
          BoxShadow(
            color: NeumorphicHeaderColors.shadowDark.withValues(alpha: 0.35),
            offset: const Offset(0, -4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 340;
              final cancelBtn = InkWell(
                onTap: _isSending ? null : () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                  decoration: _raisedSurface(radius: 18),
                  alignment: Alignment.center,
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: NeumorphicHeaderColors.navyText,
                    ),
                  ),
                ),
              );

              final primaryBtn = InkWell(
                onTap: (_isSending || _selectedTemplate == null)
                    ? null
                    : _sendOrSelectTemplate,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF00A884), Color(0xFF059669)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x3D059669),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: _isSending
                      ? const Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.2,
                            ),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.near_me_rounded, size: 17, color: Colors.white),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _isPickMode
                                    ? 'Use Approved Template'
                                    : 'Send Approved Template',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              );

              if (narrow) {
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(width: constraints.maxWidth, child: primaryBtn),
                    SizedBox(width: constraints.maxWidth, child: cancelBtn),
                  ],
                );
              }

              return Row(
                children: [
                  cancelBtn,
                  const SizedBox(width: 12),
                  Expanded(child: primaryBtn),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNeumorphicSkeletonLoader() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: List.generate(4, (idx) {
        return Container(
          height: idx == 0 ? 74 : 88,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: _raisedSurface(radius: 20),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: _sunkenSurface(radius: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      height: 12,
                      width: 160,
                      decoration: _sunkenSurface(radius: 6),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 10,
                      width: double.infinity,
                      decoration: _sunkenSurface(radius: 6),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
