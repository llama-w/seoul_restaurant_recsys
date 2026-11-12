import os

from fastapi import FastAPI
from redis import Redis

from app.adapter.inbound.web import health_router, rank_router
from app.adapter.inbound.web.errors import register_error_handlers
from app.adapter.inbound.web.request_id import request_id_middleware
from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.application.port_in.rank_candidates import RankCandidatesUseCase
from app.application.service.rank_candidates import RankCandidatesService
from app.core.config import Settings


def create_app(
    settings: Settings | None = None,
    service: RankCandidatesUseCase | None = None,
    redis_client: Redis | None = None,
) -> FastAPI:
    """의존성 조립만 담당한다. Redis 클라이언트는 프로세스당 1개(커넥션 풀)이고 지연 연결이다."""
    settings = settings or Settings.from_env(os.environ)
    redis_client = redis_client or Redis.from_url(
        settings.redis_url,
        decode_responses=False,
        socket_timeout=settings.redis_socket_timeout,
        socket_connect_timeout=settings.redis_socket_timeout,
    )
    app = FastAPI(title="Tastile recommend")
    app.state.redis = redis_client
    app.state.rank_service = service or RankCandidatesService(
        RedisVectorStore(redis_client)
    )

    app.middleware("http")(request_id_middleware)
    register_error_handlers(app)
    app.include_router(rank_router.router)
    app.include_router(health_router.router)
    return app


app = create_app()
