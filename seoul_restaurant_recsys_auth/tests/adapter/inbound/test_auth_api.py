import pytest
from fastapi.testclient import TestClient

from app.adapter.inbound.web.dependencies import (
    get_login_use_case,
    get_readiness_probe,
    get_refresh_use_case,
    get_signup_use_case,
)
from app.application.errors import (
    EmailTakenError,
    InvalidCredentialsError,
    InvalidRefreshTokenError,
)
from app.application.port_in.auth import SignupResult, TokenPair
from app.core.config import Settings
from app.domain.errors import InvalidEmailError, InvalidPasswordError
from app.main import create_app

PAIR = TokenPair(access_token="access", refresh_token="refresh", expires_in=900)


class Stub:
    """execute의 결과 또는 예외를 정해 두는 유스케이스 대역."""

    def __init__(self, result=None, error=None):
        self.result = result
        self.error = error
        self.calls = []

    async def execute(self, *args):
        self.calls.append(args)
        if self.error:
            raise self.error
        return self.result


def make_client(signup=None, login=None, refresh=None, ready=True) -> TestClient:
    app = create_app(Settings())
    app.dependency_overrides[get_signup_use_case] = lambda: (
        signup or Stub(SignupResult(1, "user@example.com"))
    )
    app.dependency_overrides[get_login_use_case] = lambda: login or Stub(PAIR)
    app.dependency_overrides[get_refresh_use_case] = lambda: refresh or Stub(PAIR)

    async def probe() -> bool:
        return ready

    app.dependency_overrides[get_readiness_probe] = lambda: probe
    return TestClient(app, raise_server_exceptions=False)


def test_signup_returns_201_with_id_and_email():
    signup = Stub(SignupResult(7, "user@example.com"))

    response = make_client(signup=signup).post(
        "/api/v1/auth/signup",
        json={"email": "User@Example.com", "password": "password123"},
    )

    assert response.status_code == 201
    assert response.json() == {"id": 7, "email": "user@example.com"}
    assert signup.calls == [("User@Example.com", "password123")]


def test_login_and_refresh_return_token_pair_in_camel_case():
    client = make_client()

    for path, body in [
        ("/api/v1/auth/login", {"email": "a@b.co", "password": "password123"}),
        ("/api/v1/auth/refresh", {"refreshToken": "refresh"}),
    ]:
        response = client.post(path, json=body)
        assert response.status_code == 200
        assert response.json() == {
            "accessToken": "access",
            "refreshToken": "refresh",
            "tokenType": "Bearer",
            "expiresIn": 900,
        }


@pytest.mark.parametrize(
    ("error", "status", "code"),
    [
        (InvalidEmailError("x"), 400, "AUTH_INVALID_EMAIL"),
        (InvalidPasswordError("x"), 400, "AUTH_INVALID_PASSWORD"),
        (EmailTakenError("x"), 409, "AUTH_EMAIL_TAKEN"),
    ],
)
def test_signup_errors_are_mapped(error, status, code):
    response = make_client(signup=Stub(error=error)).post(
        "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
    )

    assert response.status_code == status
    assert response.json()["code"] == code
    assert set(response.json()) == {"code", "message", "requestId"}


def test_invalid_credentials_and_refresh_token_return_401():
    login = make_client(login=Stub(error=InvalidCredentialsError()))
    refresh = make_client(refresh=Stub(error=InvalidRefreshTokenError()))

    r1 = login.post("/api/v1/auth/login", json={"email": "a@b.co", "password": "x"})
    r2 = refresh.post("/api/v1/auth/refresh", json={"refreshToken": "x"})

    assert (r1.status_code, r1.json()["code"]) == (401, "AUTH_INVALID_CREDENTIALS")
    assert (r2.status_code, r2.json()["code"]) == (401, "AUTH_INVALID_REFRESH_TOKEN")


@pytest.mark.parametrize(
    ("path", "kwargs"),
    [
        ("/api/v1/auth/signup", {"json": {"email": "a@b.co"}}),
        ("/api/v1/auth/signup", {"json": {"email": 1, "password": "password123"}}),
        ("/api/v1/auth/login", {"json": {}}),
        ("/api/v1/auth/refresh", {"json": {"refresh_token": "wrong-field"}}),
        (
            "/api/v1/auth/login",
            {"content": "not json", "headers": {"content-type": "application/json"}},
        ),
    ],
)
def test_malformed_request_bodies_return_400(path, kwargs):
    response = make_client().post(path, **kwargs)

    assert response.status_code == 400
    assert response.json()["code"] == "AUTH_INVALID_REQUEST"
    assert response.json()["requestId"]


def test_request_id_is_echoed_in_header_and_error_body():
    response = make_client(signup=Stub(error=EmailTakenError("x"))).post(
        "/api/v1/auth/signup",
        json={"email": "a@b.co", "password": "password123"},
        headers={"X-Request-Id": "req-123"},
    )

    assert response.headers["X-Request-Id"] == "req-123"
    assert response.json()["requestId"] == "req-123"


def test_request_id_is_generated_when_missing():
    response = make_client(signup=Stub(error=EmailTakenError("x"))).post(
        "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
    )

    assert response.headers["X-Request-Id"]
    assert response.json()["requestId"] == response.headers["X-Request-Id"]


def test_health_live_is_always_ok_and_ready_depends_on_database():
    assert make_client(ready=False).get("/health/live").status_code == 200
    assert make_client(ready=True).get("/health/ready").status_code == 200
    assert make_client(ready=False).get("/health/ready").status_code == 503


def test_unexpected_errors_return_500_without_leaking_details():
    client = make_client(signup=Stub(error=RuntimeError("secret db password leaked")))

    response = client.post(
        "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
    )

    assert response.status_code == 500
    body = response.json()
    assert body["code"] == "AUTH_INTERNAL_ERROR"
    assert "secret" not in response.text
    assert "Traceback" not in response.text
    assert body["requestId"] == response.headers["X-Request-Id"]


def test_unknown_path_and_wrong_method_use_the_common_error_format():
    client = make_client()

    not_found = client.get("/api/v1/nothing")
    wrong_method = client.get("/api/v1/auth/login")

    assert (not_found.status_code, not_found.json()["code"]) == (404, "AUTH_NOT_FOUND")
    assert (wrong_method.status_code, wrong_method.json()["code"]) == (
        405,
        "AUTH_METHOD_NOT_ALLOWED",
    )
    assert not_found.json()["requestId"] == not_found.headers["X-Request-Id"]
