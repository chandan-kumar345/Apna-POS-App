import 'dart:async';
import 'dart:convert';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/printer_settings_model.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../utils/printer_routing_algorithms.dart';
import 'printer_socket_client.dart';
import 'windows_printer_service.dart';

typedef ApiGetFn = Future<dynamic> Function(String path);
typedef ApiPutFn = Future<dynamic> Function(String path, {dynamic data});
typedef ApiPostFn = Future<dynamic> Function(String path, {dynamic data});
typedef ApiDeleteFn = Future<dynamic> Function(String path);
typedef BluetoothScanFn = Future<List<BluetoothInfo>> Function();
typedef BluetoothConnectFn = Future<bool> Function(BluetoothInfo device);
typedef BluetoothDisconnectFn = Future<bool> Function();
typedef BluetoothIsConnectedFn = Future<bool> Function();
typedef BluetoothWriteBytesFn = Future<bool> Function(List<int> bytes);
typedef WindowsScanFn = Future<List<WindowsPrinterInfo>> Function();
typedef WindowsSaveDefaultFn = Future<void> Function(String name, {String portName});
typedef WindowsPrintBytesFn = Future<bool> Function(
  WindowsPrinterInfo printer,
  List<int> bytes, {
  String docName,
});

/// Central dynamic service for Printer Settings UI, REST API sync, multi-transport
/// hardware discovery (Bluetooth, LAN TCP :9100, USB/Windows), role-based routing
/// (Bill / KOT / Report), low-paper telemetry, and exponential-backoff Print Queue.
class PrinterSettingsService extends ChangeNotifier {
  static final PrinterSettingsService _instance = PrinterSettingsService._internal();
  factory PrinterSettingsService() => _instance;

  static const String _prefConfigKey = 'printer_settings_config_v1';
  static const String _prefQueueKey = 'printer_settings_queue_v1';

  final PrinterSocketClient _socketClient;
  final WindowsPrinterService _windowsService;

  final ApiGetFn? _apiGetOverride;
  final ApiPutFn? _apiPutOverride;
  final ApiPostFn? _apiPostOverride;
  final ApiDeleteFn? _apiDeleteOverride;
  final BluetoothScanFn? _btScanOverride;
  final BluetoothConnectFn? _btConnectOverride;
  final BluetoothDisconnectFn? _btDisconnectOverride;
  final BluetoothIsConnectedFn? _btIsConnectedOverride;
  final BluetoothWriteBytesFn? _btWriteBytesOverride;
  final WindowsScanFn? _winScanOverride;
  final WindowsSaveDefaultFn? _winSaveDefaultOverride;
  final WindowsPrintBytesFn? _winPrintBytesOverride;
  final bool _enableBackgroundTimers;

  PrinterSettingsConfig _config = const PrinterSettingsConfig();
  List<PrintQueueJob> _queue = const [];
  PrinterTransport? _selectedTransportFilter;
  bool _initialized = false;
  bool _isLoading = false;
  bool _isScanning = false;
  bool _isSyncing = false;
  bool _isDrainingQueue = false;
  String? _scanStageMessage;
  String? _lastError;
  String? _lowPaperWarningMessage;
  int _scanEpoch = 0;
  Timer? _autoReconnectTimer;
  Future<void>? _ensureInitFuture;

  PrinterSettingsService._internal()
      : _socketClient = PrinterSocketClient(),
        _windowsService = WindowsPrinterService(),
        _apiGetOverride = null,
        _apiPutOverride = null,
        _apiPostOverride = null,
        _apiDeleteOverride = null,
        _btScanOverride = null,
        _btConnectOverride = null,
        _btDisconnectOverride = null,
        _btIsConnectedOverride = null,
        _btWriteBytesOverride = null,
        _winScanOverride = null,
        _winSaveDefaultOverride = null,
        _winPrintBytesOverride = null,
        _enableBackgroundTimers = true;

  /// Creates an isolated instance for deterministic unit and widget tests.
  @visibleForTesting
  factory PrinterSettingsService.createForTest({
    PrinterSettingsConfig initialConfig = const PrinterSettingsConfig(),
    List<PrintQueueJob> initialQueue = const [],
    PrinterSocketClient? socketClient,
    WindowsPrinterService? windowsService,
    ApiGetFn? apiGet,
    ApiPutFn? apiPut,
    ApiPostFn? apiPost,
    ApiDeleteFn? apiDelete,
    BluetoothScanFn? btScan,
    BluetoothConnectFn? btConnect,
    BluetoothDisconnectFn? btDisconnect,
    BluetoothIsConnectedFn? btIsConnected,
    BluetoothWriteBytesFn? btWriteBytes,
    WindowsScanFn? winScan,
    WindowsSaveDefaultFn? winSaveDefault,
    WindowsPrintBytesFn? winPrintBytes,
  }) {
    final instance = PrinterSettingsService._testInternal(
      socketClient: socketClient ?? PrinterSocketClient(),
      windowsService: windowsService ?? WindowsPrinterService(),
      apiGet: apiGet ?? (_) async => null,
      apiPut: apiPut ?? (_, {data}) async => {'success': true},
      apiPost: apiPost ?? (_, {data}) async => {'success': true},
      apiDelete: apiDelete ?? (_) async => {'success': true},
      btScan: btScan ?? () async => const [],
      btConnect: btConnect ?? (_) async => true,
      btDisconnect: btDisconnect ?? () async => true,
      btIsConnected: btIsConnected ?? () async => false,
      btWriteBytes: btWriteBytes ?? (_) async => true,
      winScan: winScan ?? () async => const [],
      winSaveDefault: winSaveDefault ?? (_, {portName = ''}) async {},
      winPrintBytes: winPrintBytes ?? (_, _, {docName = ''}) async => true,
    );
    instance._config = initialConfig;
    instance._queue = List<PrintQueueJob>.unmodifiable(initialQueue);
    instance._initialized = true;
    return instance;
  }

