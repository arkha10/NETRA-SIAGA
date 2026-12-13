/// A cached MAGMA data snapshot with full provenance.
///
/// Every MAGMA value shown in the UI must come from one of these snapshots so
/// the display can always render source, fetched-at, stale state, and the
/// official disclaimer. Raw values are never transformed.
class MagmaSnapshot {
  const MagmaSnapshot({
    required this.endpoint,
    required this.fetchedAt,
    required this.raw,
    this.sourcePublishedAt,
    this.staleAfter,
    this.source = 'MAGMA Indonesia, PVMBG',
    this.queryHash,
  });

  final String endpoint;
  final DateTime fetchedAt;
  final Map<String, dynamic> raw;
  final DateTime? sourcePublishedAt;
  final DateTime? staleAfter;
  final String source;
  final String? queryHash;

  bool get isStale {
    if (staleAfter == null) return false;
    return DateTime.now().isAfter(staleAfter!);
  }

  factory MagmaSnapshot.fromJson(Map<String, dynamic> json) {
    return MagmaSnapshot(
      endpoint: json['endpoint'] as String,
      fetchedAt: DateTime.parse(json['fetched_at'] as String),
      raw: (json['raw'] as Map<String, dynamic>),
      sourcePublishedAt: json['source_published_at'] != null
          ? DateTime.tryParse(json['source_published_at'] as String)
          : null,
      staleAfter: json['stale_after'] != null
          ? DateTime.tryParse(json['stale_after'] as String)
          : null,
      source: (json['source'] as String?) ?? 'MAGMA Indonesia, PVMBG',
      queryHash: json['query_hash'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'endpoint': endpoint,
      'fetched_at': fetchedAt.toIso8601String(),
      'raw': raw,
      'source_published_at': sourcePublishedAt?.toIso8601String(),
      'stale_after': staleAfter?.toIso8601String(),
      'source': source,
      'query_hash': queryHash,
    };
  }
}
