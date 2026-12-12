import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/print_log_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/services/bluetooth_printer_service.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/features/pos/kot_dialog.dart';
import 'package:apna_pos/features/pos/receipt_dialog.dart';
import 'package:apna_pos/features/storefront/models/storefront_model.dart';

String _decodeEscPosPrintableText(List<int> bytes) {
  return String.fromCharCodes(
    bytes.where((b) => (b >= 0x20 && b <= 0x7E) || b == 0x0A),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NetworkService().dispose();
  });

  tearDown(() {
    NetworkService().dispose();
  });

  final sampleItem = MenuItemModel(
    id: 'item_1',
    name: 'Paneer Tikka',
    category: 'Starters',
    price: 220.0,
    description: 'Smoky tandoori paneer',
  );

  final sampleRestaurant = RestaurantModel(
    id: 'rest_1',
    slug: 'moti-mahal',
    name: 'Moti Mahal',
    tagline: 'Royal Kitchen',
    phone: '+91 9876543210',
    address: 'MG Road, Kolkata',
    cuisineType: 'Indian',
    gstNumber: '19ABCDE1234F1Z5',
  );

  group('OrderModel & PrintLogModel local timezone parsing', () {
    test('createdDateTime converts UTC Z timestamps to local timezone & avoids orderNumber midnight fallback bug', () {
      const utcIso = '2026-12-12T14:05:31.000Z';
      final expectedLocal = DateTime.parse(utcIso).toLocal();

      final order = OrderModel(
        id: '675af01234567890abcdef12',
        orderNumber: '20261212-12345',
        items: [CartItemModel(item: sampleItem, quantity: 1)],
        subtotal: 220,
        taxAmount: 11,
        totalAmount: 231,
        createdAt: utcIso,
      );

      expect(order.createdDateTime.isUtc, isFalse);
      expect(order.createdDateTime, expectedLocal);
      expect(order.displayInvoiceNumber, 'INV-20261212-12345');

      final log = PrintLogModel(
        id: 'log_1',
        orderId: order.id,
        orderNumber: order.orderNumber,
        subtotal: 220,
        totalAmount: 231,
        items: const [],
        createdAt: utcIso,
      );
      expect(log.createdDateTime.isUtc, isFalse);
      expect(log.createdDateTime, expectedLocal);
    });

    test('tryParseLocalDateTime parses formatted strings and avoids INV-INV duplication', () {
      final order = OrderModel(
        id: 'ORD-902',
        orderNumber: 'INV-2026-00102',
        items: [CartItemModel(item: sampleItem, quantity: 1)],
        subtotal: 220,
        taxAmount: 11,
        totalAmount: 231,
        createdAt: '10/10/2026 08:35 PM',
      );

      expect(order.createdDateTime, DateTime(2026, 10, 10, 20, 35));
      expect(order.displayInvoiceNumber, 'INV-2026-00102');
    });
  });

  group('ReceiptDialog & Thermal Bill invoice output', () {
    testWidgets('ReceiptDialog displays formatted local time for UTC ISO timestamps and omits Bill No', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 960));
      addTearDown(tester.view.resetPhysicalSize);

      const utcIso = '2026-12-12T14:05:31.000Z';
      final expectedStr = DateFormat('dd-MM-yyyy hh:mm:ss a').format(DateTime.parse(utcIso).toLocal());

      final order = OrderModel(
        id: '675af01234567890abcdef12',
        orderNumber: '20261212-193531-T2',
        tableNumber: 'T-2',
        orderType: OrderType.dineIn,
        items: [CartItemModel(item: sampleItem, quantity: 2)],
        subtotal: 440,
        taxAmount: 22,
        totalAmount: 462,
        paymentMethod: 'UPI',
        createdAt: utcIso,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('receipt_note_check'),
          home: Scaffold(
            body: ReceiptDialog(order: order, currency: '₹'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(expectedStr), findsOneWidget);
      expect(find.textContaining('2026-12-12T14:05:31'), findsNothing);
      expect(find.textContaining('Bill:'), findsNothing);
      expect(find.textContaining('Bill No'), findsNothing);
      expect(find.text('Invoice: #INV-20261212-193531-T2'), findsOneWidget);
    });

    test('BluetoothPrinterService builds thermal bill with local time and without Bill No', () async {
      const utcIso = '2026-12-12T14:05:31.000Z';
      final expectedStr = DateFormat('dd-MM-yyyy hh:mm:ss a').format(DateTime.parse(utcIso).toLocal());

      final order = OrderModel(
        id: '675af01234567890abcdef12',
        orderNumber: '20261212-193531-T2',
        tableNumber: 'T-2',
        orderType: OrderType.dineIn,
        items: [CartItemModel(item: sampleItem, quantity: 1)],
        subtotal: 220,
        taxAmount: 11,
        totalAmount: 231,
        paymentMethod: 'Cash',
        createdAt: utcIso,
      );

      final bytes = await BluetoothPrinterService().buildBillBytesForTest(
        order: order,
        restaurant: sampleRestaurant,
      );
      final text = _decodeEscPosPrintableText(bytes);

      expect(text, contains(expectedStr));
      expect(text, contains('Invoice: #INV-20261212-193531-T2'));
      expect(text, isNot(contains('Bill: #')));
      expect(text, isNot(contains('Bill No')));
    });
  });

  group('KotDialog & Thermal KOT local time and rendering', () {
    testWidgets('KotDialog displays local formatted timestamp, Delivery label, add-on qty and item note', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 900));
      addTearDown(tester.view.resetPhysicalSize);

      const utcIso = '2026-12-12T14:05:31.000Z';
      final expectedKotTime =
          DateFormat('dd-MM-yyyy,hh:mm:ss a').format(DateTime.parse(utcIso).toLocal()).toLowerCase();

      final order = OrderModel(
        id: '675af01234567890abcdef99',
        orderNumber: '20261212-193531-DL',
        orderType: OrderType.delivery,
        status: OrderStatus.preparing,
        items: [
          CartItemModel(
            item: sampleItem,
            quantity: 3,
            kotQuantity: 2,
            note: 'Extra spicy',
          ),
        ],
        subtotal: 660,
        taxAmount: 33,
        totalAmount: 693,
        createdAt: utcIso,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KotDialog(order: order, restaurantName: 'Moti Mahal'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('KOT (ADD-ON)'), findsOneWidget);
      expect(find.text(expectedKotTime), findsOneWidget);
      expect(find.text('Delivery'), findsNWidgets(2));
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('* Note: Extra spicy'), findsOneWidget);
    });

    test('BluetoothPrinterService builds KOT bytes with local time and safe named table label', () async {
      const utcIso = '2026-12-12T14:05:31.000Z';
      final expectedKotTime =
          DateFormat('dd-MM-yyyy,hh:mm:ss a').format(DateTime.parse(utcIso).toLocal()).toLowerCase();

      final order = OrderModel(
        id: '675af01234567890abcdef88',
        orderNumber: '20261212-193531-VIP',
        tableNumber: 'VIP',
        orderType: OrderType.dineIn,
        status: OrderStatus.preparing,
        items: [
          CartItemModel(
            item: sampleItem,
            quantity: 2,
            kotQuantity: 1,
            note: 'Less oil',
          ),
        ],
        subtotal: 440,
        taxAmount: 22,
        totalAmount: 462,
        createdAt: utcIso,
      );

      final bytes = await BluetoothPrinterService().buildKotBytesForTest(
        order: order,
        restaurant: sampleRestaurant,
        kotNumber: '12',
      );
      final text = _decodeEscPosPrintableText(bytes);

      expect(text, contains('KOT #12'));
      expect(text, contains('Dine In-VIP'));
      expect(text, isNot(contains('Dine In-Table 00')));
      expect(text, contains(expectedKotTime));
      expect(text, contains('+1'));
      expect(text, contains('* Note: Less oil'));
    });
  });

  group('Customer & Kitchen Notes (KOT prints notes, Bill omits notes)', () {
    test('OrderModel serializes and parses notes and fallback note keys', () {
      final order = OrderModel.fromJson({
        'id': 'ord_note_1',
        'orderNumber': '20261212-001',
        'specialInstructions': 'No onion, no garlic',
        'items': [
          {
            'item': sampleItem.toJson(),
            'quantity': 1,
            'notes': 'Extra crispy',
          },
        ],
        'subtotal': 220,
        'taxAmount': 11,
        'totalAmount': 231,
        'createdAt': '2026-12-12T14:05:31.000Z',
      });

      expect(order.notes, 'No onion, no garlic');
      expect(order.items.single.note, 'Extra crispy');
      expect(order.toJson()['notes'], 'No onion, no garlic');

      final cleared = order.copyWith(clearNotes: true);
      expect(cleared.notes, isNull);
    });

    test('Thermal KOT prints order note & item note while thermal Bill omits both', () async {
      final order = OrderModel(
        id: 'ORD-NOTE-PRINT-1',
        orderNumber: '20261212-193531-T5',
        orderType: OrderType.dineIn,
        tableNumber: '5',
        kotNumber: 7,
        notes: 'Make jain, no onion | Serve hot together',
        items: [
          CartItemModel(
            item: sampleItem,
            quantity: 2,
            kotQuantity: 1,
            note: 'Less oil',
          ),
        ],
        subtotal: 440,
        taxAmount: 22,
        totalAmount: 462,
        paymentMethod: 'UPI',
        createdAt: '2026-12-12T14:05:31.000Z',
      );

      final kotBytes = await BluetoothPrinterService().buildKotBytesForTest(
        order: order,
        restaurant: sampleRestaurant,
        kotNumber: '7',
      );
      final kotText = _decodeEscPosPrintableText(kotBytes);

      expect(kotText, contains('CUSTOMER NOTE:'));
      expect(kotText, contains('Make jain, no onion'));
      expect(kotText, contains('Serve hot together'));
      expect(kotText, contains('* Note: Less oil'));

      final billBytes = await BluetoothPrinterService().buildBillBytesForTest(
        order: order,
        restaurant: sampleRestaurant,
      );
      final billText = _decodeEscPosPrintableText(billBytes);

      expect(billText, isNot(contains('CUSTOMER NOTE')));
      expect(billText, isNot(contains('Make jain')));
      expect(billText, isNot(contains('Serve hot together')));
      expect(billText, isNot(contains('Less oil')));
    });

    testWidgets('KotDialog displays/edits order note and passes edited note on print while ReceiptDialog omits notes', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 960));
      addTearDown(tester.view.resetPhysicalSize);

      final order = OrderModel(
        id: 'ORD-NOTE-UI-1',
        orderNumber: '20261212-888',
        orderType: OrderType.dineIn,
        tableNumber: '3',
        notes: 'Keep mild spicy',
        items: [
          CartItemModel(
            item: sampleItem,
            quantity: 1,
            kotQuantity: 0,
            note: 'No coriander',
          ),
        ],
        subtotal: 220,
        taxAmount: 11,
        totalAmount: 231,
        createdAt: '2026-12-12T14:05:31.000Z',
      );

      OrderModel? printedOrder;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KotDialog(
              order: order,
              restaurantName: 'Moti Mahal',
              onPrintKot: (updated) async {
                printedOrder = updated;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CUSTOMER NOTE'), findsOneWidget);
      expect(find.text('Keep mild spicy'), findsOneWidget);
      expect(find.text('* Note: No coriander'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Keep extra hot');
      await tester.tap(find.text('Print KOT'));
      await tester.pumpAndSettle();

      expect(printedOrder?.notes, 'Keep extra hot');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('receipt_note_check'),
          home: Scaffold(
            body: ReceiptDialog(order: order, currency: '₹'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Keep mild spicy'), findsNothing);
      expect(find.textContaining('No coriander'), findsNothing);
    });

    testWidgets('Storefront size/variant is not duplicated as a KOT item note alongside customer note', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 960));
      addTearDown(tester.view.resetPhysicalSize);

      final sizedCartItem = StorefrontCartItem(
        uid: 'pizza_large_1',
        item: sampleItem.copyWith(name: 'Double Cheese Pizza'),
        selectedSize: const ProductSizeOption(
          id: 'large',
          name: 'Large',
          description: '',
          price: 420,
        ),
        quantity: 1,
      ).toCartItemModel();

      expect(sizedCartItem.item.name, 'Double Cheese Pizza (Large)');
      expect(sizedCartItem.note, isNull);

      final sizedWithNote = StorefrontCartItem(
        uid: 'pizza_large_2',
        item: sampleItem.copyWith(name: 'Double Cheese Pizza'),
        selectedSize: const ProductSizeOption(
          id: 'large',
          name: 'Large',
          description: '',
          price: 420,
        ),
        instructions: 'Crispy base',
        quantity: 1,
      ).toCartItemModel();
      expect(sizedWithNote.note, 'Crispy base');
      expect(sizedWithNote.kotDisplayNote, 'Crispy base');

      // Legacy payloads carrying "(Large)" in cartItem.note should still omit "* Note: (Large)"
      final legacyOrder = OrderModel(
        id: 'ORD-261212-4508',
        orderNumber: 'ORD-261212-4508',
        orderType: OrderType.dineIn,
        tableNumber: '07',
        kotNumber: 1,
        notes: 'make i tandoori',
        items: [
          CartItemModel(
            item: sampleItem.copyWith(name: 'Double Cheese Pizza (Large)'),
            quantity: 1,
            note: '(Large)',
          ),
        ],
        subtotal: 420,
        taxAmount: 21,
        totalAmount: 441,
        createdAt: '2026-12-12T16:18:17.000Z',
      );

      final kotBytes = await BluetoothPrinterService().buildKotBytesForTest(
        order: legacyOrder,
        restaurant: sampleRestaurant,
        kotNumber: '1',
      );
      final kotText = _decodeEscPosPrintableText(kotBytes);

      expect(kotText, contains('Double Cheese Pizza'));
      expect(kotText, contains('(Large)'));
      expect(kotText, isNot(contains('* Note:')));
      expect(kotText, contains('CUSTOMER NOTE:'));
      expect(kotText, contains('make i tandoori'));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KotDialog(order: legacyOrder, restaurantName: 'Pizza 47'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Double Cheese Pizza (Large)'), findsOneWidget);
      expect(find.text('* Note: (Large)'), findsNothing);
      expect(find.text('make i tandoori'), findsOneWidget);
    });
  });
}
