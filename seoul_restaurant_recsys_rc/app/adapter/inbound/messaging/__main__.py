"""recommend-worker: `python -m app.adapter.inbound.messaging`."""

import asyncio
import os
import signal

from app.adapter.inbound.messaging.wiring import run_worker, worker_settings
from app.core.logging import configure_logging


async def _main() -> None:
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    # SIGTERM/SIGINT: 처리 중인 메시지를 마치고 확인(XACK)한 뒤 종료한다
    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stop.set)
    await run_worker(worker_settings(os.environ), stop)


def main() -> None:
    configure_logging("recommend-worker")
    asyncio.run(_main())


if __name__ == "__main__":
    main()
