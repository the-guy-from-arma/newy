"""Recurring availability, goals, mileage and appearance preferences."""
from alembic import op
import sqlalchemy as sa

revision = "202612060008"
down_revision = "202612060007"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table("user_preferences",
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("version", sa.Integer(), nullable=False),
        sa.Column("payload", sa.JSON(), nullable=False))


def downgrade():
    op.drop_table("user_preferences")
