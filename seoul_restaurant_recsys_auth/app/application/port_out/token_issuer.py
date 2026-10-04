from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class AccessToken:
    token: str
    expires_in: int


class TokenIssuerPort(Protocol):
    def issue_access_token(self, user_id: int) -> AccessToken: ...

    def generate_refresh_token(self) -> str: ...
