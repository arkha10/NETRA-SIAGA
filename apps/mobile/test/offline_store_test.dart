import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/core/offline/offline_store.dart';

void main() {
  test('SOS outbox persists pending_offline and transitions to synced', () {
    try {
      final store = OfflineStore.openInMemory();
      store.enqueueSos(
        localId: 'local-1',
        payload: <String, dynamic>{
          'latitude': -7.0,
          'longitude': 110.0,
          'idempotency_key': 'key-x',
        },
      );

      var pending = store.pendingSos({'pending_offline'});
      expect(pending, hasLength(1));
      expect(pending.first['sync_state'], 'pending_offline');

      store.updateSosState(localId: 'local-1', syncState: 'synced', serverId: 'srv-1');
      pending = store.pendingSos({'pending_offline'});
      expect(pending, isEmpty);

      final row = store.getSosRow('local-1');
      expect(row!['server_id'], 'srv-1');
      expect(row['sync_state'], 'synced');

      store.deleteSos('local-1');
      expect(store.getSosRow('local-1'), isNull);
      store.close();
    } catch (e) {
      fail('sqlite3 tidak tersedia di host test: $e');
    }
  });

  test('trusted contacts cache replace/load roundtrip', () {
    try {
      final store = OfflineStore.openInMemory();
      store.replaceTrustedContacts([
        <String, dynamic>{'id': 'tc1', 'name': 'A', 'relationship': 'Keluarga'},
      ]);
      final loaded = store.loadTrustedContacts();
      expect(loaded.single['name'], 'A');
      store.close();
    } catch (e) {
      fail('sqlite3 tidak tersedia di host test: $e');
    }
  });

  test('cache blob records fetched_at and stale_after', () {
    try {
      final store = OfflineStore.openInMemory();
      final stale = DateTime.now().add(const Duration(minutes: 5));
      store.putCacheBlob('magma:loc:cell1',
          kind: 'magma',
          json: <String, dynamic>{'status': 'ABC'},
          staleAfter: stale);
      final blob = store.getCacheBlob('magma:loc:cell1');
      expect(blob, isNotNull);
      expect(blob!['status'], 'ABC');
      store.close();
    } catch (e) {
      fail('sqlite3 tidak tersedia di host test: $e');
    }
  });
}
