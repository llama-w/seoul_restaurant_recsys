"""create deleted_user (withdrawn users)

Revision ID: 0003
Revises: 0002
"""

from pathlib import Path

from alembic import op

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None

SQL = Path(__file__).resolve().parents[1] / "sql" / "0003_create_deleted_user.sql"


def upgrade() -> None:
    op.get_bind().exec_driver_sql(SQL.read_text())


def downgrade() -> None:
    # 되돌리면 탈퇴한 유저의 데이터가 되살아날 수 있다. 0001 과 같이 지원하지 않는다
    raise NotImplementedError("0003 downgrade is not supported")
