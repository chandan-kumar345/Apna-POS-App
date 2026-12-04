import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../utils/printer_routing_algorithms.dart';

/// Result of probing a network ESC/POS thermal printer endpoint.
class NetworkPrinterProbeResult {
  final String host;
  final int port;
  final bool reachable;
  final int? latencyMs;
  final bool? lowPaper;

  const NetworkPrinterProbeResult({
    required this.host,
    required this.port,
    required this.reachable,
    this.latencyMs,
    this.lowPaper,
  });
}

/// Native `dart:io` TCP port-9100 client for ESC/POS LAN printers and subnet probes.
class PrinterSocketClient {
  Future<List<String>> getLocalIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final ips = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address.trim();
          if (PrinterDiscoveryAlgorithms.isValidIpv4(ip) &&
              !ip.startsWith('169.254.')) {
            ips.add(ip);
          }
        }
      }
      return ips;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterSocketClient.getLocalIpv4Addresses] $e');
      }
      return const [];
    }
  }

  Future<NetworkPrinterProbeResult> probeEndpoint(
    String host, {
    int port = 9100,
    Duration timeout = const Duration(milliseconds: 280),
    bool queryStatus = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      stopwatch.stop();

      bool? lowPaper;
      if (queryStatus) {
        lowPaper = await _readPaperStatus(socket);
      }

      return NetworkPrinterProbeResult(
        host: host,
        port: port,
        reachable: true,
        latencyMs: stopwatch.elapsedMilliseconds,
        lowPaper: lowPaper,
      );
    } catch (_) {
      return NetworkPrinterProbeResult(
        host: host,
        port: port,
        reachable: false,
      );
    } finally {
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }

  Future<bool?> _readPaperStatus(Socket socket) async {
    try {
      final completer = Completer<bool?>();
      final sub = socket.listen(
        (data) {
          for (final byte in data) {
            final parsed = PrinterHardwareStatusParser.parsePaperSensorByte(byte);
            if (parsed != null && !completer.isCompleted) {
              completer.complete(parsed.nearEnd || parsed.paperEnd);
              return;
            }
          }
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(null);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(null);
        },
      );

      // ESC/POS Real-Time Transmission Status (DLE EOT 4 - Paper Roll Sensor)
      socket.add(const [0x10, 0x04, 0x04]);
      await socket.flush();

      final result = await completer.future.timeout(
        const Duration(milliseconds: 220),
        onTimeout: () => null,
      );
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<bool> sendBytes(
    String host, {
    required int port,
    required List<int> bytes,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (bytes.isEmpty) return false;
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      socket.add(bytes);
      await socket.flush().timeout(timeout);
      await socket.close().timeout(const Duration(seconds: 2));
      return true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterSocketClient.sendBytes] $host:$port failed: $e');
      }
      return false;
    } finally {
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }
}
