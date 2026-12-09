import json
import logging

import pytest

from app.application.errors import InvalidCredentialsError
from app.core.logging import JsonFormatter
from tests.adapter.inbound.test_auth_api import Stub, make_client


@pytest.fixture
def json_logs(caplog):
    """앱 로그를 서비스 포매터로 포맷해 줄 단위 JSON 으로 돌려준다."""
    caplog.set_level(logging.DEBUG)
    caplog.handler.setFormatter(JsonFormatter("auth"))

    def lines() -> list[dict]:
        return [json.loads(line) for line in caplog.text.splitlines() if line]

    return lines


def completed(lines):
    return [line for line in lines if line["message"] == "request completed"]


def test_request_completed_log_has_request_fields(json_logs):
    make_client().post(
        "/api/v1/auth/login?next=/secret",
        json={"email": "a@b.co", "password": "password123"},
        headers={"X-Request-Id": "r-2"},
    )

    [line] = completed(json_logs())
    assert line["level"] == "INFO"
    assert line["requestId"] == "r-2"
    assert line["method"] == "POST"
    assert line["path"] == "/api/v1/auth/login"
    assert line["status"] == 200
    assert isinstance(line["durationMs"], float)
    assert line["service"] == "auth"


def test_user_id_header_is_logged_as_string(json_logs):
    make_client().get(
        "/health/live", headers={"X-User-Id": "1000000"}
    )  # 2xx 헬스: 로그 없음
    make_client().get("/nope", headers={"X-User-Id": "1000000"})

    [line] = completed(json_logs())
    assert line["userId"] == "1000000"
    assert line["status"] == 404


def test_unexpected_error_logs_error_level_completion_and_one_error_line(json_logs):
    client = make_client(login=Stub(error=RuntimeError("db exploded")))

    client.post(
        "/api/v1/auth/login",
        json={"email": "a@b.co", "password": "password123"},
        headers={"X-Request-Id": "r-500"},
    )

    lines = json_logs()
    [line] = completed(lines)
    assert line["level"] == "ERROR"
    assert line["status"] == 500
    errors = [x for x in lines if "error" in x and x["requestId"] == "r-500"]
    assert len(errors) == 1
    assert "RuntimeError: db exploded" in errors[0]["error"]


def test_health_2xx_is_not_logged_but_non_2xx_is(json_logs):
    make_client().get("/health/live")
    make_client().get("/health/ready")
    make_client(ready=False).get("/health/ready")

    lines = completed(json_logs())
    assert [(x["path"], x["status"]) for x in lines] == [("/health/ready", 503)]


def test_no_email_or_password_in_any_log_line(caplog, json_logs):
    email, password = "Secret.Person@Example.com", "hunter2-password"
    client = make_client(login=Stub(error=InvalidCredentialsError()))

    client.post("/api/v1/auth/signup", json={"email": email, "password": password})
    client.post("/api/v1/auth/login", json={"email": email, "password": password})
    make_client().post(
        "/api/v1/auth/login", json={"email": email, "password": password}
    )

    text = caplog.text.lower()
    assert json_logs()  # 로그는 남았다
    assert email.lower() not in text
    assert password not in text
