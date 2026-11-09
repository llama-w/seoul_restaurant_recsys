import numpy as np
from redis import Redis

from app.domain.vectors import encode_vector

CURRENT_KEY = "rc:model:current"
BATCH = 1000


def _users_key(run_id: int) -> str:
    return f"rc:model:{run_id}:users"


def _items_key(run_id: int) -> str:
    return f"rc:model:{run_id}:items"


class RedisVectorStore:
    """키 계약은 spec/features/recommend-als-training.md 의 Redis 절이 정본이다."""

    def __init__(self, client: Redis):
        self._r = client  # decode_responses=False

    def current_run_id(self) -> int | None:
        raw = self._r.get(CURRENT_KEY)
        return None if raw is None else int(raw)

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
