import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/utils/csv_download_helper.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';

class FeedbackSummaryScreen extends StatefulWidget {
  final FeedbackApiService? api;

  const FeedbackSummaryScreen({super.key, this.api});

  @override
  State<FeedbackSummaryScreen> createState() => _FeedbackSummaryScreenState();
}

class _FeedbackSummaryScreenState extends State<FeedbackSummaryScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  bool _loading = true;
  bool _exporting = false;
  FeedbackSummaryData _data = const FeedbackSummaryData();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.fetchSummary();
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

  Future<void> _exportReport() async {
    setState(() => _exporting = true);
    try {
      final csv = await _api.fetchExportCsv();
      final result = await CsvDownloadHelper.saveCsvFile(
        fileName:
            'feedback_report_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv',
        content: csv,
        dialogTitle: 'Export Feedback Report',
      );
      if (!mounted) return;
      setState(() => _exporting = false);
      if (result.saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Feedback report exported cleanly!'),
            backgroundColor: FeedbackTheme.emerald,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _exporting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not export report: $e'),
          backgroundColor: FeedbackTheme.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0');

    return FeedbackScaffold(
      header: const FeedbackTopBar(
        title: 'Feedback Summary',
        leadingIcon: Icons.pie_chart_outline_rounded,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: CircularProgressIndicator(color: FeedbackTheme.cobalt),
                ),
              )
            else ...[
              // Donut Chart & Sentiment Breakdown Card
              FeedbackCard(
                child: Row(
                  children: [
                    SizedBox(
                      width: 132,
                      height: 132,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(132, 132),
                            painter: _SentimentDonutPainter(
                              positivePct: _data.positivePct,
                              neutralPct: _data.neutralPct,
                              negativePct: _data.negativePct,
                              isEmpty: _data.totalResponses == 0,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                fmt.format(_data.totalResponses),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: FeedbackTheme.ink,
                                ),
                              ),
                              const Text(
                                'Responses',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: FeedbackTheme.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        children: [
                          _sentimentRow(
                            emoji: '😊',
                            label: 'Positive',
                            pct: _data.positivePct,
                            color: FeedbackTheme.emerald,
                            bg: FeedbackTheme.emeraldSoft,
                          ),
                          const SizedBox(height: 8),
                          _sentimentRow(
                            emoji: '😐',
                            label: 'Neutral',
                            pct: _data.neutralPct,
                            color: FeedbackTheme.amber,
                            bg: FeedbackTheme.amberSoft,
                          ),
                          const SizedBox(height: 8),
                          _sentimentRow(
                            emoji: '😡',
                            label: 'Negative',
                            pct: _data.negativePct,
                            color: FeedbackTheme.rose,
                            bg: FeedbackTheme.roseSoft,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Category Wise Rating Card
              FeedbackCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Category Wise Rating',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: FeedbackTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_data.categoryRatings.isEmpty)
                      const Text(
                        'Category averages appear once guests submit responses.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: FeedbackTheme.inkSecondary,
                        ),
                      )
                    else
                      ..._data.categoryRatings.map(_buildCategoryBar),
                  ],
                ),
              ),

              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _exporting ? null : _exportReport,
                icon: _exporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.description_outlined, size: 18),
                label: const Text(
                  'Export Report',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: FeedbackTheme.cobalt,
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: FeedbackTheme.cardBorder),
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sentimentRow({
    required String emoji,
    required String label,
    required double pct,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 15)),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: FeedbackTheme.ink,
              ),
            ),
          ),
          Text(
            '${pct.toStringAsFixed(1)}%',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryBar(CategoryRatingSummary cat) {
    final ratio = (cat.averageRating / 5.0).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: FeedbackTheme.emeraldSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              _categoryIcon(cat.name),
              size: 16,
              color: FeedbackTheme.emerald,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: Text(
              cat.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: FeedbackTheme.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: const Color(0xFFE2E8F0),
                color: FeedbackTheme.emerald,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            cat.averageRating.toStringAsFixed(1),
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: FeedbackTheme.ink,
            ),
          ),
          const SizedBox(width: 2),
          const Icon(Icons.star_rounded, color: Colors.amber, size: 15),
        ],
      ),
    );
  }
  IconData _categoryIcon(String name) {
    final low = name.toLowerCase();
    if (low.contains('staff') || low.contains('service')) {
      return Icons.support_agent_rounded;
    }
    if (low.contains('quality') || low.contains('food')) {
      return Icons.restaurant_menu_rounded;
    }
    if (low.contains('hygiene') || low.contains('clean')) {
      return Icons.cleaning_services_rounded;
    }
    if (low.contains('price') || low.contains('worth') || low.contains('value')) {
      return Icons.savings_outlined;
    }
    return Icons.verified_outlined;
  }
}

class _SentimentDonutPainter extends CustomPainter {
  final double positivePct;
  final double neutralPct;
  final double negativePct;
  final bool isEmpty;

  const _SentimentDonutPainter({
    required this.positivePct,
    required this.neutralPct,
    required this.negativePct,
    required this.isEmpty,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 12;
    const stroke = 16.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (isEmpty) {
      canvas.drawArc(
        rect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = const Color(0xFFE2E8F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    double start = -math.pi / 2;
    final segments = [
      (positivePct, FeedbackTheme.emerald),
      (neutralPct, FeedbackTheme.amber),
      (negativePct, FeedbackTheme.rose),
    ].where((s) => s.$1 > 0).toList();
    final gap = segments.length > 1 ? 0.04 : 0.0;

    for (final (pct, color) in segments) {
      final rawSweep = (pct / 100.0) * math.pi * 2;
      final sweep = math.max(0.02, rawSweep - gap);
      canvas.drawArc(
        rect,
        start + gap / 2,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
      start += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _SentimentDonutPainter old) =>
      old.positivePct != positivePct ||
      old.neutralPct != neutralPct ||
      old.negativePct != negativePct ||
      old.isEmpty != isEmpty;
}
