/// A single step in a request/emergency timeline.
class TimelineEvent {
  const TimelineEvent({
    required this.eventType,
    required this.occurredAt,
    this.actorName,
    this.note,
  });

  final String eventType;
  final DateTime occurredAt;
  final String? actorName;
  final String? note;

  factory TimelineEvent.fromJson(Map<String, dynamic> json) {
    return TimelineEvent(
      eventType: json['event_type'] as String,
      occurredAt: DateTime.parse(json['occurred_at'] as String),
      actorName: json['actor_name'] as String?,
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'event_type': eventType,
      'occurred_at': occurredAt.toIso8601String(),
      'actor_name': actorName,
      'note': note,
    };
  }
}
