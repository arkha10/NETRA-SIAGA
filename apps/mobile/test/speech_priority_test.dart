import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/core/audio/speech_priority.dart';

void main() {
  test('SOS outranks training, training outranks secondary', () {
    expect(SpeechPriority.sos.canPreempt(SpeechPriority.training), isTrue);
    expect(SpeechPriority.sos.canPreempt(SpeechPriority.secondary), isTrue);
    expect(SpeechPriority.training.canPreempt(SpeechPriority.secondary), isTrue);
    expect(SpeechPriority.training.canPreempt(SpeechPriority.sos), isFalse);
    expect(SpeechPriority.secondary.canPreempt(SpeechPriority.sos), isFalse);
  });

  test('equal priority does not preempt', () {
    expect(SpeechPriority.sos.canPreempt(SpeechPriority.sos), isFalse);
    expect(SpeechPriority.secondary.canPreempt(SpeechPriority.secondary), isFalse);
  });
}
