import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/sound_service.dart';
import 'package:apna_pos/core/widgets/connection_status_badge.dart';
import 'package:apna_pos/core/widgets/glass_company_name_badge.dart';
import 'package:apna_pos/core/widgets/neumorphic_top_header.dart';
import 'package:apna_pos/core/widgets/pos_screen_top_header.dart';
import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/notifications/models/notification_model.dart';
import 'package:apna_pos/features/notifications/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;

  setUp(() async {
    SoundService.soundEnabled = false;
    SharedPreferences.setMockInitialValues({'apna_pos_wallet_balance': 1250.0});
    db = DatabaseService();
    await db.init();
    db.currentUser = UserModel(
      id: 'owner_01',
      name: 'Owner',
      email: 'owner@apnapos.com',
      phone: '9999999999',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_01',
      companyName: 'Punjab Grill',
    );
    db.restaurant = RestaurantModel(
      id: 'rest_01',
      name: 'Punjab Grill',
      companyName: 'Punjab Grill',
      tagline: 'North Indian Grill',
      phone: '9999999999',
      address: 'Main Road',
      cuisineType: 'North Indian',
      currencySymbol: '₹',
      taxRate: 5.0,
      billingType: 'GST',
    );
    await db.setWalletBalance(1250.0);
    NetworkService().isOnlineNotifier.value = true;
    await NotificationService().clearAll();
  });

  tearDown(() {
    NetworkService().dispose();
  });

  tearDownAll(() {
    NotificationService().dispose();
  });

  test('formatHeaderWalletAmount applies Indian comma grouping cleanly', () {
    expect(formatHeaderWalletAmount(0), '0');
    expect(formatHeaderWalletAmount(1250.0), '1,250');
    expect(formatHeaderWalletAmount(125000.0), '1,25,000');
    expect(formatHeaderWalletAmount(78.01), '78.01');
    expect(formatHeaderWalletAmount(142.5), '142.50');
  });

  testWidgets(
    'Option 5B PosScreenTopHeader omits hamburger and Online label, places dot before bordered company pill, and preserves wallet & bell interactions',
    (tester) async {
      bool logoTapped = false;
      bool notificationTapped = false;

      await tester.runAsync(() async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: NeumorphicHeaderColors.pageBackground,
              body: SafeArea(
                child: PosScreenTopHeader(
                  storeTitle: 'Punjab Grill',
                  onLogoTap: () => logoTapped = true,
                  onNotificationTap: () => notificationTapped = true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(NeumorphicTopHeaderCapsule), findsOneWidget);
        expect(find.byIcon(Icons.menu), findsNothing);
        expect(find.byIcon(Icons.menu_rounded), findsNothing);
        expect(find.textContaining('Online'), findsNothing);

        // Status dot sits inside the bordered company name pill to the left of Punjab Grill.
        final dotFinder = find.descendant(
          of: find.byType(GlassCompanyNameBadge),
          matching: find.byType(ConnectionStatusDot),
        );
        final titleFinder = find.text('Punjab Grill');
        expect(dotFinder, findsOneWidget);
        expect(titleFinder, findsOneWidget);
        expect(
          tester.getCenter(dotFinder).dx,
          lessThan(tester.getTopLeft(titleFinder).dx),
        );

        // Bordered company badge matches wallet pill full-pill curvature & border palette.
        final badgeDecoration = tester
            .widget<AnimatedContainer>(
              find.descendant(
                of: find.byType(GlassCompanyNameBadge),
                matching: find.byType(AnimatedContainer),
              ),
            )
            .decoration as BoxDecoration;
        expect(badgeDecoration.borderRadius, BorderRadius.circular(999));
        expect(
          (badgeDecoration.border as Border).top.color,
          NeumorphicHeaderColors.pillBorder,
        );

        // Wallet icon button hides balance until clicked, then displays balance on tap.
        expect(find.byTooltip('Khazana Wallet'), findsOneWidget);
        expect(find.text('1,250'), findsNothing);
        expect(find.text('\u20B9'), findsNothing);
        await db.setWalletBalance(2450.5);
        await tester.pump();
        expect(find.text('2,450.50'), findsNothing);

        // Bell renders 3D icon & reflects unread badge state when notification arrives.
        final bellBefore = tester.widget<NeumorphicBell3dIcon>(
          find.byType(NeumorphicBell3dIcon),
        );
        expect(bellBefore.hasNotification, isFalse);

        NotificationService().addLocalNotification(
          title: 'Order Ready',
          message: 'Table 4 order ready',
          type: NotificationType.system,
        );
        await tester.pump();

        final bellAfter = tester.widget<NeumorphicBell3dIcon>(
          find.byType(NeumorphicBell3dIcon),
        );
        expect(bellAfter.hasNotification, isTrue);

        // Interactions work cleanly without exception.
        await tester.tap(find.byType(InkWell).first);
        await tester.pump();
        expect(logoTapped, isTrue);

        await tester.tap(find.byType(NeumorphicNotificationBellButton));
        await tester.pump();
        expect(notificationTapped, isTrue);

        await tester.tap(find.byTooltip('Khazana Wallet'));
        await tester.pump();
        expect(find.textContaining('Khazana Wallet Balance:'), findsOneWidget);

        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets('NeumorphicTopHeaderCapsule fits cleanly without overflow across 360px, 412px, and 1280px widths', (tester) async {
    await tester.runAsync(() async {
      for (final size in const [
        Size(360, 800),
        Size(412, 915),
        Size(1280, 800),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              backgroundColor: NeumorphicHeaderColors.pageBackground,
              body: PosScreenTopHeader(storeTitle: 'Punjab Grill Royale Kitchen'),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  testWidgets('Open mobile sidebar covers full viewport with frosted scrim, renders Option 5B drawer bar, and closes cleanly', (tester) async {
    await tester.runAsync(() async {
      for (final size in const [Size(360, 800), Size(412, 900)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(const MaterialApp(home: MainLayout()));
        await tester.pump();
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();

        expect(find.byKey(const ValueKey('mobile_neumorphic_sidebar')), findsNothing);

        // Tap brand logo bezel in main header to open mobile drawer.
        await tester.tap(find.byType(InkWell).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final drawerFinder = find.byKey(const ValueKey('mobile_neumorphic_sidebar'));
        expect(drawerFinder, findsOneWidget);

        // Full-screen frosted BackdropFilter spans edge-to-edge without any header cutoff seam.
        final backdropRect = tester.getRect(
          find.byKey(const ValueKey('mobile_sidebar_frosted_scrim')),
        );
        expect(backdropRect.top, 0.0);
        expect(backdropRect.left, 0.0);
        expect(backdropRect.width, closeTo(size.width, 0.5));
        expect(backdropRect.height, closeTo(size.height, 0.5));

        // Drawer contains Option 5B store header capsule with status dot before company name and close button.
        expect(
          find.descendant(
            of: drawerFinder,
            matching: find.byType(NeumorphicHeaderTitlePill),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: drawerFinder,
            matching: find.text('Punjab Grill'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: drawerFinder,
            matching: find.byTooltip('Close menu'),
          ),
          findsOneWidget,
        );
        // Header badge remains unique while drawer is open.
        expect(find.byType(GlassCompanyNameBadge), findsOneWidget);

        // Close button dismisses drawer cleanly.
        await tester.tap(find.byTooltip('Close menu'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(drawerFinder, findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.binding.setSurfaceSize(null);
    });
  });
}
