import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/core/models/printer_settings_model.dart';
import 'package:apna_pos/core/network/api_endpoints.dart';
import 'package:apna_pos/core/services/printer_settings_service.dart';
import 'package:apna_pos/core/services/printer_socket_client.dart';
import 'package:apna_pos/core/utils/printer_routing_algorithms.dart';
import 'package:apna_pos/features/settings/printer_settings_screen.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

class _FakePrinterSocketClient extends PrinterSocketClient {
  final List<String> localIps;
  final Set<String> reachableHosts;
  final Set<String> lowPaperHosts;
  final List<(String host, int port, List<int> bytes)> sentPayloads = [];
  bool failAllWrites = false;

  _FakePrinterSocketClient({
    this.localIps = const ['192.168.1.50'],
    Set<String>? reachableHosts,
    Set<String>? lowPaperHosts,
  })  : reachableHosts = reachableHosts ?? {'192.168.1.101', '192.168.1.103'},
        lowPaperHosts = lowPaperHosts ?? const {};

  @override
  Future<List<String>> getLocalIpv4Addresses() async => localIps;

  @override
  Future<NetworkPrinterProbeResult> probeEndpoint(
    String host, {
    int port = 9100,
    Duration timeout = const Duration(milliseconds: 280),
    bool queryStatus = false,
  }) async {
    final ok = reachableHosts.contains(host);
    return NetworkPrinterProbeResult(
      host: host,
      port: port,
      reachable: ok,
      latencyMs: ok ? 14 : null,
      lowPaper: ok && queryStatus ? lowPaperHosts.contains(host) : null,
    );
  }

