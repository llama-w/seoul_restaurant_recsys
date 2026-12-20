from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class SignupResult:
    id: int
    email: str


@dataclass(frozen=True)
class TokenPair:
    access_token: str
    refresh_token: str
    expires_in: int


@dataclass(frozen=True)
class Me:
    id: int
    nickname: str


class SignupUseCase(Protocol):
    async def execute(self, email: str, password: str) -> SignupResult: ...


class LoginUseCase(Protocol):
    async def execute(self, email: str, password: str) -> TokenPair: ...


class RefreshUseCase(Protocol):
    async def execute(self, refresh_token: str) -> TokenPair: ...


class KakaoStartUseCase(Protocol):
    async def execute(self, challenge: str) -> str:
        """카카오 동의 화면 주소."""
        ...


class KakaoCallbackUseCase(Protocol):
    async def execute(
        self, code: str | None, state: str | None, error: str | None
    ) -> str:
        """앱으로 돌려보낼 주소 (tastile://auth/kakao?code= 또는 ?error=)."""
        ...


class KakaoTokenUseCase(Protocol):
    async def execute(self, code: str, verifier: str) -> TokenPair: ...


class GetMeUseCase(Protocol):
    async def execute(self, user_id: int) -> Me: ...


class UpdateNicknameUseCase(Protocol):
    async def execute(self, user_id: int, nickname: str) -> Me: ...


class FindNicknamesUseCase(Protocol):
    async def execute(self, user_ids: list[int]) -> list[Me]:
        """있는 유저의 id 와 닉네임만. 순서는 정하지 않는다."""
        ...
