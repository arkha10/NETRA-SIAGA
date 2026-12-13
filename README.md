# NETRA SIAGA

Pelatihan kesiapsiagaan Orientasi & Mobilitas (O&M) dan bantuan evakuasi berbasis komunitas untuk penyandang tunanetra, dengan konteks geohazard resmi dari **MAGMA Indonesia, PVMBG** (MAGMA API Hackathon 2026).

> **Disclaimer:** NETRA SIAGA bukan kanal peringatan resmi PVMBG, Badan Geologi, maupun Kementerian ESDM.

## Branch & Monorepo Layout
- `1_mobile`: Aplikasi mobile Flutter Android-first & aksesibilitas TalkBack (Agent 1).
- `2_backend`: Backend FastAPI, PostgreSQL/PostGIS, Valkey, MAGMA OPEN API v2 adapter, SOS atomic dispatch, WebSocket realtime, optional local AI draft service, Docker Compose + Caddy HTTPS, dan kontrak OpenAPI (Agent 2).

## Quick Start (Backend)
```bash
cd services/api
uv sync
cp ../../.env.example .env
uv run alembic upgrade head
uv run python -m app.seed
uv run uvicorn app.main:app --reload --port 8000
```

## Shared Contracts for Agent 1 (`1_mobile`)
- OpenAPI 3.1 schema: `packages/api_contracts/openapi.json` (mirror in `docs/openapi.json`)
- WebSocket event contracts: `packages/api_contracts/websocket_events.json`
- Synthetic `SIMULASI` demo accounts & fixtures: `packages/api_contracts/seed_demo_fixtures.json`

## Verification & Documentation
- Run backend tests: `cd services/api && uv run pytest -v`
- Deployment & backup runbook: `docs/deployment.md`
- Security & compliance controls: `docs/security.md`
- Dependency vulnerability scan: `docs/pip_audit_report.md`
- Open-source licenses & notices: `docs/THIRD_PARTY_NOTICES.md` and `docs/BACKEND_DEPENDENCIES.md`
