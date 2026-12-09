import json
import logging

import pytest

from app.core.logging import JsonFormatter
from tests.adapter.test_web_rank import URL, FakeRedis, FakeService, client


@pytest.fixture
def json_logs(caplog):
    caplog.set_level(logging.DEBUG)
    caplog.handler.setFormatter(JsonFormatter("recommend"))

    def lines() -> list[dict]:
        return [json.loads(line) for line in caplog.text.splitlines() if line]

    return lines


def completed(lines):
    return [x for x in lines if x["message"] == "request completed"]


def test_rank_request_completed_log_with_user_id(json_logs):
    client().post(
        URL + "?debug=1",
        json={"candidateIds": [1, 2]},
        headers={"X-User-Id": "1000000", "X-Request-Id": "r-2"},
    )

    [line] = completed(json_logs())
    assert line["level"] == "INFO"
    assert line["service"] == "recommend"
    assert line["requestId"] == "r-2"
    assert line["method"] == "POST"
    assert line["path"] == "/internal/v1/rank"
    assert line["status"] == 200
    assert isinstance(line["durationMs"], float)
    assert line["userId"] == "1000000"


def test_unexpected_error_is_error_completion_plus_one_error_line(json_logs):
    client(FakeService(error=RuntimeError("bug"))).post(
        URL,
        json={"candidateIds": [1]},
        headers={"X-User-Id": "7", "X-Request-Id": "r-500"},
    )

    lines = json_logs()
    [line] = completed(lines)
    assert (line["level"], line["status"]) == ("ERROR", 500)
    errors = [x for x in lines if "error" in x and x.get("requestId") == "r-500"]
    assert len(errors) == 1
    assert "RuntimeError: bug" in errors[0]["error"]


def test_health_2xx_is_silent_but_503_is_logged(json_logs):
    client().get("/health/live")
    client().get("/health/ready")
    client(redis=FakeRedis(ok=False)).get("/health/ready")

    assert [(x["path"], x["status"]) for x in completed(json_logs())] == [
        ("/health/ready", 503)
    ]
