"""create users and refresh_token

Revision ID: 0001
Revises:
"""

from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        """
        CREATE TABLE users (
            id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            email varchar(320) NOT NULL UNIQUE,
            password_hash varchar(255),
            is_synthetic boolean NOT NULL DEFAULT false,
            created_at timestamptz NOT NULL DEFAULT now(),
            CONSTRAINT ck_users_email_lowercase CHECK (email = lower(email))
        )
        """
    )
    op.execute(
        """
        CREATE TABLE refresh_token (
            id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            user_id bigint NOT NULL REFERENCES users (id) ON DELETE CASCADE,
            token_hash varchar(64) NOT NULL UNIQUE,
            expires_at timestamptz NOT NULL,
            revoked_at timestamptz,
            created_at timestamptz NOT NULL DEFAULT now()
        )
        """
    )
    op.execute("CREATE INDEX idx_refresh_token_user_id ON refresh_token (user_id)")


def downgrade() -> None:
    op.execute("DROP TABLE refresh_token")
    op.execute("DROP TABLE users")
