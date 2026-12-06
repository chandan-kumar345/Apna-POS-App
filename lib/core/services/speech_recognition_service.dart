import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, Process;
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

enum SpeechStatus { idle, listening, processing, done, error }

class SpeechRecognitionService extends ChangeNotifier {
  static final SpeechRecognitionService _instance = SpeechRecognitionService._internal();
  factory SpeechRecognitionService() => _instance;
  SpeechRecognitionService._internal();

  final stt.SpeechToText _speechToText = stt.SpeechToText();
  bool _isSttInitialized = false;

  SpeechStatus _status = SpeechStatus.idle;
  SpeechStatus get status => _status;
  bool get isListening => _status == SpeechStatus.listening;

  String _currentLocale = 'hinglish'; // 'hinglish', 'hi_IN', 'en_IN'
  String get currentLocale => _currentLocale;

  String _liveTranscription = '';
  String get liveTranscription => _liveTranscription;

  double _audioLevel = 0.0; // 0.0 to 1.0 (Google Voice Search equalizer)
  double get audioLevel => _audioLevel;

  String _errorMessage = '';
  String get errorMessage => _errorMessage;

  Process? _activeProcess;
  StreamSubscription? _stdoutSub;
  Timer? _silenceTimer;
  Timer? _speechTimeoutTimer;
  Timer? _nativeFinalTimer;
  Timer? _retryListenTimer;
  int _generation = 0;
  bool _starting = false;
  DateTime? _sessionStartedAt;
  int _emptyRetryCount = 0;
  bool _localeFallbackUsed = false;
  bool _mobileSessionNeedsCancel = false;
  List<stt.LocaleName>? _cachedLocales;

  /// Enables platform SpeechToText callbacks inside headless unit tests.
  @visibleForTesting
  bool allowPlatformSpeechInTests = false;

  void setLocale(String locale) {
    _currentLocale = locale;
    notifyListeners();
  }

