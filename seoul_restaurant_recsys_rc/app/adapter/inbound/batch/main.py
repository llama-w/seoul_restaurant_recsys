import os
import sys
from importlib.metadata import version

from app.adapter.inbound.batch.args import parse_train_args
from app.adapter.inbound.batch.config import resolve_db_url, resolve_redis_url

# BLAS 스레드 1 고정: numpy/implicit 을 import 하기 전에 설정해야 한다.
for _name in ("OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "OMP_NUM_THREADS"):
    os.environ.setdefault(_name, "1")

USAGE = "usage: python -m app.adapter.inbound.batch (train|evaluate) [options]"


def _libs() -> dict[str, str]:
    return {"implicit": version("implicit"), "numpy": version("numpy")}


def _train(argv: list[str]) -> int:
    params = parse_train_args(argv)  # 잘못된 값이면 SystemExit(2)

    from redis import Redis

    from app.adapter.outbound.cache.redis_store import RedisVectorStore
    from app.adapter.outbound.factorization.implicit_trainer import (
        ImplicitFactorTrainer,
    )
    from app.adapter.outbound.persistence.postgres import (
        InteractionTableMissingError,
        PgDeletedUsers,
        PgInteractionReader,
        PgModelRunRepository,
        SchemaNotMigratedError,
        require_tables,
    )
    from app.application.service.train_als import NoInteractionsError, TrainAlsService

    db_url = resolve_db_url(os.environ)
    service = TrainAlsService(
        reader=PgInteractionReader(db_url),
        trainer=ImplicitFactorTrainer(),
        runs=PgModelRunRepository(db_url),
        store=RedisVectorStore(Redis.from_url(resolve_redis_url(os.environ))),
        deleted=PgDeletedUsers(db_url),
        libs=_libs(),
    )
    try:
        require_tables(db_url)
        result = service.run(params)
    except (
        NoInteractionsError,
        InteractionTableMissingError,
        SchemaNotMigratedError,
    ) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(
        f"run_id={result.run_id} users={result.users} items={result.items} "
        f"pairs={result.pairs} train_seconds={result.seconds:.1f}"
    )
    return 0


def _evaluate(argv: list[str]) -> int:
    params = parse_train_args(argv, prog="evaluate")

    from app.adapter.inbound.batch.report import format_report
    from app.adapter.outbound.factorization.implicit_trainer import (
        ImplicitFactorTrainer,
    )
    from app.adapter.outbound.persistence.postgres import (
        InteractionTableMissingError,
        PgInteractionReader,
        PgModelRunRepository,
        SchemaNotMigratedError,
        require_tables,
    )
    from app.adapter.outbound.persistence.sim_reader import (
        PgPersonaReader,
        PgRestaurantCatalogReader,
        SimTablesMissingError,
    )
    from app.application.service.evaluate_als import (
        EvaluateAlsService,
        EvaluationInputError,
    )

    db_url = resolve_db_url(os.environ)
    service = EvaluateAlsService(
        reader=PgInteractionReader(db_url),
        personas=PgPersonaReader(db_url),
        catalog=PgRestaurantCatalogReader(db_url),
        trainer=ImplicitFactorTrainer(),
        runs=PgModelRunRepository(db_url),
        libs=_libs(),
    )
    try:
        require_tables(db_url)
        result = service.run(params)
    except (
        EvaluationInputError,
        InteractionTableMissingError,
        SchemaNotMigratedError,
        SimTablesMissingError,
    ) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(f"run_id={result.run_id}\n")
    print(format_report(result.metrics))
    return 0


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if not argv or argv[0] not in ("train", "evaluate"):
        print(USAGE, file=sys.stderr)
        return 2
    command, rest = argv[0], argv[1:]
    return _train(rest) if command == "train" else _evaluate(rest)
