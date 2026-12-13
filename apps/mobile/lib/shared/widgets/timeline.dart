import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';

/// Renders an emergency request timeline. It never implies that a
/// notification equals acceptance — it only shows recorded server events.
class EmergencyStateTimeline extends StatelessWidget {
  const EmergencyStateTimeline({
    super.key,
    required this.request,
    this.detailed = true,
  });

  final EmergencyRequest request;
  final bool detailed;

  static const _labels = <String, String>{
    'sos.created': 'Permintaan dibuat',
    'sos.helper_notified': 'Penolong diberi tahu',
    'sos.accepted': 'Penolong menerima',
    'sos.en_route': 'Penolong menuju lokasi',
    'sos.arrived': 'Penolong tiba',
    'sos.completed': 'Bantuan selesai',
    'sos.cancelled': 'Dibatalkan',
    'sos.escalated': 'Dieskalasikan',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (request.timeline.isEmpty) {
      return Text('Belum ada catatan.',
          style: theme.textTheme.bodyMedium);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in request.timeline)
          Semantics(
            label:
                '${_labels[e.eventType] ?? e.eventType}. ${e.occurredAt.toLocal()}'
                '${e.actorName != null ? ', oleh ${e.actorName}' : ''}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.circle, size: 12),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_labels[e.eventType] ?? e.eventType,
                            style: theme.textTheme.bodyMedium),
                        Text(
                          e.occurredAt.toLocal().toString(),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (e.actorName != null)
                          Text('oleh ${e.actorName}',
                              style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
