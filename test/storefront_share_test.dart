import 'dart:convert';
import 'dart:typed_data';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/utils/storefront_share_helper.dart';
import 'package:apna_pos/features/settings/business_settings_hub_screen.dart';
import 'package:apna_pos/features/storefront/screens/customer_storefront_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Valid 1x1 transparent PNG
  const samplePngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

  late List<ShareParams> capturedShares;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await DatabaseService().init();
    capturedShares = [];
    StorefrontShareHelper.testCapturedPayloads.clear();
    StorefrontShareHelper.testUseRealTempFile = false;
    StorefrontShareHelper.testShareHandler = (params) async {
      capturedShares.add(params);
      return const ShareResult('ok', ShareResultStatus.success);
    };
    StorefrontShareHelper.testHttpGetBytes = null;
  });

  tearDown(() {
    StorefrontShareHelper.testShareHandler = null;
    StorefrontShareHelper.testHttpGetBytes = null;
    StorefrontShareHelper.testUseRealTempFile = false;
    StorefrontShareHelper.testCapturedPayloads.clear();
  });

  test(
    'shareStorefrontProfile shares base64 data URI logo alongside storefront URL',
    () async {
      await StorefrontShareHelper.shareStorefrontProfile(
        restaurantName: 'Pizza 47',
        storeUrl: 'https://apnaposs.vercel.app/pizza-47',
        slug: 'pizza-47',
        logoSource: 'data:image/png;base64,$samplePngBase64',
      );

      expect(capturedShares, hasLength(1));
      final sent = capturedShares.single;
      final meta = StorefrontShareHelper.testCapturedPayloads.single;
      expect(sent.text, contains('Pizza 47'));
      expect(sent.text, contains('https://apnaposs.vercel.app/pizza-47'));
      expect(sent.files, hasLength(1));
      expect(meta.fileName, 'pizza_47_logo.png');
      expect(sent.files!.single.mimeType, 'image/png');
      final bytes = await sent.files!.single.readAsBytes();
      expect(bytes, base64Decode(samplePngBase64));
    },
  );

  test(
    'shareStorefrontProfile downloads remote logo URL and falls back to brand asset on error',
    () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      StorefrontShareHelper.testHttpGetBytes = (url) async {
        expect(url, 'https://cdn.example.com/pizza47.jpg');
        return jpegBytes;
      };

      await StorefrontShareHelper.shareStorefrontProfile(
        restaurantName: 'Pizza 47',
        storeUrl: 'https://apnaposs.vercel.app/pizza-47',
        slug: 'pizza-47',
        logoSource: 'https://cdn.example.com/pizza47.jpg',
      );

      expect(capturedShares, hasLength(1));
      expect(capturedShares.single.files, hasLength(1));
      expect(
        StorefrontShareHelper.testCapturedPayloads.single.fileName,
        'pizza_47_logo.jpg',
      );
      expect(capturedShares.single.files!.single.mimeType, 'image/jpeg');
      expect(await capturedShares.single.files!.single.readAsBytes(), jpegBytes);

      // Failed remote logo falls back cleanly to default Apna POS asset logo
      StorefrontShareHelper.testHttpGetBytes = (_) async => null;
      await StorefrontShareHelper.shareStorefrontProfile(
        restaurantName: 'Pizza 47',
        storeUrl: 'https://apnaposs.vercel.app/pizza-47',
        slug: 'pizza-47',
        logoSource: 'https://cdn.example.com/missing.png',
      );

      expect(capturedShares, hasLength(2));
      expect(capturedShares.last.files, hasLength(1));
      expect(
        StorefrontShareHelper.testCapturedPayloads.last.fileName,
        'pizza_47_logo.png',
      );
      expect(
        capturedShares.last.text,
        contains('https://apnaposs.vercel.app/pizza-47'),
      );
    },
  );

  test(
    'shareQrCodeWithLink writes clean native temp PNG without mixed separators and attaches link',
    () async {
      StorefrontShareHelper.testUseRealTempFile = true;

      await StorefrontShareHelper.shareQrCodeWithLink(
        restaurantName: 'Pizza 47',
        storeUrl: 'https://apnaposs.vercel.app/pizza-47',
        slug: 'pizza-47',
        eyeColor: const Color(0xFFE65100),
      );

      expect(capturedShares, hasLength(1));
      final sent = capturedShares.single;
      expect(sent.text, contains('https://apnaposs.vercel.app/pizza-47'));
      expect(sent.text, contains('Pizza 47'));
      expect(sent.files, hasLength(1));
      expect(sent.files!.single.name, 'pizza_47_qr_code.png');
      expect(sent.files!.single.mimeType, 'image/png');
      final bytes = await sent.files!.single.readAsBytes();
      // PNG file signature: 89 50 4E 47
      expect(bytes.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);
    },
  );

  testWidgets(
    'Customer Web Storefront card is removed from BusinessSettingsHubScreen and placed at top of Customer Web Menu with Share & QR working',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = DatabaseService();
      await db.updateRestaurantProfile(
        RestaurantModel(
          id: 'pizza_47_biz',
          slug: 'pizza-47',
          name: 'Pizza 47',
          companyName: 'Pizza 47 Kitchen',
          tagline: 'Hot from the oven',
          phone: '9876543210',
          address: 'Main Road',
          cuisineType: 'Pizza',
          logoUrl: 'data:image/png;base64,$samplePngBase64',
        ),
      );
      db.menuItems = [
        MenuItemModel(
          id: 'pizza_1',
          name: 'Margherita Pizza',
          description: 'Classic cheese pizza',
          price: 199,
          category: 'Pizza',
        ),
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BusinessSettingsHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Card is removed from Business Settings Hub
      expect(find.text('Customer Web Storefront'), findsNothing);
      expect(find.text('Customer Preview'), findsNothing);
      expect(find.text('Theme Color'), findsNothing);

      // Tap Customer Web Menu card to open CustomerStorefrontScreen with owner controls at top
      final webMenuTile = find.text('Customer Web Menu');
      expect(webMenuTile, findsOneWidget);
      await tester.ensureVisible(webMenuTile);
      await tester.tap(webMenuTile);
      await tester.pump();
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      final storefrontFinder = find.byType(CustomerStorefrontScreen);
      expect(storefrontFinder, findsOneWidget);
      expect(find.text('Customer Web Storefront'), findsOneWidget);
      final cardTop = tester
          .getTopLeft(
            find.descendant(
              of: storefrontFinder,
              matching: find.text('Customer Web Storefront'),
            ),
          )
          .dy;
      final headerTop = tester
          .getTopLeft(
            find.descendant(
              of: storefrontFinder,
              matching: find.text('Pizza 47'),
            ).first,
          )
          .dy;
      final offersTop = tester
          .getTopLeft(
            find.descendant(
              of: storefrontFinder,
              matching: find.text('Offers'),
            ).first,
          )
          .dy;
      expect(cardTop, lessThan(headerTop));
      expect(cardTop, lessThan(offersTop));

      // 1. Tap Share button on the Customer Web Storefront card
      final shareBtn = find.widgetWithText(OutlinedButton, 'Share').first;
      await tester.ensureVisible(shareBtn);
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();

      expect(capturedShares, hasLength(1));
      expect(
        capturedShares.first.text,
        contains('https://apnaposs.vercel.app/pizza-47'),
      );
      expect(capturedShares.first.files, hasLength(1));
      expect(
        StorefrontShareHelper.testCapturedPayloads.first.fileName,
        'pizza_47_logo.png',
      );
      expect(
        await capturedShares.first.files!.single.readAsBytes(),
        base64Decode(samplePngBase64),
      );

      // 2. Tap QR Code button to open modal, then tap Share inside dialog
      final qrBtn = find.widgetWithText(OutlinedButton, 'QR Code').first;
      await tester.ensureVisible(qrBtn);
      await tester.tap(qrBtn);
      await tester.pumpAndSettle();

      final dialogShareBtn = find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(OutlinedButton, 'Share'),
      );
      expect(dialogShareBtn, findsOneWidget);
      await tester.tap(dialogShareBtn);
      for (var i = 0; i < 40 && capturedShares.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pumpAndSettle();

      expect(capturedShares, hasLength(2));
      expect(
        capturedShares.last.text,
        contains('https://apnaposs.vercel.app/pizza-47'),
      );
      expect(capturedShares.last.files, hasLength(1));
      expect(
        StorefrontShareHelper.testCapturedPayloads.last.fileName,
        'pizza_47_qr_code.png',
      );
      final qrBytes = await capturedShares.last.files!.single.readAsBytes();
      expect(qrBytes.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);
      expect(tester.takeException(), isNull);
    },
  );
}
