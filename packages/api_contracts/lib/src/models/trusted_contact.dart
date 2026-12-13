/// A trusted contact the blind user can fall back on (mirrors
/// `/me/trusted-contacts`).
class TrustedContact {
  const TrustedContact({
    required this.id,
    required this.name,
    required this.relationship,
    this.phone,
    this.notifyOnSos = true,
  });

  final String id;
  final String name;
  final String relationship;
  final String? phone;
  final bool notifyOnSos;

  factory TrustedContact.fromJson(Map<String, dynamic> json) {
    return TrustedContact(
      id: json['id'] as String,
      name: json['name'] as String,
      relationship: json['relationship'] as String,
      phone: json['phone'] as String?,
      notifyOnSos: (json['notify_on_sos'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'relationship': relationship,
      'phone': phone,
      'notify_on_sos': notifyOnSos,
    };
  }
}
