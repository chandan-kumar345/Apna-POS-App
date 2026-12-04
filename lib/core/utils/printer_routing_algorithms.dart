import 'dart:math' as math;
import '../models/printer_settings_model.dart';

/// Deterministic resolution plan produced by [PrinterRoutingAlgorithms.resolveRoute].
class PrintRouteResolution {
  final PrinterRole requestedRole;
  final PrinterDevice? primary;
  final List<PrinterDevice> fallbacks;
  final bool usedFallback;
  final String reason;

  const PrintRouteResolution({
    required this.requestedRole,
    required this.primary,
    required this.fallbacks,
    required this.usedFallback,
    required this.reason,
  });

  List<PrinterDevice> get orderedCandidates => [
        ?primary,
        ...fallbacks,
      ];
}

/// Pure algorithms for multi-transport printer discovery, subnet generation,
/// canonical deduplication, and deterministic device priority ranking.
abstract final class PrinterDiscoveryAlgorithms {
  static final RegExp _ipv4Pattern = RegExp(
    r'^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$',
  );

  static bool isValidIpv4(String raw) => _ipv4Pattern.hasMatch(raw.trim());

  static bool isValidPort(int port) => port >= 1 && port <= 65535;

  /// Generates `/24` LAN IPv4 probe targets from active host interface IPs,
  /// prioritizing [priorityIps] (e.g. previously saved LAN printers) first.
  static List<String> buildSubnetProbeTargets(
    Iterable<String> localInterfaceIps, {
    Iterable<String> priorityIps = const [],
    int maxHostsPerSubnet = 253,
  }) {
    final selfSet = localInterfaceIps.map((e) => e.trim()).toSet();
    final seen = <String>{};
    final ordered = <String>[];

    for (final ip in priorityIps) {
      final clean = ip.trim();
      if (isValidIpv4(clean) && !selfSet.contains(clean) && seen.add(clean)) {
        ordered.add(clean);
      }
    }

    for (final ifaceIp in selfSet) {
      if (!isValidIpv4(ifaceIp)) continue;
      final octets = ifaceIp.split('.');
      final prefix = '${octets[0]}.${octets[1]}.${octets[2]}';
      var emitted = 0;

      // Probe common static POS printer range (.100-.150, .200-.254) ahead of lower DHCP range.
      final candidateHostIds = <int>[
        for (int h = 100; h <= 150; h++) h,
        for (int h = 200; h <= 254; h++) h,
        for (int h = 2; h < 100; h++) h,
        for (int h = 151; h < 200; h++) h,
      ];

      for (final host in candidateHostIds) {
        if (emitted >= maxHostsPerSubnet) break;
        final candidate = '$prefix.$host';
        if (selfSet.contains(candidate)) continue;
        if (seen.add(candidate)) {
          ordered.add(candidate);
          emitted++;
        }
      }
    }

    return ordered;
  }

