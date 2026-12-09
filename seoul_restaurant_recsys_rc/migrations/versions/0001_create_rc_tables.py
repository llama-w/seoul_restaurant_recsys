"""create rc tables (interaction, model_run)

Revision ID: 0001
Revises:
"""

from pathlib import Path

from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None

SQL = Path(__file__).resolve().parents[1] / "sql" / "0001_create_rc_tables.sql"


def upgrade() -> None:
    # exec_driver_sql: 바인드 파라미터 해석 없이 DDL 원문을 그대로 실행한다
    op.get_bind().exec_driver_sql(SQL.read_text())


def downgrade() -> None:
    # 첫 리비전을 되돌리면 학습 데이터(interaction)가 사라지므로 지원하지 않는다
    raise NotImplementedError("0001 downgrade is not supported")
