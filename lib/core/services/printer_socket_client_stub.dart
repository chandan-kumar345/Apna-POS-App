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

/// Web stub for raw TCP socket printer communication (raw sockets are unavailable in browsers).
class PrinterSocketClient {
  Future<List<String>> getLocalIpv4Addresses() async => const [];

  Future<NetworkPrinterProbeResult> probeEndpoint(
    String host, {
    int port = 9100,
    Duration timeout = const Duration(milliseconds: 280),
    bool queryStatus = false,
  }) async {
    return NetworkPrinterProbeResult(host: host, port: port, reachable: false);
  }

  Future<bool> sendBytes(
    String host, {
    required int port,
    required List<int> bytes,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    return false;
  }
}
