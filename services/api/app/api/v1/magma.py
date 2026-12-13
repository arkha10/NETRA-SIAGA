from typing import Any, Literal, Optional

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_coordinator_community_ids, get_current_user, get_db
from app.models.identity import User
from app.services.magma.client import MagmaService

router = APIRouter(prefix="/magma", tags=["MAGMA Proxy"])


def get_magma_service(request: Request) -> MagmaService:
    return request.app.state.magma_service


@router.get("/location-context")
async def magma_location_context(
    lat: float = Query(..., description="Latitude inside Indonesia (-11.5 to 6.5)"),
    lng: float = Query(..., description="Longitude inside Indonesia (94.5 to 141.5)"),
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_location_context(db, lat=lat, lng=lng)


@router.get("/volcano/status")
async def magma_volcano_status(
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_volcano_status(db)


@router.get("/volcano/nearby")
async def magma_volcano_nearby(
    lat: float = Query(...),
    lng: float = Query(...),
    radius_km: float = Query(default=150.0, ge=5.0, le=1000.0),
    limit: int = Query(default=5, ge=1, le=20),
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_nearby_volcanoes(db, lat=lat, lng=lng, radius_km=radius_km, limit=limit)


@router.get("/history")
async def magma_history(
    type: Literal["var", "ven", "vona", "ground_movement", "earthquake"] = Query(...),
    province_id: Optional[str] = Query(default=None),
    city_id: Optional[str] = Query(default=None),
    volcano_code: Optional[str] = Query(default=None),
    start_date: Optional[str] = Query(default=None, description="UTC YYYY-MM-DD"),
    end_date: Optional[str] = Query(default=None, description="UTC YYYY-MM-DD"),
    page: int = Query(default=1, ge=1, le=100),
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_history(
        db,
        event_type=type,
        province_id=province_id,
        city_id=city_id,
        volcano_code=volcano_code,
        start_date=start_date,
        end_date=end_date,
        page=page,
    )


@router.get("/detail/{domain}/{item_id}")
async def magma_detail_on_demand(
    domain: Literal["ground_movement", "earthquake", "press_release", "ven", "vona"],
    item_id: str,
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_detail_on_demand(db, domain=domain, item_id=item_id)


@router.get("/recommendations")
async def magma_recommendations(
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_recommendations(db)


@router.get("/areas/provinces")
async def magma_provinces(
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_areas(db, level="provinces")


@router.get("/areas/provinces/{province_id}/cities")
async def magma_cities(
    province_id: str,
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_areas(db, level="cities", parent_id=province_id)


@router.get("/areas/cities/{city_id}/districts")
async def magma_districts(
    city_id: str,
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return await magma.get_areas(db, level="districts", parent_id=city_id)


@router.get("/wms/config")
async def magma_wms_config(
    _user: User = Depends(get_current_user),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    return magma.get_wms_config()


@router.get("/metrics")
async def magma_metrics(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    magma: MagmaService = Depends(get_magma_service),
) -> dict[str, Any]:
    await get_coordinator_community_ids(db, user)
    return {
        "counters": dict(magma.metrics),
        "token_status": magma.token_provider.status_summary(),
    }