  PrinterSettingsService._testInternal({
    required this._socketClient,
    required this._windowsService,
    ApiGetFn? apiGet,
    ApiPutFn? apiPut,
    ApiPostFn? apiPost,
    ApiDeleteFn? apiDelete,
    BluetoothScanFn? btScan,
    BluetoothConnectFn? btConnect,
    BluetoothDisconnectFn? btDisconnect,
    BluetoothIsConnectedFn? btIsConnected,
    BluetoothWriteBytesFn? btWriteBytes,
    WindowsScanFn? winScan,
    WindowsSaveDefaultFn? winSaveDefault,
    WindowsPrintBytesFn? winPrintBytes,
  })  : _apiGetOverride = apiGet,
        _apiPutOverride = apiPut,
        _apiPostOverride = apiPost,
        _apiDeleteOverride = apiDelete,
        _btScanOverride = btScan,
        _btConnectOverride = btConnect,
        _btDisconnectOverride = btDisconnect,
        _btIsConnectedOverride = btIsConnected,
        _btWriteBytesOverride = btWriteBytes,
        _winScanOverride = winScan,
        _winSaveDefaultOverride = winSaveDefault,
        _winPrintBytesOverride = winPrintBytes,
        _enableBackgroundTimers = false;

  PrinterSettingsConfig get config => _config;
  List<PrinterDevice> get printers => _config.printers;
  List<PrinterDevice> get filteredPrinters {
    final filter = _selectedTransportFilter;
    if (filter == null) return _config.printers;
    return _config.printers.where((p) => p.transport == filter).toList(growable: false);
  }

  List<PrinterDevice> get connectedPrinters => _config.connectedPrinters;
  int get connectedCount => _config.connectedPrinters.length;
  PrinterAssignmentMap get assignments => _config.assignments;
  List<PrintQueueJob> get queue => _queue;
  int get pendingQueueCount => _queue.length;
  PrinterTransport? get selectedTransportFilter => _selectedTransportFilter;
  bool get isLoading => _isLoading;
  bool get isScanning => _isScanning;
  bool get isSyncing => _isSyncing;
  bool get isDrainingQueue => _isDrainingQueue;
  String? get scanStageMessage => _scanStageMessage;
  String? get lastError => _lastError;
  String? get lowPaperWarningMessage => _lowPaperWarningMessage;

  Future<dynamic> _apiGet(String path) =>
      _apiGetOverride != null ? _apiGetOverride(path) : ApiClient().get(path);

  Future<dynamic> _apiPut(String path, {dynamic data}) =>
      _apiPutOverride != null
          ? _apiPutOverride(path, data: data)
          : ApiClient().put(path, data: data);

  Future<dynamic> _apiPost(String path, {dynamic data}) =>
      _apiPostOverride != null
          ? _apiPostOverride(path, data: data)
          : ApiClient().post(path, data: data);

  Future<dynamic> _apiDelete(String path) =>
      _apiDeleteOverride != null
          ? _apiDeleteOverride(path)
          : ApiClient().delete(path);

  /// Fast local-first initialization for printing routes (safe on app launch and print paths).
  Future<void> ensureInitialized({
    bool startBackgroundTimer = false,
    bool syncRemote = false,
  }) {
    if (_initialized) {
      if (startBackgroundTimer) _syncAutoReconnectTimer();
      return Future.value();
    }
    return _ensureInitFuture ??= () async {
      await _loadFromLocalPrefs();
      _initialized = true;
      notifyListeners();
      if (startBackgroundTimer) {
        _syncAutoReconnectTimer();
      }
      if (syncRemote) {
        unawaited(fetchRemoteSettings());
      }
    }().whenComplete(() {
      _ensureInitFuture = null;
    });
  }

  /// Hydrates cached settings from disk, fetches latest backend state,
  /// discovers local hardware, and starts auto-reconnect monitoring if enabled.
  Future<void> initialize({bool triggerDiscovery = true}) async {
    if (_initialized && _config.printers.isNotEmpty) {
      if (triggerDiscovery) {
        unawaited(scanPrinters(includeLanSubnet: false));
      }
      return;
    }

    _isLoading = true;
    notifyListeners();

    await _loadFromLocalPrefs();
    _initialized = true;
    _isLoading = false;
    notifyListeners();

    await fetchRemoteSettings();

    if (triggerDiscovery) {
      await scanPrinters(includeLanSubnet: true);
    }

    _syncAutoReconnectTimer();
  }

