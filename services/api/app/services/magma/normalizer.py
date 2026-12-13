from datetime import datetime, timezone
from typing import Any, Optional

import nh3


def sanitize_upstream_html(value: Any) -> Any:
    """Strips HTML tags from upstream MAGMA narrative strings without mutating numbers or nulls."""
    if value is None:
        return None
    if isinstance(value, str):
        if "<" in value and ">" in value:
            return nh3.clean(value, tags=set()).strip()
        return value
    if isinstance(value, list):
        return [sanitize_upstream_html(item) for item in value]
    if isinstance(value, dict):
        return {k: sanitize_upstream_html(v) for k, v in value.items()}
    return value


def extract_source_published_at(payload: Any) -> Optional[datetime]:
    """Extracts an upstream timestamp only if explicitly present; never fabricates one."""
    if not isinstance(payload, dict):
        return None
    candidates = [
        payload.get("published_at"),
        payload.get("updated_at"),
        payload.get("created_at"),
        payload.get("date"),
        payload.get("tanggal"),
        payload.get("var_data_date"),
    ]
    data = payload.get("data")
    if isinstance(data, dict):
        candidates.extend(
            [
                data.get("published_at"),
                data.get("updated_at"),
                data.get("date"),
                data.get("tanggal"),
                data.get("var_data_date"),
            ]
        )
    elif isinstance(data, list) and data and isinstance(data[0], dict):
        candidates.extend(
            [
                data[0].get("published_at"),
                data[0].get("updated_at"),
                data[0].get("date"),
                data[0].get("var_data_date"),
            ]
        )

    for raw in candidates:
        if not isinstance(raw, str) or not raw.strip():
            continue
        cleaned = raw.strip().replace("Z", "+00:00")
        for fmt in (None, "%Y-%m-%d %H:%M:%S", "%Y-%m-%d"):
            try:
                dt = (
                    datetime.fromisoformat(cleaned)
                    if fmt is None
                    else datetime.strptime(cleaned, fmt)
                )
                return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
            except ValueError:
                continue
    return None


def normalize_my_location(raw: dict[str, Any]) -> dict[str, Any]:
    """Preserves MAGMA my-location fields verbatim and explicitly separates volcano_advisory from KRB."""
    data = raw.get("data") if isinstance(raw.get("data"), dict) else raw
    sanitized = sanitize_upstream_html(data)

    volcano = sanitized.get("volcano")
    volcano_advisory = sanitized.get("volcano_advisory")
    if isinstance(volcano_advisory, dict):
        # MAGMA docs: volcano_advisory has indga=0 and must never be labeled as a KRB level.
        volcano_advisory = {
            **volcano_advisory,
            "is_krb_zone": False,
            "advisory_notice": (
                "Overlay pemodelan/prakiraan non-KRB; bukan tingkat Kawasan Rawan Bencana (KRB)."
            ),
        }

    return {
        "provinsi": sanitized.get("provinsi"),
        "kab_kota": sanitized.get("kab_kota"),
        "volcano": volcano,
        "volcano_advisory": volcano_advisory,
        "ground_movement": sanitized.get("ground_movement"),
        "earthquake": sanitized.get("earthquake"),
        "tsunami": sanitized.get("tsunami"),
    }


def normalize_paginated_response(raw: Any, *, mode: str = "standard") -> dict[str, Any]:
    """Normalizes MAGMA's three pagination shapes: standard links/meta, legacy var/filter, and page-zero."""
    sanitized = sanitize_upstream_html(raw)
    if isinstance(sanitized, list):
        return {
            "items": sanitized,
            "pagination": {"current_page": 1, "last_page": 1, "total": len(sanitized), "mode": "list"},
        }
    if not isinstance(sanitized, dict):
        return {"items": [], "pagination": {"current_page": 1, "last_page": 1, "total": 0, "mode": mode}}

    if mode == "legacy_flat" or ("current_page" in sanitized and "data" in sanitized and "meta" not in sanitized):
        items = sanitized.get("data") if isinstance(sanitized.get("data"), list) else []
        return {
            "items": items,
            "pagination": {
                "current_page": sanitized.get("current_page", 1),
                "last_page": sanitized.get("last_page"),
                "per_page": sanitized.get("per_page"),
                "total": sanitized.get("total"),
                "mode": "legacy_flat",
            },
        }

    if mode == "page_zero":
        items = sanitized.get("data") if isinstance(sanitized.get("data"), list) else []
        return {
            "items": items,
            "pagination": {
                "current_page": sanitized.get("page", 0),
                "page_base": 0,
                "total": sanitized.get("total", len(items)),
                "mode": "page_zero",
            },
        }

    meta = sanitized.get("meta") if isinstance(sanitized.get("meta"), dict) else {}
    items = sanitized.get("data") if isinstance(sanitized.get("data"), list) else []
    return {
        "items": items,
        "pagination": {
            "current_page": meta.get("current_page", 1),
            "last_page": meta.get("last_page"),
            "per_page": meta.get("per_page"),
            "total": meta.get("total", len(items)),
            "mode": "standard",
        },
        "links": sanitized.get("links"),
    }


def normalize_rektek(raw: Any) -> dict[str, Any]:
    """Preserves /geohazard-dashboard/rektek flat hyphenated structure without fabricating missing domains."""
    sanitized = sanitize_upstream_html(raw)
    if not isinstance(sanitized, dict):
        return {"lapsus": None, "gerakan-tanah": None, "analisis-geologi": None}
    return {
        "lapsus": sanitized.get("lapsus"),
        "gerakan-tanah": sanitized.get("gerakan-tanah"),
        "analisis-geologi": sanitized.get("analisis-geologi"),
    }
