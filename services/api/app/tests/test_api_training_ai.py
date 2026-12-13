from datetime import timedelta

import pytest

from app.db.base import utcnow
from app.models.training import RouteRehearsal
from app.services.ai_content.generator import validate_generated_draft
from app.tests.conftest import auth_headers, login_as


@pytest.mark.asyncio
async def test_security_headers_health_and_token_revocation(client):
    live = await client.get("/health/live")
    assert live.status_code == 200
    assert live.headers["X-Content-Type-Options"] == "nosniff"
    assert live.headers["X-Frame-Options"] == "DENY"
    assert "X-Request-ID" in live.headers

    ready = await client.get("/health/ready")
    assert ready.status_code == 200
    assert ready.json()["checks"]["database"] == "ok"

    # Protected route rejects missing auth with standardized error envelope.
    unauth = await client.get("/api/v1/me")
    assert unauth.status_code == 401
    assert "error" in unauth.json()
    assert unauth.json()["error"]["code"] == "UNAUTHORIZED"

    # Logout revokes JWT immediately.
    user = await login_as(client, "warga_netra_simulasi")
    token = user["access_token"]
    logout_resp = await client.post("/api/v1/auth/logout", headers=auth_headers(token))
    assert logout_resp.status_code == 200
    after_logout = await client.get("/api/v1/me", headers=auth_headers(token))
    assert after_logout.status_code == 401


@pytest.mark.asyncio
async def test_coordinator_verification_and_training_routes(client, test_app):
    coord = await login_as(client, "koordinator_simulasi")
    blind = await login_as(client, "warga_netra_simulasi")

    # Blind user cannot access coordinator endpoints.
    denied = await client.get(
        "/api/v1/coordinator/helpers/pending", headers=auth_headers(blind["access_token"])
    )
    assert denied.status_code == 403

    # Coordinator sees pending helper and verifies them.
    pending_resp = await client.get(
        "/api/v1/coordinator/helpers/pending", headers=auth_headers(coord["access_token"])
    )
    assert pending_resp.status_code == 200
    pending_list = pending_resp.json()
    assert len(pending_list) == 1
    helper_id = pending_list[0]["id"]

    ver = await client.post(
        f"/api/v1/coordinator/helpers/{helper_id}/verify",
        json={"decision": "verified", "note": "Terverifikasi tatap muka RT 02"},
        headers=auth_headers(coord["access_token"]),
    )
    assert ver.status_code == 200
    assert ver.json()["verification_status"] == "verified"

    # Training modules and assessment flow work.
    mods = await client.get("/api/v1/training/modules", headers=auth_headers(blind["access_token"]))
    assert mods.status_code == 200
    assert len(mods.json()) >= 3
    mod_id = mods.json()[0]["id"]

    sess = await client.post(
        "/api/v1/training/sessions",
        json={"module_id": mod_id, "offline_origin": True},
        headers=auth_headers(blind["access_token"]),
    )
    assert sess.status_code == 201
    assess = await client.post(
        f"/api/v1/training/sessions/{sess.json()['id']}/assessment",
        json={"step_id": "s1", "outcome": "verbal_prompt", "note": "Mengenali suara saluran air"},
        headers=auth_headers(blind["access_token"]),
    )
    assert assess.status_code == 201
    assert "bukan sertifikasi" in assess.json()["disclaimer"].lower()

    # Validated route rehearsal accepts check-in, while expired route rejects check-in.
    routes = await client.get("/api/v1/routes/rehearsals", headers=auth_headers(blind["access_token"]))
    assert routes.status_code == 200
    route_id = routes.json()[0]["id"]
    ok_ci = await client.post(
        f"/api/v1/routes/rehearsals/{route_id}/check-in",
        json={"landmark_sequence": 1},
        headers=auth_headers(blind["access_token"]),
    )
    assert ok_ci.status_code == 200

    async with test_app.state.session_factory() as db:
        rt = await db.get(RouteRehearsal, route_id)
        rt.valid_until = utcnow() - timedelta(days=1)
        await db.commit()

    exp_ci = await client.post(
        f"/api/v1/routes/rehearsals/{route_id}/check-in",
        json={"landmark_sequence": 2},
        headers=auth_headers(blind["access_token"]),
    )
    assert exp_ci.status_code == 409
    assert exp_ci.json()["error"]["code"] == "ROUTE_EXPIRED"


@pytest.mark.asyncio
async def test_ai_draft_disabled_fallback_validation_and_human_approval(client):
    coord = await login_as(client, "koordinator_simulasi")

    draft_resp = await client.post(
        "/api/v1/coordinator/ai/drafts",
        json={
            "draft_type": "historical_audio_story",
            "hazard_context": "volcano",
            "magma_payload": {"volcano": "Merapi", "ga_status": 3, "eruption_date": None},
            "approved_sop_text": "Ikuti rekomendasi resmi PVMBG dan siapkan tas siaga keluarga.",
            "source_refs": [{"id": "VAR-MER-01", "title": "MAGMA Indonesia, PVMBG"}],
        },
        headers=auth_headers(coord["access_token"]),
    )
    assert draft_resp.status_code == 201
    draft = draft_resp.json()
    assert draft["status"] == "draft"
    assert draft["model_name"] == "deterministic-template-fallback"
    assert "data tidak tersedia" in draft["output_text"].lower()

    # Human coordinator must explicitly approve before use.
    approved = await client.post(
        f"/api/v1/coordinator/ai/drafts/{draft['id']}/approve",
        headers=auth_headers(coord["access_token"]),
    )
    assert approved.status_code == 200
    assert approved.json()["status"] == "approved"

    # Validator catches invented numbers and prohibited prediction/safety claims.
    warnings = validate_generated_draft(
        output_text="Gunung ini diprediksi akan meletus dengan kekuatan 9.9 dan jalur ini pasti aman.",
        magma_payload={"ga_status": 3},
        approved_sop_text="Ikuti arahan resmi.",
        source_refs=[{"id": "1"}],
    )
    assert len(warnings) >= 2
