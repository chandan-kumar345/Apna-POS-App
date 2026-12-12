import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/navigation/storefront_route.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_dashboard.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_data.dart';
import 'package:apna_pos/features/feedback/models/feedback_models.dart';
import 'package:apna_pos/features/feedback/screens/customer_feedback_web_screen.dart';
import 'package:apna_pos/features/feedback/screens/feedback_campaign_wizard_screen.dart';
import 'package:apna_pos/features/feedback/screens/feedback_hub_screen.dart';
import 'package:apna_pos/features/feedback/screens/feedback_performance_screen.dart';
import 'package:apna_pos/features/feedback/screens/feedback_responses_screen.dart';
import 'package:apna_pos/features/feedback/screens/feedback_summary_screen.dart';
import 'package:apna_pos/features/feedback/services/feedback_api_service.dart';
import 'support/campaign_test_fonts.dart';

class _FakeFeedbackApiService extends FeedbackApiService {
  FeedbackCampaignModel campaign;
  int saveCalls = 0;
  int submitTemplateCalls = 0;
  int googleClaimCalls = 0;
  String lastSentimentRequested = 'all';

  _FakeFeedbackApiService({FeedbackCampaignModel? initialCampaign})
      : campaign = initialCampaign ??
            FeedbackCampaignModel(
              id: 'fb_camp_1',
              campaignName: 'Dine-in Feedback',
              isActive: true,
              rewardEnabled: true,
              rewardType: 'flat_discount',
              discountValue: 25,
              googleReviewEnabled: true,
              googleReviewUrl: 'https://g.page/r/PizzaDaDabha/review',
              googleReviewVerified: true,
              googleBonusEnabled: true,
              googleBonusRewardType: 'percentage',
              googleBonusDiscountValue: 10,
              headerName: 'Apna POSS',
              templateName: 'apna_pos_order_feedback_utility',
              templateStatus: 'APPROVED',
            );

  @override
  Future<FeedbackOverviewData> fetchOverview() async {
    return FeedbackOverviewData(
      businessName: 'Pizza Da Dabha',
      currencySymbol: '₹',
      activeCampaign: campaign,
      campaigns: [campaign],
      channels: const [
        {
          'id': 'softcode_shared',
          'name': 'Apna POSS (Verified Platform Header)',
          'isConnected': true,
        },
        {
          'id': 'business_whatsapp',
          'name': 'Pizza Da Dabha',
          'isConnected': true,
        },
      ],
      kpis: const FeedbackPerformanceData(
        sent: 1890,
        responses: 1472,
        responseRate: 77.9,
        rewardGiven: 7840,
      ),
      totalResponses: 1472,
      positivePct: 85.4,
      utilityTemplateStatus: 'APPROVED',
    );
  }

  @override
  Future<FeedbackCampaignModel> saveCampaign(FeedbackCampaignModel model) async {
    saveCalls += 1;
    campaign = model.clone()..id = model.id.isEmpty ? 'fb_camp_new' : model.id;
    return campaign;
  }

  @override
  Future<FeedbackCampaignModel> toggleStatus(String id, bool isActive) async {
    campaign.isActive = isActive;
    campaign.status = isActive ? 'active' : 'paused';
    return campaign;
  }

  @override
  Future<Map<String, dynamic>> submitUtilityTemplate({
    String channelType = 'softcode_shared',
  }) async {
    submitTemplateCalls += 1;
    return {
      'templateName': 'apna_pos_order_feedback_utility',
      'status': 'APPROVED',
      'channelType': channelType,
    };
  }

  @override
  Future<Map<String, dynamic>> lookupGoogleReviewLink(String query) async {
    return {
      'suggestedUrl': 'https://g.page/r/CafeDeFeasto/review',
      'verified': true,
    };
  }

  @override
  Future<FeedbackPerformanceData> fetchPerformance({
    String range = '7d',
    DateTime? from,
    DateTime? to,
  }) async {
    return const FeedbackPerformanceData(
      sent: 1890,
      responses: 1472,
      responseRate: 77.9,
      rewardGiven: 7840,
      trend: [
        FeedbackTrendPoint(date: '2026-12-06', responses: 112, sent: 150),
        FeedbackTrendPoint(date: '2026-12-07', responses: 168, sent: 210),
        FeedbackTrendPoint(date: '2026-12-12', responses: 368, sent: 420),
      ],
    );
  }

