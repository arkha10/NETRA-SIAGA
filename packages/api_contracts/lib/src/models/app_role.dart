/// User role within the application.
///
/// One app, role-based navigation. A role is selected at onboarding and
/// drives which surface the user sees (blind user / helper / coordinator).
enum AppRole {
  blindUser,
  helper,
  coordinator;

  static AppRole fromWire(String? value) {
    switch (value) {
      case 'blind_user':
        return AppRole.blindUser;
      case 'helper':
        return AppRole.helper;
      case 'coordinator':
        return AppRole.coordinator;
      default:
        throw ArgumentError('Unknown role: $value');
    }
  }

  String toWire() {
    switch (this) {
      case AppRole.blindUser:
        return 'blind_user';
      case AppRole.helper:
        return 'helper';
      case AppRole.coordinator:
        return 'coordinator';
    }
  }
}
