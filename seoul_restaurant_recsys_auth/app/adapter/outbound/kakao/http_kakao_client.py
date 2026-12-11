"""카카오 REST API 어댑터. 카카오 토큰은 회원번호를 읽는 데만 쓰고 버린다.

실패 이유(KakaoLoginFailedError 메시지)에는 고정 문구만 싣는다: 인가 코드·토큰·시크릿이 로그에 남지 않게
httpx 예외 메시지(주소 포함)도 옮기지 않는다.
"""

from urllib.parse import urlencode

import httpx

from app.application.errors import KakaoLoginFailedError
from app.core.config import Settings
from app.domain.oauth import parse_member_id


class HttpKakaoClient:
    def __init__(
        self, settings: Settings, transport: httpx.AsyncBaseTransport | None = None
    ):
        self._client_id = settings.kakao_rest_api_key.strip()
        self._client_secret = settings.kakao_client_secret.strip()
        self._redirect_uri = settings.kakao_redirect_uri
        self._auth_base = settings.kakao_auth_base_url.rstrip("/")
        self._api_base = settings.kakao_api_base_url.rstrip("/")
        self._timeout = settings.kakao_timeout_seconds
        self._transport = transport
        self.configured = bool(self._client_id and self._client_secret)

    def authorize_url(self, state: str) -> str:
        query = urlencode(
            {
                "client_id": self._client_id,
                "redirect_uri": self._redirect_uri,
                "response_type": "code",
                "state": state,
            }
        )
        return f"{self._auth_base}/oauth/authorize?{query}"

    async def fetch_member_id(self, code: str) -> int:
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout, transport=self._transport
            ) as client:
                access_token = await self._exchange(client, code)
                return await self._member_id(client, access_token)
        except httpx.TimeoutException:
            raise KakaoLoginFailedError("timeout") from None
        except httpx.HTTPError as error:
            raise KakaoLoginFailedError(f"network: {type(error).__name__}") from None

    async def _exchange(self, client: httpx.AsyncClient, code: str) -> str:
        response = await client.post(
            f"{self._auth_base}/oauth/token",
            data={
                "grant_type": "authorization_code",
                "client_id": self._client_id,
                "redirect_uri": self._redirect_uri,
                "code": code,
                "client_secret": self._client_secret,
            },
        )
        body = _json_object(response, "token")
        access_token = body.get("access_token")
        if not isinstance(access_token, str) or not access_token:
            raise KakaoLoginFailedError("token: no access_token")
        return access_token

    async def _member_id(self, client: httpx.AsyncClient, access_token: str) -> int:
        response = await client.get(
            f"{self._api_base}/v2/user/me",
            headers={"Authorization": f"Bearer {access_token}"},
        )
        member_id = parse_member_id(_json_object(response, "user"))
        if member_id is None:
            raise KakaoLoginFailedError("user: no member id")
        return member_id


def _json_object(response: httpx.Response, step: str) -> dict:
    if response.status_code != 200:
        raise KakaoLoginFailedError(f"{step}: status {response.status_code}")
    try:
        body = response.json()
    except ValueError:
        raise KakaoLoginFailedError(f"{step}: not json") from None
    if not isinstance(body, dict):
        raise KakaoLoginFailedError(f"{step}: not an object")
    return body
