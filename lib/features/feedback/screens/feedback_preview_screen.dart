import 'package:flutter/material.dart';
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
  int _tabIndex = 0; // 0 = WhatsApp, 1 = Web Form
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
          // Top Segmented Switch: WhatsApp | Web Form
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
                    iconWidget: const WhatsAppLogoBadge(size: 16),
                    selected: _tabIndex == 0,
                    onTap: () => setState(() => _tabIndex = 0),
                  ),
                  _segmentBtn(
                    label: 'Web Form',
                    iconWidget: Icon(
                      Icons.web_asset_rounded,
                      size: 16,
                      color:
                          _tabIndex == 1 ? Colors.white : FeedbackTheme.cobalt,
                    ),
                    selected: _tabIndex == 1,
                    onTap: () => setState(() => _tabIndex = 1),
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
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : CustomerFeedbackWebScreen(
                    previewCampaign: c,
                    previewStoreName: widget.storeName,
                    previewCurrency: widget.currencySymbol,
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconWidget,
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : FeedbackTheme.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
