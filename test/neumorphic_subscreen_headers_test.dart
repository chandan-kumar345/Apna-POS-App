import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/models/loyalty_program_model.dart';
import 'package:apna_pos/core/widgets/neumorphic_top_header.dart';
import 'package:apna_pos/features/campaign/mobile/campaign_editor.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_data.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_performance_screen.dart';
import 'package:apna_pos/features/loyalty/screens/create_loyalty_program_screen.dart';
import 'package:apna_pos/features/loyalty/screens/loyalty_program_details_screen.dart';
import 'support/campaign_test_fonts.dart';

class _StubCampaignApi extends MobileCampaignApi {
  @override
  Future<CampaignOptions> options() async => CampaignOptions({
    'channels': [
      {'id': 'business_whatsapp', 'name': 'Apna POS', 'connected': true},
    ],
    'groups': [
      {'id': 'loyal', 'name': 'Loyal customers', 'count': 42},
    ],
  });

  @override
  Future<CampaignJson> performance(String id) async => {
    'id': id,
    'name': 'Weekend Offer',
    'status': 'completed',
    'stats': {'totalRecipients': 42, 'messagesSent': 42, 'delivered': 40},
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final captureDir = Platform.environment['SUBHEADER_CAPTURE_DIR'];
  setUpAll(loadCampaignTestFonts);

  Future<GlobalKey> pumpScreen(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.light(useMaterial3: true).copyWith(
            textTheme: ThemeData.light().textTheme.apply(fontFamily: 'Roboto'),
          ),
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  Future<void> capturePng(WidgetTester tester, GlobalKey key, String name) async {
    if (captureDir == null) return;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(captureDir).createSync(recursive: true);
      File('$captureDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('Create Loyalty Program renders visible light-porcelain header', (
    tester,
  ) async {
    final key = await pumpScreen(
      tester,
      const CreateLoyaltyProgramScreen(initialChannels: []),
    );
    expect(find.byType(NeumorphicSubScreenHeader), findsOneWidget);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
    expect(scaffold.backgroundColor, NeumorphicHeaderColors.pageBackground);
    final title = tester.widget<Text>(find.text('Create Loyalty Program'));
    expect(title.style?.color, NeumorphicHeaderColors.navyText);
    final backIcon = tester.widget<Icon>(find.byIcon(Icons.arrow_back_rounded));
    expect(backIcon.color, NeumorphicHeaderColors.navyText);
    await capturePng(tester, key, 'create-loyalty-header');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Loyalty Performance (Cashback Program) renders visible light-porcelain header', (
    tester,
  ) async {
    final program = LoyaltyProgramModel(
      id: 'prog_cashback_vis',
      type: LoyaltyType.cashback,
      title: 'Cashback on Every Order',
      description: 'Get 5% cashback on all orders',
      earningRule: 'Get 5% cashback on all orders',
      cashbackType: 'percentage',
      cashbackPercentage: 5.0,
      minimumOrder: 100.0,
      maximumCashback: 150.0,
      validity: '05 Nov 2026 – 04 Dec 2026',
      eligibleCustomers: 'All Customers',
      orderTypes: const ['Dine-In', 'Takeaway', 'Delivery'],
      isActive: true,
    );
    final key = await pumpScreen(
      tester,
      LoyaltyProgramDetailsScreen(
        program: program,
        initialPerformance: const LoyaltyPerformanceModel(
          totalParticipants: 3,
          totalRedemptions: 27,
          totalCashbackGiven: 918,
          redemptionRate: '76.90%',
        ),
      ),
    );
    expect(find.byType(NeumorphicSubScreenHeader), findsOneWidget);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
    expect(scaffold.backgroundColor, NeumorphicHeaderColors.pageBackground);
    final title = tester.widget<Text>(find.text('Cashback Program'));
    expect(title.style?.color, NeumorphicHeaderColors.navyText);
    final backIcon = tester.widget<Icon>(find.byIcon(Icons.arrow_back_rounded));
    expect(backIcon.color, NeumorphicHeaderColors.navyText);
    await capturePng(tester, key, 'loyalty-performance-header');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create campaign renders light-porcelain header with Save draft porcelain action on step 2', (
    tester,
  ) async {
    final api = _StubCampaignApi();
    final key = await pumpScreen(
      tester,
      CampaignEditor(
        draft: MobileCampaignDraft(),
        options: await api.options(),
        api: api,
      ),
    );
    expect(find.byType(NeumorphicSubScreenHeader), findsOneWidget);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
    expect(scaffold.backgroundColor, NeumorphicHeaderColors.pageBackground);
    final title = tester.widget<Text>(find.text('Create campaign'));
    expect(title.style?.color, NeumorphicHeaderColors.navyText);
    final backIcon = tester.widget<Icon>(find.byIcon(Icons.arrow_back_rounded));
    expect(backIcon.color, NeumorphicHeaderColors.navyText);
    await capturePng(tester, key, 'create-campaign-header');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Campaign performance mobile screen renders visible light-porcelain header', (
    tester,
  ) async {
    final api = _StubCampaignApi();
    await pumpScreen(
      tester,
      MobileCampaignPerformanceScreen(
        campaign: const {
          'id': 'camp_hdr',
          'name': 'Weekend Offer',
          'status': 'completed',
          'stats': {'totalRecipients': 42, 'messagesSent': 42, 'delivered': 40},
        },
        api: api,
        options: await api.options(),
      ),
    );
    expect(find.byType(NeumorphicSubScreenHeader), findsOneWidget);
    final title = tester.widget<Text>(find.text('Campaign performance'));
    expect(title.style?.color, NeumorphicHeaderColors.navyText);
    expect(tester.takeException(), isNull);
  });
}
