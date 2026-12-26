from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import UserIdentityModel, UserModel
from app.application.errors import NicknameTakenError


class SqlUserIdentityRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def find_or_create_user(
        self, provider: str, provider_user_id: str, nickname: str
    ) -> int:
        existing = await self._find(provider, provider_user_id)
        if existing is not None:
            return existing
        user_id = (
            await self._session.execute(
                insert(UserModel)
                .values(email=None, nickname=nickname)
                .on_conflict_do_nothing()
                .returning(UserModel.id)
            )
        ).scalar_one_or_none()
        if user_id is None:
            # 닉네임이 겹쳤다. 동시 첫 로그인에서 이긴 쪽이 같은 닉네임을 썼을 수 있으니 연결부터 다시 본다
            existing = await self._find(provider, provider_user_id)
            if existing is not None:
                return existing
            raise NicknameTakenError(nickname)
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

    async def has_provider(self, user_id: int, provider: str) -> bool:
        linked = select(UserIdentityModel.user_id).where(
            UserIdentityModel.user_id == user_id,
            UserIdentityModel.provider == provider,
        )
        return (await self._session.execute(linked.limit(1))).first() is not None

    async def _find(self, provider: str, provider_user_id: str) -> int | None:
        return (
            await self._session.execute(
                select(UserIdentityModel.user_id).where(
                    UserIdentityModel.provider == provider,
                    UserIdentityModel.provider_user_id == provider_user_id,
                )
            )
        ).scalar_one_or_none()
