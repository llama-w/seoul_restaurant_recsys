"""add interaction.event_id (review event idempotency key)

Revision ID: 0002
Revises: 0001
"""

from pathlib import Path

from alembic import op

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None

SQL = Path(__file__).resolve().parents[1] / "sql" / "0002_add_interaction_event_id.sql"


def upgrade() -> None:
    op.get_bind().exec_driver_sql(SQL.read_text())


def downgrade() -> None:
    # 되돌리면 소비 멱등성 키가 사라져 이벤트 재전달 시 중복 저장된다. 0001 과 같이 지원하지 않는다
    raise NotImplementedError("0002 downgrade is not supported")
