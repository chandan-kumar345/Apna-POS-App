import 'package:flutter/material.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';
import 'feedback_campaign_wizard_screen.dart';
import 'feedback_performance_screen.dart';
import 'feedback_preview_screen.dart';
import 'feedback_responses_screen.dart';
import 'feedback_summary_screen.dart';

class FeedbackHubScreen extends StatefulWidget {
  final FeedbackApiService? api;
  final bool showBottomNav;
  final VoidCallback? onHome;
  final VoidCallback? onCampaigns;
  final VoidCallback? onCustomers;
  final VoidCallback? onBack;

  const FeedbackHubScreen({
    super.key,
    this.api,
    this.showBottomNav = false,
    this.onHome,
    this.onCampaigns,
    this.onCustomers,
    this.onBack,
  });

  @override
  State<FeedbackHubScreen> createState() => _FeedbackHubScreenState();
}

class _FeedbackHubScreenState extends State<FeedbackHubScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  bool _loading = true;
  bool _toggling = false;
  FeedbackOverviewData _overview = const FeedbackOverviewData();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await _api.fetchOverview();
    if (!mounted) return;
    setState(() {
      _overview = res;
      _loading = false;
    });
  }

  Future<void> _openWizard({FeedbackCampaignModel? existing}) async {
    final result = await Navigator.push<FeedbackCampaignModel>(
      context,
      MaterialPageRoute(
        builder: (_) => FeedbackCampaignWizardScreen(
          existing: existing,
          storeName: _overview.businessName,
          storeLogoUrl: _overview.logoUrl,
          currencySymbol: _overview.currencySymbol,
          channels: _overview.channels,
          api: _api,
        ),
      ),
    );
    if (result != null) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.campaignName} is active and linked with Apna POSS UTILITY template!',
          ),
          backgroundColor: FeedbackTheme.emerald,
        ),
      );
    }
  }

  Future<void> _toggleActive(bool val) async {
    final camp = _overview.activeCampaign;
    if (camp == null || camp.id.isEmpty) return;
    setState(() => _toggling = true);
    try {
      await _api.toggleStatus(camp.id, val);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update status: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _overview.activeCampaign;

    return FeedbackScaffold(
      header: FeedbackTopBar(
        title: 'Create Feedback',
        leadingIcon: Icons.rate_review_outlined,
        onBack: widget.onBack ??
            widget.onCampaigns ??
            () => Navigator.maybePop(context),
        trailing: active != null
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: active.isActive
                      ? FeedbackTheme.emeraldSoft
                      : FeedbackTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: active.isActive
                        ? FeedbackTheme.emeraldBorder
                        : FeedbackTheme.cardBorder,
                  ),
                ),
                child: Text(
                  active.isActive ? 'Live' : 'Paused',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: active.isActive
                        ? FeedbackTheme.emerald
                        : FeedbackTheme.inkSecondary,
                  ),
                ),
              )
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            // Hero Banner Card matching Screen 1
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFEAF0FF), Color(0xFFDDE7FE)],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: FeedbackTheme.cardShadows,
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Customer\nFeedback',
                          style: TextStyle(
                            fontSize: 21,
                            height: 1.12,
                            fontWeight: FontWeight.w900,
                            color: FeedbackTheme.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Collect reviews, improve service & grow your business.',
                          style: TextStyle(
                            fontSize: 12,
                            color: FeedbackTheme.inkSecondary,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Image.asset(
                    'assets/images/feedback_hero_porcelain.png',
                    width: 112,
                    height: 112,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Image.asset(
                      'assets/images/feedback_hero_porcelain.jpg',
                      width: 102,
                      height: 102,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: FeedbackTheme.controlShadows,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(
                              Icons.assignment_turned_in_rounded,
                              color: FeedbackTheme.cobalt,
                              size: 40,
                            ),
                            SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 14),
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 14),
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 14),
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 14),
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 14),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (!_loading && active != null) ...[
              FeedbackCard(
                borderColor: active.isActive
                    ? FeedbackTheme.cobaltBorder
                    : FeedbackTheme.cardBorder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: FeedbackTheme.cobaltSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            color: FeedbackTheme.cobalt,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                active.campaignName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                ),
                              ),
                              Text(
                                '${active.headerName} · ${active.buildRewardSummaryText(currency: _overview.currencySymbol)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: FeedbackTheme.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: active.isActive,
                          activeTrackColor: FeedbackTheme.cobalt,
                          onChanged: _toggling ? null : _toggleActive,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _openWizard(existing: active),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('Edit Flow'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FeedbackPreviewScreen(
                                    campaign: active.clone(),
                                    storeName: _overview.businessName,
                                    currencySymbol: _overview.currencySymbol,
                                    api: _api,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.visibility_outlined, size: 15),
                            label: const Text('Preview'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],

            // Quick Analytics Navigation Bar (Performance, Summary, Responses)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  _quickNavPill(
                    label: 'Performance',
                    icon: Icons.bar_chart_rounded,
                    color: FeedbackTheme.cobalt,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FeedbackPerformanceScreen(
                          api: _api,
                          currencySymbol: _overview.currencySymbol,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _quickNavPill(
                    label: 'Summary',
                    icon: Icons.pie_chart_outline_rounded,
                    color: FeedbackTheme.emerald,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FeedbackSummaryScreen(api: _api),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _quickNavPill(
                    label: 'Responses',
                    icon: Icons.forum_outlined,
                    color: FeedbackTheme.violet,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FeedbackResponsesScreen(api: _api),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 4 Capability Feature Cards matching Screen 1 graphics
            _featureCard(
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: FeedbackTheme.cobaltSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: FeedbackTheme.cobalt,
                  size: 22,
                ),
              ),
              title: 'Customize Feedback Form',
              subtitle: 'Add logo, banner, theme & questions',
              onTap: () => _openWizard(existing: active),
            ),
            _featureCard(
              leading: const FeedbackRewardArtBadge(
                rewardType: 'free_gift',
                size: 42,
              ),
              title: 'Give Rewards',
              subtitle: 'Offer discount, gift or other rewards',
              onTap: () => _openWizard(existing: active),
            ),
            _featureCard(
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: FeedbackTheme.cardBorder),
                ),
                child: const Center(child: GoogleGLogo(size: 23)),
              ),
              title: 'Get Google Reviews',
              subtitle: 'Guide customers to leave a Google review',
              onTap: () => _openWizard(existing: active),
            ),
            _featureCard(
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: FeedbackTheme.emeraldSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(child: WhatsAppLogoBadge(size: 24)),
              ),
              title: 'Automate via WhatsApp',
              subtitle: 'Send feedback instantly or on schedule after billing',
              onTap: () => _openWizard(existing: active),
            ),

            const SizedBox(height: 6),
            FeedbackPrimaryButton(
              label: active == null
                  ? '+ Create Feedback Campaign'
                  : '+ Create New Feedback Campaign',
              onTap: () => _openWizard(),
            ),
          ],
        ),
      ),
      footer: widget.showBottomNav
          ? FeedbackBottomNavBar(
              activeIndex: 3,
              onHome: widget.onHome ?? () => Navigator.maybePop(context),
              onCampaigns:
                  widget.onCampaigns ?? () => Navigator.maybePop(context),
              onCustomers:
                  widget.onCustomers ?? () => Navigator.maybePop(context),
              onFeedback: _load,
            )
          : null,
    );
  }

  Widget _quickNavPill({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: FeedbackTheme.cardBorder),
            boxShadow: FeedbackTheme.controlShadows,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: FeedbackTheme.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _featureCard({
    required Widget leading,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: FeedbackCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: FeedbackTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: FeedbackTheme.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: FeedbackTheme.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}
