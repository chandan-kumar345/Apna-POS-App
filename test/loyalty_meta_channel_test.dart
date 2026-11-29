import 'support/campaign_test_fonts.dart';
import 'package:apna_pos/core/models/loyalty_program_model.dart';
import 'package:apna_pos/core/services/loyalty_service.dart';
import 'package:apna_pos/features/campaign/mobile/campaign_editor.dart';
import 'package:apna_pos/features/campaign/mobile/mobile_campaign_data.dart';
import 'package:apna_pos/features/loyalty/screens/create_loyalty_program_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingLoyaltyService extends Fake implements LoyaltyService {
  LoyaltyProgramModel? createdProgram;

  @override
  Future<bool> createLoyaltyProgram(LoyaltyProgramModel program) async {
    createdProgram = program;
    return true;
  }

  @override
  Future<bool> updateLoyaltyProgram(LoyaltyProgramModel program) async {
    createdProgram = program;
    return true;
  }
}

class _FakeMobileCampaignApi extends MobileCampaignApi {
  @override
  Future<CampaignJson> save(MobileCampaignDraft draft) async => {
        'mobileStudio': {'revision': draft.revision + 1},
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadCampaignTestFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'CampaignEditor shows Apna POSS Company WhatsApp API note when WhatsApp API is disconnected',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final options = CampaignOptions({
        'businessName': 'Punjab Grill',
        'channels': [
          {'id': 'business_whatsapp', 'name': 'Punjab Grill', 'connected': false},
          {'id': 'softcode_shared', 'name': 'Apna POSS', 'connected': true},
        ],
        'products': const [],
        'groups': const [],
      });
      final draft = MobileCampaignDraft()
        ..reward = 'percentage'
        ..amount = '10'
        ..coupon = 'SAVE10';

      await tester.pumpWidget(
        MaterialApp(
          home: CampaignEditor(
            draft: draft,
            options: options,
            api: _FakeMobileCampaignApi(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(draft.channel, 'softcode_shared');
      expect(
        find.text('WhatsApp · Apna POSS (Company WhatsApp API)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('company WhatsApp API (Apna POSS)'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CreateLoyaltyProgramScreen defaults to Apna POSS when disconnected and saves selected header',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeService = _RecordingLoyaltyService();
      const disconnectedChannels = [
        LoyaltyMetaChannelModel(
          id: 'business_whatsapp',
          channelType: 'business_whatsapp',
          channelId: 'primary',
          headerName: 'Punjab Grill',
          connected: false,
          isCompanyChannel: false,
        ),
        LoyaltyMetaChannelModel(
          id: 'softcode_shared',
          channelType: 'softcode_shared',
          channelId: 'apna_poss_company',
          headerName: 'Apna POSS',
          connected: true,
          isCompanyChannel: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: CreateLoyaltyProgramScreen(
            loyaltyService: fakeService,
            initialChannels: disconnectedChannels,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Advance Reward -> Rules -> Message -> Review -> Create
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Meta channel'), findsOneWidget);
      expect(
        find.text('WhatsApp · Apna POSS (Company WhatsApp API)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('loyalty messages will go with the Apna POSS header'),
        findsOneWidget,
      );

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Meta Channel'), findsOneWidget);

      await tester.tap(find.text('Create Program'));
      await tester.pumpAndSettle();

      expect(fakeService.createdProgram, isNotNull);
      expect(fakeService.createdProgram!.metaChannel, 'softcode_shared');
      expect(fakeService.createdProgram!.metaChannelType, 'softcode_shared');
      expect(fakeService.createdProgram!.metaChannelHeader, 'Apna POSS');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CreateLoyaltyProgramScreen lets connected user choose custom business header',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeService = _RecordingLoyaltyService();
      const connectedChannels = [
        LoyaltyMetaChannelModel(
          id: 'business_channel:hdr_1',
          channelType: 'business_whatsapp',
          channelId: 'hdr_1',
          headerName: 'Punjab Grill Main',
          phoneNumberId: '111222333',
          connected: true,
          isCompanyChannel: false,
        ),
        LoyaltyMetaChannelModel(
          id: 'business_channel:hdr_2',
          channelType: 'business_whatsapp',
          channelId: 'hdr_2',
          headerName: 'Punjab Grill Express',
          phoneNumberId: '444555666',
          connected: true,
          isCompanyChannel: false,
        ),
        LoyaltyMetaChannelModel(
          id: 'softcode_shared',
          channelType: 'softcode_shared',
          channelId: 'apna_poss_company',
          headerName: 'Apna POSS',
          connected: true,
          isCompanyChannel: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: CreateLoyaltyProgramScreen(
            loyaltyService: fakeService,
            initialChannels: connectedChannels,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Switch selected connected header from Main to Express
      await tester.tap(find.byKey(const ValueKey('loyalty_meta_channel_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WhatsApp · Punjab Grill Express').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Program'));
      await tester.pumpAndSettle();

      expect(fakeService.createdProgram, isNotNull);
      expect(fakeService.createdProgram!.metaChannel, 'business_channel:hdr_2');
      expect(fakeService.createdProgram!.metaChannelType, 'business_whatsapp');
      expect(
        fakeService.createdProgram!.metaChannelHeader,
        'Punjab Grill Express',
      );
      expect(fakeService.createdProgram!.metaPhoneNumberId, '444555666');
      expect(tester.takeException(), isNull);
    },
  );
}