  /// Request microphone permission on Android/iOS devices
  Future<bool> requestMicrophonePermission() async {
    if (kIsWeb) return true;
    try {
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        final current = await Permission.microphone.status;
        if (current.isGranted) return true;
        if (!current.isDenied) return false;
        return (await Permission.microphone.request()).isGranted;
      }
      return true;
    } catch (e) {
      debugPrint('[SpeechRecognitionService] Permission check error: $e');
      return !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    }
  }

  /// Start listening for voice input from default microphone
  Future<void> startListening({
    String? initialText,
    Duration timeout = const Duration(seconds: 22),
  }) async {
    if (_starting) return;
    // Stop any existing session before starting a fresh listening cycle.
    final generation = ++_generation;
    _starting = true;
    _retryListenTimer?.cancel();
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _nativeFinalTimer?.cancel();
    _cleanupProcess(stopMobile: false);
    _sessionStartedAt = DateTime.now();
    _emptyRetryCount = 0;
    _localeFallbackUsed = false;
    _status = SpeechStatus.idle;
    _liveTranscription = '';

    try {
      // 1. Ensure microphone permission is granted on mobile devices
      final hasPermission = await requestMicrophonePermission();
      if (generation != _generation) return;
      if (!hasPermission) {
        setError('Microphone access is off. Enable it in phone settings or type your order.');
        return;
      }

      _status = SpeechStatus.listening;
      _liveTranscription = initialText ?? '';
      _audioLevel = 0.0;
      _errorMessage = '';
      notifyListeners();

      if (!kIsWeb && !allowPlatformSpeechInTests && Platform.environment.containsKey('FLUTTER_TEST')) {
        return;
      }

      if (kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) {
        // Use on-device Android/iOS Speech-to-Text plugin
        await _startMobileSpeechRecognition(generation);
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
        // Use Python Voice Engine with native PowerShell fallback on Windows
        final pythonSuccess = await _tryStartPythonVoiceEngine();
        if (!pythonSuccess) {
          _cleanupProcess(stopMobile: false);
          await _startWindowsNativeMicrophoneListener();
        }
      } else {
        setError('Voice recognition is unavailable on this platform. Type your order instead.');
      }
      if (generation == _generation && _status == SpeechStatus.listening) {
        _speechTimeoutTimer = Timer(timeout, stopListening);
      }
    } finally {
      if (generation == _generation) {
        _starting = false;
      }
    }
  }

  /// Starts native Android/iOS Speech-to-Text with intelligent locale discovery & natural VAD
  Future<void> _startMobileSpeechRecognition(int generation) async {
    try {
      if (!_isSttInitialized) {
        _isSttInitialized = await _speechToText.initialize(
          onStatus: (status) {
            debugPrint('[SpeechRecognitionService:Mobile] Status: $status');
            if (status == 'done' || status == 'notListening') {
              if (_starting || _status != SpeechStatus.listening) return;
              // Some recognizers send notListening before delivering their final result
              // or immediately on quiet breath before the user starts speaking.
              final activeGeneration = _generation;
              _nativeFinalTimer?.cancel();
              _nativeFinalTimer = Timer(const Duration(milliseconds: 450), () {
                if (activeGeneration != _generation || !isListening) return;
                if (_liveTranscription.trim().isNotEmpty) {
                  _onSpeechCompleted();
                } else {
                  unawaited(_recoverOrFinishEmptyMobileSession(activeGeneration));
                }
              });
            }
          },
          onError: (err) {
            if (_status != SpeechStatus.listening) return;
            final activeGeneration = _generation;
            final msg = err.errorMsg;
            debugPrint('[SpeechRecognitionService:Mobile] Error: $msg');
            if (_liveTranscription.trim().isNotEmpty) {
              _onSpeechCompleted();
              return;
            }
            if ((msg == 'error_language_unavailable' || msg == 'error_language_not_supported') &&
                !_localeFallbackUsed) {
              _localeFallbackUsed = true;
              unawaited(_relistenMobile(activeGeneration, forceSystemLocale: true));
              return;
            }
            if (msg == 'error_no_match' ||
                msg == 'error_speech_timeout' ||
                msg == 'error_busy' ||
                msg == 'error_recognizer_busy' ||
                msg == 'error_client') {
              unawaited(_recoverOrFinishEmptyMobileSession(
                activeGeneration,
                errorFallbackMessage: (msg == 'error_no_match' || msg == 'error_speech_timeout')
                    ? 'No speech detected. Tap the microphone to retry or type your order.'
                    : 'Voice recognition notice: $msg',
              ));
            } else {
              setError('Voice recognition notice: $msg');
            }
          },
        );

        if (!_isSttInitialized) {
          setError('Speech recognition service not ready on this device. Please check microphone permission.');
          return;
        }
      }

      if (_isSttInitialized) {
        await _beginMobileListen(generation);
      }
    } catch (e) {
      debugPrint('[SpeechRecognitionService:Mobile] STT start failed: $e');
      if (generation == _generation) {
        setError('Voice recognition could not start: $e');
      }
    }
  }

  Future<String?> _resolveMobileLocaleId() async {
    try {
      final locales = _cachedLocales ??= await _speechToText.locales();
      if (_currentLocale == 'hi_IN') {
        final hiLocale = locales.where((l) => l.localeId.toLowerCase().startsWith('hi')).firstOrNull;
        if (hiLocale != null) return hiLocale.localeId;
      }
      if (_currentLocale == 'hinglish' || _currentLocale == 'en_IN' || _currentLocale == 'hi_IN') {
        final enInLocale = locales.where((l) => l.localeId.toLowerCase().replaceAll('-', '_') == 'en_in').firstOrNull;
        if (enInLocale != null) return enInLocale.localeId;
        final hiLocale = locales.where((l) => l.localeId.toLowerCase().startsWith('hi')).firstOrNull;
        if (_currentLocale == 'hinglish' && hiLocale != null) return hiLocale.localeId;
      }
    } catch (e) {
      debugPrint('[SpeechRecognitionService:Mobile] Locale check: $e');
    }
    return null;
  }

  Future<void> _beginMobileListen(int generation, {bool forceSystemLocale = false}) async {
    if (generation != _generation || _status != SpeechStatus.listening) return;
    // Always cancel any prior speech_to_text listen cycle (even if native status
    // already flipped to notListening) so its internal pause timer cannot fire late.
    if (_mobileSessionNeedsCancel && _isSttInitialized) {
      _mobileSessionNeedsCancel = false;
      try {
        await _speechToText.cancel().timeout(const Duration(milliseconds: 500), onTimeout: () {});
      } catch (_) {}
    }
    if (generation != _generation || _status != SpeechStatus.listening) return;

    final targetLocaleId = forceSystemLocale ? null : await _resolveMobileLocaleId();
    if (generation != _generation || _status != SpeechStatus.listening) return;

    _mobileSessionNeedsCancel = true;
    var adjustedPauseForSpeech = false;
    await _speechToText.listen(
      onResult: (result) {
        if (generation != _generation || _status != SpeechStatus.listening) return;
        final words = result.recognizedWords.trim();
        if (words.isNotEmpty) {
          _nativeFinalTimer?.cancel();
          _liveTranscription = words;
          _audioLevel = 0.85;
          notifyListeners();

          if (!adjustedPauseForSpeech && !result.finalResult) {
            adjustedPauseForSpeech = true;
            try {
              if (_speechToText.isListening) {
                _speechToText.changePauseFor(const Duration(milliseconds: 2300));
              }
            } catch (_) {}
          }

          if (result.finalResult) {
            _onSpeechCompleted();
          }
        }
      },
      onSoundLevelChange: (level) {
        if (generation != _generation || !isListening) return;
        _audioLevel = ((level + 2) / 12).clamp(0.0, 1.0);
        notifyListeners();
      },
      listenOptions: stt.SpeechListenOptions(
        localeId: targetLocaleId,
        listenMode: stt.ListenMode.dictation,
        cancelOnError: false,
        partialResults: true,
        // Keep the initial speech window generous so the mic doesn't close before
        // the user starts speaking; changePauseFor tightens it once words begin.
        pauseFor: const Duration(seconds: 6),
        listenFor: const Duration(seconds: 30),
      ),
    ).timeout(const Duration(seconds: 12));
  }

  Future<void> _relistenMobile(int generation, {bool forceSystemLocale = false}) async {
    if (generation != _generation || _status != SpeechStatus.listening) return;
    try {
      await _beginMobileListen(generation, forceSystemLocale: forceSystemLocale);
    } catch (e) {
      debugPrint('[SpeechRecognitionService:Mobile] Relisten failed: $e');
      if (generation == _generation && _status == SpeechStatus.listening) {
        setError('Voice recognition could not continue: $e');
      }
    }
  }

  Future<void> _recoverOrFinishEmptyMobileSession(
    int generation, {
    String? errorFallbackMessage,
  }) async {
    if (generation != _generation || _status != SpeechStatus.listening) return;
    if (_liveTranscription.trim().isNotEmpty) {
      _onSpeechCompleted();
      return;
    }
    final started = _sessionStartedAt;
    final elapsedMs = started == null
        ? 99999
        : DateTime.now().difference(started).inMilliseconds;
    if (elapsedMs < 7500 && _emptyRetryCount < 3) {
      _emptyRetryCount++;
      _retryListenTimer?.cancel();
      _retryListenTimer = Timer(const Duration(milliseconds: 160), () {
        if (generation != _generation || _status != SpeechStatus.listening) return;
        unawaited(_relistenMobile(generation, forceSystemLocale: _localeFallbackUsed));
      });
      return;
    }
    if (errorFallbackMessage != null) {
      setError(errorFallbackMessage);
    } else {
      _speechTimeoutTimer?.cancel();
      _cleanupProcess();
      _status = SpeechStatus.idle;
      _audioLevel = 0.0;
      notifyListeners();
    }
  }

  /// Tries starting the high-accuracy Python voice engine with ambient noise filter & fast VAD
  Future<bool> _tryStartPythonVoiceEngine() async {
    try {
      final ready = Completer<bool>();
      _activeProcess = await Process.start(
        'python',
        ['scripts/chotu_voice_engine.py'],
        runInShell: false,
      );

      _stdoutSub = _activeProcess!.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) return;

          debugPrint('[SpeechRecognitionService:Python] $trimmed');

          try {
            final data = jsonDecode(trimmed) as Map<String, dynamic>;
            final statusStr = data['status']?.toString();

            if (statusStr == 'READY' || statusStr == 'LISTENING') {
              if (!ready.isCompleted) ready.complete(true);
              _audioLevel = 0.35;
              notifyListeners();
            } else if (statusStr == 'PROCESSING') {
              _audioLevel = 0.70;
              notifyListeners();
            } else if (statusStr == 'PARTIAL') {
              final partial = data['text']?.toString() ?? '';
              if (partial.trim().isNotEmpty) {
                _liveTranscription = partial.trim();
                _audioLevel = 0.85;
                notifyListeners();
                _restartSilenceTimer();
              }
            } else if (statusStr == 'RECOGNIZED') {
              final recognized = data['text']?.toString() ?? '';
              if (recognized.trim().isNotEmpty) {
                _liveTranscription = recognized.trim();
                _onSpeechCompleted();
              } else {
                _status = SpeechStatus.idle;
                notifyListeners();
              }
            } else if (statusStr == 'SILENCE') {
              if (_liveTranscription.trim().isNotEmpty) {
                _onSpeechCompleted();
              } else {
                _status = SpeechStatus.idle;
                _audioLevel = 0.0;
                notifyListeners();
              }
            } else if (statusStr == 'ERROR') {
              if (!ready.isCompleted) {
                ready.complete(false);
              } else if (isListening) {
                setError('Voice engine failed. Retry the microphone or type your order.');
              }
              debugPrint('[SpeechRecognitionService:Python] Error: ${data['message']}');
            }
          } catch (_) {}
        },
        onError: (err) {
          debugPrint('[SpeechRecognitionService:Python] Process error: $err');
        },
        onDone: () {
          if (!ready.isCompleted) ready.complete(false);
          if (_status == SpeechStatus.listening && _liveTranscription.trim().isNotEmpty) {
            _onSpeechCompleted();
          }
        },
      );

      return await ready.future.timeout(const Duration(seconds: 5), onTimeout: () => false);
    } catch (e) {
      debugPrint('[SpeechRecognitionService] Python voice engine launch failed: $e');
      return false;
    }
  }

  /// Fallback: Starts Windows native microphone recognition via System.Speech.Recognition
  Future<void> _startWindowsNativeMicrophoneListener() async {
    try {
      final psScript = r'''
Add-Type -AssemblyName System.Speech;
$engine = New-Object System.Speech.Recognition.SpeechRecognitionEngine;
try {
  $engine.SetInputToDefaultAudioDevice();
} catch {
  [System.Console]::WriteLine("NO_MIC");
  [System.Console]::Out.Flush();
  exit 0;
}

$engine.InitialSilenceTimeout = [TimeSpan]::FromSeconds(8);
$engine.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(1100);
$engine.EndSilenceTimeoutAmbiguous = [TimeSpan]::FromMilliseconds(1100);
$engine.BabbleTimeout = [TimeSpan]::FromMilliseconds(0);

$grammar = New-Object System.Speech.Recognition.DictationGrammar;
$engine.LoadGrammar($grammar);

Register-ObjectEvent -InputObject $engine -EventName SpeechHypothesized -Action {
  if ($EventArgs.Result -and $EventArgs.Result.Confidence -ge 0.15) {
    [System.Console]::WriteLine("PARTIAL:" + $EventArgs.Result.Text.Trim());
    [System.Console]::Out.Flush();
  }
};

Register-ObjectEvent -InputObject $engine -EventName AudioLevelUpdated -Action {
  [System.Console]::WriteLine("LEVEL:" + $EventArgs.AudioLevel);
  [System.Console]::Out.Flush();
};

[System.Console]::WriteLine("READY");
[System.Console]::Out.Flush();

$res = $engine.Recognize([TimeSpan]::FromSeconds(10));
if ($res -ne $null -and $res.Confidence -ge 0.18 -and $res.Text.Trim().Length -gt 0) {
  [System.Console]::WriteLine("FINAL:" + $res.Text.Trim());
} else {
  [System.Console]::WriteLine("SILENCE");
}
[System.Console]::Out.Flush();
''';

      _activeProcess = await Process.start(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', psScript],
      );

      _stdoutSub = _activeProcess!.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) return;

          if (trimmed.startsWith('FINAL:')) {
            final recognized = trimmed.substring(6).trim();
            if (recognized.isNotEmpty) {
              _liveTranscription = recognized;
              _onSpeechCompleted();
            }
          } else if (trimmed.startsWith('PARTIAL:')) {
            final partial = trimmed.substring(8).trim();
            if (partial.isNotEmpty) {
              _liveTranscription = partial;
              _audioLevel = 0.75;
              notifyListeners();
              _restartSilenceTimer();
            }
          } else if (trimmed.startsWith('LEVEL:')) {
            final lvlInt = int.tryParse(trimmed.substring(6)) ?? 0;
            _audioLevel = (lvlInt / 100.0).clamp(0.0, 1.0);
            notifyListeners();
          } else if (trimmed == 'SILENCE' || trimmed == 'NO_MIC') {
            if (_liveTranscription.isNotEmpty) {
              _onSpeechCompleted();
            } else {
              _status = SpeechStatus.idle;
              _audioLevel = 0.0;
              notifyListeners();
            }
          }
        },
        onError: (err) {
          debugPrint('[SpeechRecognitionService:Native] Mic error: $err');
        },
        onDone: () {
          if (_status == SpeechStatus.listening && _liveTranscription.isNotEmpty) {
            _onSpeechCompleted();
          }
        },
      );
    } catch (e) {
      debugPrint('[SpeechRecognitionService:Native] Failed to start Windows mic: $e');
    }
  }

  /// Automatically triggered when speech recognition finishes or silence is detected (Google Voice Search style)
  void _onSpeechCompleted() {
    _nativeFinalTimer?.cancel();
    _retryListenTimer?.cancel();
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _cleanupProcess();

    if (_status == SpeechStatus.listening) {
      _audioLevel = 0.0;
      _status = SpeechStatus.done;
      notifyListeners();
    }
  }

  /// Restarts silence debounce timer: triggers execution 1400ms after user stops speaking
  void _restartSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(const Duration(milliseconds: 1400), () {
      if (_status == SpeechStatus.listening && _liveTranscription.isNotEmpty) {
        _onSpeechCompleted();
      }
    });
  }

  /// Update transcription from speech engine, test simulation, or keyboard
  void updateTranscription(String text) {
    _liveTranscription = text;
    _audioLevel = 0.8;
    notifyListeners();
    _restartSilenceTimer();
  }

  /// Stop listening and finalize captured speech
  void stopListening() {
    _nativeFinalTimer?.cancel();
    _retryListenTimer?.cancel();
    _generation++;
    _starting = false;
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _cleanupProcess();

    if (_status == SpeechStatus.listening) {
      _audioLevel = 0.0;
      _status = _liveTranscription.trim().isEmpty ? SpeechStatus.idle : SpeechStatus.done;
      notifyListeners();
    }
  }

  void _cleanupProcess({bool stopMobile = true}) {
    try {
      if (stopMobile && _mobileSessionNeedsCancel && _isSttInitialized) {
        _mobileSessionNeedsCancel = false;
        // cancel() always tears down speech_to_text's internal pause/final timers,
        // even when native recognition has already transitioned out of isListening.
        unawaited(_speechToText.cancel().catchError((_) {}));
      }
      _stdoutSub?.cancel();
      _activeProcess?.kill();
    } catch (_) {}
    _stdoutSub = null;
    _activeProcess = null;
  }

  /// Resets cached plugin state between headless Flutter tests.
  @visibleForTesting
  void resetPluginStateForTesting() {
    _isSttInitialized = false;
    _mobileSessionNeedsCancel = false;
    _cachedLocales = null;
  }

  /// Reset speech state
  void reset() {
    _nativeFinalTimer?.cancel();
    _retryListenTimer?.cancel();
    _generation++;
    _starting = false;
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _cleanupProcess();

    _status = SpeechStatus.idle;
    _liveTranscription = '';
    _audioLevel = 0.0;
    _errorMessage = '';
    notifyListeners();
  }

  /// Set error
  void setError(String error) {
    _nativeFinalTimer?.cancel();
    _retryListenTimer?.cancel();
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _cleanupProcess();

    _status = SpeechStatus.error;
    _audioLevel = 0.0;
    _errorMessage = error;
    notifyListeners();
  }

  @override
  void dispose() {
    _nativeFinalTimer?.cancel();
    _retryListenTimer?.cancel();
    _silenceTimer?.cancel();
    _speechTimeoutTimer?.cancel();
    _cleanupProcess();
    super.dispose();
  }
}
