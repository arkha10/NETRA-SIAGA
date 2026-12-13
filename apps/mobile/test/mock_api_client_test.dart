import 'package:api_contracts/api_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/core/api/api_repository.dart';
import 'package:netra_siaga_mobile/core/api/mock_api_client.dart';

void main() {
  MockApiClient api = MockApiClient();

  setUp(() {
    api = MockApiClient();
  });

  SosPayload sosPayload() => SosPayload(
        latitude: -7.5971,
        longitude: 110.2040,
        locationAccuracyM: 20,
        assistanceTags: const ['walking_assistance'],
        idempotencyKey: 'key-1',
      );

  test('submitSos creates an open request', () async {
    final req = await api.submitSos(sosPayload());
    expect(req.id, isNotEmpty);
    expect(req.state, EmergencyState.open);
    expect(req.isSimulated, isTrue);
    expect(req.locationArea, isNotEmpty);
  });

  test('idempotency returns the same request for duplicate submit', () async {
    final first = await api.submitSos(sosPayload());
    final second = await api.submitSos(sosPayload());
    expect(second.id, first.id);
  });

  test('helper accept -> en-route -> arrived -> completed state machine', () async {
    final req = await api.submitSos(sosPayload());
    await api.acceptRequest(req.id);
    var cur = await api.getSos(req.id);
    expect(cur.state, EmergencyState.accepted);
    expect(cur.helperName, isNotNull);

    await api.enRoute(req.id);
    cur = await api.getSos(req.id);
    expect(cur.state, EmergencyState.enRoute);

    await api.arrived(req.id);
    cur = await api.getSos(req.id);
    expect(cur.state, EmergencyState.arrived);

    await api.completeRequest(req.id);
    cur = await api.getSos(req.id);
    expect(cur.state, EmergencyState.completed);
    expect(cur.timeline, hasLength(5));
  });

  test('accept on an already-accepted request is a conflict', () async {
    final req = await api.submitSos(sosPayload());
    await api.acceptRequest(req.id);
    expect(() => api.acceptRequest(req.id), throwsA(isA<ApiException>()));
  });

  test('helper inbox lists open and in-progress requests', () async {
    final req = await api.submitSos(sosPayload());
    await api.acceptRequest(req.id);
    final inbox = await api.getHelperRequests();
    expect(inbox.any((r) => r.id == req.id), isTrue);
    expect(inbox.first.state, isNot(EmergencyState.cancelled));
  });

  test('setRole switches profile role', () async {
    final user = await api.setRole(AppRole.helper);
    expect(user.role, AppRole.helper);
    expect(user.helperVerified, isTrue);
  });

  test('trusted contacts CRUD', () async {
    final added = await api.addTrustedContact(
      name: 'Test',
      relationship: 'Keluarga',
      phone: '+62 8123',
    );
    expect(added.id, isNotEmpty);
    var list = await api.getTrustedContacts();
    expect(list.any((c) => c.id == added.id), isTrue);
    await api.deleteTrustedContact(added.id);
    list = await api.getTrustedContacts();
    expect(list.any((c) => c.id == added.id), isFalse);
  });

  test('realtime stream emits created event on SOS', () async {
    final events = <RealtimeEvent>[];
    final sub = api.realtimeEvents().listen(events.add);
    await api.submitSos(sosPayload());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.any((e) => e.eventType == 'sos.created'), isTrue);
    await sub.cancel();
  });
}
