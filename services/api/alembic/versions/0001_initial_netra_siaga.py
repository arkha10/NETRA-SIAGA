"""Initial NETRA SIAGA schema with PostGIS spatial indexes on PostgreSQL.

Revision ID: 0001_initial
Revises:
Create Date: 2026-12-13
"""

from alembic import op
import sqlalchemy as sa

revision = "0001_initial"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    dialect = bind.dialect.name

    if dialect == "postgresql":
        op.execute("CREATE EXTENSION IF NOT EXISTS postgis;")

    from app.db.base import Base
    import app.models  # noqa: F401

    Base.metadata.create_all(bind=bind)

    if dialect == "postgresql":
        # Functional GiST indexes allow PostGIS geography distance queries while keeping ORM portable.
        op.execute(
            "CREATE INDEX IF NOT EXISTS ix_helper_profiles_geog ON helper_profiles "
            "USING GIST ((ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)::geography)) "
            "WHERE latitude IS NOT NULL AND longitude IS NOT NULL;"
        )
        op.execute(
            "CREATE INDEX IF NOT EXISTS ix_emergency_requests_geog ON emergency_requests "
            "USING GIST ((ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)::geography)) "
            "WHERE latitude IS NOT NULL AND longitude IS NOT NULL;"
        )
        op.execute(
            "CREATE INDEX IF NOT EXISTS ix_facilities_geog ON facilities "
            "USING GIST ((ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)::geography));"
        )
        # Partial unique index enforces at most one active lead assignment per SOS request.
        op.execute(
            "CREATE UNIQUE INDEX IF NOT EXISTS uq_dispatch_single_active_lead "
            "ON dispatch_assignments (request_id) "
            "WHERE assignment_role = 'lead' AND state IN ('accepted', 'en_route', 'arrived');"
        )


def downgrade() -> None:
    bind = op.get_bind()
    from app.db.base import Base
    import app.models  # noqa: F401

    Base.metadata.drop_all(bind=bind)
