import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';
import 'feedback_responses_screen.dart';
import 'feedback_summary_screen.dart';

class FeedbackPerformanceScreen extends StatefulWidget {
  final FeedbackApiService? api;
  final String currencySymbol;

  const FeedbackPerformanceScreen({
    super.key,
    this.api,
    this.currencySymbol = '₹',
  });

  @override
  State<FeedbackPerformanceScreen> createState() =>
      _FeedbackPerformanceScreenState();
}

class _FeedbackPerformanceScreenState extends State<FeedbackPerformanceScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  String _range = '7d';
  bool _loading = true;
  FeedbackPerformanceData _data = const FeedbackPerformanceData();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.fetchPerformance(range: _range);
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final start =
        now.subtract(Duration(days: _range == '30d' ? 29 : 6));
    final dateRangeText =
        '${DateFormat('dd MMM yyyy').format(start)} - ${DateFormat('dd MMM yyyy').format(now)}';
    final numFmt = NumberFormat('#,##0');

    return FeedbackScaffold(
      header: FeedbackTopBar(
        title: 'Feedback Performance',
        leadingIcon: Icons.analytics_outlined,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            // Date Range Dropdown Bar
            FeedbackCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_rounded,
                    size: 16,
                    color: FeedbackTheme.cobalt,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      dateRangeText,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: FeedbackTheme.ink,
                      ),
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _range,
                      items: const [
                        DropdownMenuItem(value: '7d', child: Text('Last 7 Days')),
                        DropdownMenuItem(value: '30d', child: Text('Last 30 Days')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _range = v);
                          _load();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),

            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(color: FeedbackTheme.cobalt),
                ),
              )
            else ...[
              // 4 KPI Cards Grid (2x2)
              Row(
                children: [
                  Expanded(
                    child: _kpiTile(
                      label: 'Sent',
                      value: numFmt.format(_data.sent),
                      icon: Icons.send_rounded,
                      iconColor: FeedbackTheme.cobalt,
                      bgColors: const [Color(0xFFFFFFFF), Color(0xFFEEF5FF)],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _kpiTile(
                      label: 'Responses',
                      value: numFmt.format(_data.responses),
                      icon: Icons.chat_bubble_outline_rounded,
                      iconColor: const Color(0xFF0F766E),
                      bgColors: const [Color(0xFFFFFFFF), Color(0xFFEAFBF7)],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _kpiTile(
                      label: 'Response Rate',
                      value: '${_data.responseRate.toStringAsFixed(1)}%',
                      icon: Icons.star_rounded,
                      iconColor: FeedbackTheme.emerald,
                      bgColors: const [Color(0xFFFFFFFF), Color(0xFFEDFDF2)],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _kpiTile(
                      label: 'Reward Given',
                      value:
                          '${widget.currencySymbol}${numFmt.format(_data.rewardGiven)}',
                      icon: Icons.card_giftcard_rounded,
                      iconColor: FeedbackTheme.rose,
                      bgColors: const [Color(0xFFFFFFFF), Color(0xFFFFF0F3)],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Feedback Trend Chart Card
              FeedbackCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Feedback Trend',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: FeedbackTheme.ink,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: FeedbackTheme.cobaltSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _range == '30d' ? 'Last 30 Days' : 'Last 7 Days',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: FeedbackTheme.cobalt,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 170,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _TrendLineChartPainter(points: _data.trend),
                      ),
                    ),
                    if (_data.trend.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _shortDate(_data.trend.first.date),
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: FeedbackTheme.inkMuted,
                            ),
                          ),
                          Text(
                            _shortDate(_data.trend[_data.trend.length ~/ 2].date),
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: FeedbackTheme.inkMuted,
                            ),
                          ),
                          Text(
                            _shortDate(_data.trend.last.date),
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: FeedbackTheme.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FeedbackSummaryScreen(api: _api),
                          ),
                        );
                      },
                      icon: const Icon(Icons.pie_chart_outline_rounded, size: 17),
                      label: const Text('Feedback Summary'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: FeedbackTheme.cobalt,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: FeedbackTheme.cardBorder),
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FeedbackResponsesScreen(api: _api),
                          ),
                        );
                      },
                      icon: const Icon(Icons.forum_outlined, size: 17),
                      label: const Text('View Responses'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: FeedbackTheme.cobalt,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: FeedbackTheme.cardBorder),
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _shortDate(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return DateFormat('dd MMM').format(dt);
  }

  Widget _kpiTile({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required List<Color> bgColors,
  }) {
    return FeedbackCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      gradientColors: bgColors,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: FeedbackTheme.ink,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: FeedbackTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendLineChartPainter extends CustomPainter {
  final List<FeedbackTrendPoint> points;

  const _TrendLineChartPainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1;

    for (int i = 0; i <= 3; i++) {
      final y = size.height * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.isEmpty) return;

    final maxVal = points.fold<int>(
      1,
      (m, p) => p.responses > m ? p.responses : m,
    );

    final coords = <Offset>[];
    int peakIdx = 0;
    for (int i = 0; i < points.length; i++) {
      if (points[i].responses >= points[peakIdx].responses) {
        peakIdx = i;
      }
      final x = points.length == 1
          ? size.width / 2
          : (i / (points.length - 1)) * (size.width - 24) + 12;
      final ratio = points[i].responses / maxVal;
      final y = size.height - (ratio * (size.height - 42)) - 12;
      coords.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 1; i < coords.length; i++) {
      final p0 = coords[i - 1];
      final p1 = coords[i];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(coords.last.dx, size.height)
      ..lineTo(coords.first.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          FeedbackTheme.cobalt.withValues(alpha: 0.28),
          FeedbackTheme.cobalt.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = FeedbackTheme.cobalt
      ..strokeWidth = 2.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    final dotFill = Paint()..color = Colors.white;
    final dotStroke = Paint()
      ..color = FeedbackTheme.cobalt
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;

    for (final pt in coords) {
      canvas.drawCircle(pt, 4.5, dotFill);
      canvas.drawCircle(pt, 4.5, dotStroke);
    }

    // Highlight peak value pill badge matching Screen 8 ('368')
    final peakVal = points[peakIdx].responses;
    if (peakVal > 0) {
      final peakPt = coords[peakIdx];
      final tp = TextPainter(
        text: TextSpan(
          text: '$peakVal',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: Directionality.of(
          WidgetsBinding.instance.focusManager.primaryFocus?.context ??
              WidgetsBinding.instance.rootElement!,
        ),
      );
      tp.layout();
      final pillW = tp.width + 16;
      final pillH = tp.height + 8;
      final pillX = (peakPt.dx - pillW / 2).clamp(2.0, size.width - pillW - 2);
      final pillY = (peakPt.dy - pillH - 8).clamp(2.0, size.height - pillH - 2);
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(pillX, pillY, pillW, pillH),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = FeedbackTheme.cobaltEnd,
      );
      tp.paint(canvas, Offset(pillX + 8, pillY + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _TrendLineChartPainter oldDelegate) =>
      oldDelegate.points != points;
}
