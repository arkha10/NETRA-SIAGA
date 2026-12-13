import asyncio

import pytest

from app.tests.conftest import auth_headers, login_as


@pytest.mark.asyncio
async def test_sos_full_lifecycle_privacy_and_grant_revocation(client):
    blind = await login_as(client, "warga_netra_simulasi")
    helper1 = await login_as(client, "relawan_sari_simulasi")
    pending = await login_as(client, "calon_relawan_simulasi")

    # Create SOS with idempotency key.
    sos_payload = {
        "latitude": -7.665,
        "longitude": 110.421,
        "location_accuracy_m": 18,
        "location_source": "gps_current",
        "assistance_tags": ["sighted_guidance"],
        "user_note": "[SIMULASI] Butuh tuntunan jalan kaki",
        "consent": {
            "share_precise_location_with_assigned_helpers": True,
            "notify_trusted_contacts": True,
        },
        "idempotency_key": "test-sos-idem-001",
    }
    create_resp = await client.post("/api/v1/sos", json=sos_payload, headers=auth_headers(blind["access_token"]))
    assert create_resp.status_code == 201
    sos = create_resp.json()
    sos_id = sos["id"]
    assert sos["state"] == "notified"
    assert sos["matched_helper_count"] == 2
    assert sos["precise_location_visible"] is True

    # Repeat submit with same idempotency_key returns the same SOS without duplicating.
    dup_resp = await client.post("/api/v1/sos", json=sos_payload, headers=auth_headers(blind["access_token"]))
    assert dup_resp.status_code == 201
    assert dup_resp.json()["id"] == sos_id

    # Pending (unverified) helper cannot see inbox or SOS details.
    pending_inbox = await client.get("/api/v1/helpers/requests", headers=auth_headers(pending["access_token"]))
    assert pending_inbox.status_code == 403
    pending_get = await client.get(f"/api/v1/sos/{sos_id}", headers=auth_headers(pending["access_token"]))
    assert pending_get.status_code == 403

    # Verified helper sees coarse area ONLY before acceptance.
    inbox_resp = await client.get("/api/v1/helpers/requests", headers=auth_headers(helper1["access_token"]))
    assert inbox_resp.status_code == 200
    inbox = inbox_resp.json()
    assert len(inbox) == 1
    assert inbox[0]["request_id"] == sos_id
    assert "latitude" not in inbox[0]

    pre_accept_detail = await client.get(f"/api/v1/sos/{sos_id}", headers=auth_headers(helper1["access_token"]))
    assert pre_accept_detail.status_code == 200
    assert pre_accept_detail.json()["precise_location_visible"] is False
    assert pre_accept_detail.json()["latitude"] is None
    assert pre_accept_detail.json()["longitude"] is None

    # After acceptance, assigned helper receives precise coordinates per consent.
    accept_resp = await client.post(
        f"/api/v1/helpers/requests/{sos_id}/accept", headers=auth_headers(helper1["access_token"])
    )
    assert accept_resp.status_code == 200
    accepted = accept_resp.json()
    assert accepted["state"] == "accepted"
    assert accepted["precise_location_visible"] is True
    assert accepted["latitude"] == -7.665

    # Advance through en_route -> arrived -> confirm-assistance -> complete.
    r_en = await client.post(f"/api/v1/helpers/requests/{sos_id}/en-route", headers=auth_headers(helper1["access_token"]))
    assert r_en.status_code == 200 and r_en.json()["state"] == "en_route"

    r_arr = await client.post(f"/api/v1/helpers/requests/{sos_id}/arrived", headers=auth_headers(helper1["access_token"]))
    assert r_arr.status_code == 200 and r_arr.json()["state"] == "arrived"

    r_conf = await client.post(f"/api/v1/sos/{sos_id}/confirm-assistance", headers=auth_headers(blind["access_token"]))
    assert r_conf.status_code == 200 and r_conf.json()["state"] == "assistance_confirmed"

    r_done = await client.post(f"/api/v1/helpers/requests/{sos_id}/complete", headers=auth_headers(helper1["access_token"]))
    assert r_done.status_code == 200 and r_done.json()["state"] == "completed"

    # Once completed, helper's location grant is revoked and coordinates are hidden again.
    post_complete = await client.get(f"/api/v1/sos/{sos_id}", headers=auth_headers(helper1["access_token"]))
    assert post_complete.status_code == 200
    assert post_complete.json()["precise_location_visible"] is False
    assert post_complete.json()["latitude"] is None

    # Timeline preserves full append-only history even without WebSocket.
    tl = await client.get(f"/api/v1/sos/{sos_id}/timeline", headers=auth_headers(blind["access_token"]))
    assert tl.status_code == 200
    event_types = [e["event_type"] for e in tl.json()]
    assert "sos.created" in event_types
    assert "sos.accepted" in event_types
    assert "sos.completed" in event_types


@pytest.mark.asyncio
async def test_concurrent_helper_accepts_only_one_wins(client):
    blind = await login_as(client, "warga_netra_simulasi")
    helper1 = await login_as(client, "relawan_sari_simulasi")
    helper2 = await login_as(client, "relawan_dimas_simulasi")

    create_resp = await client.post(
        "/api/v1/sos",
        json={
            "latitude": -7.665,
            "longitude": 110.421,
            "location_source": "gps_current",
            "assistance_tags": ["sighted_guidance"],
            "idempotency_key": "test-sos-race-001",
        },
        headers=auth_headers(blind["access_token"]),
    )
    assert create_resp.status_code == 201
    sos_id = create_resp.json()["id"]

    r1, r2 = await asyncio.gather(
        client.post(f"/api/v1/helpers/requests/{sos_id}/accept", headers=auth_headers(helper1["access_token"])),
        client.post(f"/api/v1/helpers/requests/{sos_id}/accept", headers=auth_headers(helper2["access_token"])),
    )
    codes = sorted([r1.status_code, r2.status_code])
    assert codes == [200, 409]


@pytest.mark.asyncio
async def test_non_member_cannot_access_sos_and_helper_outside_radius_excluded(client):
    # Register an outsider who never joined the community.
    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "username": "outsider_user",
            "display_name": "Outsider",
            "password": "OutsiderPassword123!",
            "role": "blind_user",
        },
    )
    assert reg.status_code == 201
    outsider_token = reg.json()["access_token"]

    blind = await login_as(client, "warga_netra_simulasi")
    # Create SOS far away (> 10 km) so seeded helpers within 2.5-4 km radius are excluded.
    far_sos = await client.post(
        "/api/v1/sos",
        json={
            "latitude": -7.900,
            "longitude": 110.421,
            "location_source": "gps_current",
            "assistance_tags": ["sighted_guidance"],
            "idempotency_key": "test-sos-far-001",
        },
        headers=auth_headers(blind["access_token"]),
    )
    assert far_sos.status_code == 201
    assert far_sos.json()["matched_helper_count"] == 0
    assert far_sos.json()["state"] == "queued"

    # Outsider cannot read the SOS.
    forbidden = await client.get(
        f"/api/v1/sos/{far_sos.json()['id']}", headers=auth_headers(outsider_token)
    )
    assert forbidden.status_code == 403
