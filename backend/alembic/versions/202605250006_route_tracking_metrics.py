"""route tracking summary metrics

Revision ID: 202605250006
Revises: 202605150005
Create Date: 2026-05-25
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "202605250006"
down_revision: Union[str, None] = "202605150005"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("shifts")}
    if "tracked_miles" not in columns:
        op.add_column("shifts", sa.Column("tracked_miles", sa.Numeric(10, 2), nullable=False, server_default="0"))
    if "average_speed_mph" not in columns:
        op.add_column("shifts", sa.Column("average_speed_mph", sa.Numeric(6, 2), nullable=False, server_default="0"))
    if "max_speed_mph" not in columns:
        op.add_column("shifts", sa.Column("max_speed_mph", sa.Numeric(6, 2), nullable=False, server_default="0"))


def downgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("shifts")}
    if "max_speed_mph" in columns:
        op.drop_column("shifts", "max_speed_mph")
    if "average_speed_mph" in columns:
        op.drop_column("shifts", "average_speed_mph")
    if "tracked_miles" in columns:
        op.drop_column("shifts", "tracked_miles")
