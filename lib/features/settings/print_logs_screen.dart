import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/database/database_service.dart';
import '../../core/models/print_log_model.dart';
import '../../core/services/bluetooth_printer_service.dart';
import '../../core/services/print_log_service.dart';
import '../pos/receipt_dialog.dart';

/// Displays the Cleared Cart & Voided Order audit history with search, period
/// filtering, itemized log cards, and thermal receipt snapshot inspection.
class PrintLogsScreen extends StatefulWidget {
  /// Optional service override for testing or custom log providers.
  final PrintLogService? printLogService;

  const PrintLogsScreen({super.key, this.printLogService});

  @override
  State<PrintLogsScreen> createState() => _PrintLogsScreenState();
}

class _PrintLogsScreenState extends State<PrintLogsScreen> {
  final DatabaseService _db = DatabaseService();
  late PrintLogService _printLogService =
      widget.printLogService ?? PrintLogService();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  String _selectedPeriod = 'All Time';
  String _searchQuery = '';
  DateTimeRange? _customDateRange;

  bool _isLoading = true;
  String? _errorMessage;
  List<PrintLogModel> _printLogs = [];

  static const List<String> _periodOptions = [
    'All Time',
    'Today',
    'Yesterday',
    'This Week',
    'This Month',
    'Custom Date',
  ];

