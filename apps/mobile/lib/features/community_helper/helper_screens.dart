import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_repository.dart';
import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/cards.dart';
import '../../shared/widgets/timeline.dart';

/// Helper home: availability + pending-status + request inbox.
class HelperHomeScreen extends ConsumerStatefulWidget {
  const HelperHomeScreen({super.key});

  @override
  ConsumerState<HelperHomeScreen> createState() => _HelperHomeScreenState();
}

class _HelperHomeScreenState extends ConsumerState<HelperHomeScreen> {
  HelperProfile? _profile;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await ref.read(apiRepositoryProvider).getHelperProfile();
    if (!mounted) return;
    setState(() {
      _profile = p;
      _loading = false;
    });
  }

  Future<void> _toggleAvailability() async {
    final current = _profile;
    if (current == null) return;
    final api = ref.read(apiRepositoryProvider);
    if (current.verificationState != 'verified') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum dapat aktif: menunggu verifikasi koordinator.')),
      );
      return;
    }
    final updated = await api.setAvailability(!current.available);
    setState(() => _profile = updated);
    ref.read(hapticServiceProvider).tap();
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final verified = profile?.verificationState == 'verified';

    return NetraScaffold(
      title: 'Penolong Komunitas',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleStatusCard(
                  title: 'Status penolong',
                  statusLabel: profile == null
                      ? 'Belum ada profil penolong.'
                      : verified
                          ? 'Terverifikasi.'
                          : 'Menunggu verifikasi koordinator.',
                  statusColor: verified ? Colors.green : Colors.orange,
                ),
                const SizedBox(height: 16),
                PrimaryActionButton(
                  label: profile?.available == true
                      ? 'Status: Tersedia (Ketuk untuk tidak tersedia)'
                      : 'Status: Tidak Tersedia (Ketuk untuk tersedia)',
                  icon: profile?.available == true
                      ? Icons.check_circle
                      : Icons.pause_circle_outline,
                  onPressed: _toggleAvailability,
                ),
                const SizedBox(height: 24),
                const Text('Permintaan bantuan',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                PrimaryActionButton(
                  label: 'Lihat dan Tangani Permintaan',
                  icon: Icons.inbox_outlined,
                  onPressed: () => context.go('/helper/requests'),
                ),
                const SizedBox(height: 24),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text('Panduan Keselamatan Penolong'),
                    subtitle: const Text(
                        'Jangan membagikan lokasi warga. Tanyakan preferensi '
                        'bantuan. Jangan memaksa kontak fisik.'),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Mode demo. Semua data SIMULASI.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
    );
  }
}

/// Helper request inbox.
class HelperRequestsScreen extends ConsumerWidget {
  const HelperRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(_helperRequestsProvider);
    return NetraScaffold(
      title: 'Permintaan Bantuan',
      onBack: () => context.go('/helper/home'),
      body: requestsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Gagal memuat: $e'),
        data: (requests) => requests.isEmpty
            ? const Text('Belum ada permintaan.')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final r in requests)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          _stateIcon(r.state),
                          color: _stateColor(r.state),
                          size: 32,
                        ),
                        title: Text(r.locationArea ?? 'Permintaan bantuan'),
                        subtitle: Text(
                          '${r.state.label} • '
                          '${r.assistanceTags.join(', ')}',
                        ),
                        onTap: () => context.go('/helper/requests/${r.id}'),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

IconData _stateIcon(EmergencyState s) => switch (s) {
      EmergencyState.open => Icons.mark_unread_chat_alt,
      EmergencyState.accepted => Icons.handshake_outlined,
      EmergencyState.enRoute => Icons.directions_walk,
      EmergencyState.arrived => Icons.location_on,
      _ => Icons.info_outline,
    };

Color _stateColor(EmergencyState s) => switch (s) {
      EmergencyState.open => Colors.orange,
      EmergencyState.accepted => Colors.lightBlue,
      EmergencyState.enRoute => Colors.blue,
      EmergencyState.arrived => Colors.green,
      _ => Colors.grey,
    };

final _helperRequestsProvider =
    FutureProvider.autoDispose<List<EmergencyRequest>>((ref) {
  return ref.watch(apiRepositoryProvider).getHelperRequests();
});