  @override
  Future<FeedbackSummaryData> fetchSummary({
    DateTime? from,
    DateTime? to,
  }) async {
    return const FeedbackSummaryData(
      totalResponses: 1472,
      positiveCount: 1256,
      neutralCount: 134,
      negativeCount: 82,
      positivePct: 85.4,
      neutralPct: 9.1,
      negativePct: 5.5,
      categoryRatings: [
        CategoryRatingSummary(name: 'Staff Assistance', averageRating: 4.7),
        CategoryRatingSummary(name: 'Overall Quality', averageRating: 4.6),
        CategoryRatingSummary(name: 'Hygiene Standards', averageRating: 4.8),
        CategoryRatingSummary(name: 'Worth the Price', averageRating: 4.5),
      ],
    );
  }

  @override
  Future<({List<FeedbackResponseModel> items, Map<String, int> counts})>
      fetchResponses({
    String sentiment = 'all',
    String search = '',
    int page = 1,
  }) async {
    lastSentimentRequested = sentiment;
    final all = [
      FeedbackResponseModel(
        id: 'resp_1',
        customerName: 'Rahul Sharma',
        orderNumber: 'ORD-5401',
        rating: 5.0,
        sentiment: 'Positive',
        comment: 'Great food and quick service! Loved the ambience.',
        categories: const ['Service', 'Food'],
        aiSuggestedReply: 'Thank you Rahul! Delighted to host you.',
        couponCode: 'FB-RAHUL25',
        createdAt: DateTime(2026, 12, 12, 14, 14),
      ),
      FeedbackResponseModel(
        id: 'resp_2',
        customerName: 'Priya Mehta',
        orderNumber: 'ORD-5402',
        rating: 3.0,
        sentiment: 'Neutral',
        comment: 'Food was good, but service can be faster.',
        categories: const ['Service'],
        aiSuggestedReply: 'Thank you Priya, we will speed up service!',
        couponCode: 'FB-PRIYA25',
        createdAt: DateTime(2026, 12, 11, 20, 27),
      ),
      FeedbackResponseModel(
        id: 'resp_3',
        customerName: 'Aman Verma',
        orderNumber: 'ORD-5403',
        rating: 1.5,
        sentiment: 'Negative',
        comment: 'Wait time was long and food was average.',
        categories: const ['Service'],
        aiSuggestedReply: 'We sincerely apologize for the wait, Aman.',
        couponCode: 'FB-AMAN25',
        createdAt: DateTime(2026, 12, 10, 18, 10),
      ),
    ];

    final filtered = sentiment == 'all'
        ? all
        : all
            .where((item) => item.sentiment.toLowerCase() == sentiment)
            .toList();

    return (
      items: filtered,
      counts: const {
        'all': 1472,
        'positive': 1256,
        'neutral': 134,
        'negative': 82,
      },
    );
  }

  @override
  Future<String> generateAiReply(String responseId) async =>
      'AI regenerated reply for $responseId';

  @override
  Future<void> sendReply(
    String responseId, {
    required String replyText,
    bool sendWhatsapp = false,
  }) async {}

  @override
  Future<String> fetchExportCsv() async =>
      'Customer,Rating,Sentiment\nRahul Sharma,5,Positive\n';

  @override
  Future<Map<String, dynamic>> fetchPublicForm(String token) async {
    return {
      'restaurantName': 'Pizza Da Dabha',
      'customerFirstName': 'ck hotel',
      'currencySymbol': '₹',
      'alreadySubmitted': false,
      'campaign': campaign.toJson(),
    };
  }

  @override
  Future<Map<String, dynamic>> submitPublicForm(
    String token, {
    required double rating,
    required String reviewStyle,
    required List<Map<String, dynamic>> questionResponses,
    required List<String> selectedCategories,
    required String discoverySource,
    required String comment,
  }) async {
    return {
      'rewardCoupon': {'couponCode': 'FB-WELCOME25'},
      'response': {
        'aiSuggestedReply':
            'Thank you ck hotel! We hope to serve you again soon.',
      },
    };
  }

  @override
  Future<Map<String, dynamic>> claimGoogleReviewBonus(String token) async {
    googleClaimCalls += 1;
    return {
      'bonusCoupon': {'couponCode': 'GR-BONUS10'},
    };
  }
}

