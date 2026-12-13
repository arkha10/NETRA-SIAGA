import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';

/// Blind user home — four large primary actions (PRD F-01).
class BlindHomeScreen extends ConsumerWidget {
  const BlindHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return NetraScaffold(
      title: 'NETRA SIAGA',
      actions: [
        IconButton(
          onPressed: () => context.go('/blind/settings'),
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Pengaturan',
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Halo, ${session.user.displayName}. Anda sedang dalam mode warga tunanetra.',
            style: const TextStyle(fontSize: 18),
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: 'Mulai Latihan',
            hint: 'Buka katalog latihan kesiapsiagaan.',
            icon: Icons.school_outlined,
            onPressed: () => context.go('/blind/training'),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Latihan Rute Saya',
            hint: 'Buka daftar rute latihan Anda.',
            icon: Icons.route_outlined,
            onPressed: () => context.go('/blind/routes'),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Minta Bantuan Sekarang',
            hint: 'Kirim permintaan bantuan darurat.',
            icon: Icons.emergency_outlined,
            onPressed: () => context.go('/blind/sos/new'),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Status Bantuan dan Kontak Tepercaya',
            hint: 'Lihat status bantuan dan kontak tepercaya.',
            icon: Icons.contacts_outlined,
            onPressed: () => context.go('/blind/contacts'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Mode demo. Data SIMULASI.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
