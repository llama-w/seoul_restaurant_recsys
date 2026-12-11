"""닉네임 자동 부여와 내 정보 (spec/features/user-onboarding.md)."""

import pytest

from app.application.errors import AuthRequiredError, NicknameTakenError
from app.application.service.kakao_login import (
    KakaoCallbackService,
    KakaoStartService,
)
from app.application.service.me import GetMeService, UpdateNicknameService
from app.application.service.signup import SignupService
from app.domain.errors import InvalidNicknameError
from app.domain.oauth import KAKAO_PROVIDER
from tests.application.fakes import (
    FakeClock,
    FakeHasher,
    FakeKakaoClient,
    FakeOAuthAttemptRepository,
    FakeUserIdentityRepository,
    FakeUserRepository,
    SequenceNicknames,
)
from tests.application.test_kakao_login import CHALLENGE, query

# ---- 가입 때 자동 부여


async def test_signup_assigns_generated_nickname():
    users = FakeUserRepository()
    signup = SignupService(users, FakeHasher(), SequenceNicknames("배고픈 고양이 27"))

    await signup.execute("user@example.com", "password123")

    assert users.users["user@example.com"].nickname == "배고픈 고양이 27"


async def test_signup_draws_again_when_nickname_is_taken_ignoring_case():
    users = FakeUserRepository()
    await SignupService(users, FakeHasher(), SequenceNicknames("Cat 1")).execute(
        "a@example.com", "password123"
    )
    nicknames = SequenceNicknames("cat 1", "CAT 1", "졸린 판다 3")

    await SignupService(users, FakeHasher(), nicknames).execute(
        "b@example.com", "password123"
    )

    assert users.users["b@example.com"].nickname == "졸린 판다 3"
    assert nicknames.calls == 3


async def test_signup_gives_up_after_too_many_collisions():
    users = FakeUserRepository()
    await SignupService(users, FakeHasher(), SequenceNicknames("same 1")).execute(
        "a@example.com", "password123"
    )
    always_same = SequenceNicknames(*["same 1"] * 100)

    with pytest.raises(NicknameTakenError):
        await SignupService(users, FakeHasher(), always_same).execute(
            "b@example.com", "password123"
        )
    assert "b@example.com" not in users.users


async def test_first_kakao_login_assigns_nickname_and_retries_collisions():
    identities = FakeUserIdentityRepository(taken_nicknames={"배고픈 고양이 27"})
    attempts = FakeOAuthAttemptRepository()
    kakao = FakeKakaoClient(member_id=777)
    clock = FakeClock()
    nicknames = SequenceNicknames("배고픈 고양이 27", "졸린 판다 3")
    callback = KakaoCallbackService(kakao, attempts, identities, clock, nicknames)
    start = KakaoStartService(kakao, attempts, clock)
    state = query(await start.execute(CHALLENGE))["state"]

    await callback.execute(code="kakao-code", state=state, error=None)

    user_id = identities.identities[(KAKAO_PROVIDER, "777")]
    assert identities.nicknames[user_id] == "졸린 판다 3"


# ---- GET /me, PATCH /me


@pytest.fixture
async def users():
    users = FakeUserRepository()
    signup = SignupService(
        users, FakeHasher(), SequenceNicknames("배고픈 고양이 27", "Tasty Cat")
    )
    await signup.execute("me@example.com", "password123")  # id 1
    await signup.execute("other@example.com", "password123")  # id 2
    return users


async def test_get_me_returns_own_id_and_nickname(users):
    me = await GetMeService(users).execute(1)

    assert (me.id, me.nickname) == (1, "배고픈 고양이 27")


async def test_get_me_for_unknown_user_requires_auth(users):
    with pytest.raises(AuthRequiredError):
        await GetMeService(users).execute(999)


async def test_update_nickname_saves_normalized_value(users):
    me = await UpdateNicknameService(users).execute(1, "  새 닉네임 ")

    assert (me.id, me.nickname) == (1, "새 닉네임")
    assert users.users["me@example.com"].nickname == "새 닉네임"
    assert users.users["other@example.com"].nickname == "Tasty Cat"


async def test_update_nickname_to_own_nickname_in_other_case_is_allowed(users):
    me = await UpdateNicknameService(users).execute(2, "tasty cat")

    assert me.nickname == "tasty cat"


async def test_update_nickname_taken_by_other_ignoring_case_conflicts(users):
    with pytest.raises(NicknameTakenError):
        await UpdateNicknameService(users).execute(1, "TASTY CAT")
    assert users.users["me@example.com"].nickname == "배고픈 고양이 27"


@pytest.mark.parametrize("raw", ["가", "가" * 13, "고양이!", "고양이😀"])
async def test_update_nickname_rejects_invalid_values(users, raw):
    with pytest.raises(InvalidNicknameError):
        await UpdateNicknameService(users).execute(1, raw)
    assert users.users["me@example.com"].nickname == "배고픈 고양이 27"


async def test_update_nickname_for_unknown_user_requires_auth(users):
    with pytest.raises(AuthRequiredError):
        await UpdateNicknameService(users).execute(999, "새 닉네임")
