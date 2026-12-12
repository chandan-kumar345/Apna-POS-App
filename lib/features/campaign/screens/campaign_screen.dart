import 'package:flutter/material.dart';
import '../../feedback/screens/feedback_hub_screen.dart';
import '../mobile/mobile_campaign_dashboard.dart';
import '../mobile/mobile_customers_screen.dart';

class CampaignScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final int initialTabIndex;

  const CampaignScreen({super.key, this.onBack, this.initialTabIndex = 0});

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late int _activeTab;
  late bool _customersActivated;
  late bool _feedbackActivated;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTabIndex;
    _customersActivated = _activeTab == 1;
    _feedbackActivated = _activeTab == 2;
  }

  @override
  void didUpdateWidget(CampaignScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      setState(() {
        _activeTab = widget.initialTabIndex;
        if (_activeTab == 1) _customersActivated = true;
        if (_activeTab == 2) _feedbackActivated = true;
      });
    }
  }

  void _openTab(int index) {
    setState(() {
      if (index == 1) _customersActivated = true;
      if (index == 2) _feedbackActivated = true;
      _activeTab = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final content = IndexedStack(
          index: _activeTab.clamp(0, 2),
          children: [
            MobileCampaignDashboard(
              onBack: widget.onBack,
              onNavigateToCustomers: () => _openTab(1),
              onNavigateToFeedback: () => _openTab(2),
            ),
            if (_customersActivated)
              MobileCustomersScreen(
                onBack: widget.onBack,
                showHeader: false,
                onNavigateToCampaigns: () => _openTab(0),
                onNavigateToFeedback: () => _openTab(2),
              )
            else
              const SizedBox.shrink(),
            if (_feedbackActivated)
              FeedbackHubScreen(
                showBottomNav: true,
                onHome: widget.onBack ??
                    () => Navigator.of(context).maybePop(),
                onCampaigns: () => _openTab(0),
                onCustomers: () => _openTab(1),
                onBack: () => _openTab(0),
              )
            else
              const SizedBox.shrink(),
          ],
        );

        if (constraints.maxWidth > 720) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: content,
            ),
          );
        }

        return content;
      },
    );
  }
}
