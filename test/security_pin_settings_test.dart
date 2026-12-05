import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/features/settings/security_pin_settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    await db.updateRestaurantProfile(
      RestaurantModel(
        id: 'sec_rest_1',
        name: 'Pizza 47',
        tagline: 'Fresh',
        phone: '+91 9709593705',
        address: 'New Delhi',
        cuisineType: 'Pizza',
        managerPin: '1234',
      ),
    );
  });

  group('SecurityPinSettingsScreen Redesigned UI & Persistence Tests', () {
    testWidgets(
      'renders full curved header with 3D graphic, tabs, wrapped cards, and saves settings under dark host theme',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final db = DatabaseService();

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: SecurityPinSettingsScreen(databaseService: db),
          ),
        );
        await tester.pumpAndSettle();

        // Top curved header + 3D graphic
        expect(
          find.byKey(const ValueKey('security_header_banner_clip')),
          findsOneWidget,
        );
        expect(find.text('Security / Manager PIN'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'assets/images/security_shield_3d.png',
          ),
          findsOneWidget,
        );

        // Top segmented tabs
        expect(find.text('Set PIN'), findsOneWidget);
        expect(find.text('Manage Access'), findsOneWidget);
        expect(find.text('Access Logs'), findsOneWidget);

        // Manager PIN card controls
        expect(find.text('Manager PIN'), findsOneWidget);
        expect(find.text('Auto Generate'), findsOneWidget);
        expect(find.text('Set Custom PIN'), findsOneWidget);
        expect(find.text('Active PIN: 1234'), findsOneWidget);
        expect(find.text('Change PIN'), findsOneWidget);

        // Biometric + Auto Lock + PIN Access Control 8 features
        expect(find.text('Biometric Login'), findsOneWidget);
        expect(find.text('Auto Lock'), findsOneWidget);
        expect(find.text('5 Min'), findsOneWidget);
        expect(find.text('PIN Access Control'), findsOneWidget);
        expect(find.text('View Reports'), findsOneWidget);
        expect(find.text('Inventory & Menu'), findsOneWidget);
        expect(find.text('Payments & Settlement'), findsOneWidget);
        expect(find.text('Offers & Discounts'), findsOneWidget);
        expect(find.text('Printer Settings'), findsOneWidget);
        expect(find.text('Void / Refund'), findsOneWidget);
        expect(find.text('App Settings'), findsOneWidget);
        expect(find.text('User & Staff Management'), findsOneWidget);

        // Switch to Set Custom PIN, enter 5678, toggle User & Staff Management, save!
        await tester.tap(find.text('Set Custom PIN'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '5678');

        final staffTile = find.text('User & Staff Management');
        await tester.ensureVisible(staffTile);
        await tester.tap(staffTile);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save Settings'));
        await tester.pumpAndSettle();

        expect(db.managerPin, '5678');
        final saved = db.getSecuritySettings();
        expect(saved['pinType'], 'custom');
        expect((saved['accessControls'] as Map)['user_staff_management'], isTrue);
        expect(find.text('Active PIN: 5678'), findsOneWidget);

        // Check Manage Access tab quick PIN check & Access Logs tab
        await tester.ensureVisible(find.text('Manage Access'));
        await tester.tap(find.text('Manage Access'));
        await tester.pumpAndSettle();
        expect(find.text('Quick PIN Verification'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '5678');
        await tester.tap(find.text('Verify PIN'));
        await tester.pumpAndSettle();
        expect(
          find.text('Authorized: Entered PIN matches active Manager PIN.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Access Logs'));
        await tester.pumpAndSettle();
        expect(find.text('Security & PIN Access Logs'), findsOneWidget);
        expect(find.text('PIN Check Passed'), findsOneWidget);
        expect(find.text('Manager PIN Updated'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wraps smoothly on ultra-narrow 300px viewport with zero RenderFlex overflow',
      (tester) async {
        tester.view.physicalSize = const Size(300, 660);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final overflowErrors = <FlutterErrorDetails>[];
        final prevError = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details.exceptionAsString().contains('overflowed')) {
            overflowErrors.add(details);
          }
          prevError?.call(details);
        };
        addTearDown(() => FlutterError.onError = prevError);

        await tester.pumpWidget(
          MaterialApp(
            home: SecurityPinSettingsScreen(databaseService: DatabaseService()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Security / Manager PIN'), findsOneWidget);
        expect(find.text('PIN Access Control'), findsOneWidget);
        expect(overflowErrors, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
