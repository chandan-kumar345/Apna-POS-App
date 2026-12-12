import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/models/table_model.dart';
import 'package:apna_pos/core/models/user_model.dart';
import 'package:apna_pos/core/services/bluetooth_printer_service.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/pos/pos_register_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MenuItemModel _item(String id, String name, double price, {String category = 'Main'}) {
  return MenuItemModel(
    id: id,
    productId: id,
    name: name,
    category: category,
    price: price,
    description: '',
    isAvailable: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    BluetoothPrinterService().testAutoPrintIsConnected = null;
    BluetoothPrinterService().testAutoPrintKot = null;
    db = DatabaseService();
    await db.init();
    db.stopAutoSync();

    db.currentUser = UserModel(
      id: 'owner_tqr_1',
      name: 'Owner',
      email: 'owner@apnapos.com',
      phone: '9999999999',
      role: 'Owner',
      pin: '1234',
      restaurantId: 'rest_tqr_1',
    );

    db.restaurant = RestaurantModel(
      id: 'rest_tqr_1',
      name: 'Table QR Cafe',
      tagline: '',
      phone: '9876543210',
      address: 'Main Street',
      cuisineType: 'Cafe',
      currencySymbol: '₹',
      billingType: 'Non-GST',
      posViewMode: 'without_image',
    );

    db.categories = ['Pizza', 'Drinks'];
    db.tables = [
      TableModel(id: 'tbl_1', tableNumber: 1, name: 'Table 01', floor: 'Ground Floor'),
      TableModel(id: 'tbl_2', tableNumber: 2, name: 'Table 02', floor: 'Ground Floor'),
    ];
    db.orders = [];
    db.menuItems = [
      _item('65f000000000000000000001', 'Paneer Pizza', 250, category: 'Pizza'),
      _item('65f000000000000000000002', 'Cold Coffee', 120, category: 'Drinks'),
      _item('65f000000000000000000003', 'Margherita Pizza', 200, category: 'Pizza'),
    ];
    db.clearTableCartAndFree('Table 01', syncToBackend: false, notify: false);
    db.clearTableCartAndFree('Table 02', syncToBackend: false, notify: false);
  });

  tearDown(() {
    BluetoothPrinterService().testAutoPrintIsConnected = null;
    BluetoothPrinterService().testAutoPrintKot = null;
    db.stopAutoSync();
    SocketService().disconnect();
    NetworkService().dispose();
  });

  test(
    'table_items_added auto-prints only newly added delta KOT once and marks kotQuantity',
    () async {
      final pizza = db.menuItems[0];
      final initialOrder = OrderModel(
        id: '65f100000000000000000101',
        orderNumber: 'ORD-TQR-101',
        tableNumber: 'T01',
        orderType: OrderType.dineIn,
        status: OrderStatus.preparing,
        orderSource: 'storefront',
        kotNumber: 1,
        items: [
          CartItemModel(item: pizza, quantity: 1, kotQuantity: 1),
        ],
        subtotal: 250,
        taxAmount: 0,
        totalAmount: 250,
        createdAt: DateTime.now().toIso8601String(),
        isSynced: true,
      );
      db.orders = [initialOrder];
      db.tables[0] = db.tables[0].copyWith(
        status: TableStatus.runningKot,
        currentOrderId: initialOrder.id,
        activeOrderNumber: initialOrder.orderNumber,
        activeOrderTotal: 250,
        activeItemCount: 1,
      );
      db.setLiveTableCart('Table 01', initialOrder.items, total: 250, notifyImmediately: false);

      int kotPrintCount = 0;
      List<CartItemModel> printedPendingSnapshot = [];
      BluetoothPrinterService().testAutoPrintIsConnected = () async => true;
      BluetoothPrinterService().testAutoPrintKot = (order, restaurant, kotNumber) async {
        kotPrintCount++;
        printedPendingSnapshot = order.items
            .where((i) => i.hasPendingKot)
            .map((i) => i.clone())
            .toList();
        return true;
      };

      final payload = {
        'orderId': initialOrder.id,
        'orderNumber': initialOrder.orderNumber,
        'tableNumber': 'T01',
        'status': 'preparing',
        'kotNumber': 2,
        'kotBatchKey': 'batch-round-2',
        'addedItems': [
          {'productId': pizza.id, 'name': 'Paneer Pizza', 'price': 250, 'quantity': 1},
          {'productId': db.menuItems[1].id, 'name': 'Cold Coffee', 'price': 120, 'quantity': 2},
        ],
        'order': {
          '_id': initialOrder.id,
          'orderNumber': initialOrder.orderNumber,
          'tableNumber': 'T01',
          'orderType': 'dineIn',
          'orderSource': 'storefront',
          'status': 'preparing',
          'kotNumber': 2,
          'subtotal': 740,
          'taxAmount': 0,
          'totalAmount': 740,
          'items': [
            {
              'productId': pizza.id,
              'name': 'Paneer Pizza',
              'price': 250,
              'quantity': 2,
              'kotQuantity': 1,
              'foodType': 'veg',
            },
            {
              'productId': db.menuItems[1].id,
              'name': 'Cold Coffee',
              'price': 120,
              'quantity': 2,
              'kotQuantity': 0,
              'foodType': 'beverage',
            },
          ],
        },
      };

      // Simulate duplicate socket notifications (table_items_added + order:updated for same batch)
      SocketService().onTableItemsAdded?.call(payload);
      SocketService().onOrderUpdated?.call(payload);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(kotPrintCount, 1);
      expect(printedPendingSnapshot, hasLength(2));
      expect(
        printedPendingSnapshot.firstWhere((i) => i.item.name == 'Paneer Pizza').pendingKotQuantity,
        1,
      );
      expect(
        printedPendingSnapshot.firstWhere((i) => i.item.name == 'Cold Coffee').pendingKotQuantity,
        2,
      );

      final updatedOrder = db.orders.firstWhere((o) => o.id == initialOrder.id);
      expect(updatedOrder.totalAmount, 740);
      expect(updatedOrder.items.every((i) => i.kotQuantity == i.quantity), isTrue);

      final liveCart = db.getLiveTableCart('Table 01');
      expect(liveCart, hasLength(2));
      expect(liveCart.firstWhere((i) => i.item.name == 'Cold Coffee').quantity, 2);
    },
  );

  test(
    'preserves unprinted local POS additions when remote table_items_added arrives',
    () async {
      final pizza = db.menuItems[0];
      final coffee = db.menuItems[1];
      final margherita = db.menuItems[2];

      final initialOrder = OrderModel(
        id: '65f100000000000000000102',
        orderNumber: 'ORD-TQR-102',
        tableNumber: 'Table 01',
        orderType: OrderType.dineIn,
        status: OrderStatus.preparing,
        orderSource: 'storefront',
        kotNumber: 1,
        items: [CartItemModel(item: pizza, quantity: 1, kotQuantity: 1)],
        subtotal: 250,
        taxAmount: 0,
        totalAmount: 250,
        createdAt: DateTime.now().toIso8601String(),
        isSynced: true,
      );
      db.orders = [initialOrder];
      db.tables[0] = db.tables[0].copyWith(
        status: TableStatus.runningKot,
        currentOrderId: initialOrder.id,
        activeOrderNumber: initialOrder.orderNumber,
        activeOrderTotal: 250,
      );

      // Merchant taps Margherita Pizza in POS (not yet KOT printed)
      db.setLiveTableCart(
        'Table 01',
        [
          CartItemModel(item: pizza, quantity: 1, kotQuantity: 1),
          CartItemModel(item: margherita, quantity: 1, kotQuantity: 0),
        ],
        total: 450,
        preserveLocalPosDraft: true,
      );

      // Background table update must NOT wipe merchant's unprinted addition
      SocketService().onTableUpdated?.call(
        db.tables[0].copyWith(activeOrderTotal: 250),
      );
      expect(db.getLiveTableCart('Table 01'), hasLength(2));

      // Customer concurrently adds Cold Coffee via Table QR
      SocketService().onTableItemsAdded?.call({
        'orderId': initialOrder.id,
        'orderNumber': initialOrder.orderNumber,
        'tableNumber': 'Table 01',
        'status': 'preparing',
        'kotNumber': 2,
        'kotBatchKey': 'batch-concurrent-2',
        'addedItems': [
          {'productId': coffee.id, 'name': 'Cold Coffee', 'price': 120, 'quantity': 1},
        ],
        'order': {
          '_id': initialOrder.id,
          'orderNumber': initialOrder.orderNumber,
          'tableNumber': 'Table 01',
          'orderType': 'dineIn',
          'orderSource': 'storefront',
          'status': 'preparing',
          'kotNumber': 2,
          'subtotal': 370,
          'totalAmount': 370,
          'items': [
            {
              'productId': pizza.id,
              'name': 'Paneer Pizza',
              'price': 250,
              'quantity': 1,
              'kotQuantity': 1,
            },
            {
              'productId': coffee.id,
              'name': 'Cold Coffee',
              'price': 120,
              'quantity': 1,
              'kotQuantity': 0,
            },
          ],
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final mergedLiveCart = db.getLiveTableCart('Table 01');
      expect(mergedLiveCart.map((i) => i.item.name), containsAll([
        'Paneer Pizza',
        'Cold Coffee',
        'Margherita Pizza',
      ]));
    },
  );

  testWidgets(
    'POS cart screen & open cart modal update live on Table QR orders and allow merchant to add products',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PosRegisterScreen(
            initialTable: 'Table 01',
            initialOrderType: OrderType.dineIn,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('View Cart'), findsNothing);

      // 1. Customer places Table QR Round 1 on Table 01 -> POS updates dynamically
      final pizza = db.menuItems[0];
      final coffee = db.menuItems[1];
      final orderR1 = OrderModel(
        id: '65f100000000000000000201',
        orderNumber: 'ORD-LIVE-201',
        tableNumber: 'T01',
        orderType: OrderType.dineIn,
        status: OrderStatus.preparing,
        orderSource: 'storefront',
        kotNumber: 1,
        items: [CartItemModel(item: pizza, quantity: 1, kotQuantity: 1)],
        subtotal: 250,
        taxAmount: 0,
        totalAmount: 250,
        createdAt: DateTime.now().toIso8601String(),
        isSynced: true,
      );
      SocketService().onOrderCreated?.call(orderR1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('1 Item Added'), findsOneWidget);
      expect(find.textContaining('250'), findsWidgets);

      // 2. Open POS Cart Modal and verify Paneer Pizza is listed
      await tester.tap(find.text('View Cart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Paneer Pizza'), findsWidgets);

      // 3. While Cart Modal is OPEN, customer adds Cold Coffee via Table QR
      SocketService().onTableItemsAdded?.call({
        'orderId': orderR1.id,
        'orderNumber': orderR1.orderNumber,
        'tableNumber': 'T01',
        'status': 'preparing',
        'kotNumber': 2,
        'kotBatchKey': 'live-modal-r2',
        'addedItems': [
          {'productId': coffee.id, 'name': 'Cold Coffee', 'price': 120, 'quantity': 1},
        ],
        'order': {
          '_id': orderR1.id,
          'orderNumber': orderR1.orderNumber,
          'tableNumber': 'T01',
          'orderType': 'dineIn',
          'orderSource': 'storefront',
          'status': 'preparing',
          'kotNumber': 2,
          'subtotal': 370,
          'totalAmount': 370,
          'items': [
            {
              'productId': pizza.id,
              'name': 'Paneer Pizza',
              'price': 250,
              'quantity': 1,
              'kotQuantity': 1,
            },
            {
              'productId': coffee.id,
              'name': 'Cold Coffee',
              'price': 120,
              'quantity': 1,
              'kotQuantity': 0,
            },
          ],
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Open cart modal updated dynamically with Cold Coffee & ₹370 total!
      expect(find.text('Cold Coffee'), findsWidgets);
      expect(find.textContaining('370'), findsWidgets);

      // Close Cart Modal and let merchant tap Add for Margherita Pizza on POS
      await tester.tapAt(const Offset(20, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('Add').last);
      await tester.pump();

      expect(find.text('3 Items Added'), findsOneWidget);
      expect(find.textContaining('570'), findsWidgets);
    },
  );
}
