import 'dart:async';

import 'package:api_contracts/api_contracts.dart';

import 'api_repository.dart';

/// In-memory, seeded implementation of [ApiRepository] used when no backend
/// URL is configured. All data is synthetic and labelled SIMULASI.
///
/// This lets the whole blind/helper/coordinator flow be exercised and tested
/// before Agent 2's backend is ready.
class MockApiClient implements ApiRepository {
  MockApiClient() {
    _seed();
  }

  final _events = StreamController<RealtimeEvent>.broadcast();

  // ---- session state ----------------------------------------------------
  UserProfile _me = UserProfile(
    id: 'u_blind',
    displayName: 'Warga Siaga',
    role: AppRole.blindUser,
    communityId: 'c_1',
    phone: '+62 812 0000 0001',
  );

  AccessibilityProfile _accessibility = const AccessibilityProfile();
  final _trustedContacts = <TrustedContact>[
    const TrustedContact(
      id: 'tc_1',
      name: 'Ibu Siti',
      relationship: 'Keluarga',
      phone: '+62 812 0000 0002',
    ),
    const TrustedContact(
      id: 'tc_2',
      name: 'Pak Bambang',
      relationship: 'Tetangga',
      phone: '+62 812 0000 0003',
    ),
  ];

  final _helpers = <HelperProfile>[
    HelperProfile(
      userId: 'h_1',
      displayName: 'Rina (Simulasi)',
      skills: const ['sighted_guidance', 'walking_assistance'],
      transportModes: const ['jalan_kaki'],
      available: true,
      serviceRadiusM: 3000,
      verificationState: 'verified',
    ),
    HelperProfile(
      userId: 'h_2',
      displayName: 'Andi (Simulasi)',
      skills: const ['walking_assistance'],
      transportModes: const ['sepeda_motor'],
      available: false,
      serviceRadiusM: 5000,
      verificationState: 'verified',
    ),
    HelperProfile(
      userId: 'h_3',
      displayName: 'Budi (Simulasi)',
      skills: const ['sighted_guidance'],
      available: false,
      verificationState: 'pending_verification',
    ),
  ];

  final _requests = <String, EmergencyRequest>{};
  final _idempotency = <String, String>{};

  static const _community = Community(
    id: 'c_1',
    name: 'Komunitas Magelang (Simulasi)',
    locality: 'Magelang, Jawa Tengah',
    inviteCode: 'NETRA-DEMO',
  );

  static final _lessons = <TrainingModule>[
    TrainingModule(
      id: 'm_1',
      title: 'Mengenali Landmark Audio',
      objective: 'Mengenali tiga landmark audio di sekitar titik kumpul.',
      hazardContext: 'Umum',
      prerequisites: const ['Tidak ada'],
      estimatedMinutes: 10,
      supervisionLabel: 'Latihan indoor / demonstrasi',
      source: 'Materi latihan NETRA SIAGA (Simulasi)',
      reviewer: 'Instruktur O&M (Draf)',
      steps: const [
        TrainingStep(
          order: 1,
          instruction: 'Dengarkan dan ingat suara pintu utama.',
          expectedAction: 'Ulangi nama landmark',
        ),
        TrainingStep(
          order: 2,
          instruction: 'Dengarkan suara air mengalir di keran dekat tangga.',
          expectedAction: 'Tunjuk arah sumber suara',
        ),
        TrainingStep(
          order: 3,
          instruction: 'Dengarkan suara bel masuk dari arah seberang.',
          expectedAction: 'Sebutkan urutan dari pintu utama',
        ),
      ],
    ),
    TrainingModule(
      id: 'm_2',
      title: 'Tindakan Perlindungan Saat Gempa',
      objective: 'Mempraktikkan tindakan dasar saat gempa sesuai SOP yang disetujui.',
      hazardContext: 'Gempa Bumi',
      prerequisites: const ['Area aman yang disetujui instruktur'],
      estimatedMinutes: 15,
      supervisionLabel: 'Latihan terawasi',
      source: 'SOP resmi yang ditinjau (Simulasi)',
      reviewer: 'Instruktur O&M',
      steps: const [
        TrainingStep(
          order: 1,
          instruction: 'Berhenti, turun, dan lindungi kepala.',
          expectedAction: 'Ambil posisi terlindungi',
        ),
        TrainingStep(
          order: 2,
          instruction: 'Tunggu sampai getaran berhenti.',
          expectedAction: 'Tetap tenang dan diam',
        ),
      ],
    ),
    TrainingModule(
      id: 'm_3',
      title: 'Meminta Bantuan dengan Jelas',
      objective: 'Mempraktikkan permintaan bantuan dan menjelaskan kebutuhan.',
      hazardContext: 'Umum',
      estimatedMinutes: 8,
      supervisionLabel: 'Role play',
      source: 'Materi latihan NETRA SIAGA (Simulasi)',
      reviewer: 'Instruktur O&M',
      steps: const [
        TrainingStep(
          order: 1,
          instruction: 'Sebutkan bahwa Anda membutuhkan bantuan.',
          expectedAction: 'Kalimat permintaan bantuan',
        ),
        TrainingStep(
          order: 2,
          instruction: 'Jelaskan kebutuhan bantuan Anda.',
          expectedAction: 'Sebutkan kebutuhan spesifik',
        ),
      ],
    ),
  ];