  void setTransportFilter(PrinterTransport? transport) {
    _selectedTransportFilter = transport;
    notifyListeners();
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  void clearLowPaperWarning() {
    _lowPaperWarningMessage = null;
    notifyListeners();
  }

  /// Resolves the best printer for [role] using [PrinterRoutingAlgorithms].
  PrintRouteResolution resolveRouteForRole(PrinterRole role) {
    return PrinterRoutingAlgorithms.resolveRoute(role: role, config: _config);
  }

  /// Returns `PaperSize.mm80` or `PaperSize.mm58` for the printer assigned to [role].
  PaperSize resolvePaperSize(PrinterRole role, {PrinterDevice? explicitTarget}) {
    final target = explicitTarget ?? resolveRouteForRole(role).primary;
    if (target != null && target.paperWidth == ThermalPaperWidth.mm80) {
      return PaperSize.mm80;
    }
    return PaperSize.mm58;
  }

  /// Synchronizes saved printer definitions, assignments, and toggles with backend API.
  Future<void> fetchRemoteSettings() async {
    _isSyncing = true;
    notifyListeners();

    try {
      final response = await _apiGet(ApiEndpoints.printerSettings)
          .timeout(const Duration(seconds: 5));
      final extracted = _extractPayloadMap(response);
      if (extracted != null) {
        final remote = PrinterSettingsConfig.fromJson(extracted);
        final mergedDevices = PrinterDiscoveryAlgorithms.mergeAndRank(
          existing: _config.printers,
          discovered: remote.printers,
          assignments: remote.assignments,
        );
        _config = _config.copyWith(
          printers: mergedDevices,
          assignments: remote.assignments,
          autoReconnect: remote.autoReconnect,
          printQueueEnabled: remote.printQueueEnabled,
          lowPaperAlertEnabled: remote.lowPaperAlertEnabled,
          lowPaperRollThreshold: remote.lowPaperRollThreshold,
          lastSyncedAt: DateTime.now(),
        );
        await _persistLocalPrefs();
        _syncAutoReconnectTimer();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterSettingsService.fetchRemoteSettings] offline fallback: $e');
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Discovers nearby printers across Bluetooth, Windows/USB Spooler, and LAN `/24` IPv4 `:9100`.
  Future<List<PrinterDevice>> scanPrinters({
    PrinterTransport? targetTransport,
    bool includeLanSubnet = true,
  }) async {
    final epoch = ++_scanEpoch;
    _isScanning = true;
    _lastError = null;
    _scanStageMessage = targetTransport == null
        ? 'Scanning Bluetooth, LAN & USB printers...'
        : 'Scanning ${targetTransport.displayLabel} printers...';
    notifyListeners();

    try {
      final discovered = <PrinterDevice>[];
      final scannedTransports = <PrinterTransport>{};

      final futures = <Future<List<PrinterDevice>>>[];

      if (targetTransport == null || targetTransport == PrinterTransport.bluetooth) {
        scannedTransports.add(PrinterTransport.bluetooth);
        futures.add(_scanBluetoothDevices());
      }

      if (targetTransport == null ||
          targetTransport == PrinterTransport.windows ||
          targetTransport == PrinterTransport.usb) {
        scannedTransports.add(PrinterTransport.windows);
        scannedTransports.add(PrinterTransport.usb);
        futures.add(_scanDesktopAndUsbPrinters());
      }

      if (targetTransport == null || targetTransport == PrinterTransport.network) {
        scannedTransports.add(PrinterTransport.network);
        futures.add(
          _scanLanPrinters(
            scanWholeSubnet: includeLanSubnet,
            epoch: epoch,
          ),
        );
      }

      final batches = await Future.wait(futures);
      if (epoch != _scanEpoch) return _config.printers;

      for (final batch in batches) {
        discovered.addAll(batch);
      }

      final merged = PrinterDiscoveryAlgorithms.mergeAndRank(
        existing: _config.printers,
        discovered: discovered,
        assignments: _config.assignments,
        markMissingSameTransportOffline: true,
        scannedTransports: scannedTransports,
      );

      _config = _config.copyWith(printers: merged);
      await _persistLocalPrefs();
      return _config.printers;
    } catch (e) {
      _lastError = 'Printer scan error: $e';
      return _config.printers;
    } finally {
      if (epoch == _scanEpoch) {
        _isScanning = false;
        _scanStageMessage = null;
        notifyListeners();
      }
    }
  }

  /// Adds (and optionally tests/connects) a manual LAN ESC/POS printer by IP & port.
  Future<PrinterDevice> addNetworkPrinter({
    required String name,
    required String ipAddress,
    int port = 9100,
    ThermalPaperWidth paperWidth = ThermalPaperWidth.mm58,
    bool autoConnect = true,
  }) async {
    final cleanIp = ipAddress.trim();
    if (!PrinterDiscoveryAlgorithms.isValidIpv4(cleanIp)) {
      throw ArgumentError('Enter a valid IPv4 address (e.g. 192.168.1.101)');
    }
    if (!PrinterDiscoveryAlgorithms.isValidPort(port)) {
      throw ArgumentError('Port must be between 1 and 65535');
    }

    final cleanName = name.trim().isNotEmpty ? name.trim() : 'Network Printer ($cleanIp)';
    final id = PrinterDevice.buildCanonicalKey(
      transport: PrinterTransport.network,
      address: cleanIp,
      port: port,
    );

    final probe = autoConnect
        ? await _socketClient.probeEndpoint(
            cleanIp,
            port: port,
            timeout: const Duration(milliseconds: 900),
            queryStatus: true,
          )
        : NetworkPrinterProbeResult(host: cleanIp, port: port, reachable: false);

    final now = DateTime.now();
    final newDevice = PrinterDevice(
      id: id,
      name: cleanName,
      transport: PrinterTransport.network,
      address: cleanIp,
      port: port,
      paperWidth: paperWidth,
      status: probe.reachable
          ? PrinterConnectionStatus.connected
          : PrinterConnectionStatus.available,
      isSaved: true,
      lowPaperDetected: probe.lowPaper ?? false,
      lastLatencyMs: probe.latencyMs,
      lastConnectedAt: probe.reachable ? now : null,
      lastSeenAt: now,
    );

    final merged = PrinterDiscoveryAlgorithms.mergeAndRank(
      existing: _config.printers,
      discovered: [newDevice],
      assignments: _config.assignments,
    );

    // Default bill assignment automatically if no Bill Printer is assigned yet
    var nextAssignments = _config.assignments;
    if (!nextAssignments.isAssigned(PrinterRole.bill) && newDevice.isConnected) {
      nextAssignments = nextAssignments.withRole(PrinterRole.bill, newDevice.id);
    }

    _config = _config.copyWith(printers: merged, assignments: nextAssignments);
    await _persistLocalPrefs();
    unawaited(_syncDeviceRegistration(newDevice));
    unawaited(_syncFullConfigRemote());
    notifyListeners();

    if (newDevice.isConnected && _config.printQueueEnabled && _queue.isNotEmpty) {
      unawaited(drainPrintQueue());
    }

    return _config.findById(newDevice.id) ?? newDevice;
  }

  /// Connects to [device] using its native transport driver and updates status.
  Future<bool> connectPrinter(PrinterDevice device) async {
    _lastError = null;
    notifyListeners();

    bool connected = false;
    int? latencyMs;
    bool? lowPaper;

    switch (device.transport) {
      case PrinterTransport.bluetooth:
        connected = await _connectBluetooth(device);
        if (connected) {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('saved_printer_mac_address', device.address.trim());
            await prefs.setString('saved_printer_name', device.name.trim());
          } catch (_) {}
        }
        break;
      case PrinterTransport.network:
        final probe = await _socketClient.probeEndpoint(
          device.address,
          port: device.port,
          timeout: const Duration(milliseconds: 1800),
          queryStatus: true,
        );
        connected = probe.reachable;
        latencyMs = probe.latencyMs;
        lowPaper = probe.lowPaper;
        if (!connected) {
          _lastError =
              'Could not reach ${device.name} at ${device.address}:${device.port}. Verify Wi-Fi/LAN & power.';
        }
        break;
      case PrinterTransport.windows:
      case PrinterTransport.usb:
        if (_winSaveDefaultOverride != null) {
          await _winSaveDefaultOverride(device.name, portName: device.address);
        } else {
          await _windowsService.saveDefaultPrinter(
            device.name,
            portName: device.address,
          );
        }
        connected = true;
        break;
    }

    final now = DateTime.now();
    final updatedPrinters = _config.printers.map((p) {
      if (p.id == device.id) {
        return p.copyWith(
          status: connected
              ? PrinterConnectionStatus.connected
              : PrinterConnectionStatus.available,
          isSaved: true,
          lowPaperDetected: lowPaper ?? p.lowPaperDetected,
          lastLatencyMs: latencyMs ?? p.lastLatencyMs,
          lastConnectedAt: connected ? now : p.lastConnectedAt,
          lastSeenAt: now,
        );
      }
      // Only a single classic Bluetooth RFCOMM printer link stays active at once
      if (connected &&
          device.transport == PrinterTransport.bluetooth &&
          p.transport == PrinterTransport.bluetooth &&
          p.isConnected) {
        return p.copyWith(status: PrinterConnectionStatus.available);
      }
      return p;
    }).toList();

    var nextAssignments = _config.assignments;
    if (connected && !nextAssignments.isAssigned(PrinterRole.bill)) {
      nextAssignments = nextAssignments.withRole(PrinterRole.bill, device.id);
    }

    final ranked = PrinterDiscoveryAlgorithms.mergeAndRank(
      existing: updatedPrinters,
      discovered: const [],
      assignments: nextAssignments,
    );

    _config = _config.copyWith(printers: ranked, assignments: nextAssignments);
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());

    if (connected && lowPaper == true && _config.lowPaperAlertEnabled) {
      _lowPaperWarningMessage =
          'Low paper detected on ${device.name}. Please keep a thermal roll ready.';
    }

    notifyListeners();

    if (connected && _config.printQueueEnabled && _queue.isNotEmpty) {
      unawaited(drainPrintQueue());
    }

    return connected;
  }

  /// Disconnects [device] cleanly while preserving its saved config & assignments.
  Future<void> disconnectPrinter(PrinterDevice device) async {
    if (device.transport == PrinterTransport.bluetooth) {
      try {
        if (_btDisconnectOverride != null) {
          await _btDisconnectOverride();
        } else {
          await PrintBluetoothThermal.disconnect;
        }
      } catch (_) {}
    }

    final updated = _config.printers.map((p) {
      if (p.id != device.id) return p;
      return p.copyWith(status: PrinterConnectionStatus.available);
    }).toList();

    final ranked = PrinterDiscoveryAlgorithms.mergeAndRank(
      existing: updated,
      discovered: const [],
      assignments: _config.assignments,
    );

    _config = _config.copyWith(printers: ranked);
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());
    notifyListeners();
  }

