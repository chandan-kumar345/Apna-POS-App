import 'package:flutter/foundation.dart';

/// Physical transport channel used to communicate with a thermal printer.
enum PrinterTransport {
  bluetooth,
  network,
  usb,
  windows;

  String get wireValue => name;

  String get displayLabel {
    switch (this) {
      case PrinterTransport.bluetooth:
        return 'Bluetooth';
      case PrinterTransport.network:
        return 'Network (IP)';
      case PrinterTransport.usb:
        return 'USB / OTG';
      case PrinterTransport.windows:
        return 'Windows Spooler';
    }
  }

  static PrinterTransport fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in PrinterTransport.values) {
      if (value.name == normalized) return value;
    }
    if (normalized == 'wifi' || normalized == 'lan' || normalized == 'tcp') {
      return PrinterTransport.network;
    }
    if (normalized == 'otg' || normalized == 'serial' || normalized == 'com') {
      return PrinterTransport.usb;
    }
    if (normalized == 'spooler') {
      return PrinterTransport.windows;
    }
    return PrinterTransport.bluetooth;
  }
}

/// Functional printing role supported by Apna POS.
enum PrinterRole {
  bill,
  kot,
  report;

  String get wireValue => name;

  String get title {
    switch (this) {
      case PrinterRole.bill:
        return 'Bill Printer';
      case PrinterRole.kot:
        return 'KOT Printer';
      case PrinterRole.report:
        return 'Report Printer';
    }
  }

  String get shortLabel {
    switch (this) {
      case PrinterRole.bill:
        return 'Bill';
      case PrinterRole.kot:
        return 'KOT';
      case PrinterRole.report:
        return 'Report';
    }
  }

  String get description {
    switch (this) {
      case PrinterRole.bill:
        return 'Customer receipts, invoices & settle bills';
      case PrinterRole.kot:
        return 'Kitchen order tickets for dine-in & takeaway';
      case PrinterRole.report:
        return 'Daily sales, tax & settlement summaries';
    }
  }

  static PrinterRole fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in PrinterRole.values) {
      if (value.name == normalized) return value;
    }
    return PrinterRole.bill;
  }
}

/// Supported thermal paper roll widths for ESC/POS ticket layout.
enum ThermalPaperWidth {
  mm58(58),
  mm80(80);

  final int mm;
  const ThermalPaperWidth(this.mm);

  String get label => '${mm}mm';

  static ThermalPaperWidth fromInt(dynamic raw) {
    final value = raw is int ? raw : int.tryParse(raw?.toString() ?? '') ?? 58;
    return value >= 72 ? ThermalPaperWidth.mm80 : ThermalPaperWidth.mm58;
  }
}

/// Live connection state of a configured or discovered thermal printer.
enum PrinterConnectionStatus {
  connected,
  available,
  offline;

  String get label {
    switch (this) {
      case PrinterConnectionStatus.connected:
        return 'Connected';
      case PrinterConnectionStatus.available:
        return 'Available';
      case PrinterConnectionStatus.offline:
        return 'Offline';
    }
  }

  static PrinterConnectionStatus fromWire(String? raw, {bool isConnected = false, bool isAvailable = true}) {
    if (isConnected) return PrinterConnectionStatus.connected;
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized == 'connected') return PrinterConnectionStatus.connected;
    if (normalized == 'offline') return PrinterConnectionStatus.offline;
    return isAvailable ? PrinterConnectionStatus.available : PrinterConnectionStatus.offline;
  }
}

/// Immutable representation of a discovered or saved thermal printer device.
@immutable
class PrinterDevice {
  final String id;
  final String name;
  final PrinterTransport transport;
  final String address;
  final int port;
  final ThermalPaperWidth paperWidth;
  final PrinterConnectionStatus status;
  final bool isDefault;
  final bool isSaved;
  final bool lowPaperDetected;
  final int printCountSinceRollReset;
  final int? lastLatencyMs;
  final DateTime? lastConnectedAt;
  final DateTime? lastSeenAt;

  const PrinterDevice({
    required this.id,
    required this.name,
    required this.transport,
    required this.address,
    this.port = 9100,
    this.paperWidth = ThermalPaperWidth.mm58,
    this.status = PrinterConnectionStatus.available,
    this.isDefault = false,
    this.isSaved = false,
    this.lowPaperDetected = false,
    this.printCountSinceRollReset = 0,
    this.lastLatencyMs,
    this.lastConnectedAt,
    this.lastSeenAt,
  });

