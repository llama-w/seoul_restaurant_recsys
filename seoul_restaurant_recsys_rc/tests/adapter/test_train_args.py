import pytest

from app.adapter.inbound.batch.args import parse_train_args
from app.domain.params import AlsParams


def test_defaults():
    assert parse_train_args([]) == AlsParams(64, 0.01, 15, 10, 42)


def test_overrides():
    p = parse_train_args(
        [
            "--factors",
            "8",
            "--regularization",
            "0.1",
            "--iterations",
            "3",
            "--alpha",
            "5",
            "--seed",
            "7",
        ]
    )
    assert p == AlsParams(8, 0.1, 3, 5, 7)


@pytest.mark.parametrize(
    "argv",
    [
        ["--factors", "0"],
        ["--iterations", "0"],
        ["--regularization", "-1"],
        ["--alpha", "0"],
    ],
)
def test_invalid_exits_with_2(argv):
    with pytest.raises(SystemExit) as e:
        parse_train_args(argv)
    assert e.value.code == 2


def test_prog_name_and_main_usage(capsys):
    from app.adapter.inbound.batch.main import main

    assert main([]) == 2
    assert main(["bogus"]) == 2
    with pytest.raises(SystemExit) as e:
        main(["evaluate", "--factors", "0"])
    assert e.value.code == 2


@pytest.mark.parametrize(
    "argv",
    [
        ["--alpha", "nan"],
        ["--alpha", "inf"],
        ["--regularization", "inf"],
        ["--regularization", "nan"],
    ],
)
def test_non_finite_exits_with_2(argv):
    with pytest.raises(SystemExit) as e:
        parse_train_args(argv)
    assert e.value.code == 2
