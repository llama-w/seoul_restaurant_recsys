"""user_deletion_outbox: 탈퇴 이벤트 auth.user-deleted 의 아웃박스

spec/features/auth-account-deletion.md

Revision ID: 0005
Revises: 0004
"""

from alembic import op

revision = "0005"
down_revision = "0004"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # users 를 지운 뒤에도 남아야 하므로 FK 가 없다. 발행한 행도 지우지 않는다 (published_at 을 비우면 다시 발행)
    op.execute(
        """
        CREATE TABLE user_deletion_outbox (
            id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            event_id uuid NOT NULL UNIQUE,
            user_id bigint NOT NULL,
            request_id text,
            occurred_at timestamptz NOT NULL,
            published_at timestamptz
        )
        """
    )
    op.execute(
        "CREATE INDEX idx_user_deletion_outbox_unpublished "
        "ON user_deletion_outbox (id) WHERE published_at IS NULL"
    )


def downgrade() -> None:
    op.execute("DROP TABLE user_deletion_outbox")
