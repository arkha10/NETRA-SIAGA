import 'dart:async';

import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/api/api_repository.dart';
import '../../../core/providers.dart';
import '../../shared/widgets/action_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/cards.dart';
import '../../shared/widgets/consent_choice.dart';
import '../../shared/widgets/timeline.dart';

/// SOS confirm screen. Explains what will be shared, captures location
/// (with honest fallback), and never claims delivery when offline.
class SosConfirmScreen extends ConsumerStatefulWidget {
  const SosConfirmScreen({super.key});

  @override
  ConsumerState<SosConfirmScreen> createState() => _SosConfirmScreenState();
}

class _SosConfirmScreenState extends ConsumerState<SosConfirmScreen> {
  bool _sharePrecise = true;
  bool _notifyTrusted = true;
  bool _submitting = false;
  String? _locationNote = 'Mengambil lokasi…';

  @override
  Widget build(BuildContext context) {
    return NetraScaffold(
      title: 'Minta Bantuan',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Permintaan akan dikirim ke penolong terverifikasi di komunitas Anda. '
            'Lokasi presisi hanya dibagikan setelah penolong menerima tugas.',
            style: TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 16),
          Text(_locationNote!, style: const TextStyle(color: Colors.grey)),
          const SizedBox(height: 16),
          ConsentChoice(
            title: 'Bagikan lokasi presisi ke penolong yang ditugaskan',
            description: 'Hanya setelah penolong menerima permintaan Anda.',
            value: _sharePrecise,
            onChanged: (v) => setState(() => _sharePrecise = v),
          ),
          const SizedBox(height: 8),
          ConsentChoice(
            title: 'Beri tahu kontak tepercaya',
            description: 'Keluarga/kontak yang Anda pilih akan menerima status.',
            value: _notifyTrusted,
            onChanged: (v) => setState(() => _notifyTrusted = v),
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: 'Kirim Permintaan Bantuan',
            icon: Icons.emergency,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final api = ref.read(apiRepositoryProvider);
    final store = await ref.read(offlineStoreProvider.future);
    final online = ref.read(connectivityProvider).valueOrNull ?? true;
    final location = await _resolveLocation();
    final idempotencyKey = const Uuid().v4();

    if (!online) {
      // Persist offline-pending outbox. Never claim delivery.
      final localId = const Uuid().v4();
      store.enqueueSos(
        localId: localId,
        payload: {
          'latitude': location.latitude,
          'longitude': location.longitude,
          'location_source': location.source,
          'assistance_tags': const ['walking_assistance'],
          'idempotency_key': idempotencyKey,
        },
      );
      if (mounted) {
        context.go('/blind/sos/offline');
      }
      return;
    }

    try {
      final payload = SosPayload(
        latitude: location.latitude,
        longitude: location.longitude,
        locationAccuracyM: location.accuracyM,
        locationSource: location.source,
        assistanceTags: const ['walking_assistance'],
        consentSharePreciseLocationWithAssignedHelpers: _sharePrecise,
        consentNotifyTrustedContacts: _notifyTrusted,
        idempotencyKey: idempotencyKey,
      );
      final req = await api.submitSos(payload);
      if (mounted) {
        ref.read(hapticServiceProvider).sosSent();
        context.go('/blind/sos/${req.id}');
      }
    } on ApiException catch (e) {
      _showError(e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<_ResolvedLocation> _resolveLocation() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      ).timeout(const Duration(seconds: 7));
      return _ResolvedLocation(
        pos.latitude,
        pos.longitude,
        pos.accuracy,
        'gps_current',
      );
    } catch (_) {
      // Honest fallback: a stored/simulated point, not real-time position.
      setState(() => _locationNote =
          'Lokasi saat ini tidak tersedia. Akan digunakan titik tersimpan (Simulasi), bukan posisi real-time.');
      return const _ResolvedLocation(-7.5971, 110.2040, 500, 'stored_fallback');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Gagal: $message')));
  }
}

class _ResolvedLocation {
  const _ResolvedLocation(this.latitude, this.longitude, this.accuracyM, this.source);
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String source;
}

/// SOS status screen — shows honest backend state + timeline + actions.
class SosStatusScreen extends ConsumerStatefulWidget {
  const SosStatusScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<SosStatusScreen> createState() => _SosStatusScreenState();
}

class _SosStatusScreenState extends ConsumerState<SosStatusScreen> {
  late Future<EmergencyRequest> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<EmergencyRequest> _load() {
    return ref.read(apiRepositoryProvider).getSos(widget.requestId);
  }

  void _refresh() {
    setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return NetraScaffold(
      title: 'Status Bantuan',
      body: FutureBuilder<EmergencyRequest>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Column(
              children: [
                const Text('Tidak dapat memuat status.'),
                const SizedBox(height: 12),
                PrimaryActionButton(
                  label: 'Coba Lagi',
                  onPressed: _refresh,
                ),
              ],
            );
          }
          final req = snapshot.data!;
          return _buildStatus(req);
        },
      ),
    );
  }

  Widget _buildStatus(EmergencyRequest req) {
    final accent = switch (req.state) {
      EmergencyState.open => Colors.orange,
      EmergencyState.accepted => Colors.lightBlue,
      EmergencyState.enRoute => Colors.blue,
      EmergencyState.arrived => Colors.green,
      EmergencyState.completed => Colors.green.shade700,
      EmergencyState.cancelled => Colors.grey,
      EmergencyState.failed || EmergencyState.offlinePending => Colors.red,
      _ => Colors.orange,
    };

    final statusText = req.offlinePending
        ? 'Permintaan belum terkirim karena tidak ada internet. '
            'Akan disinkronkan otomatis.'
        : req.state.label;
    final canCancel =
        req.state == EmergencyState.open && !req.offlinePending;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AccessibleStatusCard(
          title: 'Status permintaan',
          statusLabel: statusText,
          statusColor: accent,
          subtitle: req.isSimulated ? 'SIMULASI' : null,
          icon: Icons.info_outline,
        ),
        const SizedBox(height: 16),
        if (req.helperName != null)
          AccessibleStatusCard(
            title: 'Penolong',
            statusLabel: '${req.helperName} menangani permintaan Anda.',
            statusColor: Colors.lightBlue,
          ),
        if (req.offlinePending) ...[
          const SizedBox(height: 16),
          PrimaryActionButton(
            label: 'Hubungi Kontak Tepercaya',
            icon: Icons.call_outlined,
            onPressed: () => context.go('/blind/contacts'),
          ),
        ],
        const SizedBox(height: 24),
        Text('Riwayat permintaan', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        EmergencyStateTimeline(request: req),
        const SizedBox(height: 24),
        _ActionRow(
          state: req.state,
          onCancel: canCancel ? () => _cancel(req) : null,
          onConfirm: req.state == EmergencyState.arrived
              ? () => _confirmAssistance(req)
              : null,
          onRefresh: _refresh,
        ),
        const SizedBox(height: 8),
        if (req.state == EmergencyState.enRoute)
          Text(
            'Penolong sedang menuju lokasi Anda. Tunggu instruksi atau konfirmasi kedatangan.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
      ],
    );
  }

  Future<void> _cancel(EmergencyRequest req) async {
    try {
      await ref.read(apiRepositoryProvider).cancelSos(req.id);
      _refresh();
    } on ApiException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _confirmAssistance(EmergencyRequest req) async {
    await ref.read(apiRepositoryProvider).confirmAssistance(req.id);
    ref.read(hapticServiceProvider).success();
    _refresh();
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.state,
    this.onCancel,
    this.onConfirm,
    required this.onRefresh,
  });

  final EmergencyState state;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (onConfirm != null)
          PrimaryActionButton(
            label: 'Saya Sudah Menerima Bantuan',
            icon: Icons.thumb_up_alt_outlined,
            onPressed: onConfirm,
          ),
        if (onCancel != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onCancel,
            icon: const Icon(Icons.cancel_outlined),
            label: const Text('Batalkan Permintaan'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ],
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Muat Ulang Status'),
        ),
      ],
    );
  }
}

/// Offline status placeholder: honest not-sent message.
class SosOfflineScreen extends StatelessWidget {
  const SosOfflineScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NetraScaffold(
      title: 'Status Bantuan',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AccessibleStatusCard(
            title: 'Permintaan belum terkirim',
            statusLabel: 'Internet tidak tersedia. Permintaan disimpan dan akan '
                'dikirim saat koneksi pulih.',
            statusColor: Colors.red,
          ),
          const SizedBox(height: 24),
          const Text(
            'Anda belum dapat menghubungi penolong. Gunakan tombol di bawah '
            'untuk menghubungi kontak tepercaya melalui aplikasi telepon bawaan.',
          ),
          const SizedBox(height: 16),
          PrimaryActionButton(
            label: 'Kontak Tepercaya',
            icon: Icons.contacts_outlined,
            onPressed: () => context.go('/blind/contacts'),
          ),
          const SizedBox(height: 12),
          PrimaryActionButton(
            label: 'Kembali ke Beranda',
            filled: false,
            onPressed: () => context.go('/blind/home'),
          ),
        ],
      ),
    );
  }
}
