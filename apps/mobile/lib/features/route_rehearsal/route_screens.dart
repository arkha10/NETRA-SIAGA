import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/speech_priority.dart';
import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/cards.dart';
import '../../shared/widgets/speech_controls.dart';

final _routesProvider = FutureProvider.autoDispose<List<RouteRehearsal>>((ref) {
  return ref.watch(apiRepositoryProvider).getRouteRehearsals();
});

/// My route rehearsals list with freshness badges.
class RouteListScreen extends ConsumerWidget {
  const RouteListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routes = ref.watch(_routesProvider);
    return NetraScaffold(
      title: 'Rute Latihan Saya',
      body: routes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Gagal memuat: $e'),
        data: (list) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Hanya rute yang sudah disurvei dan ditinjau yang ditampilkan di sini.',
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 16),
            for (final r in list)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.route_outlined, size: 32),
                  title: Text(r.title, style: const TextStyle(fontSize: 17)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${r.landmarks.length} landmark'),
                      RouteFreshnessBadge(
                        validatedAt: r.validatedAt,
                        validUntil: r.validUntil,
                        reviewer: r.reviewer,
                        expired: r.isExpired,
                      ),
                    ],
                  ),
                  onTap: () => context.go('/blind/routes/${r.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Route player — only guides on validated routes; stops cues when expired.
class RoutePlayerScreen extends ConsumerStatefulWidget {
  const RoutePlayerScreen({super.key, required this.routeId});

  final String routeId;

  @override
  ConsumerState<RoutePlayerScreen> createState() => _RoutePlayerScreenState();
}

class _RoutePlayerScreenState extends ConsumerState<RoutePlayerScreen> {
  int _index = 0;
  bool _paused = false;
  double _rate = 1.0;
  RouteRehearsal? _route;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r =
        await ref.read(apiRepositoryProvider).getRouteRehearsal(widget.routeId);
    if (!mounted) return;
    setState(() {
      _route = r;
      _loaded = true;
    });
    if (r.isGuideable) {
      _speakCurrent();
    } else {
      await ref
          .read(speechServiceProvider)
          .speak('Rute ini kedaluwarsa dan tidak dapat digunakan sebagai panduan.',
              priority: SpeechPriority.training);
    }
  }

  Future<void> _speakCurrent() async {
    final speech = ref.read(speechServiceProvider);
    final r = _route!;
    if (!r.isGuideable) return;
    final lm = r.landmarks[_index];
    await speech.speakQueue([
      'Landmark ${lm.order} dari ${r.landmarks.length}. ${lm.name}.',
      lm.cueAudio,
      if (lm.accessNotes != null) 'Catatan: ${lm.accessNotes}',
    ], priority: SpeechPriority.training);
  }

  Future<void> _markReached() async {
    if (_index < _route!.landmarks.length - 1) {
      setState(() => _index++);
      await _speakCurrent();
    } else {
      await ref.read(speechServiceProvider).speak('Rute selesai. Selamat berlatih.');
      if (mounted) context.go('/blind/routes');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final r = _route!;
    final guideable = r.isGuideable;
    final lm = guideable ? r.landmarks[_index] : null;

    return NetraScaffold(
      title: 'Rute',
      onBack: () => context.go('/blind/routes'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(r.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          RouteFreshnessBadge(
            validatedAt: r.validatedAt,
            validUntil: r.validUntil,
            reviewer: r.reviewer,
            expired: !guideable,
          ),
          const SizedBox(height: 16),
          if (!guideable)
            AccessibleStatusCard(
              title: 'Rute tidak aktif',
              statusLabel: 'Rute kedaluwarsa. Hubungi koordinator/instruktur '
                  'untuk survei ulang sebelum berlatih.',
              statusColor: Colors.red,
            )
          else ...[
            AccessibleStatusCard(
              title: 'Landmark ${lm!.order} dari ${r.landmarks.length}',
              statusLabel: lm.name,
              statusColor: Colors.teal,
              subtitle: 'Arahan: ${lm.cueAudio}',
            ),
            const SizedBox(height: 24),
            SpeechControls(
              isPaused: _paused,
              rate: _rate,
              onPause: () async {
                setState(() => _paused = true);
                await ref.read(speechServiceProvider).pause();
              },
              onResume: () async {
                setState(() => _paused = false);
                await ref.read(speechServiceProvider).resume();
              },
              onRepeat: () => _speakCurrent(),
              onStop: () async {
                await ref.read(speechServiceProvider).stop();
                if (mounted) context.go('/blind/routes');
              },
              onPrevious: _index > 0
                  ? () {
                      setState(() => _index--);
                      _speakCurrent();
                    }
                  : null,
              onNext: _markReached,
              onRateChanged: (v) async {
                setState(() => _rate = v);
                await ref.read(speechServiceProvider).setRate(v);
              },
            ),
            const SizedBox(height: 24),
            PrimaryActionButton(
              label: _index < r.landmarks.length - 1
                  ? 'Saya Sudah Mencapai Landmark Ini'
                  : 'Selesai Berlatih',
              icon: Icons.check_circle_outline,
              onPressed: _markReached,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.go('/blind/sos/new'),
              icon: const Icon(Icons.emergency_outlined),
              label: const Text('Keluar Darurat — Minta Bantuan'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            ),
          ],
        ],
      ),
    );
  }
}
