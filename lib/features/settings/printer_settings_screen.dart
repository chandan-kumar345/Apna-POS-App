import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/database/database_service.dart';
import '../../core/models/printer_settings_model.dart';
import '../../core/services/printer_settings_service.dart';
import '../../core/utils/printer_routing_algorithms.dart';

/// Shared visual design tokens for the Light-Porcelain Neumorphic Printer Settings UI.
abstract final class _PrinterTheme {
  static const Color pageTop = Color(0xFFEDF3FA);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color headerSky = Color(0xFFD6E6FC);
  static const Color headerSkySoft = Color(0xFFEAF2FE);
  static const Color headerWaveTop = Color(0xFFFFFFFF);
  static const Color headerWaveBottom = Color(0xFFF6FAFF);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF5F9FF);
  static const Color subTileTop = Color(0xFFFAFDFE);
  static const Color subTileBottom = Color(0xFFF2F7FF);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);

  static const Color cobaltStart = Color(0xFF0A66FF);
  static const Color cobaltEnd = Color(0xFF2889FF);
  static const Color brandBlue = Color(0xFF156EF5);
  static const Color selectedTintTop = Color(0xFFEBF4FF);
  static const Color selectedTintBottom = Color(0xFFF7FBFF);
  static const Color selectedBorder = Color(0xFF2484F7);

  static const Color peachBannerTop = Color(0xFFFFF4E8);
  static const Color peachBannerBottom = Color(0xFFFFFAF4);
  static const Color peachBannerBorder = Color(0xFFFCE0C5);
  static const Color dangerInk = Color(0xFFA8221D);

  static const Color green = Color(0xFF16A34A);
  static const Color greenBright = Color(0xFF22C55E);
  static const Color recBgTop = Color(0xFFE6F8ED);
  static const Color recBgBottom = Color(0xFFF3FCF7);
  static const Color recBorder = Color(0xFFC3EDD4);
  static const Color recInk = Color(0xFF14532D);

  static List<BoxShadow> get cardShadows => [
        BoxShadow(
          color: const Color(0xFFB8CBE4).withValues(alpha: 0.40),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.94),
          blurRadius: 8,
          offset: const Offset(-2, -2),
        ),
      ];

  static List<BoxShadow> get softShadows => [
        BoxShadow(
          color: const Color(0xFFB9CCE6).withValues(alpha: 0.34),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.96),
          blurRadius: 6,
          offset: const Offset(-2, -2),
        ),
      ];

  static List<BoxShadow> get cobaltShadows => [
        BoxShadow(
          color: cobaltStart.withValues(alpha: 0.30),
          blurRadius: 12,
          offset: const Offset(0, 5),
        ),
      ];

  static ThemeData lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: cobaltStart,
        brightness: Brightness.light,
        surface: Colors.white,
        onSurface: ink,
      ),
      scaffoldBackgroundColor: pageTop,
      canvasColor: Colors.white,
      cardColor: Colors.white,
      iconTheme: const IconThemeData(color: ink),
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FBFF),
        labelStyle: const TextStyle(
          color: inkSecondary,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(
          color: muted,
          fontWeight: FontWeight.w500,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandBlue, width: 1.4),
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        textStyle: TextStyle(
          color: ink,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Colors.white,
        selectedColor: selectedTintTop,
        labelStyle: const TextStyle(
          color: ink,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: const TextStyle(
          color: cobaltStart,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        side: const BorderSide(color: Color(0xFFDDE7F6)),
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        textStyle: TextStyle(
          color: ink,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Interactive Light-Porcelain Neumorphism Printer Settings Screen supporting
/// multi-transport discovery (Bluetooth, LAN TCP :9100, USB/Windows), role-based
/// assignment (Bill, KOT, Report), Test Print, Auto-Reconnect, Print Queue retry,
/// and Low-Paper alerting.
class PrinterSettingsScreen extends StatefulWidget {
  final PrinterSettingsService? service;

  const PrinterSettingsScreen({super.key, this.service});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  late final PrinterSettingsService _service =
      widget.service ?? PrinterSettingsService();

  String? _connectingPrinterId;
  bool _isTestingPrint = false;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
    _service.initialize(triggerDiscovery: true);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  String get _restaurantName {
    try {
      final name = DatabaseService().restaurant?.name ?? '';
      return name.trim().isNotEmpty ? name.trim() : 'Apna POS Outlet';
    } catch (_) {
      return 'Apna POS Outlet';
    }
  }

  Future<void> _handleTransportTap(PrinterTransport? transport) async {
    if (transport == PrinterTransport.network) {
      await _showAddPrinterModal(initialTransport: PrinterTransport.network);
      return;
    }
    if (transport == null) {
      // Auto Scan Nearby: clear filter and scan all transports cleanly
      _service.setTransportFilter(null);
      await _service.scanPrinters(includeLanSubnet: true);
      if (!mounted) return;
      _showToast('Nearby printer scan completed (${_service.printers.length} found)');
      return;
    }

    // Toggle transport filter or run targeted scan if unselected
    final current = _service.selectedTransportFilter;
    _service.setTransportFilter(current == transport ? null : transport);
    await _service.scanPrinters(
      targetTransport: transport,
      includeLanSubnet: false,
    );
  }

  Future<void> _handleConnectToggle(PrinterDevice device) async {
    if (_connectingPrinterId != null) return;
    setState(() => _connectingPrinterId = device.id);
    try {
      if (device.isConnected) {
        await _service.disconnectPrinter(device);
        if (mounted) _showToast('${device.name} disconnected');
      } else {
        final ok = await _service.connectPrinter(device);
        if (!mounted) return;
        _showToast(
          ok
              ? '${device.name} connected and ready!'
              : (_service.lastError ?? 'Unable to connect to ${device.name}'),
          isError: !ok,
        );
      }
    } finally {
      if (mounted) setState(() => _connectingPrinterId = null);
    }
  }

  Future<void> _handleTestPrint(PrinterDevice? target) async {
    if (_isTestingPrint) return;
    setState(() => _isTestingPrint = true);
    try {
      final ok = await _service.sendTestPrint(
        device: target,
        restaurantName: _restaurantName,
      );
      if (!mounted) return;
      _showToast(
        ok
            ? 'Test receipt sent to ${target?.name ?? "printer"}!'
            : (_service.lastError ?? 'Test print failed. Check printer connection.'),
        isError: !ok,
      );
    } finally {
      if (mounted) setState(() => _isTestingPrint = false);
    }
  }

  void _showToast(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor: isError ? _PrinterTheme.dangerInk : _PrinterTheme.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final pinBottomCta = screenHeight >= 520;
    final printers = _service.filteredPrinters;
    final connectedPrinters = _service.connectedPrinters;
    final primaryConnected =
        connectedPrinters.isNotEmpty ? connectedPrinters.first : null;
    final lowPaperDevices = _service.config.lowPaperPrinters;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Theme(
        data: _PrinterTheme.lightTheme(),
        child: Scaffold(
        backgroundColor: _PrinterTheme.pageTop,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _PrinterTheme.pageTop,
                _PrinterTheme.pageMid,
                _PrinterTheme.pageBottom,
              ],
            ),
          ),
          child: Column(
            children: [
              _PrinterHeaderBanner(onBack: () => Navigator.maybePop(context)),
              if (_service.isScanning || _service.isSyncing)
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _PrinterTheme.brandBlue,
                  ),
                ),
              Expanded(
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            12,
                            8,
                            12,
                            pinBottomCta ? 12 : 18,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 600),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildStatusBanner(
                                    connectedCount: connectedPrinters.length,
                                    primaryPrinter: primaryConnected,
                                  ),
                                  if (_service.config.lowPaperAlertEnabled &&
                                      (lowPaperDevices.isNotEmpty ||
                                          _service.lowPaperWarningMessage != null)) ...[
                                    const SizedBox(height: 8),
                                    _buildLowPaperAlertBanner(lowPaperDevices),
                                  ],
                                  const SizedBox(height: 9),
                                  _buildAddConnectTransportCard(),
                                  const SizedBox(height: 9),
                                  _buildAvailablePrintersCard(printers),
                                  const SizedBox(height: 9),
                                  _buildPrinterAssignmentCard(),
                                  const SizedBox(height: 9),
                                  _buildMoreSettingsCard(),
                                  const SizedBox(height: 9),
                                  _buildRecommendationCard(),
                                  if (!pinBottomCta) ...[
                                    const SizedBox(height: 12),
                                    _buildAddPrinterCtaButton(),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (pinBottomCta) _buildStickyBottomBar(context),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildStatusBanner({
    required int connectedCount,
    required PrinterDevice? primaryPrinter,
  }) {
    final isConnected = connectedCount > 0 && primaryPrinter != null;
    final bgColors = isConnected
        ? const [Color(0xFFECFDF3), Color(0xFFF7FEF9)]
        : const [_PrinterTheme.peachBannerTop, _PrinterTheme.peachBannerBottom];
    final borderColor =
        isConnected ? const Color(0xFFBBF7D0) : _PrinterTheme.peachBannerBorder;

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: bgColors,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: _PrinterTheme.softShadows,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isVeryNarrow = constraints.maxWidth < 290;
          final actionPill = _GlossyCobaltPillButton(
            icon: isConnected ? Icons.receipt_long_rounded : Icons.link_rounded,
            label: isConnected
                ? (_isTestingPrint ? 'Printing...' : 'Test Print')
                : 'Quick Setup',
            isBusy: _isTestingPrint,
            onTap: isConnected
                ? () => _handleTestPrint(primaryPrinter)
                : _showQuickSetupModal,
          );
          final textCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isConnected
                    ? '$connectedCount ${connectedCount == 1 ? "Printer" : "Printers"} Connected'
                    : 'No Printer Connected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: isConnected
                      ? const Color(0xFF15803D)
                      : _PrinterTheme.dangerInk,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                isConnected
                    ? '${primaryPrinter.name} (${primaryPrinter.subtitleAddress}) Ready'
                    : 'Connect a printer to start printing.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.6,
                  fontWeight: FontWeight.w600,
                  color: _PrinterTheme.inkSecondary,
                ),
              ),
            ],
          );

          if (isVeryNarrow) {
            return Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StatusPrinterBadge(isConnected: isConnected),
                    const SizedBox(width: 8),
                    Flexible(child: textCol),
                  ],
                ),
                actionPill,
              ],
            );
          }

          return Row(
            children: [
              _StatusPrinterBadge(isConnected: isConnected),
              const SizedBox(width: 9),
              Expanded(child: textCol),
              const SizedBox(width: 8),
              actionPill,
            ],
          );
        },
      ),
    );
  }

  Widget _buildLowPaperAlertBanner(List<PrinterDevice> lowPaperDevices) {
    final names = lowPaperDevices.map((d) => d.name).join(', ');
    final message = _service.lowPaperWarningMessage ??
        'Low paper roll detected on ${names.isNotEmpty ? names : "printer"}. Keep a spare roll ready.';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFD97706),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF92400E),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (lowPaperDevices.isNotEmpty)
            TextButton(
              onPressed: () async {
                for (final d in lowPaperDevices) {
                  await _service.updateDeviceConfiguration(
                    d.id,
                    resetPaperCounter: true,
                  );
                }
                if (mounted) _showToast('Paper roll counter reset');
              },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Reset Roll',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: _PrinterTheme.brandBlue,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAddConnectTransportCard() {
    final activeFilter = _service.selectedTransportFilter;
    final options = [
      (
        transport: PrinterTransport.bluetooth,
        icon: Icons.bluetooth_rounded,
        title: 'Bluetooth',
        subtitle: 'Printer',
        isSelected: activeFilter == PrinterTransport.bluetooth,
      ),
      (
        transport: PrinterTransport.network,
        icon: Icons.wifi_rounded,
        title: 'Network (IP)',
        subtitle: 'Printer',
        isSelected: activeFilter == PrinterTransport.network,
      ),
      (
        transport: PrinterTransport.usb,
        icon: Icons.usb_rounded,
        title: 'USB / OTG',
        subtitle: 'Printer',
        isSelected: activeFilter == PrinterTransport.usb,
      ),
      (
        transport: null,
        icon: Icons.qr_code_scanner_rounded,
        title: 'Auto Scan',
        subtitle: 'Nearby',
        isSelected: _service.isScanning,
      ),
    ];

    return _buildSectionCard(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add / Connect Printer',
            style: TextStyle(
              fontSize: 13.8,
              fontWeight: FontWeight.w800,
              color: _PrinterTheme.ink,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 9),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 7.0;
              final columns = constraints.maxWidth >= 300 ? 4 : 2;
              final tileWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final opt in options)
                    SizedBox(
                      width: tileWidth,
                      child: _TransportSelectorTile(
                        icon: opt.icon,
                        title: opt.title,
                        subtitle: opt.subtitle,
                        selected: opt.isSelected,
                        onTap: () => _handleTransportTap(opt.transport),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAvailablePrintersCard(List<PrinterDevice> printers) {
    return _buildSectionCard(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.print_outlined,
                color: _PrinterTheme.brandBlue,
                size: 17.5,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: RichText(
                      maxLines: 1,
                      text: TextSpan(
                        text: 'Available Printers ',
                        style: const TextStyle(
                          fontSize: 13.6,
                          fontWeight: FontWeight.w800,
                          color: _PrinterTheme.ink,
                          letterSpacing: -0.2,
                        ),
                        children: [
                          TextSpan(
                            text: '(${printers.length})',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _PrinterTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _service.isScanning
                    ? null
                    : () => _service.scanPrinters(
                          targetTransport: _service.selectedTransportFilter,
                          includeLanSubnet: true,
                        ),
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFFFFFF), Color(0xFFEFF5FE)],
                    ),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: const Color(0xFFD0DEF2),
                      width: 1.0,
                    ),
                    boxShadow: _PrinterTheme.softShadows,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.refresh_rounded,
                        size: 13.5,
                        color: _service.isScanning
                            ? _PrinterTheme.muted
                            : _PrinterTheme.cobaltStart,
                      ),
                      const SizedBox(width: 3.5),
                      Text(
                        _service.isScanning ? 'Scanning' : 'Refresh',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _PrinterTheme.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_service.scanStageMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _service.scanStageMessage!,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _PrinterTheme.brandBlue,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (printers.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F8FE),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFDDE7F6)),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.print_disabled_outlined,
                    size: 26,
                    color: _PrinterTheme.muted,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _service.selectedTransportFilter == null
                        ? 'No printers discovered yet'
                        : 'No ${_service.selectedTransportFilter!.displayLabel} printers found',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _PrinterTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Pair a Bluetooth printer, connect to Wi-Fi/LAN, or tap Add Printer below.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _PrinterTheme.muted,
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (int i = 0; i < printers.length; i++) ...[
                  _AvailablePrinterRow(
                    device: printers[i],
                    assignedRoles:
                        _service.assignments.rolesForPrinter(printers[i].id),
                    isConnecting: _connectingPrinterId == printers[i].id,
                    onConnectToggle: () => _handleConnectToggle(printers[i]),
                    onConfigure: () => _showDeviceConfigSheet(printers[i]),
                    onMenuAction: (action) =>
                        _handleDeviceMenuAction(printers[i], action),
                  ),
                  if (i < printers.length - 1) const SizedBox(height: 9),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPrinterAssignmentCard() {
    final assignments = _service.assignments;
    final roleSpecs = [
      (
        role: PrinterRole.bill,
        icon: Icons.receipt_long_outlined,
        bgTop: const Color(0xFFEAF3FF),
        bgBottom: const Color(0xFFDBEAFE),
        border: const Color(0xFFC5DCFD),
        iconColor: const Color(0xFF1D62E8),
      ),
      (
        role: PrinterRole.kot,
        icon: Icons.room_service_outlined,
        bgTop: const Color(0xFFFFF5E8),
        bgBottom: const Color(0xFFFEEAD2),
        border: const Color(0xFFFBDAC0),
        iconColor: const Color(0xFFD97706),
      ),
      (
        role: PrinterRole.report,
        icon: Icons.bar_chart_rounded,
        bgTop: const Color(0xFFF5EEFF),
        bgBottom: const Color(0xFFEBDCFF),
        border: const Color(0xFFDCC6FA),
        iconColor: const Color(0xFF7C3AED),
      ),
    ];

    return _buildSectionCard(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _showRoleAssignmentModal(),
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                const Icon(
                  Icons.layers_rounded,
                  color: _PrinterTheme.brandBlue,
                  size: 17.5,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Printer Assignment',
                        style: TextStyle(
                          fontSize: 13.6,
                          fontWeight: FontWeight.w800,
                          color: _PrinterTheme.ink,
                          letterSpacing: -0.2,
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        'Choose how each printer will be used.',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: _PrinterTheme.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: _PrinterTheme.inkSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 7.0;
              final columns = constraints.maxWidth >= 305 ? 3 : 2;
              final cardW =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final spec in roleSpecs)
                    SizedBox(
                      width: cardW,
                      child: _RoleAssignmentCard(
                        title: spec.role.title,
                        icon: spec.icon,
                        bgTop: spec.bgTop,
                        bgBottom: spec.bgBottom,
                        border: spec.border,
                        iconColor: spec.iconColor,
                        assignedPrinterName: _service.config
                            .findById(assignments.printerIdFor(spec.role))
                            ?.name,
                        onTap: () => _showRoleAssignmentModal(
                          focusRole: spec.role,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMoreSettingsCard() {
    final cfg = _service.config;
    final pendingCount = _service.pendingQueueCount;

    return _buildSectionCard(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.settings_outlined,
                color: _PrinterTheme.brandBlue,
                size: 17,
              ),
              SizedBox(width: 6),
              Text(
                'More Settings',
                style: TextStyle(
                  fontSize: 13.6,
                  fontWeight: FontWeight.w800,
                  color: _PrinterTheme.ink,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          LayoutBuilder(
            builder: (context, constraints) {
              final items = [
                _MoreSettingItem(
                  icon: Icons.autorenew_rounded,
                  label: 'Auto\nReconnect',
                  value: cfg.autoReconnect,
                  onChanged: _service.setAutoReconnect,
                ),
                _MoreSettingItem(
                  icon: Icons.queue_play_next_rounded,
                  label: pendingCount > 0
                      ? 'Print Queue\n($pendingCount Failed)'
                      : 'Print Queue\n(Retry Failed)',
                  highlightSubtitle: pendingCount > 0,
                  value: cfg.printQueueEnabled,
                  onLabelTap: _showPrintQueueSheet,
                  onChanged: _service.setPrintQueueEnabled,
                ),
                _MoreSettingItem(
                  icon: Icons.notifications_none_rounded,
                  label: 'Low Paper\nAlert',
                  value: cfg.lowPaperAlertEnabled,
                  onChanged: _service.setLowPaperAlertEnabled,
                ),
              ];

              if (constraints.maxWidth < 330) {
                return Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final item in items)
                      SizedBox(
                        width: (constraints.maxWidth - 10) / 2,
                        child: item,
                      ),
                  ],
                );
              }

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 10, child: items[0]),
                    const VerticalDivider(
                      width: 10,
                      thickness: 1,
                      color: Color(0xFFE1E9F5),
                    ),
                    Expanded(flex: 12, child: items[1]),
                    const VerticalDivider(
                      width: 10,
                      thickness: 1,
                      color: Color(0xFFE1E9F5),
                    ),
                    Expanded(flex: 10, child: items[2]),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendationCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_PrinterTheme.recBgTop, _PrinterTheme.recBgBottom],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _PrinterTheme.recBorder, width: 1.1),
        boxShadow: _PrinterTheme.softShadows,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(
              color: Color(0xFFD6F7E2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lightbulb_rounded,
              color: Color(0xFF16A34A),
              size: 16,
            ),
          ),
          const SizedBox(width: 9),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Our Recommendation',
                  style: TextStyle(
                    fontSize: 12.4,
                    fontWeight: FontWeight.w800,
                    color: _PrinterTheme.recInk,
                    letterSpacing: -0.2,
                  ),
                ),
                SizedBox(height: 1.5),
                Text(
                  'Use separate printers for Bill and KOT, enable Auto Reconnect, and keep a static IP for network printers for better stability.',
                  style: TextStyle(
                    fontSize: 10.2,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: _PrinterTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 46,
            height: 42,
            child: Image.asset(
              'assets/images/printer_shop_3d.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.storefront_rounded,
                color: _PrinterTheme.green,
                size: 30,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBottomBar(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _PrinterTheme.pageMid.withValues(alpha: 0.0),
            _PrinterTheme.pageBottom.withValues(alpha: 0.94),
            _PrinterTheme.pageBottom,
          ],
        ),
      ),
      padding: EdgeInsets.fromLTRB(12, 6, 12, 10 + bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: _buildAddPrinterCtaButton(),
        ),
      ),
    );
  }

  Widget _buildAddPrinterCtaButton() {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_PrinterTheme.cobaltEnd, _PrinterTheme.cobaltStart],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: _PrinterTheme.cobaltShadows,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showAddPrinterModal(),
          borderRadius: BorderRadius.circular(22),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: _PrinterTheme.cobaltStart,
                  size: 14.5,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Add Printer',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(14, 13, 14, 14),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_PrinterTheme.cardTop, _PrinterTheme.cardBottom],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white, width: 1.4),
        boxShadow: _PrinterTheme.cardShadows,
      ),
      child: child,
    );
  }

  Future<void> _handleDeviceMenuAction(
    PrinterDevice device,
    String action,
  ) async {
    switch (action) {
      case 'test_print':
        await _handleTestPrint(device);
        break;
      case 'assign_bill':
        await _service.assignRole(PrinterRole.bill, device.id);
        if (mounted) _showToast('${device.name} assigned as Bill Printer');
        break;
      case 'assign_kot':
        await _service.assignRole(PrinterRole.kot, device.id);
        if (mounted) _showToast('${device.name} assigned as KOT Printer');
        break;
      case 'assign_report':
        await _service.assignRole(PrinterRole.report, device.id);
        if (mounted) _showToast('${device.name} assigned as Report Printer');
        break;
      case 'configure':
        await _showDeviceConfigSheet(device);
        break;
      case 'toggle_connect':
        await _handleConnectToggle(device);
        break;
      case 'forget':
        await _service.removePrinter(device.id);
        if (mounted) _showToast('${device.name} removed');
        break;
    }
  }

  Widget _buildPaperWidthSelector(
    ThermalPaperWidth selected,
    ValueChanged<ThermalPaperWidth> onChanged, {
    String label = 'Paper Roll:',
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: _PrinterTheme.ink,
          ),
        ),
        for (final width in ThermalPaperWidth.values)
          ChoiceChip(
            label: Text(
              width.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected == width ? FontWeight.w700 : FontWeight.w600,
                color: selected == width
                    ? _PrinterTheme.cobaltStart
                    : _PrinterTheme.ink,
              ),
            ),
            selected: selected == width,
            backgroundColor: Colors.white,
            selectedColor: _PrinterTheme.selectedTintTop,
            checkmarkColor: _PrinterTheme.cobaltStart,
            side: BorderSide(
              color: selected == width
                  ? _PrinterTheme.selectedBorder
                  : const Color(0xFFDDE7F6),
            ),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: (_) => onChanged(width),
          ),
      ],
    );
  }

  Future<void> _showAddPrinterModal({
    PrinterTransport initialTransport = PrinterTransport.network,
  }) async {
    final nameCtrl = TextEditingController();
    final ipCtrl = TextEditingController();
    final portCtrl = TextEditingController(text: '9100');
    var paperWidth = ThermalPaperWidth.mm58;
    var activeTab = initialTransport;
    String? formError;
    var isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Theme(
          data: _PrinterTheme.lightTheme(),
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
              return Container(
                margin: EdgeInsets.fromLTRB(10, 0, 10, bottomInset + 10),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: _PrinterTheme.cardShadows,
                ),
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Add / Connect Printer',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: _PrinterTheme.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheetCtx),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: _PrinterTheme.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final mode in [
                          PrinterTransport.network,
                          PrinterTransport.bluetooth,
                          PrinterTransport.usb,
                        ])
                          ChoiceChip(
                            label: Text(mode.displayLabel),
                            selected: activeTab == mode,
                            backgroundColor: Colors.white,
                            selectedColor: _PrinterTheme.selectedTintTop,
                            checkmarkColor: _PrinterTheme.cobaltStart,
                            side: BorderSide(
                              color: activeTab == mode
                                  ? _PrinterTheme.selectedBorder
                                  : const Color(0xFFDDE7F6),
                            ),
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: activeTab == mode
                                  ? _PrinterTheme.cobaltStart
                                  : _PrinterTheme.inkSecondary,
                            ),
                            onSelected: (_) {
                              setSheetState(() {
                                activeTab = mode;
                                formError = null;
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (activeTab == PrinterTransport.network) ...[
                      TextField(
                        controller: nameCtrl,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _PrinterTheme.ink,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Printer Name (Optional)',
                          hintText: 'e.g. Kitchen LAN / Billing Counter',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: ipCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: _PrinterTheme.ink,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Static IP Address *',
                                hintText: '192.168.1.101',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 1,
                            child: TextField(
                              controller: portCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: _PrinterTheme.ink,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Port',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildPaperWidthSelector(
                        paperWidth,
                        (w) => setSheetState(() => paperWidth = w),
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          formError!,
                          style: const TextStyle(
                            color: _PrinterTheme.dangerInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                final ip = ipCtrl.text.trim();
                                final port =
                                    int.tryParse(portCtrl.text.trim()) ?? -1;
                                if (!PrinterDiscoveryAlgorithms.isValidIpv4(ip)) {
                                  setSheetState(() {
                                    formError =
                                        'Enter a valid IPv4 address like 192.168.1.101';
                                  });
                                  return;
                                }
                                if (!PrinterDiscoveryAlgorithms.isValidPort(port)) {
                                  setSheetState(() {
                                    formError = 'Port must be between 1 and 65535';
                                  });
                                  return;
                                }
                                setSheetState(() => isSubmitting = true);
                                try {
                                  final dev = await _service.addNetworkPrinter(
                                    name: nameCtrl.text,
                                    ipAddress: ip,
                                    port: port,
                                    paperWidth: paperWidth,
                                  );
                                  if (!sheetCtx.mounted) return;
                                  Navigator.pop(sheetCtx);
                                  _showToast(
                                    dev.isConnected
                                        ? '${dev.name} connected!'
                                        : '${dev.name} saved (tap Connect when online)',
                                  );
                                } catch (e) {
                                  setSheetState(() {
                                    isSubmitting = false;
                                    formError = e.toString();
                                  });
                                }
                              },
                        icon: isSubmitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.wifi_rounded),
                        label: const Text('Save & Connect IP Printer'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _PrinterTheme.cobaltStart,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _PrinterTheme.selectedTintTop,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFC5DCFD),
                          ),
                        ),
                        child: Text(
                          activeTab == PrinterTransport.bluetooth
                              ? '1. Turn on your thermal printer and pair it in phone/Windows Bluetooth settings (PIN usually 0000 or 1234).\n2. Tap "Scan Now" below to detect and connect.'
                              : '1. Plug your thermal printer via USB OTG cable or USB port.\n2. Tap "Scan Now" to detect installed spooler & USB/COM printers.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: _PrinterTheme.inkSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: () async {
                          Navigator.pop(sheetCtx);
                          _service.setTransportFilter(activeTab);
                          await _service.scanPrinters(targetTransport: activeTab);
                          if (mounted) {
                            _showToast(
                              '${activeTab.displayLabel} scan finished',
                            );
                          }
                        },
                        icon: const Icon(Icons.search_rounded),
                        label: Text('Scan ${activeTab.displayLabel} Now'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _PrinterTheme.cobaltStart,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
        );
      },
    );
  }

  Future<void> _showDeviceConfigSheet(PrinterDevice device) async {
    final nameCtrl = TextEditingController(text: device.name);
    var paperWidth = device.paperWidth;
    var isDefault = device.isDefault;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Theme(
          data: _PrinterTheme.lightTheme(),
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
              return Container(
                margin: EdgeInsets.fromLTRB(10, 0, 10, bottomInset + 10),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Configure ${device.name}',
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: _PrinterTheme.ink,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: _PrinterTheme.ink,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${device.transport.displayLabel} • ${device.subtitleAddress}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: _PrinterTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: nameCtrl,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _PrinterTheme.ink,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Printer Alias',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildPaperWidthSelector(
                        paperWidth,
                        (w) => setSheetState(() => paperWidth = w),
                        label: 'Paper Width:',
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Set as Default Fallback Printer',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: _PrinterTheme.ink,
                          ),
                        ),
                        value: isDefault,
                        onChanged: (v) => setSheetState(() => isDefault = v),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await _handleTestPrint(device);
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _PrinterTheme.ink,
                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                              icon: const Icon(Icons.print_rounded, size: 17),
                              label: const Text('Test Print'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await _service.updateDeviceConfiguration(
                                  device.id,
                                  resetPaperCounter: true,
                                );
                                if (sheetCtx.mounted) {
                                  _showToast('Paper roll counter reset');
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _PrinterTheme.ink,
                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                              icon: const Icon(Icons.restart_alt_rounded, size: 17),
                              label: const Text('New Roll'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () async {
                          await _service.updateDeviceConfiguration(
                            device.id,
                            name: nameCtrl.text,
                            paperWidth: paperWidth,
                            isDefault: isDefault,
                          );
                          if (!sheetCtx.mounted) return;
                          Navigator.pop(sheetCtx);
                          _showToast('Configuration updated');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _PrinterTheme.cobaltStart,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Save Printer Settings'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _showRoleAssignmentModal({PrinterRole? focusRole}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Theme(
          data: _PrinterTheme.lightTheme(),
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final printers = _service.printers;
              final assignments = _service.assignments;

              return Container(
                margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Assign Printers by Role',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: _PrinterTheme.ink,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: _PrinterTheme.ink,
                            ),
                          ),
                        ],
                      ),
                      const Text(
                        'Route receipts, kitchen KOTs, and sales reports to separate printers.',
                        style: TextStyle(
                          fontSize: 12,
                          color: _PrinterTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final role in PrinterRole.values) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: focusRole == role
                                ? _PrinterTheme.selectedTintTop
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: focusRole == role
                                  ? _PrinterTheme.selectedBorder
                                  : const Color(0xFFDDE7F6),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                role.title,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: _PrinterTheme.ink,
                                ),
                              ),
                              Text(
                                role.description,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: _PrinterTheme.muted,
                                ),
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                initialValue: printers.any(
                                  (p) => p.id == assignments.printerIdFor(role),
                                )
                                    ? assignments.printerIdFor(role)
                                    : null,
                                isExpanded: true,
                                dropdownColor: Colors.white,
                                iconEnabledColor: _PrinterTheme.inkSecondary,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _PrinterTheme.ink,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: const Color(0xFFF8FBFF),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: _PrinterTheme.brandBlue,
                                      width: 1.4,
                                    ),
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                                hint: const Text(
                                  'Auto / Use Connected Printer',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: _PrinterTheme.inkSecondary,
                                  ),
                                ),
                                items: [
                                  const DropdownMenuItem<String>(
                                    value: '',
                                    child: Text(
                                      'Auto / Any Connected Printer',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: _PrinterTheme.ink,
                                      ),
                                    ),
                                  ),
                                  for (final p in printers)
                                    DropdownMenuItem<String>(
                                      value: p.id,
                                      child: Text(
                                        '${p.name} (${p.subtitleAddress})',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: _PrinterTheme.ink,
                                        ),
                                      ),
                                    ),
                                ],
                                onChanged: (selectedId) async {
                                  await _service.assignRole(
                                    role,
                                    (selectedId == null || selectedId.isEmpty)
                                        ? null
                                        : selectedId,
                                  );
                                  setSheetState(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _showQuickSetupModal() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Theme(
          data: _PrinterTheme.lightTheme(),
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            decoration: BoxDecoration(
              color: const Color(0xFFF7FAFF),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Quick Printer Setup',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: _PrinterTheme.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: _PrinterTheme.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: _PrinterTheme.selectedTintTop,
                    child: Icon(
                      Icons.radar_rounded,
                      color: _PrinterTheme.cobaltStart,
                    ),
                  ),
                  title: const Text(
                    '1. Auto Scan Nearby Printers',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _PrinterTheme.ink,
                    ),
                  ),
                  subtitle: const Text(
                    'Detects Bluetooth, LAN :9100 & USB printers',
                    style: TextStyle(color: _PrinterTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await _handleTransportTap(null);
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: _PrinterTheme.selectedTintTop,
                    child: Icon(
                      Icons.wifi_rounded,
                      color: _PrinterTheme.cobaltStart,
                    ),
                  ),
                  title: const Text(
                    '2. Add LAN / Wi-Fi IP Printer',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _PrinterTheme.ink,
                    ),
                  ),
                  subtitle: const Text(
                    'Connect directly using static IPv4 & port 9100',
                    style: TextStyle(color: _PrinterTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await _showAddPrinterModal(
                      initialTransport: PrinterTransport.network,
                    );
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: _PrinterTheme.selectedTintTop,
                    child: Icon(
                      Icons.layers_rounded,
                      color: _PrinterTheme.cobaltStart,
                    ),
                  ),
                  title: const Text(
                    '3. Assign Bill / KOT / Report Roles',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _PrinterTheme.ink,
                    ),
                  ),
                  subtitle: const Text(
                    'Choose which printer prints customer bills & KOTs',
                    style: TextStyle(color: _PrinterTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await _showRoleAssignmentModal();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showPrintQueueSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Theme(
          data: _PrinterTheme.lightTheme(),
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final jobs = _service.queue;
              return Container(
                margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FAFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Print Queue (${jobs.length})',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: _PrinterTheme.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheetCtx),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: _PrinterTheme.ink,
                          ),
                        ),
                      ],
                    ),
                    if (jobs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No failed or queued print jobs. Everything printed cleanly!',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _PrinterTheme.muted),
                        ),
                      )
                    else ...[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: jobs.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final job = jobs[idx];
                            return ListTile(
                              dense: true,
                              tileColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              title: Text(
                                job.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _PrinterTheme.ink,
                                ),
                              ),
                              subtitle: Text(
                                '${job.role.shortLabel} • Attempts: ${job.attempts}/${job.maxAttempts}',
                                style: const TextStyle(color: _PrinterTheme.muted),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: _PrinterTheme.inkSecondary,
                                ),
                                onPressed: () async {
                                  await _service.removeQueueJob(job.id);
                                  setSheetState(() {});
                                },
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () async {
                                await _service.clearPrintQueue();
                                setSheetState(() {});
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _PrinterTheme.ink,
                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                              child: const Text('Clear Queue'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _service.isDrainingQueue
                                  ? null
                                  : () async {
                                      final sent = await _service.drainPrintQueue(
                                        forceRetryAll: true,
                                      );
                                      if (!sheetCtx.mounted) return;
                                      setSheetState(() {});
                                      _showToast(
                                        sent > 0
                                            ? '$sent queued job(s) printed!'
                                            : 'Printers still unreachable',
                                        isError: sent == 0,
                                      );
                                    },
                              icon: const Icon(Icons.replay_rounded, size: 18),
                              label: const Text('Retry Failed'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _PrinterTheme.cobaltStart,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Top curved light-porcelain banner with raised back button, title/subtitle, and 3D printer asset.
class _PrinterHeaderBanner extends StatelessWidget {
  final VoidCallback onBack;

  const _PrinterHeaderBanner({required this.onBack});

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    const headerRadius = BorderRadius.vertical(bottom: Radius.circular(28));
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [_PrinterTheme.headerSkySoft, _PrinterTheme.headerSky],
        ),
        borderRadius: headerRadius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.9),
          width: 1.2,
        ),
        boxShadow: _PrinterTheme.softShadows,
      ),
      child: ClipRRect(
        borderRadius: headerRadius,
        child: Padding(
          padding: EdgeInsets.only(top: topPad),
          child: SizedBox(
            height: 80,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      return CustomPaint(
                        painter: _PrinterHeaderWavePainter(
                          waveFlatEndX: w * 0.50,
                          waveTopEndX: w * 0.58,
                        ),
                      );
                    },
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: Image.asset(
                        'assets/images/printer_hero_3d.png',
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.print_rounded,
                          size: 32,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 76, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        InkWell(
                          onTap: onBack,
                          borderRadius: BorderRadius.circular(19),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFFFFFF), Color(0xFFF0F5FC)],
                              ),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 1.4),
                              boxShadow: _PrinterTheme.softShadows,
                            ),
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              color: _PrinterTheme.ink,
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Printer Settings',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w800,
                                  color: _PrinterTheme.ink,
                                  letterSpacing: -0.35,
                                  height: 1.1,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Manage, connect and configure printers for Bills, KOT and Reports.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.6,
                                  fontWeight: FontWeight.w500,
                                  color: _PrinterTheme.inkSecondary,
                                  height: 1.22,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrinterHeaderWavePainter extends CustomPainter {
  final double waveFlatEndX;
  final double waveTopEndX;

  const _PrinterHeaderWavePainter({
    required this.waveFlatEndX,
    required this.waveTopEndX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final flatY = size.height;
    final flatEnd = waveFlatEndX.clamp(80.0, size.width);
    final topEnd = waveTopEndX.clamp(flatEnd + 24, size.width);

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(topEnd, 0)
      ..cubicTo(
        topEnd - 18,
        flatY * 0.34,
        flatEnd + 26,
        flatY,
        flatEnd,
        flatY,
      )
      ..lineTo(0, flatY)
      ..close();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_PrinterTheme.headerWaveTop, _PrinterTheme.headerWaveBottom],
      ).createShader(Rect.fromLTWH(0, 0, topEnd, flatY));

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _PrinterHeaderWavePainter oldDelegate) {
    return oldDelegate.waveFlatEndX != waveFlatEndX ||
        oldDelegate.waveTopEndX != waveTopEndX;
  }
}

