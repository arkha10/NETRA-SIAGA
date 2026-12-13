# MOBILE_DEPENDENCIES.md — NETRA SIAGA (Agent 1)

Versi yang tercantum adalah versi terkunci dari `apps/mobile/pubspec.lock`
(Flutter 3.27.4, Dart 3.6.2). Daftar ini diserahkan ke Agent 2 untuk
digabungkan ke `THIRD_PARTY_NOTICES.md` bersama dependency backend.
**Lisensi di bawah adalah lisensi yang diketahui; audit final wajib diverifikasi
terhadap versi terkunci di pub.dev/sebelum rilis.**

## Dependensi langsung (runtime)

| Paket | Versi | Sumber | Lisensi (best-known) | Fungsi |
|---|---|:|---:|---|
| flutter_riverpod | 2.6.1 | pub.dev | MIT | State management (Riverpod) |
| go_router | 14.8.1 | pub.dev | BSD-3-Clause | Routing |
| dio | 5.11.1 | pub.dev | MIT | HTTP client (API backend) |
| sqlite3 | 2.9.4 | pub.dev | MIT | Offline SQLite |
| sqlite3_flutter_libs | 0.5.42 | pub.dev | MIT | Bundling native SQLite |
| path_provider | 2.1.5 | pub.dev | BSD-3-Clause | Path direktori dokumen |
| path | 1.9.x | pub.dev | BSD-3-Clause | Manipulasi path |
| geolocator | 13.0.4 | pub.dev | MIT | GPS/lokasi |
| sensors_plus | 6.1.2 | pub.dev | BSD-3-Clause | Sensor (kompas/kom) |
| permission_handler | 11.4.0 | pub.dev | MIT | Izin runtime |
| connectivity_plus | 6.1.5 | pub.dev | MIT | Status online/offline |
| flutter_tts | 4.2.5 | pub.dev | MIT | TTS (engine Android) |
| flutter_map | 7.0.2 | pub.dev | BSD-3-Clause | Peta helper/koordinator (WMS) |
| latlong2 | 0.9.1 | pub.dev | Apache-2.0 | Geometri peta |
| url_launcher | 6.3.2 | pub.dev | BSD-3-Clause | Call/SMS native fallback |
| shared_preferences | 2.5.3 | pub.dev | BSD-3-Clause | Preference ringan |
| intl | 0.19.0 | pub.dev | BSD-3-Clause | Tanggal/angka |
| uuid | 4.7.0 | pub.dev | MIT | Idempotency key |
| speech_to_text | 7.x | pub.dev | BSD-3-Clause | Speech-to-text (voice input) |
| api_contracts | 0.1.0 | ./packages/api_contracts (path) | BSD-style (Dart) | DTO bersama mobile↔backend |

## Keputusan lisensi penting

- **TTS:** MVP memakai `flutter_tts` → engine TTS Android (bisa jadi proprietary,
  mis. Google TTS). Ini **bukan** jalur tunggal final. Rencana offline TTS
  `sherpa_onnx` (Apache-2.0) + voice Piper `id_ID` **hanya jika** `MODEL_CARD`
  voice mengizinkan; jika tidak, fallback `eSpeak NG` (GPL-3.0). Pemeriksaan
  ini dilakukan sebelum long-press voice apa pun.
- **Peta:** `flutter_map` + layer WMS publik `pmbgi:*`. Tidak memakai Firebase,
  Google Maps SDK, Mapbox hosted, atau tile provider berbayar.
- **Notifikasi:** tanpa FCM; realtime via WebSocket (backend), push ke opsional
  (ntfy/UnifiedPush) dikerjakan Agent 2.
- **Tidak ada kredensial MAGMA** di aplikasi. Semua panggilan MAGMA lewat
  backend (Agent 2). Repo ini bebas rahasia.

## Catatan TTS/audio

- `SpeechService` abstraksi (lib/core/audio/speech_service.dart) dengan
  implementasi `SystemTtsSpeechService` (flutter_tts). Kontrol pause/resume/
  repeat/stop/rate sudah tersedia.
- Unit test prioritas antrean: `test/speech_priority_test.dart`.
