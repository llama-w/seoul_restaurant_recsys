from sqlalchemy import delete, exists, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import (
    OAuthAttemptModel,
    RefreshTokenModel,
    UserModel,
)
from app.application.errors import EmailTakenError, NicknameTakenError
from app.domain.user import User

NICKNAME_INDEX = "uq_users_nickname_lower"


def to_user(model: UserModel) -> User:
    return User(
        id=model.id,
        email=model.email,
        password_hash=model.password_hash,
        nickname=model.nickname,
        is_test=model.is_test,
    )


class SqlUserRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(
        self, email: str, password_hash: str, nickname: str, is_test: bool = False
    ) -> User:
        # ON CONFLICT DO NOTHING으로 동시 가입 경합도 DB 유니크 제약(이메일, lower(닉네임))이 직렬화한다
        # (예외로 흐름을 제어하지 않는다). 어느 쪽이 겹쳤는지는 이메일을 다시 보고 가린다
        statement = (
            insert(UserModel)
            .values(
                email=email,
                password_hash=password_hash,
                nickname=nickname,
                is_test=is_test,
            )
            .on_conflict_do_nothing()
            .returning(UserModel.id)
        )
        user_id = (await self._session.execute(statement)).scalar_one_or_none()
        if user_id is None:
            if await self._email_exists(email):
                raise EmailTakenError(email)
            raise NicknameTakenError(nickname)
        return User(
            id=user_id,
            email=email,
            password_hash=password_hash,
            nickname=nickname,
            is_test=is_test,
        )

    async def find_by_email(self, email: str) -> User | None:
        model = (
            await self._session.execute(
                select(UserModel).where(UserModel.email == email)
            )
        ).scalar_one_or_none()
        return to_user(model) if model else None

    async def find_by_id(self, user_id: int) -> User | None:
        model = await self._session.get(UserModel, user_id)
        return to_user(model) if model else None

    async def find_by_ids(self, user_ids: list[int]) -> list[User]:
        if not user_ids:
            return []
        models = await self._session.scalars(
            select(UserModel).where(UserModel.id.in_(user_ids))
        )
        return [to_user(model) for model in models]

    async def update_nickname(self, user_id: int, nickname: str) -> None:
        # 동시에 같은 닉네임으로 바꾸면 유니크 인덱스가 뒤쪽을 기다리게 했다가 거절한다
        statement = (
            update(UserModel).where(UserModel.id == user_id).values(nickname=nickname)
        )
        try:
            async with self._session.begin_nested():
                await self._session.execute(statement)
        except IntegrityError as error:
            if NICKNAME_INDEX in str(error.orig):
                raise NicknameTakenError(nickname) from error
            raise

    async def delete(self, user_id: int) -> bool:
        # 갱신과 카카오 토큰 교환은 자기 행을 잠근 뒤 users 를 FK 로 확인한다. users 부터 지우면 교착되므로 그 행들을 먼저 지운다.
        # user_identity 와 그 사이 새로 생긴 토큰은 FK CASCADE 가 지운다
        for model in (RefreshTokenModel, OAuthAttemptModel):
            await self._session.execute(delete(model).where(model.user_id == user_id))
        deleted = await self._session.scalar(
            delete(UserModel).where(UserModel.id == user_id).returning(UserModel.id)
        )
        return deleted is not None

    async def _email_exists(self, email: str) -> bool:
        return bool(
            await self._session.scalar(select(exists().where(UserModel.email == email)))
        )
