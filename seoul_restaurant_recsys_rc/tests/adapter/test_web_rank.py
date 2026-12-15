import pytest
from fastapi.testclient import TestClient

from app.application.errors import RecommendUnavailableError
from app.application.port_in.rank_candidates import RankResult
from app.main import create_app

URL = "/internal/v1/rank"
HEADERS = {"X-User-Id": "7"}


class FakeService:
    def __init__(self, result=None, error=None):
        self.result = result or RankResult("als", 12, [205, 101, 330])
        self.error = error
        self.calls = []

    def rank(self, user_id, candidate_ids):
        self.calls.append((user_id, list(candidate_ids)))
        if self.error:
            raise self.error
        return self.result


class FakeRedis:
    def __init__(self, ok=True):
        self.ok = ok

    def ping(self):
        if not self.ok:
            raise ConnectionError("down")
        return True


def client(service=None, redis=None):
    app = create_app(
        service=service or FakeService(), redis_client=redis or FakeRedis()
    )
    return TestClient(app, raise_server_exceptions=False)


def test_ok_response_shape():
    svc = FakeService()
    res = client(svc).post(URL, json={"candidateIds": [101, 205, 330]}, headers=HEADERS)
    assert res.status_code == 200
    assert res.json() == {
        "code": 200,
        "result": {"strategy": "als", "modelRunId": 12, "rankedIds": [205, 101, 330]},
    }
    assert svc.calls == [(7, [101, 205, 330])]


def test_popularity_response_has_null_model_run_id():
    svc = FakeService(RankResult("popularity", None, [1, 2]))
    res = client(svc).post(URL, json={"candidateIds": [1, 2]}, headers=HEADERS)
    assert res.json()["result"] == {
        "strategy": "popularity",
        "modelRunId": None,
        "rankedIds": [1, 2],
    }


@pytest.mark.parametrize(
    "value",
    [
        None,
        "abc",
        "0",
        "-1",
        "1.5",
        "",
        "5.0",
        "1_0",
        " 5",
        "+5",
        "05",
        "9223372036854775808",
    ],
)
def test_invalid_user_id(value):
    headers = {} if value is None else {"X-User-Id": value}
    res = client().post(URL, json={"candidateIds": [1]}, headers=headers)
    assert res.status_code == 400
    assert res.json()["result"]["errorCode"] == "RECOMMEND_INVALID_USER_ID"
    assert res.json()["code"] == 400


@pytest.mark.parametrize(
    "body",
    [
        {},
        {"candidateIds": ["a"]},
        {"candidateIds": ["1"]},
        {"candidateIds": [0]},
        {"candidateIds": [-3]},
        {"candidateIds": [1.5]},
        {"candidateIds": [True]},
        {"candidateIds": [1, 1]},
        {"candidateIds": list(range(1, 5002))},
        {"candidateIds": [1], "extra": 1},
        {"candidateIds": None},
    ],
)
def test_invalid_candidates(body):
    res = client().post(URL, json=body, headers=HEADERS)
    assert res.status_code == 400
    assert res.json()["result"]["errorCode"] == "RECOMMEND_INVALID_CANDIDATES"


def test_malformed_body_is_invalid_candidates():
    res = client().post(
        URL,
        content=b"not json",
        headers={**HEADERS, "Content-Type": "application/json"},
    )
    assert res.status_code == 400
    assert res.json()["result"]["errorCode"] == "RECOMMEND_INVALID_CANDIDATES"


def test_5000_candidates_ok_and_empty_ok():
    svc = FakeService()
    res = client(svc).post(
        URL, json={"candidateIds": list(range(1, 5001))}, headers=HEADERS
    )
    assert res.status_code == 200
    assert svc.calls == [(7, list(range(1, 5001)))]
    res = client().post(URL, json={"candidateIds": []}, headers=HEADERS)
    assert res.status_code == 200


def test_unavailable_maps_to_503():
    svc = FakeService(error=RecommendUnavailableError("down"))
    res = client(svc).post(URL, json={"candidateIds": [1]}, headers=HEADERS)
    assert res.status_code == 503
    assert res.json() == {
        "code": 503,
        "result": {
            "errorCode": "RECOMMEND_UNAVAILABLE",
            "message": res.json()["result"]["message"],
        },
    }


def test_unexpected_error_is_500_without_leaking_details():
    svc = FakeService(error=ValueError("secret detail shapes (3,) (4,)"))
    res = client(svc).post(URL, json={"candidateIds": [1]}, headers=HEADERS)
    assert res.status_code == 500
    assert res.json()["code"] == 500
    assert res.json()["result"]["errorCode"] == "RECOMMEND_INTERNAL_ERROR"
    assert "secret" not in res.text and "Traceback" not in res.text
    assert "X-Request-Id" in res.headers


def test_not_found_and_method_not_allowed():
    c = client()
    res = c.get("/nope")
    assert res.status_code == 404
    assert res.json()["code"] == 404
    assert res.json()["result"]["errorCode"] == "RECOMMEND_NOT_FOUND"
    res = c.get(URL, headers=HEADERS)
    assert res.status_code == 405
    assert res.json()["code"] == 405
    assert res.json()["result"]["errorCode"] == "RECOMMEND_METHOD_NOT_ALLOWED"


def test_request_id_echoed_or_generated():
    c = client()
    res = c.post(
        URL, json={"candidateIds": [1]}, headers={**HEADERS, "X-Request-Id": "abc"}
    )
    assert res.headers["X-Request-Id"] == "abc"
    res = c.post(URL, json={"candidateIds": [1]}, headers=HEADERS)
    generated = res.headers["X-Request-Id"]
    assert len(generated) == 36 and generated.count("-") == 4


def test_health_live_and_ready():
    assert client().get("/health/live").json() == {"status": "ok"}
    res = client(redis=FakeRedis(ok=True)).get("/health/ready")
    assert res.status_code == 200 and res.json() == {"status": "ok"}
    res = client(redis=FakeRedis(ok=False)).get("/health/ready")
    assert res.status_code == 503 and res.json() == {"status": "unavailable"}
    # live 은 Redis 상태와 무관
    assert client(redis=FakeRedis(ok=False)).get("/health/live").status_code == 200


def test_user_id_bigint_max_is_accepted():
    res = client().post(
        URL, json={"candidateIds": [1]}, headers={"X-User-Id": "9223372036854775807"}
    )
    assert res.status_code == 200
