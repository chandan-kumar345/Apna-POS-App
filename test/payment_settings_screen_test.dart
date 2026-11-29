import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/payment_settings_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/utils/payment_settings_resolver.dart';
import 'package:apna_pos/features/settings/payment_settings_screen.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';
import 'package:apna_pos/features/storefront/screens/table_qr_order_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/campaign_test_fonts.dart';

void main() {
  setUpAll(loadCampaignTestFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    await db.updateRestaurantProfile(
      RestaurantModel(
        id: 'rest_pay_1',
        name: 'Royal Biryani',
        tagline: 'Fresh & Fast',
        phone: '+91 9709593705',
        address: 'Connaught Place, New Delhi',
        cuisineType: 'Indian',
        currencySymbol: '₹',
        upiId: '9709593705@ybl',
      ),
    );
  });

  group('PaymentSettingsResolver algorithm tests', () {
    test('validates UPI VPAs and infers providers', () {
      final ok = PaymentSettingsResolver.validateUpiVpa('9709593705@ybl');
      expect(ok.isValid, isTrue);
      expect(ok.normalizedVpa, '9709593705@ybl');
      expect(ok.providerLabel, contains('PhonePe'));

      final bad = PaymentSettingsResolver.validateUpiVpa('invalid-upi');
      expect(bad.isValid, isFalse);
    });

    test('enforces COD limit, calculates COD surcharge, and filters selectedOnly mode', () {
      final configured = RestaurantModel(
        id: 'rest_pay_2',
        name: 'Royal Biryani',
        tagline: '',
        phone: '9709593705',
        address: 'Delhi',
        cuisineType: 'Indian',
        upiId: '9709593705@ybl',
        paymentSettings: PaymentSettingsModel(
          configured: true,
          activeScope: 'profile',
          upiOptions: const ['9709593705@ybl'],
          profile: ChannelPaymentConfig(
            payAtStoreEnabled: true,
            onlinePaymentEnabled: true,
            upiId: '9709593705@ybl',
            acceptedMethods: const AcceptedOnlineMethods(
              upi: true,
              cards: true,
              netBanking: false,
              wallets: true,
            ),
            codEnabled: true,
            codLimit: 2000,
            applyCodCharges: true,
            codChargeAmount: 35,
            defaultMethod: 'online_payment',
            showOptionsMode: 'all_enabled',
          ),
          tableQr: ChannelPaymentConfig(
            payAtStoreEnabled: true,
            onlinePaymentEnabled: true,
            upiId: 'table@ybl',
            acceptedMethods: const AcceptedOnlineMethods(
              upi: true,
              cards: false,
              netBanking: false,
              wallets: false,
            ),
            codEnabled: false,
            codLimit: 0,
            defaultMethod: 'online_payment',
            showOptionsMode: 'selected_only',
          ),
        ),
      );

      final underLimit = PaymentSettingsResolver.resolveCheckoutOptions(
        configured,
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 1200,
      );
      expect(underLimit.codChargeFor('Cash on Delivery'), 35.0);
      expect(underLimit.codChargeFor('UPI'), 0.0);
      expect(underLimit.findByValue('Cash on Delivery')?.eligible, isTrue);
      expect(
        underLimit.options.map((o) => o.value),
        ['Pay at Store', 'UPI', 'Credit / Debit Card', 'Wallets', 'Cash on Delivery'],
      );

      final overLimit = PaymentSettingsResolver.resolveCheckoutOptions(
        configured,
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 2500,
      );
      expect(overLimit.findByValue('Cash on Delivery')?.eligible, isFalse);

      final tableSelectedOnly = PaymentSettingsResolver.resolveCheckoutOptions(
        configured,
        channel: 'table_qr',
        orderType: 'dineIn',
        subtotal: 500,
      );
      expect(tableSelectedOnly.options.map((o) => o.value), ['UPI']);
    });
  });

  group('PaymentSettingsScreen UI & dynamic persistence tests', () {
    testWidgets(
      'renders redesigned Payment Settings matching layout across viewports without overflow',
      (tester) async {
        for (final size in const [Size(360, 800), Size(412, 915)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              home: PaymentSettingsScreen(
                onFetchSettings: () async => DatabaseService().restaurant,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Payment Settings'), findsOneWidget);
          expect(
            find.text('Configure payment methods for your ordering profiles.'),
            findsOneWidget,
          );
          expect(find.byType(PaymentSettingsHeaderGraphic), findsOneWidget);
          expect(find.text('Apply Settings For'), findsOneWidget);
          expect(find.text('Profile Ordering'), findsOneWidget);
          expect(find.text('Table Ordering (QR)'), findsOneWidget);
          expect(find.text('Payment Methods'), findsOneWidget);
          expect(find.text('Pay at Store'), findsOneWidget);
          expect(find.text('Online Payment'), findsWidgets);
          expect(find.text('Cash on Delivery (COD)'), findsOneWidget);
          expect(find.text('9709593705@ybl'), findsOneWidget);
          expect(find.text('Additional Settings'), findsOneWidget);
          expect(find.text('Default Payment Method'), findsOneWidget);
          expect(find.text('Show Payment Options'), findsOneWidget);
          expect(find.text('Save Payment Settings'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'switches independently between Profile Ordering and Table Ordering (QR) and saves updated payload',
      (tester) async {
        tester.view.physicalSize = const Size(412, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        PaymentSettingsModel? savedModel;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PaymentSettingsScreen(
                            onFetchSettings: () async =>
                                DatabaseService().restaurant,
                            onSaveSettings: (model) async {
                              savedModel = model;
                              return DatabaseService().restaurant!;
                            },
                          ),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Update COD Limit and enable Apply COD Charges on Profile Ordering
        await tester.enterText(find.byType(TextField).at(0), '1500');
        await tester.ensureVisible(find.text('Apply COD Charges'));
        await tester.tap(find.text('Apply COD Charges'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(1), '40');
        await tester.pumpAndSettle();

        // Switch to Table Ordering (QR) and select Show Selected Only
        await tester.ensureVisible(find.text('Table Ordering (QR)'));
        await tester.tap(find.text('Table Ordering (QR)'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Show Selected Only'));
        await tester.tap(find.text('Show Selected Only'));
        await tester.pumpAndSettle();

        // Save Payment Settings
        await tester.tap(find.text('Save Payment Settings'));
        await tester.pumpAndSettle();

        expect(savedModel, isNotNull);
        expect(savedModel!.configured, isTrue);
        expect(savedModel!.activeScope, 'table_qr');
        expect(savedModel!.profile.codLimit, 1500);
        expect(savedModel!.profile.applyCodCharges, isTrue);
        expect(savedModel!.profile.codChargeAmount, 40);
        expect(savedModel!.tableQr.showOptionsMode, 'selected_only');
        expect(savedModel!.tableQr.defaultMethod, 'pay_at_store');
      },
    );

    testWidgets('TableQrOrderScreen renders dynamically configured table QR payment options', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final configuredRestaurant = DatabaseService().restaurant!.copyWith(
        paymentSettings: PaymentSettingsModel(
          configured: true,
          activeScope: 'table_qr',
          tableQr: ChannelPaymentConfig(
            payAtStoreEnabled: true,
            onlinePaymentEnabled: true,
            upiId: '9709593705@ybl',
            acceptedMethods: const AcceptedOnlineMethods(
              upi: true,
              cards: false,
              netBanking: false,
              wallets: false,
            ),
            codEnabled: false,
            defaultMethod: 'pay_at_store',
            showOptionsMode: 'all_enabled',
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TableQrOrderScreen(
            data: StorefrontData(
              restaurant: configuredRestaurant,
              menuItems: [
                MenuItemModel(
                  id: 'm1',
                  name: 'Paneer Tikka',
                  category: 'Starters',
                  price: 250,
                  description: 'Smoky grilled paneer',
                ),
              ],
              categories: const ['All', 'Starters'],
              addOns: const [],
              banners: const [],
              isOnline: true,
              tableInfo: const StorefrontTableInfo(
                isValid: true,
                tableCode: 'T01',
                isTableOrdering: true,
              ),
            ),
            tableCode: 'T01',
            onRefresh: () async {},
            avatar: (_, _, size) => SizedBox(width: size, height: size),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Explore menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ ADD').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View cart'));
      await tester.pumpAndSettle();

      expect(find.text('Pay at counter'), findsOneWidget);
      expect(find.text('UPI (Google Pay, PhonePe, etc.)'), findsOneWidget);
      expect(
        find.text('Pay directly via UPI (9709593705@ybl)'),
        findsOneWidget,
      );
    });
  });
}