  bool get isConnected => status == PrinterConnectionStatus.connected;
  bool get isAvailable => status == PrinterConnectionStatus.available || isConnected;

  /// Canonical endpoint identifier used to deduplicate discovery across scans.
  String get canonicalKey => buildCanonicalKey(
        transport: transport,
        address: address,
        port: port,
        name: name,
      );

  String get subtitleAddress {
    if (transport == PrinterTransport.network && port != 9100 && address.isNotEmpty) {
      return '$address:$port';
    }
    if (address.trim().isNotEmpty) return address.trim();
    return transport.displayLabel;
  }

  static String buildCanonicalKey({
    required PrinterTransport transport,
    required String address,
    int port = 9100,
    String name = '',
  }) {
    final cleanAddr = address.trim().toLowerCase();
    final cleanName = name.trim().toLowerCase();
    switch (transport) {
      case PrinterTransport.network:
        return 'net:$cleanAddr:$port';
      case PrinterTransport.bluetooth:
        return cleanAddr.isNotEmpty ? 'bt:$cleanAddr' : 'bt:$cleanName';
      case PrinterTransport.usb:
        return cleanAddr.isNotEmpty ? 'usb:$cleanAddr' : 'usb:$cleanName';
      case PrinterTransport.windows:
        return 'win:${cleanName.isNotEmpty ? cleanName : cleanAddr}';
    }
  }

  PrinterDevice copyWith({
    String? id,
    String? name,
    PrinterTransport? transport,
    String? address,
    int? port,
    ThermalPaperWidth? paperWidth,
    PrinterConnectionStatus? status,
    bool? isDefault,
    bool? isSaved,
    bool? lowPaperDetected,
    int? printCountSinceRollReset,
    int? lastLatencyMs,
    DateTime? lastConnectedAt,
    DateTime? lastSeenAt,
  }) {
    return PrinterDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      transport: transport ?? this.transport,
      address: address ?? this.address,
      port: port ?? this.port,
      paperWidth: paperWidth ?? this.paperWidth,
      status: status ?? this.status,
      isDefault: isDefault ?? this.isDefault,
      isSaved: isSaved ?? this.isSaved,
      lowPaperDetected: lowPaperDetected ?? this.lowPaperDetected,
      printCountSinceRollReset:
          printCountSinceRollReset ?? this.printCountSinceRollReset,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'transport': transport.wireValue,
        'address': address,
        'port': port,
        'paperWidthMm': paperWidth.mm,
        'status': status.name,
        'isDefault': isDefault,
        'isSaved': isSaved,
        'lowPaperDetected': lowPaperDetected,
        'printCountSinceRollReset': printCountSinceRollReset,
        if (lastLatencyMs != null) 'lastLatencyMs': lastLatencyMs,
        if (lastConnectedAt != null)
          'lastConnectedAt': lastConnectedAt!.toIso8601String(),
        if (lastSeenAt != null) 'lastSeenAt': lastSeenAt!.toIso8601String(),
      };

  factory PrinterDevice.fromJson(Map<String, dynamic> json) {
    final transport = PrinterTransport.fromWire(json['transport']?.toString());
    final address = json['address']?.toString() ?? '';
    final port = (json['port'] as num?)?.toInt() ?? 9100;
    final name = json['name']?.toString() ?? 'Thermal Printer';
    final rawId = json['id']?.toString();
    final isConn = json['isConnected'] == true ||
        json['status']?.toString().toLowerCase() == 'connected';
    final isAvail = json['isAvailable'] != false;

    return PrinterDevice(
      id: (rawId != null && rawId.trim().isNotEmpty)
          ? rawId.trim()
          : buildCanonicalKey(
              transport: transport,
              address: address,
              port: port,
              name: name,
            ),
      name: name,
      transport: transport,
      address: address,
      port: port,
      paperWidth: ThermalPaperWidth.fromInt(
        json['paperWidthMm'] ?? json['paperWidth'],
      ),
      status: PrinterConnectionStatus.fromWire(
        json['status']?.toString(),
        isConnected: isConn,
        isAvailable: isAvail,
      ),
      isDefault: json['isDefault'] == true,
      isSaved: json['isSaved'] != false,
      lowPaperDetected: json['lowPaperDetected'] == true,
      printCountSinceRollReset:
          (json['printCountSinceRollReset'] as num?)?.toInt() ?? 0,
      lastLatencyMs: (json['lastLatencyMs'] as num?)?.toInt(),
      lastConnectedAt: _parseDate(json['lastConnectedAt']),
      lastSeenAt: _parseDate(json['lastSeenAt']),
    );
  }
}

