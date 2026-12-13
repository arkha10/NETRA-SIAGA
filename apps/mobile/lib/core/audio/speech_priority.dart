/// Priority of a speech utterance. Higher-priority announcements may
/// preempt lower-priority ones, but important audio is never silently cut.
enum SpeechPriority {
  secondary(0),
  training(1),
  sos(2);

  const SpeechPriority(this.level);
  final int level;

  bool canPreempt(SpeechPriority other) => level > other.level;
}
