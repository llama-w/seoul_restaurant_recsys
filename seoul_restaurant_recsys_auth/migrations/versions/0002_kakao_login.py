"""kakao login: nullable email, user_identity, oauth_attempt

spec/features/auth-kakao-login.md

Revision ID: 0002
Revises: 0001
"""

from alembic import op

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # 카카오에서 이메일을 받지 않는다. UNIQUE 는 NULL 끼리 충돌하지 않는다
    op.execute("ALTER TABLE users ALTER COLUMN email DROP NOT NULL")
    op.execute(
        """
        CREATE TABLE user_identity (
            id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            user_id bigint NOT NULL REFERENCES users (id) ON DELETE CASCADE,
            provider varchar(20) NOT NULL,
            provider_user_id varchar(64) NOT NULL,
            created_at timestamptz NOT NULL DEFAULT now(),
            CONSTRAINT uq_user_identity_provider_user UNIQUE (provider, provider_user_id)
        )
        """
    )
    op.execute("CREATE INDEX idx_user_identity_user_id ON user_identity (user_id)")
    # state·loginCode 는 원문 대신 SHA-256 해시만 저장한다
    op.execute(
        """
        CREATE TABLE oauth_attempt (
            state_hash varchar(64) PRIMARY KEY,
            challenge varchar(43) NOT NULL,
            login_code_hash varchar(64) UNIQUE,
            user_id bigint REFERENCES users (id) ON DELETE CASCADE,
            expires_at timestamptz NOT NULL
        )
        """
    )


def downgrade() -> None:
    op.execute("DROP TABLE oauth_attempt")
    op.execute("DROP TABLE user_identity")
    # 이메일 없는 유저(카카오 유저)는 이전 스키마에 둘 수 없다
    op.execute("DELETE FROM users WHERE email IS NULL")
    op.execute("ALTER TABLE users ALTER COLUMN email SET NOT NULL")