  static final _routes = <RouteRehearsal>[
    RouteRehearsal(
      id: 'r_1',
      title: 'Rute Rumah ke Titik Kumpul RW 05 (Simulasi)',
      status: 'validated',
      validatedAt: DateTime(2026, 12, 10),
      validUntil: DateTime(2027, 3, 10),
      reviewer: 'Koordinator RW (Simulasi)',
      startLabel: 'Pintu rumah',
      destinationLabel: 'Titik kumpul RW 05',
      accessNotes: 'Rute telah disurvei; perbaiki pos trotoar sebelum lampu jalan.',
      landmarks: const [
        Landmark(
          order: 1,
          name: 'Pintu rumah',
          cueAudio: 'Mulai dari pintu rumah menghadap ke jalan.',
        ),
        Landmark(
          order: 2,
          name: 'Pohon beringin',
          cueAudio: 'Setelah 20 langkah, belok kiri di pohon beringin.',
        ),
        Landmark(
          order: 3,
          name: 'Lampu jalan pertama',
          cueAudio: 'Lanjut lurus sampai melewati lampu jalan pertama.',
        ),
        Landmark(
          order: 4,
          name: 'Titik kumpul RW 05',
          cueAudio: 'Titik kumpul berada tepat setelah pos ronda.',
        ),
      ],
    ),
    RouteRehearsal(
      id: 'r_2',
      title: 'Rute Rumah ke Balai Desa (Simulasi)',
      status: 'validated',
      validatedAt: DateTime(2026, 11, 1),
      validUntil: DateTime(2026, 11, 30), // expired to demonstrate freshness badge
      reviewer: 'Instruktur O&M (Simulasi)',
      landmarks: const [
        Landmark(
          order: 1,
          name: 'Pintu rumah',
          cueAudio: 'Mulai dari pintu rumah.',
        ),
        Landmark(
          order: 2,
          name: 'Jembatan kecil',
          cueAudio: 'Seberangi jembatan kecil lalu belok kanan.',
        ),
      ],
    ),
  ];

  void _seed() {
    final req = EmergencyRequest(
      id: 'sos_demo',
      state: EmergencyState.open,
      createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
      assistanceTags: const ['walking_assistance'],
      locationArea: 'Kelurahan Gunung, Magelang (Simulasi)',
      timeline: [
        TimelineEvent(
          eventType: 'sos.created',
          occurredAt: DateTime.now().subtract(const Duration(minutes: 12)),
        ),
      ],
    );
    _requests[req.id] = req;
  }

  @override
  bool get isMock => true;

  @override
  Future<UserProfile?> getMe() async {
    await _delay();
    return _me;
  }

