import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/speech_priority.dart';
import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/speech_controls.dart';
import '../../shared/widgets/training_step_card.dart';

final _modulesProvider = FutureProvider.autoDispose<List<TrainingModule>>((ref) {
  return ref.watch(apiRepositoryProvider).getTrainingModules();
});

/// Training catalogue (list, not a visual feed).
class TrainingCatalogueScreen extends ConsumerWidget {
  const TrainingCatalogueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(_modulesProvider);
    return NetraScaffold(
      title: 'Latihan',
      body: modules.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Gagal memuat: $e'),
        data: (list) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih latihan sesuai topik. Setiap latihan dijelaskan '
              'dengan audio dan bisa diulang.',
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 16),
            for (final m in list)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.school_outlined, size: 32),
                  title: Text(m.title, style: const TextStyle(fontSize: 18)),
                  subtitle: Text(
                    '${m.estimatedMinutes} menit'
                    '${m.supervisionLabel != null ? ' • ${m.supervisionLabel}' : ''}',
                  ),
                  onTap: () => context.go('/blind/training/${m.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Training detail: objective, prerequisites, source/reviewer, start/repeat.
class TrainingDetailScreen extends ConsumerWidget {
  const TrainingDetailScreen({super.key, required this.moduleId});

  final String moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moduleAsync = ref.watch(_moduleProvider(moduleId));
    return NetraScaffold(
      title: 'Detail Latihan',
      onBack: () => context.go('/blind/training'),
      body: moduleAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Gagal memuat: $e'),
        data: (m) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(m.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text('Tujuan: ${m.objective}'),
            if (m.supervisionLabel != null) ...[
              const SizedBox(height: 8),
              Text('Jenis latihan: ${m.supervisionLabel}'),
            ],
            const SizedBox(height: 16),
            Text('Langkah', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final s in m.steps)
              TrainingStepCard(
                stepNumber: s.order,
                instruction: s.instruction,
                expectedAction: s.expectedAction,
                supervisionNote: s.supervisionNote,
              ),
            const SizedBox(height: 16),
            if (m.source != null)
              Text('Sumber: ${m.source}', style: Theme.of(context).textTheme.bodySmall),
            if (m.reviewer != null)
              Text('Peninjau: ${m.reviewer}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 20),
            PrimaryActionButton(
              label: 'Mulai Latihan',
              icon: Icons.play_circle_outline,
              onPressed: () => context.go('/blind/training/${m.id}/player'),
            ),
          ],
        ),
      ),
    );
  }
}

final _moduleProvider = FutureProvider.autoDispose
    .family<TrainingModule, String>((ref, id) {
  return ref.watch(apiRepositoryProvider).getTrainingModule(id);
});

/// Training step player with audio queue + speech controls.
class TrainingPlayerScreen extends ConsumerStatefulWidget {
  const TrainingPlayerScreen({super.key, required this.moduleId});

  final String moduleId;

  @override
  ConsumerState<TrainingPlayerScreen> createState() => _TrainingPlayerScreenState();
}

class _TrainingPlayerScreenState extends ConsumerState<TrainingPlayerScreen> {
  int _index = 0;
  bool _paused = false;
  double _rate = 1.0;
  late TrainingModule _module;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await ref.read(apiRepositoryProvider).getTrainingModule(widget.moduleId);
    if (!mounted) return;
    setState(() {
      _module = m;
      _loaded = true;
    });
    _speakCurrent();
  }

  Future<void> _speakCurrent() async {
    if (!_loaded) return;
    final speech = ref.read(speechServiceProvider);
    final step = _module.steps[_index];
    await speech.speakQueue([
      'Langkah ${step.order} dari ${_module.steps.length}.',
      step.instruction,
      if (step.expectedAction != null) 'Tindakan yang diharapkan: ${step.expectedAction}',
    ], priority: SpeechPriority.training);
  }

  Future<void> _next() async {
    if (_index < _module.steps.length - 1) {
      setState(() => _index++);
      await _speakCurrent();
    } else {
      await ref.read(speechServiceProvider).speak('Latihan selesai. Terima kasih.');
      if (mounted) context.go('/blind/training');
    }
  }

  Future<void> _prev() async {
    if (_index > 0) {
      setState(() => _index--);
      await _speakCurrent();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final step = _module.steps[_index];
    return NetraScaffold(
      title: 'Latihan Berjalan',
      onBack: () => context.go('/blind/training'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_module.title} — Langkah ${step.order} dari ${_module.steps.length}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          TrainingStepCard(
            stepNumber: step.order,
            instruction: step.instruction,
            expectedAction: step.expectedAction,
            supervisionNote: step.supervisionNote,
            selected: true,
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
              if (mounted) context.go('/blind/training');
            },
            onPrevious: _prev,
            onNext: _next,
            onRateChanged: (v) async {
              setState(() => _rate = v);
              await ref.read(speechServiceProvider).setRate(v);
            },
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: _index < _module.steps.length - 1 ? 'Langkah Berikutnya' : 'Selesai',
            icon: _index < _module.steps.length - 1
                ? Icons.arrow_forward
                : Icons.check,
            onPressed: _next,
          ),
        ],
      ),
    );
  }
}