class _StubMobileCampaignApi extends MobileCampaignApi {
  @override
  Future<CampaignJson> dashboard(
    String search,
    String status,
    int page,
  ) async =>
      const {
        'campaigns': <CampaignJson>[],
        'totalSent': 0,
        'readRate': 0,
      };

  @override
  Future<CampaignOptions> options() async => CampaignOptions(const {
        'businessName': 'Pizza Da Dabha',
        'channels': [
          {
            'id': 'business_whatsapp',
            'name': 'Pizza Da Dabha',
            'connected': true,
          },
        ],
        'products': <CampaignJson>[],
        'groups': <CampaignJson>[],
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadCampaignTestFonts);

  Future<void> pumpPhone(
    WidgetTester t,
    Widget child, {
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: child,
      ),
    );
    await t.pumpAndSettle();
  }

  test('Feedback reward summary combines feedback & Google review amounts', () {
    final model = FeedbackCampaignModel(
      rewardEnabled: true,
      rewardType: 'flat_discount',
      discountValue: 25,
      googleReviewEnabled: true,
      googleBonusEnabled: true,
      googleBonusRewardType: 'percentage',
      googleBonusDiscountValue: 10,
    );

    expect(
      model.buildRewardSummaryText(currency: '₹'),
      '₹25 off + 10% off Google Review Bonus',
    );
  });

  test('Public storefront route parses /feedback/<token> safely', () {
    expect(
      parseFeedbackRouteToken(
        Uri.parse('https://apnaposs.vercel.app/feedback/fb_abc123'),
        isWeb: true,
      ),
      'fb_abc123',
    );
    expect(
      parseFeedbackRouteToken(
        Uri.parse('https://apnaposs.vercel.app/?feedbackToken=fb_q99'),
        isWeb: true,
      ),
      'fb_q99',
    );
    expect(
      parseStorefrontRoute(
        Uri.parse('https://apnaposs.vercel.app/feedback/fb_abc123'),
        isWeb: true,
      ),
      isNull,
    );
  });

