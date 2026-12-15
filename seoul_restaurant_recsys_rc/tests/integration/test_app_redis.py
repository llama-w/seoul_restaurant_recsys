import numpy as np
from fastapi.testclient import TestClient

from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.main import create_app


def test_rank_via_app_then_popularity_after_current_removed(raw_redis):
    store = RedisVectorStore(raw_redis)
    users = np.array([[1.0, 0.0]], dtype=np.float32)
    items = np.array([[0.1, 0.0], [0.9, 0.0], [0.5, 0.0]], dtype=np.float32)
    store.write_version(3, [42], users, [10, 20, 30], items)
    store.switch_current(3)
    client = TestClient(create_app(redis_client=raw_redis))

    body = {"candidateIds": [10, 20, 30, 99]}
    res = client.post("/internal/v1/rank", json=body, headers={"X-User-Id": "42"})
    assert res.status_code == 200
    assert res.json()["result"] == {
        "strategy": "als",
        "modelRunId": 3,
        "rankedIds": [20, 30, 10, 99],
    }

    res = client.post("/internal/v1/rank", json=body, headers={"X-User-Id": "777"})
    assert res.json()["result"]["strategy"] == "popularity"
    assert res.json()["result"]["rankedIds"] == [10, 20, 30, 99]

    raw_redis.delete("rc:model:current")
    res = client.post("/internal/v1/rank", json=body, headers={"X-User-Id": "42"})
    assert res.json()["result"] == {
        "strategy": "popularity",
        "modelRunId": None,
        "rankedIds": [10, 20, 30, 99],
    }
    assert client.get("/health/ready").status_code == 200


def test_5000_candidates_rank_as_a_permutation(raw_redis):
    """후보 상한 5000 (place-recommend-candidates.md): 실제 Redis 에서 전부 읽어 순열로 돌려준다."""
    ids = list(range(1, 5001))
    rng = np.random.default_rng(0)
    store = RedisVectorStore(raw_redis)
    store.write_version(
        4,
        [42],
        np.ones((1, 8), dtype=np.float32),
        ids,
        rng.random((len(ids), 8), dtype=np.float32),
    )
    store.switch_current(4)
    client = TestClient(create_app(redis_client=raw_redis))

    res = client.post(
        "/internal/v1/rank", json={"candidateIds": ids}, headers={"X-User-Id": "42"}
    )

    assert res.status_code == 200
    result = res.json()["result"]
    assert (result["strategy"], result["modelRunId"]) == ("als", 4)
    assert sorted(result["rankedIds"]) == ids and result["rankedIds"] != ids
