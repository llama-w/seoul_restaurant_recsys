"""users.is_test: 테스트 도메인 이메일 계정 표시, 기존 계정도 채운다

spec/features/place-taste-recommend.md

Revision ID: 0004
Revises: 0003
"""

from alembic import op
from sqlalchemy import text

from app.domain.user import TEST_EMAIL_DOMAINS

revision = "0004"
down_revision = "0003"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE users ADD COLUMN is_test boolean NOT NULL DEFAULT false")
    op.get_bind().execute(
        text(
            "UPDATE users SET is_test = true "
            "WHERE lower(split_part(email, '@', 2)) = ANY (:domains)"
        ),
        {"domains": sorted(TEST_EMAIL_DOMAINS)},
    )


def downgrade() -> None:
    op.execute("ALTER TABLE users DROP COLUMN is_test")
