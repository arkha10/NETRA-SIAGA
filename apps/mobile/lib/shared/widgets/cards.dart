import 'package:flutter/material.dart';

/// A card that communicates a status both visually and via semantics
/// (color is never the only channel).
class AccessibleStatusCard extends StatelessWidget {
  const AccessibleStatusCard({
    super.key,
    required this.title,
    required this.statusLabel,
    required this.statusColor,
    this.subtitle,
    this.icon,
    this.onTap,
  });

  final String title;
  final String statusLabel;
  final Color statusColor;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.only(top: 6, right: 12),
                decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(statusLabel,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, style: theme.textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              if (icon != null) Icon(icon),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      label: '$title. Status: $statusLabel${subtitle != null ? '. $subtitle' : ''}',
      child: card,
    );
  }
}

/// Online/offline + pending-count banner.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    super.key,
    required this.online,
    this.pendingCount = 0,
    this.snapshotFreshness,
  });

  final bool online;
  final int pendingCount;
  final String? snapshotFreshness;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color bg;
    final String text;
    if (!online) {
      bg = theme.colorScheme.errorContainer;
      text = 'Luring — Anda tidak terhubung ke internet.';
    } else if (pendingCount > 0) {
      bg = Colors.amber.shade100;
      text = 'Daring — $pendingCount permintaan menunggu dikirim.';
    } else {
      bg = theme.colorScheme.secondaryContainer;
      text = 'Daring.';
    }
    return Semantics(
      label: text,
      child: Container(
        width: double.infinity,
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(
              online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text + (snapshotFreshness != null && !online ? ' $snapshotFreshness' : ''),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mandatory source attribution for any MAGMA-derived data.
class SourceAttribution extends StatelessWidget {
  const SourceAttribution({
    super.key,
    this.fetchedAt,
    this.source,
    this.stale = false,
    this.notOfficial = true,
  });

  final DateTime? fetchedAt;
  final String? source;
  final bool stale;
  final bool notOfficial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fetched = fetchedAt != null
        ? 'Data terakhir diambil ${fetchedAt!.toLocal()}'
        : null;
    final text = <String>[
      'Sumber: ${source ?? 'MAGMA Indonesia, PVMBG'}.',
      if (fetched != null) fetched,
      if (stale) 'Data ini mungkin sudah tidak terbaru.',
      if (notOfficial) 'NETRA SIAGA bukan kanal peringatan resmi PVMBG.',
    ].join(' ');
    return Semantics(
      label: text,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text, style: theme.textTheme.bodySmall),
      ),
    );
  }
}

/// Route freshness badge (validation/expiry/reviewer).
class RouteFreshnessBadge extends StatelessWidget {
  const RouteFreshnessBadge({
    super.key,
    required this.validatedAt,
    this.validUntil,
    this.reviewer,
    this.expired = false,
  });

  final DateTime? validatedAt;
  final DateTime? validUntil;
  final String? reviewer;
  final bool expired;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String label;
    final Color color;
    if (expired) {
      label = 'Rute kedaluwarsa — perlu diperiksa ulang.';
      color = theme.colorScheme.error;
    } else if (validatedAt != null) {
      label = 'Tervalidasi $validatedAt'
          '${validUntil != null ? ', berlaku sampai $validUntil' : ''}'
          '${reviewer != null ? ', oleh $reviewer' : ''}.';
      color = Colors.green.shade700;
    } else {
      label = 'Rute belum tervalidasi.';
      color = Colors.orange.shade800;
    }
    return Semantics(
      label: label,
      child: Row(
        children: [
          Icon(Icons.verified_outlined, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
