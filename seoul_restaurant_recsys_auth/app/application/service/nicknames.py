"""내부 닉네임 묶음 조회 (spec/features/place-public-lists.md "닉네임"). id 와 닉네임만 밖에 준다."""

from app.application.port_in.auth import Me
from app.application.port_out.user_repository import UserRepositoryPort


class FindNicknamesService:
    def __init__(self, users: UserRepositoryPort):
        self._users = users

    async def execute(self, user_ids: list[int]) -> list[Me]:
        users = await self._users.find_by_ids(user_ids)
        return [Me(id=user.id, nickname=user.nickname) for user in users]
