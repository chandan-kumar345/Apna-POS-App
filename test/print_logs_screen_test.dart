import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/print_log_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/services/print_log_service.dart';
import 'package:apna_pos/features/pos/receipt_dialog.dart';
import 'package:apna_pos/features/settings/print_logs_screen.dart';

import 'support/campaign_test_fonts.dart';

class _FakePrintLogService extends PrintLogService {
  List<PrintLogModel> logsToReturn;
  bool shouldThrow;
  String? lastPeriod;
  String? lastSearch;
  String? lastPrintType;

  _FakePrintLogService({
    required this.logsToReturn,
    this.shouldThrow = false,
  });

  @override
  Future<List<PrintLogModel>> fetchPrintLogs({
    int page = 1,
    int limit = 50,
    String? period,
    String? startDate,
    String? endDate,
    String? orderNumber,
    String? paymentStatus,
    String? orderStatus,
    String? printType,
    String? search,
  }) async {
    lastPeriod = period;
    lastSearch = search;
    lastPrintType = printType;
    if (shouldThrow) {
      throw Exception('Network unavailable');
    }
    if (search != null && search.trim().isNotEmpty) {
      final q = search.trim().toLowerCase();
      return logsToReturn.where((log) {
        return (log.customerName ?? '').toLowerCase().contains(q) ||
            (log.tableNumber ?? '').toLowerCase().contains(q) ||
            log.orderNumber.toLowerCase().contains(q) ||
            log.printedBy.toLowerCase().contains(q);
      }).toList();
    }
    return logsToReturn;
  }
}

List<PrintLogModel> _sampleLogs() => [
      PrintLogModel(
        id: 'log_1',
        orderId: 'ord_1',
        orderNumber: 'VOID-T1-001',
        printType: 'clear_cart',
        orderStatus: 'cancelled',
        paymentStatus: 'voided',
        paymentMethod: 'voided',
        subtotal: 309,
        taxAmount: 31,
        totalAmount: 340,
        orderType: 'dineIn',
        tableNumber: 'T-1',
        customerName: 'Chandan',
        items: [
          PrintLogItemModel(
            productId: 'p_1',
            name: 'Achari Paneer Pizza',
            price: 309,
            quantity: 1,
            totalPrice: 309,
          ),
        ],
        printedBy: 'Manager',
        notes: 'Cleared Cart & Freed Table via Manager Security PIN',
        createdAt: '2026-11-29T19:34:00.000',
      ),
      PrintLogModel(
        id: 'log_2',
        orderId: 'ord_2',
        orderNumber: 'VOID-T2-002',
        printType: 'clear_cart',
        orderStatus: 'cancelled',
        paymentStatus: 'voided',
        paymentMethod: 'voided',
        subtotal: 339,
        taxAmount: 41,
        totalAmount: 380,
        orderType: 'dineIn',
        tableNumber: 'T-2',
        customerName: 'chand',
        items: [
          PrintLogItemModel(
            productId: 'p_2',
            name: 'Chicken Sausage Pizza',
            price: 339,
            quantity: 1,
            totalPrice: 339,
          ),
        ],
        printedBy: 'Manager',
        notes: 'Cleared Cart & Freed Table via Manager Security PIN',
        createdAt: '2026-11-29T07:44:00.000',
      ),
      PrintLogModel(
        id: 'log_3',
        orderId: 'ord_3',
        orderNumber: 'VOID-T1-003',
        printType: 'clear_cart',
        orderStatus: 'cancelled',
        paymentStatus: 'voided',
        paymentMethod: 'voided',
        subtotal: 648,
        totalAmount: 648,
        orderType: 'dineIn',
        tableNumber: 'T-1',
        customerName: 'unknown 🙁',
        items: [
          PrintLogItemModel(
            productId: 'p_2',
            name: 'Chicken Sausage Pizza',
            price: 339,
            quantity: 1,
            totalPrice: 339,
          ),
          PrintLogItemModel(
            productId: 'p_1',
            name: 'Achari Paneer Pizza',
            price: 309,
            quantity: 1,
            totalPrice: 309,
          ),
        ],
        printedBy: 'Manager',
        notes: 'Cleared Cart & Freed Table via Manager Security PIN',
        createdAt: '2026-11-28T18:59:00.000',
      ),
    ];

