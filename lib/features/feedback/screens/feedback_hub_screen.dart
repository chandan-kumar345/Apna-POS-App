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

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() => _loading = true);
    }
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
      // Optimistically show the newly created/updated campaign immediately so
      // onboarding info cards disappear without any reload flicker.
      if (mounted) {
        final updatedList = [
          result,
          ..._overview.campaigns.where((c) => c.id != result.id),
        ];
        setState(() {
          _loading = false;
          _overview = FeedbackOverviewData(
            businessName: _overview.businessName,
            logoUrl: _overview.logoUrl,
            currencySymbol: _overview.currencySymbol,
            activeCampaign: result,
            campaigns: updatedList,
            channels: _overview.channels,
            kpis: _overview.kpis,
            totalResponses: _overview.totalResponses,
            positivePct: _overview.positivePct,
            utilityTemplateStatus: _overview.utilityTemplateStatus,
          );
        });
      }
      await _load(silent: true);
      if (!mounted) return;
      if (_overview.campaigns.isEmpty && _overview.activeCampaign == null) {
        setState(() {
          _overview = FeedbackOverviewData(
            businessName: _overview.businessName,
            logoUrl: _overview.logoUrl,
            currencySymbol: _overview.currencySymbol,
            activeCampaign: result,
            campaigns: [result],
            channels: _overview.channels,
            kpis: _overview.kpis,
            totalResponses: _overview.totalResponses,
            positivePct: _overview.positivePct,
            utilityTemplateStatus: _overview.utilityTemplateStatus,
          );
        });
      }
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

  Future<void> _deleteCampaign(FeedbackCampaignModel camp) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete feedback campaign?'),
        content: Text('Delete "${camp.campaignName}"? Existing feedback links for this campaign will stop working.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: FeedbackTheme.rose)),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _toggling) return;
    setState(() => _toggling = true);
    try {
      await _api.deleteCampaign(camp.id);
      if (mounted) await _load(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete campaign: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Future<void> _toggleActive(FeedbackCampaignModel camp, bool val) async {
    if (camp.id.isEmpty) return;
    setState(() => _toggling = true);
    try {
      await _api.toggleStatus(camp.id, val);
      await _load(silent: true);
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
    final createdCampaigns = _overview.campaigns.isNotEmpty
        ? _overview.campaigns
        : <FeedbackCampaignModel>[?active];
    final hasCreatedFeedback = !_loading && createdCampaigns.isNotEmpty;

    return FeedbackScaffold(
      header: const SizedBox.shrink(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            // Hero Banner Card matching Screen 1
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xFFF1EFFE),
                    Color(0xFFE4DFFE),
                    Color(0xFFD7D2FD),
                  ],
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
                            fontSize: 22,
                            height: 1.12,
                            fontWeight: FontWeight.w900,
                            color: FeedbackTheme.ink,
                            letterSpacing: -0.45,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Collect reviews, improve service & grow your business.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: FeedbackTheme.inkSecondary,
                            fontWeight: FontWeight.w500,
                            height: 1.32,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Image.asset(
                    'assets/images/feedback_hero_porcelain.png',
                    width: 122,
                    height: 122,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Image.asset(
                      'assets/images/feedback_hero_porcelain.jpg',
                      width: 102,
                      height: 102,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.assignment_turned_in_rounded,
                        size: 56,
                        color: FeedbackTheme.cobalt,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (hasCreatedFeedback) ...[
              for (final camp in createdCampaigns)
                FeedbackCard(
                  borderColor: camp.isActive
                      ? FeedbackTheme.cobaltBorder
                      : FeedbackTheme.cardBorder,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: FeedbackTheme.cobaltSoft,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              color: FeedbackTheme.cobalt,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  camp.campaignName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                  ),
                                ),
                                Text(
                                  '${camp.headerName} · ${camp.buildRewardSummaryText(currency: _overview.currencySymbol)}',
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
                            value: camp.isActive,
                            activeTrackColor: FeedbackTheme.cobalt,
                            onChanged: _toggling
                                ? null
                                : (val) => _toggleActive(camp, val),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openWizard(existing: camp),
                              icon: const Icon(Icons.edit_outlined, size: 15),
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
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
                                      campaign: camp.clone(),
                                      storeName: _overview.businessName,
                                      currencySymbol: _overview.currencySymbol,
                                      api: _api,
                                    ),
                                  ),
                                );
                              },
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                              icon: const Icon(
                                Icons.visibility_outlined,
                                size: 15,
                              ),
                              label: const Text('Preview'),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete ${camp.campaignName}',
                            onPressed: _toggling || camp.id.isEmpty
                                ? null
                                : () => _deleteCampaign(camp),
                            icon: const Icon(Icons.delete_outline_rounded, size: 21),
                            color: FeedbackTheme.rose,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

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
            ] else ...[
              // 4 Informational Text Cards (hidden automatically once feedback is created)
              _infoFeatureCard(
                leading: _hdCircleAsset(
                  'assets/images/feedback_icon_form.png',
                  fallbackIcon: Icons.home_outlined,
                  fallbackBg: FeedbackTheme.cobaltSoft,
                  fallbackColor: FeedbackTheme.cobalt,
                ),
                title: 'Customize Feedback Form',
                subtitle: 'Add logo, banner, theme & questions',
              ),
              _infoFeatureCard(
                leading: _hdCircleAsset(
                  'assets/images/feedback_icon_rewards.png',
                  fallbackIcon: Icons.card_giftcard_outlined,
                  fallbackBg: FeedbackTheme.amberSoft,
                  fallbackColor: FeedbackTheme.amber,
                ),
                title: 'Give Rewards',
                subtitle: 'Offer discount, gift or other rewards',
              ),
              _infoFeatureCard(
                leading: _hdCircleAsset(
                  'assets/images/feedback_icon_google.png',
                  fallbackIcon: Icons.star_rate_rounded,
                  fallbackBg: Colors.white,
                  fallbackColor: FeedbackTheme.cobalt,
                ),
                title: 'Get Google Reviews',
                subtitle: 'Guide customers to leave a Google review',
              ),
              _infoFeatureCard(
                leading: _hdCircleAsset(
                  'assets/images/feedback_icon_whatsapp.png',
                  fallbackIcon: Icons.chat_bubble_outline_rounded,
                  fallbackBg: FeedbackTheme.emeraldSoft,
                  fallbackColor: FeedbackTheme.emerald,
                ),
                title: 'Automate via WhatsApp',
                subtitle: 'Send feedback instantly or on schedule',
              ),
            ],

            const SizedBox(height: 6),
            FeedbackPrimaryButton(
              label: hasCreatedFeedback
                  ? '+ Create New Feedback Campaign'
                  : '+ Create Feedback Campaign',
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

  Widget _hdCircleAsset(
    String assetPath, {
    required IconData fallbackIcon,
    required Color fallbackBg,
    required Color fallbackColor,
  }) {
    return Image.asset(
      assetPath,
      width: 44,
      height: 44,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: fallbackBg,
          shape: BoxShape.circle,
        ),
        child: Icon(fallbackIcon, color: fallbackColor, size: 22),
      ),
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

  Widget _infoFeatureCard({
    required Widget leading,
    required String title,
    required String subtitle,
  }) {
    return FeedbackCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 13),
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
                    fontSize: 11.8,
                    color: FeedbackTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
