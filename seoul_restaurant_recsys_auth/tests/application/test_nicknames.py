"""내부 닉네임 조회 (spec/features/place-public-lists.md "닉네임")."""

from app.application.service.nicknames import FindNicknamesService
from app.application.service.signup import SignupService
from tests.application.fakes import FakeHasher, FakeUserRepository, SequenceNicknames


async def test_returns_only_known_ids_with_their_nicknames():
    users = FakeUserRepository()
    signup = SignupService(
        users, FakeHasher(), SequenceNicknames("배고픈 고양이 27", "졸린 판다 3")
    )
    await signup.execute("a@example.com", "password123")  # id 1
    await signup.execute("b@example.com", "password123")  # id 2

    found = await FindNicknamesService(users).execute([2, 999, 1, 2])

    assert sorted((n.id, n.nickname) for n in found) == [
        (1, "배고픈 고양이 27"),
        (2, "졸린 판다 3"),
    ]
