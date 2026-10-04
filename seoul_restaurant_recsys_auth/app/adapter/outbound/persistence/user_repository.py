from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import UserModel
from app.application.errors import EmailTakenError
from app.domain.user import User


class SqlUserRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, email: str, password_hash: str) -> User:
        # ON CONFLICT DO NOTHING으로 동시 가입 경합도 DB 유니크 제약이 직렬화한다 (예외로 흐름을 제어하지 않는다)
        statement = (
            insert(UserModel)
            .values(email=email, password_hash=password_hash)
            .on_conflict_do_nothing(index_elements=[UserModel.email])
            .returning(UserModel.id)
        )
        user_id = (await self._session.execute(statement)).scalar_one_or_none()
        if user_id is None:
            raise EmailTakenError(email)
        return User(id=user_id, email=email, password_hash=password_hash)

    async def find_by_email(self, email: str) -> User | None:
        model = (
            await self._session.execute(
                select(UserModel).where(UserModel.email == email)
            )
        ).scalar_one_or_none()
        return (
            User(id=model.id, email=model.email, password_hash=model.password_hash)
            if model
            else None
        )