  @override
  Future<bool> sendBytes(
    String host, {
    required int port,
    required List<int> bytes,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (failAllWrites || !reachableHosts.contains(host)) return false;
    sentPayloads.add((host, port, List<int>.from(bytes)));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Printer Algorithms & ESC/POS Status', () {
    test('IPv4 validation, port bounds, and /24 subnet candidate generation', () {
      expect(PrinterDiscoveryAlgorithms.isValidIpv4('192.168.1.101'), isTrue);
      expect(PrinterDiscoveryAlgorithms.isValidIpv4('256.168.1.1'), isFalse);
      expect(PrinterDiscoveryAlgorithms.isValidIpv4('not-an-ip'), isFalse);
      expect(PrinterDiscoveryAlgorithms.isValidPort(9100), isTrue);
      expect(PrinterDiscoveryAlgorithms.isValidPort(0), isFalse);
      expect(PrinterDiscoveryAlgorithms.isValidPort(70000), isFalse);

      final candidates = PrinterDiscoveryAlgorithms.buildSubnetProbeTargets(
        ['192.168.1.50'],
        priorityIps: ['10.0.0.15', '192.168.1.101'],
        maxHostsPerSubnet: 10,
      );
      expect(candidates.first, '10.0.0.15');
      expect(candidates[1], '192.168.1.101');
      expect(candidates.contains('192.168.1.50'), isFalse);
      expect(candidates.toSet().length, candidates.length);
    });

    test('mergeAndRank deduplicates canonical endpoints and preserves saved metadata', () {
      const mpt = PrinterDevice(
        id: 'net:192.168.1.101:9100',
        name: 'MPT-II',
        transport: PrinterTransport.network,
        address: '192.168.1.101',
        paperWidth: ThermalPaperWidth.mm80,
        status: PrinterConnectionStatus.available,
        isSaved: true,
        printCountSinceRollReset: 12,
      );
      const fireBoltt = PrinterDevice(
        id: 'bt:33:0e:a1:0b:a2:1b',
        name: 'FireBoltt 094',
        transport: PrinterTransport.bluetooth,
        address: '33:0E:A1:0B:A2:1B',
        status: PrinterConnectionStatus.connected,
      );

      final discoveredLanDuplicate = PrinterDevice(
        id: 'net:192.168.1.101:9100',
        name: 'LAN Thermal (192.168.1.101)',
        transport: PrinterTransport.network,
        address: '192.168.1.101',
        status: PrinterConnectionStatus.available,
        lastLatencyMs: 9,
      );

      final ranked = PrinterDiscoveryAlgorithms.mergeAndRank(
        existing: [mpt],
        discovered: [discoveredLanDuplicate, fireBoltt],
        assignments: const PrinterAssignmentMap(billPrinterId: 'net:192.168.1.101:9100'),
      );

      expect(ranked.length, 2);
      // Connected device ranks above disconnected assigned device
      expect(ranked.first.id, 'bt:33:0e:a1:0b:a2:1b');
      // Saved paperWidth & print counter preserved when discovered again
      final mergedMpt = ranked.last;
      expect(mergedMpt.paperWidth, ThermalPaperWidth.mm80);
      expect(mergedMpt.printCountSinceRollReset, 12);
      expect(mergedMpt.lastLatencyMs, 9);
    });

    test('resolveRoute honors role assignment, fallback chain, and autoReconnect flag', () {
      const billDev = PrinterDevice(
        id: 'net:192.168.1.101:9100',
        name: 'MPT-II',
        transport: PrinterTransport.network,
        address: '192.168.1.101',
        status: PrinterConnectionStatus.connected,
      );
      const kotDev = PrinterDevice(
        id: 'net:192.168.1.103:9100',
        name: 'D-Air 8',
        transport: PrinterTransport.network,
        address: '192.168.1.103',
        status: PrinterConnectionStatus.available,
        isSaved: true,
      );

      final cfgAuto = const PrinterSettingsConfig(
        printers: [billDev, kotDev],
        assignments: PrinterAssignmentMap(
          billPrinterId: 'net:192.168.1.101:9100',
          kotPrinterId: 'net:192.168.1.103:9100',
        ),
        autoReconnect: true,
      );

      final billRoute = PrinterRoutingAlgorithms.resolveRoute(
        role: PrinterRole.bill,
        config: cfgAuto,
      );
      expect(billRoute.primary?.id, billDev.id);
      expect(billRoute.usedFallback, isFalse);

      // KOT picks its assigned available printer while autoReconnect is ON
      final kotRoute = PrinterRoutingAlgorithms.resolveRoute(
        role: PrinterRole.kot,
        config: cfgAuto,
      );
      expect(kotRoute.primary?.id, kotDev.id);
      expect(kotRoute.usedFallback, isFalse);

      // Report unassigned -> falls back to Bill Printer cleanly
      final reportRoute = PrinterRoutingAlgorithms.resolveRoute(
        role: PrinterRole.report,
        config: cfgAuto,
      );
      expect(reportRoute.primary?.id, billDev.id);
      expect(reportRoute.usedFallback, isTrue);

      // With autoReconnect OFF, disconnected KOT falls back to connected Bill printer
      final cfgManual = cfgAuto.copyWith(autoReconnect: false);
      final kotManual = PrinterRoutingAlgorithms.resolveRoute(
        role: PrinterRole.kot,
        config: cfgManual,
      );
      expect(kotManual.primary?.id, billDev.id);
      expect(kotManual.usedFallback, isTrue);
    });

    test('PrintQueueAlgorithms computes truncated exponential backoff & partitions due jobs', () {
      expect(PrintQueueAlgorithms.computeNextRetryDelay(0), const Duration(seconds: 5));
      expect(PrintQueueAlgorithms.computeNextRetryDelay(1), const Duration(seconds: 10));
      expect(PrintQueueAlgorithms.computeNextRetryDelay(2), const Duration(seconds: 20));
      expect(PrintQueueAlgorithms.computeNextRetryDelay(10), const Duration(seconds: 300));

      final now = DateTime(2026, 12, 5, 10, 0);
      final due = PrintQueueJob(
        id: 'due',
        role: PrinterRole.kot,
        title: 'KOT #1',
        payloadBase64: base64Encode([1, 2, 3]),
        createdAt: now.subtract(const Duration(minutes: 1)),
        nextRetryAt: now.subtract(const Duration(seconds: 5)),
      );
      final future = PrintQueueJob(
        id: 'future',
        role: PrinterRole.bill,
        title: 'Bill #2',
        payloadBase64: base64Encode([4, 5]),
        createdAt: now,
        nextRetryAt: now.add(const Duration(seconds: 30)),
      );
      final exhausted = due.copyWith(attempts: 5);

      final normal = PrintQueueAlgorithms.partitionDrainable([due, future, exhausted], now);
      expect(normal.ready.map((j) => j.id).toList(), ['due']);
      expect(normal.deferred.length, 2);

      final forced = PrintQueueAlgorithms.partitionDrainable(
        [due, future, exhausted],
        now,
        forceRetryAll: true,
      );
      expect(forced.ready.length, 3);
    });

    test('ESC/POS DLE EOT 4 parser distinguishes normal, near-end, paper-end, invalid bytes', () {
      expect(PrinterHardwareStatusParser.parsePaperSensorByte(0x12), (nearEnd: false, paperEnd: false));
      expect(PrinterHardwareStatusParser.parsePaperSensorByte(0x1E), (nearEnd: true, paperEnd: false));
      expect(PrinterHardwareStatusParser.parsePaperSensorByte(0x72), (nearEnd: false, paperEnd: true));
      expect(PrinterHardwareStatusParser.parsePaperSensorByte(0xFF), isNull);
    });
  });

