import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/onboarding/widgets/business_setup_completed_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildHarness({
    required Widget dialog,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: dialog,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'BusinessSetupCompletedDialog renders dynamic outlet fields, status, badges, and triggers callbacks',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData' && call.arguments is Map) {
          copiedText = (call.arguments as Map)['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final tappedTabs = <int>[];
      var launchCount = 0;

      await tester.pumpWidget(
        buildHarness(
          dialog: BusinessSetupCompletedDialog(
            businessId: 'biz_punjab_99',
            businessName: 'Punjab Grill',
            isActive: true,
            services: const ['Dine In', 'Takeaway'],
            tableCount: 14,
            billingSummary: 'GST 5%',
            upiId: 'punjab@okaxis',
            menuItemCount: 28,
            onNavigateToTab: tappedTabs.add,
            onLaunchPos: () => launchCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Core header & dynamic business identity
      expect(find.text('Business Setup'), findsOneWidget);
      expect(find.text('Completed!'), findsOneWidget);
      expect(
        find.textContaining('Apna POS.', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Business Name'), findsOneWidget);
      expect(find.text('Punjab Grill'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);

      // Dynamic outlet summary strip
      expect(
        find.text('Dine In · Takeaway  •  14 Tables  •  GST 5%  •  UPI Ready'),
        findsOneWidget,
      );

      // Dynamic What's Next? rows and badges
      expect(find.text("What's Next?"), findsOneWidget);
      expect(find.text('Open POS & Start Billing'), findsOneWidget);
      expect(find.text('Dine In'), findsOneWidget);
      expect(find.text('Add Menu / Products'), findsOneWidget);
      expect(find.text('28'), findsOneWidget);
      expect(find.text('Configure Printers & Settings'), findsOneWidget);
      expect(find.text('GST 5%'), findsOneWidget);
      expect(find.text('Create Your First Campaign'), findsOneWidget);

      // Copy Business ID writes to clipboard and displays SnackBar
      await tester.ensureVisible(find.text('Copy ID'));
      await tester.tap(find.text('Copy ID'));
      await tester.pump();
      expect(copiedText, 'biz_punjab_99');
      expect(find.text('Business ID copied: biz_punjab_99'), findsOneWidget);

      // Quick actions invoke MainLayout tab indices [1, 4, 11, 9]
      for (final label in [
        'Open POS & Start Billing',
        'Add Menu / Products',
        'Configure Printers & Settings',
        'Create Your First Campaign',
      ]) {
        final finder = find.text(label);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
      }
      expect(tappedTabs, [1, 4, 11, 9]);

      // Primary CTA launches Apna POS Terminal
      final launchFinder = find.text('Launch Apna POS Terminal');
      await tester.ensureVisible(launchFinder);
      await tester.tap(launchFinder);
      await tester.pump();
      expect(launchCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BusinessSetupCompletedDialog handles pending state, empty business name fallback, and hides optional badges',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildHarness(
          dialog: BusinessSetupCompletedDialog(
            businessId: '',
            businessName: '   ',
            isActive: false,
            services: const [],
            tableCount: 0,
            billingSummary: '',
            upiId: null,
            menuItemCount: 0,
            onNavigateToTab: (_) {},
            onLaunchPos: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Business'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Active'), findsNothing);
      expect(find.text('Copy ID'), findsNothing);
      expect(find.text('0'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BusinessSetupCompletedDialog renders without overflow on compact mobile and desktop viewports',
    (WidgetTester tester) async {
      for (final viewport in const [Size(360, 740), Size(1280, 800)]) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          buildHarness(
            dialog: BusinessSetupCompletedDialog(
              businessId: 'biz_layout_check_123456',
              businessName: 'Sri Annapurna Family Kitchen & Sweets',
              isActive: true,
              services: const ['Dine In', 'Takeaway', 'Delivery'],
              tableCount: 24,
              billingSummary: 'GST 5%',
              upiId: 'annapurna@upi',
              menuItemCount: 142,
              onNavigateToTab: (_) {},
              onLaunchPos: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'Unexpected exception on viewport $viewport',
        );
      }

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  test('MainLayout exposes optional initialTabIndex parameter', () {
    const layout = MainLayout(initialTabIndex: 4);
    expect(layout.initialTabIndex, 4);
  });
}