/// Helper request detail — coarse area pre-accept, precise location after.
class HelperRequestDetailScreen extends ConsumerStatefulWidget {
  const HelperRequestDetailScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<HelperRequestDetailScreen> createState() =>
      _HelperRequestDetailScreenState();
}

class _HelperRequestDetailScreenState
    extends ConsumerState<HelperRequestDetailScreen> {
  late Future<EmergencyRequest> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<EmergencyRequest> _load() =>
      ref.read(apiRepositoryProvider).getSos(widget.requestId);

  void _refresh() => setState(() => _future = _load());

  Future<void> _act(Future<EmergencyRequest> Function(String id) action) async {
    try {
      await action(widget.requestId);
      _refresh();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return NetraScaffold(
      title: 'Detail Permintaan',
      onBack: () => context.go('/helper/requests'),
      body: FutureBuilder<EmergencyRequest>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Column(
              children: [
                Text('Gagal memuat: ${snapshot.error}'),
                const SizedBox(height: 12),
                PrimaryActionButton(label: 'Coba Lagi', onPressed: _refresh),
              ],
            );
          }
          final r = snapshot.data!;
          final isOpen = r.state == EmergencyState.open;
          final preciseVisible = !isOpen && r.preciseLocation != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccessibleStatusCard(
                title: 'Area permintaan',
                statusLabel: r.locationArea ?? 'Area tidak tersedia',
                statusColor: _stateColor(r.state),
              ),
              const SizedBox(height: 12),
              if (preciseVisible) ...[
                AccessibleStatusCard(
                  title: 'Lokasi presisi (setelah diterima)',
                  statusLabel: '${r.preciseLocation!.latitude.toStringAsFixed(5)}, '
                      '${r.preciseLocation!.longitude.toStringAsFixed(5)}',
                  statusColor: Colors.teal,
                  subtitle: 'Akurasi ±${r.preciseLocation!.accuracyM?.toStringAsFixed(0) ?? '?'} m',
                ),
              ] else
                const Text(
                  'Detail lokasi presisi ditampilkan hanya setelah Anda '
                  'menerima permintaan ini.',
                  style: TextStyle(color: Colors.grey),
                ),
              const SizedBox(height: 12),
              Text('Jenis bantuan: ${r.assistanceTags.join(', ')}'),
              const SizedBox(height: 24),
              _buildActions(r, isOpen),
              const SizedBox(height: 24),
              const Text('Riwayat permintaan',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              EmergencyStateTimeline(request: r),
            ],
          );
        },
      ),
    );
  }

  Widget _buildActions(EmergencyRequest r, bool isOpen) {
    final api = ref.read(apiRepositoryProvider);
    switch (r.state) {
      case EmergencyState.open:
        return Column(
          children: [
            PrimaryActionButton(
              label: 'Terima Permintaan',
              icon: Icons.handshake_outlined,
              onPressed: () => _act(api.acceptRequest),
            ),
            const SizedBox(height: 12),
            PrimaryActionButton(
              label: 'Tidak Bisa Membantu',
              filled: false,
              onPressed: () => _act(api.declineRequest),
            ),
          ],
        );
      case EmergencyState.accepted:
        return PrimaryActionButton(
          label: 'Saya Menuju Lokasi',
          icon: Icons.directions_walk,
          onPressed: () => _act(api.enRoute),
        );
      case EmergencyState.enRoute:
        return PrimaryActionButton(
          label: 'Saya Telah Tiba',
          icon: Icons.location_on,
          onPressed: () => _act(api.arrived),
        );
      case EmergencyState.arrived:
        return Column(
          children: [
            PrimaryActionButton(
              label: 'Bantuan Selesai',
              icon: Icons.check_circle,
              onPressed: () => _act(api.completeRequest),
            ),
            const SizedBox(height: 12),
            const Text(
              'Setelah tiba, tanyakan preferensi bantuan kepada pengguna. '
              'Jangan menganggap pemberitahuan sebagai konfirmasi bantuan diterima.',
              style: TextStyle(fontSize: 13),
            ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