  group('PrinterSettingsService Dynamic API, Discovery & Print Queue', () {
    test('discovers LAN + Bluetooth, adds IP printer, dispatches print & drains retry queue', () async {
      final apiCalls = <String>[];
      final socket = _FakePrinterSocketClient(
        localIps: const ['192.168.1.50'],
        reachableHosts: {'192.168.1.101', '192.168.1.103'},
      );

      final svc = PrinterSettingsService.createForTest(
        socketClient: socket,
        btScan: () async => [
          BluetoothInfo(name: 'FireBoltt 094', macAdress: '33:0E:A1:0B:A2:1B'),
        ],
        btWriteBytes: (_) async => !socket.failAllWrites,
        apiGet: (path) async {
          apiCalls.add('GET $path');
          return {
            'data': {
              'printers': [
                {
                  'id': 'net:192.168.1.101:9100',
                  'name': 'MPT-II',
                  'transport': 'network',
                  'address': '192.168.1.101',
                  'port': 9100,
                  'paperWidthMm': 80,
                },
              ],
              'assignments': {'billPrinterId': 'net:192.168.1.101:9100'},
              'autoReconnect': true,
              'printQueueEnabled': true,
              'lowPaperAlertEnabled': true,
              'lowPaperRollThreshold': 2,
            }
          };
        },
        apiPut: (path, {data}) async {
          apiCalls.add('PUT $path');
          return {'success': true};
        },
        apiPost: (path, {data}) async {
          apiCalls.add('POST $path');
          return {'success': true};
        },
        apiDelete: (path) async {
          apiCalls.add('DELETE $path');
          return {'success': true};
        },
      );

      await svc.initialize(triggerDiscovery: true);
      expect(apiCalls, contains('GET ${ApiEndpoints.printerSettings}'));
      expect(svc.printers.any((p) => p.name == 'MPT-II'), isTrue);
      expect(svc.printers.any((p) => p.name == 'FireBoltt 094'), isTrue);
      expect(svc.printers.any((p) => p.address == '192.168.1.103'), isTrue);

      // Connect to MPT-II LAN printer & assign to KOT
      final mpt = svc.printers.firstWhere((p) => p.address == '192.168.1.101');
      final connOk = await svc.connectPrinter(mpt);
      expect(connOk, isTrue);
      expect(svc.connectedCount, 1);

      await svc.assignRole(PrinterRole.kot, mpt.id);
      expect(apiCalls, contains('PUT ${ApiEndpoints.printerAssignments}'));

      // Dispatch raw ESC/POS bytes succeeds & increments print counter -> triggers threshold low paper alert at 2 prints
      final printOk1 = await svc.sendTestPrint(device: mpt, restaurantName: 'Pizza 47');
      expect(printOk1, isTrue);
      expect(socket.sentPayloads.length, 1);
      expect(apiCalls, contains('POST ${ApiEndpoints.printerTestPrint}'));

      // Force socket failure -> job queues automatically for retry
      socket.failAllWrites = true;
      final queuedDispatch = await svc.dispatchEscPosBytes(
        role: PrinterRole.kot,
        title: 'KOT #101',
        bytes: [0x1B, 0x40, 65],
      );
      expect(queuedDispatch, isFalse);
      expect(svc.pendingQueueCount, 1);

      // Restore printer connectivity & drain queue -> delivers queued KOT!
      socket.failAllWrites = false;
      final drained = await svc.drainPrintQueue(forceRetryAll: true);
      expect(drained, 1);
      expect(svc.pendingQueueCount, 0);
      expect(socket.sentPayloads.length, 2);
      expect(svc.lowPaperWarningMessage, isNotNull);
    });
  });

