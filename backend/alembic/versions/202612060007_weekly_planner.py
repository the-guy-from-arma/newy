"""Persistent weekly calendar and idea inbox."""
from alembic import op
import sqlalchemy as sa

revision = "202612060007"
down_revision = "202605250006"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table("planner_weeks",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("week", sa.Date(), nullable=False),
        sa.Column("version", sa.Integer(), nullable=False),
        sa.Column("payload", sa.JSON(), nullable=False),
        sa.UniqueConstraint("user_id", "week", name="uq_planner_user_week"))
    op.create_index("ix_planner_weeks_user_id", "planner_weeks", ["user_id"])


def downgrade():
    op.drop_table("planner_weeks")
