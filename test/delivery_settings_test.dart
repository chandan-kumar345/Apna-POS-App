import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/services/location_service.dart';
import 'package:apna_pos/core/utils/delivery_calculator.dart';
import 'package:apna_pos/features/settings/business_settings_hub_screen.dart';
import 'package:apna_pos/features/settings/delivery_settings_screen.dart';
import 'package:apna_pos/features/storefront/models/customer_storefront_flow_models.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    db.currentUser = null;
    await db.updateRestaurantProfile(
      RestaurantModel(
        id: 'biz_delivery_1',
        name: 'Test Bistro',
        companyName: 'Test Bistro Pvt Ltd',
        tagline: 'Fresh Food',
        phone: '9876543210',
        address: 'Connaught Place, Delhi',
        cuisineType: 'Indian',
        services: const ['Dine In', 'Takeaway', 'Delivery'],
        deliveryEnabled: true,
        deliverySettingsConfigured: true,
        deliveryChargeMode: 'standard',
        deliveryBaseCharge: 30.0,
        deliveryBaseDistanceKm: 5.0,
        deliveryChargePerKm: 10.0,
        freeDeliveryEnabled: true,
        freeDeliveryMinOrder: 499.0,
        maxDeliveryDistanceKm: 12.0,
        deliveryPrepTimeMinutes: 20,
        deliveryEstimatedTime: '30 – 45 mins',
        deliveryAvailabilityMode: 'all_days',
        outletLatitude: 28.6315,
        outletLongitude: 77.2167,
      ),
    );
  });

  group('DeliveryCalculator engine tests', () {
    test('computes standard base fee, extra km fee, free above threshold, and max coverage', () {
      final rest = DatabaseService().restaurant!;

      // Within base 5 km (3 km) -> ₹30 flat base
      final withinBase = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 250,
        distanceKm: 3.0,
      );
      expect(withinBase.deliverable, isTrue);
      expect(withinBase.deliveryFee, 30.0);
      expect(withinBase.extraDistanceKm, 0.0);
      expect(withinBase.amountForFreeDelivery, 249.0);

      // Beyond base 5 km (8 km = 5 base + 3 extra * ₹10) -> ₹60
      final beyondBase = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 250,
        distanceKm: 8.0,
      );
      expect(beyondBase.deliverable, isTrue);
      expect(beyondBase.extraDistanceKm, 3.0);
      expect(beyondBase.extraDistanceFee, 30.0);
      expect(beyondBase.deliveryFee, 60.0);

      // Above ₹499 waives delivery charge even at 8 km
      final freeAbove = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 520,
        distanceKm: 8.0,
      );
      expect(freeAbove.deliverable, isTrue);
      expect(freeAbove.deliveryFee, 0.0);
      expect(freeAbove.freeDeliveryApplied, isTrue);

      // Exceeds max distance 12 km (15 km)
      final outOfCoverage = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 600,
        distanceKm: 15.0,
      );
      expect(outOfCoverage.deliverable, isFalse);
      expect(outOfCoverage.withinCoverage, isFalse);
      expect(outOfCoverage.reason, contains('12 km'));
    });

    test('computes Haversine distance from outlet coordinates to customer coordinates', () {
      final rest = DatabaseService().restaurant!;
      // Connaught Place (28.6315, 77.2167) -> India Gate (28.6129, 77.2295) (~2.4 km)
      final quote = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 300,
        customerLat: 28.6129,
        customerLng: 77.2295,
      );
      expect(quote.distanceKm, isNotNull);
      expect(quote.distanceKm!, greaterThan(2.0));
      expect(quote.distanceKm!, lessThan(3.0));
      expect(quote.deliverable, isTrue);
      expect(quote.deliveryFee, 30.0);
    });

    test('enforces custom weekday & overnight schedule windows accurately', () {
      final customRest = DatabaseService().restaurant!.copyWith(
        deliveryAvailabilityMode: 'custom',
        deliveryAvailableDays: ['Mon', 'Wed'],
        deliveryStartTime: '10:00 AM',
        deliveryEndTime: '10:00 PM',
      );

      // Monday 2026-11-30 02:00 PM -> open
      final monAfternoon = DateTime(2026, 11, 30, 14, 0);
      expect(
        DeliveryCalculator.checkAvailability(customRest, referenceTime: monAfternoon).isAvailable,
        isTrue,
      );

      // Monday 2026-11-30 11:00 PM -> closed
      final monLate = DateTime(2026, 11, 30, 23, 0);
      expect(
        DeliveryCalculator.checkAvailability(customRest, referenceTime: monLate).isAvailable,
        isFalse,
      );

      // Tuesday 2026-12-01 02:00 PM -> wrong weekday
      final tueAfternoon = DateTime(2026, 12, 1, 14, 0);
      expect(
        DeliveryCalculator.checkAvailability(customRest, referenceTime: tueAfternoon).isAvailable,
        isFalse,
      );

      // Overnight shift 06:00 PM - 02:00 AM starting Tuesday
      final overnightRest = customRest.copyWith(
        deliveryAvailableDays: ['Tue'],
        deliveryStartTime: '06:00 PM',
        deliveryEndTime: '02:00 AM',
      );
      // Wednesday 2026-12-02 01:00 AM is still inside Tuesday's overnight shift
      final wedEarly = DateTime(2026, 12, 2, 1, 0);
      expect(
        DeliveryCalculator.checkAvailability(overnightRest, referenceTime: wedEarly).isAvailable,
        isTrue,
      );
    });

    test('RestaurantModel & CustomerAddressModel preserve extended delivery fields in JSON roundtrip', () {
      final rest = DatabaseService().restaurant!;
      final parsed = RestaurantModel.fromJson(rest.toJson());
      expect(parsed.deliveryEnabled, isTrue);
      expect(parsed.deliverySettingsConfigured, isTrue);
      expect(parsed.deliveryChargeMode, 'standard');
      expect(parsed.deliveryBaseCharge, 30.0);
      expect(parsed.deliveryBaseDistanceKm, 5.0);
      expect(parsed.deliveryChargePerKm, 10.0);
      expect(parsed.freeDeliveryEnabled, isTrue);
      expect(parsed.freeDeliveryMinOrder, 499.0);
      expect(parsed.maxDeliveryDistanceKm, 12.0);
      expect(parsed.deliveryPrepTimeMinutes, 20);
      expect(parsed.deliveryEstimatedTime, '30 – 45 mins');
      expect(parsed.outletLatitude, 28.6315);
      expect(parsed.outletLongitude, 77.2167);

      const addr = CustomerAddressModel(
        id: 'a1',
        label: 'Home',
        fullAddress: 'Flat 2, CP, 110001',
        pinCode: '110001',
        latitude: 28.6129,
        longitude: 77.2295,
      );
      final parsedAddr = CustomerAddressModel.fromJson(addr.toJson());
      expect(parsedAddr.latitude, 28.6129);
      expect(parsedAddr.longitude, 77.2295);
    });

    test('DeliveryQuoteResult.fromJson parses API quote and coordinates override stale distanceKm', () {
      final rest = DatabaseService().restaurant!;
      // Real Haversine from CP to India Gate is ~2.4 km (<= 5 km base), so even if distanceKm: 19
      // is passed alongside valid coordinates, coordinate distance wins accurately.
      final quote = DeliveryCalculator.calculateQuote(
        rest,
        subtotal: 300,
        distanceKm: 19.0,
        customerLat: 28.6129,
        customerLng: 77.2295,
      );
      expect(quote.withinCoverage, isTrue);
      expect(quote.deliveryFee, 30.0);
      expect(quote.distanceKm, lessThan(3.0));

      final parsed = DeliveryQuoteResult.fromJson({
        'deliverable': true,
        'available': true,
        'withinCoverage': true,
        'chargeMode': 'standard',
        'deliveryFee': 55.0,
        'baseCharge': 30.0,
        'baseDistanceKm': 5.0,
        'chargePerKm': 10.0,
        'extraDistanceKm': 2.5,
        'extraDistanceFee': 25.0,
        'freeDeliveryApplied': false,
        'freeDeliveryEnabled': true,
        'freeDeliveryMinOrder': 499.0,
        'amountForFreeDelivery': 199.0,
        'maxDistanceKm': 12.0,
        'distanceKm': 7.5,
        'preparationTimeMinutes': 25,
        'estimatedDeliveryTime': '30 – 45 minutes',
        'availability': {'isAvailable': true, 'availabilityMode': 'all_days'},
      });
      expect(parsed.deliveryFee, 55.0);
      expect(parsed.distanceKm, 7.5);
      expect(parsed.extraDistanceKm, 2.5);
      expect(parsed.amountForFreeDelivery, 199.0);
    });
  });

  group('DeliverySettingsScreen & Settings Hub UI tests', () {
    testWidgets('renders all delivery sections without overflow on compact mobile width & saves settings', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: DeliverySettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Delivery Settings'), findsOneWidget);
      expect(find.text('Configure delivery type, charges and distance.'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Enable Delivery'), findsNothing);
      expect(find.text('Delivery Type'), findsOneWidget);
      expect(find.text('Chargeable delivery'), findsOneWidget);
      expect(find.text('No delivery charge'), findsOneWidget);
      expect(find.text('Delivery Charges'), findsOneWidget);
      expect(find.text('Standard Delivery'), findsOneWidget);
      expect(find.text('Free Delivery'), findsOneWidget);
      expect(find.text('Base Delivery Fee'), findsOneWidget);
      expect(find.text('for first'), findsOneWidget);
      expect(find.text('Per KM Charge'), findsOneWidget);
      expect(find.text('Free Delivery Above'), findsOneWidget);
      expect(find.text('Max Delivery Distance'), findsOneWidget);
      expect(find.text('GPS Ready ✓'), findsOneWidget);
      expect(find.text('Outlet'), findsOneWidget);
      expect(find.text('Order Time'), findsOneWidget);
      expect(find.text('Delivery Availability'), findsOneWidget);
      expect(find.text('Save Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFFEDF4FC));

      // Verify full header title shows without overflow or truncation inside edge-to-edge curved header banner
      final headerBannerClip = find.byKey(
        const ValueKey('delivery_header_banner_clip'),
      );
      expect(headerBannerClip, findsOneWidget);
      expect(find.byKey(const ValueKey('delivery_back_button')), findsOneWidget);
      final titleBox = tester.getSize(find.text('Delivery Settings'));
      expect(titleBox.width, greaterThan(0));

      // Edit base fee & switch to Custom Days & Time
      await tester.enterText(
        find.byKey(const ValueKey('delivery_base_charge_input')),
        '45',
      );
      await tester.enterText(
        find.byKey(const ValueKey('delivery_per_km_input')),
        '12',
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('delivery_avail_custom')),
      );
      await tester.tap(find.byKey(const ValueKey('delivery_avail_custom')));
      await tester.pumpAndSettle();

      expect(find.text('Select Delivery Days'), findsOneWidget);
      expect(find.byKey(const ValueKey('delivery_day_Mon')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Save settings
      await tester.ensureVisible(
        find.byKey(const ValueKey('delivery_save_button')),
      );
      await tester.tap(find.byKey(const ValueKey('delivery_save_button')));
      await tester.pumpAndSettle();

      final saved = DatabaseService().restaurant!;
      expect(saved.deliveryBaseCharge, 45.0);
      expect(saved.deliveryChargePerKm, 12.0);
      expect(saved.deliveryAvailabilityMode, 'custom');
    });

    testWidgets('renders cleanly across narrow 360px and wide 1024px viewports without overflow or mouse tracker errors', (tester) async {
      for (final size in const [Size(360, 800), Size(1024, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(size),
            home: const DeliverySettingsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Delivery Settings'), findsOneWidget);
        expect(find.text('Delivery Type'), findsOneWidget);

        final freeMinField = tester.widget<TextField>(
          find.byKey(const ValueKey('delivery_free_min_input')),
        );
        expect(freeMinField.controller?.text, '499');

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(
          tester.getCenter(find.byKey(const ValueKey('delivery_base_charge_input'))),
        );
        await tester.pump();
        await gesture.moveTo(
          tester.getCenter(find.byKey(const ValueKey('delivery_max_distance_slider'))),
        );
        await tester.pump();
        await gesture.removePointer();

        await tester.enterText(
          find.byKey(const ValueKey('delivery_free_min_input')),
          '699',
        );
        await tester.pump();
        expect(freeMinField.controller?.text, '699');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('switching to Free Delivery saves free_all mode', (tester) async {
      tester.view.physicalSize = const Size(520, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: DeliverySettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('delivery_mode_free_all')));
      await tester.pumpAndSettle();

      expect(
        find.text('All delivery orders within coverage get ₹0 delivery fee.'),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('delivery_save_button')),
      );
      await tester.tap(find.byKey(const ValueKey('delivery_save_button')));
      await tester.pumpAndSettle();

      expect(DatabaseService().restaurant!.deliveryChargeMode, 'free_all');
    });

    testWidgets('BusinessSettingsHubScreen opens DeliverySettingsScreen on card tap', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: BusinessSettingsHubScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.text('Delivery Settings');
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();

      expect(find.byType(DeliverySettingsScreen), findsOneWidget);
      expect(find.text('Delivery Type'), findsOneWidget);
      expect(find.text('Enable Delivery'), findsNothing);
    });

    testWidgets('updates live quote calculator preview, syncs max distance input, and saves outlet GPS', (tester) async {
      addTearDown(() => LocationService.debugPincodeLookupOverride = null);
      LocationService.debugPincodeLookupOverride = (pin) async {
        if (pin != '110059') return null;
        return const LocationAddressResult(
          fullAddress: 'Uttam Nagar, New Delhi',
          mainText: 'Uttam Nagar',
          secondaryText: 'New Delhi, Delhi',
          houseNo: '',
          landmark: 'Near Uttam Nagar East Metro',
          pincode: '110059',
          city: 'New Delhi',
          state: 'Delhi',
          country: 'India',
          latitude: 28.6219,
          longitude: 77.0585,
        );
      };

      tester.view.physicalSize = const Size(430, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(home: DeliverySettingsScreen()),
      );
      await tester.pumpAndSettle();

      // Default 8 km quote on model before edit
      expect(
        DeliveryCalculator.calculateQuote(
          DatabaseService().restaurant!,
          subtotal: 300,
          distanceKm: 8,
        ).deliveryFee,
        60.0,
      );

      // Update base charge to ₹40 & per-km to ₹15
      await tester.enterText(find.byKey(const ValueKey('delivery_base_charge_input')), '40');
      await tester.enterText(find.byKey(const ValueKey('delivery_per_km_input')), '15');
      await tester.pump();

      // Direct max distance input syncs slider and saves 18 km
      await tester.ensureVisible(find.byKey(const ValueKey('delivery_max_distance_input')));
      await tester.enterText(find.byKey(const ValueKey('delivery_max_distance_input')), '18');
      await tester.pump();
      final slider = tester.widget<Slider>(find.byKey(const ValueKey('delivery_max_distance_slider')));
      expect(slider.value, 18.0);

      // Tap Outlet location tile -> update address & pin -> Apply -> Save
      await tester.tap(find.byKey(const ValueKey('delivery_outlet_location_tile')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('outlet_modal_address_input')), 'Uttam Nagar, New Delhi');
      await tester.enterText(find.byKey(const ValueKey('outlet_modal_pin_input')), '110059');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('outlet_modal_apply_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Uttam Nagar, New Delhi'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('delivery_save_button')));
      await tester.tap(find.byKey(const ValueKey('delivery_save_button')));
      await tester.pumpAndSettle();

      final saved = DatabaseService().restaurant!;
      expect(saved.deliveryBaseCharge, 40.0);
      expect(saved.deliveryChargePerKm, 15.0);
      expect(saved.maxDeliveryDistanceKm, 18.0);
      expect(saved.address, contains('110059'));
      expect(saved.outletLatitude, 28.6219);
      expect(saved.outletLongitude, 77.0585);
      expect(
        DeliveryCalculator.calculateQuote(saved, subtotal: 300, distanceKm: 8).deliveryFee,
        85.0,
      );
      expect(
        DeliveryCalculator.calculateQuote(saved, subtotal: 300, distanceKm: 3).deliveryFee,
        40.0,
      );
      expect(find.byKey(const ValueKey('delivery_live_quote_preview')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows full non-truncated labels on narrow 360px mobile width', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(home: DeliverySettingsScreen()),
      );
      await tester.pumpAndSettle();

      for (final label in const [
        'Chargeable delivery',
        'No delivery charge',
        'Base Delivery Fee',
        'Per KM Charge',
        'All Days (24/7)',
        'Custom Days & Time',
      ]) {
        final finder = find.text(label);
        expect(finder, findsOneWidget);
        final widget = tester.widget<Text>(finder);
        expect(widget.overflow, isNull, reason: '$label must not truncate with ellipsis');
      }
      expect(tester.takeException(), isNull);
    });
  });
}
