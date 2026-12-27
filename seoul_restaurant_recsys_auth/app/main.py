import asyncio
from contextlib import asynccontextmanager, suppress

from fastapi import FastAPI

from app.adapter.inbound.scheduler.user_deletion_relay import run_relay
from app.adapter.inbound.web import auth_router, health_router, internal_router
from app.adapter.inbound.web.errors import register_error_handlers
from app.adapter.inbound.web.request_id import request_id_middleware
from app.adapter.outbound.apple.http_apple_client import HttpAppleClient
from app.adapter.outbound.kakao.http_kakao_client import HttpKakaoClient
from app.adapter.outbound.messaging.user_deleted_publisher import (
    RedisUserDeletedPublisher,
    create_redis,
)
from app.adapter.outbound.persistence.session import (
    create_engine,
    create_session_factory,
)
from app.adapter.outbound.persistence.user_deletion_outbox_repository import (
    SqlUserDeletionOutboxRepository,
)
from app.adapter.outbound.security.argon2_hasher import Argon2PasswordHasher
from app.application.service.relay_user_deletions import RelayUserDeletionsService
from app.core.config import Settings


def create_app(settings: Settings | None = None) -> FastAPI:
    """의존성 조립만 담당한다. 엔진은 지연 연결이라 만들어도 DB가 없어도 된다."""
    settings = settings or Settings()
    engine = create_engine(settings.database_url)

    session_factory = create_session_factory(engine)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        redis = create_redis(settings.redis_url)
        publisher = RedisUserDeletedPublisher(redis)

        async def relay() -> int:
            async with session_factory.begin() as session:
                return await RelayUserDeletionsService(
                    SqlUserDeletionOutboxRepository(session), publisher
                ).execute()

        task = asyncio.create_task(
            run_relay(relay, settings.user_deletion_relay_interval_seconds)
        )
        yield
        task.cancel()
        with suppress(asyncio.CancelledError):
            await task
        await redis.aclose()
        await engine.dispose()

    app = FastAPI(title="Tastile auth", lifespan=lifespan)
    app.state.settings = settings
    app.state.engine = engine
    app.state.session_factory = session_factory
    app.state.hasher = Argon2PasswordHasher()
    app.state.token_issuer = None
    app.state.kakao_client = HttpKakaoClient(settings)
    app.state.apple_client = HttpAppleClient(settings)

    app.middleware("http")(request_id_middleware)
    register_error_handlers(app)
    app.include_router(auth_router.router)
    app.include_router(health_router.router)
    app.include_router(internal_router.router)
    return app


app = create_app()
