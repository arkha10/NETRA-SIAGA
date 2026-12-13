"""Seeds synthetic SIMULASI demo data for mobile app and end-to-end hackathon demonstrations."""

import asyncio
from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.core.security import hash_invite_code, hash_password
from app.db.base import Base, utcnow
from app.db.session import build_engine, build_session_factory
from app.models.identity import (
    AccessibilityProfile,
    Community,
    CommunityMembership,
    HelperProfile,
    TrustedContact,
    User,
)
from app.models.training import (
    Facility,
    RouteLandmark,
    RouteRehearsal,
    TrainingModule,
)
import app.models  # noqa: F401

DEMO_INVITE_CODE = "SIMULASI-MERAPI-01"
DEMO_PASSWORD = "SimulasiPassword123!"


async def seed_demo_data(db: AsyncSession, settings: Settings) -> dict[str, object]:
    existing = (
        await db.execute(select(User).where(User.username == "koordinator_simulasi"))
    ).scalar_one_or_none()
    if existing:
        return {"status": "already_seeded", "invite_code": DEMO_INVITE_CODE}

    now = utcnow()
    coordinator = User(
        username="koordinator_simulasi",
        display_name="[SIMULASI] Koordinator Destana Pakem",
        password_hash=hash_password(DEMO_PASSWORD),
        roles=["coordinator"],
    )
    blind_user = User(
        username="warga_netra_simulasi",
        display_name="[SIMULASI] Budi (Warga Tunanetra)",
        password_hash=hash_password(DEMO_PASSWORD),
        roles=["blind_user"],
    )
    helper_1 = User(
        username="relawan_sari_simulasi",
        display_name="[SIMULASI] Sari (Tetangga Relawan 1)",
        password_hash=hash_password(DEMO_PASSWORD),
        roles=["helper"],
    )
    helper_2 = User(
        username="relawan_dimas_simulasi",
        display_name="[SIMULASI] Dimas (Tetangga Relawan 2)",
        password_hash=hash_password(DEMO_PASSWORD),
        roles=["helper"],
    )
    helper_pending = User(
        username="calon_relawan_simulasi",
        display_name="[SIMULASI] Raka (Menunggu Verifikasi)",
        password_hash=hash_password(DEMO_PASSWORD),
        roles=["helper"],
    )
    db.add_all([coordinator, blind_user, helper_1, helper_2, helper_pending])
    await db.flush()

    community = Community(
        name="[SIMULASI] Komunitas Siaga Lereng Pakem",
        invite_code_hash=hash_invite_code(DEMO_INVITE_CODE, settings.jwt_secret),
        province_name="DI YOGYAKARTA",
        city_name="SLEMAN",
        district_name="PAKEM",
        coordinator_user_id=coordinator.id,
        default_helper_radius_m=3000,
    )
    db.add(community)
    await db.flush()

    db.add_all(
        [
            CommunityMembership(
                user_id=coordinator.id,
                community_id=community.id,
                member_role="coordinator",
                verification_status="verified",
                verified_by=coordinator.id,
                verified_at=now,
            ),
            CommunityMembership(
                user_id=blind_user.id,
                community_id=community.id,
                member_role="blind_user",
                verification_status="verified",
                verified_by=coordinator.id,
                verified_at=now,
            ),
            CommunityMembership(
                user_id=helper_1.id,
                community_id=community.id,
                member_role="helper",
                verification_status="verified",
                verified_by=coordinator.id,
                verified_at=now,
            ),
            CommunityMembership(
                user_id=helper_2.id,
                community_id=community.id,
                member_role="helper",
                verification_status="verified",
                verified_by=coordinator.id,
                verified_at=now,
            ),
            CommunityMembership(
                user_id=helper_pending.id,
                community_id=community.id,
                member_role="helper",
                verification_status="pending",
            ),
        ]
    )

    db.add(
        AccessibilityProfile(
            user_id=blind_user.id,
            preferred_communication="audio_and_haptic",
            audio_rate=1.0,
            volume=0.95,
            haptic_enabled=True,
            preferred_guidance="verbal_then_elbow",
            assistance_tags=["sighted_guidance", "walking_assistance"],
            assistive_devices=["white_cane"],
            location_sharing_policy="sos_assigned_helper_only",
            home_label="[SIMULASI] Rumah RT 02 (Privat)",
            home_latitude=-7.6650,
            home_longitude=110.4210,
            meeting_point_label="[SIMULASI] Balai Desa Pakem",
            meeting_point_latitude=-7.6675,
            meeting_point_longitude=110.4235,
        )
    )
    db.add(
        TrustedContact(
            user_id=blind_user.id,
            contact_name="[SIMULASI] Ibu Ani (Keluarga)",
            contact_channel="0800-0000-0001",
            relationship_label="Keluarga",
            notify_on_sos=True,
            can_view_location=True,
        )
    )

    db.add_all(
        [
            HelperProfile(
                user_id=helper_1.id,
                community_id=community.id,
                skills=["sighted_guidance", "walking_assistance", "communication"],
                can_transport=False,
                service_radius_m=2500,
                availability="available",
                verification_status="verified",
                latitude=-7.6660,
                longitude=110.4220,
                last_available_at=now,
            ),
            HelperProfile(
                user_id=helper_2.id,
                community_id=community.id,
                skills=["sighted_guidance", "vehicle_transport"],
                can_transport=True,
                transport_notes="[SIMULASI] Mobil keluarga 4 kursi",
                service_radius_m=4000,
                availability="available",
                verification_status="verified",
                latitude=-7.6695,
                longitude=110.4260,
                last_available_at=now,
            ),
            HelperProfile(
                user_id=helper_pending.id,
                community_id=community.id,
                skills=["walking_assistance"],
                can_transport=False,
                service_radius_m=2000,
                availability="unavailable",
                verification_status="pending",
                latitude=-7.6670,
                longitude=110.4200,
            ),
        ]
    )

    modules = [
        TrainingModule(
            title="[SIMULASI] Orientasi Landmark Audio Rumah ke Pintu Keluar",
            description="Latihan dasar mengenali suara dan tekstur permukaan menuju titik kumpul awal.",
            hazard_context="orientation_mobility",
            language="id",
            version="1.0.0",
            reviewer="[SIMULASI] Instruktur O&M Mitra",
            status="published",
            reviewed_at=now,
            source_refs=[{"title": "Pedoman Latihan O&M Inklusif (Simulasi)", "source": "Mitra Disabilitas"}],
            lesson_json={
                "supervision_label": "latihan terawasi",
                "estimated_minutes": 10,
                "required_equipment": ["tongkat putih", "pendamping"],
                "steps": [
                    {"step_id": "s1", "phase": "noticing", "title": "Kenali Bunyi Tetap", "instruction": "Dengarkan bunyi tetap di dekat pintu utama seperti gemericik selokan atau jalan raya."},
                    {"step_id": "s2", "phase": "interpreting", "title": "Tentukan Orientasi Tubuh", "instruction": "Posisikan bahu sejajar dengan dinding ruang tamu sebelum melangkah."},
                    {"step_id": "s3", "phase": "acting", "title": "Susuri Dinding ke Pintu", "instruction": "Gunakan teknik menyusuri sisi aman dan berhenti sebelum undakan teras."},
                    {"step_id": "s4", "phase": "anticipating", "title": "Antisipasi Hambatan", "instruction": "Periksa potensi benda jatuh dengan tongkat sebelum melangkah ke halaman."},
                ],
            },
        ),
        TrainingModule(
            title="[SIMULASI] Perlindungan Diri Saat Gempa Bumi",
            description="Latihan bertahap merunduk, berlindung, dan bertahan berdasarkan pedoman BNPB.",
            hazard_context="earthquake",
            language="id",
            version="1.0.0",
            reviewer="[SIMULASI] Fasilitator PRB Inklusif",
            status="published",
            reviewed_at=now,
            source_refs=[{"title": "Buku Saku Tanggap Tangkas Tangguh Menghadapi Bencana", "source": "BNPB"}],
            lesson_json={
                "supervision_label": "latihan indoor aman",
                "estimated_minutes": 8,
                "required_equipment": ["kursi atau meja kokoh"],
                "steps": [
                    {"step_id": "e1", "phase": "noticing", "title": "Deteksi Guncangan", "instruction": "Segera hentikan aktivitas begitu merasakan lantai bergetar atau benda bergoyang."},
                    {"step_id": "e2", "phase": "interpreting", "title": "Jauhi Kaca dan Lemari", "instruction": "Orientasikan diri menjauh dari jendela kaca dan lemari tinggi yang sudah dipetakan."},
                    {"step_id": "e3", "phase": "acting", "title": "Merunduk Lindungi Kepala", "instruction": "Merunduk, lindungi kepala dan leher dengan kedua tangan atau di bawah meja kokoh."},
                    {"step_id": "e4", "phase": "anticipating", "title": "Siapkan Permintaan Bantuan", "instruction": "Setelah guncangan berhenti, evaluasi kondisi dan aktifkan bantuan komunitas bila perlu."},
                ],
            },
        ),
        TrainingModule(
            title="[SIMULASI] Mengaktifkan SOS dan Berkoordinasi dengan Tetangga Penolong",
            description="Latihan role-play menekan tombol SOS, menunggu konfirmasi, dan handoff aman dengan penolong.",
            hazard_context="volcano",
            language="id",
            version="1.0.0",
            reviewer="[SIMULASI] Koordinator Destana",
            status="published",
            reviewed_at=now,
            source_refs=[{"title": "SOP Kesiapsiagaan Komunitas Gunung Api", "source": "PVMBG / BNPB"}],
            lesson_json={
                "supervision_label": "simulasi terawasi",
                "estimated_minutes": 12,
                "required_equipment": ["ponsel dengan TalkBack"],
                "steps": [
                    {"step_id": "v1", "phase": "noticing", "title": "Kenali Status Latihan", "instruction": "Dengarkan ringkasan konteks MAGMA bahwa ini adalah sesi simulasi."},
                    {"step_id": "v2", "phase": "interpreting", "title": "Pahami Status Terkirim vs Diterima", "instruction": "Ingat bahwa permintaan terkirim belum berarti penolong sudah tiba."},
                    {"step_id": "v3", "phase": "acting", "title": "Aktifkan Tombol Bantuan", "instruction": "Tekan tombol Minta Bantuan Sekarang dan dengarkan konfirmasi audio."},
                    {"step_id": "v4", "phase": "anticipating", "title": "Verifikasi Penolong", "instruction": "Tanyakan nama penolong saat tiba dan sebutkan cara tuntunan yang paling nyaman."},
                ],
            },
        ),
    ]
    db.add_all(modules)

    route = RouteRehearsal(
        community_id=community.id,
        owner_user_id=blind_user.id,
        title="[SIMULASI] Rute Latihan Rumah RT 02 ke Balai Desa Pakem",
        start_description="[SIMULASI] Halaman depan Rumah RT 02",
        end_description="[SIMULASI] Titik kumpul lapangan Balai Desa Pakem",
        validation_status="validated",
        reviewer_user_id=coordinator.id,
        reviewer_name=coordinator.display_name,
        validated_at=now,
        valid_until=now + timedelta(days=90),
        access_notes="[SIMULASI] Trotoar rata, perlu pendamping saat menyeberang jalan desa.",
        is_active=True,
    )
    db.add(route)
    await db.flush()
    db.add_all(
        [
            RouteLandmark(
                route_id=route.id,
                sequence=1,
                latitude=-7.6652,
                longitude=110.4212,
                landmark_text="[SIMULASI] Pagar Bambu Gang Mawar",
                audio_cue="Dari pagar depan, belok kanan mengikuti tepi jalan beraspal sejauh 30 meter.",
                access_notes="Permukaan rata, saluran air tertutup di sisi kiri.",
            ),
            RouteLandmark(
                route_id=route.id,
                sequence=2,
                latitude=-7.6664,
                longitude=110.4224,
                landmark_text="[SIMULASI] Pos Kamling RT 02",
                audio_cue="Di dekat pos kamling terdapat suara gemericik parit di sisi kiri. Berhenti sejenak sebelum menyeberang bersama pendamping.",
                access_notes="Area persimpangan kecil, wajib cek kendaraan.",
            ),
            RouteLandmark(
                route_id=route.id,
                sequence=3,
                latitude=-7.6675,
                longitude=110.4235,
                landmark_text="[SIMULASI] Gerbang Balai Desa Pakem",
                audio_cue="Anda tiba di permukaan paving blok Balai Desa Pakem. Titik kumpul berada 15 meter lurus ke depan.",
                access_notes="Ramp landai tersedia di sisi kanan gerbang.",
            ),
        ]
    )

    db.add_all(
        [
            Facility(
                community_id=community.id,
                name="[SIMULASI] Balai Desa Pakem",
                category="meeting_point",
                latitude=-7.6675,
                longitude=110.4235,
                accessibility_attributes={"ramp": True, "tactile_paving": False, "accessible_toilet": True},
                source="community_survey_simulasi",
                verification_status="verified",
                last_verified_at=now,
            ),
            Facility(
                community_id=community.id,
                name="[SIMULASI] Puskesmas Pakem",
                category="health_facility",
                latitude=-7.6688,
                longitude=110.4248,
                accessibility_attributes={"ramp": True, "emergency_room": True},
                source="community_survey_simulasi",
                verification_status="verified",
                last_verified_at=now,
            ),
        ]
    )
    await db.commit()
    return {
        "status": "seeded",
        "label": "SIMULASI",
        "community_id": community.id,
        "invite_code": DEMO_INVITE_CODE,
        "accounts": {
            "coordinator": {"username": coordinator.username, "password": DEMO_PASSWORD},
            "blind_user": {"username": blind_user.username, "password": DEMO_PASSWORD},
            "helper_1": {"username": helper_1.username, "password": DEMO_PASSWORD},
            "helper_2": {"username": helper_2.username, "password": DEMO_PASSWORD},
            "helper_pending": {"username": helper_pending.username, "password": DEMO_PASSWORD},
        },
    }


async def _main() -> None:
    settings = get_settings()
    engine = build_engine(settings)
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    session_factory = build_session_factory(engine)
    async with session_factory() as db:
        result = await seed_demo_data(db, settings)
        print(result)
    await engine.dispose()


if __name__ == "__main__":
    asyncio.run(_main())