/// Role-to-printer ID routing assignments for Bill, KOT, and Report printing.
@immutable
class PrinterAssignmentMap {
  final String? billPrinterId;
  final String? kotPrinterId;
  final String? reportPrinterId;

  const PrinterAssignmentMap({
    this.billPrinterId,
    this.kotPrinterId,
    this.reportPrinterId,
  });

  String? printerIdFor(PrinterRole role) {
    switch (role) {
      case PrinterRole.bill:
        return billPrinterId;
      case PrinterRole.kot:
        return kotPrinterId;
      case PrinterRole.report:
        return reportPrinterId;
    }
  }

  bool isAssigned(PrinterRole role) {
    final id = printerIdFor(role);
    return id != null && id.trim().isNotEmpty;
  }

  List<PrinterRole> rolesForPrinter(String printerId) {
    final roles = <PrinterRole>[];
    for (final role in PrinterRole.values) {
      if (printerIdFor(role) == printerId) {
        roles.add(role);
      }
    }
    return roles;
  }

  PrinterAssignmentMap withRole(PrinterRole role, String? printerId) {
    final cleanId = (printerId != null && printerId.trim().isNotEmpty)
        ? printerId.trim()
        : null;
    switch (role) {
      case PrinterRole.bill:
        return PrinterAssignmentMap(
          billPrinterId: cleanId,
          kotPrinterId: kotPrinterId,
          reportPrinterId: reportPrinterId,
        );
      case PrinterRole.kot:
        return PrinterAssignmentMap(
          billPrinterId: billPrinterId,
          kotPrinterId: cleanId,
          reportPrinterId: reportPrinterId,
        );
      case PrinterRole.report:
        return PrinterAssignmentMap(
          billPrinterId: billPrinterId,
          kotPrinterId: kotPrinterId,
          reportPrinterId: cleanId,
        );
    }
  }

  PrinterAssignmentMap clearPrinter(String printerId) {
    return PrinterAssignmentMap(
      billPrinterId: billPrinterId == printerId ? null : billPrinterId,
      kotPrinterId: kotPrinterId == printerId ? null : kotPrinterId,
      reportPrinterId: reportPrinterId == printerId ? null : reportPrinterId,
    );
  }

  Map<String, dynamic> toJson() => {
        'billPrinterId': billPrinterId,
        'kotPrinterId': kotPrinterId,
        'reportPrinterId': reportPrinterId,
      };

  factory PrinterAssignmentMap.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrinterAssignmentMap();
    String? readId(String key) {
      final raw = json[key]?.toString().trim();
      return (raw == null || raw.isEmpty) ? null : raw;
    }

    return PrinterAssignmentMap(
      billPrinterId: readId('billPrinterId') ?? readId('bill'),
      kotPrinterId: readId('kotPrinterId') ?? readId('kot'),
      reportPrinterId: readId('reportPrinterId') ?? readId('report'),
    );
  }
}

/// Queued raw ESC/POS print job persisted for automatic or manual retry.
@immutable
class PrintQueueJob {
  final String id;
  final PrinterRole role;
  final String title;
  final String? preferredPrinterId;
  final String payloadBase64;
  final int attempts;
  final int maxAttempts;
  final DateTime createdAt;
  final DateTime nextRetryAt;
  final String? lastError;

  const PrintQueueJob({
    required this.id,
    required this.role,
    required this.title,
    this.preferredPrinterId,
    required this.payloadBase64,
    this.attempts = 0,
    this.maxAttempts = 5,
    required this.createdAt,
    required this.nextRetryAt,
    this.lastError,
  });

  bool get isExhausted => attempts >= maxAttempts;

  PrintQueueJob copyWith({
    int? attempts,
    DateTime? nextRetryAt,
    String? lastError,
    String? preferredPrinterId,
  }) {
    return PrintQueueJob(
      id: id,
      role: role,
      title: title,
      preferredPrinterId: preferredPrinterId ?? this.preferredPrinterId,
      payloadBase64: payloadBase64,
      attempts: attempts ?? this.attempts,
      maxAttempts: maxAttempts,
      createdAt: createdAt,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
      lastError: lastError ?? this.lastError,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.wireValue,
        'title': title,
        'preferredPrinterId': preferredPrinterId,
        'payloadBase64': payloadBase64,
        'attempts': attempts,
        'maxAttempts': maxAttempts,
        'createdAt': createdAt.toIso8601String(),
        'nextRetryAt': nextRetryAt.toIso8601String(),
        if (lastError != null) 'lastError': lastError,
      };

  factory PrintQueueJob.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return PrintQueueJob(
      id: json['id']?.toString() ?? 'job_${now.millisecondsSinceEpoch}',
      role: PrinterRole.fromWire(json['role']?.toString()),
      title: json['title']?.toString() ?? 'Print Job',
      preferredPrinterId: json['preferredPrinterId']?.toString(),
      payloadBase64: json['payloadBase64']?.toString() ?? '',
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      maxAttempts: (json['maxAttempts'] as num?)?.toInt() ?? 5,
      createdAt: _parseDate(json['createdAt']) ?? now,
      nextRetryAt: _parseDate(json['nextRetryAt']) ?? now,
      lastError: json['lastError']?.toString(),
    );
  }
}

