import 'emergency_state.dart';
import 'timeline_event.dart';

/// An emergency request (SOS) as seen by the mobile client
/// (mirrors `/sos` and `/sos/{id}`).
class EmergencyRequest {
  const EmergencyRequest({
    required this.id,
    required this.state,
    required this.createdAt,
    this.assistanceTags = const <String>[],
    this.locationArea,
    this.preciseLocation,
    this.helperName,
    this.helperId,
    this.timeline = const <TimelineEvent>[],
    this.isSimulated = true,
    this.offlinePending = false,
  });

  final String id;

  /// State without [EmergencyState.offlinePending] (that is a local-only
  /// state, not a backend state).
  final EmergencyState state;
  final DateTime createdAt;
  final List<String> assistanceTags;

  /// A coarse area label shown before acceptance.
  final String? locationArea;

  /// Only populated when authorized (after helper acceptance).
  final PreciseLocation? preciseLocation;
  final String? helperName;
  final String? helperId;
  final List<TimelineEvent> timeline;

  /// Demo flag — all mock data must be labelled SIMULASI.
  final bool isSimulated;

  /// Local-only marker that the request is queued offline (not sent).
  final bool offlinePending;

  factory EmergencyRequest.fromJson(Map<String, dynamic> json) {
    return EmergencyRequest(
      id: json['id'] as String,
      state: json['offline_pending'] == true
          ? EmergencyState.offlinePending
          : EmergencyState.fromWire(json['state'] as String?),
      createdAt: DateTime.parse(json['created_at'] as String),
      assistanceTags:
          (json['assistance_tags'] as List<dynamic>? ?? const <dynamic>[])
              .cast<String>(),
      locationArea: json['location_area'] as String?,
      preciseLocation: json['precise_location'] != null
          ? PreciseLocation.fromJson(
              json['precise_location'] as Map<String, dynamic>)
          : null,
      helperName: json['helper_name'] as String?,
      helperId: json['helper_id'] as String?,
      timeline: (json['timeline'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => TimelineEvent.fromJson(e as Map<String, dynamic>))
          .toList(),
      isSimulated: (json['is_simulated'] as bool?) ?? true,
      offlinePending: (json['offline_pending'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'state': state.toWire(),
      'created_at': createdAt.toIso8601String(),
      'assistance_tags': assistanceTags,
      'location_area': locationArea,
      'precise_location': preciseLocation?.toJson(),
      'helper_name': helperName,
      'helper_id': helperId,
      'timeline': timeline.map((e) => e.toJson()).toList(),
      'is_simulated': isSimulated,
      'offline_pending': offlinePending,
    };
  }
}

/// Precise location — only ever sent to an assigned helper + trusted contact.
class PreciseLocation {
  const PreciseLocation({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.label,
  });

  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String? label;

  factory PreciseLocation.fromJson(Map<String, dynamic> json) {
    return PreciseLocation(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
      label: json['label'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'latitude': latitude,
      'longitude': longitude,
      'accuracy_m': accuracyM,
      'label': label,
    };
  }
}
