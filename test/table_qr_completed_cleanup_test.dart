import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/table_model.dart';
import 'package:apna_pos/features/tables/table_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pizzaItem = MenuItemModel(
    id: 'prod_pizza_445',
    name: 'Farmhouse Pizza',
    description: '',
    price: 445.0,
    category: 'Pizza',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    db.orders.clear();
    db.tables = [
      TableModel(
        id: 'tbl_1',
        tableNumber: 1,
        name: 'T-1',
        floor: 'Ground Floor',
        status: TableStatus.free,
      ),
      TableModel(
        id: 'tbl_2',
        tableNumber: 2,
        name: 'T-2',
        floor: 'Ground Floor',
        status: TableStatus.free,
      ),
    ];
    db.clearTableCartAndFree('T-1', syncToBackend: false);
    db.clearTableCartAndFree('T-2', syncToBackend: false);
  });

  test('TableModel.fromJson ignores stale currentOrderTotal when table is free', () {
    final model = TableModel.fromJson({
      'id': 'tbl_1',
      'tableNumber': 1,
      'name': 'T-1',
      'floor': 'Ground Floor',
      'status': 'free',
      'currentOrderId': 'ord_stale',
      'currentOrderNumber': 'ONL-445',
      'currentOrderTotal': 445,
      'activeItemCount': 1,
      'occupiedSince': '2026-12-06T08:00:00Z',
    });

    expect(model.status, TableStatus.free);
    expect(model.activeOrderTotal, 0.0);
    expect(model.activeItemCount, 0);
    expect(model.activeOrderNumber, isNull);
    expect(model.currentOrderId, isNull);
    expect(model.occupiedSince, isNull);
  });

  test('Completing a Table QR order clears aliased cart items and total across all table keys', () {
    final db = DatabaseService();
    final qrOrder = OrderModel(
      id: 'ord_qr_445',
      orderNumber: 'ONL-445',
      tableNumber: 'Table 1',
      orderSource: 'storefront',
      items: [CartItemModel(item: pizzaItem, quantity: 1)],
      subtotal: 445.0,
      taxAmount: 0.0,
      totalAmount: 445.0,
      createdAt: DateTime.now().toIso8601String(),
      status: OrderStatus.preparing,
    );

    db.orders.add(qrOrder);
    // Simulate Table QR items/total stored under mismatched alias keys ('1', 'Table 1').
    db.setLiveTableCart(
      '1',
      [CartItemModel(item: pizzaItem, quantity: 1)],
      total: 445.0,
      notifyImmediately: false,
    );
    db.setLiveCartTotal('Table 1', 445.0);

    expect(db.getLiveTableCart('T-1'), hasLength(1));
    expect(db.getLiveCartTotal('T-1'), 445.0);

    db.updateOrderStatusLocally(qrOrder.id, OrderStatus.completed);

    final t1 = db.tables.firstWhere((t) => t.tableNumber == 1);
    expect(t1.status, TableStatus.free);
    expect(t1.activeOrderTotal, 0.0);
    expect(db.getLiveCartTotal('T-1'), 0.0);
    expect(db.getLiveCartTotal('1'), 0.0);
    expect(db.getLiveCartTotal('Table 1'), 0.0);
    expect(db.getLiveTableCart('T-1'), isEmpty);
    expect(db.getLiveTableCart('1'), isEmpty);
    expect(db.getLiveTableCart('Table 1'), isEmpty);
  });

  test('Free table never returns orphaned alias live cart items or totals', () {
    final db = DatabaseService();
    // Simulate legacy cache loaded directly while table row itself is already Free.
    db.setLiveTableCart(
      'Table 1',
      [CartItemModel(item: pizzaItem, quantity: 1)],
      total: 445.0,
      notifyImmediately: false,
    );
    db.tables[0] = TableModel(
      id: 'tbl_1',
      tableNumber: 1,
      name: 'T-1',
      floor: 'Ground Floor',
      status: TableStatus.free,
    );

    expect(db.getLiveCartTotal('T-1'), 0.0);
    expect(db.getLiveTableCart('T-1'), isEmpty);
  });

  testWidgets('Free table card never renders stale ₹445 pill while occupied table renders its total', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = DatabaseService();
    db.tables = [
      TableModel(
        id: 'tbl_1',
        tableNumber: 1,
        name: 'T-1',
        floor: 'Ground Floor',
        status: TableStatus.free,
        activeOrderTotal: 445.0,
      ),
      TableModel(
        id: 'tbl_2',
        tableNumber: 2,
        name: 'T-2',
        floor: 'Ground Floor',
        status: TableStatus.occupied,
        activeOrderTotal: 320.0,
      ),
    ];
    db.setLiveCartTotal('1', 445.0);
    db.setLiveCartTotal('T-2', 320.0);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TableManagementScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('T-1'), findsOneWidget);
    expect(find.textContaining('445'), findsNothing);
    expect(find.text('T-2'), findsOneWidget);
    expect(find.textContaining('320'), findsOneWidget);
  });
}