  /// Merges [discovered] hardware entries into [existing] persisted printers,
  /// deduplicating by [PrinterDevice.canonicalKey], preserving user settings
  /// (paper width, roll counter, default flag), and ranking deterministically.
  static List<PrinterDevice> mergeAndRank({
    required List<PrinterDevice> existing,
    required List<PrinterDevice> discovered,
    required PrinterAssignmentMap assignments,
    bool markMissingSameTransportOffline = false,
    Set<PrinterTransport>? scannedTransports,
  }) {
    final byKey = <String, PrinterDevice>{};
    final discoveredKeys = <String>{};

    for (final prev in existing) {
      byKey[prev.canonicalKey] = prev;
    }

    for (final found in discovered) {
      final key = found.canonicalKey;
      discoveredKeys.add(key);
      final prev = byKey[key];
      if (prev == null) {
        byKey[key] = found;
      } else {
        byKey[key] = prev.copyWith(
          name: found.name.trim().isNotEmpty ? found.name.trim() : prev.name,
          address:
              found.address.trim().isNotEmpty ? found.address.trim() : prev.address,
          port: found.port,
          status: found.isConnected
              ? PrinterConnectionStatus.connected
              : (prev.isConnected
                  ? PrinterConnectionStatus.connected
                  : found.status),
          isDefault: prev.isDefault || found.isDefault,
          isSaved: prev.isSaved || found.isSaved,
          lowPaperDetected: prev.lowPaperDetected || found.lowPaperDetected,
          lastLatencyMs: found.lastLatencyMs ?? prev.lastLatencyMs,
          lastSeenAt: found.lastSeenAt ?? DateTime.now(),
        );
      }
    }

    if (markMissingSameTransportOffline && scannedTransports != null) {
      for (final entry in byKey.entries.toList()) {
        final dev = entry.value;
        if (scannedTransports.contains(dev.transport) &&
            !discoveredKeys.contains(entry.key) &&
            dev.isConnected == false) {
          byKey[entry.key] = dev.copyWith(
            status: dev.isSaved
                ? PrinterConnectionStatus.available
                : PrinterConnectionStatus.offline,
          );
        }
      }
    }

    final merged = byKey.values.toList();
    merged.sort((a, b) => _compareDevices(a, b, assignments));
    return merged;
  }

  static int _compareDevices(
    PrinterDevice a,
    PrinterDevice b,
    PrinterAssignmentMap assignments,
  ) {
    if (a.isConnected != b.isConnected) {
      return a.isConnected ? -1 : 1;
    }
    final aRoles = assignments.rolesForPrinter(a.id).length;
    final bRoles = assignments.rolesForPrinter(b.id).length;
    if (aRoles != bRoles) {
      return bRoles.compareTo(aRoles);
    }
    if (a.isAvailable != b.isAvailable) {
      return a.isAvailable ? -1 : 1;
    }
    if (a.isDefault != b.isDefault) {
      return a.isDefault ? -1 : 1;
    }
    final aConn = a.lastConnectedAt?.millisecondsSinceEpoch ?? 0;
    final bConn = b.lastConnectedAt?.millisecondsSinceEpoch ?? 0;
    if (aConn != bConn) {
      return bConn.compareTo(aConn);
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }
}

/// Deterministic role-based print router with explicit failover semantics.
abstract final class PrinterRoutingAlgorithms {
  /// Resolves the ordered list of printer candidates for [role].
  ///
  /// Resolution priority:
  /// 1. Explicit assignment for [role] (when connected or reconnectable)
  /// 2. Secondary role fallback (e.g. `report` -> `bill`, unassigned `kot` -> `bill`)
  /// 3. Currently connected printers (preferring default)
  /// 4. Saved/available printers (only when `config.autoReconnect` is enabled)
  static PrintRouteResolution resolveRoute({
    required PrinterRole role,
    required PrinterSettingsConfig config,
  }) {
    final seenIds = <String>{};
    final ordered = <PrinterDevice>[];
    String? primaryReason;

    bool isUsable(PrinterDevice dev) {
      if (dev.isConnected) return true;
      return config.autoReconnect && dev.isAvailable;
    }

    void addCandidate(PrinterDevice? dev, String reason) {
      if (dev == null) return;
      if (!isUsable(dev)) return;
      if (seenIds.add(dev.id)) {
        ordered.add(dev);
        primaryReason ??= reason;
      }
    }

    // 1. Direct role assignment
    final assignedId = config.assignments.printerIdFor(role);
    final assignedDev = config.findById(assignedId);
    addCandidate(assignedDev, 'Assigned to ${role.title}');

    // 2. Role-level fallback (Report falls back to Bill; unassigned KOT falls back to Bill)
    if (role == PrinterRole.report) {
      addCandidate(
        config.findById(config.assignments.billPrinterId),
        'Fallback to Bill Printer',
      );
    } else if (role == PrinterRole.kot && assignedId == null) {
      addCandidate(
        config.findById(config.assignments.billPrinterId),
        'Fallback to Bill Printer',
      );
    }

    // 3. Active connected printers
    final connected = config.printers.where((p) => p.isConnected).toList()
      ..sort((a, b) => (b.isDefault ? 1 : 0).compareTo(a.isDefault ? 1 : 0));
    for (final dev in connected) {
      addCandidate(dev, 'Active connected printer');
    }

    // 4. Auto-reconnect candidates (available saved or default printers)
    if (config.autoReconnect) {
      final avail = config.printers.where((p) => !p.isConnected && p.isAvailable).toList()
        ..sort((a, b) {
          if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
          return (b.isSaved ? 1 : 0).compareTo(a.isSaved ? 1 : 0);
        });
      for (final dev in avail) {
        addCandidate(dev, 'Auto-reconnect candidate');
      }
    }

    if (ordered.isEmpty) {
      return PrintRouteResolution(
        requestedRole: role,
        primary: null,
        fallbacks: const [],
        usedFallback: false,
        reason: 'No connected or reconnectable printer available',
      );
    }

    final primary = ordered.first;
    final usedFallback = assignedDev == null || primary.id != assignedDev.id;
    return PrintRouteResolution(
      requestedRole: role,
      primary: primary,
      fallbacks: ordered.sublist(1),
      usedFallback: usedFallback,
      reason: primaryReason ?? 'Resolved printer',
    );
  }
}

/// Offline print queue scheduling and retry backoff algorithms.
abstract final class PrintQueueAlgorithms {
  static const int maxQueueCapacity = 50;

