from datetime import datetime

from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import RefreshTokenModel
from app.application.errors import UserNotFoundError
from app.domain.token import RefreshToken

USER_FK = "refresh_token_user_id_fkey"


class SqlRefreshTokenRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, user_id: int, token_hash: str, expires_at: datetime) -> None:
        self._session.add(
            RefreshTokenModel(
                user_id=user_id, token_hash=token_hash, expires_at=expires_at
            )
        )
        try:
            await self._session.flush()
        except IntegrityError as error:
            if USER_FK in str(error.orig):
                raise UserNotFoundError(user_id) from error
            raise

    async def find_by_hash(self, token_hash: str) -> RefreshToken | None:
        # with_for_update: 같은 토큰으로 동시에 갱신해도 하나만 성공하도록 행을 잠근다
        statement = (
            select(RefreshTokenModel)
            .where(RefreshTokenModel.token_hash == token_hash)
            .with_for_update()
        )
        model = (await self._session.execute(statement)).scalar_one_or_none()
        if model is None:
            return None
        return RefreshToken(
            id=model.id,
            user_id=model.user_id,
            token_hash=model.token_hash,
            expires_at=model.expires_at,
            revoked_at=model.revoked_at,
        )

    async def revoke(self, token_id: int, at: datetime) -> None:
        await self._session.execute(
            update(RefreshTokenModel)
            .where(RefreshTokenModel.id == token_id)
            .values(revoked_at=at)
        )

    async def delete_expired(self, user_id: int, now: datetime) -> None:
        await self._session.execute(
            delete(RefreshTokenModel).where(
                RefreshTokenModel.user_id == user_id,
                RefreshTokenModel.expires_at <= now,
            )
        )
