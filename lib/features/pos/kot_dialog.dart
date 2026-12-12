import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/models/order_model.dart';
import '../../core/models/printer_settings_model.dart';
import '../../core/database/database_service.dart';
import '../../core/services/bluetooth_printer_service.dart';
import '../../core/services/printer_settings_service.dart';

class KotDialog extends StatefulWidget {
  final OrderModel order;
  final String? restaurantName;
  final Future<void> Function(OrderModel updatedOrder)? onPrintKot;
  final VoidCallback? onLegacyPrintKot;
  final bool isReprint;

  const KotDialog({
    super.key,
    required this.order,
    this.restaurantName,
    this.onPrintKot,
    this.onLegacyPrintKot,
    this.isReprint = false,
  });

  @override
  State<KotDialog> createState() => _KotDialogState();
}

class _KotDialogState extends State<KotDialog> {
  bool _isPrinting = false;
  late final TextEditingController _noteController;
  bool _isEditingNote = false;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.order.notes?.trim() ?? '');
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = DatabaseService();
    final resName = widget.restaurantName ?? db.restaurant?.name ?? 'Loyalty Restaurant';

    // Format Date & Time matching reference UI: 04-08-2026,06:45:55 pm
    final dt = widget.order.createdDateTime;
    final formattedDateTime = DateFormat('dd-MM-yyyy,hh:mm:ss a').format(dt).toLowerCase();

    // Table / Order Type Title
    final orderTypeTitle = widget.order.orderType == OrderType.dineIn
        ? 'DineIn'
        : widget.order.orderType == OrderType.takeaway
            ? 'Takeaway'
            : 'Delivery';

    final rawTable = widget.order.tableNumber?.trim() ?? '';
    final tableDigits = rawTable.replaceAll(RegExp(r'[^0-9]'), '');
    final tableTitle = widget.order.orderType == OrderType.dineIn
        ? (rawTable.isNotEmpty
            ? (rawTable.toLowerCase().startsWith('table')
                ? 'Dine In-$rawTable'
                : (tableDigits.isNotEmpty
                    ? 'Dine In-Table ${tableDigits.padLeft(2, '0')}'
                    : 'Dine In-$rawTable'))
            : 'Dine In-Table 06')
        : orderTypeTitle;

    // Resolve items to show (Pending delta items or full items list)
    final pendingItems = widget.order.items.where((i) => i.pendingKotQuantity > 0).toList();
    final bool showDeltaOnly = !widget.isReprint && pendingItems.isNotEmpty;
    final List<CartItemModel> displayItems = showDeltaOnly ? pendingItems : widget.order.items;

    final String titleHeader = widget.isReprint
        ? 'KOT (REPRINT)'
        : (showDeltaOnly && widget.order.items.any((i) => i.kotQuantity > 0) ? 'KOT (ADD-ON)' : 'KOT');

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        width: 340,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Title Header: KOT
              Text(
                titleHeader,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF2D3748),
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),

              // Restaurant Name
              Text(
                resName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4A5568),
                ),
              ),
              const SizedBox(height: 4),

              // Order Type (DineIn)
              Text(
                orderTypeTitle,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFF718096),
                ),
              ),
              const SizedBox(height: 2),

              // Table info (Dine In-Table 06)
              Text(
                tableTitle,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF4A5568),
                ),
              ),
              const SizedBox(height: 2),

              // Date & Time (04-08-2026,06:45:55 pm)
              Text(
                formattedDateTime,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF718096),
                ),
              ),
              const SizedBox(height: 12),

              const Divider(color: Color(0xFFE2E8F0), thickness: 1, height: 1),
              const SizedBox(height: 8),

              // Table Header: Sn | Items | Qty
              Row(
                children: const [
                  SizedBox(
                    width: 24,
                    child: Text(
                      'Sn',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF2D3748)),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Items',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF2D3748)),
                    ),
                  ),
                  Text(
                    'Qty',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF2D3748)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(color: Color(0xFFE2E8F0), thickness: 1, height: 1),
              const SizedBox(height: 8),

              // Dynamic Items List
              ...displayItems.asMap().entries.map((entry) {
                final idx = entry.key + 1;
                final item = entry.value;

                String displayQty;
                if (widget.isReprint) {
                  displayQty = '${item.quantity}';
                } else if (item.kotQuantity > 0 && item.pendingKotQuantity > 0) {
                  displayQty = '+${item.pendingKotQuantity}';
                } else if (item.pendingKotQuantity > 0) {
                  displayQty = '${item.pendingKotQuantity}';
                } else {
                  displayQty = '${item.quantity}';
                }

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '$idx',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF4A5568)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.item.name,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF2D3748)),
                            ),
                            if (item.kotDisplayNote != null && item.kotDisplayNote!.isNotEmpty)
                              Text(
                                '* Note: ${item.kotDisplayNote!}',
                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF718096)),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        displayQty,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF4A5568)),
                      ),
                    ],
                  ),
                );
              }),

              const SizedBox(height: 12),
              const Divider(color: Color(0xFFE2E8F0), thickness: 1, height: 1),
              if (_isEditingNote) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _noteController,
                  maxLines: 2,
                  minLines: 1,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E293B), fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: 'Kitchen note (printed on KOT only, not bill)',
                    hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFFFFFBEB),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFFDE68A)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFFDE68A)),
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.check_circle_rounded, color: Color(0xFFD97706), size: 18),
                      onPressed: () => setState(() => _isEditingNote = false),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ] else if (_noteController.text.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => setState(() => _isEditingNote = true),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.sticky_note_2_outlined, size: 15, color: Color(0xFFD97706)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'CUSTOMER NOTE',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFB45309),
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _noteController.text.trim(),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF78350F),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.edit_outlined, size: 14, color: Color(0xFFD97706)),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _isEditingNote = true),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: const Color(0xFFB45309),
                    ),
                    icon: const Icon(Icons.add_comment_outlined, size: 14),
                    label: const Text(
                      'Add Kitchen Note',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Thank you message
              const Text(
                'Thank you for dining with us!',
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF718096),
                ),
              ),
              const SizedBox(height: 18),

              // Action Buttons: Print KOT | Close (App Theme #051C48 Pill Buttons)
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        onPressed: _isPrinting
                            ? null
                            : () async {
                                setState(() => _isPrinting = true);
                                try {
                                  // 1. Mark all quantities as sent (kotQuantity = quantity)
                                  final updatedItems = widget.order.items.map((i) {
                                    return i.copyWith(kotQuantity: i.quantity);
                                  }).toList();

                                  final trimmedNote = _noteController.text.trim();
                                  final updatedOrder = widget.order.copyWith(
                                    items: updatedItems,
                                    status: OrderStatus.preparing,
                                    notes: trimmedNote.isNotEmpty ? trimmedNote : null,
                                    clearNotes: trimmedNote.isEmpty,
                                  );

                                  // 2. ALWAYS perform the order & table status update to Running KOT
                                  if (widget.onPrintKot != null) {
                                    await widget.onPrintKot!(updatedOrder);
                                  } else if (widget.onLegacyPrintKot != null) {
                                    widget.onLegacyPrintKot!();
                                  }

                                  // 3. Attempt thermal printer output if printer is available (non-blocking)
                                  try {
                                    final printerService = BluetoothPrinterService();
                                    await PrinterSettingsService().ensureInitialized();
                                    final hasConfiguredKotRoute = PrinterSettingsService()
                                            .resolveRouteForRole(PrinterRole.kot)
                                            .primary !=
                                        null;
                                    bool isConnected = hasConfiguredKotRoute || await printerService.isConnected();
                                    if (!isConnected) {
                                      isConnected = await printerService.autoConnectSavedPrinter();
                                    }

                                    if (isConnected) {
                                      await printerService.printKOT(
                                        order: updatedOrder,
                                        restaurant: db.restaurant,
                                        isReprint: widget.isReprint || pendingItems.isEmpty,
                                        customItemsToPrint: displayItems,
                                      );
                                    }
                                  } catch (e) {
                                    debugPrint('Thermal KOT printer non-blocking error: $e');
                                  }

                                  if (!context.mounted) return;
                                  Navigator.pop(context, true);

                                  // KOT order state and printing completed without intrusive SnackBar
                                } catch (e) {
                                  debugPrint('KOT error: $e');
                                } finally {
                                  if (mounted) setState(() => _isPrinting = false);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF051C48),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: _isPrinting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : Text(
                                widget.isReprint || pendingItems.isEmpty ? 'Reprint KOT' : 'Print KOT',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF051C48),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text(
                          'Close',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
