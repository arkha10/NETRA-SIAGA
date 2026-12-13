from contextlib import asynccontextmanager
from typing import Optional

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text

from app.api.v1 import auth, community, magma, sos, training, ws
from app.core.cache import CachePort, create_cache
from app.core.config import Settings, get_settings
from app.core.errors import register_exception_handlers
from app.core.logging import configure_logging
from app.core.middleware import SecurityAndRequestMiddleware
from app.db.base import Base, utcnow
from app.db.session import build_engine, build_session_factory
from app.schemas.common import HealthResponse
from app.services.magma.client import MagmaService
from app.services.magma.scheduler import MagmaScheduler
from app.services.magma.token_provider import MagmaTokenProvider
from app.services.notifications.ws_manager import WebSocketManager
import app.models  # noqa: F401


def create_app(
    settings_override: Optional[Settings] = None,
    cache_override: Optional[CachePort] = None,
    magma_service_override: Optional[MagmaService] = None,
    auto_create_tables: bool = True,
) -> FastAPI:
    configure_logging()
    settings = settings_override or get_settings()
    settings.validate_production_safety()

    engine = build_engine(settings)
    session_factory = build_session_factory(engine)
    cache = cache_override or create_cache(settings.valkey_url)
    ws_manager = WebSocketManager()
    token_provider = MagmaTokenProvider(settings=settings, cache=cache)
    magma_service = magma_service_override or MagmaService(
        settings=settings,
        cache=cache,
        token_provider=token_provider,
    )
    scheduler = MagmaScheduler(
        settings=settings,
        magma_service=magma_service,
        session_factory=session_factory,
    )

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        if auto_create_tables:
            async with engine.begin() as conn:
                await conn.run_sync(Base.metadata.create_all)
        scheduler.start()
        try:
            yield
        finally:
            await scheduler.stop()
            await cache.close()
            await engine.dispose()

    app = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        description=(
            "NETRA SIAGA Backend API: Pelatihan kesiapsiagaan O&M, bantuan evakuasi berbasis komunitas, "
            "dan integrasi aman MAGMA OPEN API v2. NETRA SIAGA bukan kanal peringatan resmi PVMBG."
        ),
        lifespan=lifespan,
    )
    app.state.settings = settings
    app.state.engine = engine
    app.state.session_factory = session_factory
    app.state.cache = cache
    app.state.ws_manager = ws_manager
    app.state.magma_service = magma_service
    app.state.scheduler = scheduler

    app.add_middleware(SecurityAndRequestMiddleware, settings=settings)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origin_list,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-Request-ID"],
    )
    register_exception_handlers(app)

    @app.get("/health/live", response_model=HealthResponse, tags=["Health"])
    async def health_live() -> HealthResponse:
        return HealthResponse(
            status="ok",
            service=settings.app_name,
            timestamp=utcnow(),
            checks={"process": "up"},
        )

    @app.get("/health/ready", response_model=HealthResponse, tags=["Health"])
    async def health_ready() -> HealthResponse:
        db_ok = "ok"
        try:
            async with session_factory() as session:
                await session.execute(text("SELECT 1"))
        except Exception:
            db_ok = "error"
        cache_ok = "ok" if await cache.ping() else "degraded"
        overall = "ok" if db_ok == "ok" else "degraded"
        return HealthResponse(
            status=overall,
            service=settings.app_name,
            timestamp=utcnow(),
            checks={"database": db_ok, "cache": cache_ok},
        )

    api_prefix = "/api/v1"
    app.include_router(auth.router, prefix=api_prefix)
    app.include_router(community.router, prefix=api_prefix)
    app.include_router(sos.router, prefix=api_prefix)
    app.include_router(training.router, prefix=api_prefix)
    app.include_router(magma.router, prefix=api_prefix)
    app.include_router(ws.router, prefix=api_prefix)
    return app


app = create_app()
