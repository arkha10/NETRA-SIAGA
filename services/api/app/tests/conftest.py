import os
from collections.abc import AsyncGenerator

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

from app.core.cache import InMemoryTTLCache
from app.core.config import Settings
from app.db.base import Base
from app.main import create_app
from app.seed import seed_demo_data


@pytest_asyncio.fixture
async def test_app(tmp_path):
    db_file = tmp_path / "test_netra.db"
    settings = Settings(
        app_env="test",
        database_url=f"sqlite+aiosqlite:///{db_file.as_posix()}",
        valkey_url="memory://",
        jwt_secret="test_secret_key_for_unit_tests_at_least_32_bytes_long",
        magma_app_id="00000000-0000-0000-0000-000000000001",
        magma_secret_key="test-magma-secret",
        magma_scheduler_enabled=False,
        ai_enabled=False,
    )
    cache = InMemoryTTLCache()
    app = create_app(settings_override=settings, cache_override=cache, auto_create_tables=True)
    async with app.state.engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    async with app.state.session_factory() as db:
        await seed_demo_data(db, settings)
    yield app
    await cache.close()
    await app.state.engine.dispose()
    if db_file.exists():
        os.remove(db_file)


@pytest_asyncio.fixture
async def client(test_app) -> AsyncGenerator[AsyncClient, None]:
    transport = ASGITransport(app=test_app)
    async with AsyncClient(transport=transport, base_url="http://testserver") as ac:
        yield ac


async def login_as(client: AsyncClient, username: str, password: str = "SimulasiPassword123!") -> dict:
    resp = await client.post("/api/v1/auth/login", json={"username": username, "password": password})
    assert resp.status_code == 200, resp.text
    return resp.json()


def auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}
