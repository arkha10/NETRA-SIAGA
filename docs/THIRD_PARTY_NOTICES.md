# Third-Party Notices & Open-Source Licenses (NETRA SIAGA)

This file records all third-party runtime libraries, infrastructure software, optional AI components, and external data sources used by the NETRA SIAGA backend (`2_backend`). Mobile dependencies from mobile app (`MOBILE_DEPENDENCIES.md`) are merged here upon branch integration.

## 1. Backend Python Runtime Libraries
See [BACKEND_DEPENDENCIES.md](BACKEND_DEPENDENCIES.md) for exact pinned versions from `services/api/uv.lock`. All runtime packages use permissive open-source licenses (MIT, BSD-3-Clause, Apache-2.0) or LGPL-3.0 (`psycopg`).

## 2. Infrastructure & Container Components (`infra/docker-compose.yml`)
| Component | Image / Version | Source | License | Role |
|---|---|---|---|---|
| PostgreSQL | `16-alpine` (in `postgis/postgis:16-3.4-alpine`) | https://www.postgresql.org | PostgreSQL License | Relational database |
| PostGIS | `3.4` (in `postgis/postgis:16-3.4-alpine`) | https://postgis.net | GPL-2.0-or-later (runs as separate database service) | Spatial queries & GiST indexes |
| Valkey | `valkey/valkey:8-alpine` | https://github.com/valkey-io/valkey | BSD-3-Clause | Server cache & rate-limit windows |
| Caddy | `caddy:2.9-alpine` | https://github.com/caddyserver/caddy | Apache-2.0 | Reverse proxy & automatic HTTPS |
| Python | `python:3.12-slim` | https://www.python.org | PSF License 2.0 | API container runtime |

## 3. Optional Profiles (Disabled by Default)
| Component | Version / Source | License | Notes |
|---|---|---|---|
| `llama.cpp` | `ghcr.io/ggml-org/llama.cpp:server` (https://github.com/ggml-org/llama.cpp) | MIT | Local CPU inference runtime (`--profile ai`) |
| `Qwen/Qwen3-1.7B` | https://huggingface.co/Qwen/Qwen3-1.7B | Apache-2.0 (verify GGUF model card before bundling) | Optional draft content assistant; core SOS works without it |
| `ntfy` | `binwiederhier/ntfy:v2.11.0` (https://github.com/binwiederhier/ntfy) | Apache-2.0 / GPL-2.0 dual-licensed | Optional self-hosted push (`--profile push`) |

## 4. Data Sources & Attribution
- **MAGMA Indonesia, PVMBG (Badan Geologi, Kementerian ESDM):** Official geohazard API (`https://vsi.esdm.go.id/data/api`) and `pmbgi:*` WMS map layers. All ownership of MAGMA API, data, and systems remains with PVMBG. NETRA SIAGA is not an official PVMBG warning channel.
- **OpenStreetMap (Optional Reference):** Data available under Open Database License (ODbL), copyright OpenStreetMap contributors (`https://www.openstreetmap.org/copyright`).
