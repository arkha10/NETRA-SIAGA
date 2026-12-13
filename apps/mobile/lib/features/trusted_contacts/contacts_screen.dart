import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/app_scaffold.dart';

/// Trusted contacts management + native call/SMS fallback actions.
class TrustedContactsScreen extends ConsumerWidget {
  const TrustedContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiRepositoryProvider);
    final contactsAsync = ref.watch(_contactsFutureProvider);

    return NetraScaffold(
      title: 'Kontak Tepercaya',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addContact(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Tambah Kontak'),
      ),
      body: contactsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Gagal memuat kontak: $e'),
        data: (contacts) {
          if (contacts.isEmpty) {
            return const Text('Belum ada kontak tepercaya.');
          }
          final haptic = ref.read(hapticServiceProvider);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final c in contacts)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(c.name),
                    subtitle: Text(
                      '${c.relationship}${c.phone != null ? ' • ${c.phone}' : ''}',
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (c.phone != null)
                          IconButton(
                            tooltip: 'Telepon ${c.name}',
                            icon: const Icon(Icons.call_outlined),
                            onPressed: () => _call(c.phone!),
                          ),
                        if (c.phone != null)
                          IconButton(
                            tooltip: 'Kirim pesan ke ${c.name}',
                            icon: const Icon(Icons.sms_outlined),
                            onPressed: () => _sms(c.phone!),
                          ),
                        IconButton(
                          tooltip: 'Hapus ${c.name}',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            haptic.tap();
                            await api.deleteTrustedContact(c.id);
                            ref.invalidate(_contactsFutureProvider);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const Text(
                'Data kontak disimpan di perangkat Anda dan hanya digunakan '
                'untuk bantuan darurat sesuai izin Anda.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _call(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _sms(String phone) async {
    final uri = Uri(scheme: 'sms', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _addContact(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final relationship = TextEditingController();
    final phone = TextEditingController();
    final api = ref.read(apiRepositoryProvider);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tambah Kontak Tepercaya'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nama'),
              ),
              TextField(
                controller: relationship,
                decoration: const InputDecoration(labelText: 'Hubungan (mis. keluarga)'),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Nomor telepon (opsional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () async {
              if (name.text.trim().isEmpty) return;
              await api.addTrustedContact(
                name: name.text.trim(),
                relationship: relationship.text.trim().isEmpty
                    ? 'Kontak'
                    : relationship.text.trim(),
                phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              ref.invalidate(_contactsFutureProvider);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }
}

final _contactsFutureProvider =
    FutureProvider.autoDispose<List<TrustedContact>>((ref) {
  final api = ref.watch(apiRepositoryProvider);
  ref.onDispose(() {});
  return api.getTrustedContacts();
});
