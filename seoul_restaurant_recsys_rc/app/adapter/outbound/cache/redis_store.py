from collections.abc import Collection, Iterator, Sequence
from contextlib import contextmanager

import numpy as np
from redis import Redis
from redis.exceptions import ConnectionError as RedisConnectionError
from redis.exceptions import TimeoutError as RedisTimeoutError

from app.application.port_out.item_model_loader import ItemModel
from app.application.port_out.vector_reader import VectorStoreUnavailableError
from app.domain.vectors import decode_vector, encode_vector

CURRENT_KEY = "rc:model:current"
BATCH = 1000


def _users_key(run_id: int) -> str:
    return f"rc:model:{run_id}:users"


def _items_key(run_id: int) -> str:
    return f"rc:model:{run_id}:items"


@contextmanager
def _unavailable_on_connection_error() -> Iterator[None]:
    try:
        yield
    except (RedisConnectionError, RedisTimeoutError) as e:
        raise VectorStoreUnavailableError(str(e)) from e


class RedisVectorStore:
    """키 계약은 spec/features/recommend-als-training.md 의 Redis 절이 정본이다."""

    def __init__(self, client: Redis):
        self._r = client  # decode_responses=False

    def current_run_id(self) -> int | None:
        with _unavailable_on_connection_error():
            raw = self._r.get(CURRENT_KEY)
        return None if raw is None else int(raw)

    def user_vector(self, run_id: int, user_id: int) -> bytes | None:
        with _unavailable_on_connection_error():
            return self._r.hget(_users_key(run_id), str(user_id))

    def item_vectors(self, run_id: int, ids: Sequence[int]) -> list[bytes | None]:
        if not ids:
            return []
        with _unavailable_on_connection_error():
            return self._r.hmget(_items_key(run_id), [str(i) for i in ids])

    def load_items(self, run_id: int) -> ItemModel:
        """run 의 아이템 벡터 전체 (worker 가 run 별로 한 번 읽어 캐시한다)."""
        with _unavailable_on_connection_error():
            raw = self._r.hgetall(_items_key(run_id))
        ids = sorted(int(k) for k in raw)
        if not ids:
            return ItemModel([], np.zeros((0, 0), dtype=np.float32))
        vectors = np.stack([decode_vector(raw[str(i).encode()]) for i in ids])
        return ItemModel(ids, vectors)

    def write_user_vector(self, run_id: int, user_id: int, vector: np.ndarray) -> None:
        with _unavailable_on_connection_error():
            self._r.hset(_users_key(run_id), str(user_id), encode_vector(vector))

    def delete_users(self, run_id: int, user_ids: Collection[int]) -> None:
        if not user_ids:
            return
        with _unavailable_on_connection_error():
            self._r.hdel(_users_key(run_id), *(str(i) for i in user_ids))

    def _write_hash(self, key: str, ids: list[int], vectors: np.ndarray) -> None:
        for start in range(0, len(ids), BATCH):
            pipe = self._r.pipeline(transaction=False)
            for i in range(start, min(start + BATCH, len(ids))):
                pipe.hset(key, str(ids[i]), encode_vector(vectors[i]))
            pipe.execute()

    def write_version(
        self,
        run_id: int,
        user_ids: list[int],
        user_vectors: np.ndarray,
        restaurant_ids: list[int],
        restaurant_vectors: np.ndarray,
    ) -> None:
        self._write_hash(_users_key(run_id), user_ids, user_vectors)
        self._write_hash(_items_key(run_id), restaurant_ids, restaurant_vectors)

    def counts(self, run_id: int) -> tuple[int, int]:
        return self._r.hlen(_users_key(run_id)), self._r.hlen(_items_key(run_id))

    def switch_current(self, run_id: int) -> None:
        self._r.set(CURRENT_KEY, str(run_id))

    def list_versions(self) -> set[int]:
        versions = set()
        for key in self._r.scan_iter(match="rc:model:*:users", count=1000):
            versions.add(int(key.decode().split(":")[2]))
        return versions

    def delete_versions(self, run_ids: set[int]) -> None:
        for run_id in run_ids:
            self.delete_version(run_id)

    def delete_version(self, run_id: int) -> None:
        self._r.unlink(_users_key(run_id), _items_key(run_id))
