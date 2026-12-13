import math
from typing import Optional

EARTH_RADIUS_M = 6_371_000.0

INDONESIA_LAT_MIN = -11.5
INDONESIA_LAT_MAX = 6.5
INDONESIA_LNG_MIN = 94.5
INDONESIA_LNG_MAX = 141.5


def haversine_distance_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance in meters using the WGS-84 mean Earth radius."""
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lng2 - lng1)
    a = (
        math.sin(dphi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2.0) ** 2
    )
    return 2.0 * EARTH_RADIUS_M * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))


def bearing_degrees(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Initial compass bearing from point 1 to point 2 (0-360 deg). Cue only, never safe-route proof."""
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dlambda = math.radians(lng2 - lng1)
    y = math.sin(dlambda) * math.cos(phi2)
    x = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(dlambda)
    return (math.degrees(math.atan2(y, x)) + 360.0) % 360.0


def cardinal_direction_id(degrees: float) -> str:
    directions = [
        "Utara",
        "Timur Laut",
        "Timur",
        "Tenggara",
        "Selatan",
        "Barat Daya",
        "Barat",
        "Barat Laut",
    ]
    idx = int(((degrees + 22.5) % 360.0) // 45.0)
    return directions[idx]


def is_in_indonesia_bounds(lat: float, lng: float) -> bool:
    return (
        INDONESIA_LAT_MIN <= lat <= INDONESIA_LAT_MAX
        and INDONESIA_LNG_MIN <= lng <= INDONESIA_LNG_MAX
    )


def privacy_grid_cell(lat: float, lng: float, decimals: int = 2) -> str:
    """Coarse coordinate grid (~1.1 km at 2 decimals) used as privacy-safe cache key."""
    return f"{round(lat, decimals):.{decimals}f},{round(lng, decimals):.{decimals}f}"


def approximate_distance_band(distance_m: Optional[float]) -> Optional[str]:
    if distance_m is None:
        return None
    if distance_m < 250:
        return "< 250 m"
    if distance_m < 500:
        return "250 - 500 m"
    if distance_m < 1000:
        return "500 m - 1 km"
    return f"~{round(distance_m / 1000.0, 1)} km"
