from datetime import UTC, datetime

import numpy as np
import pytest

from app.domain.params import AlsParams, build_run_params
from app.domain.vectors import decode_vector, encode_vector, versions_to_delete


@pytest.mark.parametrize(
    "kwargs",
    [{"factors": 0}, {"iterations": 0}, {"regularization": -1}, {"alpha": 0}],
)
def test_invalid_params_raise(kwargs):
    with pytest.raises(ValueError):
        AlsParams(**kwargs)


def test_defaults():
    p = AlsParams()
    assert (p.factors, p.regularization, p.iterations, p.alpha, p.seed) == (
        64,
        0.01,
        15,
        10,
        42,
    )


def test_build_run_params():
    first = datetime(2026, 1, 1, tzinfo=UTC)
    last = datetime(2026, 3, 1, tzinfo=UTC)
    out = build_run_params(
        AlsParams(),
        libs={"implicit": "0.7.3", "numpy": "2.5.3"},
        events=100,
        pairs=80,
        users=10,
        items=20,
        first_at=first,
        last_at=last,
    )
    assert out["purpose"] == "serving"
    assert out["factors"] == 64
    assert out["regularization"] == 0.01
    assert out["iterations"] == 15
    assert out["alpha"] == 10
    assert out["seed"] == 42
    assert out["weights"] == {
        "click": 1,
        "visit": 3,
        "review_bonus": {"3": 1, "4": 3, "5": 5},
        "low_rating_max": 2,
    }
    assert out["libs"] == {"implicit": "0.7.3", "numpy": "2.5.3"}
    assert out["input"] == {
        "events": 100,
        "pairs": 80,
        "users": 10,
        "items": 20,
        "first_at": first.isoformat(),
        "last_at": last.isoformat(),
    }


def test_vector_roundtrip_and_length():
    v = np.random.default_rng(0).random(64, dtype=np.float32)
    raw = encode_vector(v)
    assert len(raw) == 4 * 64
    assert np.array_equal(decode_vector(raw), v)
    assert decode_vector(raw).dtype == np.float32


def test_encode_is_little_endian_float32():
    assert encode_vector(np.array([1.0], dtype=np.float64)) == b"\x00\x00\x80\x3f"


def test_versions_to_delete_keeps_new_and_previous():
    assert versions_to_delete({3, 5, 8}, new=8, previous=5) == {3}


def test_versions_to_delete_first_run_keeps_only_new():
    assert versions_to_delete({3, 5, 8}, new=8, previous=None) == {3, 5}


@pytest.mark.parametrize(
    "kwargs",
    [
        {"alpha": float("nan")},
        {"alpha": float("inf")},
        {"regularization": float("nan")},
        {"regularization": float("inf")},
    ],
)
def test_non_finite_params_rejected(kwargs):
    with pytest.raises(ValueError):
        AlsParams(**kwargs)


def test_build_run_params_returns_independent_weights():
    kw = {
        "libs": {},
        "events": 1,
        "pairs": 1,
        "users": 1,
        "items": 1,
        "first_at": datetime(2026, 1, 1, tzinfo=UTC),
        "last_at": datetime(2026, 1, 1, tzinfo=UTC),
    }
    first = build_run_params(AlsParams(), **kw)
    first["weights"]["visit"] = 999
    first["weights"]["review_bonus"]["5"] = 999
    second = build_run_params(AlsParams(), **kw)
    assert second["weights"]["visit"] == 3
    assert second["weights"]["review_bonus"]["5"] == 5
