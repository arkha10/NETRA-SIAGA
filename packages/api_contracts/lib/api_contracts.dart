/// Shared API contracts for NETRA SIAGA.
///
/// These DTOs and enums are the mobile<->backend contract. They are kept
/// pure-Dart so both the Flutter app (Agent 1) and the FastAPI backend
/// (Agent 2) can consume them without pulling in UI dependencies.
library;

export 'src/models/accessibility_profile.dart';
export 'src/models/community.dart';
export 'src/models/helper_profile.dart';
export 'src/models/magma_snapshot.dart';
export 'src/models/user_profile.dart';
export 'src/models/trusted_contact.dart';
export 'src/models/emergency_request.dart';
export 'src/models/training.dart';
export 'src/models/route_rehearsal.dart';
export 'src/models/timeline_event.dart';
export 'src/models/app_role.dart';
export 'src/models/emergency_state.dart';
