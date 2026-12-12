import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/feedback_models.dart';
import '../services/feedback_api_service.dart';
import '../widgets/feedback_ui_components.dart';

class FeedbackResponsesScreen extends StatefulWidget {
  final FeedbackApiService? api;

  const FeedbackResponsesScreen({super.key, this.api});

  @override
  State<FeedbackResponsesScreen> createState() =>
      _FeedbackResponsesScreenState();
}

class _FeedbackResponsesScreenState extends State<FeedbackResponsesScreen> {
  late final FeedbackApiService _api = widget.api ?? FeedbackApiService();
  final TextEditingController _searchCtrl = TextEditingController();

  String _sentiment = 'all';
  bool _loading = true;
  List<FeedbackResponseModel> _items = const [];
  Map<String, int> _counts = const {
    'all': 0,
    'positive': 0,
    'neutral': 0,
    'negative': 0,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.fetchResponses(
        sentiment: _sentiment,
        search: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _items = res.items;
        _counts = res.counts;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openReplyModal(FeedbackResponseModel item) async {
    final replyCtrl = TextEditingController(
      text: item.merchantReply.isNotEmpty
          ? item.merchantReply
          : item.aiSuggestedReply,
    );
    bool generating = false;
    bool sending = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: FeedbackTheme.cardTop,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: FeedbackTheme.cardBorder),
          ),
          title: Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
                  color: FeedbackTheme.violet, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reply to ${item.customerName}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (item.comment.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: FeedbackTheme.sunkenSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: FeedbackTheme.cardBorder),
                    ),
                    child: Text(
                      '"${item.comment}"',
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: FeedbackTheme.inkSecondary,
                      ),
                    ),
                  ),
                FeedbackInputField(
                  controller: replyCtrl,
                  hintText: 'Write a thank-you or follow-up reply...',
                  maxLines: 4,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: generating
                        ? null
                        : () async {
                            setModalState(() => generating = true);
                            try {
                              final ai = await _api.generateAiReply(item.id);
                              if (ai.isNotEmpty) replyCtrl.text = ai;
                            } catch (_) {}
                            setModalState(() => generating = false);
                          },
                    icon: generating
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text('Regenerate AI Smart Reply'),
                    style: TextButton.styleFrom(
                      foregroundColor: FeedbackTheme.violet,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: sending
                  ? null
                  : () async {
                      final txt = replyCtrl.text.trim();
                      if (txt.isEmpty) return;
                      setModalState(() => sending = true);
                      try {
                        await _api.sendReply(
                          item.id,
                          replyText: txt,
                          sendWhatsapp: true,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (_) {
                        setModalState(() => sending = false);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: FeedbackTheme.cobalt,
                foregroundColor: Colors.white,
              ),
              child: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Send Reply'),
            ),
          ],
        ),
      ),
    );
    replyCtrl.dispose();
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0');

    return FeedbackScaffold(
      header: FeedbackTopBar(
        title: 'Responses',
        leadingIcon: Icons.groups_2_outlined,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip(
                    keyName: 'all',
                    label: 'All (${fmt.format(_counts['all'] ?? 0)})',
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    keyName: 'positive',
                    label: 'Positive (${fmt.format(_counts['positive'] ?? 0)})',
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    keyName: 'neutral',
                    label: 'Neutral (${fmt.format(_counts['neutral'] ?? 0)})',
                  ),
                  const SizedBox(width: 8),
                  _filterChip(
                    keyName: 'negative',
                    label: 'Negative (${fmt.format(_counts['negative'] ?? 0)})',
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: FeedbackInputField(
              controller: _searchCtrl,
              hintText: 'Search by customer name, comment, or bill...',
              prefixIcon: Icons.search_rounded,
              onChanged: (_) => _load(),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(
                      child:
                          CircularProgressIndicator(color: FeedbackTheme.cobalt),
                    )
                  : _items.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            FeedbackCard(
                              child: Column(
                                children: const [
                                  Icon(Icons.forum_outlined,
                                      size: 44, color: FeedbackTheme.inkMuted),
                                  SizedBox(height: 10),
                                  Text(
                                    'No feedback responses yet',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Guest feedback submitted via WhatsApp links will appear here with sentiment & coupons.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: FeedbackTheme.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          itemCount: _items.length,
                          itemBuilder: (_, idx) =>
                              _buildResponseCard(_items[idx]),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip({required String keyName, required String label}) {
    final selected = _sentiment == keyName;
    return InkWell(
      onTap: () {
        setState(() => _sentiment = keyName);
        _load();
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          gradient: selected
              ? const LinearGradient(
                  colors: [
                    FeedbackTheme.cobaltStart,
                    FeedbackTheme.cobaltEnd,
                  ],
                )
              : null,
          color: selected ? null : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color:
                selected ? FeedbackTheme.cobaltEnd : FeedbackTheme.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : FeedbackTheme.ink,
          ),
        ),
      ),
    );
  }

  Widget _buildResponseCard(FeedbackResponseModel item) {
    final Color sentColor = item.sentiment == 'Positive'
        ? FeedbackTheme.emerald
        : (item.sentiment == 'Negative'
            ? FeedbackTheme.rose
            : FeedbackTheme.amber);
    final Color sentBg = item.sentiment == 'Positive'
        ? FeedbackTheme.emeraldSoft
        : (item.sentiment == 'Negative'
            ? FeedbackTheme.roseSoft
            : FeedbackTheme.amberSoft);

    final initial = item.customerName.trim().isNotEmpty
        ? item.customerName.trim()[0].toUpperCase()
        : 'G';
    final dateStr = DateFormat('d MMM yyyy, h:mm a').format(item.createdAt);
    final Color avatarBg = item.sentiment == 'Positive'
        ? const Color(0xFFDBEAFE)
        : (item.sentiment == 'Negative'
            ? const Color(0xFFFCE7F3)
            : const Color(0xFFEDE9FE));
    final Color avatarFg = item.sentiment == 'Positive'
        ? FeedbackTheme.cobalt
        : (item.sentiment == 'Negative'
            ? const Color(0xFFBE185D)
            : FeedbackTheme.violet);

    return FeedbackCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: avatarBg,
                child: Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: avatarFg,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      dateStr,
                      style: const TextStyle(
                        fontSize: 11,
                        color: FeedbackTheme.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: sentBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  item.sentiment,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: sentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ...List.generate(5, (i) {
                final filled = item.rating >= i + 0.5;
                return Icon(
                  filled ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: Colors.amber,
                  size: 18,
                );
              }),
              const SizedBox(width: 6),
              Text(
                item.rating.toStringAsFixed(1),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: FeedbackTheme.ink,
                ),
              ),
              const Spacer(),
              if (item.couponCode.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: FeedbackTheme.cobaltSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    item.couponCode,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: FeedbackTheme.cobalt,
                    ),
                  ),
                ),
            ],
          ),
          if (item.comment.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.comment,
              style: const TextStyle(
                fontSize: 13,
                color: FeedbackTheme.ink,
                height: 1.35,
              ),
            ),
          ],
          if (item.merchantReply.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: FeedbackTheme.emeraldSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Replied: ${item.merchantReply}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: FeedbackTheme.emerald,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _openReplyModal(item),
              icon: const Icon(Icons.reply_rounded, size: 16),
              label: Text(
                item.merchantReply.isNotEmpty ? 'Edit Reply' : 'Smart Reply',
              ),
              style: TextButton.styleFrom(
                foregroundColor: FeedbackTheme.cobalt,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
