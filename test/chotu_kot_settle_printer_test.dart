import 'dart:convert';

import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/models/restaurant_model.dart';
import 'package:apna_pos/core/network/api_client.dart';
import 'package:apna_pos/core/services/bluetooth_printer_service.dart';
import 'package:apna_pos/core/services/chotu_service.dart';
import 'package:apna_pos/core/services/speech_recognition_service.dart';
import 'package:apna_pos/features/pos/widgets/chotu_voice_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _KotSettleFixtureAdapter implements HttpClientAdapter {
  int healthChecks = 0;
  final turns = <Map<String, dynamic>>[];
  Map<String, dynamic> Function(Map<String, dynamic> request)? turnHandler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.method == 'GET') {
      healthChecks++;
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'geminiConfigured': false,
            'automationAgent': {'enabled': true, 'available': true},
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    final req = Map<String, dynamic>.from(
      options.data is String
          ? jsonDecode(options.data as String) as Map
          : options.data as Map,
    );
    turns.add(req);
    final payload = turnHandler?.call(req) ??
        {'status': 'completed', 'intent': 'SEND_KOT', 'chotuMessage': 'KOT ready.'};
    return ResponseBody.fromString(
      jsonEncode({'data': payload}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final chotu = ChotuService();
  final speech = SpeechRecognitionService();
  final printer = BluetoothPrinterService();
  final db = DatabaseService();
  final dio = ApiClient().dio;

  late HttpClientAdapter originalAdapter;
  late List<Interceptor> originalInterceptors;
  late _KotSettleFixtureAdapter adapter;
  var businessIdx = 0;

  setUpAll(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (_) async => null,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        if (call.method == 'create') {
          final player = (call.arguments as Map)['playerId'];
          messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$player'),
            (_) async => null,
          );
        }
        return null;
      },
    );
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (call) async => call.method == 'requestPermissions' ? {7: 1} : 1,
        );
    SharedPreferences.setMockInitialValues({});
    originalAdapter = dio.httpClientAdapter;
    originalInterceptors = List<Interceptor>.from(dio.interceptors);
    dio.interceptors.clear();
    adapter = _KotSettleFixtureAdapter();
    dio.httpClientAdapter = adapter;

    db.currentUser = null;
    db.restaurant = RestaurantModel(
      id: 'kot-settle-${businessIdx++}',
      name: 'Test Kitchen',
      tagline: '',
      phone: '',
      address: '',
      cuisineType: 'Indian',
      enableChotuVoice: true,
    );
    db.tables = [];
    db.orders = [
      OrderModel(
        id: 'ord-t5',
        orderNumber: 'ORD-5',
        tableNumber: 'Table 5',
        items: [
          CartItemModel(
            item: MenuItemModel(
              id: 'm1',
              name: 'Butter Naan',
              description: '',
              price: 40,
              category: 'Breads',
            ),
            quantity: 2,
          ),
        ],
        subtotal: 80,
        taxAmount: 4,
        totalAmount: 84,
        createdAt: DateTime.now().toIso8601String(),
        status: OrderStatus.preparing,
      ),
    ];
    printer.testAutoPrintIsConnected = null;
    printer.testAutoPrintKot = null;
    speech.reset();
    chotu.startConversation(tableNumber: '5');
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          null,
        );
    printer.testAutoPrintIsConnected = null;
    printer.testAutoPrintKot = null;
    speech.reset();
    dio.httpClientAdapter = originalAdapter;
    dio.interceptors.addAll(originalInterceptors);
  });

  group('Chotu speech normalization & KOT phrase matching', () {
    test('normalizes Hindi & STT phonetic variants for KOT and settle', () {
      expect(ChotuService.normalizeSpeechText('kot nikal do').toLowerCase(), 'kot nikal do');
      expect(ChotuService.normalizeSpeechText('coat nikal do').toLowerCase(), 'kot nikal do');
      expect(ChotuService.normalizeSpeechText('caught print karo').toLowerCase(), 'kot print karo');
      expect(ChotuService.normalizeSpeechText('केओटी निकाल दो').toLowerCase(), 'kot nikal do');
      expect(ChotuService.normalizeSpeechText('setal kar do').toLowerCase(), 'settle kar do');
      expect(ChotuService.normalizeSpeechText('2 chocolate shake').toLowerCase(), '2 chocolate shake');
    });

    test('identifies KOT print phrases and ignores negations', () {
      expect(ChotuService.isKotPrintPhrase('kot nikal do'), isTrue);
      expect(ChotuService.isKotPrintPhrase('coat nikal do'), isTrue);
      expect(ChotuService.isKotPrintPhrase('केओटी निकाल दो'), isTrue);
      expect(ChotuService.isKotPrintPhrase('table 5 ka kot'), isTrue);
      expect(ChotuService.isKotPrintPhrase('kot mat print karo'), isFalse);
      expect(ChotuService.isKotPrintPhrase('butter naan add karo'), isFalse);
    });
  });

  group('Connected printer KOT printing & health caching', () {
    test('prints KOT on connected printer when user says "kot nikal do"', () async {
      OrderModel? printedOrder;
      printer.testAutoPrintIsConnected = () async => true;
      printer.testAutoPrintKot = (order, _, _) async {
        printedOrder = order;
        return true;
      };
      adapter.turnHandler = (_) => {
        'status': 'completed',
        'intent': 'SEND_KOT',
        'tableNumber': '5',
        'printJobs': [],
        'chotuMessage': 'KOT record ready hai.',
      };

      final result = await chotu.processAutomationTurn(
        speechText: 'kot nikal do',
        tableNumber: '5',
      );

      expect(result?['status'], 'completed');
      expect(result?['kotPrinted'], isTrue);
      expect(printedOrder?.tableNumber, 'Table 5');
      expect(result?['chotuMessage'], contains('connected printer par print ho gaya'));
    });

    test('reports disconnected printer clearly when "kot nikal do" has no active printer', () async {
      printer.testAutoPrintIsConnected = () async => false;
      adapter.turnHandler = (_) => {
        'status': 'completed',
        'intent': 'SEND_KOT',
        'tableNumber': '5',
        'printJobs': [],
        'chotuMessage': 'KOT record ready hai.',
      };

      final result = await chotu.processAutomationTurn(
        speechText: 'coat nikal do',
        tableNumber: '5',
      );

      expect(result?['status'], 'completed');
      expect(result?['kotPrinted'], isFalse);
      expect(result?['printerNotConnected'], isTrue);
      expect(result?['chotuMessage'], contains('koi printer connected nahi hai'));
    });

    test('caches healthy check within same business and refreshes when forced', () async {
      expect(await chotu.checkBackendHealth(), isTrue);
      expect(await chotu.checkBackendHealth(), isTrue);
      expect(adapter.healthChecks, 1);

      expect(await chotu.checkBackendHealth(force: true), isTrue);
      expect(adapter.healthChecks, 2);
    });
  });

  group('Redesigned ChotuVoiceSheet layout & confirmation pills', () {
    testWidgets('hides removed sections, centers mic, and dispatches confirmation pills', (tester) async {
      printer.testAutoPrintIsConnected = () async => true;
      printer.testAutoPrintKot = (_, _, _) async => true;
      adapter.turnHandler = (req) {
        final text = (req['text'] ?? '').toString().toLowerCase();
        if (text.contains('kot')) {
          return {
            'status': 'completed',
            'intent': 'SEND_KOT',
            'tableNumber': '5',
            'printJobs': [],
            'chotuMessage': 'KOT ready hai.',
          };
        }
        if (text == 'settle cash') {
          return {
            'status': 'needs_confirmation',
            'intent': 'COMPLETE_ORDER',
            'pending': 'payment',
            'chotuMessage': 'Cash se poora bill Rs 84.00 receive hua? Verify karke boliye: haan confirm, ya cancel.',
          };
        }
        return {
          'status': 'completed',
          'intent': 'COMPLETE_ORDER',
          'chotuMessage': 'Cash payment record ho gaya. Order complete hai.',
        };
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ChotuVoiceSheet(tableNumber: '5')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Removed header subtitle & idle quick chips stay absent
      expect(find.text('Printer Ready'), findsNothing);
      expect(find.text('No Printer Connected'), findsNothing);
      expect(find.text('KOT Nikal Do'), findsNothing);
      expect(find.text('Bill Banao'), findsNothing);
      expect(find.text('Settle Cash'), findsNothing);
      expect(find.text('Settle UPI'), findsNothing);

      // Microphone button is horizontally centered inside the panel
      final panelRect = tester.getRect(find.byKey(const ValueKey('chotu-glass-panel')));
      final micRect = tester.getRect(find.byKey(const ValueKey('chotu-microphone')));
      expect((micRect.center.dx - panelRect.center.dx).abs(), lessThan(2.0));

      // Dispatching KOT command prints cleanly on connected printer
      await tester.enterText(find.byKey(const ValueKey('chotu-order-input')), 'kot nikal do');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(adapter.turns.last['text'], 'kot nikal do');
      expect(find.text('Printed on connected printer'), findsOneWidget);

      // Settle command surfaces contextual Confirm Payment pill
      await tester.enterText(find.byKey(const ValueKey('chotu-order-input')), 'settle cash');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Confirm Payment'), findsOneWidget);
      await tester.tap(find.text('Confirm Payment'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(adapter.turns.last['text'], 'haan confirm');
      expect(find.text('Cash payment record ho gaya. Order complete hai.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
