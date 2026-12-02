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

    test('computes partial COD advance online amount and balance due accurately', () {
      final partialBiz = RestaurantModel(
        id: 'rest_partial_1',
        name: 'Royal Biryani',
        tagline: '',
        phone: '9709593705',
        address: 'Delhi',
        cuisineType: 'Indian',
        upiId: 'yourbusiness@upi',
        paymentSettings: PaymentSettingsModel(
          configured: true,
          activeScope: 'profile',
          profile: const ChannelPaymentConfig(
            payAtStoreEnabled: true,
            onlinePaymentEnabled: true,
            upiId: 'yourbusiness@upi',
            codEnabled: true,
            codLimit: 2000,
            codPaymentMode: 'partial',
            minOnlinePaymentType: 'percent',
            minOnlinePaymentValue: 20,
            defaultMethod: 'online_payment',
            showOptionsMode: 'dropdown',
          ),
        ),
      );

      final resolvedPct = PaymentSettingsResolver.resolveCheckoutOptions(
        partialBiz,
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 1000,
      );
      expect(resolvedPct.showOptionsMode, 'dropdown');
      expect(resolvedPct.codPaymentMode, 'partial');
      expect(resolvedPct.advanceOnlineAmount, 200.0);
      expect(resolvedPct.remainingCodAmount, 800.0);
      expect(resolvedPct.findByValue('Cash on Delivery')?.eligible, isTrue);

      final resolvedFixed = PaymentSettingsResolver.resolveCheckoutOptions(
        partialBiz.copyWith(
          paymentSettings: partialBiz.paymentSettings.copyWith(
            profile: partialBiz.paymentSettings.profile.copyWith(
              minOnlinePaymentType: 'fixed',
              minOnlinePaymentValue: 250,
            ),
          ),
        ),
        channel: 'profile',
        orderType: 'delivery',
        subtotal: 1000,
      );
      expect(resolvedFixed.advanceOnlineAmount, 250.0);
      expect(resolvedFixed.remainingCodAmount, 750.0);
    });
  });

  group('PaymentSettingsScreen UI & dynamic persistence tests', () {
    testWidgets(
      'renders redesigned Payment Settings matching mockup across viewports without overflow',
      (tester) async {
        for (final size in const [
          Size(360, 800),
          Size(412, 915),
          Size(900, 800),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              home: PaymentSettingsScreen(
                key: ValueKey('payment_settings_view_${size.width}'),
                onFetchSettings: () async => DatabaseService().restaurant,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Payment Settings'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Image &&
                  w.image is AssetImage &&
                  (w.image as AssetImage).assetName ==
                      'assets/images/payment_header_light_art.png',
            ),
            findsOneWidget,
          );
          expect(find.text('Apply Settings For'), findsOneWidget);
          expect(find.text('Online Order'), findsOneWidget);
          expect(find.text('Table QR Order'), findsOneWidget);
          expect(find.text('Payment Methods'), findsOneWidget);
          expect(find.text('Pay at Store'), findsOneWidget);
          expect(find.text('Online Payment'), findsWidgets);
          expect(find.text('Cash on Delivery (COD)'), findsOneWidget);
          expect(find.text('Full Payment Only'), findsOneWidget);
          expect(find.text('Allow Partial Payment'), findsOneWidget);
          expect(find.text('Max COD Limit'), findsOneWidget);
          expect(find.text('Additional Settings'), findsOneWidget);
          expect(find.text('Default Payment Method'), findsOneWidget);
          expect(find.text('Show Payment Options'), findsOneWidget);
          expect(find.text('Show All Enabled'), findsOneWidget);
          expect(find.text('Show as Dropdown'), findsOneWidget);
          expect(find.text('Save Settings'), findsOneWidget);

          expect(
            find.byIcon(Icons.account_balance_wallet_outlined),
            findsNothing,
          );
          final sheetWidget = tester.widget<Container>(
            find.byKey(const ValueKey('payment_curved_sheet')),
          );
          final sheetDeco = sheetWidget.decoration! as BoxDecoration;
          expect(
            sheetDeco.borderRadius,
            const BorderRadius.vertical(top: Radius.circular(26)),
          );
          final titleWidget = tester.widget<Text>(find.text('Payment Settings'));
          expect(titleWidget.overflow, isNot(TextOverflow.ellipsis));
          final qrWidget = tester.widget<Text>(find.text('Table QR Order'));
          expect(qrWidget.overflow, isNot(TextOverflow.ellipsis));

          final artRect = tester.getRect(
            find.byKey(const ValueKey('payment_header_art_box')),
          );
          final titleRect = tester.getRect(find.text('Payment Settings'));
          final saveFinder = find.byKey(const ValueKey('payment_save_button'));
          final saveRect = tester.getRect(saveFinder);
          expect(artRect.bottom, greaterThan(0));
          expect(saveRect.width, lessThanOrEqualTo(600));
          if (size == const Size(412, 915)) {
            expect(saveRect.bottom, lessThanOrEqualTo(915));
          }
          expect(titleRect.top, lessThan(artRect.bottom));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'switches independently between Online Order and Table QR Order and saves partial COD & dropdown payload',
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

        // Update inline UPI ID, enable Allow Partial Payment, set Minimum Online Payment = 25% & Max COD Limit = 1500
        await tester.enterText(
          find.byKey(const ValueKey('payment_upi_input')),
          'yourbusiness@okicici',
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Allow Partial Payment'));
        await tester.tap(find.text('Allow Partial Payment'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('payment_min_online_input')),
          '25',
        );
        await tester.enterText(
          find.byKey(const ValueKey('payment_cod_limit_input')),
          '1500',
        );
        await tester.pumpAndSettle();

        // Switch to Table QR Order and select Show as Dropdown
        await tester.ensureVisible(find.text('Table QR Order'));
        await tester.tap(find.text('Table QR Order'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Show as Dropdown'));
        await tester.tap(find.text('Show as Dropdown'));
        await tester.pumpAndSettle();

        // Save Settings
        await tester.ensureVisible(
          find.byKey(const ValueKey('payment_save_button')),
        );
        await tester.tap(find.byKey(const ValueKey('payment_save_button')));
        await tester.pumpAndSettle();

        expect(savedModel, isNotNull);
        expect(savedModel!.configured, isTrue);
        expect(savedModel!.activeScope, 'table_qr');
        expect(savedModel!.profile.upiId, 'yourbusiness@okicici');
        expect(savedModel!.profile.codLimit, 1500);
        expect(savedModel!.profile.codPaymentMode, 'partial');
        expect(savedModel!.profile.minOnlinePaymentType, 'percent');
        expect(savedModel!.profile.minOnlinePaymentValue, 25);
        expect(savedModel!.tableQr.showOptionsMode, 'dropdown');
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
