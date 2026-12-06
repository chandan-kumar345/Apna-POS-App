import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/features/onboarding/business_settings_screen.dart';
import 'package:apna_pos/features/settings/business_settings_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    await db.updateRestaurantProfile(
      RestaurantModel(
        id: 'rest_order_test',
        name: 'Spice Villa',
        companyName: 'Spice Villa Hospitality',
        tagline: 'Fresh Kitchen',
        phone: '+91 9876543210',
        address: 'Connaught Place, New Delhi',
        cuisineType: 'North Indian',
        services: const ['Dine In', 'Takeaway'],
        billingType: 'GST',
        gstNumber: '07AAAAA0000A1Z5',
        taxRate: 5.0,
        restaurantType: 'Both',
        tableCount: 12,
        upiId: 'spicevilla@upi',
      ),
    );
  });

  group('RestaurantModel Order Settings normalization', () {
    test('parses nested backend orderSettings and normalizes legacy tokens', () {
      final parsed = RestaurantModel.fromJson({
        '_id': 'biz_99',
        'profile': {'companyName': 'Bombay Bites', 'phone': '+91 9811111111'},
        'orderSettings': {
          'services': {'dineIn': true, 'takeaway': false, 'delivery': true},
          'tax': {'type': 'no_gst', 'gstNumber': '', 'percentage': null},
          'restaurantType': 'pure_veg',
          'tableCount': 18,
          'upiId': 'bombay@ybl',
        },
      });

      expect(parsed.services, equals(const ['Dine In', 'Delivery']));
      expect(parsed.billingType, equals('Non-GST'));
      expect(parsed.taxRate, equals(0.0));
      expect(parsed.restaurantType, equals('Veg'));
      expect(parsed.tableCount, equals(18));
      expect(parsed.upiId, equals('bombay@ybl'));
    });

    test('normalizes camelCase service list and non_veg dietary type', () {
      expect(
        RestaurantModel.normalizeServicesList(['dineIn', 'takeaway', 'Dine In']),
        equals(const ['Dine In', 'Takeaway']),
      );
      expect(RestaurantModel.normalizeRestaurantType('non_veg'), equals('Non-Veg'));
      expect(RestaurantModel.normalizeRestaurantType('pure_veg'), equals('Veg'));
      expect(RestaurantModel.normalizeBillingType('no_gst'), equals('Non-GST'));
    });
  });

  group('BusinessSettingsScreen (Order Settings) UI & Persistence', () {
    testWidgets('renders porcelain Order Settings without overflow on 360px mobile & hydrates state', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = DatabaseService();
      await db.updateRestaurantProfile(
        db.restaurant!.copyWith(
          services: const ['dineIn', 'delivery'],
          restaurantType: 'pure_veg',
          tableCount: 16,
          gstNumber: '07AABCU9603R1ZM',
          taxRate: 12.0,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: BusinessSettingsScreen(isFromOnboarding: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, equals(const Color(0xFFEDF4FC)));

      expect(find.text('Order Settings'), findsOneWidget);
      expect(find.byKey(const ValueKey('order_header_banner_clip')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('order_header_banner_clip'))).width,
        greaterThanOrEqualTo(357.0),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('order_header_banner_clip'))).dy,
        lessThanOrEqualTo(2.0),
      );
      expect(find.byKey(const ValueKey('order_gst_rate_slider')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('order_gst_rate_slider')),
          matching: find.byIcon(Icons.check_circle_rounded),
        ),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('order_gst_preview')), findsNothing);
      expect(find.text('Order Channels'), findsOneWidget);
      expect(find.text('Billing & GST'), findsOneWidget);
      expect(find.text('Menu & Dietary Type'), findsOneWidget);
      expect(find.text('Dining Tables'), findsOneWidget);
      expect(find.text('Instant UPI ID (Optional)'), findsOneWidget);
      expect(find.text('Save Settings'), findsOneWidget);
      expect(find.text('2 Active'), findsOneWidget);
      expect(find.text('16 Tables'), findsOneWidget);
      expect(find.text('15-char GSTIN ✓'), findsOneWidget);
    });

    testWidgets('supports custom GST dialog, table presets, UPI handles, and saves to DatabaseService', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: BusinessSettingsScreen(isFromOnboarding: false),
        ),
      );
      await tester.pumpAndSettle();

      // Enable Delivery channel -> now 3 Active
      await tester.tap(find.byKey(const ValueKey('order_channel_delivery')));
      await tester.pumpAndSettle();
      expect(find.text('3 Active'), findsOneWidget);

      // Open Custom % GST dialog and apply 2.5%
      await tester.ensureVisible(find.byKey(const ValueKey('order_gst_rate_custom')));
      await tester.tap(find.byKey(const ValueKey('order_gst_rate_custom')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('order_custom_gst_input')),
        '2.5',
      );
      await tester.tap(find.byKey(const ValueKey('order_custom_gst_apply')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Custom 2.5%'), findsOneWidget);
      expect(find.byKey(const ValueKey('order_gst_preview')), findsNothing);

      // Select Pure Veg
      await tester.ensureVisible(find.byKey(const ValueKey('order_diet_veg')));
      await tester.tap(find.byKey(const ValueKey('order_diet_veg')));
      await tester.pumpAndSettle();

      // Pick 20 tables preset & +1 -> 21 tables
      await tester.ensureVisible(find.byKey(const ValueKey('order_table_preset_20')));
      await tester.tap(find.byKey(const ValueKey('order_table_preset_20')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('order_table_plus')));
      await tester.pumpAndSettle();
      expect(find.text('21 Tables'), findsOneWidget);

      // Apply @oksbi handle onto existing spicevilla@upi prefix
      await tester.ensureVisible(find.text('@oksbi'));
      await tester.tap(find.text('@oksbi'));
      await tester.pumpAndSettle();

      // Save settings
      await tester.tap(find.byKey(const ValueKey('order_save_button')));
      await tester.pumpAndSettle();

      final saved = DatabaseService().restaurant!;
      expect(saved.services, containsAll(const ['Dine In', 'Takeaway', 'Delivery']));
      expect(saved.billingType, equals('GST'));
      expect(saved.taxRate, equals(2.5));
      expect(saved.restaurantType, equals('Veg'));
      expect(saved.tableCount, equals(21));
      expect(DatabaseService().tables.length, equals(21));
      expect(saved.upiId, equals('spicevilla@oksbi'));
    });

    testWidgets('switching to Non-GST clears GST requirement & onboarding shows Save & Launch POS', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: BusinessSettingsScreen(isFromOnboarding: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Save & Launch POS'), findsOneWidget);

      // Switch to Non-GST and turn off Dine In -> hides Dining Tables
      await tester.tap(find.byKey(const ValueKey('order_billing_non_gst')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('order_channel_dine_in')));
      await tester.pumpAndSettle();

      // Keeping at least 1 channel prevents disabling the last channel (Takeaway)
      await tester.tap(find.byKey(const ValueKey('order_channel_takeaway')));
      await tester.pumpAndSettle();
      expect(find.text('Keep at least one order channel active.'), findsOneWidget);
    });

    testWidgets('BusinessSettingsHubScreen opens Order Settings screen on Order Setting card tap', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: BusinessSettingsHubScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey<String>('setting_card_Order Setting'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();

      expect(find.byType(BusinessSettingsScreen), findsOneWidget);
      expect(find.text('Order Settings'), findsOneWidget);
    });
  });
}
