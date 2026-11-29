import 'dart:async';
import 'dart:convert';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/table_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/security/secure_storage_service.dart';
import 'package:apna_pos/core/services/network_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/features/tables/table_management_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CoalescingTestAdapter implements HttpClientAdapter {
  int ordersFetchCount = 0;
  int meFetchCount = 0;
  Completer<void>? gate;
  final List<String> orderSearches = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/orders')) {
      if (options.queryParameters.containsKey('search')) {
        orderSearches.add(options.queryParameters['search'].toString());
      } else {
        ordersFetchCount++;
      }
      if (gate != null && !gate!.isCompleted) {
        await gate!.future;
      }
      return ResponseBody.fromString(
        jsonEncode({'success': true, 'data': {'orders': []}}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    if (options.path.endsWith('/auth/me')) {
      meFetchCount++;
      if (gate != null && !gate!.isCompleted) {
        await gate!.future;
      }
      return ResponseBody.fromString(
        jsonEncode({
          'success': true,
          'data': {
            'user': {'id': 'u1', 'name': 'Owner', 'email': 'o@test.com', 'role': 'Owner'},
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': {}}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final dio = ApiClient().dio;
  final db = DatabaseService();
  late HttpClientAdapter oldAdapter;
  late List<Interceptor> oldInterceptors;
  late _CoalescingTestAdapter adapter;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (_) async => null);
    await db.init();
    db.stopAutoSync();
    await SecureStorageService().saveAccessToken('perf-test-token');
    oldAdapter = dio.httpClientAdapter;
    oldInterceptors = List.of(dio.interceptors);
    dio.interceptors.clear(keepImplyContentTypeInterceptor: false);
    dio.httpClientAdapter = adapter = _CoalescingTestAdapter();
    db.orders = [];
    db.tables = [];
  });

  tearDown(() async {
    db.stopAutoSync();
    await SecureStorageService().clearAll();
    dio.httpClientAdapter = oldAdapter;
    dio.interceptors.clear(keepImplyContentTypeInterceptor: false);
    dio.interceptors.addAll(oldInterceptors);
    SocketService().disconnect();
    NetworkService().dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, null);
  });

  test('normalizeTableIdentifier and isSameTable handle variants consistently with cache', () {
    expect(normalizeTableIdentifier('Table 01'), 'table_1');
    expect(normalizeTableIdentifier('T-1'), 'table_1');
    expect(normalizeTableIdentifier('T 01'), 'table_1');
    expect(isSameTable('Table 01', 't-1'), isTrue);
    expect(isSameTable('Table 01', 't-1'), isTrue);
    expect(isSameTable('VIP Lounge', 'vip   lounge'), isTrue);
    expect(isSameTable('T-2', 'T-12'), isFalse);
  });

  test('saveOrdersToPrefs bounds archived terminal orders while preserving active & unsynced orders', () async {
    final List<OrderModel> mixedOrders = [];
    for (int i = 0; i < 650; i++) {
      mixedOrders.add(
        OrderModel(
          id: 'done_$i',
          orderNumber: 'ORD-D-$i',
          items: const [],
          subtotal: 100,
          taxAmount: 5,
          totalAmount: 105,
          status: OrderStatus.completed,
          isPaid: true,
          isSynced: true,
          createdAt: DateTime(2026, 11, 1).add(Duration(minutes: i)).toIso8601String(),
        ),
      );
    }
    mixedOrders.add(
      OrderModel(
        id: 'active_1',
        orderNumber: 'ORD-ACTIVE-1',
        items: const [],
        subtotal: 200,
        taxAmount: 10,
        totalAmount: 210,
        status: OrderStatus.preparing,
        isSynced: true,
        createdAt: '2026-10-01T10:00:00Z',
      ),
    );
    mixedOrders.add(
      OrderModel(
        id: 'unsynced_1',
        orderNumber: 'ORD-UNSYNCED-1',
        items: const [],
        subtotal: 150,
        taxAmount: 0,
        totalAmount: 150,
        status: OrderStatus.completed,
        isPaid: true,
        isSynced: false,
        createdAt: '2026-10-01T09:00:00Z',
      ),
    );

    db.orders = mixedOrders;
    await db.saveOrdersToPrefs(immediate: true);

    expect(db.orders.any((o) => o.id == 'active_1'), isTrue);
    expect(db.orders.any((o) => o.id == 'unsynced_1'), isTrue);
    expect(db.orders.length, 602);
  });

  test('concurrent syncWithBackend and syncOrdersOnly calls coalesce cleanly', () async {
    adapter.gate = Completer<void>();

    final syncFutures = [
      db.syncWithBackend(),
      db.syncWithBackend(),
      db.syncWithBackend(),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 20));
    adapter.gate!.complete();
    await Future.wait(syncFutures);
    expect(adapter.meFetchCount, 1);
    expect(adapter.ordersFetchCount, 1);

    adapter.ordersFetchCount = 0;
    adapter.gate = Completer<void>();
    final orderSyncFutures = [
      db.syncOrdersOnly(),
      db.syncOrdersOnly(),
      db.syncOrdersOnly(),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 20));
    adapter.gate!.complete();
    await Future.wait(orderSyncFutures);
    expect(adapter.ordersFetchCount, 1);
  });

  test('stale unresolvable orders respect search cooldown across rapid syncs', () async {
    db.orders = [
      OrderModel(
        id: 'local_only_1',
        orderNumber: 'ORD-MISSING-99',
        items: const [],
        subtotal: 100,
        taxAmount: 0,
        totalAmount: 100,
        status: OrderStatus.pending,
        createdAt: '2026-11-29T10:00:00Z',
      ),
    ];

    await db.syncOrdersOnly();
    await db.syncOrdersOnly();
    expect(adapter.orderSearches.where((s) => s == 'ORD-MISSING-99').length, 1);
  });

  testWidgets('LiveTableDurationBadge unsubscribes ticker when hidden by TickerMode', (tester) async {
    final occupiedTable = TableModel(
      id: 't1',
      tableNumber: 1,
      name: 'T-1',
      status: TableStatus.occupied,
      occupiedSince: DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
    );

    Widget buildHost(bool visible) => MaterialApp(
          home: TickerMode(
            enabled: visible,
            child: Scaffold(
              body: LiveTableDurationBadge(table: occupiedTable),
            ),
          ),
        );

    await tester.pumpWidget(buildHost(true));
    final initialTick = TableClockTicker.instance.tickNotifier.value;
    await tester.pump(const Duration(seconds: 2));
    expect(TableClockTicker.instance.tickNotifier.value, greaterThan(initialTick));

    await tester.pumpWidget(buildHost(false));
    final tickWhenHidden = TableClockTicker.instance.tickNotifier.value;
    await tester.pump(const Duration(seconds: 4));
    expect(TableClockTicker.instance.tickNotifier.value, tickWhenHidden);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
