from datetime import datetime, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    get_app_settings,
    get_coordinator_community_ids,
    get_current_user,
    get_db,
)
from app.core.config import Settings
from app.core.errors import AppError
from app.db.base import utcnow
from app.models.identity import CommunityMembership, User
from app.models.magma_audit import AiDraft
from app.models.training import (
    RouteLandmark,
    RouteRehearsal,
    TrainingAssessment,
    TrainingModule,
    TrainingSession,
)
from app.schemas.training import (
    AiDraftCreateRequest,
    AiDraftResponse,
    RouteCheckInRequest,
    RouteLandmarkDTO,
    RouteRehearsalCreate,
    RouteRehearsalResponse,
    TrainingAssessmentCreate,
    TrainingAssessmentResponse,
    TrainingModuleCreate,
    TrainingModuleResponse,
    TrainingSessionCreate,
    TrainingSessionPatch,
    TrainingSessionResponse,
)
from app.services.ai_content.generator import PROMPT_VERSION, generate_content_draft
from app.services.audit.logger import record_audit

router = APIRouter(tags=["Training, Routes & AI Drafts"])


def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def _module_dto(m: TrainingModule) -> TrainingModuleResponse:
    return TrainingModuleResponse(
        id=m.id,
        title=m.title,
        description=m.description,
        hazard_context=m.hazard_context,
        language=m.language,
        version=m.version,
        lesson_json=dict(m.lesson_json or {}),
        source_refs=list(m.source_refs or []),
        reviewer=m.reviewer,
        status=m.status,
        reviewed_at=m.reviewed_at,
        created_at=m.created_at,
    )


async def _route_dto(db: AsyncSession, r: RouteRehearsal) -> RouteRehearsalResponse:
    lms = (
        await db.execute(
            select(RouteLandmark)
            .where(RouteLandmark.route_id == r.id)
            .order_by(RouteLandmark.sequence.asc())
        )
    ).scalars().all()
    now = utcnow()
    valid_until = _as_utc(r.valid_until)
    is_expired = (
        r.validation_status != "validated"
        or valid_until is None
        or valid_until <= now
    )
    return RouteRehearsalResponse(
        id=r.id,
        community_id=r.community_id,
        owner_user_id=r.owner_user_id,
        title=r.title,
        start_description=r.start_description,
        end_description=r.end_description,
        validation_status="expired" if (r.validation_status == "validated" and is_expired) else r.validation_status,
        reviewer_user_id=r.reviewer_user_id,
        reviewer_name=r.reviewer_name,
        validated_at=r.validated_at,
        valid_until=r.valid_until,
        is_expired=is_expired,
        access_notes=r.access_notes,
        is_active=r.is_active,
        landmarks=[
            RouteLandmarkDTO(
                id=lm.id,
                sequence=lm.sequence,
                latitude=lm.latitude,
                longitude=lm.longitude,
                landmark_text=lm.landmark_text,
                audio_cue=lm.audio_cue,
                access_notes=lm.access_notes,
            )
            for lm in lms
        ],
    )


