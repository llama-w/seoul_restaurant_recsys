"""JSON 한 줄 로그 (spec/convention/api.md 로그 절, spec/features/infra-json-logging.md).

- 공통 필드: timestamp(UTC, 밀리초, Z), level(DEBUG/INFO/WARN/ERROR), service, requestId(있을 때만), message, logger
- 예외는 error 필드(같은 줄), extra 로 넘긴 값은 평탄한 최상위 키
- requestId 는 extra 의 requestId, 없으면 요청 미들웨어가 설정한 contextvar 에서 읽는다
"""

import json
import logging
import sys
import time
from contextvars import ContextVar
from datetime import UTC, datetime

REQUEST_ID: ContextVar[str | None] = ContextVar("request_id", default=None)

_LEVELS = {"WARNING": "WARN", "CRITICAL": "ERROR"}
# LogRecord 가 원래 가진 속성: extra 가 아닌 것은 출력하지 않는다
_RESERVED = set(vars(logging.LogRecord("", 0, "", 0, "", None, None))) | {
    "message",
    "asctime",
    "taskName",
    "color_message",  # uvicorn 이 붙이는 색 입힌 메시지
}


class JsonFormatter(logging.Formatter):
    def __init__(self, service: str):
        super().__init__()
        self.service = service

    def format(self, record: logging.LogRecord) -> str:
        out: dict = {
            "timestamp": datetime.fromtimestamp(record.created, UTC)
            .isoformat(timespec="milliseconds")
            .replace("+00:00", "Z"),
            "level": _LEVELS.get(record.levelname, record.levelname),
            "service": self.service,
        }
        request_id = getattr(record, "requestId", None) or REQUEST_ID.get()
        if request_id:
            out["requestId"] = request_id
        out["message"] = record.getMessage()
        out["logger"] = record.name
        for key, value in vars(record).items():
            if key not in _RESERVED and key not in out and not key.startswith("_"):
                out[key] = value
        if record.exc_info:
            out["error"] = self.formatException(record.exc_info)
        elif record.exc_text:
            out["error"] = record.exc_text
        # json.dumps 는 문자열 안의 줄바꿈을 \n 으로 이스케이프하므로 항상 한 줄
        return json.dumps(out, ensure_ascii=False, default=str, separators=(",", ":"))


def log_config(service: str, level: str = "INFO") -> dict:
    """logging.config.dictConfig 형식. 루트와 uvicorn 로거가 같은 stdout JSON 핸들러를 쓴다."""
    return {
        "version": 1,
        "disable_existing_loggers": False,
        "formatters": {
            "json": {"()": "app.core.logging.JsonFormatter", "service": service}
        },
        "handlers": {
            "stdout": {
                "class": "logging.StreamHandler",
                "formatter": "json",
                "stream": "ext://sys.stdout",
            }
        },
        "root": {"level": level, "handlers": ["stdout"]},
        "loggers": {
            **{
                name: {"level": level, "handlers": [], "propagate": True}
                for name in ("uvicorn", "uvicorn.error", "uvicorn.access")
            },
            # httpx 는 INFO 로 요청 URL 을 남긴다: 외부 호출 주소가 로그에 쌓이지 않게 경고 이상만
            **{
                name: {"level": "WARNING", "handlers": [], "propagate": True}
                for name in ("httpx", "httpcore")
            },
        },
    }


def configure_logging(service: str, level: str = "INFO") -> None:
    import logging.config

    logging.config.dictConfig(log_config(service, level))


_request_logger = logging.getLogger("request")
_SILENT_PREFIXES = ("/health/", "/actuator/")


def log_request_completed(
    method: str,
    path: str,
    status: int,
    started: float,
    user_id: str | None = None,
) -> None:
    """요청 완료 로그. 헬스체크·Actuator 의 2xx 는 남기지 않는다 (요청 수·p95 왜곡 방지)."""
    if 200 <= status < 300 and path.startswith(_SILENT_PREFIXES):
        return
    extra = {
        "method": method,
        "path": path,
        "status": status,
        "durationMs": round((time.perf_counter() - started) * 1000, 1),
    }
    if user_id:
        extra["userId"] = user_id
    _request_logger.log(
        logging.ERROR if status >= 500 else logging.INFO,
        "request completed",
        extra=extra,
    )


if (
    __name__ == "__main__"
):  # python -m app.core.logging <service> → uvicorn --log-config 용 JSON
    print(json.dumps(log_config(sys.argv[1]), indent=2))
