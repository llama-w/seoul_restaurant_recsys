from datetime import datetime

from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import OAuthAttemptModel
from app.domain.oauth import OAuthAttempt


class SqlOAuthAttemptRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, state_hash: str, challenge: str, expires_at: datetime) -> None:
        self._session.add(
            OAuthAttemptModel(
                state_hash=state_hash, challenge=challenge, expires_at=expires_at
            )
        )
        await self._session.flush()

    async def delete_expired(self, now: datetime) -> None:
        await self._session.execute(
            delete(OAuthAttemptModel).where(OAuthAttemptModel.expires_at <= now)
        )

    async def find_by_state_hash(self, state_hash: str) -> OAuthAttempt | None:
        return await self._find_for_update(OAuthAttemptModel.state_hash == state_hash)

    async def find_by_login_code_hash(self, code_hash: str) -> OAuthAttempt | None:
        return await self._find_for_update(
            OAuthAttemptModel.login_code_hash == code_hash
        )

    async def issue_login_code(
        self, state_hash: str, code_hash: str, user_id: int, expires_at: datetime
    ) -> None:
        await self._session.execute(
            update(OAuthAttemptModel)
            .where(OAuthAttemptModel.state_hash == state_hash)
            .values(login_code_hash=code_hash, user_id=user_id, expires_at=expires_at)
        )

    async def delete(self, state_hash: str) -> None:
        await self._session.execute(
            delete(OAuthAttemptModel).where(OAuthAttemptModel.state_hash == state_hash)
        )

    async def _find_for_update(self, condition) -> OAuthAttempt | None:
        # with_for_update: 같은 state·loginCode 로 동시에 들어와도 하나만 통과하도록 행을 잠근다.
        # populate_existing: 기다린 뒤 다른 트랜잭션이 바꾼 값을 세션 캐시가 아니라 DB에서 읽는다
        statement = (
            select(OAuthAttemptModel)
            .where(condition)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        model = (await self._session.execute(statement)).scalar_one_or_none()
        if model is None:
            return None
        return OAuthAttempt(
            state_hash=model.state_hash,
            challenge=model.challenge,
            login_code_hash=model.login_code_hash,
            user_id=model.user_id,
            expires_at=model.expires_at,
        )
