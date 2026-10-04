import secrets
from datetime import timedelta

import jwt

from app.application.port_out.clock import ClockPort
from app.application.port_out.token_issuer import AccessToken


class JwtTokenIssuer:
    def __init__(
        self, private_key: str, issuer: str, ttl_seconds: int, clock: ClockPort
    ):
        self._private_key = private_key
        self._issuer = issuer
        self._ttl_seconds = ttl_seconds
        self._clock = clock

    def issue_access_token(self, user_id: int) -> AccessToken:
        now = self._clock.now()
        payload = {
            "sub": str(user_id),
            "iat": now,
            "exp": now + timedelta(seconds=self._ttl_seconds),
            "iss": self._issuer,
        }
        token = jwt.encode(payload, self._private_key, algorithm="RS256")
        return AccessToken(token=token, expires_in=self._ttl_seconds)

    def generate_refresh_token(self) -> str:
        return secrets.token_urlsafe(32)