  static const List<_PrintLogCardPalette> _cardPalettes = [
    _PrintLogCardPalette(
      borderColors: [Color(0xFF8B5CF6), Color(0xFFC4B5FD), Color(0xFFE9D5FF)],
      surfaceColors: [Color(0xFFFAF7FF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
      shadowColor: Color(0x187C3AED),
      iconBg: Color(0xFFEDE9FE),
      iconBorder: Color(0xFFDDD6FE),
      iconColor: Color(0xFF6D28D9),
    ),
    _PrintLogCardPalette(
      borderColors: [Color(0xFF38BDF8), Color(0xFF93C5FD), Color(0xFFDBEAFE)],
      surfaceColors: [Color(0xFFF3FAFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
      shadowColor: Color(0x180284C7),
      iconBg: Color(0xFFE0F2FE),
      iconBorder: Color(0xFFBAE6FD),
      iconColor: Color(0xFF0284C7),
    ),
    _PrintLogCardPalette(
      borderColors: [Color(0xFFF59E0B), Color(0xFFFCD34D), Color(0xFFFEF3C7)],
      surfaceColors: [Color(0xFFFFFCF3), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
      shadowColor: Color(0x18D97706),
      iconBg: Color(0xFFFEF3C7),
      iconBorder: Color(0xFFFDE68A),
      iconColor: Color(0xFFD97706),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadPrintLogs();
  }

  @override
  void didUpdateWidget(covariant PrintLogsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.printLogService != widget.printLogService) {
      _printLogService = widget.printLogService ?? PrintLogService();
      _loadPrintLogs();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPrintLogs() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      String? startDate;
      String? endDate;

      if (_selectedPeriod == 'Custom Date' && _customDateRange != null) {
        startDate = _customDateRange!.start.toIso8601String();
        endDate = _customDateRange!.end.toIso8601String();
      }

      // Strictly fetch clear_cart logs
      final logs = await _printLogService.fetchPrintLogs(
        period: _selectedPeriod == 'Custom Date' ? null : _selectedPeriod,
        startDate: startDate,
        endDate: endDate,
        printType: 'clear_cart',
        search: _searchQuery.trim().isNotEmpty ? _searchQuery.trim() : null,
      );

      // Strictly ensure only cleared cart / voided logs are displayed
      final clearCartOnly = logs
          .where(
            (l) =>
                l.isClearCart ||
                l.printType == 'clear_cart' ||
                l.orderStatus == 'cancelled' ||
                l.paymentStatus == 'voided',
          )
          .toList();

      if (!mounted) return;
      setState(() {
        _printLogs = clearCartOnly;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load print logs: $e';
        _isLoading = false;
      });
    }
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), _loadPrintLogs);
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _customDateRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 7)),
            end: now,
          ),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF4338CA),
              onPrimary: Colors.white,
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked == null || !mounted) return;
    setState(() {
      _customDateRange = picked;
      _selectedPeriod = 'Custom Date';
    });
    _loadPrintLogs();
  }

  Future<void> _showFilterBottomSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8EDFF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.filter_alt_outlined,
                        color: Color(0xFF3730A3),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Filter Print Logs',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            'Filter voided and cleared cart history by date',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_selectedPeriod != 'All Time')
                      TextButton(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          setState(() {
                            _selectedPeriod = 'All Time';
                            _customDateRange = null;
                          });
                          _loadPrintLogs();
                        },
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  children: _periodOptions.map((period) {
                    final isSelected = _selectedPeriod == period;
                    final label = period == 'Custom Date' &&
                            _customDateRange != null
                        ? '${DateFormat('dd MMM').format(_customDateRange!.start)} - ${DateFormat('dd MMM').format(_customDateRange!.end)}'
                        : period;

                    return InkWell(
                      onTap: () {
                        Navigator.pop(sheetContext);
                        if (period == 'Custom Date') {
                          _pickCustomDateRange();
                        } else {
                          setState(() {
                            _selectedPeriod = period;
                            _customDateRange = null;
                          });
                          _loadPrintLogs();
                        }
                      },
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF4338CA)
                              : const Color(0xFFF1F5FD),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF4338CA)
                                : const Color(0xFFDDE5F7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (period == 'Custom Date') ...[
                              Icon(
                                Icons.date_range_rounded,
                                size: 15,
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFF3730A3),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              label,
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFF334155),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleReprint(PrintLogModel log) async {
    final currency = _db.restaurant?.currencySymbol ?? '₹';
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sending reprint to Bluetooth Thermal Printer...'),
        backgroundColor: Color(0xFF051C48),
        duration: Duration(seconds: 2),
      ),
    );

    try {
      final orderSnapshot = log.toOrderModel();
      final printerService = BluetoothPrinterService();
      final rest = _db.restaurant;

      final success = await printerService.printBill(
        order: orderSnapshot,
        restaurant: rest,
        user: _db.currentUser,
        currency: currency,
      );

      // Record reprint on backend
      await _printLogService.reprintLog(log.id);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Reprint completed successfully!'
                : 'Could not print. Please check Bluetooth printer connection.',
          ),
          backgroundColor: success ? Colors.green : Colors.redAccent,
        ),
      );
      _loadPrintLogs();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reprint failed: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _openSnapshotDialog(PrintLogModel log, String currency) {
    showDialog(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      builder: (_) => ReceiptDialog(
        order: log.toOrderModel(),
        currency: currency,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = _db.restaurant?.currencySymbol ?? '₹';

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: const Color(0xFFF3F6FE),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFF2F6FE),
              Color(0xFFF6F9FF),
              Color(0xFFFAFCFF),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              _buildSearchAndFilterBar(),
              if (_selectedPeriod != 'All Time') _buildActiveFilterBanner(),
              Expanded(child: _buildBodyContent(currency)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            onPressed: () => Navigator.maybePop(context),
            tooltip: 'Back',
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: Color(0xFF0F172A),
              size: 24,
            ),
          ),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Print Logs',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontWeight: FontWeight.w900,
                    fontSize: 21,
                    letterSpacing: -0.4,
                    height: 1.15,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Cleared Cart & Voided Order History',
                  style: TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Refresh print logs',
            child: InkWell(
              onTap: _loadPrintLogs,
              borderRadius: BorderRadius.circular(16),
              child: const PrintLogsPrinterGraphic(size: Size(86, 62)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterBar() {
    final hasActivePeriod = _selectedPeriod != 'All Time';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFECF1FC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFDDE5F7),
                  width: 1.0,
                ),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: 'Search Order #, Customer, Table, Staff...',
                  hintStyle: const TextStyle(
                    fontSize: 11.8,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                    letterSpacing: -0.1,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF334155),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.only(
                    right: 10,
                    top: 12,
                    bottom: 12,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: 'Filter by period',
            child: InkWell(
              onTap: _showFilterBottomSheet,
              borderRadius: BorderRadius.circular(13),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: hasActivePeriod
                          ? const Color(0xFFDFE6FF)
                          : const Color(0xFFE7ECFF),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: hasActivePeriod
                            ? const Color(0xFF818CF8)
                            : const Color(0xFFD2DBFA),
                        width: 1.1,
                      ),
                    ),
                    child: const Icon(
                      Icons.filter_alt_outlined,
                      color: Color(0xFF312E81),
                      size: 22,
                    ),
                  ),
                  if (hasActivePeriod)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: const Color(0xFF4338CA),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFilterBanner() {
    final periodLabel = _selectedPeriod == 'Custom Date' &&
            _customDateRange != null
        ? '${DateFormat('dd MMM').format(_customDateRange!.start)} - ${DateFormat('dd MMM').format(_customDateRange!.end)}'
        : _selectedPeriod;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFE0E7FF),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFC7D2FE)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_rounded,
                  size: 12,
                  color: Color(0xFF3730A3),
                ),
                const SizedBox(width: 6),
                Text(
                  periodLabel,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF3730A3),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedPeriod = 'All Time';
                      _customDateRange = null;
                    });
                    _loadPrintLogs();
                  },
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Color(0xFF3730A3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBodyContent(String currency) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF4338CA)),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.error_outline_rounded,
                  size: 32,
                  color: Color(0xFFDC2626),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadPrintLogs,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4338CA),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_printLogs.isEmpty) {
      return RefreshIndicator(
        color: const Color(0xFF4338CA),
        onRefresh: _loadPrintLogs,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 64),
          children: [
            Center(
              child: Opacity(
                opacity: 0.78,
                child: const PrintLogsPrinterGraphic(size: Size(116, 82)),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'No cleared cart logs found',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'When a table cart with active running KOT is cleared via Manager Security PIN, the audit snapshot will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: const Color(0xFF4338CA),
      onRefresh: _loadPrintLogs,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _printLogs.length,
        itemBuilder: (context, index) {
          final palette = _cardPalettes[index % _cardPalettes.length];
          return _buildPrintLogCard(_printLogs[index], currency, palette);
        },
      ),
    );
  }

  Widget _buildPrintLogCard(
    PrintLogModel log,
    String currency,
    _PrintLogCardPalette palette,
  ) {
    final isClear = log.isClearCart;
    final dateStr =
        DateFormat('dd MMM yyyy, hh:mm a').format(log.createdDateTime);
    final orderTypeLabel = _formatOrderTypeLabel(log.orderType);
    final titleText = _formatCardTitle(log, orderTypeLabel);
    final personDisplay = _resolvePersonDisplay(log);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.borderColors,
          stops: const [0.0, 0.45, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadowColor,
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(2.2, 1.35, 1.35, 1.35),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14.5),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.surfaceColors,
            stops: const [0.0, 0.42, 1.0],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildCardTopRow(log, titleText, isClear, palette),
            const SizedBox(height: 10),
            _buildDateAndPersonRow(dateStr, personDisplay),
            if (log.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 7),
              _buildAuditNoteRow(log.notes, isClear),
            ],
            const SizedBox(height: 11),
            const Divider(color: Color(0xFFEDF1F8), height: 1, thickness: 1),
            const SizedBox(height: 10),
            _buildItemsSection(log, currency),
            const SizedBox(height: 11),
            _buildCardFooterStrip(log, currency, isClear),
          ],
        ),
      ),
    );
  }

  Widget _buildCardTopRow(
    PrintLogModel log,
    String titleText,
    bool isClear,
    _PrintLogCardPalette palette,
  ) {
    final badges = _buildHeaderBadges(log, isClear);
    final maxBadgeWidth = MediaQuery.sizeOf(context).width * 0.52;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: palette.iconBg,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: palette.iconBorder, width: 0.9),
          ),
          child: Icon(
            _resolveOrderTypeIcon(log.orderType),
            size: 17,
            color: palette.iconColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            titleText,
            style: const TextStyle(
              fontSize: 13.8,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBadgeWidth),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < badges.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  badges[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildHeaderBadges(PrintLogModel log, bool isClear) {
    if (isClear) {
      return [
        _buildStatusPill(
          icon: Icons.cancel_outlined,
          label: 'VOIDED',
          bgColor: const Color(0xFFFDECEC),
          fgColor: const Color(0xFFDC2626),
        ),
        _buildStatusPill(
          icon: Icons.check_circle_outline_rounded,
          label: 'Cart Cleared',
          bgColor: const Color(0xFFDCFCE7),
          fgColor: const Color(0xFF15803D),
        ),
      ];
    }

    final isPaid = log.isPaid;
    final (statusLabel, statusBg, statusFg, statusIcon) =
        switch (log.orderStatus.toLowerCase()) {
      'completed' => (
          'Completed',
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D),
          Icons.check_circle_outline_rounded,
        ),
      'preparing' => (
          'Preparing',
          const Color(0xFFFEF3C7),
          const Color(0xFFD97706),
          Icons.schedule_rounded,
        ),
      _ => (
          log.orderStatus.isNotEmpty
              ? log.orderStatus.toUpperCase()
              : 'PENDING',
          const Color(0xFFE0E7FF),
          const Color(0xFF3730A3),
          Icons.receipt_outlined,
        ),
    };

    return [
      _buildStatusPill(
        icon: Icons.tag_rounded,
        label: log.isReprint ? 'R#${log.printNumber}' : 'P#${log.printNumber}',
        bgColor: const Color(0xFFEDE9FE),
        fgColor: const Color(0xFF6D28D9),
      ),
      _buildStatusPill(
        icon: isPaid
            ? Icons.verified_outlined
            : Icons.pending_actions_outlined,
        label: isPaid ? 'PAID' : 'UNPAID',
        bgColor:
            isPaid ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
        fgColor:
            isPaid ? const Color(0xFF15803D) : const Color(0xFFD97706),
      ),
      _buildStatusPill(
        icon: statusIcon,
        label: statusLabel,
        bgColor: statusBg,
        fgColor: statusFg,
      ),
    ];
  }

  Widget _buildStatusPill({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color fgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10.5, color: fgColor),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 8.8,
              fontWeight: FontWeight.w800,
              color: fgColor,
              letterSpacing: 0.1,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateAndPersonRow(String dateStr, String? personDisplay) {
    return Row(
      children: [
        const Icon(
          Icons.calendar_today_outlined,
          size: 14,
          color: Color(0xFF475569),
        ),
        const SizedBox(width: 6),
        Flexible(
          flex: 3,
          child: Text(
            dateStr,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF334155),
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (personDisplay != null) ...[
          const SizedBox(width: 10),
          Container(
            width: 1,
            height: 13,
            color: const Color(0xFFCBD5E1),
          ),
          const SizedBox(width: 10),
          const Icon(
            Icons.person_outline_rounded,
            size: 15,
            color: Color(0xFF475569),
          ),
          const SizedBox(width: 5),
          Flexible(
            flex: 2,
            child: Text(
              personDisplay,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF1E293B),
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAuditNoteRow(String notes, bool isClear) {
    final noteColor =
        isClear ? const Color(0xFFDC2626) : const Color(0xFF475569);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            isClear
                ? Icons.verified_user_outlined
                : Icons.info_outline_rounded,
            size: 14,
            color: noteColor,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            notes,
            style: TextStyle(
              fontSize: 11,
              color: noteColor,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              height: 1.25,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildItemsSection(PrintLogModel log, String currency) {
    if (log.items.isEmpty) {
      return const Text(
        'No item breakdown recorded',
        style: TextStyle(
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: Color(0xFF94A3B8),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < log.items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == log.items.length - 1 ? 0 : 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${log.items[i].quantity}×',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    log.items[i].name,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$currency ${log.items[i].totalPrice.toStringAsFixed(0)}',
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCardFooterStrip(
    PrintLogModel log,
    String currency,
    bool isClear,
  ) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: isClear
              ? const [Color(0xFFFFF1F2), Color(0xFFFDF2F6), Color(0xFFF8FAFF)]
              : const [Color(0xFFF1F5FF), Color(0xFFF8FAFF)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 20,
            color: isClear
                ? const Color(0xFFEF4444)
                : const Color(0xFF1E3A8A),
          ),
          const SizedBox(width: 9),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isClear ? 'Cleared Total' : 'Total',
                style: const TextStyle(
                  color: Color(0xFF475569),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                '$currency ${log.totalAmount.toStringAsFixed(0)}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: isClear
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF0F172A),
                  height: 1.15,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            width: 1,
            height: 26,
            color: const Color(0xFFE2E8F0),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: () => _openSnapshotDialog(log, currency),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAFBFF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF818CF8),
                  width: 1.25,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.photo_camera_outlined,
                    size: 15.5,
                    color: Color(0xFF1D4ED8),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isClear ? 'Snapshot' : 'Invoice',
                    style: const TextStyle(
                      color: Color(0xFF1E2FA8),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isClear) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: () => _handleReprint(log),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF312E81),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.print_rounded, size: 14, color: Colors.white),
                    SizedBox(width: 5),
                    Text(
                      'Reprint',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatOrderTypeLabel(String orderType) {
    return switch (orderType.toLowerCase()) {
      'takeaway' => 'TakeAway',
      'delivery' => 'Delivery',
      _ => 'Dine-In',
    };
  }

  IconData _resolveOrderTypeIcon(String orderType) {
    return switch (orderType.toLowerCase()) {
      'takeaway' => Icons.shopping_bag_outlined,
      'delivery' => Icons.delivery_dining_rounded,
      _ => Icons.restaurant_rounded,
    };
  }

  String _formatCardTitle(PrintLogModel log, String orderTypeLabel) {
    final table = log.tableNumber?.trim() ?? '';
    if (table.isNotEmpty) {
      return '$orderTypeLabel ($table)';
    }
    if (log.orderNumber.trim().isNotEmpty) {
      return '$orderTypeLabel #${log.orderNumber.trim()}';
    }
    return orderTypeLabel;
  }

  String? _resolvePersonDisplay(PrintLogModel log) {
    final customer = log.customerName?.trim() ?? '';
    if (customer.isNotEmpty) return customer;
    final staff = log.printedBy.trim();
    if (staff.isNotEmpty) return staff;
    return null;
  }
}

class _PrintLogCardPalette {
  final List<Color> borderColors;
  final List<Color> surfaceColors;
  final Color shadowColor;
  final Color iconBg;
  final Color iconBorder;
  final Color iconColor;

  const _PrintLogCardPalette({
    required this.borderColors,
    required this.surfaceColors,
    required this.shadowColor,
    required this.iconBg,
    required this.iconBorder,
    required this.iconColor,
  });
}

/// Isometric 3D thermal receipt printer illustration with curled receipt paper,
/// green status LED indicator, soft lavender shadow, and yellow sparks.
class PrintLogsPrinterGraphic extends StatelessWidget {
  final Size size;

  const PrintLogsPrinterGraphic({
    super.key,
    this.size = const Size(98, 70),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size.width,
      height: size.height,
      child: CustomPaint(painter: _PrintLogsPrinterPainter()),
    );
  }
}

class _PrintLogsPrinterPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    double px(double x) => w * x;
    double py(double y) => h * y;
    Offset pt(double x, double y) => Offset(px(x), py(y));

    final outlinePaint = Paint()
      ..color = const Color(0xFF2B2575)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 1. Soft pale blue-lavender ambient shadow under the printer body
    final shadowRect = Rect.fromCenter(
      center: pt(0.58, 0.87),
      width: w * 0.72,
      height: h * 0.22,
    );
    canvas.drawOval(
      shadowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFC7D3FF).withValues(alpha: 0.75),
            const Color(0xFFC7D3FF).withValues(alpha: 0.0),
          ],
        ).createShader(shadowRect),
    );

    // 2. Three amber-gold sparks upper-left of the receipt
    final sparkPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..strokeWidth = 2.9
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(pt(0.14, 0.12), pt(0.20, 0.23), sparkPaint);
    canvas.drawLine(pt(0.05, 0.27), pt(0.16, 0.35), sparkPaint);
    canvas.drawLine(pt(0.03, 0.44), pt(0.13, 0.47), sparkPaint);

    // 3. Printer right-side depth face
    final rightFacePath = Path()
      ..moveTo(px(0.75), py(0.56))
      ..lineTo(px(0.86), py(0.43))
      ..quadraticBezierTo(px(0.89), py(0.44), px(0.89), py(0.48))
      ..lineTo(px(0.89), py(0.71))
      ..quadraticBezierTo(px(0.89), py(0.75), px(0.86), py(0.78))
      ..lineTo(px(0.78), py(0.87))
      ..quadraticBezierTo(px(0.76), py(0.89), px(0.75), py(0.85))
      ..close();

    canvas.drawPath(
      rightFacePath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4F46E5), Color(0xFF312E81)],
        ).createShader(Rect.fromLTWH(px(0.74), py(0.42), px(0.16), py(0.48))),
    );
    canvas.drawPath(rightFacePath, outlinePaint);

    // 4. Printer front body shell
    final frontFacePath = Path()
      ..moveTo(px(0.25), py(0.48))
      ..lineTo(px(0.74), py(0.56))
      ..quadraticBezierTo(px(0.77), py(0.57), px(0.77), py(0.62))
      ..lineTo(px(0.77), py(0.84))
      ..quadraticBezierTo(px(0.77), py(0.89), px(0.72), py(0.88))
      ..lineTo(px(0.27), py(0.79))
      ..quadraticBezierTo(px(0.23), py(0.78), px(0.23), py(0.73))
      ..lineTo(px(0.23), py(0.52))
      ..quadraticBezierTo(px(0.23), py(0.48), px(0.25), py(0.48))
      ..close();

    canvas.drawPath(
      frontFacePath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF7D8BFA),
            Color(0xFF5A65EA),
            Color(0xFF4338CA),
          ],
        ).createShader(Rect.fromLTWH(px(0.22), py(0.48), px(0.56), py(0.42))),
    );
    canvas.drawPath(frontFacePath, outlinePaint);

    // 5. Printer top tilted deck
    final topDeckPath = Path()
      ..moveTo(px(0.35), py(0.35))
      ..lineTo(px(0.84), py(0.42))
      ..quadraticBezierTo(px(0.89), py(0.43), px(0.86), py(0.47))
      ..lineTo(px(0.77), py(0.56))
      ..quadraticBezierTo(px(0.75), py(0.58), px(0.71), py(0.57))
      ..lineTo(px(0.26), py(0.50))
      ..quadraticBezierTo(px(0.22), py(0.49), px(0.25), py(0.45))
      ..lineTo(px(0.32), py(0.37))
      ..quadraticBezierTo(px(0.34), py(0.35), px(0.35), py(0.35))
      ..close();

    canvas.drawPath(
      topDeckPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFA7B3FF), Color(0xFF7B87FA)],
        ).createShader(Rect.fromLTWH(px(0.22), py(0.34), px(0.67), py(0.24))),
    );
    canvas.drawPath(topDeckPath, outlinePaint);

    // Front bevel lip highlight & soft molded dispenser groove
    canvas.drawLine(
      pt(0.25, 0.545),
      pt(0.74, 0.625),
      Paint()
        ..color = const Color(0xFFB4BEFF).withValues(alpha: 0.85)
        ..strokeWidth = 1.25
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      pt(0.27, 0.595),
      pt(0.71, 0.67),
      Paint()
        ..color = const Color(0xFF332D87)
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round,
    );

    // 6. Recessed paper slot on top deck
    final slotPath = Path()
      ..moveTo(px(0.34), py(0.405))
      ..lineTo(px(0.77), py(0.465))
      ..lineTo(px(0.73), py(0.505))
      ..lineTo(px(0.30), py(0.445))
      ..close();
    canvas.drawPath(slotPath, Paint()..color = const Color(0xFF252160));

    // 7. Curled white receipt emerging from the top slot
    final receiptPath = Path()
      ..moveTo(px(0.35), py(0.45))
      ..cubicTo(
        px(0.36),
        py(0.30),
        px(0.41),
        py(0.16),
        px(0.45),
        py(0.08),
      )
      ..quadraticBezierTo(px(0.64), py(0.05), px(0.83), py(0.10))
      ..cubicTo(
        px(0.79),
        py(0.21),
        px(0.73),
        py(0.34),
        px(0.71),
        py(0.495),
      )
      ..close();

    canvas.drawPath(
      receiptPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFF4F6FF),
            Color(0xFFE3E9FF),
          ],
        ).createShader(Rect.fromLTWH(px(0.34), py(0.05), px(0.50), py(0.46))),
    );
    canvas.drawPath(receiptPath, outlinePaint);

    // Subtle curled paper top fold
    final topCurlPath = Path()
      ..moveTo(px(0.45), py(0.08))
      ..quadraticBezierTo(px(0.64), py(0.04), px(0.83), py(0.10))
      ..quadraticBezierTo(px(0.65), py(0.095), px(0.45), py(0.08))
      ..close();
    canvas.drawPath(topCurlPath, Paint()..color = const Color(0xFFD6DEFF));

    // Four gentle wavy printed lines across the receipt sheet
    final linePaint = Paint()
      ..color = const Color(0xFF8B97F2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 4; i++) {
      final yStart = 0.165 + i * 0.068;
      final xStart = 0.47 - i * 0.02;
      final xEnd = 0.74 - i * 0.018;
      final midX = (xStart + xEnd) * 0.5;
      final wavyLine = Path()
        ..moveTo(px(xStart), py(yStart))
        ..quadraticBezierTo(
          px(midX),
          py(yStart + 0.014),
          px(xEnd),
          py(yStart + 0.032),
        );
      canvas.drawPath(wavyLine, linePaint);
    }

    // 8. Bright green status LED indicator on lower-right front panel
    final ledCenter = pt(0.645, 0.765);
    final ledRadius = w * 0.041;
    canvas.drawCircle(
      ledCenter,
      ledRadius * 1.55,
      Paint()..color = const Color(0xFF22C55E).withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      ledCenter,
      ledRadius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.35),
          colors: [
            Color(0xFF86EFAC),
            Color(0xFF22C55E),
            Color(0xFF15803D),
          ],
        ).createShader(Rect.fromCircle(center: ledCenter, radius: ledRadius)),
    );
    canvas.drawCircle(
      ledCenter,
      ledRadius,
      Paint()
        ..color = const Color(0xFF1E1B4B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(
      ledCenter + Offset(-ledRadius * 0.3, -ledRadius * 0.3),
      ledRadius * 0.26,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
