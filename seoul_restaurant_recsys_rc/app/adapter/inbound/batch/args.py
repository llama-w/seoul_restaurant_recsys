import argparse

from app.domain.params import AlsParams


def parse_train_args(argv: list[str], prog: str = "train") -> AlsParams:
    """잘못된 값이면 종료 코드 2 (argparse 와 같은 규약)."""
    d = AlsParams()
    parser = argparse.ArgumentParser(prog=prog)
    parser.add_argument("--factors", type=int, default=d.factors)
    parser.add_argument("--regularization", type=float, default=d.regularization)
    parser.add_argument("--iterations", type=int, default=d.iterations)
    parser.add_argument("--alpha", type=float, default=d.alpha)
    parser.add_argument("--seed", type=int, default=d.seed)
    ns = parser.parse_args(argv)
    try:
        return AlsParams(
            factors=ns.factors,
            regularization=ns.regularization,
            iterations=ns.iterations,
            alpha=ns.alpha,
            seed=ns.seed,
        )
    except ValueError as e:
        parser.error(str(e))
