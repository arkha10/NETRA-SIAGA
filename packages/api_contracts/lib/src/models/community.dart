/// Community membership info (mirrors `/communities/me` and `/communities/join`).
class Community {
  const Community({
    required this.id,
    required this.name,
    this.locality,
    this.inviteCode,
  });

  final String id;
  final String name;
  final String? locality;

  /// Only present for coordinator-visible join flows.
  final String? inviteCode;

  factory Community.fromJson(Map<String, dynamic> json) {
    return Community(
      id: json['id'] as String,
      name: json['name'] as String,
      locality: json['locality'] as String?,
      inviteCode: json['invite_code'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'locality': locality,
      'invite_code': inviteCode,
    };
  }
}
