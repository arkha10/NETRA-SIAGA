import asyncio
import hashlib
import json
import logging
import random
from datetime import datetime, timedelta, timezone
from typing import Any, Optional

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.cache import CachePort
from app.core.config import Settings
from app.core.errors import AppError
from app.db.base import utcnow
from app.db.spatial import (
    bearing_degrees,
    cardinal_direction_id,
    haversine_distance_m,
    is_in_indonesia_bounds,
    privacy_grid_cell,
)
from app.models.magma_audit import MagmaCache, MagmaFetchLog
from app.services.magma.normalizer import (
    extract_source_published_at,
    normalize_my_location,
    normalize_paginated_response,
    normalize_rektek,
    sanitize_upstream_html,
)
from app.services.magma.token_provider import MagmaTokenProvider

logger = logging.getLogger("netra.magma.client")

ALLOWED_WMS_LAYERS: list[dict[str, Any]] = [
    {"id": "pmbgi:KRB_GA_2023_KSP", "label": "KRB Gunungapi", "hazard": "volcano", "enabled": True},
    {"id": "pmbgi:ga_rek", "label": "Peta Zona Rekomendasi Gunungapi", "hazard": "volcano", "enabled": True},
    {"id": "pmbgi:zkgt_indonesia", "label": "Zona Kerentanan Gerakan Tanah Indonesia", "hazard": "ground_movement", "enabled": True},
    {"id": "pmbgi:krb_gempa_bumi_indonesia", "label": "KRB Gempa Bumi Indonesia", "hazard": "earthquake", "enabled": True},
    {"id": "pmbgi:krb_tsunami_indonesia", "label": "KRB Tsunami Indonesia", "hazard": "tsunami", "enabled": True},
    {"id": "pmbgi:peta_potensi_tsunami_indonesia", "label": "Peta Potensi Tsunami Indonesia", "hazard": "tsunami", "enabled": True},
    {
        "id": "pmbgi:prakiraan_2026_12",
        "label": "Prakiraan Gerakan Tanah Desember 2026",
        "hazard": "ground_movement",
        "enabled": True,
        "monthly": True,
    },
]

ALLOWED_WMS_LAYER_IDS = {layer["id"] for layer in ALLOWED_WMS_LAYERS}

DOCUMENTED_ENDPOINTS = {
    "/public/geohazard/my-location",
    "/public/geohazard/map-layer/layers",
    "/v2/volcano/list",
    "/v2/volcano/list/status",
    "/v2/volcano/list/status-date",
    "/v2/volcano/var",
    "/v2/volcano/var/filter",
    "/v2/volcano/ven",
    "/v2/volcano/ven/latest",
    "/v2/volcano/ven/filter",
    "/v2/volcano/vona",
    "/v2/volcano/vona/latest",
    "/v2/volcano/vona/filter",
    "/v2/ground-movement",
    "/v2/ground-movement/latest",
    "/v2/ground-movement/filter",
    "/v2/earthquake-tsunami",
    "/v2/earthquake-tsunami/latest",
    "/v2/earthquake-tsunami/filter",
    "/v2/press-release",
    "/v2/geohazard-dashboard/gunung-api",
    "/v2/geohazard-dashboard/rektek",
    "/v2/geohazard-dashboard/statistics",
    "/v2/area/provinces",
}


def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


