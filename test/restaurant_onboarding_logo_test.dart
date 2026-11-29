import 'package:apna_pos/features/onboarding/restaurant_onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'RestaurantOnboardingScreen renders new Apna POS logo in hero terminal graphic',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: RestaurantOnboardingScreen()),
      );
      await tester.pump();

      expect(find.text('Upgrade To\nBusiness'), findsOneWidget);
      expect(find.text('BUSINESS PRO'), findsOneWidget);

      final heroLogo = tester
          .widgetList<Image>(find.byType(Image))
          .where((img) => img.image is AssetImage)
          .map((img) => (img.image as AssetImage).assetName)
          .toList();

      expect(heroLogo, contains('assets/images/apna_pos_new_logo.png'));
    },
  );
}
