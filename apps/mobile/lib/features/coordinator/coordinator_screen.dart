import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/cards.dart';

/// Minimal coordinator companion view (read-only demo).
///
/// Per AGENT_1, the dashboard must never expose a public directory of blind
/// residents' homes. This shows verification queue + activity summary.
class CoordinatorHomeScreen extends ConsumerWidget {
  const CoordinatorHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final community = ref.watch(_communityProvider);
    final requestsAsync = ref.watch(_activeRequestsProvider);

    return NetraScaffold(
      title: 'Koordinator',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          community.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => Text('Gagal memuat komunitas: $e'),
            data: (c) => AccessibleStatusCard(
              title: c?.name ?? 'Komunitas',
              statusLabel: 'Kode undangan: ${c?.inviteCode ?? '—'}',
              statusColor: Colors.indigo,
              subtitle: c?.locality,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AccessibleStatusCard(
                  title: 'Penolong terverifikasi',
                  statusLabel: '2 (demo)',
                  statusColor: Colors.green,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AccessibleStatusCard(
                  title: 'Permintaan aktif',
                  statusLabel: requestsAsync.maybeWhen(
                    data: (l) => '${l.length}',
                    orElse: () => '…',
                  ),
                  statusColor: Colors.orange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Text('Verifikasi penolong',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          const _PendingHelperRow(
            name: 'Budi (Simulasi)',
            skills: 'Pendamping jalan kaki',
          ),
          const _PendingHelperRow(
            name: 'Sari (Simulasi)',
            skills: 'Bantuan komunikasi',
          ),
          const SizedBox(height: 24),
          const AccessibleStatusCard(
            title: 'Peta WMS (pendamping)',
            statusLabel: 'Layer resmi MAGMA (KRB, ZKGT, dsb.) dapat ditampilkan '
                'di versi penuh. Peta bukan antarmuka utama tunanetra.',
            statusColor: Colors.blueGrey,
          ),
          const SizedBox(height: 16),
          const Text(
            'Data demo. Tidak ada direktori koordinat rumah warga yang '
            'ditampilkan ke publik.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

final _communityProvider = FutureProvider.autoDispose((ref) async {
  return ref.watch(apiRepositoryProvider).getMyCommunity();
});

final _activeRequestsProvider =
    FutureProvider.autoDispose((ref) async {
  return ref.watch(apiRepositoryProvider).getHelperRequests();
});

class _PendingHelperRow extends StatelessWidget {
  const _PendingHelperRow({required this.name, required this.skills});

  final String name;
  final String skills;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.pending_actions),
        title: Text(name),
        subtitle: Text(skills),
        trailing: Wrap(
          children: [
            TextButton(onPressed: () {}, child: const Text('Setujui')),
            TextButton(onPressed: () {}, child: const Text('Tolak')),
          ],
        ),
      ),
    );
  }
}
