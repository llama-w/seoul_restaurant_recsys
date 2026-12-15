import json
import logging
import re

import pytest

from app.core.logging import REQUEST_ID, JsonFormatter

ISO_Z = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$")


def record(level=logging.INFO, msg="hello %s", args=("world",), exc_info=None, **extra):
    r = logging.LogRecord("app.test", level, __file__, 1, msg, args, exc_info)
    for key, value in extra.items():
        setattr(r, key, value)
    return r


def fmt(r) -> str:
    return JsonFormatter("auth").format(r)


def test_info_record_with_request_id_is_one_json_line_with_common_fields():
    token = REQUEST_ID.set("r-1")
    try:
        line = fmt(record())
    finally:
        REQUEST_ID.reset(token)

    assert "\n" not in line
    assert (
        '"level":"INFO"' in line
    )  # 공백 없는 compact JSON (place·gateway 와 같은 모양, grep 하기 쉽게)
    out = json.loads(line)
    assert ISO_Z.match(out["timestamp"])
    assert out["level"] == "INFO"
    assert out["service"] == "auth"
    assert out["requestId"] == "r-1"
    assert out["message"] == "hello world"
    assert out["logger"] == "app.test"


def test_request_id_key_is_omitted_without_context():
    assert "requestId" not in json.loads(fmt(record()))


def test_explicit_request_id_extra_wins_over_context():
    token = REQUEST_ID.set("ctx")
    try:
        out = json.loads(fmt(record(requestId="explicit")))
    finally:
        REQUEST_ID.reset(token)
    assert out["requestId"] == "explicit"


@pytest.mark.parametrize(
    ("level", "name"),
    [
        (logging.DEBUG, "DEBUG"),
        (logging.WARNING, "WARN"),
        (logging.ERROR, "ERROR"),
        (logging.CRITICAL, "ERROR"),
    ],
)
def test_level_names(level, name):
    assert json.loads(fmt(record(level=level)))["level"] == name


def test_exception_goes_to_error_field_on_one_line():
    try:
        raise ValueError("boom")
    except ValueError:
        import sys

        line = fmt(record(level=logging.ERROR, exc_info=sys.exc_info()))

    assert "\n" not in line
    out = json.loads(line)
    assert "ValueError: boom" in out["error"]
    assert "Traceback" in out["error"]


def test_extra_fields_become_top_level_keys():
    out = json.loads(fmt(record(durationMs=12.3, status=200)))

    assert out["durationMs"] == 12.3
    assert out["status"] == 200


def test_uvicorn_log_config_file_matches_log_config():
    """Dockerfile 의 `uvicorn --log-config logging.json` 파일이 코드 설정과 같다."""
    from pathlib import Path

    from app.core.logging import log_config

    path = Path(__file__).resolve().parents[2] / "logging.json"
    assert json.loads(path.read_text()) == log_config("auth")


def test_http_client_loggers_are_warning_so_request_urls_are_not_logged():
    """httpx 는 INFO 로 요청 URL 을 남긴다 (카카오 호출). 운영 로그에서는 경고 이상만."""
    from app.core.logging import log_config

    loggers = log_config("auth", "DEBUG")["loggers"]

    assert loggers["httpx"]["level"] == "WARNING"
    assert loggers["httpcore"]["level"] == "WARNING"
