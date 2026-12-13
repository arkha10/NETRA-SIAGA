# NETRA SIAGA Shared API Contracts (mobile app <-> backend)

This package holds the canonical API contracts exported directly from `services/api` (branch `2_backend`) so `apps/mobile` (branch `1_mobile`) can build and test against exact DTOs without guessing field names.

## Files
- `openapi.json`: Auto-generated OpenAPI 3.1 schema for all `/api/v1/*` REST endpoints and `/health/*`.
- `websocket_events.json`: Event envelope and payload schemas for `/api/v1/ws`.
- `seed_demo_fixtures.json`: Synthetic `SIMULASI` demo accounts, invite code, and sample payloads for `MockApiClient`.

## Key Integration Guarantees
1. **Prefix:** `/api/v1` (ISO-8601 UTC timestamps).
2. **Error Format:** `{ "error": { "code": "...", "message": "...", "request_id": "..." } }`.
3. **SOS Authoritative States:** `created`, `queued`, `notified`, `accepted`, `en_route`, `arrived`, `assistance_confirmed`, `completed`, `cancelled`, `expired`, `failed_to_send`, `escalated`, `reassigned`. Client offline queue state (`pending_offline`) remains local until backend accepts `POST /api/v1/sos`.
4. **Location Privacy:** `GET /api/v1/helpers/requests` never exposes exact `latitude`/`longitude`. Precise coordinates are only included in `SOSResponse` when `precise_location_visible == true` (requester, assigned helper with active grant + consent, permitted trusted contact, or active-SOS community coordinator).
5. **MAGMA Provenance:** Every `/api/v1/magma/*` response includes `source` (`"MAGMA Indonesia, PVMBG"`), `fetched_at`, `source_published_at`, `stale`, `raw_reference`, `disclaimer`, and `data`.
