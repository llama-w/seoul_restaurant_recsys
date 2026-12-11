from collections.abc import Awaitable, Callable

from app.application.errors import NicknameTakenError

MAX_NICKNAME_ATTEMPTS = 10

NicknameGenerator = Callable[[], str]


async def with_generated_nickname[T](
    generate: NicknameGenerator, create: Callable[[str], Awaitable[T]]
) -> T:
    """자동 닉네임으로 create 를 부른다. 겹치면 새로 뽑아 다시 부른다."""
    for _ in range(MAX_NICKNAME_ATTEMPTS):
        try:
            return await create(generate())
        except NicknameTakenError:
            continue
    raise NicknameTakenError("자동 닉네임을 정하지 못했습니다.")
