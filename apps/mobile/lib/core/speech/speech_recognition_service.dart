import 'dart:async';

import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Speech-to-text abstraction (Indonesian).
///
/// Wraps `speech_to_text` (BSD-3-Clause) which uses the Android speech
/// recognition service. To improve capture reliability we:
///  - explicitly request the microphone permission first;
///  - pick the best installed recognition locale (`id_ID` → `en_US` → any);
///  - do NOT cancel on error (transient errors would otherwise stop capture);
///  - use longer listen/pause windows so short or slow speech is not missed.
class SpeechRecognitionService {
  SpeechRecognitionService();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _listening = false;
  String? _locale;

  final _partialController = StreamController<String>.broadcast();

  Stream<String> get partialTranscript => _partialController.stream;

  bool get isListening => _listening;

  Future<bool> initialize() async {
    if (_initialized) return true;

    // 1) Request microphone permission up front.
    final status = await Permission.microphone.request();
    if (status.isPermanentlyDenied) return false;
    if (status.isDenied) {
      // Asking once more; second denial means we simply cannot listen.
      final again = await Permission.microphone.request();
      if (again.isDenied) return false;
    }

    // 2) Initialize recognizer.
    try {
      _initialized = await _speech.initialize(
        onError: (_) {},
        onStatus: (_) {},
        debugLogging: false,
      );
    } catch (_) {
      _initialized = false;
    }
    if (_initialized) {
      _locale = await _resolveLocale();
    }
    return _initialized;
  }

  Future<String?> _resolveLocale() async {
    try {
      final locales = await _speech.locales();
      if (locales.isEmpty) return null;
      const preferred = ['id_ID', 'id-ID', 'in_ID', 'id'];
      for (final p in preferred) {
        for (final loc in locales) {
          if (loc.localeId == p) return p;
        }
      }
      return locales.first.localeId;
    } catch (_) {
      return null;
    }
  }

  Future<bool> listen({
    required void Function(String recognized) onResult,
    Duration pauseFor = const Duration(seconds: 3),
    Duration listenFor = const Duration(seconds: 30),
  }) async {
    if (_listening) return true;
    final ok = await initialize();
    if (!ok) return false;
    _listening = true;
    try {
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          final text = result.recognizedWords.trim();
          if (text.isNotEmpty) {
            onResult(text);
            if (result.finalResult) {
              _partialController.add(text);
            }
          }
        },
        localeId: _locale,
        listenOptions: SpeechListenOptions(
          listenFor: listenFor,
          pauseFor: pauseFor,
          partialResults: true,
          cancelOnError: false,
        ),
      );
    } catch (_) {
      _listening = false;
      return false;
    }
    return true;
  }

  Future<void> stop() async {
    if (!_listening) return;
    try {
      await _speech.stop();
    } catch (_) {}
    _listening = false;
  }

  Future<void> cancel() async {
    try {
      await _speech.cancel();
    } catch (_) {}
    _listening = false;
  }

  Future<void> dispose() async {
    await stop();
    await _partialController.close();
  }
}
