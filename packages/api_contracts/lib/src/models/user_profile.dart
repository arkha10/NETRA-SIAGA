import 'app_role.dart';

/// Account + role profile (mirrors `GET /me` and `/auth/register`).
class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.role,
    this.communityId,
    this.helperVerified = false,
    this.email,
    this.phone,
  });

  final String id;
  final String displayName;
  final AppRole role;
  final String? communityId;

  /// Only meaningful for [AppRole.helper].
  final bool helperVerified;
  final String? email;
  final String? phone;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      displayName: json['display_name'] as String,
      role: AppRole.fromWire(json['role'] as String?),
      communityId: json['community_id'] as String?,
      helperVerified: (json['helper_verified'] as bool?) ?? false,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'display_name': displayName,
      'role': role.toWire(),
      'community_id': communityId,
      'helper_verified': helperVerified,
      'email': email,
      'phone': phone,
    };
  }
}