void main() {
  setUpAll(loadCampaignTestFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    await db.init();
    await db.updateRestaurantProfile(
      RestaurantModel(
        id: 'rest_1',
        name: 'Pizza 47',
        tagline: 'Hot & Fresh',
        phone: '+91 9876543210',
        address: '123 Main Street',
        cuisineType: 'Pizza',
        currencySymbol: '₹',
      ),
    );
  });

  testWidgets('renders redesigned header, printer graphic, search/filter row, and log cards without overflow', (tester) async {
    for (final viewportSize in const [Size(360, 800), Size(412, 915)]) {
      tester.view.physicalSize = viewportSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeService = _FakePrintLogService(logsToReturn: _sampleLogs());

      await tester.pumpWidget(
        MaterialApp(
          home: PrintLogsScreen(printLogService: fakeService),
        ),
      );
      await tester.pumpAndSettle();

      // Verify both status tags sit cleanly side-by-side on one single line
      final voidedRect = tester.getRect(find.text('VOIDED').first);
      final clearedRect = tester.getRect(find.text('Cart Cleared').first);
      expect((voidedRect.center.dy - clearedRect.center.dy).abs(), lessThan(2.0));
      expect(voidedRect.right, lessThan(clearedRect.left));

      expect(find.text('Print Logs'), findsOneWidget);
      expect(find.text('Cleared Cart & Voided Order History'), findsOneWidget);
      expect(find.byType(PrintLogsPrinterGraphic), findsOneWidget);
      expect(
        find.text('Search Order #, Customer, Table, Staff...'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);

      expect(find.text('Dine-In (T-1)'), findsNWidgets(2));
      expect(find.text('Dine-In (T-2)'), findsOneWidget);
      expect(find.text('VOIDED'), findsNWidgets(3));
      expect(find.text('Cart Cleared'), findsNWidgets(3));
      expect(find.text('Chandan'), findsOneWidget);
      expect(find.text('chand'), findsOneWidget);
      expect(find.text('unknown 🙁'), findsOneWidget);
      expect(find.text('Achari Paneer Pizza'), findsNWidgets(2));
      expect(find.text('Chicken Sausage Pizza'), findsNWidgets(2));
      expect(find.text('Cleared Total'), findsNWidgets(3));
      expect(find.text('₹ 340'), findsOneWidget);
      expect(find.text('₹ 380'), findsOneWidget);
      expect(find.text('₹ 648'), findsOneWidget);
      expect(find.text('Snapshot'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('supports search input, period filter bottom sheet, and opening snapshot dialog', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fakeService = _FakePrintLogService(logsToReturn: _sampleLogs());

    await tester.pumpWidget(
      MaterialApp(
        home: PrintLogsScreen(printLogService: fakeService),
      ),
    );
    await tester.pumpAndSettle();

    // Open Snapshot dialog from first card
    await tester.tap(find.text('Snapshot').first);
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptDialog), findsOneWidget);

    // Dismiss dialog by tapping outside
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Open period filter sheet and pick Today
    await tester.tap(find.byIcon(Icons.filter_alt_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Filter Print Logs'), findsOneWidget);

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(fakeService.lastPeriod, 'Today');
    expect(find.text('Today'), findsOneWidget);

    // Search filters logs via debounced fetch
    await tester.enterText(find.byType(TextField), 'Chandan');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pumpAndSettle();
    expect(fakeService.lastSearch, 'Chandan');
    expect(find.text('Dine-In (T-1)'), findsOneWidget);
    expect(find.text('Dine-In (T-2)'), findsNothing);
  });

  testWidgets('renders empty state and error retry state cleanly', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final emptyService = _FakePrintLogService(logsToReturn: []);
    await tester.pumpWidget(
      MaterialApp(home: PrintLogsScreen(printLogService: emptyService)),
    );
    await tester.pumpAndSettle();
    expect(find.text('No cleared cart logs found'), findsOneWidget);

    final errorService =
        _FakePrintLogService(logsToReturn: [], shouldThrow: true);
    await tester.pumpWidget(
      MaterialApp(home: PrintLogsScreen(printLogService: errorService)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Failed to load print logs'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    errorService.shouldThrow = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No cleared cart logs found'), findsOneWidget);
  });
}
