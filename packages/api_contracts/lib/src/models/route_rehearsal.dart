/// A validated route rehearsal (mirrors `/routes/rehearsals/...`).
class RouteRehearsal {
  const RouteRehearsal({
    required this.id,
    required this.title,
    this.status = 'validated',
    this.validatedAt,
    this.validUntil,
    this.reviewer,
    this.accessNotes,
    this.landmarks = const <Landmark>[],
    this.startLabel,
    this.destinationLabel,
  });

  final String id;
  final String title;
  final String status; // validated | pending_review | expired | draft
  final DateTime? validatedAt;
  final DateTime? validUntil;
  final String? reviewer;
  final String? accessNotes;
  final List<Landmark> landmarks;
  final String? startLabel;
  final String? destinationLabel;

  bool get isExpired {
    if (validUntil == null) return false;
    return DateTime.now().isAfter(validUntil!);
  }

  bool get isGuideable => status == 'validated' && !isExpired;

  factory RouteRehearsal.fromJson(Map<String, dynamic> json) {
    return RouteRehearsal(
      id: json['id'] as String,
      title: json['title'] as String,
      status: (json['status'] as String?) ?? 'validated',
      validatedAt: json['validated_at'] != null
          ? DateTime.tryParse(json['validated_at'] as String)
          : null,
      validUntil: json['valid_until'] != null
          ? DateTime.tryParse(json['valid_until'] as String)
          : null,
      reviewer: json['reviewer'] as String?,
      accessNotes: json['access_notes'] as String?,
      landmarks: (json['landmarks'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => Landmark.fromJson(e as Map<String, dynamic>))
          .toList(),
      startLabel: json['start_label'] as String?,
      destinationLabel: json['destination_label'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'status': status,
      'validated_at': validatedAt?.toIso8601String(),
      'valid_until': validUntil?.toIso8601String(),
      'reviewer': reviewer,
      'access_notes': accessNotes,
      'landmarks': landmarks.map((l) => l.toJson()).toList(),
      'start_label': startLabel,
      'destination_label': destinationLabel,
    };
  }
}

class Landmark {
  const Landmark({
    required this.order,
    required this.name,
    required this.cueAudio,
    this.accessNotes,
    this.latitude,
    this.longitude,
  });

  final int order;
  final String name;
  final String cueAudio;
  final String? accessNotes;
  final double? latitude;
  final double? longitude;

  factory Landmark.fromJson(Map<String, dynamic> json) {
    return Landmark(
      order: (json['order'] as num).toInt(),
      name: json['name'] as String,
      cueAudio: json['cue_audio'] as String,
      accessNotes: json['access_notes'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'order': order,
      'name': name,
      'cue_audio': cueAudio,
      'access_notes': accessNotes,
      'latitude': latitude,
      'longitude': longitude,
    };
  }
}
