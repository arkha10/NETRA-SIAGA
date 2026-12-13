import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/speech_controls.dart';

/// Profile + accessibility settings for the blind user.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  double _rate = 1.0;
  bool _haptic = true;
  bool _init = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!_init) {
      _rate = session.accessibility.ttsRate;
      _haptic = session.accessibility.hapticEnabled;
      _init = true;
    }
    final speech = ref.read(speechServiceProvider);

    return NetraScaffold(
      title: 'Pengaturan',
      onBack: () => context.go('/blind/home'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Profil aksesibilitas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Semantics(
            label: 'Kecepatan bicara ${_rate.toStringAsFixed(1)}x',
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Kecepatan bicara (TTS)')),
                    Slider(
                      value: _rate,
                      min: 0.5,
                      max: 2.0,
                      divisions: 6,
                      label: '${_rate.toStringAsFixed(1)}x',
                      onChanged: (v) => setState(() => _rate = v),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SpeechControls(
            onPause: () => speech.pause(),
            onResume: () => speech.resume(),
            onRepeat: () => speech.speak('Ini contoh suara. Anda dapat mengatur kecepatan.'),
            onStop: () => speech.stop(),
            isPaused: false,
            showRate: false,
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: const Text('Getaran'),
              subtitle: const Text('Konfirmasi dan kondisi penting.'),
              trailing: Switch(
                value: _haptic,
                onChanged: (v) => setState(() => _haptic = v),
              ),
            ),
          ),
          const SizedBox(height: 20),
          PrimaryActionButton(
            label: 'Simpan Pengaturan',
            icon: Icons.save_outlined,
            onPressed: () async {
              await ref.read(sessionProvider.notifier).updateAccessibility(
                    session.accessibility.copyWith(ttsRate: _rate, hapticEnabled: _haptic),
                  );
              await speech.setRate(_rate);
              ref.read(hapticEnabledProvider.notifier).state = _haptic;
              if (mounted) context.go('/blind/home');
            },
          ),
          const SizedBox(height: 20),
          const Divider(),
          PrimaryActionButton(
            label: 'Keluar dan Ganti Peran',
            filled: false,
            icon: Icons.logout,
            onPressed: () => context.go('/onboarding/role'),
          ),
          const SizedBox(height: 12),
          const Text(
            'NETRA SIAGA bukan kanal peringatan resmi PVMBG. '
            'Data dokmo berlabel SIMULASI.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