  group('PrinterSettingsScreen Neumorphic UI Widget Tests', () {
    testWidgets(
      'renders exact No Printer Connected layout cleanly at mobile & narrow widths with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final socket = _FakePrinterSocketClient();
        final testService = PrinterSettingsService.createForTest(
          socketClient: socket,
          btScan: () async => [
            BluetoothInfo(name: 'FireBoltt 094', macAdress: '33:0E:A1:0B:A2:1B'),
          ],
          initialConfig: const PrinterSettingsConfig(
            printers: [
              PrinterDevice(
                id: 'net:192.168.1.101:9100',
                name: 'MPT-II',
                transport: PrinterTransport.network,
                address: '192.168.1.101',
                status: PrinterConnectionStatus.available,
              ),
              PrinterDevice(
                id: 'bt:33:0e:a1:0b:a2:1b',
                name: 'FireBoltt 094',
                transport: PrinterTransport.bluetooth,
                address: '33:0E:A1:0B:A2:1B',
                status: PrinterConnectionStatus.available,
              ),
              PrinterDevice(
                id: 'net:192.168.1.103:9100',
                name: 'D-Air 8',
                transport: PrinterTransport.network,
                address: '192.168.1.103',
                status: PrinterConnectionStatus.available,
              ),
            ],
            assignments: PrinterAssignmentMap(
              billPrinterId: 'net:192.168.1.101:9100',
            ),
          ),
        );

        final previewKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: previewKey,
              child: PrinterSettingsScreen(service: testService),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Printer Settings'), findsOneWidget);
        expect(find.text('No Printer Connected'), findsOneWidget);
        expect(find.text('Quick Setup'), findsOneWidget);
        expect(find.text('Add / Connect Printer'), findsOneWidget);
        expect(find.text('Bluetooth'), findsOneWidget);
        expect(find.text('Network (IP)'), findsOneWidget);
        expect(find.text('USB / OTG'), findsOneWidget);
        expect(find.text('Auto Scan'), findsOneWidget);
        expect(find.text('MPT-II'), findsWidgets);
        expect(find.text('FireBoltt 094'), findsOneWidget);
        expect(find.text('D-Air 8'), findsOneWidget);
        expect(find.text('Printer Assignment'), findsOneWidget);
        expect(find.text('Bill Printer'), findsOneWidget);
        expect(find.text('KOT Printer'), findsOneWidget);
        expect(find.text('Report Printer'), findsOneWidget);
        expect(find.text('More Settings'), findsOneWidget);
        expect(find.text('Our Recommendation'), findsOneWidget);
        expect(find.text('Add Printer'), findsOneWidget);
        expect(tester.takeException(), isNull);

        const previewOut = String.fromEnvironment('PRINTER_PREVIEW_OUT');
        if (previewOut.isNotEmpty) {
          await tester.runAsync(() async {
            final ctx = previewKey.currentContext;
            if (ctx != null) {
              await precacheImage(
                const AssetImage('assets/images/printer_hero_3d.png'),
                ctx,
              );
              await precacheImage(
                const AssetImage('assets/images/printer_shop_3d.png'),
                ctx,
              );
            }
          });
          await tester.pump();
          await tester.runAsync(() async {
            final boundary = previewKey.currentContext?.findRenderObject()
                as RenderRepaintBoundary?;
            if (boundary != null) {
              final image = await boundary.toImage(pixelRatio: 2.0);
              final byteData =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              if (byteData != null) {
                File(previewOut).writeAsBytesSync(byteData.buffer.asUint8List());
              }
            }
          });
        }

        // Tap Connect on first printer -> live status transitions to Connected!
        await tester.tap(find.text('Connect').first);
        await tester.pumpAndSettle();

        expect(find.text('1 Printer Connected'), findsOneWidget);
        expect(find.text('Test Print'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wraps sections cleanly on 300px compact viewport without overflow and uses compact scale',
      (tester) async {
        tester.view.physicalSize = const Size(300, 680);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final testService = PrinterSettingsService.createForTest(
          socketClient: _FakePrinterSocketClient(),
          initialConfig: const PrinterSettingsConfig(
            printers: [
              PrinterDevice(
                id: 'net:192.168.1.101:9100',
                name: 'MPT-II Thermal Receipt Counter',
                transport: PrinterTransport.network,
                address: '192.168.1.101',
                status: PrinterConnectionStatus.connected,
              ),
              PrinterDevice(
                id: 'bt:33:0e:a1:0b:a2:1b',
                name: 'FireBoltt 094',
                transport: PrinterTransport.bluetooth,
                address: '33:0E:A1:0B:A2:1B',
                status: PrinterConnectionStatus.available,
              ),
            ],
            assignments: PrinterAssignmentMap(
              billPrinterId: 'net:192.168.1.101:9100',
              kotPrinterId: 'bt:33:0e:a1:0b:a2:1b',
              reportPrinterId: 'net:192.168.1.101:9100',
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(home: PrinterSettingsScreen(service: testService)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Wrap), findsWidgets);
        final headerText = tester.widget<Text>(find.text('Printer Settings'));
        expect(headerText.style?.fontSize, lessThanOrEqualTo(18.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports adding a LAN printer manually via Add Printer modal & assigning roles',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final socket = _FakePrinterSocketClient(
          reachableHosts: {'192.168.1.120'},
        );
        final testService = PrinterSettingsService.createForTest(
          socketClient: socket,
        );

        await tester.pumpWidget(
          MaterialApp(home: PrinterSettingsScreen(service: testService)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add Printer'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Printer Name (Optional)'),
          'Kitchen Thermal',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Static IP Address *'),
          '192.168.1.120',
        );
        await tester.tap(find.text('Save & Connect IP Printer'));
        await tester.pumpAndSettle();

        expect(find.text('Kitchen Thermal'), findsWidgets);
        expect(find.text('1 Printer Connected'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'curved header, smaller printer art, hides Available badge, aligns Connect beside name, and preserves dark text inside dark MaterialApp',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final testService = PrinterSettingsService.createForTest(
          socketClient: _FakePrinterSocketClient(),
          initialConfig: const PrinterSettingsConfig(
            printers: [
              PrinterDevice(
                id: 'bt:fd:02:c8:2a:88:95',
                name: 'Airdopes 138 Pro',
                transport: PrinterTransport.bluetooth,
                address: 'FD:02:C8:2A:88:95',
                status: PrinterConnectionStatus.available,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: PrinterSettingsScreen(service: testService),
          ),
        );
        await tester.pumpAndSettle();

        // Available status pill must NOT be shown; Connect sits beside printer name on same band.
        expect(find.text('Available'), findsNothing);
        final nameRect = tester.getRect(find.text('Airdopes 138 Pro'));
        final connectRect = tester.getRect(find.text('Connect').first);
        expect(connectRect.left, greaterThan(nameRect.right - 1));
        expect(
          (connectRect.center.dy - nameRect.center.dy).abs(),
          lessThan(28.0),
        );

        // Header curves bottom corners and keeps the 3D printer graphic compact (<= 56px).
        final printerHeroImg = find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName == 'assets/images/printer_hero_3d.png',
        );
        expect(printerHeroImg, findsWidgets);
        final heroSize = tester.getSize(printerHeroImg.first);
        expect(heroSize.width, lessThanOrEqualTo(56.0));
        expect(heroSize.height, lessThanOrEqualTo(56.0));

        // Open Assign Printers by Role modal inside dark MaterialApp & verify dark visible option texts.
        await tester.ensureVisible(find.text('Printer Assignment'));
        await tester.tap(find.text('Printer Assignment'));
        await tester.pumpAndSettle();

        expect(find.text('Assign Printers by Role'), findsOneWidget);
        final hints = tester.widgetList<Text>(find.text('Auto / Use Connected Printer')).toList();
        expect(hints.length, 3);
        for (final hintText in hints) {
          expect(hintText.style?.color, isNotNull);
          expect(hintText.style!.color, isNot(Colors.white));
          expect(hintText.style!.color!.computeLuminance(), lessThan(0.35));
        }

        final closeButton =
            tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close_rounded));
        expect((closeButton.icon as Icon).color, const Color(0xFF0D172A));

        // Open first role dropdown menu and confirm popup menu options are rendered on-stage with dark visible ink.
        expect(find.text('Auto / Any Connected Printer'), findsNothing);
        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();
        final menuOptionTexts = tester
            .widgetList<Text>(find.text('Auto / Any Connected Printer'))
            .toList();
        expect(menuOptionTexts, hasLength(1));
        expect(menuOptionTexts.first.style?.color, const Color(0xFF0D172A));
        expect(tester.takeException(), isNull);
      },
    );

    test('ensureInitialized hydrates saved KOT route from SharedPreferences cleanly', () async {
      final savedConfig = const PrinterSettingsConfig(
        autoReconnect: true,
        printers: [
          PrinterDevice(
            id: 'net:192.168.1.188:9100',
            name: 'Kitchen LAN',
            transport: PrinterTransport.network,
            address: '192.168.1.188',
            port: 9100,
            paperWidth: ThermalPaperWidth.mm80,
            status: PrinterConnectionStatus.available,
            isSaved: true,
          ),
        ],
        assignments: PrinterAssignmentMap(kotPrinterId: 'net:192.168.1.188:9100'),
      );
      SharedPreferences.setMockInitialValues({
        'printer_settings_config_v1': jsonEncode(savedConfig.toJson()),
      });

      final svc = PrinterSettingsService();
      await svc.ensureInitialized();

      final kotRoute = svc.resolveRouteForRole(PrinterRole.kot);
      expect(kotRoute.primary, isNotNull);
      expect(kotRoute.primary?.id, 'net:192.168.1.188:9100');
      expect(svc.resolvePaperSize(PrinterRole.kot), PaperSize.mm80);
    });
  });
}
