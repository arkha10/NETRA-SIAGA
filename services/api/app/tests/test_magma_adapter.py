import asyncio
from datetime import timedelta

import httpx
import pytest

from app.core.cache import InMemoryTTLCache
from app.core.config import Settings
from app.core.errors import AppError
from app.db.base import utcnow
from app.models.magma_audit import MagmaCache
from app.services.magma.client import MagmaService
from app.services.magma.normalizer import normalize_paginated_response
from app.services.magma.token_provider import MagmaTokenProvider


def _make_settings(**overrides) -> Settings:
    base = dict(
        app_env="test",
        database_url="sqlite+aiosqlite:///:memory:",
        valkey_url="memory://",
        jwt_secret="test_secret_key_for_unit_tests_at_least_32_bytes_long",
        magma_base_url="https://vsi.esdm.go.id/data/api",
        magma_app_id="00000000-0000-0000-0000-000000000001",
        magma_secret_key="test-magma-secret",
        magma_min_poll_interval_seconds=3,
    )
    base.update(overrides)
    return Settings(**base)


@pytest.mark.asyncio
async def test_single_flight_login_lock_and_token_reuse():
    login_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal login_calls
        if request.url.path.endswith("/login/stakeholder"):
            login_calls += 1
            return httpx.Response(
                200,
                json={"token": "tok_test_123", "type": "Bearer", "expired_at": "2026-12-30", "days_remaining": 17},
            )
        return httpx.Response(404)

    cache = InMemoryTTLCache()
    settings = _make_settings()
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http_client:
        provider = MagmaTokenProvider(settings, cache, http_client=http_client)
        tokens = await asyncio.gather(*[provider.get_token() for _ in range(10)])

    assert login_calls == 1
    assert all(t == "tok_test_123" for t in tokens)


@pytest.mark.asyncio
async def test_login_invalid_credentials_enters_cooldown():
    login_calls = 0

    def handler(_request: httpx.Request) -> httpx.Response:
        nonlocal login_calls
        login_calls += 1
        return httpx.Response(401, json={"message": "Invalid app_id or secret_key"})

    cache = InMemoryTTLCache()
    settings = _make_settings()
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http_client:
        provider = MagmaTokenProvider(settings, cache, http_client=http_client)
        with pytest.raises(AppError) as first_err:
            await provider.get_token()
        assert first_err.value.code == "MAGMA_AUTH_FAILED"

        with pytest.raises(AppError) as second_err:
            await provider.get_token()
        assert second_err.value.code == "MAGMA_LOGIN_COOLDOWN"

    assert login_calls == 1


@pytest.mark.asyncio
async def test_bearer_only_on_v2_and_public_my_location_no_bearer():
    seen_auth: dict[str, bool] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/login/stakeholder"):
            return httpx.Response(200, json={"token": "tok_v2", "expired_at": "2026-12-30"})
        seen_auth[request.url.path] = "authorization" in {k.lower() for k in request.headers.keys()}
        if request.url.path.endswith("/public/geohazard/my-location"):
            return httpx.Response(
                200,
                json={
                    "success": True,
                    "data": {
                        "provinsi": "JAWA TENGAH",
                        "kab_kota": "MAGELANG",
                        "volcano": {"id": 254, "namobj": "MERAPI", "indga": 3},
                        "volcano_advisory": {
                            "indga": 0,
                            "remark": "Pemodelan Lahar - survei deliniasi akurat masih berlangsung",
                        },
                        "ground_movement": None,
                        "earthquake": None,
                        "tsunami": None,
                    },
                },
            )
        if request.url.path.endswith("/v2/volcano/list/status-date"):
            return httpx.Response(
                200,
                json={
                    "data": [
                        {"ga_code": "MER", "ga_nama_gapi": "Merapi", "ga_status": 3, "note": "<b>Siaga</b>"}
                    ]
                },
            )
        return httpx.Response(404)

    cache = InMemoryTTLCache()
    settings = _make_settings()
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http_client:
        provider = MagmaTokenProvider(settings, cache, http_client=http_client)
        svc = MagmaService(settings, cache, provider, http_client=http_client)

        loc = await svc.get_location_context(None, lat=-7.542, lng=110.446)
        status = await svc.get_volcano_status(None)

    assert seen_auth["/data/api/public/geohazard/my-location"] is False
    assert seen_auth["/data/api/v2/volcano/list/status-date"] is True

    # volcano_advisory must not be labeled as KRB and null must stay null.
    assert loc["source"] == "MAGMA Indonesia, PVMBG"
    assert loc["data"]["volcano"]["indga"] == 3
    assert loc["data"]["volcano_advisory"]["indga"] == 0
    assert loc["data"]["volcano_advisory"]["is_krb_zone"] is False
    assert loc["data"]["tsunami"] is None

    # Official status level stays untouched while HTML tags are stripped safely.
    assert status["data"]["data"][0]["ga_status"] == 3
    assert status["data"]["data"][0]["note"] == "Siaga"


