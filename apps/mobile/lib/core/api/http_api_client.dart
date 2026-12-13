import 'dart:async';
import 'dart:convert';

import 'package:api_contracts/api_contracts.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_repository.dart';

/// Dio-based implementation of [ApiRepository] that talks to the NETRA SIAGA
/// backend (backend, FastAPI). All requests go through this backend — never
/// directly to MAGMA.
///
/// Authentication: the backend requires `username`+`password` (register/login)
/// and returns JWT access/refresh tokens. This client auto-provisions a demo
/// account on first use so the voice-first app can attach without a manual
/// login screen, and stores the access token in SharedPreferences (secure
/// storage is a follow-up; see MOBILE_DEPENDENCIES.md).
class HttpApiClient implements ApiRepository {
  HttpApiClient(this.baseUrl, {Dio? dio})
      : _dio = dio ?? Dio(BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          )) {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _loadAccessToken();
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (e, handler) async {
        if (e.response?.statusCode == 401) {
          final refreshed = await _tryRefresh();
          if (refreshed) {
            final token = await _loadAccessToken();
            e.requestOptions.headers['Authorization'] = 'Bearer $token';
            try {
              final res = await _dio.fetch(e.requestOptions);
              return handler.resolve(res);
            } on DioException catch (retryErr) {
              return handler.next(retryErr);
            }
          }
        }
        handler.next(e);
      },
    ));
  }

  final String baseUrl;
  final Dio _dio;

  static const _tokenKey = 'netra.access_token';
  static const _refreshKey = 'netra.refresh_token';
  static const _userKey = 'netra.user_json';

  // ---- token storage ---------------------------------------------------
  Future<String?> _loadAccessToken() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_tokenKey);
  }

  Future<String?> _loadRefreshToken() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_refreshKey);
  }

  Future<void> _storeTokens(String access, String refresh, String userJson) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_tokenKey, access);
    await p.setString(_refreshKey, refresh);
    await p.setString(_userKey, userJson);
  }

  Future<void> _clearTokens() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_tokenKey);
    await p.remove(_refreshKey);
    await p.remove(_userKey);
  }

  Future<bool> _tryRefresh() async {
    final refresh = await _loadRefreshToken();
    if (refresh == null) return false;
    try {
      final res = await _dio.post(
        '/auth/refresh',
        data: {'refresh_token': refresh},
      );
      final data = res.data as Map<String, dynamic>;
      await _storeTokens(
        data['access_token'] as String,
        data['refresh_token'] as String,
        data['user'] != null ? jsonEncode(data['user']) : '',
      );
      return true;
    } catch (_) {
      await _clearTokens();
      return false;
    }
  }

  // ---- helpers ----------------------------------------------------------
  Map<String, dynamic> _body(Response res) => res.data as Map<String, dynamic>;

  Never _throwDio(DioException e) {
    if (e.response != null) {
      final body = e.response!.data;
      if (body is Map && body['error'] is Map) {
        final err = body['error'] as Map;
        throw ApiException(
          (err['code'] as String?) ?? 'HTTP_${e.response!.statusCode}',
          (err['message'] as String?) ?? 'Request failed',
          requestId: err['request_id'] as String?,
        );
      }
      throw ApiException('HTTP_${e.response!.statusCode}', 'Request failed');
    }
    throw ApiException('NETWORK', 'Tidak dapat terhubung ke server.');
  }

  Future<Response> _req(Future<Response> Function() fn) async {
    try {
      return await fn();
    } on DioException catch (e) {
      _throwDio(e);
    }
  }

  @override
  bool get isMock => false;

  // ---- auth / me -------------------------------------------------------
  @override
  Future<UserProfile?> getMe() async {
    try {
      final res = await _req(() => _dio.get('/me'));
      return _mapUser(_body(res));
    } on ApiException catch (e) {
      if (e.code == 'NETWORK') rethrow;
      return null;
    }
  }

  Future<void> ensureSession({AppRole role = AppRole.blindUser}) async {
    // Try existing token.
    final token = await _loadAccessToken();
    if (token != null && token.isNotEmpty) {
      try {
        await _req(() => _dio.get('/me'));
        return;
      } catch (_) {
        // fall through to login/register
      }
    }

    // Auto-provision a deterministic demo account.
    final username = role == AppRole.helper ? 'demo_helper' : 'demo_blind';
    const password = 'NetraDemo!2026#Secure';
    final displayName = 'Warga Siaga Demo';

    // Try login first.
    try {
      final res = await _dio.post('/auth/login', data: {
        'username': username,
        'password': password,
      });
      _storeFromTokenResponse(res.data as Map<String, dynamic>);
      return;
    } on DioException {
      // fall through to register
    }

    // Register (409 if exists handled by login above normally).
    final reg = await _req(() => _dio.post('/auth/register', data: {
          'username': username,
          'display_name': displayName,
          'password': password,
          'role': role == AppRole.helper ? 'helper' : 'blind_user',
        }));
    _storeFromTokenResponse(_body(reg));
  }

  void _storeFromTokenResponse(Map<String, dynamic> data) {
    final user = data['user'] is Map ? data['user'] as Map : <String, dynamic>{};
    _storeTokens(
      data['access_token'] as String,
      data['refresh_token'] as String,
      jsonEncode(user),
    );
  }

  @override
  Future<UserProfile> setRole(AppRole role) async {
    await ensureSession(role: role);
    final me = await getMe();
    if (me != null) return me;
    // Fallback profile if /me failed to map.
    return UserProfile(
      id: 'local',
      displayName: 'Pengguna',
      role: role,
    );
  }

  UserProfile _mapUser(Map<String, dynamic> json) {
    final roles = (json['roles'] as List<dynamic>? ?? const <dynamic>[])
        .cast<String>();
    AppRole role = AppRole.blindUser;
    if (roles.contains('helper')) {
      role = AppRole.helper;
    } else if (roles.contains('coordinator')) {
      role = AppRole.coordinator;
    }
    return UserProfile(
      id: (json['id'] as String?) ?? (json['user_id'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? (json['username'] as String?) ?? '',
      role: role,
      communityId: json['community_id'] as String?,
      email: json['username'] as String?,
    );
  }

  // ---- accessibility ----------------------------------------------------
  @override
  Future<AccessibilityProfile> getAccessibility() async {
    final res = await _req(() => _dio.get('/me/accessibility'));
    return _mapAccessibility(_body(res));
  }

  AccessibilityProfile _mapAccessibility(Map<String, dynamic> j) {
    final policy = (j['location_sharing_policy'] as String?) ?? 'sos_assigned_helper_only';
    return AccessibilityProfile(
      ttsRate: (j['audio_rate'] as num?)?.toDouble() ?? 1.0,
      ttsEnabled: true,
      hapticEnabled: (j['haptic_enabled'] as bool?) ?? true,
      usesWhiteCane: (j['assistive_devices'] as List?)?.contains('white_cane') ?? false,
      consentSharePreciseLocationOnSos: policy != 'never_auto_share',
      consentNotifyTrustedContacts: true,
    );
  }

  @override
  Future<void> putAccessibility(AccessibilityProfile profile) async {
    await _req(() => _dio.put('/me/accessibility', data: {
          'audio_rate': profile.ttsRate,
          'haptic_enabled': profile.hapticEnabled,
          'preferred_communication': 'audio_and_haptic',
          'location_sharing_policy': profile.consentSharePreciseLocationOnSos
              ? 'sos_assigned_helper_only'
              : 'never_auto_share',
        }));
  }

  // ---- trusted contacts --------------------------------------------------
  @override
  Future<List<TrustedContact>> getTrustedContacts() async {
    final res = await _req(() => _dio.get('/me/trusted-contacts'));
    final list = (res.data as List?) ?? const [];
    return list
        .map((e) => _mapTrustedContact(e as Map<String, dynamic>))
        .toList();
  }

  TrustedContact _mapTrustedContact(Map<String, dynamic> j) {
    return TrustedContact(
      id: (j['id'] as String?) ?? '',
      name: (j['contact_name'] as String?) ?? '',
      relationship: (j['relationship_label'] as String?) ?? 'Kontak',
      phone: (j['contact_channel'] as String?)?.startsWith('tel:') == true
          ? (j['contact_channel'] as String).substring(4)
          : j['contact_channel'] as String?,
      notifyOnSos: (j['notify_on_sos'] as bool?) ?? true,
    );
  }

  @override
  Future<TrustedContact> addTrustedContact({
    required String name,
    required String relationship,
    String? phone,
  }) async {
    final res = await _req(() => _dio.post('/me/trusted-contacts', data: {
          'contact_name': name,
          'relationship_label': relationship,
          'contact_channel': phone != null && phone.isNotEmpty ? 'tel:$phone' : '',
          'notify_on_sos': true,
        }));
    return _mapTrustedContact(_body(res));
  }

  @override
  Future<void> deleteTrustedContact(String id) async {
    await _req(() => _dio.delete('/me/trusted-contacts/$id'));
  }

  // ---- community / helper ------------------------------------------------
  @override
  Future<Community?> getMyCommunity() async {
    try {
      final res = await _req(() => _dio.get('/communities/me'));
      final j = _body(res);
      return Community(
        id: j['community_id'] as String? ?? '',
        name: j['community_name'] as String? ?? 'Komunitas',
        locality: j['city_name'] as String?,
      );
    } on ApiException {
      return null;
    }
  }

  @override
  Future<Community> joinCommunity(String code) async {
    final res = await _req(() => _dio.post('/communities/join', data: {
          'invite_code': code,
          'member_role': 'blind_user',
        }));
    final j = _body(res);
    return Community(
      id: j['community_id'] as String? ?? '',
      name: j['community_name'] as String? ?? 'Komunitas',
      locality: j['city_name'] as String?,
    );
  }

  @override
  Future<HelperProfile?> getHelperProfile() async {
    // Backend exposes no GET /helpers/profile. Try a defensive create; if it
    // fails (profile already exists / validation), fall back to the stored
    // user so the UI can still toggle availability.
    try {
      final res = await _req(() => _dio.post('/helpers/profile', data: {
            'skills': ['sighted_guidance'],
          }));
      return _mapHelperProfile(_body(res));
    } catch (_) {
      final p = await SharedPreferences.getInstance();
      final userJson = p.getString(_userKey);
      if (userJson != null && userJson.isNotEmpty) {
        final u = _mapUser(jsonDecode(userJson) as Map<String, dynamic>);
        return HelperProfile(
          userId: u.id,
          displayName: u.displayName,
          verificationState: 'pending_verification',
        );
      }
      return null;
    }
  }

  HelperProfile _mapHelperProfile(Map<String, dynamic> j) {
    return HelperProfile(
      userId: (j['user_id'] as String?) ?? '',
      displayName: j['display_name'] as String?,
      skills: (j['skills'] as List?)?.cast<String>() ?? const [],
      available: (j['availability'] as String?) == 'available',
      serviceRadiusM: (j['service_radius_m'] as num?)?.toInt() ?? 2000,
      verificationState: (j['verification_status'] as String?) ?? 'pending_verification',
      lastAvailabilityUpdatedAt: j['last_available_at'] != null
          ? DateTime.tryParse(j['last_available_at'] as String)
          : null,
    );
  }

  @override
  Future<HelperProfile> saveHelperProfile(HelperProfile profile) async {
    final res = await _req(() => _dio.post('/helpers/profile', data: {
          'skills': profile.skills,
          'service_radius_m': profile.serviceRadiusM,
        }));
    return _mapHelperProfile(_body(res));
  }

  @override
  Future<HelperProfile> setAvailability(bool available) async {
    final res = await _req(() => _dio.patch('/helpers/availability', data: {
          'availability': available ? 'available' : 'unavailable',
        }));
    return _mapHelperProfile(_body(res));
  }

  @override
  Future<List<EmergencyRequest>> getHelperRequests() async {
    final res = await _req(() => _dio.get('/helpers/requests'));
    final list = (res.data as List?) ?? const [];
    return list
        .map((e) => _mapInboxItem(e as Map<String, dynamic>))
        .toList();
  }

  EmergencyRequest _mapInboxItem(Map<String, dynamic> j) {
    return EmergencyRequest(
      id: j['request_id'] as String? ?? '',
      state: _mapSosState((j['state'] as String?) ?? 'created'),
      createdAt: _parseDate(j['created_at']),
      assistanceTags: (j['assistance_tags'] as List?)?.cast<String>() ?? const [],
      locationArea: j['coarse_area_label'] as String?,
      isSimulated: false,
    );
  }

  EmergencyRequest _mapSosResponse(Map<String, dynamic> j) {
    final state = _mapSosState((j['state'] as String?) ?? 'created');
    final preciseVisible = (j['precise_location_visible'] as bool?) ?? false;
    return EmergencyRequest(
      id: j['id'] as String? ?? '',
      state: state,
      createdAt: _parseDate(j['created_at']),
      assistanceTags: (j['assistance_tags'] as List?)?.cast<String>() ?? const [],
      locationArea: j['coarse_area_label'] as String?,
      preciseLocation: preciseVisible && j['latitude'] != null
          ? PreciseLocation(
              latitude: (j['latitude'] as num).toDouble(),
              longitude: (j['longitude'] as num).toDouble(),
              accuracyM: (j['location_accuracy_m'] as num?)?.toDouble(),
            )
          : null,
      helperName: (j['active_assignment'] as Map?)?['helper_display_name'] as String?,
      helperId: (j['active_assignment'] as Map?)?['helper_user_id'] as String?,
      isSimulated: false,
    );
  }

  EmergencyState _mapSosState(String s) {
    switch (s) {
      case 'created':
      case 'queued':
      case 'notified':
        return EmergencyState.open;
      case 'accepted':
        return EmergencyState.accepted;
      case 'en_route':
        return EmergencyState.enRoute;
      case 'arrived':
        return EmergencyState.arrived;
      case 'assistance_confirmed':
      case 'completed':
        return EmergencyState.completed;
      case 'cancelled':
        return EmergencyState.cancelled;
      case 'expired':
        return EmergencyState.expired;
      case 'failed_to_send':
        return EmergencyState.failed;
      case 'escalated':
      case 'reassigned':
        return EmergencyState.escalated;
      default:
        return EmergencyState.open;
    }
  }

  DateTime _parseDate(String? s) => DateTime.tryParse(s ?? '') ?? DateTime.now();

  // ---- SOS ----------------------------------------------------------------
  @override
  Future<EmergencyRequest> submitSos(SosPayload payload) async {
    final res = await _req(() => _dio.post('/sos', data: {
          'latitude': payload.latitude,
          'longitude': payload.longitude,
          'location_accuracy_m': payload.locationAccuracyM,
          'location_source': payload.locationSource,
          'assistance_tags': payload.assistanceTags,
          'idempotency_key': payload.idempotencyKey,
          'consent': {
            'share_precise_location_with_assigned_helpers':
                payload.consentSharePreciseLocationWithAssignedHelpers,
            'notify_trusted_contacts': payload.consentNotifyTrustedContacts,
          },
        }));
    return _mapSosResponse(_body(res));
  }

  @override
  Future<EmergencyRequest> getSos(String id) async {
    final res = await _req(() => _dio.get('/sos/$id'));
    return _mapSosResponse(_body(res));
  }

  Future<EmergencyRequest> _sosAction(String id, String action) async {
    await _req(() => _dio.post('/sos/$id/$action'));
    return getSos(id);
  }

  @override
  Future<EmergencyRequest> cancelSos(String id) => _sosAction(id, 'cancel');

  @override
  Future<EmergencyRequest> escalateSos(String id) => _sosAction(id, 'escalate');

  @override
  Future<EmergencyRequest> confirmAssistance(String id) =>
      _sosAction(id, 'confirm-assistance');

  // ---- helper actions ------------------------------------------------------
  Future<EmergencyRequest> _helperAction(String id, String action) async {
    await _req(() => _dio.post('/helpers/requests/$id/$action'));
    return getSos(id);
  }

  @override
  Future<EmergencyRequest> acceptRequest(String id) => _helperAction(id, 'accept');

  @override
  Future<EmergencyRequest> declineRequest(String id) => _helperAction(id, 'decline');

  @override
  Future<EmergencyRequest> enRoute(String id) => _helperAction(id, 'en-route');

  @override
  Future<EmergencyRequest> arrived(String id) => _helperAction(id, 'arrived');

  @override
  Future<EmergencyRequest> completeRequest(String id) => _helperAction(id, 'complete');

  // ---- training / routes -----------------------------------------------------
  @override
  Future<List<TrainingModule>> getTrainingModules() async {
    final res = await _req(() => _dio.get('/training/modules'));
    final list = (res.data as List?) ?? const [];
    return list.map((e) => _mapTrainingModule(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<TrainingModule> getTrainingModule(String id) async {
    final res = await _req(() => _dio.get('/training/modules/$id'));
    return _mapTrainingModule(_body(res));
  }

  TrainingModule _mapTrainingModule(Map<String, dynamic> j) {
    final lesson = (j['lesson_json'] as Map? ?? {}).cast<String, dynamic>();
    final rawSteps = (lesson['steps'] as List? ?? const []).cast<Map<String, dynamic>>();
    final steps = rawSteps.asMap().entries.map((e) {
      final s = e.value;
      return TrainingStep(
        order: (s['order'] as num?)?.toInt() ?? e.key + 1,
        instruction: (s['instruction'] as String?) ?? '',
        expectedAction: s['expected_action'] as String?,
        supervisionNote: s['supervision_note'] as String?,
      );
    }).toList();
    return TrainingModule(
      id: j['id'] as String? ?? '',
      title: j['title'] as String? ?? '',
      objective: (lesson['objective'] as String?) ?? (j['description'] as String?) ?? '',
      hazardContext: j['hazard_context'] as String?,
      steps: steps,
      source: j['reviewer'] != null ? 'Direview oleh ${j['reviewer']}' : null,
      reviewer: j['reviewer'] as String?,
      version: j['version'] as String? ?? '1',
    );
  }

  @override
  Future<List<RouteRehearsal>> getRouteRehearsals() async {
    final res = await _req(() => _dio.get('/routes/rehearsals'));
    final list = (res.data as List?) ?? const [];
    return list.map((e) => _mapRoute(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<RouteRehearsal> getRouteRehearsal(String id) async {
    final res = await _req(() => _dio.get('/routes/rehearsals/$id'));
    return _mapRoute(_body(res));
  }

  RouteRehearsal _mapRoute(Map<String, dynamic> j) {
    final landmarks = (j['landmarks'] as List? ?? const []).cast<Map<String, dynamic>>();
    return RouteRehearsal(
      id: j['id'] as String? ?? '',
      title: j['title'] as String? ?? '',
      status: (j['is_expired'] as bool?) == true
          ? 'expired'
          : (j['validation_status'] as String?) ?? 'validated',
      validatedAt: _tryDate(j['validated_at']),
      validUntil: _tryDate(j['valid_until']),
      reviewer: j['reviewer_name'] as String?,
      accessNotes: j['access_notes'] as String?,
      startLabel: j['start_description'] as String?,
      destinationLabel: j['end_description'] as String?,
      landmarks: landmarks.map((l) => Landmark(
            order: (l['sequence'] as num?)?.toInt() ?? 1,
            name: l['landmark_text'] as String? ?? '',
            cueAudio: l['audio_cue'] as String? ?? '',
            accessNotes: l['access_notes'] as String?,
            latitude: (l['latitude'] as num?)?.toDouble(),
            longitude: (l['longitude'] as num?)?.toDouble(),
          )).toList(),
    );
  }

  DateTime? _tryDate(String? s) => DateTime.tryParse(s ?? '');

  // ---- realtime --------------------------------------------------------------
  @override
  Stream<RealtimeEvent> realtimeEvents() {
    // WebSocket integration is a follow-up; the UI refreshes via GET status.
    return const Stream.empty();
  }

  Future<void> dispose() async {
    _dio.close();
  }
}
