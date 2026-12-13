import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/printer_settings_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/core/utils/responsive_layout_helper.dart';
import 'package:apna_pos/core/widgets/neumorphic_top_header.dart';
import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/dashboard/widgets/desktop_pos_shell_widgets.dart';
import 'package:apna_pos/features/notifications/services/notification_service.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void seedTestDatabase() {
    final db = DatabaseService();
    db.stopAutoSync();
    SocketService().disconnect();
    NetworkService().dispose();

    db.currentUser = UserModel(
      id: 'owner_test_1',
      name: 'Chandan Y.',
      email: 'chandan@apnapos.test',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_pizza_47',
      companyName: 'Pizza 47',
      onboardingCompleted: true,
    );

    db.restaurant = RestaurantModel(
      id: 'rest_pizza_47',
      name: 'Pizza 47',
      companyName: 'Pizza 47',
      tagline: 'Fresh Wood-Fired Pizzas',
      phone: '9876543210',
      address: 'New Delhi',
      cuisineType: 'Italian',
      currencySymbol: '₹',
      taxRate: 5.0,
      isSubscribed: true,
      posViewMode: 'with_image',
      services: const ['Dine In', 'Takeaway', 'Delivery'],
      tableCount: 4,
    );

    db.categories = ['Signature Pizza', 'Classic Pizza'];
    db.menuItems = [
      MenuItemModel(
        id: 'pizza_1',
        name: 'Classic Cheese Pizza',
        category: 'Classic Pizza',
        price: 419.0,
        description: 'Loaded mozzarella & herb crust',
        stockQuantity: 25,
        isAvailable: true,
        itemType: 'veg',
        imageUrl: '',
      ),
      MenuItemModel(
        id: 'pizza_2',
        name: 'Chicken Tikka Pizza',
        category: 'Signature Pizza',
        price: 349.0,
        description: 'Smoky tandoori chicken toppings',
        stockQuantity: 18,
        isAvailable: true,
        itemType: 'non-veg',
        imageUrl: '',
      ),
    ];
    db.orders = [];
    db.tables = [];
  }

  Future<void> cleanUpShell(WidgetTester tester) async {
    ResponsiveLayoutHelper.debugIsWebOverride = null;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    SocketService().disconnect();
    NetworkService().dispose();
    PrinterSettingsService().stopBackgroundTimer();
    NotificationService().stopPollingForTests();
    await tester.pump(const Duration(seconds: 6));
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ResponsiveLayoutHelper.debugIsWebOverride = null;
    seedTestDatabase();
  });

  tearDown(() {
    ResponsiveLayoutHelper.debugIsWebOverride = null;
  });

  group('ResponsiveLayoutHelper Web/Desktop vs Android Platform Gating', () {
    testWidgets(
      'returns true on Desktop Windows (>=900px) and false when Android',
      (WidgetTester tester) async {
        bool? windowsResult;
        bool? webOnAndroidUaResult;
        bool? androidTabletResult;

        Future<void> probeWidth(
          double width,
          TargetPlatform platform, {
          bool? isWeb,
          required ValueSetter<bool> onValue,
        }) async {
          ResponsiveLayoutHelper.debugIsWebOverride = isWeb;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: platform),
              home: MediaQuery(
                data: MediaQueryData(size: Size(width, 820)),
                child: Builder(
                  builder: (context) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      onValue(ResponsiveLayoutHelper.isWebOrDesktop(context));
                    });
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          );
          await tester.pump();
        }

        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await probeWidth(1366, TargetPlatform.windows, isWeb: false, onValue: (v) => windowsResult = v);
          expect(windowsResult, isTrue);

          // Even if the browser user-agent reports Android, Website (`kIsWeb == true`)
          // on widescreen uses the Web/Desktop POS layout.
          debugDefaultTargetPlatformOverride = TargetPlatform.android;
          await probeWidth(1366, TargetPlatform.android, isWeb: true, onValue: (v) => webOnAndroidUaResult = v);
          expect(webOnAndroidUaResult, isTrue);

          // Native Android app (`kIsWeb == false`) on wide tablet MUST remain untouched.
          await probeWidth(1280, TargetPlatform.android, isWeb: false, onValue: (v) => androidTabletResult = v);
          expect(androidTabletResult, isFalse);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

  group('Website & Desktop Application POS Redesign', () {
    testWidgets(
      'Windows Desktop renders redesigned 3-panel POS shell and cart flow cleanly',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1366, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: MainLayout()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Top Bar with 3D branding, dynamic greeting, store pill, wallet/bell tooltips & owner capsule
        expect(find.byType(DesktopPosTopBar), findsOneWidget);
        expect(find.byType(NeumorphicTopHeaderCapsule), findsNothing);
        expect(find.textContaining('Chandan Y.'), findsWidgets);
        expect(find.text("Here's your restaurant in action today!"), findsOneWidget);
        expect(find.text('Pizza 47'), findsOneWidget);
        expect(find.byTooltip('Khazana Wallet'), findsOneWidget);
        expect(find.byTooltip('Notifications'), findsOneWidget);
        expect(find.text('Owner'), findsOneWidget);

        // Floating Left Vertical Navigation Rail
        expect(find.byType(DesktopPosNavRail), findsOneWidget);
        expect(find.text('POS'), findsOneWidget);
        expect(find.text('Orders'), findsOneWidget);
        expect(find.text('Tables'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.byTooltip('Logout'), findsOneWidget);

        // Middle Column: Order Queues + Product List
        expect(find.text('Order Queues'), findsOneWidget);
        expect(find.text('New Order'), findsOneWidget);
        expect(find.text('Product List'), findsOneWidget);
        expect(find.text('Add Items'), findsOneWidget);
        expect(find.text('Search for product...'), findsOneWidget);
        expect(find.text('Classic Cheese Pizza'), findsOneWidget);
        expect(find.text('Chicken Tikka Pizza'), findsOneWidget);

        // Right Column: Empty Cart Details Panel
        expect(find.text('Cart Details (0)'), findsOneWidget);
        expect(find.text('Customer Information'), findsOneWidget);
        expect(find.text('Dine In'), findsOneWidget);
        expect(find.text('Takeaway'), findsOneWidget);
        expect(find.text('Delivery'), findsOneWidget);
        expect(find.text('Print KOT'), findsOneWidget);
        expect(find.text('Save & Print'), findsOneWidget);

        // Add first item and verify cart panel updates cleanly
        await tester.tap(find.text('Classic Cheese Pizza'));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Cart Details (1)'), findsOneWidget);
        expect(find.text('Order Items (1)'), findsOneWidget);
        expect(find.text('Sub Total'), findsOneWidget);
        expect(find.text('Total Amount'), findsOneWidget);
        expect(find.textContaining('Proceed payment'), findsOneWidget);
        expect(find.text('Clear All'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await cleanUpShell(tester);
      },
    );

    testWidgets(
      'Website (kIsWeb simulation) renders DesktopPosTopBar, DesktopPosNavRail, and 3-panel POS',
      (WidgetTester tester) async {
        ResponsiveLayoutHelper.debugIsWebOverride = true;
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: MainLayout()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(DesktopPosTopBar), findsOneWidget);
        expect(find.byType(DesktopPosNavRail), findsOneWidget);
        expect(find.text('Order Queues'), findsOneWidget);
        expect(find.text('Product List'), findsOneWidget);
        expect(find.text('Cart Details (0)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await cleanUpShell(tester);
      },
    );
  });

  group('Android Application Remains 100% Untouched', () {
    testWidgets(
      'Android phone (400x850) keeps original mobile header and Android POS UI',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 850);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(
            home: PosRegisterScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Original Android UI markers present
        expect(find.text('POS'), findsOneWidget);
        expect(find.text('Search products by name or category...'), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, 'Add'), findsNWidgets(2));

        // Desktop/Web redesign widgets must NEVER appear on Android
        expect(find.byType(DesktopPosTopBar), findsNothing);
        expect(find.byType(DesktopPosNavRail), findsNothing);
        expect(find.text('Order Queues'), findsNothing);
        expect(find.text('Cart Details (0)'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Android wide tablet (1280x800) keeps NeumorphicTopHeaderCapsule and avoids desktop shell',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: MainLayout()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(NeumorphicTopHeaderCapsule), findsOneWidget);
        expect(find.byType(DesktopPosTopBar), findsNothing);
        expect(find.byType(DesktopPosNavRail), findsNothing);
        expect(find.text('Order Queues'), findsNothing);
        expect(tester.takeException(), isNull);

        await cleanUpShell(tester);
      },
    );
  });
}
