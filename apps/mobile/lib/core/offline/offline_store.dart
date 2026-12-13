import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Local SQLite (offline) store — AGENT_1 §6.5 / §8.1.
///
/// Handles:
///  - minimal local settings / accessibility profile snapshot;
///  - cached trusted contacts (start);
///  - generic cache blobs (training material, MAGMA snapshots) with
///    `fetched_at` + `stale_after`;
///  - SOS outbox with explicit sync states, including `pending_offline`.
class OfflineStore {
  OfflineStore._(this._db);

  final Database _db;

  static Future<OfflineStore> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'netra_siaga.db');
    final db = sqlite3.open(path);
    _createSchema(db);
    return OfflineStore._(db);
  }

  /// Test-only in-memory store.
  static OfflineStore openInMemory() {
    final db = sqlite3.openInMemory();
    _createSchema(db);
    return OfflineStore._(db);
  }

  static void _createSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS trusted_contacts (
        id TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS cache_blobs (
        key TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        fetched_at INTEGER NOT NULL,
        stale_after INTEGER,
        kind TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sos_outbox (
        local_id TEXT PRIMARY KEY,
        server_id TEXT,
        created_at INTEGER NOT NULL,
        sync_state TEXT NOT NULL,
        payload TEXT NOT NULL,
        last_error TEXT
      );
      CREATE INDEX IF NOT EXISTS idx_outbox_state ON sos_outbox(sync_state);
    ''');
  }

  // ---------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------
  String? getSetting(String key) {
    final rs = _db.select(
        'SELECT value FROM settings WHERE key = ?', [key]);
    if (rs.isEmpty) return null;
    return rs.first['value'] as String;
  }

  void setSetting(String key, String value) {
    _db.execute(
      'INSERT OR REPLACE INTO settings(key, value) VALUES (?, ?)',
      [key, value],
    );
  }

  // ---------------------------------------------------------------------
  // Trusted contacts (offline cache)
  // ---------------------------------------------------------------------
  List<Map<String, dynamic>> loadTrustedContacts() {
    final rs = _db.select('SELECT json FROM trusted_contacts ORDER BY updated_at');
    return rs.map((r) => jsonDecode(r['json'] as String) as Map<String, dynamic>).toList();
  }

  void replaceTrustedContacts(List<Map<String, dynamic>> contacts) {
    _db.execute('DELETE FROM trusted_contacts');
    for (final c in contacts) {
      _db.execute(
        'INSERT OR REPLACE INTO trusted_contacts(id, json, updated_at) VALUES (?, ?, ?)',
        [c['id'], jsonEncode(c), DateTime.now().millisecondsSinceEpoch],
      );
    }
  }

  // ---------------------------------------------------------------------
  // Cache blobs
  // ---------------------------------------------------------------------
  void putCacheBlob(
    String key, {
    required String kind,
    required Map<String, dynamic> json,
    DateTime? staleAfter,
  }) {
    _db.execute(
      'INSERT OR REPLACE INTO cache_blobs(key, json, fetched_at, stale_after, kind) VALUES (?, ?, ?, ?, ?)',
      [
        key,
        jsonEncode(json),
        DateTime.now().millisecondsSinceEpoch,
        staleAfter?.millisecondsSinceEpoch,
        kind,
      ],
    );
  }

  Map<String, dynamic>? getCacheBlob(String key) {
    final rs = _db.select(
        'SELECT json FROM cache_blobs WHERE key = ?', [key]);
    if (rs.isEmpty) return null;
    return jsonDecode(rs.first['json'] as String) as Map<String, dynamic>;
  }

  // ---------------------------------------------------------------------
  // SOS outbox
  // ---------------------------------------------------------------------
  /// Enqueue an offline-pending SOS. Sync states per AGENT_1 §8.1:
  /// local_only / pending_upload / syncing / synced / conflict /
  /// failed_retryable / failed_permanent.
  void enqueueSos({
    required String localId,
    required Map<String, dynamic> payload,
    String syncState = 'pending_offline',
  }) {
    _db.execute(
      'INSERT OR REPLACE INTO sos_outbox(local_id, server_id, created_at, sync_state, payload, last_error) VALUES (?, ?, ?, ?, ?, ?)',
      [
        localId,
        null,
        DateTime.now().millisecondsSinceEpoch,
        syncState,
        jsonEncode(payload),
        null,
      ],
    );
  }

  List<Map<String, dynamic>> pendingSos(Set<String> states) {
    if (states.isEmpty) return const [];
    final placeholders = List.filled(states.length, '?').join(',');
    final rs = _db.select(
      'SELECT * FROM sos_outbox WHERE sync_state IN ($placeholders) ORDER BY created_at',
      states.toList(),
    );
    return rs.map((r) => _rowToMap(r)).toList();
  }

  Map<String, dynamic>? getSosRow(String localId) {
    final rs = _db.select(
        'SELECT * FROM sos_outbox WHERE local_id = ?', [localId]);
    if (rs.isEmpty) return null;
    return _rowToMap(rs.first);
  }

  void updateSosState({
    required String localId,
    String? syncState,
    String? serverId,
    String? lastError,
  }) {
    _db.execute(
      'UPDATE sos_outbox SET sync_state = COALESCE(?, sync_state), server_id = COALESCE(?, server_id), last_error = COALESCE(?, last_error) WHERE local_id = ?',
      [syncState, serverId, lastError, localId],
    );
  }

  void deleteSos(String localId) {
    _db.execute('DELETE FROM sos_outbox WHERE local_id = ?', [localId]);
  }

  Map<String, dynamic> _rowToMap(Row r) {
    return <String, dynamic>{
      'local_id': r['local_id'],
      'server_id': r['server_id'],
      'created_at': r['created_at'],
      'sync_state': r['sync_state'],
      'payload': r['payload'],
      'last_error': r['last_error'],
    };
  }

  void close() => _db.dispose();
}
