from app.application.port_in.auth import SignupResult
from app.application.port_out.password_hasher import PasswordHasherPort
from app.application.port_out.user_repository import UserRepositoryPort
from app.application.service.nickname import NicknameGenerator, with_generated_nickname
from app.domain.nickname import generate_nickname
from app.domain.user import is_test_email, normalize_email, validate_password


class SignupService:
    def __init__(
        self,
        users: UserRepositoryPort,
        hasher: PasswordHasherPort,
        nicknames: NicknameGenerator = generate_nickname,
    ):
        self._users = users
        self._hasher = hasher
        self._nicknames = nicknames

    async def execute(self, email: str, password: str) -> SignupResult:
        normalized = normalize_email(email)
        validate_password(password)
        password_hash = await self._hasher.hash(password)
        user = await with_generated_nickname(
            self._nicknames,
            lambda nickname: self._users.add(
                normalized, password_hash, nickname, is_test_email(normalized)
            ),
        )
        return SignupResult(id=user.id, email=user.email)
