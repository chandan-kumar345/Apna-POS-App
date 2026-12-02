import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/services/coupon_service.dart';
import '../widgets/offer_graphics.dart';

class CouponRedemptionReportScreen extends StatefulWidget {
  final CouponModel coupon;

  const CouponRedemptionReportScreen({
    super.key,
    required this.coupon,
  });

  @override
  State<CouponRedemptionReportScreen> createState() =>
      _CouponRedemptionReportScreenState();
}

class _CouponRedemptionReportScreenState
    extends State<CouponRedemptionReportScreen> {
  static const Color _bgColor = Color(0xFFF2F6FC);
  static const Color _primaryBlue = Color(0xFF1565FF);
  static const Color _inkDark = Color(0xFF0F172A);
  static const Color _inkMuted = Color(0xFF64748B);

  final _couponService = CouponService();
  bool _isLoading = true;
  List<CouponRedemptionModel> _redemptions = [];

  @override
  void initState() {
    super.initState();
    _loadRedemptions();
  }

  Future<void> _loadRedemptions() async {
    setState(() => _isLoading = true);
    try {
      final list = await _couponService.getRedemptions(widget.coupon.id);
      if (mounted) {
        setState(() {
          _redemptions = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load redemptions: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  double get _totalDiscountGiven =>
      _redemptions.fold(0.0, (sum, e) => sum + e.discountAmount);
  double get _totalOrderValue =>
      _redemptions.fold(0.0, (sum, e) => sum + e.billAmount);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: [
                      Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        elevation: 1,
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          customBorder: const CircleBorder(),
                          child: const SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(Icons.arrow_back_rounded, size: 19, color: _inkDark),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Redemptions: ${widget.coupon.code}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: _inkDark,
                              ),
                            ),
                            const Text(
                              'Usage analytics & revenue audit',
                              style: TextStyle(fontSize: 11.5, color: _inkMuted, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      OfferTypeGraphic(offerType: widget.coupon.discountType, size: 34),
                    ],
                  ),
                ),

                Expanded(
                  child: _isLoading
                      ? const Center(child: CircularProgressIndicator(color: _primaryBlue))
                      : Column(
                          children: [
                            // KPI Summary Card
                            Container(
                              margin: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0xFFE3EBF6)),
                              ),
                              child: Row(
                                children: [
                                  _MetricCol('Total Used', '${_redemptions.length}', _primaryBlue),
                                  _divider(),
                                  _MetricCol(
                                    'Discount Given',
                                    '₹${_totalDiscountGiven.toStringAsFixed(0)}',
                                    const Color(0xFF16A34A),
                                  ),
                                  _divider(),
                                  _MetricCol(
                                    'Sales Generated',
                                    '₹${_totalOrderValue.toStringAsFixed(0)}',
                                    _inkDark,
                                  ),
                                ],
                              ),
                            ),

                            Expanded(
                              child: _redemptions.isEmpty
                                  ? const Center(
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 28),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.receipt_long_outlined, size: 46, color: Color(0xFF94A3B8)),
                                            SizedBox(height: 10),
                                            Text(
                                              'No redemptions yet',
                                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _inkDark),
                                            ),
                                            SizedBox(height: 4),
                                            Text(
                                              'Redemptions will appear here once customers or cashiers apply this coupon.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(fontSize: 12, color: _inkMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : RefreshIndicator(
                                      onRefresh: _loadRedemptions,
                                      child: ListView.separated(
                                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                                        itemCount: _redemptions.length,
                                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                                        itemBuilder: (context, index) {
                                          final r = _redemptions[index];
                                          final dateStr = r.createdAt != null
                                              ? DateFormat('dd MMM yyyy, hh:mm a').format(r.createdAt!)
                                              : 'Recent';
                                          return Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(color: const Color(0xFFE3EBF6)),
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFDCFCE7),
                                                    borderRadius: BorderRadius.circular(10),
                                                  ),
                                                  child: const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 18),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        r.orderId != null ? 'Order #${r.orderId}' : 'Bill Settled',
                                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _inkDark),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        r.customerPhone != null && r.customerPhone!.isNotEmpty
                                                            ? '${r.customerName ?? 'Customer'} (${r.customerPhone}) • $dateStr'
                                                            : 'Cashier: ${r.cashierName.isNotEmpty ? r.cashierName : "Counter"} • $dateStr',
                                                        style: const TextStyle(fontSize: 11, color: _inkMuted),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      '-₹${r.discountAmount.toStringAsFixed(0)}',
                                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFF16A34A)),
                                                    ),
                                                    Text(
                                                      'Bill: ₹${r.billAmount.toStringAsFixed(0)}',
                                                      style: const TextStyle(fontSize: 10.5, color: _inkMuted),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _divider() => Container(
        width: 1,
        height: 30,
        color: const Color(0xFFE3EBF6),
        margin: const EdgeInsets.symmetric(horizontal: 10),
      );
}

class _MetricCol extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricCol(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }
}
