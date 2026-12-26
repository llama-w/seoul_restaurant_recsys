import asyncio
import logging
from collections.abc import Awaitable, Callable

logger = logging.getLogger(__name__)


async def run_relay(relay: Callable[[], Awaitable[int]], interval: float) -> None:
    """취소될 때까지 주기마다 릴레이를 돌린다. 실패는 WARN 로 남기고 다음 주기에 다시 한다."""
    while True:
        try:
            await relay()
        except Exception as error:  # noqa: BLE001 - DB·Redis 가 돌아올 때까지 계속한다
            logger.warning(
                "user deletion relay failed",
                extra={"reason": f"{type(error).__name__}: {error}"},
            )
        await asyncio.sleep(interval)
