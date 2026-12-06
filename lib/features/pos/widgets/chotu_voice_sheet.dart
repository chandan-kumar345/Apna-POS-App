import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/services/chotu_service.dart';
import '../../../../core/services/chotu_tts_service.dart';
import '../../../../core/services/speech_recognition_service.dart';
import '../../../../core/services/chotu_activation_service.dart';

class ChotuVoiceSheet extends StatefulWidget {
  final String? tableNumber;
  final VoidCallback? onTranscriptionUpdated;
  final bool autoStartListening;
  final VoidCallback? onClose;
  final Future<void> Function()? prepare;

  const ChotuVoiceSheet({
    super.key,
    this.tableNumber,
    this.onTranscriptionUpdated,
    this.autoStartListening = true,
    this.onClose,
    this.prepare,
  });

  @override
  State<ChotuVoiceSheet> createState() => _ChotuVoiceSheetState();
}

class _ChotuVoiceSheetState extends State<ChotuVoiceSheet>
    with WidgetsBindingObserver {
  // Light Porcelain Neumorphic palette matching Apna POS design system
  static const _ink = Color(0xFF0D172A);
  static const _muted = Color(0xFF64748B);
  static const _blue = Color(0xFF0B6BFF);
  static const _blueEnd = Color(0xFF2386FF);
  static const _panelColor = Color(0xF6F3F7FD);
  static const _insetBg = Color(0xFFEAF0F9);
  static const _insetBorder = Color(0xFFD4E0F0);
  static const _shadowDark = Color(0xFF9FB4CE);
  static const _emerald = Color(0xFF16A34A);
  static const _amber = Color(0xFFB45309);

  final _chotu = ChotuService();
  final _speech = SpeechRecognitionService();
  final _tts = ChotuTtsService();
  final _input = TextEditingController();
  bool _checking = true;
  bool _sending = false;
  bool _needsAttention = false;
  bool _appActive = true;
  bool? _kotPrinted;
  bool _printerNotConnected = false;
  String? _lastTurnStatus;
  String? _lastPending;
  String _query = '';
  String? _reply;
  String? _startupError;

  bool get _ready => _chotu.availability == ChotuAvailability.ready;
  bool get _busy => _sending || _chotu.isProcessing;

  List<BoxShadow> get _panelShadows => [
        BoxShadow(
          color: const Color(0xFF0D172A).withValues(alpha: 0.11),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ];

  List<BoxShadow> get _pillShadows => [
        BoxShadow(
          color: _shadowDark.withValues(alpha: 0.20),
          blurRadius: 4,
          offset: const Offset(0, 1.5),
        ),
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChotuActivationService().suspend(true);
    _chotu.startConversation(tableNumber: widget.tableNumber);
    _speech.reset();
    _chotu.addListener(_onChotuChanged);
    _speech.addListener(_onSpeechChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_connect());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _chotu.removeListener(_onChotuChanged);
    _speech.removeListener(_onSpeechChanged);
    _speech.reset();
    _tts.stop();
    _input.dispose();
    super.dispose();
  }

  void _onChotuChanged() {
    if (mounted) setState(() {});
  }

  void _onSpeechChanged() {
    if (!mounted) return;
    setState(() {});
    if (_appActive &&
        !ChotuActivationService().isScreenLocked &&
        !_busy &&
        _speech.status == SpeechStatus.done &&
        _speech.liveTranscription.trim().isNotEmpty) {
      unawaited(_send(_speech.liveTranscription));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (!_appActive) {
      // Do not cancel a first permission grant merely because its system
      // dialog briefly removes focus. A true background transition cancels it.
      if (state != AppLifecycleState.inactive || _speech.isListening) {
        _speech.reset();
      }
      _tts.stop();
    }
  }

  Future<void> _connect({bool force = false}) async {
    setState(() {
      _checking = true;
      _reply = null;
      _startupError = null;
      _lastTurnStatus = null;
      _lastPending = null;
      _kotPrinted = null;
      _printerNotConnected = false;
    });
    try {
      await widget.prepare?.call();
    } catch (_) {
      if (mounted) {
        setState(() {
          _checking = false;
          _startupError = 'Session could not load. Please retry.';
        });
      }
      return;
    }
    if (!mounted) return;
    await _chotu.checkBackendHealth(force: force);
    if (!mounted) return;
    setState(() => _checking = false);
    if (_ready && widget.autoStartListening) await _listen();
  }

  Future<void> _listen() async {
    if (!_ready ||
        _busy ||
        !_appActive ||
        ChotuActivationService().isScreenLocked ||
        _startupError != null) {
      return;
    }
    _tts.stop();
    setState(() {
      _reply = null;
      _query = '';
      _lastTurnStatus = null;
      _lastPending = null;
      _kotPrinted = null;
      _printerNotConnected = false;
    });
    await _speech.startListening(timeout: const Duration(seconds: 25));
  }

  Future<void> _activationOption(String value) async {
    _speech.reset();
    _tts.stop();
    try {
      final activation = ChotuActivationService();
      if (value == 'assistant') {
        await activation.openAssistantSettings();
      } else if (await activation.arm()) {
        if (mounted) Navigator.of(context).pop();
      } else if (mounted) {
        setState(
          () => _reply =
              'Voice standby needs Chotu access and microphone permission.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _reply = 'Assistant settings are unavailable on this device.',
        );
      }
    }
  }

  Future<void> _send(String text) async {
    final command = text.trim();
    if (command.isEmpty || _busy || _checking || _startupError != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _tts.stop();
    setState(() {
      _sending = true;
      _query = command;
      _reply = null;
      _needsAttention = false;
      _lastTurnStatus = null;
      _lastPending = null;
      _kotPrinted = null;
      _printerNotConnected = false;
    });
    _speech.reset();
    _input.clear();
    try {
      final result = await _chotu.processAutomationTurn(
        speechText: command,
        tableNumber: _chotu.currentTableContext ?? widget.tableNumber,
      );
      if (!mounted) return;
      final message =
          result?['chotuMessage']?.toString() ??
          'Chotu could not complete that instruction. Please retry.';
      final status = result?['status']?.toString();
      final intent = result?['intent']?.toString();
      final pending = result?['pending']?.toString() ??
          (status == 'needs_confirmation' && intent == 'COMPLETE_ORDER'
              ? 'payment'
              : null);
      setState(() {
        _reply = message;
        _lastTurnStatus = status;
        _lastPending = pending;
        _kotPrinted = result?['kotPrinted'] == true
            ? true
            : (result?['printerNotConnected'] == true ? false : null);
        _printerNotConnected = result?['printerNotConnected'] == true;
        _needsAttention = status != 'completed' && status != 'answered';
      });
      if (status == 'completed' || status == 'answered') {
        widget.onTranscriptionUpdated?.call();
      }
      if (_ready && _appActive && !ChotuActivationService().isScreenLocked) {
        unawaited(_tts.speak(message).catchError((_) {}));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _reply = 'Chotu could not finish. Check the order before retrying.';
          _needsAttention = true;
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _close() {
    _speech.reset();
    _tts.stop();
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  String get _message {
    if (_startupError != null) return _startupError!;
    if (_checking) return 'Connecting…';
    if (_reply != null) return _reply!;
    if (!_ready) {
      return _chotu.accessMessage.isNotEmpty
          ? _chotu.accessMessage
          : 'Connection changed. Please retry.';
    }
    if (_busy) return 'Working on it…';
    if (_speech.status == SpeechStatus.error) return _speech.errorMessage;
    if (_speech.isListening) {
      return _speech.liveTranscription.isNotEmpty
          ? _speech.liveTranscription
          : 'Listening…';
    }
    return 'Tap the mic or type an order.';
  }

  Widget _buildEqualizer() {
    final active = _speech.isListening || _busy;
    final level = _busy ? 0.55 : _speech.audioLevel.clamp(0.15, 1.0);
    const multipliers = [0.45, 0.85, 1.0, 0.72, 0.42];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < multipliers.length; i++)
          AnimatedContainer(
            duration: Duration(milliseconds: 110 + i * 25),
            curve: Curves.easeOut,
            width: 4,
            height: active ? (8 + 18 * level * multipliers[i]) : 6,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: active
                    ? const [_blue, _blueEnd]
                    : [
                        _muted.withValues(alpha: 0.35),
                        _muted.withValues(alpha: 0.25),
                      ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildNeumorphicChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    Color accent = _blue,
    bool filled = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: filled
                ? [accent, accent.withValues(alpha: 0.88)]
                : const [Color(0xFFFFFFFF), Color(0xFFEDF3FC)],
          ),
          border: Border.all(
            color: filled
                ? accent.withValues(alpha: 0.2)
                : Colors.white.withValues(alpha: 0.9),
          ),
          boxShadow: _pillShadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: filled ? Colors.white : accent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: filled ? Colors.white : _ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfirmationStrip() {
    if (!_ready ||
        _checking ||
        _startupError != null ||
        _busy ||
        _lastTurnStatus != 'needs_confirmation') {
      return const SizedBox.shrink();
    }
    if (_lastPending == 'clear') {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildNeumorphicChip(
              label: 'Confirm Clear',
              icon: Icons.check_rounded,
              accent: _amber,
              filled: true,
              onTap: () => unawaited(_send('confirm clear cart')),
            ),
            _buildNeumorphicChip(
              label: 'Cancel',
              icon: Icons.close_rounded,
              accent: _muted,
              onTap: () => unawaited(_send('cancel')),
            ),
          ],
        ),
      );
    }
    final askFinal =
        (_reply ?? '').toLowerCase().contains('receive hua') ||
        (_reply ?? '').toLowerCase().contains('haan confirm');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (askFinal)
            _buildNeumorphicChip(
              label: 'Confirm Payment',
              icon: Icons.verified_rounded,
              accent: _emerald,
              filled: true,
              onTap: () => unawaited(_send('haan confirm')),
            ),
          _buildNeumorphicChip(
            label: 'Cash Received',
            icon: Icons.payments_rounded,
            accent: _emerald,
            filled: !askFinal,
            onTap: () => unawaited(_send('Cash payment received, settle bill')),
          ),
          _buildNeumorphicChip(
            label: 'UPI Received',
            icon: Icons.qr_code_2_rounded,
            accent: _blue,
            onTap: () => unawaited(_send('UPI payment received, settle bill')),
          ),
          _buildNeumorphicChip(
            label: 'Card Received',
            icon: Icons.credit_card_rounded,
            accent: _blue,
            onTap: () => unawaited(_send('Card payment received, settle bill')),
          ),
          _buildNeumorphicChip(
            label: 'Cancel',
            icon: Icons.close_rounded,
            accent: _muted,
            onTap: () => unawaited(_send('cancel')),
          ),
        ],
      ),
    );
  }

  Widget _buildCenteredMicControl() {
    if (_checking || _busy) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: _insetBorder, width: 1.2),
              boxShadow: _pillShadows,
            ),
            child: const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: _blue,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _checking ? 'Starting…' : 'Executing…',
            style: const TextStyle(
              color: _muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    final isListening = _speech.isListening;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: isListening ? 'Finish speaking' : 'Start listening',
          child: AnimatedScale(
            scale: isListening ? 1 + _speech.audioLevel * 0.04 : 1,
            duration: const Duration(milliseconds: 110),
            child: Container(
              width: 62,
              height: 62,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isListening
                    ? const Color(0xFFE3EEFF)
                    : const Color(0xFFEDF3FC),
                border: Border.all(
                  color: isListening
                      ? _blue.withValues(alpha: 0.45)
                      : _insetBorder,
                  width: 1.2,
                ),
                boxShadow: _pillShadows,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isListening
                        ? const [_blue, _blueEnd]
                        : const [Color(0xFFFFFFFF), Color(0xFFF1F6FD)],
                  ),
                ),
                child: IconButton(
                  key: const ValueKey('chotu-microphone'),
                  padding: EdgeInsets.zero,
                  onPressed: !_ready || _startupError != null
                      ? null
                      : () {
                          if (_speech.isListening) {
                            _speech.stopListening();
                          } else {
                            unawaited(_listen());
                          }
                        },
                  iconSize: 28,
                  icon: Icon(
                    isListening ? Icons.stop_rounded : Icons.mic_rounded,
                    color: isListening ? Colors.white : _blue,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isListening ? 'Tap to send or stop' : 'Tap mic to speak',
          style: TextStyle(
            color: isListening ? _blue : _muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final table = (_chotu.currentTableContext ?? widget.tableNumber ?? '')
        .trim();
    final hasTable = table.isNotEmpty;
    final tableLabel = !hasTable
        ? 'No table selected'
        : 'Table ${table.replaceFirst(RegExp(r'^(?:table\s*|t[-\s]*)', caseSensitive: false), '')}';
    final inputEnabled =
        !_checking && !_busy && _ready && _startupError == null;

    return Theme(
      data: ThemeData.light(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _blue,
          brightness: Brightness.light,
        ),
        textTheme: ThemeData.light().textTheme.apply(
          bodyColor: _ink,
          displayColor: _ink,
        ),
      ),
      child: Material(
        key: const ValueKey('chotu-transparent-overlay'),
        color: Colors.transparent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: const ColoredBox(color: Color(0x1F0D172A)),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: SafeArea(
                  minimum: const EdgeInsets.all(10),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 430,
                      maxHeight:
                          (MediaQuery.sizeOf(context).height -
                                  MediaQuery.viewInsetsOf(context).bottom -
                                  36)
                              .clamp(160.0, 540.0),
                    ),
                    child: DecoratedBox(
                      key: const ValueKey('chotu-glass-panel'),
                      decoration: BoxDecoration(
                        color: _panelColor,
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(
                          color: _insetBorder,
                          width: 1.1,
                        ),
                        boxShadow: _panelShadows,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(11),
                                        color: const Color(0xFFE7EFFA),
                                        border: Border.all(color: _insetBorder),
                                      ),
                                      child: const Icon(
                                        Icons.graphic_eq_rounded,
                                        color: _blue,
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        'Chotu AI',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _ink,
                                          fontSize: 17.5,
                                          fontWeight: FontWeight.w800,
                                          height: 1.15,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(11),
                                        color: Colors.white,
                                        border: Border.all(color: _insetBorder),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 26,
                                            height: 26,
                                            child: PopupMenuButton<String>(
                                              enabled: _ready && !_busy,
                                              tooltip: 'Voice activation',
                                              padding: EdgeInsets.zero,
                                              iconSize: 15,
                                              icon: const Icon(
                                                Icons.tune_rounded,
                                                size: 15,
                                                color: _muted,
                                              ),
                                              onSelected: (value) => unawaited(
                                                _activationOption(value),
                                              ),
                                              itemBuilder: (_) => const [
                                                PopupMenuItem(
                                                  value: 'standby',
                                                  child: Text(
                                                    'Hello Chotu · 2 min in app',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'assistant',
                                                  child: Text(
                                                    'Android assistant settings',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          DropdownButtonHideUnderline(
                                            child: DropdownButton<String>(
                                              value: _speech.currentLocale,
                                              isDense: true,
                                              dropdownColor: const Color(
                                                0xFFF8FAFE,
                                              ),
                                              icon: const Icon(
                                                Icons.expand_more_rounded,
                                                size: 16,
                                                color: _muted,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelMedium
                                                  ?.copyWith(
                                                    color: _ink,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                              items: const [
                                                DropdownMenuItem(
                                                  value: 'hinglish',
                                                  child: Text('Hinglish'),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'hi_IN',
                                                  child: Text('हिन्दी'),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'en_IN',
                                                  child: Text('English'),
                                                ),
                                              ],
                                              onChanged: _busy
                                                  ? null
                                                  : (value) {
                                                      if (value == null) return;
                                                      _speech.reset();
                                                      _speech.setLocale(value);
                                                    },
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.white,
                                        border: Border.all(color: _insetBorder),
                                      ),
                                      child: IconButton(
                                        tooltip: 'Close Chotu',
                                        padding: EdgeInsets.zero,
                                        iconSize: 17,
                                        onPressed: _close,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          color: _muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(11),
                                            color: hasTable
                                                ? const Color(0xFFE6F0FF)
                                                : Colors.white,
                                            border: Border.all(
                                              color: hasTable
                                                  ? const Color(0xFFCEE0FC)
                                                  : _insetBorder,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.table_restaurant_rounded,
                                                size: 13.5,
                                                color: hasTable ? _blue : _muted,
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  tableLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelMedium
                                                      ?.copyWith(
                                                        color: hasTable
                                                            ? _ink
                                                            : _muted,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (_speech.isListening || _busy) ...[
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            color: const Color(0xFFE8F1FF),
                                            border: Border.all(
                                              color: const Color(0xFFCEE0FC),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _buildEqualizer(),
                                              const SizedBox(width: 7),
                                              Flexible(
                                                child: Text(
                                                  _busy ? 'Processing' : 'Live',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: _blue,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [_insetBg, Color(0xFFF9FBFF)],
                                    ),
                                    border: Border.all(
                                      color: _insetBorder,
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (_query.isNotEmpty) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                            border: Border.all(
                                              color: _insetBorder,
                                            ),
                                          ),
                                          child: Text(
                                            _query,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: _muted,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          _message,
                                          key: const ValueKey(
                                            'chotu-current-message',
                                          ),
                                          style: TextStyle(
                                            color:
                                                _needsAttention ||
                                                    !_ready && !_checking
                                                ? const Color(0xFF9A3412)
                                                : _ink,
                                            height: 1.42,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (_kotPrinted == true ||
                                          _printerNotConnected) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _kotPrinted == true
                                                ? const Color(0xFFDCFCE7)
                                                : const Color(0xFFFEF3C7),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                _kotPrinted == true
                                                    ? Icons.print_rounded
                                                    : Icons
                                                          .print_disabled_rounded,
                                                size: 13,
                                                color: _kotPrinted == true
                                                    ? _emerald
                                                    : _amber,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  _kotPrinted == true
                                                      ? 'Printed on connected printer'
                                                      : 'Connect printer in Settings',
                                                  style: TextStyle(
                                                    color: _kotPrinted == true
                                                        ? _emerald
                                                        : _amber,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      if (!_checking &&
                                          !_busy &&
                                          (!_ready || _startupError != null)) ...[
                                        const SizedBox(height: 10),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              unawaited(_connect(force: true)),
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                            size: 17,
                                          ),
                                          label: const Text('Retry'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: _blue,
                                            backgroundColor: Colors.white,
                                            side: const BorderSide(
                                              color: Color(0xFFBFD4F8),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                _buildConfirmationStrip(),
                                const SizedBox(height: 14),
                                Center(child: _buildCenteredMicControl()),
                                const SizedBox(height: 12),
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(15),
                                    color: Colors.white,
                                    border: Border.all(color: _insetBorder),
                                    boxShadow: _pillShadows,
                                  ),
                                  child: TextField(
                                    key: const ValueKey('chotu-order-input'),
                                    controller: _input,
                                    enabled: inputEnabled,
                                    textInputAction: TextInputAction.send,
                                    style: const TextStyle(
                                      color: _ink,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    onSubmitted: (value) =>
                                        unawaited(_send(value)),
                                    onTap: () {
                                      _speech.reset();
                                      _tts.stop();
                                    },
                                    decoration: InputDecoration(
                                      hintText: 'Bol kar ya type karein…',
                                      hintStyle: const TextStyle(
                                        color: _muted,
                                        fontSize: 13,
                                      ),
                                      border: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.fromLTRB(
                                            14,
                                            11,
                                            4,
                                            11,
                                          ),
                                      suffixIcon: IconButton(
                                        tooltip: 'Send order',
                                        onPressed: !inputEnabled
                                            ? null
                                            : () =>
                                                unawaited(_send(_input.text)),
                                        icon: const Icon(
                                          Icons.arrow_upward_rounded,
                                        ),
                                        color: _blue,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
