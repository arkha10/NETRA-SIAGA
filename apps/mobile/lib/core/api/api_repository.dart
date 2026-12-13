import 'package:api_contracts/api_contracts.dart';

/// Exception thrown for any API-level failure. `code` matches the backend
/// error contract `{ error: { code, message, request_id } }`.
class ApiException implements Exception {
  ApiException(this.code, this.message, {this.requestId});

  final String code;
  final String message;
  final String? requestId;

  @override
  String toString() => 'ApiException($code): $message';
}

/// Payload to create an SOS (mirrors PRD §13.3).
class SosPayload {
  const SosPayload({
    required this.latitude,
    required this.longitude,
    this.locationAccuracyM,
    this.locationSource = 'gps_current',
    this.assistanceTags = const <String>[],
    this.consentSharePreciseLocationWithAssignedHelpers = true,
    this.consentNotifyTrustedContacts = true,
    required this.idempotencyKey,
  });

  final double latitude;
  final double longitude;
  final double? locationAccuracyM;
  final String locationSource;
  final List<String> assistanceTags;
  final bool consentSharePreciseLocationWithAssignedHelpers;
  final bool consentNotifyTrustedContacts;
  final String idempotencyKey;
}

/// Realtime push event (mirrors WebSocket `/api/v1/ws`).
class RealtimeEvent {
  const RealtimeEvent({
    required this.eventType,
    required this.resourceId,
    required this.occurredAt,
    this.payload = const {},
  });

  final String eventType;
  final String resourceId;
  final DateTime occurredAt;
  final Map<String, dynamic> payload;
}

/// The full contract the mobile UI consumes. In mock mode this is backed by
/// `MockApiClient`; otherwise by the NETRA SIAGA backend (Agent 2).
/// The mobile app never talks to MAGMA directly.
abstract class ApiRepository {
  bool get isMock;

  // --- auth / me -------------------------------------------------------
  Future<UserProfile?> getMe();
  Future<UserProfile> setRole(AppRole role);

  // --- accessibility ---------------------------------------------------
  Future<AccessibilityProfile> getAccessibility();
  Future<void> putAccessibility(AccessibilityProfile profile);

  // --- trusted contacts -------------------------------------------------
  Future<List<TrustedContact>> getTrustedContacts();
  Future<TrustedContact> addTrustedContact({
    required String name,
    required String relationship,
    String? phone,
  });
  Future<void> deleteTrustedContact(String id);

  // --- community / helper ----------------------------------------------
  Future<Community?> getMyCommunity();
  Future<Community> joinCommunity(String code);
  Future<HelperProfile?> getHelperProfile();
  Future<HelperProfile> saveHelperProfile(HelperProfile profile);
  Future<HelperProfile> setAvailability(bool available);
  Future<List<EmergencyRequest>> getHelperRequests();
  Future<EmergencyRequest> acceptRequest(String id);
  Future<EmergencyRequest> declineRequest(String id);
  Future<EmergencyRequest> enRoute(String id);
  Future<EmergencyRequest> arrived(String id);
  Future<EmergencyRequest> completeRequest(String id);

  // --- SOS --------------------------------------------------------------
  Future<EmergencyRequest> submitSos(SosPayload payload);
  Future<EmergencyRequest> getSos(String id);
  Future<EmergencyRequest> cancelSos(String id);
  Future<EmergencyRequest> escalateSos(String id);
  Future<EmergencyRequest> confirmAssistance(String id);

  // --- training / routes -------------------------------------------------
  Future<List<TrainingModule>> getTrainingModules();
  Future<TrainingModule> getTrainingModule(String id);
  Future<List<RouteRehearsal>> getRouteRehearsals();
  Future<RouteRehearsal> getRouteRehearsal(String id);

  // --- realtime ----------------------------------------------------------
  Stream<RealtimeEvent> realtimeEvents();
}
