# NETRA SIAGA Deployment & Operations Runbook

## 1. Local Development (Windows / macOS / Linux without Docker)

Requirements: Python 3.11+ and `uv`.

```bash
cd services/api
uv sync
cp ../../.env.example .env
# Edit .env with your MAGMA_APP_ID and MAGMA_SECRET_KEY (never commit .env)
uv run alembic upgrade head
uv run python -m app.seed
uv run uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Interactive OpenAPI docs: `http://localhost:8000/docs`  
Health checks: `http://localhost:8000/health/live` and `http://localhost:8000/health/ready`

## 2. Production Deployment (Oracle Cloud Always Free / Ubuntu Server LTS + Docker Compose + Caddy HTTPS)

Note on open-source transparency: All application runtime software (FastAPI, PostgreSQL, PostGIS, Valkey, Caddy, optional llama.cpp + Qwen3-1.7B) is open source. Cloud infrastructure (e.g., Oracle Cloud Always Free Ampere A1 VM, 2 OCPU / 12 GB RAM) is a proprietary hosting provider, not open-source software.

### Provisioning Steps
1. Provision an Ubuntu Server LTS VM (Oracle Cloud Always Free Ampere A1 in home region, or university/community Linux VM fallback).
2. Create a non-root `deploy` user with SSH key-only login and open firewall ports `22` (admin IP only), `80`, and `443`. Never expose ports `5432` (PostgreSQL), `6379` (Valkey), or `8080` (llama-server) publicly.
3. Install Docker Engine and Docker Compose plugin.
4. Clone repository and checkout branch `2_backend`:
   ```bash
   git clone -b 2_backend https://github.com/arkha10/NETRA-SIAGA.git
   cd NETRA-SIAGA
   cp .env.example .env
   chmod 600 .env
   ```
5. Edit `.env` with strong random `JWT_SECRET` (>= 32 chars), `POSTGRES_PASSWORD`, `DOMAIN`, `APP_BASE_URL`, `CORS_ORIGINS`, `MAGMA_APP_ID`, and `MAGMA_SECRET_KEY`. Keep `AI_ENABLED=false` and `NTFY_ENABLED=false` unless explicitly enabled.
6. Point DNS `A` record for `DOMAIN` to the VM public IP so Caddy automatically provisions TLS certificates via Let's Encrypt ACME.
7. Start the required stack:
   ```bash
   docker compose -f infra/docker-compose.yml up -d --build
   ```
8. Optional demo seed (synthetic `SIMULASI` data only):
   ```bash
   docker compose -f infra/docker-compose.yml exec api uv run --no-dev python -m app.seed
   ```
9. Verify HTTPS and health endpoints:
   ```bash
   ./infra/scripts/healthcheck.sh "https://${DOMAIN}"
   ```

### Optional Profiles (Disabled by Default)
- **Local AI Drafts (`Qwen3-1.7B` GGUF + `llama.cpp`):** Place the verified Apache-2.0 GGUF model and license copy in `models/`, set `AI_ENABLED=true`, then run `docker compose -f infra/docker-compose.yml --profile ai up -d`.
- **Self-hosted Push (`ntfy` + UnifiedPush):** Set `NTFY_ENABLED=true`, then run `docker compose -f infra/docker-compose.yml --profile push up -d` and verify on a physical Android device with a UnifiedPush distributor.

## 3. Database Backup & Restore
- Backup: `./infra/backup/backup_postgres.sh` (creates `chmod 600` gzipped SQL dump in `/var/backups/netra-siaga`).
- Restore: `./infra/backup/restore_postgres.sh /var/backups/netra-siaga/netra_<timestamp>.sql.gz`.

## 4. Why Render / Koyeb / Supabase Free Tiers Are Not Primary
Render Free web services spin down after idle and expire free Postgres after 30 days; Koyeb Free instances are ephemeral with 512 MB RAM and scale-to-zero; Supabase Free pauses on low activity and is a managed proprietary service. A persistent VM with Docker Compose ensures stateful SOS dispatch availability.
