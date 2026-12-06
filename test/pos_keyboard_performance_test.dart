import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/table_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';
import 'package:apna_pos/features/pos/widgets/chotu_mic_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TrackingItem extends MenuItemModel {
  _TrackingItem({
    required super.id,
    required super.name,
    required super.category,
    required super.price,
  }) : super(
          productId: id,
          description: '',
          isAvailable: true,
        );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = DatabaseService();
    await db.init();
    db.stopAutoSync();

    db.currentUser = UserModel(
      id: 'owner_kb_1',
      name: 'Owner',
      email: 'kb@apnapos.com',
      phone: '9999999999',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_kb_1',
    );

    db.restaurant = RestaurantModel(
      id: 'rest_kb_1',
      name: 'Keyboard Perf Cafe',
      tagline: '',
      phone: '9876543210',
      address: 'Main Market',
      cuisineType: 'Cafe',
      currencySymbol: '₹',
      billingType: 'Non-GST',
      posViewMode: 'without_image',
      enableChotuVoice: true,
    );

    db.categories = ['Pizza', 'Drinks'];
    db.tables = [
      TableModel(id: 't1', tableNumber: 1, name: 'T-1', floor: 'Ground'),
      TableModel(id: 't2', tableNumber: 2, name: 'T-2', floor: 'First'),
    ];
    db.orders = [];
    db.menuItems = [
      _TrackingItem(id: 'p1', name: 'Paneer Pizza', category: 'Pizza', price: 249),
      _TrackingItem(id: 'p2', name: 'Cold Coffee', category: 'Drinks', price: 119),
      _TrackingItem(id: 'p3', name: 'Margherita Pizza', category: 'Pizza', price: 199),
    ];
    db.setLiveTableCart('T-1', [], total: 0);
  });

  tearDown(() {
    db.stopAutoSync();
    SocketService().disconnect();
    NetworkService().dispose();
  });

  testWidgets(
    'POS search typing filters cleanly without rebuilding SmoothAnimatedIndexedStack or Chotu mic pulse',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int tabBuilderCalls = 0;
      int searchBarContainerBuilds = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Builder(
              builder: (context) {
                final layoutWidth = MediaQuery.sizeOf(context).width;
                expect(layoutWidth, 412);
                return SafeArea(
                  maintainBottomViewPadding: true,
                  child: SmoothAnimatedIndexedStack(
                    index: 0,
                    tabBuilders: [
                      (_) {
                        tabBuilderCalls++;
                        return Builder(
                          builder: (_) {
                            searchBarContainerBuilds++;
                            return const PosRegisterScreen(initialTable: 'T-1');
                          },
                        );
                      },
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final initialTabBuilds = tabBuilderCalls;
      final initialWrapperBuilds = searchBarContainerBuilds;
      expect(find.text('Paneer Pizza'), findsOneWidget);
      expect(find.text('Cold Coffee'), findsOneWidget);

      // Verify ChotuMicButton is animating while idle (scale changes across 500ms)
      final micTransformFinder = find.descendant(
        of: find.byType(ChotuMicButton),
        matching: find.byType(Transform),
      );
      expect(micTransformFinder, findsAtLeastNWidgets(1));
      final Matrix4 idleScaleA = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      await tester.pump(const Duration(milliseconds: 500));
      final Matrix4 idleScaleB = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      expect(idleScaleA, isNot(equals(idleScaleB)));

      // Focus search box -> Chotu idle pulse pauses and multi-frame IME inset animation causes 0 root rebuilds
      final searchField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Search products by name or category...',
      );
      expect(searchField, findsOneWidget);
      await tester.tap(searchField);
      await tester.pump();

      for (final double inset in [60, 140, 220, 290, 290, 200, 100, 0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.view.resetViewInsets();
      await tester.pump();

      expect(tabBuilderCalls, initialTabBuilds);
      expect(searchBarContainerBuilds, initialWrapperBuilds);

      // While Search has focus, ChotuMicButton pulse remains paused at identity scale
      final Matrix4 focusedScaleA = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      await tester.pump(const Duration(milliseconds: 500));
      final Matrix4 focusedScaleB = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      expect(focusedScaleA, equals(Matrix4.identity()));
      expect(focusedScaleB, equals(Matrix4.identity()));

      // Typing filters the grid smoothly without rebuilding parent stack
      await tester.enterText(searchField, 'Coffee');
      await tester.pump();
      expect(find.text('Cold Coffee'), findsOneWidget);
      expect(find.text('Paneer Pizza'), findsNothing);
      expect(tabBuilderCalls, initialTabBuilds);
      expect(searchBarContainerBuilds, initialWrapperBuilds);

      // Clear icon restores full catalog
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.text('Paneer Pizza'), findsOneWidget);
      expect(find.text('Cold Coffee'), findsOneWidget);

      // Unfocusing resumes ChotuMicButton gentle pulse cleanly
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      final Matrix4 resumedA = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      await tester.pump(const Duration(milliseconds: 500));
      final Matrix4 resumedB = tester.widget<Transform>(micTransformFinder.first).transform.clone();
      expect(resumedA, isNot(equals(resumedB)));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'POS Add Item Manually dialog and Cart modal handle keyboard insets with zero animation lag or overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        const MaterialApp(
          home: PosRegisterScreen(initialTable: 'T-1'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Open Add Item Manually dialog and verify Duration.zero inset animation + smooth IME insets
      await tester.tap(find.text('Add Items'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Add Item Manually'), findsOneWidget);

      final Dialog manualDialog = tester.widget<Dialog>(find.byType(Dialog).last);
      expect(manualDialog.insetAnimationDuration, Duration.zero);

      final itemNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'e.g. Roti, Paneer...',
      );
      await tester.tap(itemNameField);
      await tester.pump();
      await tester.enterText(itemNameField, 'Masala Dosa');
      await tester.pump();

      for (final double inset in [120, 280, 140, 0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Add item to cart, open Cart bottom sheet, open Extra's dialog, and simulate keyboard insets
      await tester.tap(find.text('Paneer Pizza'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('View Cart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final extrasBtn = find.text("Extra's");
      expect(extrasBtn, findsOneWidget);

      // Simulate keyboard opening over Cart modal without overflow
      for (final double inset in [90, 210, 310, 180, 0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);

      // 3. Open Extra's dialog -> verify Duration.zero inset animation + smooth coupon typing
      await tester.ensureVisible(extrasBtn);
      await tester.tap(extrasBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Have a Coupon?'), findsOneWidget);

      final Dialog extrasDialog = tester.widget<Dialog>(find.byType(Dialog).last);
      expect(extrasDialog.insetAnimationDuration, Duration.zero);

      final couponField = find.widgetWithText(TextField, 'SAVE50');
      await tester.enterText(couponField, 'SAVE20');
      await tester.pump();
      for (final double inset in [120, 280, 140, 0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
