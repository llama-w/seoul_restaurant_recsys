import numpy as np
import pytest
import redis

from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.application.port_out.vector_reader import VectorStoreUnavailableError
from app.domain.vectors import decode_vector


def test_write_read_roundtrip_with_missing_ids_and_order(raw_redis):
    store = RedisVectorStore(raw_redis)
    rng = np.random.default_rng(3)
    users = [11, 22]
    items = [5, 6, 7]
    uv = rng.random((2, 4), dtype=np.float32)
    iv = rng.random((3, 4), dtype=np.float32)
    store.write_version(3, users, uv, items, iv)
    store.switch_current(3)

    assert store.current_run_id() == 3
    assert np.array_equal(decode_vector(store.user_vector(3, 22)), uv[1])
    assert store.user_vector(3, 999) is None
    got = store.item_vectors(3, [7, 999, 5])
    assert np.array_equal(decode_vector(got[0]), iv[2])
    assert got[1] is None
    assert np.array_equal(decode_vector(got[2]), iv[0])
    assert store.item_vectors(3, []) == []


def test_connection_failure_is_translated():
    client = redis.Redis(
        host="127.0.0.1", port=1, socket_timeout=0.1, socket_connect_timeout=0.1
    )
    store = RedisVectorStore(client)
    for call in (
        lambda: store.current_run_id(),
        lambda: store.user_vector(1, 1),
        lambda: store.item_vectors(1, [1]),
    ):
        with pytest.raises(VectorStoreUnavailableError):
            call()