/// Complete persisted and server-synced printer configuration state.
@immutable
class PrinterSettingsConfig {
  final List<PrinterDevice> printers;
  final PrinterAssignmentMap assignments;
  final bool autoReconnect;
  final bool printQueueEnabled;
  final bool lowPaperAlertEnabled;
  final int lowPaperRollThreshold;
  final DateTime? lastSyncedAt;

  const PrinterSettingsConfig({
    this.printers = const [],
    this.assignments = const PrinterAssignmentMap(),
    this.autoReconnect = true,
    this.printQueueEnabled = true,
    this.lowPaperAlertEnabled = true,
    this.lowPaperRollThreshold = 120,
    this.lastSyncedAt,
  });

  List<PrinterDevice> get connectedPrinters =>
      printers.where((p) => p.isConnected).toList(growable: false);

  List<PrinterDevice> get lowPaperPrinters => printers
      .where((p) =>
          p.lowPaperDetected ||
          (lowPaperRollThreshold > 0 &&
              p.printCountSinceRollReset >= lowPaperRollThreshold))
      .toList(growable: false);

  PrinterDevice? findById(String? id) {
    if (id == null || id.trim().isEmpty) return null;
    for (final printer in printers) {
      if (printer.id == id) return printer;
    }
    return null;
  }

  PrinterSettingsConfig copyWith({
    List<PrinterDevice>? printers,
    PrinterAssignmentMap? assignments,
    bool? autoReconnect,
    bool? printQueueEnabled,
    bool? lowPaperAlertEnabled,
    int? lowPaperRollThreshold,
    DateTime? lastSyncedAt,
  }) {
    return PrinterSettingsConfig(
      printers: printers ?? this.printers,
      assignments: assignments ?? this.assignments,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      printQueueEnabled: printQueueEnabled ?? this.printQueueEnabled,
      lowPaperAlertEnabled: lowPaperAlertEnabled ?? this.lowPaperAlertEnabled,
      lowPaperRollThreshold:
          lowPaperRollThreshold ?? this.lowPaperRollThreshold,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'printers': printers.map((p) => p.toJson()).toList(),
        'assignments': assignments.toJson(),
        'autoReconnect': autoReconnect,
        'printQueueEnabled': printQueueEnabled,
        'lowPaperAlertEnabled': lowPaperAlertEnabled,
        'lowPaperRollThreshold': lowPaperRollThreshold,
        if (lastSyncedAt != null) 'lastSyncedAt': lastSyncedAt!.toIso8601String(),
      };

  factory PrinterSettingsConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrinterSettingsConfig();
    final rawList = json['printers'] as List<dynamic>? ?? const [];
    final devices = <PrinterDevice>[];
    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        devices.add(PrinterDevice.fromJson(item));
      } else if (item is Map) {
        devices.add(PrinterDevice.fromJson(Map<String, dynamic>.from(item)));
      }
    }

    final rawAssign = json['assignments'];
    final assignMap = rawAssign is Map<String, dynamic>
        ? rawAssign
        : (rawAssign is Map ? Map<String, dynamic>.from(rawAssign) : null);

    return PrinterSettingsConfig(
      printers: devices,
      assignments: PrinterAssignmentMap.fromJson(assignMap),
      autoReconnect: json['autoReconnect'] != false,
      printQueueEnabled: json['printQueueEnabled'] != false,
      lowPaperAlertEnabled: json['lowPaperAlertEnabled'] != false,
      lowPaperRollThreshold:
          (json['lowPaperRollThreshold'] as num?)?.toInt() ?? 120,
      lastSyncedAt: _parseDate(json['lastSyncedAt']),
    );
  }
}

DateTime? _parseDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  return DateTime.tryParse(raw.toString());
}
