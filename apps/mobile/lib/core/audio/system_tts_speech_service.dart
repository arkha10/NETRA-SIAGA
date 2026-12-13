import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

import 'speech_playback_state.dart';
import 'speech_priority.dart';
import 'speech_service.dart';

/// [SpeechService] backed by `flutter_tts` (Android TTS engine).
///
/// This is the default engine for the MVP. To keep output reliable and
/// audible even when the device lacks the Indonesian voice pack, we pick the
/// best available language (`id-ID` → `en-US` → any engine default), set a
/// natural pitch, and treat per-utterance failures as recoverable errors.
class SystemTtsSpeechService implements SpeechService {
  SystemTtsSpeechService() : _tts = FlutterTts();

  final FlutterTts _tts;

  final _stateController = StreamController<SpeechPlaybackState>.broadcast();
  final _queue = <_SpeechItem>[];
  bool _speaking = false;
  bool _paused = false;
  bool _stopped = false;
  double _rate = 1.0;

  static const _maxQueue = 20;

  @override
  Stream<SpeechPlaybackState> get state => _stateController.stream;

  @override
  Future<void> initialize() async {
    await _tts.setSpeechRate(_rate);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    await _selectBestLanguage();
    await _tts.awaitSpeakCompletion(true);
    _tts.setStartHandler(() => _emitState(SpeechPlaybackState.speaking));
    _tts.setCompletionHandler(() => _onItemComplete());
    _tts.setCancelHandler(() {
      _stopped = true;
      _emitState(SpeechPlaybackState.stopped);
    });
    _tts.setErrorHandler((_) => _emitState(SpeechPlaybackState.error));
  }

  /// Set the first preferred language; ignore failure and let the engine use
  /// its default if none of the candidates can be applied.
  Future<void> _selectBestLanguage() async {
    const candidates = ['id-ID', 'id_ID', 'en-US', 'en_US'];
    for (final lang in candidates) {
      try {
        await _tts.setLanguage(lang);
        return;
      } catch (_) {
        // try next candidate
      }
    }
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate.clamp(0.5, 2.0);
    await _tts.setSpeechRate(_rate);
  }

  @override
  Future<void> setVolume(double volume) async {
    await _tts.setVolume(volume.clamp(0.0, 1.0));
  }

  @override
  Future<void> speak(
    String text, {
    SpeechPriority priority = SpeechPriority.secondary,
  }) {
    if (text.trim().isEmpty) return Future.value();
    if (_speaking && _queue.isNotEmpty) {
      if (priority.canPreempt(_queue.last.priority)) {
        _interrupt();
      }
    }
    _enqueue(_SpeechItem(text, priority));
    return _drain();
  }

  @override
  Future<void> speakQueue(
    List<String> sentences, {
    SpeechPriority priority = SpeechPriority.secondary,
  }) {
    if (sentences.isEmpty) return Future.value();
    if (_speaking && _queue.isNotEmpty) {
      if (priority.canPreempt(_queue.last.priority)) {
        _interrupt();
      }
    }
    for (final s in sentences) {
      if (s.trim().isNotEmpty) _enqueue(_SpeechItem(s, priority));
    }
    return _drain();
  }

  void _enqueue(_SpeechItem item) {
    if (_queue.length >= _maxQueue) _queue.removeAt(0);
    _queue.add(item);
  }

  Future<void> _interrupt() async {
    _queue.clear();
    try {
      await _tts.stop();
    } catch (_) {}
    _speaking = false;
    _stopped = true;
  }

  Future<void> _drain() async {
    if (_speaking) return Future.value();
    _speaking = true;
    _stopped = false;
    _paused = false;
    while (_queue.isNotEmpty && !_stopped) {
      final item = _queue.removeAt(0);
      _current = item;
      try {
        await _tts.speak(item.text);
      } catch (_) {
        _emitState(SpeechPlaybackState.error);
      }
    }
    _speaking = false;
    if (_queue.isEmpty && !_stopped) {
      _emitState(SpeechPlaybackState.idle);
    }
  }

  _SpeechItem? _current;

  void _onItemComplete() {
    if (_queue.isNotEmpty) {
      try {
        _drain();
      } catch (_) {}
    } else {
      _emitState(SpeechPlaybackState.idle);
    }
  }

  @override
  Future<void> pause() async {
    if (!_speaking) return;
    _paused = true;
    try {
      await _tts.pause();
    } catch (_) {}
    _emitState(SpeechPlaybackState.paused);
  }

  @override
  Future<void> resume() async {
    if (!_paused) return;
    _paused = false;
    try {
      await _tts.speak(_current?.text ?? '');
    } catch (_) {}
    _emitState(SpeechPlaybackState.speaking);
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _queue.clear();
    try {
      await _tts.stop();
    } catch (_) {}
    _speaking = false;
    _emitState(SpeechPlaybackState.stopped);
  }

  @override
  Future<void> repeatCurrent() async {
    if (_current == null) return;
    try {
      await _tts.stop();
      await _tts.speak(_current!.text);
    } catch (_) {}
    _emitState(SpeechPlaybackState.speaking);
  }

  void _emitState(SpeechPlaybackState s) {
    if (!_stateController.isClosed) _stateController.add(s);
  }

  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
    await _stateController.close();
  }
}

class _SpeechItem {
  const _SpeechItem(this.text, this.priority);
  final String text;
  final SpeechPriority priority;
}
