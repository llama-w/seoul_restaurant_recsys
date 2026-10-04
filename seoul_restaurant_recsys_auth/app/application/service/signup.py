from app.application.port_in.auth import SignupResult
from app.application.port_out.password_hasher import PasswordHasherPort
from app.application.port_out.user_repository import UserRepositoryPort
from app.domain.user import normalize_email, validate_password


class SignupService:
    def __init__(self, users: UserRepositoryPort, hasher: PasswordHasherPort):
        self._users = users
        self._hasher = hasher

    async def execute(self, email: str, password: str) -> SignupResult:
        normalized = normalize_email(email)
        validate_password(password)
        user = await self._users.add(normalized, await self._hasher.hash(password))
        return SignupResult(id=user.id, email=user.email)