  testWidgets('FeedbackHubScreen renders hero, capability cards & Feedback nav',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(t, FeedbackHubScreen(api: api, showBottomNav: true));

    expect(find.text('Customer\nFeedback'), findsOneWidget);
    expect(find.text('Customize Feedback Form'), findsOneWidget);
    expect(find.text('Give Rewards'), findsOneWidget);
    expect(find.text('Get Google Reviews'), findsOneWidget);
    expect(find.text('Automate via WhatsApp'), findsOneWidget);
    expect(find.text('Dine-in Feedback'), findsOneWidget);
    expect(find.text('Feedback'), findsOneWidget);
    expect(find.text('More'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'FeedbackCampaignWizardScreen steps through all screens to WhatsApp UTILITY preview & saves',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(
      t,
      FeedbackCampaignWizardScreen(
        api: api,
        existing: api.campaign.clone(),
        storeName: 'Pizza Da Dabha',
        channels: const [
          {
            'id': 'softcode_shared',
            'name': 'Apna POSS',
            'isConnected': true,
          },
          {
            'id': 'business_whatsapp',
            'name': 'Pizza Da Dabha',
            'isConnected': true,
          },
        ],
      ),
    );

    // Stage 1: Campaign Design
    expect(find.text('Campaign Design'), findsOneWidget);
    await t.tap(find.text('Next').last);
    await t.pumpAndSettle();

    // Stage 2: Questions & Categories
    expect(find.text('Select Feedback Questions'), findsOneWidget);
    await t.tap(find.text('Next').last);
    await t.pumpAndSettle();

    // Stage 3: Reward & Rules
    expect(find.text('Reward & Campaign Settings'), findsOneWidget);
    await t.tap(find.text('Next').last);
    await t.pumpAndSettle();

    // Stage 4: Schedule & WhatsApp Header
    expect(find.text('When to Send Feedback? *'), findsOneWidget);
    expect(find.textContaining('Apna POSS'), findsWidgets);
    await t.tap(find.text('Next').last);
    await t.pumpAndSettle();

    // Stage 5: Google Review & AI Settings
    expect(find.text('Google Review Settings'), findsOneWidget);
    expect(find.text('Enable AI Features'), findsOneWidget);
    await t.tap(find.text('Preview & Activate').last);
    await t.pumpAndSettle();

    // Screen 7: Feedback Preview -> WhatsApp UTILITY template
    expect(find.text('Feedback Preview'), findsOneWidget);
    expect(find.text('Share Feedback'), findsOneWidget);
    expect(
      find.textContaining('₹25 off + 10% off Google Review Bonus'),
      findsWidgets,
    );

    // Toggle to Web Form preview
    await t.tap(find.text('Web Form'));
    await t.pumpAndSettle();
    expect(find.text('Rate Key Highlights'), findsOneWidget);

    // Switch back and Save & Activate Feedback
    await t.tap(find.text('WhatsApp'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save & Activate Feedback'));
    await t.pumpAndSettle();

    expect(api.saveCalls, 1);
    expect(api.submitTemplateCalls, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('FeedbackPerformanceScreen displays KPI cards & Feedback Trend',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(t, FeedbackPerformanceScreen(api: api));

    expect(find.text('Feedback Performance'), findsOneWidget);
    expect(find.text('1,890'), findsOneWidget);
    expect(find.text('1,472'), findsOneWidget);
    expect(find.text('77.9%'), findsOneWidget);
    expect(find.text('₹7,840'), findsOneWidget);
    expect(find.text('Feedback Trend'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('FeedbackSummaryScreen shows sentiment donut & category ratings',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(t, FeedbackSummaryScreen(api: api));

    expect(find.text('Feedback Summary'), findsOneWidget);
    expect(find.text('85.4%'), findsOneWidget);
    expect(find.text('9.1%'), findsOneWidget);
    expect(find.text('5.5%'), findsOneWidget);
    expect(find.text('Category Wise Rating'), findsOneWidget);
    expect(find.text('Staff Assistance'), findsOneWidget);
    expect(find.text('Export Report'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('FeedbackResponsesScreen filters sentiments & renders coupons',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(t, FeedbackResponsesScreen(api: api));

    expect(find.text('All (1,472)'), findsOneWidget);
    expect(find.text('Rahul Sharma'), findsOneWidget);
    expect(find.text('FB-RAHUL25'), findsOneWidget);

    await t.ensureVisible(find.text('Negative (82)'));
    await t.tap(find.text('Negative (82)'));
    await t.pumpAndSettle();

    expect(api.lastSentimentRequested, 'negative');
    expect(find.text('Aman Verma'), findsOneWidget);
    expect(find.text('Rahul Sharma'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'CustomerFeedbackWebScreen submits rating & claims Google Review Bonus',
      (t) async {
    final api = _FakeFeedbackApiService();
    await pumpPhone(
      t,
      CustomerFeedbackWebScreen(token: 'fb_test_token', api: api),
    );

    expect(find.text('Pizza Da Dabha'), findsNWidgets(2));
    expect(
      find.text('Hi ck hotel, how was your experience?'),
      findsOneWidget,
    );

    await t.ensureVisible(find.text('Submit Feedback & Claim Reward'));
    await t.tap(find.text('Submit Feedback & Claim Reward'));
    await t.pumpAndSettle();

    expect(find.text('FB-WELCOME25'), findsOneWidget);
    expect(find.text('Thank You, ck hotel!'), findsOneWidget);

    await t.ensureVisible(find.text('Review on Google & Claim Bonus'));
    await t.tap(find.text('Review on Google & Claim Bonus'));
    await t.pumpAndSettle();

    expect(api.googleClaimCalls, 1);
    expect(find.text('Bonus Unlocked: GR-BONUS10'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'MobileCampaignDashboard bottom nav shows Feedback instead of More',
      (t) async {
    var tappedFeedback = false;
    await pumpPhone(
      t,
      MobileCampaignDashboard(
        api: _StubMobileCampaignApi(),
        onNavigateToFeedback: () => tappedFeedback = true,
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Campaigns'), findsWidgets);
    expect(find.text('Customers'), findsOneWidget);
    expect(find.text('Feedback'), findsOneWidget);
    expect(find.text('More'), findsNothing);

    await t.tap(find.text('Feedback'));
    await t.pumpAndSettle();
    expect(tappedFeedback, isTrue);
    expect(t.takeException(), isNull);
  });
}
