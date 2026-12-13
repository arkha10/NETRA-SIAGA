/// Speech (TTS) abstraction — see AGENT_1 §6.2.
///
/// The app must be able to pause / resume / repeat / stop and change rate.
/// Priority ordering is enforced by the queue [SpeechPriority] rules:
/// SOS events > active training > secondary info.
library;

import 'speech_priority.dart';
import 'speech_playback_state.dart';

abstract class SpeechService {
  Future<void> initialize();

  Future<void> speak(String text, {SpeechPriority priority = SpeechPriority.secondary});

  Future<void> speakQueue(
    List<String> sentences, {
    SpeechPriority priority = SpeechPriority.secondary,
  });

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  Future<void> repeatCurrent();

  Future<void> setRate(double rate);

  Future<void> setVolume(double volume);

  Stream<SpeechPlaybackState> get state;
}
