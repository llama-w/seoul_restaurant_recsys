import numpy as np

from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.domain.vectors import decode_vector, versions_to_delete


def vecs(n, factors, seed):
    return np.random.default_rng(seed).random((n, factors), dtype=np.float32)


def write(store, run_id, users, items, factors=4):
    uv, iv = vecs(len(users), factors, run_id), vecs(len(items), factors, run_id + 100)
    store.write_version(run_id, users, uv, items, iv)
    return uv, iv


def keys(r):
    return {k.decode() for k in r.keys("rc:model:*")}


def test_versions_switch_cleanup_and_raw_read(raw_redis):
    store = RedisVectorStore(raw_redis)
    assert store.current_run_id() is None
    users, items = [101, 205, 999], [7, 8]

    write(store, 1, users, items)
    assert store.counts(1) == (3, 2)
    assert raw_redis.get("rc:model:current") is None  # 전환 전
    store.switch_current(1)
    assert raw_redis.get("rc:model:current") == b"1"

    write(store, 2, users, items)
    store.switch_current(2)
    assert store.current_run_id() == 2

    uv3, iv3 = write(store, 3, users, items)
    previous = store.current_run_id()
    store.switch_current(3)
    assert raw_redis.get("rc:model:current") == b"3"
    existing = store.list_versions()
    assert existing == {1, 2, 3}
    store.delete_versions(versions_to_delete(existing, 3, previous))
    assert store.list_versions() == {2, 3}
    assert "rc:model:1:users" not in keys(raw_redis)
    assert "rc:model:1:items" not in keys(raw_redis)

    # 날 클라이언트로 읽기 계약 확인
    got = decode_vector(raw_redis.hget("rc:model:3:users", "205"))
    assert np.array_equal(got, uv3[1])
    many = raw_redis.hmget("rc:model:3:items", ["8", "7"])
    assert np.array_equal(decode_vector(many[0]), iv3[1])
    assert np.array_equal(decode_vector(many[1]), iv3[0])
    assert raw_redis.hlen("rc:model:3:users") == 3
    assert raw_redis.hlen("rc:model:3:items") == 2
    assert len(raw_redis.hget("rc:model:3:users", "101")) == 4 * 4


def test_half_written_version_is_cleaned_next_run(raw_redis):
    store = RedisVectorStore(raw_redis)
    write(store, 1, [1, 2], [5])
    store.switch_current(1)
    write(store, 2, [1, 2], [5])  # 포인터 없이 남은 반쪽 버전
    write(store, 3, [1, 2], [5])
    previous = store.current_run_id()
    store.switch_current(3)
    store.delete_versions(versions_to_delete(store.list_versions(), 3, previous))
    assert store.list_versions() == {1, 3}


def test_large_write_in_batches(raw_redis):
    store = RedisVectorStore(raw_redis)
    users = list(range(1, 2501))
    write(store, 1, users, [1])
    assert store.counts(1) == (2500, 1)
    store.delete_version(1)
    assert store.list_versions() == set()
