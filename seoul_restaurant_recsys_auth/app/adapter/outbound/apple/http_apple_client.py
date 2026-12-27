"""Apple REST 어댑터: 공개키(JWKS), authorizationCode 교환, 토큰 취소. Apple refresh token 은 저장하지 않는다.

실패 메시지에는 고정 문구만 싣는다: code·토큰·client_secret·개인키가 로그에 남지 않게
httpx·jwt 예외 메시지도 옮기지 않는다.
"""

import time
from collections.abc import Callable, Mapping

import httpx
import jwt

from app.application.errors import AppleUnavailableError, InvalidAppleCodeError
from app.core.config import Settings
from app.domain.apple import APPLE_ISSUER
from app.domain.errors import InvalidAppleTokenError

KEY_CACHE_SECONDS = 3600
CLIENT_SECRET_TTL_SECONDS = 300


class HttpAppleClient:
    def __init__(
        self,
        settings: Settings,
        transport: httpx.AsyncBaseTransport | None = None,
        monotonic: Callable[[], float] = time.monotonic,
    ):
        self._bundle_id = settings.apple_bundle_id.strip()
        self._team_id = settings.apple_team_id.strip()
        self._key_id = settings.apple_key_id.strip()
        # 환경 변수는 한 줄이라 줄바꿈이 \n 두 글자로 온다
        self._private_key = settings.apple_private_key.strip().replace("\\n", "\n")
        self._base = settings.apple_base_url.rstrip("/")
        self._timeout = settings.apple_timeout_seconds
        self._transport = transport
        self._monotonic = monotonic
        self._keys: dict[str, jwt.PyJWK] = {}
        self._keys_fetched_at: float | None = None
        self.configured = bool(self._team_id and self._key_id and self._private_key)

    async def verify_identity_token(self, token: str) -> Mapping[str, object]:
        try:
            kid = jwt.get_unverified_header(token).get("kid")
        except jwt.PyJWTError:
            raise InvalidAppleTokenError from None
        # kid 가 없거나 문자열이 아니면 Apple 공개키를 다시 받지 않고 끊는다
        if not isinstance(kid, str) or not kid:
            raise InvalidAppleTokenError
        key = await self._public_key(kid)
        try:
            # 클레임 검사는 domain.apple.check_claims 한 곳에서 한다
            return jwt.decode(
                token,
                key,
                algorithms=["RS256"],
                options={
                    "verify_aud": False,
                    "verify_iss": False,
                    "verify_exp": False,
                },
            )
        except jwt.PyJWTError:
            raise InvalidAppleTokenError from None

    async def exchange_code(self, code: str) -> str:
        response = await self._post(
            "/auth/token", {"grant_type": "authorization_code", "code": code}
        )
        body = _json_object(response)
        if response.status_code == 400 and body.get("error") == "invalid_grant":
            raise InvalidAppleCodeError
        refresh_token = body.get("refresh_token")
        if response.status_code != 200 or not isinstance(refresh_token, str):
            raise AppleUnavailableError(f"token: status {response.status_code}")
        return refresh_token

    async def revoke(self, refresh_token: str) -> None:
        response = await self._post(
            "/auth/revoke",
            {"token": refresh_token, "token_type_hint": "refresh_token"},
        )
        if response.status_code != 200:
            raise AppleUnavailableError(f"revoke: status {response.status_code}")

    async def _public_key(self, kid: str) -> jwt.PyJWK:
        """1시간 캐시. 캐시에 없는 kid 면 한 번만 다시 받는다."""
        if self._cache_expired() or kid not in self._keys:
            await self._fetch_keys()
        if kid not in self._keys:
            raise InvalidAppleTokenError
        return self._keys[kid]

    def _cache_expired(self) -> bool:
        fetched_at = self._keys_fetched_at
        return fetched_at is None or self._monotonic() - fetched_at >= KEY_CACHE_SECONDS

    async def _fetch_keys(self) -> None:
        response = await self._send("GET", "/auth/keys")
        keys = _json_object(response).get("keys")
        if response.status_code != 200 or not isinstance(keys, list):
            raise AppleUnavailableError(f"keys: status {response.status_code}")
        try:
            self._keys = {key["kid"]: jwt.PyJWK(key, algorithm="RS256") for key in keys}
        except (jwt.PyJWTError, KeyError, TypeError, ValueError):
            raise AppleUnavailableError("keys: unreadable") from None
        self._keys_fetched_at = self._monotonic()

    async def _post(self, path: str, data: dict[str, str]) -> httpx.Response:
        credentials = {
            "client_id": self._bundle_id,
            "client_secret": self._client_secret(),
        }
        return await self._send("POST", path, data=credentials | data)

    async def _send(self, method: str, path: str, **kwargs) -> httpx.Response:
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout, transport=self._transport
            ) as client:
                return await client.request(method, f"{self._base}{path}", **kwargs)
        except httpx.HTTPError as error:
            raise AppleUnavailableError(f"network: {type(error).__name__}") from None

    def _client_secret(self) -> str:
        now = int(time.time())
        claims = {
            "iss": self._team_id,
            "sub": self._bundle_id,
            "aud": APPLE_ISSUER,
            "iat": now,
            "exp": now + CLIENT_SECRET_TTL_SECONDS,
        }
        try:
            return jwt.encode(
                claims,
                self._private_key,
                algorithm="ES256",
                headers={"kid": self._key_id},
            )
        except (jwt.PyJWTError, ValueError, TypeError):
            raise AppleUnavailableError("client secret: bad private key") from None


def _json_object(response: httpx.Response) -> dict:
    """JSON 객체가 아니면 빈 dict. 상태 코드와 필드 검사는 호출자가 한다."""
    try:
        body = response.json()
    except ValueError:
        return {}
    return body if isinstance(body, dict) else {}
