"""user nickname: 기존 계정에 자동 닉네임을 채우고 대소문자 무시 유일

spec/features/user-onboarding.md

Revision ID: 0003
Revises: 0002
"""

from alembic import op
from sqlalchemy import text

from app.domain.nickname import generate_nickname

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE users ADD COLUMN nickname varchar(12)")
    connection = op.get_bind()
    user_ids = connection.execute(text("SELECT id FROM users ORDER BY id")).scalars()
    used: set[str] = set()
    rows = []
    for user_id in user_ids:
        nickname = generate_nickname()
        while nickname.lower() in used:  # 겹치면 다시 뽑는다
            nickname = generate_nickname()
        used.add(nickname.lower())
        rows.append({"id": user_id, "nickname": nickname})
    if rows:
        connection.execute(
            text("UPDATE users SET nickname = :nickname WHERE id = :id"), rows
        )
    op.execute("ALTER TABLE users ALTER COLUMN nickname SET NOT NULL")
    op.execute("CREATE UNIQUE INDEX uq_users_nickname_lower ON users (lower(nickname))")


def downgrade() -> None:
    op.execute("DROP INDEX uq_users_nickname_lower")
    op.execute("ALTER TABLE users DROP COLUMN nickname")
