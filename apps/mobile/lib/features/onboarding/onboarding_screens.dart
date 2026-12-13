import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';

/// Step 1 — choose the role that drives navigation.
class RoleSelectScreen extends ConsumerWidget {
  const RoleSelectScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> choose(AppRole role) async {
      await ref.read(sessionProvider.notifier).setRole(role);
      switch (role) {
        case AppRole.blindUser:
          context.go('/blind/home');
        case AppRole.helper:
          context.go('/helper/home');
        case AppRole.coordinator:
          context.go('/coordinator/home');
      }
    }

    return NetraScaffold(
      title: 'NETRA SIAGA',
      offlineBanner: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Pilih peran Anda.',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: 'Warga Tunanetra',
            hint: 'Gunakan aplikasi untuk latihan dan meminta bantuan.',
            icon: Icons.visibility_off_outlined,
            onPressed: () => choose(AppRole.blindUser),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Penolong Komunitas',
            hint: 'Bantu warga tunanetra di sekitar Anda.',
            icon: Icons.volunteer_activism_outlined,
            onPressed: () => choose(AppRole.helper),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Koordinator',
            hint: 'Kelola komunitas dan verifikasi penolong.',
            icon: Icons.supervisor_account_outlined,
            onPressed: () => choose(AppRole.coordinator),
          ),
          const SizedBox(height: 24),
          const Text(
            'Mode demo. Data ditampilkan berlabel SIMULASI.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Step 2 (blind users) — accessibility setup: TTS rate + haptic.
class AccessibilitySetupScreen extends ConsumerStatefulWidget {
  const AccessibilitySetupScreen({super.key});

  @override
  ConsumerState<AccessibilitySetupScreen> createState() =>
      _AccessibilitySetupScreenState();
}

class _AccessibilitySetupScreenState
    extends ConsumerState<AccessibilitySetupScreen> {
  double _rate = 1.0;
  bool _haptic = true;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return NetraScaffold(
      title: 'Pengaturan',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Atur cara aplikasi berbicara dan bergetar. '
            'Anda bisa mengubahnya nanti.',
          ),
          const SizedBox(height: 24),
          Semantics(
            label: 'Kecepatan bicara ${_rate.toStringAsFixed(1)}x',
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Kecepatan bicara'),
                    ),
                    Slider(
                      value: _rate,
                      min: 0.5,
                      max: 2.0,
                      divisions: 6,
                      label: '${_rate.toStringAsFixed(1)}x',
                      onChanged: (v) => setState(() => _rate = v),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Lambat'),
                        const Text('Cepat'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: const Text('Getaran'),
              subtitle: const Text('Bergetar untuk konfirmasi dan kondisi penting.'),
              trailing: Switch(
                value: _haptic,
                onChanged: (v) => setState(() => _haptic = v),
              ),
            ),
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: 'Simpan dan Lanjutkan',
            icon: Icons.check,
            onPressed: () async {
              await ref.read(sessionProvider.notifier).updateAccessibility(
                    session.accessibility.copyWith(
                      ttsRate: _rate,
                      hapticEnabled: _haptic,
                    ),
                  );
              ref.read(hapticEnabledProvider.notifier).state = _haptic;
              context.go('/blind/home');
            },
          ),
        ],
      ),
    );
  }
}
