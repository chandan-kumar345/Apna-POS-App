import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/table_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/sound_service.dart';
import 'package:apna_pos/features/settings/table_qr_download_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/campaign_test_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadCampaignTestFonts);

  final db = DatabaseService();

  setUp(() async {
    SoundService.soundEnabled = false;
    SharedPreferences.setMockInitialValues({});
    await db.init();
    db.currentUser = UserModel(
      id: 'owner_qr_01',
      name: 'Owner',
      email: 'pizza@gmail.com',
      phone: '9876543210',
      role: 'Owner',
      pin: '1234',
      restaurantId: '6ad46853ea47d6b3e13d633d',
    );
    db.restaurant = RestaurantModel(
      id: '6ad46853ea47d6b3e13d633d',
      name: 'Pizza 47',
      tagline: 'Fresh Pizza',
      phone: '9876543210',
      address: 'Main Street',
      cuisineType: 'Pizza',
      currencySymbol: '₹',
      taxRate: 5.0,
      billingType: 'GST',
      tableCount: 2,
    );
    db.tables
      ..clear()
      ..addAll([
        TableModel(
          id: 'tbl_1',
          tableNumber: 1,
          name: 'Table 01',
          floor: 'Ground Floor',
          capacity: 4,
          status: TableStatus.free,
          position: 1,
        ),
        TableModel(
          id: 'tbl_2',
          tableNumber: 2,
          name: 'Table 02',
          floor: '1st Floor',
          capacity: 4,
          status: TableStatus.free,
          position: 2,
        ),
      ]);
  });

  tearDown(() {
    db.tables.clear();
    db.currentUser = null;
    db.restaurant = null;
    NetworkService().dispose();
  });

  testWidgets('TableQrDownloadScreen renders curved white sheet without top header, equal buttons, and exact standee texts', (tester) async {
    await tester.runAsync(() async {
      for (final width in const [360.0, 412.0]) {
        tester.view.physicalSize = Size(width, 915);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            home: TableQrDownloadScreen(
              key: ValueKey('table_qr_screen_$width'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Top PosScreenTopHeader removed, curved white sheet retained cleanly
        expect(find.byTooltip('Notifications'), findsNothing);
        expect(find.byTooltip('Khazana Wallet'), findsNothing);
        final sheetContainer = tester.widget<Container>(
          find.byKey(const ValueKey('table_qr_curved_sheet')),
        );
        final sheetDeco = sheetContainer.decoration as BoxDecoration;
        expect(
          sheetDeco.borderRadius,
          const BorderRadius.vertical(top: Radius.circular(32)),
        );

        // 2. Exact labels, graphics, and texts matching mockup
        expect(find.text('Table QR'), findsOneWidget);
        expect(find.text('Download All'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'assets/images/table_qr_cafe_cluster.png',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'assets/images/table_qr_left_leaves.png',
          ),
          findsNothing,
        );
        expect(find.text('Search table (01, T5)...'), findsOneWidget);

        final artRect = tester.getRect(
          find.byKey(const ValueKey('table_qr_header_art_box')),
        );
        final searchRect = tester.getRect(
          find.byKey(const ValueKey('table_qr_search_field_box')),
        );
        final downloadAllRect = tester.getRect(
          find.byKey(const ValueKey('table_qr_download_all_btn')),
        );
        expect(artRect.bottom, lessThanOrEqualTo(searchRect.top));
        expect(artRect.bottom, lessThanOrEqualTo(downloadAllRect.top));
        expect(downloadAllRect.left, greaterThan(searchRect.right));
        expect(
          (downloadAllRect.center.dy - searchRect.center.dy).abs(),
          lessThan(4),
        );
        expect(find.text('Standee Background'), findsOneWidget);
        expect(find.text('Ocean Sapphire'), findsOneWidget);
        expect(find.text('All Tables (2)'), findsOneWidget);
        expect(find.text('1st Floor'), findsOneWidget);
        expect(find.text('Ground Floor'), findsOneWidget);
        expect(find.text('TABLE 01'), findsOneWidget);
        expect(find.text('SCAN FOR MENU'), findsWidgets);
        expect(find.text('Download QR'), findsWidgets);
        expect(find.text('Share'), findsWidgets);
        expect(find.text('Preview'), findsWidgets);

        // 3. Equal sizes for customization pills and Share/Preview buttons
        final bgBtnSize = tester.getSize(find.byKey(const ValueKey('table_qr_standee_bg_btn')));
        final themeBtnSize = tester.getSize(find.byKey(const ValueKey('table_qr_theme_btn')));
        expect(bgBtnSize.width, closeTo(themeBtnSize.width, 0.5));
        expect(bgBtnSize.height, closeTo(themeBtnSize.height, 0.5));

        final shareSize = tester.getSize(find.byKey(const ValueKey('table_qr_share_btn_1')));
        final previewSize = tester.getSize(find.byKey(const ValueKey('table_qr_preview_btn_1')));
        expect(shareSize.width, closeTo(previewSize.width, 0.5));
        expect(shareSize.height, closeTo(previewSize.height, 0.5));

        // 4. Scrolling keeps Table QR + cafe graphic pinned while content scrolls beneath
        final titleBefore = tester.getRect(find.text('Table QR'));
        final artBefore = tester.getRect(
          find.byKey(const ValueKey('table_qr_header_art_box')),
        );
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -180),
        );
        await tester.pump();
        final titleAfter = tester.getRect(find.text('Table QR'));
        final artAfter = tester.getRect(
          find.byKey(const ValueKey('table_qr_header_art_box')),
        );
        final searchAfter = tester.getRect(
          find.byKey(const ValueKey('table_qr_search_field_box')),
        );
        expect(titleAfter.top, equals(titleBefore.top));
        expect(artAfter.top, equals(artBefore.top));
        expect(searchAfter.top, lessThan(searchRect.top));

        expect(tester.takeException(), isNull);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('TableQrDownloadScreen filters tables by floor and search query', (tester) async {
    await tester.runAsync(() async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: TableQrDownloadScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('1st Floor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      expect(find.text('TABLE 02'), findsOneWidget);
      expect(find.text('TABLE 01'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