@pytest.mark.asyncio
async def test_my_location_bounds_and_wms_allowlist():
    cache = InMemoryTTLCache()
    settings = _make_settings()
    provider = MagmaTokenProvider(settings, cache)
    svc = MagmaService(settings, cache, provider)

    with pytest.raises(AppError) as err:
        await svc.get_location_context(None, lat=35.6, lng=139.6)
    assert err.value.status_code == 400
    assert err.value.code == "COORDINATES_OUT_OF_BOUNDS"

    wms = svc.get_wms_config()
    assert wms["data"]["required_params"]["version"] == "1.1.1"
    assert wms["data"]["required_params"]["srs"] == "EPSG:3857"
    assert wms["data"]["required_params"]["tiled"] is True
    assert wms["data"]["get_capabilities_enabled"] is False
    svc.validate_wms_layer("pmbgi:KRB_GA_2023_KSP")

    with pytest.raises(AppError) as layer_err:
        svc.validate_wms_layer("arbitrary:evil_layer")
    assert layer_err.value.code == "WMS_LAYER_NOT_ALLOWED"


def test_pagination_normalizer_handles_all_three_magma_shapes():
    std = normalize_paginated_response({"data": [{"id": 1}], "meta": {"current_page": 2, "last_page": 5, "total": 50}})
    assert std["pagination"]["mode"] == "standard"
    assert std["pagination"]["current_page"] == 2

    legacy = normalize_paginated_response({"current_page": 1, "last_page": 3, "total": 25, "data": [{"id": 9}]})
    assert legacy["pagination"]["mode"] == "legacy_flat"
    assert legacy["items"] == [{"id": 9}]

    p0 = normalize_paginated_response({"page": 0, "data": [{"id": "hc1"}]}, mode="page_zero")
    assert p0["pagination"]["mode"] == "page_zero"
    assert p0["pagination"]["current_page"] == 0


@pytest.mark.asyncio
async def test_poll_interval_guard_and_stale_db_cache_fallback(test_app):
    def fail_handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(503, json={"message": "upstream unavailable"})

    cache = InMemoryTTLCache()
    settings = _make_settings(magma_min_poll_interval_seconds=3)
    async with httpx.AsyncClient(transport=httpx.MockTransport(fail_handler)) as http_client:
        provider = MagmaTokenProvider(settings, cache, http_client=http_client)
        svc = MagmaService(settings, cache, provider, http_client=http_client)

        async with test_app.state.session_factory() as db:
            # Seed an expired DB cache record to confirm stale fallback preserves fetched_at.
            past = utcnow() - timedelta(minutes=30)
            db.add(
                MagmaCache(
                    cache_key="magma:my-location:-7.54,110.45",
                    endpoint="/public/geohazard/my-location",
                    query_hash="seedhash",
                    payload_json={"data": {"provinsi": "JAWA TENGAH", "kab_kota": "MAGELANG", "volcano": None}},
                    fetched_at=past,
                    expires_at=past + timedelta(minutes=5),
                    status_code=200,
                )
            )
            await db.commit()

            fallback = await svc.get_location_context(db, lat=-7.542, lng=110.446)
            assert fallback["stale"] is True
            assert fallback["data"]["provinsi"] == "JAWA TENGAH"

        # Immediately attempting another upstream call to the same path hits the <3s guard.
        with pytest.raises(AppError) as guard_err:
            await svc._check_budget_and_interval("/public/geohazard/my-location")
        assert guard_err.value.code == "MAGMA_POLL_INTERVAL_GUARD"