  /// Deterministic truncated binary exponential backoff:
  /// `min(maxSeconds, baseSeconds * 2^attempt)`.
  static Duration computeNextRetryDelay(
    int attempt, {
    int baseSeconds = 5,
    int maxSeconds = 300,
  }) {
    final clampedAttempt = attempt.clamp(0, 12);
    final multiplier = math.pow(2, clampedAttempt).toInt();
    final seconds = math.min(maxSeconds, baseSeconds * multiplier);
    return Duration(seconds: seconds);
  }

  /// Appends [job] to [queue], dropping oldest completed/exhausted entries if
  /// capacity exceeds [maxQueueCapacity].
  static List<PrintQueueJob> enqueueJob(
    List<PrintQueueJob> queue,
    PrintQueueJob job,
  ) {
    final next = List<PrintQueueJob>.from(queue)..add(job);
    while (next.length > maxQueueCapacity) {
      next.removeAt(0);
    }
    return next;
  }

  /// Splits [queue] into jobs eligible for execution at [now] vs deferred jobs.
  static ({List<PrintQueueJob> ready, List<PrintQueueJob> deferred})
      partitionDrainable(
    List<PrintQueueJob> queue,
    DateTime now, {
    bool forceRetryAll = false,
  }) {
    final ready = <PrintQueueJob>[];
    final deferred = <PrintQueueJob>[];

    for (final job in queue) {
      if (forceRetryAll) {
        ready.add(job);
      } else if (!job.isExhausted && !job.nextRetryAt.isAfter(now)) {
        ready.add(job);
      } else {
        deferred.add(job);
      }
    }
    return (ready: ready, deferred: deferred);
  }
}

/// Decodes real-time ESC/POS printer status response frames (`DLE EOT n`).
abstract final class PrinterHardwareStatusParser {
  /// Parses the 1-byte response from `DLE EOT 4` (`[0x10, 0x04, 0x04]`),
  /// returning `true` when paper near-end or paper-end sensors report alert.
  /// Returns `null` when [statusByte] is not a valid ESC/POS response frame
  /// (bit 4 fixed 1, bits 0,1,7 fixed 0 -> mask `0x93 == 0x12`).
  static ({bool nearEnd, bool paperEnd})? parsePaperSensorByte(int statusByte) {
    if ((statusByte & 0x93) != 0x12) {
      return null;
    }
    final nearEnd = (statusByte & 0x0C) == 0x0C;
    final paperEnd = (statusByte & 0x60) == 0x60;
    return (nearEnd: nearEnd, paperEnd: paperEnd);
  }
}
