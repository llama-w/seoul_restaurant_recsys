from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.application.errors import EmailTakenError
from app.domain.user import User


class SqlUserRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, email: str, password_hash: str) -> User:
        # ON CONFLICT로 동시 가입 경합도 DB 유니크 제약이 직렬화한다
        row = (
            await self._session.execute(
                text(
                    "INSERT INTO users (email, password_hash) VALUES (:email, :password_hash) "
                    "ON CONFLICT (email) DO NOTHING RETURNING id"
                ),
                {"email": email, "password_hash": password_hash},
            )
        ).first()
        if row is None:
            raise EmailTakenError(email)
        return User(id=row.id, email=email, password_hash=password_hash)

    async def find_by_email(self, email: str) -> User | None:
        row = (
            await self._session.execute(
                text("SELECT id, email, password_hash FROM users WHERE email = :email"),
                {"email": email},
            )
        ).first()
        return (
            User(id=row.id, email=row.email, password_hash=row.password_hash)
            if row
            else None
        )
