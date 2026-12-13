# NETRA SIAGA

Pelatihan kesiapsiagaan Orientasi & Mobilitas (O&M) dan bantuan evakuasi berbasis komunitas untuk penyandang tunanetra, dengan konteks geohazard resmi dari **MAGMA Indonesia, PVMBG** (MAGMA API Hackathon 2026).

> **Disclaimer:** NETRA SIAGA bukan kanal peringatan resmi PVMBG, Badan Geologi, maupun Kementerian ESDM. Data MAGMA ditampilkan apa adanya dan tidak pernah dimodifikasi.

Satu codebase monorepo dengan beberapa peran (mode):

- **Warga Tunanetra** — onboarding aksesibilitas bersuara, home 4 aksi besar, latihan (audio/haptic), rute latihan yang di-validasi manusia, SOS, kontak tepercaya. Navigasi **voice-first** dengan asisten AI (mock) yang bereaksi terhadap input suara.
- **Penolong Komunitas** — profi + verifikasi, ketersediaan, inbox permintaan, accept → en-route → arrived → complete, lokasi presisi hanya setelah accept.
- **Koordinator** — (minimal) ringkasan komunitas, antrean verifikasi penolong, SOS aktif.

## Branch & Monorepo Layout

- `1_mobile`: Aplikasi mobile Flutter Android-first & aksesibilitas TalkBack + asisten suara (Agent 1).
- `2_backend`: Backend FastAPI, PostgreSQL/PostGIS, Valkey, MAGMA OPEN API v2 adapter, SOS atomic dispatch, WebSocket realtime, optional local AI draft service, Docker Compose + Caddy HTTPS, dan kontrak OpenAPI (Agent 2).

```text
apps/
  mobile/   # Flutter app (Agent 1)
packages/
  api_contracts/   # DTO bersama mobile ↔ backend
services/
  api/             # Backend FastAPI (Agent 2)
infra/             # Docker Compose, Caddy, deploy scripts
docs/              # openapi.json, deployment, security, dependency reports
```

## Persyaratan build

- Flutter 3.27.4+ (stable), Dart 3.6+
- Android SDK (platform 36, build-tools 36.0.0) + JDK 17
- Backend: Python 3 + `uv`

## Menjalankan Mobile

```bash
cd apps/mobile
flutter pub get
flutter run                  # pilih perangkat/emulator Android
```

Tanpa `API_BASE_URL`, aplikasi memakai `MockApiClient` (mode demo, data SIMULASI).

Untuk menunjuk backend (lihat Quick Start Backend di bawah):

```bash
# Emulator Android (localhost host machine):
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000

# Perangkat fisik (ganti <IP-LAN> dengan IP komputer tempat backend jalan):
flutter run --dart-define=API_BASE_URL=http://<IP-LAN>:8000

# Build APK yang tersambung backend:
flutter build apk --release --dart-define=API_BASE_URL=http://<IP-LAN>:8000
```

## Quick Start (Backend)

```bash
cd services/api
uv sync
cp ../../.env.example .env
uv run alembic upgrade head
uv run python -m app.seed
uv run uvicorn app.main:app --reload --port 8000
```

Uji backend: `cd services/api && uv run pytest -v`

## Asisten AI (Mock, on-device)

Aplikasi mobile menyertakan **`MockAiAssistant`** (`apps/mobile/lib/core/ai/mock_ai_assistant.dart`) yang membuat demo terasa seperti memiliki AI: ia memberi respons kontekstual Bahasa Indonesia setelah "berpikir" singkat ketika pengguna memberi input suara. Ini berdiri di posisi service AI backend opsional (Agent 2, F-15) dan:

- tidak pernah memalsukan data kebencanaan resmi;
- tidak pernah memutuskan tindakan evakuasi;
- tidak pernah membocorkan lokasi sensitif.

## Test

```bash
cd apps/mobile
flutter analyze
flutter test
```

Cakupan test mobile: state machine SOS (mock), idempotency, kontak, stream realtime, prioritas TTS, penyimpanan offline (outbox/cache), parser perintah suara, asisten AI mock, dan widget tombol aksi.

## Build APK

```bash
cd apps/mobile
flutter build apk --debug
flutter build apk --release   # perlu signing (lihat catatan di bawah)
```

Output: `build/app/outputs/flutter-apk/app-debug.apk` / `app-release.apk`.

> **Catatan signing:** untuk demo hackathon, gunakan `app-debug.apk` (auto-signed debug) atau buat keystore sendiri; jangan commit keystore.

## Shared Contracts

- OpenAPI 3.1 schema: `packages/api_contracts/openapi.json` (mirror di `docs/openapi.json`)
- WebSocket event contracts: `packages/api_contracts/websocket_events.json`
- Synthetic `SIMULASI` demo accounts & fixtures: `packages/api_contracts/seed_demo_fixtures.json`

## Dokumentasi Backend

- Deployment & backup runbook: `docs/deployment.md`
- Security & compliance controls: `docs/security.md`
- Dependency vulnerability scan: `docs/pip_audit_report.md`
- Open-source licenses & notices: `docs/THIRD_PARTY_NOTICES.md` dan `docs/BACKEND_DEPENDENCIES.md`

## Privasi & kepatuhan

- Tidak menyimpan/display koordinat rumah pengguna ke publik.
- SOS offline tidak pernah diklaim terkirim (`pending_offline`).
- Semua data MAGMA wajib memuat atribusi sumber + timestamp (backend).
- Tidak ada kredensial MAGMA di sisi client maupun di repo (`.env.example` hanya berisi placeholder).
- Bukan kanal peringatan resmi PVMBG.
