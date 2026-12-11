"""내 정보: 닉네임 조회·변경 (spec/features/user-onboarding.md)."""

from app.application.errors import AuthRequiredError
from app.application.port_in.auth import Me
from app.application.port_out.user_repository import UserRepositoryPort
from app.domain.nickname import normalize_nickname


class GetMeService:
    def __init__(self, users: UserRepositoryPort):
        self._users = users

    async def execute(self, user_id: int) -> Me:
        user = await self._users.find_by_id(user_id)
        if user is None:  # 토큰은 유효하지만 계정이 없다
            raise AuthRequiredError
        return Me(id=user.id, nickname=user.nickname)


class UpdateNicknameService:
    def __init__(self, users: UserRepositoryPort):
        self._users = users

    async def execute(self, user_id: int, nickname: str) -> Me:
        normalized = normalize_nickname(nickname)
        if await self._users.find_by_id(user_id) is None:
            raise AuthRequiredError
        await self._users.update_nickname(user_id, normalized)
        return Me(id=user_id, nickname=normalized)
