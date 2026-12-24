"""`auth.user-deleted` 발행 (계약: contracts/events/auth.user-deleted.json)."""

import json
from datetime import UTC

from redis.asyncio import Redis

from app.domain.user_deletion import UserDeleted

STREAM = "auth.user-deleted"
TIMEOUT_SECONDS = 2


def create_redis(url: str) -> Redis:
    """지연 연결이라 만들어도 Redis 가 없어도 된다."""
    return Redis.from_url(
        url, socket_timeout=TIMEOUT_SECONDS, socket_connect_timeout=TIMEOUT_SECONDS
    )


class RedisUserDeletedPublisher:
    def __init__(self, redis: Redis):
        self._redis = redis

    async def publish(self, event: UserDeleted) -> None:
        # MAXLEN 을 두지 않는다: 잘리면 다른 서비스의 삭제가 빠진다
        await self._redis.xadd(STREAM, {"payload": _to_json(event)})


def _to_json(event: UserDeleted) -> str:
    value = {
        "eventId": str(event.event_id),
        "occurredAt": event.occurred_at.astimezone(UTC)
        .isoformat()
        .replace("+00:00", "Z"),
        "userId": event.user_id,
    }
    if event.request_id:
        value["requestId"] = event.request_id
    return json.dumps(value)
