import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';
import 'customer_feedback_web_screen.dart';

class FeedbackPreviewScreen extends StatefulWidget {
  final FeedbackCampaignModel campaign;
  final String storeName;
  final String currencySymbol;
  final FeedbackApiService? api;
  final bool showPublishButton;

  const FeedbackPreviewScreen({
    super.key,
    required this.campaign,
    this.storeName = 'Pizza Da Dabha',
    this.currencySymbol = '₹',
    this.api,
    this.showPublishButton = true,
  });

  @override
  State<FeedbackPreviewScreen> createState() => _FeedbackPreviewScreenState();
}

class _FeedbackPreviewScreenState extends State<FeedbackPreviewScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  int _tabIndex = 0; // 0 = WhatsApp, 1 = Form Page, 2 = Reward Page
  bool _publishing = false;

  Future<void> _publishCampaign() async {
    setState(() => _publishing = true);
    try {
      final saved = await _api.saveCampaign(widget.campaign);
      if (saved.channelType == 'softcode_shared') {
        await _api
            .submitUtilityTemplate(channelType: saved.channelType)
            .catchError((_) => <String, dynamic>{});
      }
      if (!mounted) return;
      setState(() => _publishing = false);
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not activate campaign: $e'),
          backgroundColor: FeedbackTheme.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.campaign;
    final benefitText = c.buildRewardSummaryText(currency: widget.currencySymbol);

    return FeedbackScaffold(
      header: FeedbackTopBar(
        title: 'Feedback Preview',
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: FeedbackTheme.emeraldSoft,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: FeedbackTheme.emeraldBorder),
          ),
          child: const Text(
            'UTILITY Ready',
            style: TextStyle(
              color: FeedbackTheme.emerald,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Top Segmented Switch: WhatsApp | Form Page | Reward Page
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: FeedbackTheme.cardBorder),
                boxShadow: FeedbackTheme.controlShadows,
              ),
              child: Row(
                children: [
                  _segmentBtn(
                    label: 'WhatsApp',
                    iconWidget: const WhatsAppLogoBadge(size: 15),
                    selected: _tabIndex == 0,
                    onTap: () => setState(() => _tabIndex = 0),
                  ),
                  _segmentBtn(
                    label: 'Form Page',
                    iconWidget: Icon(
                      Icons.rate_review_outlined,
                      size: 15,
                      color:
                          _tabIndex == 1 ? Colors.white : FeedbackTheme.cobalt,
                    ),
                    selected: _tabIndex == 1,
                    onTap: () => setState(() => _tabIndex = 1),
                  ),
                  _segmentBtn(
                    label: 'Reward Page',
                    iconWidget: Icon(
                      Icons.card_giftcard_rounded,
                      size: 15,
                      color:
                          _tabIndex == 2 ? Colors.white : FeedbackTheme.cobalt,
                    ),
                    selected: _tabIndex == 2,
                    onTap: () => setState(() => _tabIndex = 2),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _tabIndex == 0
                ? SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        WhatsAppUtilityFeedbackPreview(
                          campaign: c,
                          storeName: widget.storeName,
                          customerName: 'Rahul',
                          currencySymbol: widget.currencySymbol,
                          onShareFeedbackTap: () =>
                              setState(() => _tabIndex = 1),
                        ),
                        const SizedBox(height: 14),
                        FeedbackCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.verified_user_rounded,
                                    color: FeedbackTheme.cobalt,
                                    size: 18,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Meta UTILITY Template Mapping',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: FeedbackTheme.ink,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Template: ${c.templateName} (${c.headerName})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FeedbackTheme.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Trigger: ${c.scheduleMode == 'instant' ? 'Immediately when customer completes billing' : '${c.delayValue} ${c.delayUnit} after billing completion'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FeedbackTheme.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Reward Mentioned ({{3}}): $benefitText',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FeedbackTheme.emerald,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              const Divider(height: 1, color: FeedbackTheme.divider),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'https://apnaposs.vercel.app/feedback/demo-feedback-token',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: FeedbackTheme.cobalt,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Copy Feedback Link',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    onPressed: () {
                                      Clipboard.setData(
                                        const ClipboardData(
                                          text:
                                              'https://apnaposs.vercel.app/feedback/demo-feedback-token',
                                        ),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Feedback web link copied!',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.copy_rounded,
                                      size: 16,
                                      color: FeedbackTheme.cobalt,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    onPressed: () {
                                      launchUrl(
                                        Uri.parse(
                                          'https://apnaposs.vercel.app/feedback/demo-feedback-token',
                                        ),
                                        mode: LaunchMode.externalApplication,
                                      ).catchError((_) => false);
                                    },
                                    icon: const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 15,
                                    ),
                                    label: const Text('Open Link'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: FeedbackTheme.cobalt,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      minimumSize: const Size(0, 30),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : CustomerFeedbackWebScreen(
                    key: ValueKey('web_preview_page_$_tabIndex'),
                    previewCampaign: c,
                    previewStoreName: widget.storeName,
                    previewCurrency: widget.currencySymbol,
                    initialPageIndex: _tabIndex == 2 ? 1 : 0,
                  ),
          ),
        ],
      ),
      footer: widget.showPublishButton
          ? Container(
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
                border: Border(
                  top: BorderSide(color: FeedbackTheme.cardBorder),
                ),
              ),
              child: FeedbackPrimaryButton(
                label: 'Save & Activate Feedback',
                icon: Icons.rocket_launch_rounded,
                loading: _publishing,
                onTap: _publishCampaign,
              ),
            )
          : null,
    );
  }

  Widget _segmentBtn({
    required String label,
    required Widget iconWidget,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 40,
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [
                      FeedbackTheme.cobaltStart,
                      FeedbackTheme.cobaltEnd,
                    ],
                  )
                : null,
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconWidget,
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : FeedbackTheme.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
