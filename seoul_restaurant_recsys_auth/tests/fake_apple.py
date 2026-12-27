"""가짜 Apple 서버 (실제 Apple 을 부르지 않는다). 테스트용 키 쌍으로 identityToken 을 만든다."""

import hashlib
import time

import jwt
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from fastapi import FastAPI, Form
from fastapi.responses import JSONResponse, Response
from jwt.algorithms import RSAAlgorithm

from app.core.config import Settings

ISSUER = "https://appleid.apple.com"
BUNDLE_ID = "com.llamaw.tastile"
TEAM_ID = "TEAM123456"
KEY_ID = "KEY1234567"
NONCE = "raw-nonce-value-0123456789"
REFRESH_TOKEN = "apple-refresh-token-raw"

_RSA_KEYS = {
    name: rsa.generate_private_key(public_exponent=65537, key_size=2048)
    for name in ("first", "second")
}
_EC_KEY = ec.generate_private_key(ec.SECP256R1())
PRIVATE_KEY = _EC_KEY.private_bytes(
    serialization.Encoding.PEM,
    serialization.PrivateFormat.PKCS8,
    serialization.NoEncryption(),
).decode()
PRIVATE_KEY_ONE_LINE = PRIVATE_KEY.replace("\n", "\\n")
CLIENT_PUBLIC_KEY = _EC_KEY.public_key()


def apple_settings(**overrides) -> Settings:
    values = {
        "apple_team_id": TEAM_ID,
        "apple_key_id": KEY_ID,
        "apple_private_key": PRIVATE_KEY_ONE_LINE,
        "apple_base_url": "http://apple.fake",
    }
    values.update(overrides)
    return Settings(**values)


def identity_token(
    sub: str = "apple-sub-1", *, kid: str = "first", signer: str | None = None, **claims
) -> str:
    now = int(time.time())
    payload = {
        "iss": ISSUER,
        "aud": BUNDLE_ID,
        "sub": sub,
        "iat": now,
        "exp": now + 600,
        "nonce": hashlib.sha256(NONCE.encode()).hexdigest(),
    }
    payload.update(claims)
    return jwt.encode(
        payload,
        _RSA_KEYS[signer or kid],
        algorithm="RS256",
        headers={"kid": kid},
    )


def public_jwk(name: str) -> dict:
    jwk = RSAAlgorithm.to_jwk(_RSA_KEYS[name].public_key(), as_dict=True)
    return {**jwk, "kid": name, "alg": "RS256", "use": "sig"}


class FakeApple:
    def __init__(self):
        self.app = FastAPI()
        self.published = ["first"]
        self.key_requests = 0
        self.calls: list[str] = []
        self.token_requests: list[dict] = []
        self.revoke_requests: list[dict] = []
        self.token_response: tuple[int, object] = (
            200,
            {"access_token": "a", "refresh_token": REFRESH_TOKEN},
        )
        self.revoke_response: tuple[int, object] = (200, b"")

        @self.app.get("/auth/keys")
        async def keys():
            self.key_requests += 1
            return {"keys": [public_jwk(name) for name in self.published]}

        @self.app.post("/auth/token")
        async def token(
            grant_type: str = Form(),
            client_id: str = Form(),
            client_secret: str = Form(),
            code: str = Form(),
        ):
            self.calls.append("exchange")
            self.token_requests.append(
                {
                    "grant_type": grant_type,
                    "client_id": client_id,
                    "client_secret": client_secret,
                    "code": code,
                }
            )
            return respond(*self.token_response)

        @self.app.post("/auth/revoke")
        async def revoke(
            client_id: str = Form(),
            client_secret: str = Form(),
            token: str = Form(),
            token_type_hint: str = Form(),
        ):
            self.calls.append("revoke")
            self.revoke_requests.append(
                {
                    "client_id": client_id,
                    "client_secret": client_secret,
                    "token": token,
                    "token_type_hint": token_type_hint,
                }
            )
            return respond(*self.revoke_response)


def respond(status: int, body: object) -> Response:
    """bytes 는 JSON 이 아닌 본문 그대로 보낸다."""
    if isinstance(body, bytes):
        return Response(body, status_code=status)
    return JSONResponse(body, status_code=status)
