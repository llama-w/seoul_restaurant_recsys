import argparse
import sys
from collections import Counter
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime

import psycopg

from seed_restaurants.db import connection_url
from sim_users import loader, source
from sim_users.events import Interaction, RestaurantRef, generate_interactions
from sim_users.generator import DEFAULT_START_ID, Persona, generate_personas

DEFAULT_USERS = 10000
DEFAULT_SEED = 42
DEFAULT_MEAN_EVENTS = 30
DEFAULT_DAYS = 180

_LOAD_FLAGS = ("users", "seed", "start_id", "mean_events", "days", "end")


class NoRestaurantsError(RuntimeError):
    """place에 쓸 수 있는 활성 음식점이 없을 때."""


@dataclass(frozen=True)
class Args:
    users: int
    seed: int
    start_id: int
    mean_events: int
    days: int
    end: datetime | None
    purge: bool


@dataclass(frozen=True)
class LoadResult:
    personas: int
    active_restaurants: int
    skipped_restaurants: int
    event_counts: Counter
    deleted_events: int


def _positive_int(text: str) -> int:
    try:
        value = int(text)
    except ValueError as e:
        raise argparse.ArgumentTypeError(f"정수가 필요합니다: {text}") from e
    if value < 1:
        raise argparse.ArgumentTypeError(f"1 이상이어야 합니다: {text}")
    return value


def _iso_datetime(text: str) -> datetime:
    try:
        value = datetime.fromisoformat(text)
    except ValueError as e:
        raise argparse.ArgumentTypeError(f"ISO 날짜/시각이 필요합니다: {text}") from e
    return value if value.tzinfo else value.replace(tzinfo=UTC)


def parse_args(argv: list[str] | None = None) -> Args:
    parser = argparse.ArgumentParser(
        description="합성 페르소나/이벤트를 rc DB에 적재하거나 --purge로 정리한다."
    )
    parser.add_argument("--users", type=_positive_int)
    parser.add_argument("--seed", type=int)
    parser.add_argument("--start-id", type=int)
    parser.add_argument("--mean-events", type=_positive_int)
    parser.add_argument("--days", type=_positive_int)
    parser.add_argument("--end", type=_iso_datetime)
    parser.add_argument("--purge", action="store_true")
    ns = parser.parse_args(argv)

    given = [f for f in _LOAD_FLAGS if getattr(ns, f) is not None]
    if ns.purge:
        if given:
            parser.error("--purge는 적재 인자와 함께 쓸 수 없습니다.")
    elif ns.end is None:
        parser.error("--end가 필요합니다 (재현성을 위해 기본값 없음).")
    return Args(
        users=ns.users or DEFAULT_USERS,
        seed=DEFAULT_SEED if ns.seed is None else ns.seed,
        start_id=DEFAULT_START_ID if ns.start_id is None else ns.start_id,
        mean_events=ns.mean_events or DEFAULT_MEAN_EVENTS,
        days=ns.days or DEFAULT_DAYS,
        end=ns.end,
        purge=ns.purge,
    )


@dataclass(frozen=True)
class PurgeArgs:
    yes: bool


def parse_purge_args(argv: list[str]) -> PurgeArgs:
    parser = argparse.ArgumentParser(
        prog="python -m sim_users purge",
        description=(
            "rc의 가짜 기록(user_id 100만 이상 interaction)과 sim 스키마를 지운다. "
            "--yes가 없으면 지울 개수만 보여 준다."
        ),
    )
    parser.add_argument("--yes", action="store_true", help="실제로 지운다")
    return PurgeArgs(yes=parser.parse_args(argv).yes)


def describe(counts: loader.SyntheticCounts) -> str:
    sim = (
        "sim 스키마 없음"
        if counts.personas is None
        else f"sim 스키마(페르소나 {counts.personas}명)"
    )
    return (
        f"user_id >= {loader.SYNTHETIC_MIN_USER_ID}: 리뷰 {counts.reviews}건, "
        f"클릭·방문 {counts.others}건, {sim}"
    )