@router.get("/training/modules", response_model=list[TrainingModuleResponse])
async def list_published_modules(
    hazard_context: Optional[str] = Query(default=None),
    _user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[TrainingModuleResponse]:
    stmt = select(TrainingModule).where(TrainingModule.status == "published")
    if hazard_context:
        stmt = stmt.where(TrainingModule.hazard_context == hazard_context)
    rows = (await db.execute(stmt.order_by(TrainingModule.created_at.asc()))).scalars().all()
    return [_module_dto(m) for m in rows]


@router.get("/training/modules/{module_id}", response_model=TrainingModuleResponse)
async def get_training_module(
    module_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingModuleResponse:
    mod = await db.get(TrainingModule, module_id)
    if not mod:
        raise AppError("MODULE_NOT_FOUND", "Training module not found", 404)
    if mod.status != "published" and "coordinator" not in (user.roles or []):
        raise AppError("MODULE_NOT_PUBLISHED", "Training module is not published", 403)
    return _module_dto(mod)


@router.post("/training/sessions", response_model=TrainingSessionResponse, status_code=201)
async def start_training_session(
    payload: TrainingSessionCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingSessionResponse:
    mod = await db.get(TrainingModule, payload.module_id)
    if not mod or mod.status != "published":
        raise AppError("MODULE_NOT_FOUND", "Published training module not found", 404)
    sess = TrainingSession(
        user_id=user.id,
        module_id=mod.id,
        progress_json=payload.progress_json,
        offline_origin=payload.offline_origin,
        sync_state="synced",
    )
    db.add(sess)
    await db.commit()
    await db.refresh(sess)
    return TrainingSessionResponse(
        id=sess.id,
        user_id=sess.user_id,
        module_id=sess.module_id,
        started_at=sess.started_at,
        finished_at=sess.finished_at,
        progress_json=dict(sess.progress_json or {}),
        offline_origin=sess.offline_origin,
        sync_state=sess.sync_state,
        updated_at=sess.updated_at,
    )


@router.patch("/training/sessions/{session_id}", response_model=TrainingSessionResponse)
async def update_training_session(
    session_id: str,
    payload: TrainingSessionPatch,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingSessionResponse:
    sess = await db.get(TrainingSession, session_id)
    if not sess or sess.user_id != user.id:
        raise AppError("SESSION_NOT_FOUND", "Training session not found", 404)
    if payload.progress_json is not None:
        sess.progress_json = payload.progress_json
    if payload.finished:
        sess.finished_at = utcnow()
    if payload.sync_state:
        sess.sync_state = payload.sync_state
    await db.commit()
    await db.refresh(sess)
    return TrainingSessionResponse(
        id=sess.id,
        user_id=sess.user_id,
        module_id=sess.module_id,
        started_at=sess.started_at,
        finished_at=sess.finished_at,
        progress_json=dict(sess.progress_json or {}),
        offline_origin=sess.offline_origin,
        sync_state=sess.sync_state,
        updated_at=sess.updated_at,
    )


@router.post(
    "/training/sessions/{session_id}/assessment",
    response_model=TrainingAssessmentResponse,
    status_code=201,
)
async def create_training_assessment(
    session_id: str,
    payload: TrainingAssessmentCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingAssessmentResponse:
    sess = await db.get(TrainingSession, session_id)
    if not sess:
        raise AppError("SESSION_NOT_FOUND", "Training session not found", 404)
    is_coord = "coordinator" in (user.roles or [])
    if sess.user_id != user.id and not is_coord:
        raise AppError("FORBIDDEN", "Not authorized to assess this training session", 403)
    item = TrainingAssessment(
        session_id=sess.id,
        step_id=payload.step_id,
        outcome=payload.outcome,
        assessor_user_id=user.id,
        note=payload.note,
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return TrainingAssessmentResponse(
        id=item.id,
        session_id=item.session_id,
        step_id=item.step_id,
        outcome=item.outcome,
        assessor_user_id=item.assessor_user_id,
        note=item.note,
        assessed_at=item.assessed_at,
    )


@router.get("/routes/rehearsals", response_model=list[RouteRehearsalResponse])
async def list_route_rehearsals(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[RouteRehearsalResponse]:
    comm_ids = list(
        (
            await db.execute(
                select(CommunityMembership.community_id).where(
                    CommunityMembership.user_id == user.id,
                    CommunityMembership.verification_status == "verified",
                )
            )
        ).scalars().all()
    )
    if not comm_ids:
        return []
    rows = (
        await db.execute(
            select(RouteRehearsal).where(
                RouteRehearsal.community_id.in_(comm_ids),
                RouteRehearsal.is_active.is_(True),
            )
        )
    ).scalars().all()
    visible = [r for r in rows if r.owner_user_id is None or r.owner_user_id == user.id or "coordinator" in (user.roles or [])]
    return [await _route_dto(db, r) for r in visible]


@router.get("/routes/rehearsals/{route_id}", response_model=RouteRehearsalResponse)
async def get_route_rehearsal(
    route_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> RouteRehearsalResponse:
    route = await db.get(RouteRehearsal, route_id)
    if not route:
        raise AppError("ROUTE_NOT_FOUND", "Route rehearsal not found", 404)
    mem = (
        await db.execute(
            select(CommunityMembership).where(
                CommunityMembership.user_id == user.id,
                CommunityMembership.community_id == route.community_id,
                CommunityMembership.verification_status == "verified",
            )
        )
    ).scalar_one_or_none()
    if not mem:
        raise AppError("FORBIDDEN", "Not a verified member of this route's community", 403)
    return await _route_dto(db, route)


@router.post("/routes/rehearsals/{route_id}/check-in")
async def route_check_in(
    route_id: str,
    payload: RouteCheckInRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    route = await db.get(RouteRehearsal, route_id)
    if not route:
        raise AppError("ROUTE_NOT_FOUND", "Route rehearsal not found", 404)
    valid_until = _as_utc(route.valid_until)
    if route.validation_status != "validated" or not valid_until or valid_until <= utcnow():
        raise AppError(
            "ROUTE_EXPIRED",
            "Route rehearsal has expired or is not validated; stop guidance and request review",
            409,
        )
    await record_audit(
        db,
        actor_id=user.id,
        action="route_landmark_checkin",
        target_type="route_rehearsal",
        target_id=route.id,
        metadata={"landmark_sequence": payload.landmark_sequence},
    )
    await db.commit()
    return {
        "status": "checked_in",
        "route_id": route.id,
        "landmark_sequence": payload.landmark_sequence,
        "checked_in_at": utcnow().isoformat(),
    }


@router.post("/coordinator/training/modules", response_model=TrainingModuleResponse, status_code=201)
async def coordinator_create_module(
    payload: TrainingModuleCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingModuleResponse:
    await get_coordinator_community_ids(db, user)
    mod = TrainingModule(
        title=payload.title.strip(),
        description=payload.description.strip(),
        hazard_context=payload.hazard_context.strip(),
        language=payload.language,
        version=payload.version,
        lesson_json=payload.lesson_json,
        source_refs=payload.source_refs,
        reviewer=payload.reviewer,
        status="draft",
    )
    db.add(mod)
    await record_audit(
        db,
        actor_id=user.id,
        action="training_module_created",
        target_type="training_module",
        metadata={"hazard_context": mod.hazard_context},
    )
    await db.commit()
    await db.refresh(mod)
    return _module_dto(mod)


@router.post("/coordinator/training/modules/{module_id}/publish", response_model=TrainingModuleResponse)
async def coordinator_publish_module(
    module_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrainingModuleResponse:
    await get_coordinator_community_ids(db, user)
    mod = await db.get(TrainingModule, module_id)
    if not mod:
        raise AppError("MODULE_NOT_FOUND", "Training module not found", 404)
    mod.status = "published"
    mod.reviewer = mod.reviewer or user.display_name
    mod.reviewed_at = utcnow()
    await record_audit(
        db,
        actor_id=user.id,
        action="training_module_published",
        target_type="training_module",
        target_id=mod.id,
    )
    await db.commit()
    await db.refresh(mod)
    return _module_dto(mod)


@router.post("/coordinator/routes/rehearsals", response_model=RouteRehearsalResponse, status_code=201)
async def coordinator_create_route(
    payload: RouteRehearsalCreate,
    community_id: Optional[str] = Query(default=None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> RouteRehearsalResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    target_comm = community_id or comm_ids[0]
    if target_comm not in comm_ids:
        raise AppError("FORBIDDEN", "Not coordinator for this community", 403)

    now = utcnow()
    route = RouteRehearsal(
        community_id=target_comm,
        owner_user_id=payload.owner_user_id,
        title=payload.title.strip(),
        start_description=payload.start_description.strip(),
        end_description=payload.end_description.strip(),
        validation_status="validated",
        reviewer_user_id=user.id,
        reviewer_name=user.display_name,
        validated_at=now,
        valid_until=now + timedelta(days=payload.valid_days),
        access_notes=payload.access_notes,
        is_active=True,
    )
    db.add(route)
    await db.flush()
    for lm in payload.landmarks:
        db.add(
            RouteLandmark(
                route_id=route.id,
                sequence=lm.sequence,
                latitude=lm.latitude,
                longitude=lm.longitude,
                landmark_text=lm.landmark_text,
                audio_cue=lm.audio_cue,
                access_notes=lm.access_notes,
            )
        )
    await record_audit(
        db,
        actor_id=user.id,
        action="route_rehearsal_created",
        target_type="route_rehearsal",
        target_id=route.id,
    )
    await db.commit()
    await db.refresh(route)
    return await _route_dto(db, route)


@router.post("/coordinator/ai/drafts", response_model=AiDraftResponse, status_code=201)
async def create_ai_draft(
    payload: AiDraftCreateRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
) -> AiDraftResponse:
    await get_coordinator_community_ids(db, user)
    output_text, model_used, warnings = await generate_content_draft(
        settings=settings,
        draft_type=payload.draft_type,
        hazard_context=payload.hazard_context,
        magma_payload=payload.magma_payload,
        approved_sop_text=payload.approved_sop_text,
        source_refs=payload.source_refs,
    )
    draft = AiDraft(
        draft_type=payload.draft_type,
        input_refs=payload.source_refs,
        model_name=model_used,
        prompt_version=PROMPT_VERSION,
        output_text=output_text,
        validation_warnings=warnings,
        status="draft",
    )
    db.add(draft)
    await record_audit(
        db,
        actor_id=user.id,
        action="ai_draft_created",
        target_type="ai_draft",
        metadata={"draft_type": payload.draft_type, "model_name": model_used, "warnings": len(warnings)},
    )
    await db.commit()
    await db.refresh(draft)
    return AiDraftResponse(
        id=draft.id,
        draft_type=draft.draft_type,
        input_refs=list(draft.input_refs or []),
        model_name=draft.model_name,
        prompt_version=draft.prompt_version,
        output_text=draft.output_text,
        validation_warnings=list(draft.validation_warnings or []),
        status=draft.status,
        reviewer_user_id=draft.reviewer_user_id,
        reviewed_at=draft.reviewed_at,
        created_at=draft.created_at,
    )


@router.post("/coordinator/ai/drafts/{draft_id}/approve", response_model=AiDraftResponse)
async def approve_ai_draft(
    draft_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> AiDraftResponse:
    await get_coordinator_community_ids(db, user)
    draft = await db.get(AiDraft, draft_id)
    if not draft:
        raise AppError("DRAFT_NOT_FOUND", "AI draft not found", 404)
    draft.status = "approved"
    draft.reviewer_user_id = user.id
    draft.reviewed_at = utcnow()
    await record_audit(
        db,
        actor_id=user.id,
        action="ai_draft_approved",
        target_type="ai_draft",
        target_id=draft.id,
    )
    await db.commit()
    await db.refresh(draft)
    return AiDraftResponse(
        id=draft.id,
        draft_type=draft.draft_type,
        input_refs=list(draft.input_refs or []),
        model_name=draft.model_name,
        prompt_version=draft.prompt_version,
        output_text=draft.output_text,
        validation_warnings=list(draft.validation_warnings or []),
        status=draft.status,
        reviewer_user_id=draft.reviewer_user_id,
        reviewed_at=draft.reviewed_at,
        created_at=draft.created_at,
    )
