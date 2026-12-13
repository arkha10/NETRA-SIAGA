/// Helper profile, capabilities, and availability
/// (mirrors `/helpers/profile` and `/helpers/availability`).
class HelperProfile {
  const HelperProfile({
    required this.userId,
    this.displayName,
    this.skills = const <String>[],
    this.transportModes = const <String>[],
    this.available = false,
    this.serviceRadiusM = 3000,
    this.verificationState = 'pending_verification',
    this.lastAvailabilityUpdatedAt,
  });

  final String userId;
  final String? displayName;
  final List<String> skills;
  final List<String> transportModes;
  final bool available;
  final int serviceRadiusM;

  /// `pending_verification` | `verified` | `suspended` | `revoked`.
  final String verificationState;
  final DateTime? lastAvailabilityUpdatedAt;

  factory HelperProfile.fromJson(Map<String, dynamic> json) {
    return HelperProfile(
      userId: json['user_id'] as String,
      displayName: json['display_name'] as String?,
      skills: (json['skills'] as List<dynamic>? ?? const <dynamic>[])
          .cast<String>(),
      transportModes:
          (json['transport_modes'] as List<dynamic>? ?? const <dynamic>[])
              .cast<String>(),
      available: (json['available'] as bool?) ?? false,
      serviceRadiusM: (json['service_radius_m'] as num?)?.toInt() ?? 3000,
      verificationState: (json['verification_state'] as String?) ??
          'pending_verification',
      lastAvailabilityUpdatedAt: json['last_availability_updated_at'] != null
          ? DateTime.tryParse(json['last_availability_updated_at'] as String)
          : null,
    );
  }

  HelperProfile copyWith({bool? available, DateTime? lastAvailabilityUpdatedAt}) {
    return HelperProfile(
      userId: userId,
      displayName: displayName,
      skills: skills,
      transportModes: transportModes,
      available: available ?? this.available,
      serviceRadiusM: serviceRadiusM,
      verificationState: verificationState,
      lastAvailabilityUpdatedAt:
          lastAvailabilityUpdatedAt ?? this.lastAvailabilityUpdatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'user_id': userId,
      'display_name': displayName,
      'skills': skills,
      'transport_modes': transportModes,
      'available': available,
      'service_radius_m': serviceRadiusM,
      'verification_state': verificationState,
      'last_availability_updated_at': lastAvailabilityUpdatedAt?.toIso8601String(),
    };
  }
}
