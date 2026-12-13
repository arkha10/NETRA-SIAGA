# Backend Dependencies (Locked Versions & Licenses)

Locked via `services/api/uv.lock` (Python 3.12+ / 3.13 compatible).

| Package | Version | Scope | Source | License |
|---|---|---|---|---|
| `fastapi` | `0.135.4` | Runtime | https://github.com/fastapi/fastapi | MIT |
| `uvicorn` | `0.35.0` | Runtime | https://github.com/encode/uvicorn | BSD-3-Clause |
| `pydantic` | `2.14.4` | Runtime | https://github.com/pydantic/pydantic | MIT |
| `pydantic-settings` | `2.16.4` | Runtime | https://github.com/pydantic/pydantic-settings | MIT |
| `SQLAlchemy` | `2.0.59` | Runtime | https://www.sqlalchemy.org | MIT |
| `alembic` | `1.20.1` | Runtime | https://alembic.sqlalchemy.org | MIT |
| `psycopg` | `3.3.10` | Runtime | https://psycopg.org/ | LGPL-3.0-only |
| `psycopg-binary` | `3.3.10` | Runtime | https://psycopg.org/ | LGPL-3.0-only |
| `aiosqlite` | `0.22.1` | Local dev / tests | https://github.com/omnilib/aiosqlite | MIT |
| `redis` | `5.3.1` | Runtime (Valkey client) | https://github.com/redis/redis-py | MIT |
| `httpx` | `0.29.0` | Runtime | https://github.com/encode/httpx | BSD-3-Clause |
| `argon2-cffi` | `25.1.0` | Runtime | https://github.com/hynek/argon2-cffi | MIT |
| `PyJWT` | `2.15.1` | Runtime | https://github.com/jpadilla/pyjwt | MIT |
| `nh3` | `0.3.8` | Runtime (HTML sanitizer) | https://github.com/messense/nh3 | MIT |
| `pytest` | `9.2.0` | Dev / Testing | https://github.com/pytest-dev/pytest | MIT |
| `pytest-asyncio` | `1.5.0` | Dev / Testing | https://github.com/pytest-dev/pytest-asyncio | Apache-2.0 |
| `pip-audit` | `2.10.1` | Dev / Security Audit | https://github.com/pypa/pip-audit | Apache-2.0 |