def run_purge_command(
    args: PurgeArgs,
    *,
    rc_url: str,
    connect: Callable[[str], psycopg.Connection] = psycopg.connect,
) -> None:
    with connect(rc_url) as rc:
        if not args.yes:
            print(f"지울 대상: {describe(loader.count_synthetic(rc))}")
            print("아무것도 지우지 않았습니다. 지우려면 --yes 를 붙이세요.")
            return
        print(f"지움: {describe(loader.purge_synthetic(rc))}")


def build_dataset(
    refs: list[RestaurantRef],
    *,
    users: int,
    seed: int,
    start_id: int,
    mean_events: int,
    days: int,
    end: datetime,
) -> tuple[list[Persona], list[Interaction]]:
    personas = generate_personas(
        users, seed, start_id, anchors=[(r.lng, r.lat) for r in refs]
    )
    # 두 생성기가 같은 난수열을 공유하지 않도록 이벤트 시드를 분리한다
    interactions = generate_interactions(
        personas, refs, seed + 1, mean_events=mean_events, end=end, days=days
    )
    return personas, interactions


def run_load(
    args: Args,
    *,
    place_url: str,
    rc_url: str,
    connect: Callable[[str], psycopg.Connection] = psycopg.connect,
) -> LoadResult:
    with connect(place_url) as place:
        refs, skipped = source.fetch_active_restaurants(place)
    if not refs:
        raise NoRestaurantsError(
            "사용 가능한 활성 음식점이 없습니다. 먼저 place에 음식점을 적재하세요 (아무것도 쓰지 않았습니다)."
        )
    personas, interactions = build_dataset(
        refs,
        users=args.users,
        seed=args.seed,
        start_id=args.start_id,
        mean_events=args.mean_events,
        days=args.days,
        end=args.end,
    )
    with connect(rc_url) as rc:
        deleted = loader.load_synthetic(rc, personas, interactions, refs)
    return LoadResult(
        personas=len(personas),
        active_restaurants=len(refs) + skipped,
        skipped_restaurants=skipped,
        event_counts=Counter(i.event_type for i in interactions),
        deleted_events=deleted,
    )


def run_purge(
    *,
    rc_url: str,
    connect: Callable[[str], psycopg.Connection] = psycopg.connect,
) -> tuple[int, int] | None:
    with connect(rc_url) as rc:
        return loader.purge(rc)


def main(argv: list[str] | None = None, *, rc_url: str | None = None) -> None:
    argv = sys.argv[1:] if argv is None else argv
    rc_url = rc_url or connection_url("RC_DB_URL", "rc")
    if argv[:1] == ["purge"]:
        run_purge_command(parse_purge_args(argv[1:]), rc_url=rc_url)
        return
    args = parse_args(argv)
    if args.purge:
        result = run_purge(rc_url=rc_url)
        if result is None:
            print("정리할 합성 데이터 없음")
        else:
            events, personas = result
            print(
                f"정리 완료: 이벤트 {events}건, 페르소나 {personas}건 삭제, sim 스키마 제거"
            )
        return
    try:
        result = run_load(args, place_url=connection_url(), rc_url=rc_url)
    except (
        NoRestaurantsError,
        loader.IdConflictError,
        loader.InteractionTableMissingError,
    ) as e:
        raise SystemExit(str(e)) from e
    counts = result.event_counts
    print(
        f"페르소나 {result.personas}건, 활성 음식점 {result.active_restaurants}건 "
        f"(업종 불명 건너뜀 {result.skipped_restaurants}), "
        f"이벤트 CLICK {counts['CLICK']} / VISIT {counts['VISIT']} / REVIEW {counts['REVIEW']}, "
        f"교체로 지운 이벤트 {result.deleted_events}건"
    )


if __name__ == "__main__":
    main()
