from datetime import datetime

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.token import RefreshToken


class SqlRefreshTokenRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, user_id: int, token_hash: str, expires_at: datetime) -> None:
        await self._session.execute(
            text(
                "INSERT INTO refresh_token (user_id, token_hash, expires_at) VALUES (:user_id, :token_hash, :expires_at)"
            ),
            {"user_id": user_id, "token_hash": token_hash, "expires_at": expires_at},
        )

    async def find_by_hash(self, token_hash: str) -> RefreshToken | None:
        # FOR UPDATE: 같은 토큰으로 동시에 갱신해도 하나만 성공하도록 행을 잠근다
        row = (
            await self._session.execute(
                text(
                    "SELECT id, user_id, token_hash, expires_at, revoked_at FROM refresh_token "
                    "WHERE token_hash = :token_hash FOR UPDATE"
                ),
                {"token_hash": token_hash},
            )
        ).first()
        if row is None:
            return None
        return RefreshToken(
            id=row.id,
            user_id=row.user_id,
            token_hash=row.token_hash,
            expires_at=row.expires_at,
            revoked_at=row.revoked_at,
        )

    async def revoke(self, token_id: int, at: datetime) -> None:
        await self._session.execute(
            text("UPDATE refresh_token SET revoked_at = :at WHERE id = :id"),
            {"at": at, "id": token_id},
        )