  @override
  Future<UserProfile> setRole(AppRole role) async {
    await _delay();
    _me = UserProfile(
      id: _me.id,
      displayName: _me.displayName,
      role: role,
      communityId: _me.communityId,
      helperVerified: role == AppRole.helper,
      phone: _me.phone,
    );
    return _me;
  }

  @override
  Future<AccessibilityProfile> getAccessibility() async {
    await _delay();
    return _accessibility;
  }

  @override
  Future<void> putAccessibility(AccessibilityProfile profile) async {
    await _delay();
    _accessibility = profile;
  }

  @override
  Future<List<TrustedContact>> getTrustedContacts() async {
    await _delay();
    return List.of(_trustedContacts);
  }

  @override
  Future<TrustedContact> addTrustedContact({
    required String name,
    required String relationship,
    String? phone,
  }) async {
    await _delay();
    final c = TrustedContact(
      id: 'tc_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      relationship: relationship,
      phone: phone,
    );
    _trustedContacts.add(c);
    return c;
  }

  @override
  Future<void> deleteTrustedContact(String id) async {
    await _delay();
    _trustedContacts.removeWhere((c) => c.id == id);
  }

  @override
  Future<Community?> getMyCommunity() async {
    await _delay();
    return _community;
  }

  @override
  Future<Community> joinCommunity(String code) async {
    await _delay();
    if (code.trim().toUpperCase() != _community.inviteCode) {
      throw ApiException('invalid_invite', 'Kode komunitas tidak dikenal.');
    }
    return _community;
  }

  @override
  Future<HelperProfile?> getHelperProfile() async {
    await _delay();
    final idx = _helpers.indexWhere((h) => h.userId == _me.id);
    if (idx == -1 && _me.role == AppRole.helper) {
      // The user is a helper in this session — attach their own profile.
      final h = HelperProfile(
        userId: _me.id,
        displayName: _me.displayName,
        available: true,
        verificationState: 'verified',
      );
      _helpers.add(h);
      return h;
    }
    if (idx == -1) return null;
    return _helpers[idx];
  }

  @override
  Future<HelperProfile> saveHelperProfile(HelperProfile profile) async {
    await _delay();
    final idx = _helpers.indexWhere((h) => h.userId == profile.userId);
    if (idx == -1) {
      _helpers.add(profile);
    } else {
      _helpers[idx] = profile;
    }
    return profile;
  }

  @override
  Future<HelperProfile> setAvailability(bool available) async {
    await _delay();
    final profile = await getHelperProfile();
    if (profile == null) {
      throw ApiException('not_a_helper', 'Profil penolong belum dibuat.');
    }
    final updated = profile.copyWith(
      available: available,
      lastAvailabilityUpdatedAt: DateTime.now(),
    );
    return saveHelperProfile(updated);
  }

  @override
  Future<List<EmergencyRequest>> getHelperRequests() async {
    await _delay();
    return _requests.values
        .where((r) => r.state == EmergencyState.open ||
            r.state == EmergencyState.accepted ||
            r.state == EmergencyState.enRoute ||
            r.state == EmergencyState.arrived)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  EmergencyRequest _evolve(String id, EmergencyState next, String eventType,
      {String? helperName, String? note, EmergencyState? conflictCheck}) {
    final cur = _requests[id]!;
    if (conflictCheck != null && cur.state != conflictCheck) {
      throw ApiException('state_conflict',
          'Status permintaan sudah berubah di server. Muat ulang.');
    }
    final now = DateTime.now();
    final updated = EmergencyRequest(
      id: cur.id,
      state: next,
      createdAt: cur.createdAt,
      assistanceTags: cur.assistanceTags,
      locationArea: cur.locationArea,
      preciseLocation: cur.preciseLocation,
      helperName: helperName ?? cur.helperName,
      helperId: helperName != null ? 'h_1' : cur.helperId,
      timeline: [
        ...cur.timeline,
        TimelineEvent(
          eventType: eventType,
          occurredAt: now,
          actorName: helperName,
          note: note,
        ),
      ],
      isSimulated: true,
    );
    _requests[id] = updated;
    if (!_events.isClosed) {
      _events.add(RealtimeEvent(
        eventType: eventType,
        resourceId: id,
        occurredAt: now,
        payload: {'state': next.toWire()},
      ));
    }
    return updated;
  }

  @override
  Future<EmergencyRequest> acceptRequest(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.accepted, 'sos.accepted',
        helperName: 'Rina (Simulasi)',
        conflictCheck: EmergencyState.open);
  }

