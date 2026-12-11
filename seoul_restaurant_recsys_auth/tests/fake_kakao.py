"""가짜 카카오 서버 (실제 카카오를 부르지 않는다). 받은 요청을 기록하고 응답을 바꿀 수 있다."""

from fastapi import FastAPI, Form, Request
from fastapi.responses import JSONResponse, Response

ACCESS_TOKEN = "kakao-access-token-raw"


class FakeKakao:
    def __init__(self):
        self.app = FastAPI()
        self.token_requests: list[dict] = []
        self.me_requests: list[str | None] = []
        self.token_response: tuple[int, object] = (
            200,
            {"access_token": ACCESS_TOKEN, "token_type": "bearer", "expires_in": 21599},
        )
        self.me_response: tuple[int, object] = (
            200,
            {
                "id": 4242,
                "connected_at": "2026-12-11T00:00:00Z",
                "properties": {"nickname": "닉네임비밀"},
                "kakao_account": {"email": "secret.person@kakao.test"},
            },
        )

        @self.app.post("/oauth/token")
        async def token(
            grant_type: str = Form(),
            client_id: str = Form(),
            redirect_uri: str = Form(),
            code: str = Form(),
            client_secret: str = Form(),
        ):
            self.token_requests.append(
                {
                    "grant_type": grant_type,
                    "client_id": client_id,
                    "redirect_uri": redirect_uri,
                    "code": code,
                    "client_secret": client_secret,
                }
            )
            return respond(*self.token_response)

        @self.app.get("/v2/user/me")
        async def me(request: Request):
            self.me_requests.append(request.headers.get("authorization"))
            return respond(*self.me_response)


def respond(status: int, body: object) -> Response:
    """bytes 는 JSON 이 아닌 본문 그대로 보낸다."""
    if isinstance(body, bytes):
        return Response(body, status_code=status, media_type="text/html")
    return JSONResponse(body, status_code=status)