class _StatusPrinterBadge extends StatelessWidget {
  final bool isConnected;

  const _StatusPrinterBadge({required this.isConnected});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Center(
            child: Icon(
              Icons.print_outlined,
              color: isConnected
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFEA580C),
              size: 24,
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 13.5,
              height: 13.5,
              decoration: BoxDecoration(
                color: isConnected
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFEF4444),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.4),
              ),
              child: Icon(
                isConnected ? Icons.check_rounded : Icons.close_rounded,
                color: Colors.white,
                size: 8.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlossyCobaltPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isBusy;

  const _GlossyCobaltPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_PrinterTheme.cobaltEnd, _PrinterTheme.cobaltStart],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: _PrinterTheme.cobaltShadows,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isBusy ? null : onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isBusy)
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: Colors.white,
                    ),
                  )
                else
                  Icon(icon, color: Colors.white, size: 13),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransportSelectorTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _TransportSelectorTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: selected
                ? const [
                    _PrinterTheme.selectedTintTop,
                    _PrinterTheme.selectedTintBottom,
                  ]
                : const [_PrinterTheme.cardTop, _PrinterTheme.subTileBottom],
          ),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected
                ? _PrinterTheme.selectedBorder
                : const Color(0xFFDDE7F6),
            width: selected ? 1.4 : 1.0,
          ),
          boxShadow: _PrinterTheme.softShadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: _PrinterTheme.cobaltStart,
              size: 19,
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10.2,
                  fontWeight: FontWeight.w800,
                  color: _PrinterTheme.ink,
                ),
              ),
            ),
            const SizedBox(height: 1),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.2,
                fontWeight: FontWeight.w500,
                color: _PrinterTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvailablePrinterRow extends StatelessWidget {
  final PrinterDevice device;
  final List<PrinterRole> assignedRoles;
  final bool isConnecting;
  final VoidCallback onConnectToggle;
  final VoidCallback onConfigure;
  final ValueChanged<String> onMenuAction;

  const _AvailablePrinterRow({
    required this.device,
    required this.assignedRoles,
    required this.isConnecting,
    required this.onConnectToggle,
    required this.onConfigure,
    required this.onMenuAction,
  });

  IconData get _transportIcon {
    switch (device.transport) {
      case PrinterTransport.network:
        return Icons.wifi_rounded;
      case PrinterTransport.bluetooth:
        return Icons.bluetooth_rounded;
      case PrinterTransport.usb:
      case PrinterTransport.windows:
        return Icons.usb_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isConn = device.isConnected;
    final badgeBg = isConn
        ? const Color(0xFFDCFCE7)
        : (device.isAvailable
            ? const Color(0xFFE0EDFF)
            : const Color(0xFFF1F5F9));
    final badgeInk = isConn
        ? const Color(0xFF15803D)
        : (device.isAvailable
            ? const Color(0xFF1D4ED8)
            : _PrinterTheme.muted);

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_PrinterTheme.subTileTop, _PrinterTheme.subTileBottom],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isConn ? const Color(0xFFD0F0DA) : Colors.white,
          width: 1.2,
        ),
        boxShadow: _PrinterTheme.softShadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(isConn ? 12 : 10, 8, 2, 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                    final showConnectedBelow =
                        isConn && constraints.maxWidth < 295;
                    final thumbnail = Container(
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(3.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF5FE),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.1),
                      ),
                      child: Image.asset(
                        'assets/images/printer_hero_3d.png',
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.print_rounded,
                          size: 19,
                          color: _PrinterTheme.ink,
                        ),
                      ),
                    );
                    final infoCol = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.6,
                            fontWeight: FontWeight.w800,
                            color: _PrinterTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 1.5),
                        Row(
                          children: [
                            Icon(
                              _transportIcon,
                              size: 11.5,
                              color: _PrinterTheme.inkSecondary,
                            ),
                            const SizedBox(width: 3.5),
                            Flexible(
                              child: Text(
                                device.subtitleAddress,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.2,
                                  fontWeight: FontWeight.w500,
                                  color: _PrinterTheme.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (assignedRoles.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            assignedRoles.map((r) => r.shortLabel).join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w700,
                              color: _PrinterTheme.brandBlue,
                            ),
                          ),
                        ],
                      ],
                    );
                    final statusBadge = isConn
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7.5,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 10.5,
                                  color: badgeInk,
                                ),
                                const SizedBox(width: 3.5),
                                Text(
                                  device.status.label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: badgeInk,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : null;
                    final actionControl = isConn
                        ? InkWell(
                            onTap: onConfigure,
                            borderRadius: BorderRadius.circular(15),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F1FE),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.1,
                                ),
                              ),
                              child: const Icon(
                                Icons.settings_outlined,
                                color: _PrinterTheme.cobaltStart,
                                size: 15.5,
                              ),
                            ),
                          )
                        : _GlossyCobaltPillButton(
                            icon: Icons.link_rounded,
                            label: 'Connect',
                            isBusy: isConnecting,
                            onTap: onConnectToggle,
                          );
                    final moreBtn = PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      tooltip: 'Printer actions',
                      color: Colors.white,
                      surfaceTintColor: Colors.white,
                      onSelected: onMenuAction,
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'test_print',
                          child: Text(
                            'Test Print',
                            style: TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'configure',
                          child: Text(
                            'Paper Size & Rename',
                            style: TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'assign_bill',
                          child: Text(
                            'Assign as Bill Printer',
                            style: TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'assign_kot',
                          child: Text(
                            'Assign as KOT Printer',
                            style: TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'assign_report',
                          child: Text(
                            'Assign as Report Printer',
                            style: TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle_connect',
                          child: Text(
                            isConn ? 'Disconnect' : 'Connect',
                            style: const TextStyle(
                              color: _PrinterTheme.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'forget',
                          child: Text(
                            'Remove Printer',
                            style: TextStyle(
                              color: _PrinterTheme.dangerInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      child: const SizedBox(
                        width: 24,
                        height: 30,
                        child: Center(
                          child: Icon(
                            Icons.more_vert_rounded,
                            color: _PrinterTheme.ink,
                            size: 17,
                          ),
                        ),
                      ),
                    );

                    final mainRow = Row(
                      children: [
                        thumbnail,
                        const SizedBox(width: 8),
                        Expanded(child: infoCol),
                        const SizedBox(width: 6),
                        if (statusBadge != null && !showConnectedBelow) ...[
                          statusBadge,
                          const SizedBox(width: 6),
                        ],
                        actionControl,
                        moreBtn,
                      ],
                    );

                    if (statusBadge != null && showConnectedBelow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          mainRow,
                          const SizedBox(height: 5),
                          Padding(
                            padding: const EdgeInsets.only(left: 42),
                            child: statusBadge,
                          ),
                        ],
                      );
                    }

                    return mainRow;
                  },
                ),
              ),
            if (isConn)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 4,
                  color: _PrinterTheme.greenBright,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RoleAssignmentCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color bgTop;
  final Color bgBottom;
  final Color border;
  final Color iconColor;
  final String? assignedPrinterName;
  final VoidCallback onTap;

  const _RoleAssignmentCard({
    required this.title,
    required this.icon,
    required this.bgTop,
    required this.bgBottom,
    required this.border,
    required this.iconColor,
    required this.assignedPrinterName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isAssigned =
        assignedPrinterName != null && assignedPrinterName!.trim().isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8.5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [bgTop, bgBottom],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: border, width: 1.0),
              boxShadow: _PrinterTheme.softShadows,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: iconColor, size: 15),
                const SizedBox(width: 4),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10.3,
                            fontWeight: FontWeight.w800,
                            color: _PrinterTheme.ink,
                          ),
                        ),
                      ),
                      if (isAssigned)
                        Text(
                          assignedPrinterName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 8.8,
                            fontWeight: FontWeight.w600,
                            color: _PrinterTheme.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isAssigned)
            Positioned(
              right: -3,
              top: -4,
              child: Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  color: _PrinterTheme.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.3),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Colors.white,
                  size: 9.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MoreSettingItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final bool highlightSubtitle;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onLabelTap;

  const _MoreSettingItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.highlightSubtitle = false,
    this.onLabelTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onLabelTap,
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                Icon(icon, color: _PrinterTheme.cobaltStart, size: 15),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.6,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: highlightSubtitle
                          ? _PrinterTheme.dangerInk
                          : _PrinterTheme.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 3),
        _PorcelainSwitch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _PorcelainSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PorcelainSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 33,
        height: 18.5,
        padding: const EdgeInsets.all(2.2),
        decoration: BoxDecoration(
          gradient: value
              ? const LinearGradient(
                  colors: [_PrinterTheme.cobaltEnd, _PrinterTheme.cobaltStart],
                )
              : const LinearGradient(
                  colors: [Color(0xFFCBD5E1), Color(0xFF94A3B8)],
                ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 14,
            height: 14,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