  /// Updates mutable device properties (rename, paper width 58mm/80mm, default flag, paper roll reset).
  Future<void> updateDeviceConfiguration(
    String printerId, {
    String? name,
    ThermalPaperWidth? paperWidth,
    bool? isDefault,
    bool resetPaperCounter = false,
  }) async {
    final updated = _config.printers.map((p) {
      if (p.id == printerId) {
        return p.copyWith(
          name: (name != null && name.trim().isNotEmpty) ? name.trim() : p.name,
          paperWidth: paperWidth ?? p.paperWidth,
          isDefault: isDefault ?? p.isDefault,
          lowPaperDetected: resetPaperCounter ? false : p.lowPaperDetected,
          printCountSinceRollReset:
              resetPaperCounter ? 0 : p.printCountSinceRollReset,
        );
      }
      if (isDefault == true && p.isDefault) {
        return p.copyWith(isDefault: false);
      }
      return p;
    }).toList();

    final ranked = PrinterDiscoveryAlgorithms.mergeAndRank(
      existing: updated,
      discovered: const [],
      assignments: _config.assignments,
    );
    _config = _config.copyWith(printers: ranked);
    if (resetPaperCounter) _lowPaperWarningMessage = null;
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());
    notifyListeners();
  }

  /// Removes a saved printer and clears any role assignment pointing to it.
  Future<void> removePrinter(String printerId) async {
    final target = _config.findById(printerId);
    if (target != null && target.isConnected) {
      await disconnectPrinter(target);
    }

    final remaining = _config.printers.where((p) => p.id != printerId).toList();
    final nextAssignments = _config.assignments.clearPrinter(printerId);

    _config = _config.copyWith(
      printers: remaining,
      assignments: nextAssignments,
    );
    await _persistLocalPrefs();
    unawaited(_deleteRemoteDevice(printerId));
    unawaited(_syncFullConfigRemote());
    notifyListeners();
  }

  /// Assigns (or clears when [printerId] is null) a printer for [role] (`bill`, `kot`, `report`).
  Future<void> assignRole(PrinterRole role, String? printerId) async {
    final nextAssignments = _config.assignments.withRole(role, printerId);
    final ranked = PrinterDiscoveryAlgorithms.mergeAndRank(
      existing: _config.printers,
      discovered: const [],
      assignments: nextAssignments,
    );
    _config = _config.copyWith(printers: ranked, assignments: nextAssignments);
    await _persistLocalPrefs();
    unawaited(_syncAssignmentsRemote(nextAssignments));
    notifyListeners();
  }

  Future<void> setAutoReconnect(bool enabled) async {
    _config = _config.copyWith(autoReconnect: enabled);
    _syncAutoReconnectTimer();
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());
    notifyListeners();
  }

  Future<void> setPrintQueueEnabled(bool enabled) async {
    _config = _config.copyWith(printQueueEnabled: enabled);
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());
    notifyListeners();
    if (enabled && _queue.isNotEmpty) {
      unawaited(drainPrintQueue());
    }
  }

  Future<void> setLowPaperAlertEnabled(bool enabled) async {
    _config = _config.copyWith(lowPaperAlertEnabled: enabled);
    if (!enabled) _lowPaperWarningMessage = null;
    await _persistLocalPrefs();
    unawaited(_syncFullConfigRemote());
    notifyListeners();
  }

  /// Builds & prints a diagnostic ESC/POS test ticket and records telemetry to backend.
  Future<bool> sendTestPrint({
    PrinterDevice? device,
    PrinterRole role = PrinterRole.bill,
    String restaurantName = 'Apna POS Outlet',
  }) async {
    final target = device ?? resolveRouteForRole(role).primary;
    if (target == null) {
      _lastError = 'No connected printer available for test print.';
      notifyListeners();
      return false;
    }

    final width = target.paperWidth == ThermalPaperWidth.mm80
        ? PaperSize.mm80
        : PaperSize.mm58;
    final profile = await CapabilityProfile.load();
    final gen = Generator(width, profile);
    final assignedRoles = _config.assignments.rolesForPrinter(target.id);
    final roleSummary = assignedRoles.isEmpty
        ? role.shortLabel
        : assignedRoles.map((r) => r.shortLabel).join(', ');

    final bytes = <int>[
      ...gen.text(
        restaurantName.trim().isNotEmpty ? restaurantName.trim() : 'Apna POS',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size1,
        ),
      ),
      ...gen.text(
        'PRINTER TEST TICKET',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
      ...gen.hr(ch: '-'),
      ...gen.text('Device: ${target.name}'),
      ...gen.text('Type  : ${target.transport.displayLabel}'),
      ...gen.text('Addr  : ${target.subtitleAddress}'),
      ...gen.text('Paper : ${target.paperWidth.label}'),
      ...gen.text('Roles : $roleSummary'),
      ...gen.text(
        'Time  : ${DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now())}',
      ),
      ...gen.hr(ch: '-'),
      ...gen.text(
        'Printer configured & ready!',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
      ...gen.feed(3),
    ];

    final ok = await dispatchEscPosBytes(
      role: role,
      title: 'Test Print (${target.name})',
      bytes: bytes,
      explicitTarget: target,
      enqueueOnFailure: false,
    );

    unawaited(_recordTestPrintTelemetry(target, role, ok));
    return ok;
  }

  /// Dispatches raw ESC/POS [bytes] using role-based routing and automatic failover.
  /// Enqueues the job with exponential backoff when delivery fails & queue is active.
  Future<bool> dispatchEscPosBytes({
    required PrinterRole role,
    required String title,
    required List<int> bytes,
    PrinterDevice? explicitTarget,
    bool enqueueOnFailure = true,
  }) async {
    final candidates = <PrinterDevice>[];
    if (explicitTarget != null) {
      candidates.add(explicitTarget);
    } else {
      final resolution = resolveRouteForRole(role);
      candidates.addAll(resolution.orderedCandidates);
    }

    for (final candidate in candidates) {
      final delivered = await _writeBytesToDevice(
        candidate,
        bytes,
        docName: title,
      );
      if (delivered) {
        _recordSuccessfulPrint(candidate);
        return true;
      }
    }

    if (enqueueOnFailure && _config.printQueueEnabled && bytes.isNotEmpty) {
      await _enqueueFailedJob(
        role: role,
        title: title,
        preferredPrinterId:
            explicitTarget?.id ?? _config.assignments.printerIdFor(role),
        bytes: bytes,
        error: candidates.isEmpty
            ? 'No connected printer for ${role.title}'
            : 'Delivery failed to ${candidates.first.name}',
      );
    }

    return false;
  }

  /// Retries pending jobs in the Print Queue using exponential backoff or forced manual drain.
  Future<int> drainPrintQueue({bool forceRetryAll = false}) async {
    if (_isDrainingQueue || _queue.isEmpty) return 0;
    _isDrainingQueue = true;
    notifyListeners();

    var deliveredCount = 0;
    try {
      final now = DateTime.now();
      final split = PrintQueueAlgorithms.partitionDrainable(
        _queue,
        now,
        forceRetryAll: forceRetryAll,
      );

      final updatedDeferred = List<PrintQueueJob>.from(split.deferred);

      for (final job in split.ready) {
        final target = _config.findById(job.preferredPrinterId);
        final rawBytes = base64Decode(job.payloadBase64);
        final ok = await dispatchEscPosBytes(
          role: job.role,
          title: job.title,
          bytes: rawBytes,
          explicitTarget: target,
          enqueueOnFailure: false,
        );
        if (ok) {
          deliveredCount++;
        } else {
          final nextAttempt = job.attempts + 1;
          final delay = PrintQueueAlgorithms.computeNextRetryDelay(nextAttempt);
          updatedDeferred.add(
            job.copyWith(
              attempts: nextAttempt,
              nextRetryAt: DateTime.now().add(delay),
              lastError: 'Retry #$nextAttempt pending',
            ),
          );
        }
      }

      _queue = List<PrintQueueJob>.unmodifiable(updatedDeferred);
      await _persistQueuePrefs();
      if (forceRetryAll) {
        unawaited(_syncQueueRetryRemote(deliveredCount));
      }
      return deliveredCount;
    } finally {
      _isDrainingQueue = false;
      notifyListeners();
    }
  }

  Future<void> removeQueueJob(String jobId) async {
    _queue = List<PrintQueueJob>.unmodifiable(
      _queue.where((j) => j.id != jobId),
    );
    await _persistQueuePrefs();
    notifyListeners();
  }

  Future<void> clearPrintQueue() async {
    _queue = const [];
    await _persistQueuePrefs();
    notifyListeners();
  }

  Future<void> _enqueueFailedJob({
    required PrinterRole role,
    required String title,
    required String? preferredPrinterId,
    required List<int> bytes,
    required String error,
  }) async {
    final now = DateTime.now();
    final job = PrintQueueJob(
      id: 'pq_${now.microsecondsSinceEpoch}',
      role: role,
      title: title,
      preferredPrinterId: preferredPrinterId,
      payloadBase64: base64Encode(bytes),
      attempts: 0,
      createdAt: now,
      nextRetryAt: now.add(PrintQueueAlgorithms.computeNextRetryDelay(0)),
      lastError: error,
    );
    _queue = List<PrintQueueJob>.unmodifiable(
      PrintQueueAlgorithms.enqueueJob(_queue, job),
    );
    await _persistQueuePrefs();
    notifyListeners();
  }

  void _recordSuccessfulPrint(PrinterDevice device) {
    final updated = _config.printers.map((p) {
      if (p.id != device.id) return p;
      final nextCount = p.printCountSinceRollReset + 1;
      final lowPaper = p.lowPaperDetected ||
          (_config.lowPaperRollThreshold > 0 &&
              nextCount >= _config.lowPaperRollThreshold);
      return p.copyWith(
        status: PrinterConnectionStatus.connected,
        printCountSinceRollReset: nextCount,
        lowPaperDetected: lowPaper,
        lastSeenAt: DateTime.now(),
      );
    }).toList();

    _config = _config.copyWith(printers: updated);
    final refreshed = _config.findById(device.id);
    if (_config.lowPaperAlertEnabled &&
        refreshed != null &&
        refreshed.lowPaperDetected) {
      _lowPaperWarningMessage =
          'Low paper alert for ${refreshed.name} (${refreshed.printCountSinceRollReset} prints on current roll).';
    }
    unawaited(_persistLocalPrefs());
    notifyListeners();
  }

  Future<bool> _writeBytesToDevice(
    PrinterDevice device,
    List<int> bytes, {
    required String docName,
  }) async {
    switch (device.transport) {
      case PrinterTransport.network:
        return _socketClient.sendBytes(
          device.address,
          port: device.port,
          bytes: bytes,
        );
      case PrinterTransport.bluetooth:
        bool conn = await _isBluetoothConnected();
        if (!conn) {
          conn = await _connectBluetooth(device);
        }
        if (!conn) return false;
        if (_btWriteBytesOverride != null) {
          return _btWriteBytesOverride(bytes);
        }
        return PrintBluetoothThermal.writeBytes(bytes)
            .timeout(const Duration(seconds: 4), onTimeout: () => false);
      case PrinterTransport.windows:
      case PrinterTransport.usb:
        final winInfo = WindowsPrinterInfo(
          name: device.name,
          isDefault: device.isDefault,
          portName: device.address,
          isBluetooth: false,
        );
        if (_winPrintBytesOverride != null) {
          return _winPrintBytesOverride(winInfo, bytes, docName: docName);
        }
        return _windowsService.printRawBytes(
          winInfo,
          bytes,
          docName: docName,
        );
    }
  }

  Future<bool> _isBluetoothConnected() async {
    if (_btIsConnectedOverride != null) {
      return _btIsConnectedOverride();
    }
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux) {
      return false;
    }
    try {
      return await PrintBluetoothThermal.connectionStatus
          .timeout(const Duration(milliseconds: 900), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _connectBluetooth(PrinterDevice device) async {
    final btInfo = BluetoothInfo(
      name: device.name,
      macAdress: device.address,
    );
    if (_btConnectOverride != null) {
      return _btConnectOverride(btInfo);
    }
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux) {
      // Paired Bluetooth on Windows routes via Windows COM/Spooler port
      await _windowsService.saveDefaultPrinter(device.name, portName: device.address);
      return true;
    }
    try {
      try {
        await PrintBluetoothThermal.disconnect;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 120));
      return await PrintBluetoothThermal.connect(
        macPrinterAddress: device.address.trim(),
      ).timeout(const Duration(seconds: 4), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Future<List<PrinterDevice>> _scanBluetoothDevices() async {
    try {
      if (_btScanOverride != null) {
        final raw = await _btScanOverride();
        final isConn = await _isBluetoothConnected();
        return raw.map((bt) {
          final id = PrinterDevice.buildCanonicalKey(
            transport: PrinterTransport.bluetooth,
            address: bt.macAdress,
            name: bt.name,
          );
          final prev = _config.findById(id);
          return PrinterDevice(
            id: id,
            name: bt.name.trim().isNotEmpty ? bt.name.trim() : 'Bluetooth Printer',
            transport: PrinterTransport.bluetooth,
            address: bt.macAdress.trim(),
            paperWidth: prev?.paperWidth ?? ThermalPaperWidth.mm58,
            status: (isConn && prev?.isConnected == true)
                ? PrinterConnectionStatus.connected
                : PrinterConnectionStatus.available,
            isSaved: prev?.isSaved ?? false,
            lastSeenAt: DateTime.now(),
          );
        }).toList();
      }

      if (kIsWeb) return const [];
      if (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux) {
        return const [];
      }

      final bonded = await PrintBluetoothThermal.pairedBluetooths
          .timeout(const Duration(milliseconds: 2500), onTimeout: () => const []);
      final isConn = await _isBluetoothConnected();
      return bonded.map((bt) {
        final id = PrinterDevice.buildCanonicalKey(
          transport: PrinterTransport.bluetooth,
          address: bt.macAdress,
          name: bt.name,
        );
        final prev = _config.findById(id);
        return PrinterDevice(
          id: id,
          name: bt.name.trim().isNotEmpty ? bt.name.trim() : 'Bluetooth Printer',
          transport: PrinterTransport.bluetooth,
          address: bt.macAdress.trim(),
          paperWidth: prev?.paperWidth ?? ThermalPaperWidth.mm58,
          status: (isConn && prev?.isConnected == true)
              ? PrinterConnectionStatus.connected
              : PrinterConnectionStatus.available,
          isSaved: prev?.isSaved ?? false,
          lastSeenAt: DateTime.now(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PrinterDevice>> _scanDesktopAndUsbPrinters() async {
    try {
      final list = _winScanOverride != null
          ? await _winScanOverride()
          : (_windowsService.isSupported
              ? await _windowsService.getInstalledPrinters(forceRefresh: true)
              : const <WindowsPrinterInfo>[]);

      return list.map((w) {
        final portLower = w.portName.toLowerCase();
        final transport = w.isBluetooth
            ? PrinterTransport.bluetooth
            : (portLower.startsWith('usb') || portLower.startsWith('com')
                ? PrinterTransport.usb
                : PrinterTransport.windows);
        final address = (w.macAddress != null && w.macAddress!.isNotEmpty)
            ? w.macAddress!
            : (w.portName.isNotEmpty ? w.portName : w.name);
        final id = PrinterDevice.buildCanonicalKey(
          transport: transport,
          address: address,
          name: w.name,
        );
        final prev = _config.findById(id);
        return PrinterDevice(
          id: id,
          name: w.name,
          transport: transport,
          address: address,
          paperWidth: prev?.paperWidth ?? ThermalPaperWidth.mm58,
          status: (w.isDefault && prev?.isConnected != false)
              ? PrinterConnectionStatus.connected
              : PrinterConnectionStatus.available,
          isDefault: w.isDefault,
          isSaved: prev?.isSaved ?? w.isDefault,
          lastSeenAt: DateTime.now(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Bounded parallel worker pool probing raw TCP `:9100` printers across `/24` LAN interfaces.
  Future<List<PrinterDevice>> _scanLanPrinters({
    required bool scanWholeSubnet,
    required int epoch,
  }) async {
    final savedNetworkIps = _config.printers
        .where((p) => p.transport == PrinterTransport.network)
        .map((p) => p.address)
        .toList();

    final localIps = scanWholeSubnet
        ? await _socketClient.getLocalIpv4Addresses()
        : const <String>[];

    final targets = scanWholeSubnet
        ? PrinterDiscoveryAlgorithms.buildSubnetProbeTargets(
            localIps,
            priorityIps: savedNetworkIps,
            maxHostsPerSubnet: 140,
          )
        : PrinterDiscoveryAlgorithms.buildSubnetProbeTargets(
            const [],
            priorityIps: savedNetworkIps,
          );

    if (targets.isEmpty) return const [];

    final discovered = <PrinterDevice>[];
    var cursor = 0;
    const workerCount = 24;

    Future<void> worker() async {
      while (true) {
        if (epoch != _scanEpoch) return;
        if (cursor >= targets.length) return;
        final host = targets[cursor++];

        final existing = _config.printers
            .where((p) => p.transport == PrinterTransport.network && p.address == host)
            .firstOrNull;
        final port = existing?.port ?? 9100;

        final probe = await _socketClient.probeEndpoint(
          host,
          port: port,
          timeout: const Duration(milliseconds: 240),
          queryStatus: existing != null,
        );

        if (probe.reachable) {
          final id = PrinterDevice.buildCanonicalKey(
            transport: PrinterTransport.network,
            address: host,
            port: port,
          );
          discovered.add(
            PrinterDevice(
              id: id,
              name: existing?.name ?? 'LAN Thermal ($host)',
              transport: PrinterTransport.network,
              address: host,
              port: port,
              paperWidth: existing?.paperWidth ?? ThermalPaperWidth.mm58,
              status: existing?.isConnected == true
                  ? PrinterConnectionStatus.connected
                  : PrinterConnectionStatus.available,
              isSaved: existing?.isSaved ?? false,
              lowPaperDetected: probe.lowPaper ?? existing?.lowPaperDetected ?? false,
              lastLatencyMs: probe.latencyMs,
              lastSeenAt: DateTime.now(),
            ),
          );
        }
      }
    }

    final activeWorkers = targets.length < workerCount ? targets.length : workerCount;
    await Future.wait(List.generate(activeWorkers, (_) => worker()));
    return discovered;
  }

  void _syncAutoReconnectTimer() {
    _autoReconnectTimer?.cancel();
    _autoReconnectTimer = null;
    if (!_enableBackgroundTimers || !_config.autoReconnect) return;

    _autoReconnectTimer = Timer.periodic(const Duration(seconds: 25), (_) async {
      if (_config.autoReconnect && _config.connectedPrinters.isEmpty) {
        final candidate = _config.printers.where((p) => p.isSaved).firstOrNull;
        if (candidate != null) {
          await connectPrinter(candidate);
        }
      }
      if (_config.printQueueEnabled && _queue.isNotEmpty) {
        await drainPrintQueue();
      }
    });
  }

  Future<void> _loadFromLocalPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawConfig = prefs.getString(_prefConfigKey);
      if (rawConfig != null && rawConfig.trim().isNotEmpty) {
        final decoded = jsonDecode(rawConfig);
        if (decoded is Map<String, dynamic>) {
          _config = PrinterSettingsConfig.fromJson(decoded);
        }
      }
      final rawQueue = prefs.getString(_prefQueueKey);
      if (rawQueue != null && rawQueue.trim().isNotEmpty) {
        final decoded = jsonDecode(rawQueue);
        if (decoded is List) {
          _queue = List<PrintQueueJob>.unmodifiable(
            decoded
                .whereType<Map>()
                .map((m) => PrintQueueJob.fromJson(Map<String, dynamic>.from(m))),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _persistLocalPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefConfigKey, jsonEncode(_config.toJson()));
    } catch (_) {}
  }

  Future<void> _persistQueuePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefQueueKey,
        jsonEncode(_queue.map((q) => q.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _syncFullConfigRemote() async {
    try {
      await _apiPut(ApiEndpoints.printerSettings, data: _config.toJson())
          .timeout(const Duration(seconds: 4));
      _config = _config.copyWith(lastSyncedAt: DateTime.now());
      await _persistLocalPrefs();
    } catch (_) {}
  }

  Future<void> _syncAssignmentsRemote(PrinterAssignmentMap map) async {
    try {
      await _apiPut(ApiEndpoints.printerAssignments, data: map.toJson())
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _syncDeviceRegistration(PrinterDevice device) async {
    try {
      await _apiPost(ApiEndpoints.printerDevices, data: device.toJson())
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _deleteRemoteDevice(String printerId) async {
    try {
      await _apiDelete(ApiEndpoints.printerDeviceById(printerId))
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _recordTestPrintTelemetry(
    PrinterDevice device,
    PrinterRole role,
    bool success,
  ) async {
    try {
      await _apiPost(
        ApiEndpoints.printerTestPrint,
        data: {
          'printerId': device.id,
          'printerName': device.name,
          'transport': device.transport.wireValue,
          'role': role.wireValue,
          'success': success,
          'latencyMs': device.lastLatencyMs,
          'timestamp': DateTime.now().toIso8601String(),
        },
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _syncQueueRetryRemote(int deliveredCount) async {
    try {
      await _apiPost(
        ApiEndpoints.printerQueueRetry,
        data: {
          'deliveredCount': deliveredCount,
          'remainingCount': _queue.length,
        },
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Map<String, dynamic>? _extractPayloadMap(dynamic response) {
    if (response is! Map) return null;
    final data = response['data'];
    if (data is Map) {
      if (data['printerSettings'] is Map) {
        return Map<String, dynamic>.from(data['printerSettings'] as Map);
      }
      return Map<String, dynamic>.from(data);
    }
    if (response['printers'] != null || response['assignments'] != null) {
      return Map<String, dynamic>.from(response);
    }
    return null;
  }

  /// Stops background auto-reconnect polling when the app shell disposes.
  void stopBackgroundTimer() {
    _autoReconnectTimer?.cancel();
    _autoReconnectTimer = null;
  }

  @override
  void dispose() {
    stopBackgroundTimer();
    super.dispose();
  }
}
