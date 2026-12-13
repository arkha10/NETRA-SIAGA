# NETRA SIAGA

Aplikasi Android-first (Flutter) untuk **pelatihan kesiapsiagaan dan bantuan
evakuasi berbasis komunitas** bagi penyandang tunanetra. Proyek untuk
**MAGMA API Hackathon 2026** (PVMBG/ESDM).

Satu codebase dengan beberapa peran (mode):

- **Warga Tunanetra** — onboarding aksesibilitas, home 4 aksi besar, latihan
  (audio/haptic), rute latihan yang di-validasi manusia, SOS, dan kontak
  tepercaya.
- **Penolong Komunitas** — profi + verifikasi, ketersediaan, inbox permintaan,
  accept → en-route → arrived → complete, lokasi presisi hanya setelah accept.
- **Koordinator** — (minimal) ringkasan komunitas, antrean verifikasi penolong,
  SOS aktif.

## Struktur monorepo

```text
apps/
  mobile/   # Flutter app (Agent 1) — repo ini
packages/
  api_contracts/   # DTO bersama mobile ↔ backend (Agent 2)
```

> Backend (FastAPI/MAGMA/AI) dikerjakan Agent 2. Aplikasi mobile berjalan
> penuh dengan **mode mock** (data SIMULASI) sampai backend tersedia.
> **Tidak ada kredensial MAGMA** di sisi client.

## Persyaratan build

- Flutter 3.27.4+ (stable), Dart 3.6+
- Android SDK (platform 35, build-tools 35.0.0) + JDK 17

## Menjalankan

```bash
cd apps/mobile
flutter pub get
flutter run                  # pilih perangkat/emulator Android
```

Untuk menunjuk backend NETRA SIAGA (branch `2_backend`, FastAPI):

```bash
# Emulator Android (localhost host machine):
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000

# Perangkat fisik (ganti <IP-LAN> dengan IP komputer tempat backend jalan):
flutter run --dart-define=API_BASE_URL=http://<IP-LAN>:8000

# Build APK yang tersambung backend:
flutter build apk --release --dart-define=API_BASE_URL=http://<IP-LAN>:8000
```

Tanpa `API_BASE_URL`, aplikasi memakai `MockApiClient` (mode demo, data SIMULASI).

### Catatan integrasi backend
- Klien mobile **tidak pernah** berbicara langsung ke MAGMA; semua lewat backend.
- `HttpApiClient` (lib/core/api/http_api_client.dart) memakai `dio`, mengirim
  `Authorization: Bearer <access_token>`, dan melakukan **auto-provision
  akun demo** (`demo_blind` / `demo_helper` + password deterministik) saat
  pertama kali tersambung — jadi aplikasi voice-first tetap bisa langsung
  terhubung tanpa layar login manual. Token disimpan di `SharedPreferences`
  (secure storage Android adalah tindak lanjut).
- Mapping kontrak disesuaikan dengan `docs/openapi.json` (branch `2_backend`):
  state SOS (`created/queued/notified → open`, `en_route`, dsb.),
  accessibility (`audio_rate/haptic_enabled`), trusted contact
  (`contact_name/contact_channel/relationship_label`), helper
  (`availability`/`verification_status`), dan training (`lesson_json`).
- WebSocket realtime (`/api/v1/ws`) belum disambungkan (stream kosong); UI
  menyegarkan status via `GET /sos/{id}`.

## Test

```bash
cd apps/mobile
flutter analyze
flutter test
```

Cakupan test saat ini: state machine SOS (mock), idempotency, kontak,
stream realtime, prioritas TTS, penyimpanan offline (outbox/cache), dan widget
tombol aksi.

## Build APK

```bash
cd apps/mobile
flutter build apk --debug
flutter build apk --release   # perlu signing (lihat catatan di bawah)
```

Output: `build/app/outputs/flutter-apk/app-debug.apk` / `app-release.apk`.

> **Catatan signing:** untuk demo hackathon, gunakan `app-debug.apk`
> (auto-signed debug) atau buat keystore sendiri; jangan commit keystore.

## Mode demo

Semua data contoh adalah sintetis dan **berlabel SIMULASI**. Flow demo utama:
1. Pilih peran **Warga Tunanetra** → Atur kecepatan TTS + getaran.
2. Dari home: **Mulai Latihan** → buka modul → mainkan langkah dengan audio.
3. **Latihan Rute Saya** → buka rute tervalidasi → panduan landmark.
4. **Minta Bantuan Sekarang** → konfirmasi → status SOS (timeline).
5. Ganti peran **Penolong Komunitas** → Terima → Menuju → Tiba → Selesai.
6. **Koordinator** → lihat ringkasan dan verifikasi.

## Privasi & kepatuhan

- Tidak menyimpan/display koordinat rumah pengguna ke publik.
- SOS offline tidak pernah diklaim terkirim (`pending_offline`).
- Semua data MAGMA wajib memuat atribusi sumber + timestamp (backend).
- Bukan kanal peringatan resmi PVMBG.