class MagmaService:
    """Backend-only MAGMA OPEN API v2 client with caching, rate budget, and provenance."""

    def __init__(
        self,
        settings: Settings,
        cache: CachePort,
        token_provider: MagmaTokenProvider,
        http_client: Optional[httpx.AsyncClient] = None,
    ) -> None:
        self.settings = settings
        self.cache = cache
        self.token_provider = token_provider
        self._http_client = http_client
        self._last_upstream_call_by_endpoint: dict[str, datetime] = {}
        self.metrics = {"requests_upstream": 0, "cache_hits": 0, "failures": 0}

    def get_wms_config(self) -> dict[str, Any]:
        return {
            "source": "MAGMA Indonesia, PVMBG",
            "fetched_at": utcnow().isoformat(),
            "source_published_at": None,
            "stale": False,
            "disclaimer": (
                "NETRA SIAGA bukan kanal peringatan resmi PVMBG. "
                "Layer WMS adalah konteks visual pendamping, bukan grafik rute evakuasi."
            ),
            "data": {
                "wms_base_url": f"{self.settings.magma_base_url.rstrip('/')}/public/geohazard/map-layer/wms",
                "required_params": {
                    "service": "WMS",
                    "version": "1.1.1",
                    "srs": "EPSG:3857",
                    "tiled": True,
                    "format": "image/png",
                    "transparent": True,
                },
                "get_capabilities_enabled": False,
                "allowed_layers": ALLOWED_WMS_LAYERS,
            },
        }

    def validate_wms_layer(self, layer_name: str) -> None:
        if layer_name not in ALLOWED_WMS_LAYER_IDS:
            raise AppError("WMS_LAYER_NOT_ALLOWED", f"WMS layer '{layer_name}' is not in allowlist", 400)

    def _query_hash(self, endpoint: str, params: dict[str, Any]) -> str:
        raw = json.dumps({"endpoint": endpoint, "params": params}, sort_keys=True, default=str)
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:32]

    def _is_endpoint_documented(self, path: str) -> bool:
        if path in DOCUMENTED_ENDPOINTS:
            return True
        allowed_prefixes = (
            "/v2/volcano/var/",
            "/v2/volcano/ven/",
            "/v2/volcano/vona/",
            "/v2/ground-movement/",
            "/v2/earthquake-tsunami/",
            "/v2/press-release/",
            "/v2/area/provinces/",
            "/v2/area/cities/",
        )
        return any(path.startswith(prefix) for prefix in allowed_prefixes)

    async def _check_budget_and_interval(self, path: str) -> None:
        now = utcnow()
        last = self._last_upstream_call_by_endpoint.get(path)
        if last is not None:
            elapsed = (now - last).total_seconds()
            if elapsed < self.settings.magma_min_poll_interval_seconds:
                raise AppError(
                    "MAGMA_POLL_INTERVAL_GUARD",
                    f"Polling '{path}' faster than {self.settings.magma_min_poll_interval_seconds}s is blocked",
                    429,
                )

        if path.startswith("/v2/"):
            min_key = f"magma:budget:min:{now.strftime('%Y%m%d%H%M')}"
            day_key = f"magma:budget:day:{now.strftime('%Y%m%d')}"
            min_count = await self.cache.incr_window(min_key, ttl_seconds=65)
            if min_count > self.settings.magma_rate_limit_per_minute:
                raise AppError("MAGMA_LOCAL_RATE_LIMIT", "Local per-minute MAGMA budget exceeded", 429)
            day_count = await self.cache.incr_window(day_key, ttl_seconds=86400)
            if day_count > self.settings.magma_rate_limit_per_day:
                raise AppError("MAGMA_DAILY_RATE_LIMIT", "Local daily MAGMA budget exceeded", 429)

    async def fetch_cached(
        self,
        db: Optional[AsyncSession],
        *,
        path: str,
        params: Optional[dict[str, Any]] = None,
        ttl_seconds: int = 300,
        cache_key_override: Optional[str] = None,
    ) -> dict[str, Any]:
        if not self._is_endpoint_documented(path):
            raise AppError("MAGMA_UNDOCUMENTED_ENDPOINT", "Requested MAGMA path is not allowlisted", 400)

        clean_params = {k: v for k, v in (params or {}).items() if v is not None and v != ""}
        qhash = self._query_hash(path, clean_params)
        cache_key = cache_key_override or f"magma:{path}:{qhash}"
        now = utcnow()

        # 1. Fast cache check (Valkey or memory).
        cached = await self.cache.get_json(cache_key)
        if cached:
            self.metrics["cache_hits"] += 1
            if db is not None:
                db.add(
                    MagmaFetchLog(
                        endpoint=path,
                        request_time=now,
                        response_time=now,
                        status_code=200,
                        cache_hit=True,
                    )
                )
                await db.commit()
            return cached

        # 2. Persistent DB cache check (fresh hit or stale fallback candidate).
        db_record: Optional[MagmaCache] = None
        if db is not None:
            db_record = await db.get(MagmaCache, cache_key)
            if db_record and _as_utc(db_record.expires_at) and _as_utc(db_record.expires_at) > now:
                self.metrics["cache_hits"] += 1
                envelope = {
                    "payload": db_record.payload_json,
                    "fetched_at": _as_utc(db_record.fetched_at).isoformat(),
                    "source_published_at": (
                        _as_utc(db_record.source_published_at).isoformat()
                        if db_record.source_published_at
                        else None
                    ),
                    "stale": False,
                    "raw_reference": path,
                }
                remaining = max(1, int((_as_utc(db_record.expires_at) - now).total_seconds()))
                await self.cache.set_json(cache_key, envelope, ttl_seconds=remaining)
                return envelope

        # 3. Upstream request with rate-budget enforcement and bounded backoff.
        try:
            await self._check_budget_and_interval(path)
            raw_payload, status_code = await self._call_upstream(path, clean_params)
        except AppError as exc:
            self.metrics["failures"] += 1
            if db is not None:
                db.add(
                    MagmaFetchLog(
                        endpoint=path,
                        request_time=now,
                        response_time=utcnow(),
                        status_code=exc.status_code,
                        cache_hit=False,
                        error_code=exc.code,
                    )
                )
                await db.commit()
            if db_record is not None:
                return {
                    "payload": db_record.payload_json,
                    "fetched_at": _as_utc(db_record.fetched_at).isoformat(),
                    "source_published_at": (
                        _as_utc(db_record.source_published_at).isoformat()
                        if db_record.source_published_at
                        else None
                    ),
                    "stale": True,
                    "raw_reference": path,
                }
            raise

        fetched_at = utcnow()
        source_pub = extract_source_published_at(raw_payload)
        expires_at = fetched_at + timedelta(seconds=ttl_seconds)
        envelope = {
            "payload": raw_payload,
            "fetched_at": fetched_at.isoformat(),
            "source_published_at": source_pub.isoformat() if source_pub else None,
            "stale": False,
            "raw_reference": path,
        }
        await self.cache.set_json(cache_key, envelope, ttl_seconds=ttl_seconds)

        if db is not None:
            if db_record:
                db_record.payload_json = raw_payload
                db_record.source_published_at = source_pub
                db_record.fetched_at = fetched_at
                db_record.expires_at = expires_at
                db_record.status_code = status_code
            else:
                db.add(
                    MagmaCache(
                        cache_key=cache_key,
                        endpoint=path,
                        query_hash=qhash,
                        payload_json=raw_payload,
                        source_published_at=source_pub,
                        fetched_at=fetched_at,
                        expires_at=expires_at,
                        status_code=status_code,
                    )
                )
            db.add(
                MagmaFetchLog(
                    endpoint=path,
                    request_time=now,
                    response_time=fetched_at,
                    status_code=status_code,
                    cache_hit=False,
                )
            )
            await db.commit()
        return envelope

    async def _call_upstream(self, path: str, params: dict[str, Any]) -> tuple[Any, int]:
        url = f"{self.settings.magma_base_url.rstrip('/')}{path}"
        headers: dict[str, str] = {"Accept": "application/json"}
        # Bearer token is attached strictly to /v2/** endpoints, never to /public/** endpoints.
        if path.startswith("/v2/"):
            token = await self.token_provider.get_token()
            headers["Authorization"] = f"Bearer {token}"

        own_client = self._http_client is None
        client = self._http_client or httpx.AsyncClient(timeout=15.0)
        try:
            for attempt in range(2):
                self._last_upstream_call_by_endpoint[path] = utcnow()
                self.metrics["requests_upstream"] += 1
                try:
                    resp = await client.get(url, params=params, headers=headers)
                except httpx.HTTPError as exc:
                    if attempt == 0:
                        await asyncio.sleep(0.5 + random.uniform(0.0, 0.3))
                        continue
                    raise AppError("MAGMA_UPSTREAM_TIMEOUT", "MAGMA API request failed", 502) from exc

                if resp.status_code == 401 and path.startswith("/v2/"):
                    await self.token_provider.invalidate()
                    raise AppError("MAGMA_TOKEN_REJECTED", "MAGMA token rejected by upstream", 502)

                if resp.status_code == 429:
                    raise AppError("MAGMA_UPSTREAM_RATE_LIMITED", "MAGMA upstream rate limit hit", 429)

                if resp.status_code >= 500 and attempt == 0:
                    await asyncio.sleep(0.5 + random.uniform(0.0, 0.4))
                    continue

                if resp.status_code >= 400:
                    raise AppError("MAGMA_UPSTREAM_ERROR", f"MAGMA API returned HTTP {resp.status_code}", 502)

                return resp.json(), resp.status_code
        finally:
            if own_client:
                await client.aclose()

        raise AppError("MAGMA_UPSTREAM_ERROR", "MAGMA upstream request exhausted retries", 502)

    def _wrap_envelope(self, cached_entry: dict[str, Any], data: Any) -> dict[str, Any]:
        return {
            "source": "MAGMA Indonesia, PVMBG",
            "fetched_at": cached_entry["fetched_at"],
            "source_published_at": cached_entry.get("source_published_at"),
            "stale": bool(cached_entry.get("stale", False)),
            "raw_reference": cached_entry.get("raw_reference"),
            "disclaimer": "NETRA SIAGA bukan kanal peringatan resmi PVMBG.",
            "data": data,
        }

    async def get_location_context(self, db: Optional[AsyncSession], lat: float, lng: float) -> dict[str, Any]:
        if not is_in_indonesia_bounds(lat, lng):
            raise AppError(
                "COORDINATES_OUT_OF_BOUNDS",
                "Coordinates must be inside Indonesia bounds (lat -11.5..6.5, lng 94.5..141.5)",
                400,
            )
        cell = privacy_grid_cell(lat, lng, decimals=2)
        cached = await self.fetch_cached(
            db,
            path="/public/geohazard/my-location",
            params={"lat": round(lat, 4), "lng": round(lng, 4)},
            ttl_seconds=600,
            cache_key_override=f"magma:my-location:{cell}",
        )
        normalized = normalize_my_location(cached["payload"])
        return self._wrap_envelope(cached, normalized)

    async def get_volcano_status(self, db: Optional[AsyncSession]) -> dict[str, Any]:
        cached = await self.fetch_cached(
            db,
            path="/v2/volcano/list/status-date",
            ttl_seconds=300,
        )
        return self._wrap_envelope(cached, sanitize_upstream_html(cached["payload"]))

    async def get_nearby_volcanoes(
        self,
        db: Optional[AsyncSession],
        lat: float,
        lng: float,
        radius_km: float = 150.0,
        limit: int = 5,
    ) -> dict[str, Any]:
        if not is_in_indonesia_bounds(lat, lng):
            raise AppError("COORDINATES_OUT_OF_BOUNDS", "Coordinates outside Indonesia bounds", 400)

        master_cached = await self.fetch_cached(db, path="/v2/volcano/list", ttl_seconds=86400)
        raw_list = master_cached["payload"]
        items = raw_list.get("data", raw_list) if isinstance(raw_list, dict) else raw_list
        if not isinstance(items, list):
            items = []

        nearby: list[dict[str, Any]] = []
        for v in items:
            if not isinstance(v, dict):
                continue
            v_lat = v.get("ga_lat_gapi") or v.get("latitude") or v.get("lat")
            v_lng = v.get("ga_lon_gapi") or v.get("longitude") or v.get("lng")
            if v_lat is None or v_lng is None:
                continue
            try:
                v_lat_f = float(v_lat)
                v_lng_f = float(v_lng)
            except (TypeError, ValueError):
                continue
            dist_km = round(haversine_distance_m(lat, lng, v_lat_f, v_lng_f) / 1000.0, 2)
            if dist_km <= radius_km:
                deg = round(bearing_degrees(lat, lng, v_lat_f, v_lng_f), 1)
                nearby.append(
                    {
                        "code": v.get("ga_code") or v.get("code"),
                        "name": v.get("ga_nama_gapi") or v.get("name"),
                        "status_level": v.get("ga_status"),
                        "province": v.get("ga_prov_gapi"),
                        "distance_km": dist_km,
                        "bearing_degrees": deg,
                        "cardinal_direction": cardinal_direction_id(deg),
                        "direction_note": "Arah kompas hanya petunjuk relatif, bukan penentu arah evakuasi aman.",
                    }
                )
        nearby.sort(key=lambda item: item["distance_km"])
        return self._wrap_envelope(master_cached, nearby[:limit])

    async def get_history(
        self,
        db: Optional[AsyncSession],
        *,
        event_type: str,
        province_id: Optional[str] = None,
        city_id: Optional[str] = None,
        volcano_code: Optional[str] = None,
        start_date: Optional[str] = None,
        end_date: Optional[str] = None,
        page: int = 1,
    ) -> dict[str, Any]:
        params: dict[str, Any] = {"page": page}
        if start_date:
            params["start_date"] = start_date
        if end_date:
            params["end_date"] = end_date

        if event_type == "var":
            if volcano_code and (start_date or end_date):
                path = "/v2/volcano/var/filter"
                params["code"] = volcano_code
                mode = "legacy_flat"
            elif volcano_code:
                path = f"/v2/volcano/var/{volcano_code}"
                mode = "standard"
            else:
                path = "/v2/volcano/var"
                mode = "standard"
            ttl = 600
        elif event_type == "ven":
            if volcano_code or start_date or end_date:
                path = "/v2/volcano/ven/filter"
                if volcano_code:
                    params["code"] = volcano_code
            else:
                path = "/v2/volcano/ven"
            mode = "standard"
            ttl = 300
        elif event_type == "vona":
            if volcano_code or start_date or end_date:
                path = "/v2/volcano/vona/filter"
                if volcano_code:
                    params["code"] = volcano_code
            else:
                path = "/v2/volcano/vona"
            mode = "standard"
            ttl = 300
        elif event_type == "ground_movement":
            if province_id or city_id or start_date or end_date:
                path = "/v2/ground-movement/filter"
                if province_id:
                    params["province_id"] = province_id
                if city_id:
                    params["city_id"] = city_id
            else:
                path = "/v2/ground-movement"
            mode = "standard"
            ttl = 600
        elif event_type == "earthquake":
            if start_date or end_date:
                path = "/v2/earthquake-tsunami/filter"
            else:
                path = "/v2/earthquake-tsunami"
            mode = "standard"
            ttl = 300
        else:
            raise AppError(
                "INVALID_HISTORY_TYPE",
                "History type must be one of: var, ven, vona, ground_movement, earthquake",
                400,
            )

        cached = await self.fetch_cached(db, path=path, params=params, ttl_seconds=ttl)
        normalized = normalize_paginated_response(cached["payload"], mode=mode)
        return self._wrap_envelope(cached, normalized)

    async def get_detail_on_demand(
        self,
        db: Optional[AsyncSession],
        *,
        domain: str,
        item_id: str,
    ) -> dict[str, Any]:
        # Detail endpoints may increment upstream hit counters; call strictly on user request.
        domain_map = {
            "ground_movement": f"/v2/ground-movement/{item_id}",
            "earthquake": f"/v2/earthquake-tsunami/{item_id}",
            "press_release": f"/v2/press-release/{item_id}",
            "ven": f"/v2/volcano/ven/{item_id}",
            "vona": f"/v2/volcano/vona/{item_id}",
        }
        path = domain_map.get(domain)
        if not path:
            raise AppError("INVALID_DETAIL_DOMAIN", "Unsupported MAGMA detail domain", 400)
        cached = await self.fetch_cached(db, path=path, ttl_seconds=1800)
        return self._wrap_envelope(cached, sanitize_upstream_html(cached["payload"]))

    async def get_recommendations(self, db: Optional[AsyncSession]) -> dict[str, Any]:
        cached = await self.fetch_cached(db, path="/v2/geohazard-dashboard/rektek", ttl_seconds=600)
        return self._wrap_envelope(cached, normalize_rektek(cached["payload"]))

    async def get_areas(
        self,
        db: Optional[AsyncSession],
        *,
        level: str,
        parent_id: Optional[str] = None,
    ) -> dict[str, Any]:
        if level == "provinces":
            path = "/v2/area/provinces"
        elif level == "cities" and parent_id:
            path = f"/v2/area/provinces/{parent_id}/cities"
        elif level == "districts" and parent_id:
            path = f"/v2/area/cities/{parent_id}/districts"
        else:
            raise AppError("INVALID_AREA_QUERY", "Invalid area hierarchy query", 400)
        cached = await self.fetch_cached(db, path=path, ttl_seconds=604800)
        return self._wrap_envelope(cached, sanitize_upstream_html(cached["payload"]))
