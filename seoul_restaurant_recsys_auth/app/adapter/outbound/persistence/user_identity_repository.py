from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import UserIdentityModel, UserModel


class SqlUserIdentityRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def find_or_create_user(self, provider: str, provider_user_id: str) -> int:
        existing = await self._find(provider, provider_user_id)
        if existing is not None:
            return existing
        user_id = (
            await self._session.execute(
                insert(UserModel).values(email=None).returning(UserModel.id)
            )
        ).scalar_one()
        # 동시 첫 로그인: 유니크 제약이 직렬화한다. 진 쪽은 만든 유저를 지우고 이긴 쪽 유저를 쓴다
        linked = (
            await self._session.execute(
                insert(UserIdentityModel)
                .values(
                    user_id=user_id,
                    provider=provider,
                    provider_user_id=provider_user_id,
                )
                .on_conflict_do_nothing(
                    index_elements=[
                        UserIdentityModel.provider,
                        UserIdentityModel.provider_user_id,
                    ]
                )
                .returning(UserIdentityModel.user_id)
            )
        ).scalar_one_or_none()
        if linked is not None:
            return linked
        await self._session.execute(delete(UserModel).where(UserModel.id == user_id))
        return await self._find(provider, provider_user_id)

    async def _find(self, provider: str, provider_user_id: str) -> int | None:
        return (
            await self._session.execute(
                select(UserIdentityModel.user_id).where(
                    UserIdentityModel.provider == provider,
                    UserIdentityModel.provider_user_id == provider_user_id,
                )
            )
        ).scalar_one_or_none()