  @override
  Future<EmergencyRequest> declineRequest(String id) async {
    await _delay();
    final cur = _requests[id]!;
    if (cur.state == EmergencyState.open) {
      throw ApiException('already_open',
          'Permintaan masih terbuka. Untuk demo, biarkan menunggu penolong lain.');
    }
    return cur;
  }

  @override
  Future<EmergencyRequest> enRoute(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.enRoute, 'sos.en_route',
        conflictCheck: EmergencyState.accepted);
  }

  @override
  Future<EmergencyRequest> arrived(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.arrived, 'sos.arrived',
        conflictCheck: EmergencyState.enRoute);
  }

  @override
  Future<EmergencyRequest> completeRequest(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.completed, 'sos.completed',
        conflictCheck: EmergencyState.arrived);
  }

  @override
  Future<EmergencyRequest> submitSos(SosPayload payload) async {
    await _delay();
    if (_idempotency.containsKey(payload.idempotencyKey)) {
      final id = _idempotency[payload.idempotencyKey]!;
      return _requests[id]!;
    }
    final id = 'sos_${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now();
    final req = EmergencyRequest(
      id: id,
      state: EmergencyState.open,
      createdAt: now,
      assistanceTags: payload.assistanceTags,
      locationArea: 'Kelurahan Gunung, Magelang (Simulasi)',
      preciseLocation: PreciseLocation(
        latitude: payload.latitude,
        longitude: payload.longitude,
        accuracyM: payload.locationAccuracyM,
        label: 'Lokasi saat ini (Simulasi)',
      ),
      timeline: [
        TimelineEvent(eventType: 'sos.created', occurredAt: now),
      ],
      isSimulated: true,
    );
    _requests[id] = req;
    _idempotency[payload.idempotencyKey] = id;
    if (!_events.isClosed) {
      _events.add(RealtimeEvent(
        eventType: 'sos.created',
        resourceId: id,
        occurredAt: now,
      ));
    }
    return req;
  }

  @override
  Future<EmergencyRequest> getSos(String id) async {
    await _delay();
    final r = _requests[id];
    if (r == null) throw ApiException('not_found', 'Permintaan tidak ditemukan.');
    return r;
  }

  @override
  Future<EmergencyRequest> cancelSos(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.cancelled, 'sos.cancelled',
        conflictCheck: EmergencyState.open);
  }

  @override
  Future<EmergencyRequest> escalateSos(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.escalated, 'sos.escalated');
  }

  @override
  Future<EmergencyRequest> confirmAssistance(String id) async {
    await _delay();
    return _evolve(id, EmergencyState.completed, 'sos.completed',
        conflictCheck: EmergencyState.arrived);
  }

  @override
  Future<List<TrainingModule>> getTrainingModules() async {
    await _delay();
    return List.of(_lessons);
  }

  @override
  Future<TrainingModule> getTrainingModule(String id) async {
    await _delay();
    return _lessons.firstWhere((m) => m.id == id);
  }

  @override
  Future<List<RouteRehearsal>> getRouteRehearsals() async {
    await _delay();
    return List.of(_routes);
  }

  @override
  Future<RouteRehearsal> getRouteRehearsal(String id) async {
    await _delay();
    return _routes.firstWhere((r) => r.id == id);
  }

  @override
  Stream<RealtimeEvent> realtimeEvents() => _events.stream;

  Future<void> _delay() =>
      Future<void>.delayed(const Duration(milliseconds: 350));

  void dispose() {
    _events.close();
  }
}
