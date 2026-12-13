# NETRA SIAGA Security & Compliance Controls

## 1. MAGMA API Security & Integrity
- **Backend-Only Credentials:** `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, and upstream Bearer tokens exist strictly in server environment variables and server-side cache (`MagmaTokenProvider`). No secrets are stored in client code, `.env.example`, Git history, or container images.
- **Single-Flight Login & Rate Budget:** `MagmaTokenProvider` uses an async lock to enforce at most 1 login per hour per credential and reuses tokens until `expired_at`. `MagmaService` enforces minimum 3-second polling intervals, conservative minute/day budgets, and persistent cache fallback (`stale: true` with original `fetched_at`).
- **No Undocumented Endpoints or Scanning:** Only documented endpoints from `MAGMA OPEN API v2` are allowlisted. Detail endpoints that increment upstream hit counters are invoked strictly on user demand.
- **Verbatim Official Status & Attribution:** Official status levels, magnitudes, and recommendations are never modified or predicted. `volcano_advisory` (`indga = 0`) is explicitly marked `is_krb_zone: false`. Every MAGMA response carries `source: "MAGMA Indonesia, PVMBG"`, `fetched_at`, `source_published_at` (when upstream provides it), `stale`, and the disclaimer `"NETRA SIAGA bukan kanal peringatan resmi PVMBG."`.
- **HTML Sanitization:** Upstream narrative strings containing HTML tags are stripped via `nh3` before being returned to clients.

## 2. Application Security & Privacy Controls
- **Authentication:** Passwords hashed with Argon2id (`argon2-cffi`). JWT access and refresh tokens include `jti` revocation checked on every authenticated request and WebSocket connection. No public registration for coordinator/admin roles.
- **Community-Scoped RBAC & Privacy:**
  - Helpers must be manually verified (`verification_status = verified`) by a coordinator of the same community before accessing the SOS inbox.
  - `GET /api/v1/helpers/requests` and pre-accept WebSocket notifications expose only coarse area labels and approximate distance bands, never precise coordinates.
  - Exact SOS coordinates are disclosed only through an active `LocationAccessGrant` created atomically on helper acceptance when requester `consent_snapshot` permits it, and are automatically revoked upon SOS completion, cancellation, or reassignment.
  - No public directory of blind residents or home coordinates exists.
- **Atomic Concurrency Protection:** `POST /api/v1/helpers/requests/{id}/accept` executes a database-level atomic compare-and-swap update (`UPDATE ... WHERE state IN (...)`), preventing two concurrent helpers from both becoming lead helper.
- **Log Redaction & Security Headers:** Structured JSON logs automatically redact credentials, tokens, emails, phone numbers, and exact `latitude`/`longitude`. HTTP responses set `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store` on sensitive routes, and HSTS in production.
- **AI Governance:** Optional local AI (`Qwen3-1.7B` via `llama.cpp`) is disabled by default, never used in the SOS dispatch path, produces `draft` records only, runs deterministic number/claim validation, and requires explicit human approval before publication.

## 3. Dependency Vulnerability Audit
Automated vulnerability scanning is executed using `pip-audit` against the locked backend environment. See [pip_audit_report.md](pip_audit_report.md).

## 4. AI Assistance Disclosure (Hackathon Rule Article 9)
AI coding assistants were used during backend architecture planning, FastAPI/SQLAlchemy scaffolding, automated test generation, and documentation drafting. All generated code, security controls, and tests were reviewed and verified by running automated unit, concurrency, privacy, and dependency security audits.
