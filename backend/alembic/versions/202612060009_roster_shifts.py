"""Assigned daily shifts and personal attendance ledger."""
from alembic import op
import sqlalchemy as sa

revision = "202612060009"
down_revision = "202612060008"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table("roster_shifts",
        sa.Column("id", sa.String(40), primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("day", sa.Date(), nullable=False),
        sa.Column("timezone", sa.String(80), nullable=False),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("status", sa.String(20), nullable=False),
        sa.Column("issued_at", sa.DateTime(timezone=True), nullable=False),
        *[sa.Column(name, sa.DateTime(timezone=True)) for name in
          ("checked_in_at", "reviewed_at", "canceled_at", "no_show_at", "transfer_paid_at", "excused_at")],
        sa.Column("note", sa.Text(), nullable=False),
        sa.Column("version", sa.Integer(), nullable=False),
        sa.UniqueConstraint("user_id", "day", name="uq_roster_user_day"))
    op.create_index("ix_roster_shifts_user_id", "roster_shifts", ["user_id"])


def downgrade():
    op.drop_table("roster_shifts")
