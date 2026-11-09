import math
from collections.abc import Sequence
from dataclasses import dataclass


@dataclass(frozen=True)
class RankingMetrics:
    precision: float
    recall: float
    ndcg: float


def ranking_metrics(
    ranked: Sequence[int], positives: set[int], k: int
) -> RankingMetrics:
    if k < 1:
        raise ValueError("k must be >= 1")
    if not positives:
        raise ValueError("positives must not be empty")
    top = list(ranked[:k])
    hits = [1 if r in positives else 0 for r in top]
    n_hit = sum(hits)
    dcg = sum(rel / math.log2(i + 2) for i, rel in enumerate(hits))
    idcg = sum(1 / math.log2(i + 2) for i in range(min(len(positives), k)))
    return RankingMetrics(
        precision=n_hit / k,
        recall=n_hit / len(positives),
        ndcg=dcg / idcg,
    )


def average_metrics(items: Sequence[RankingMetrics], k: int) -> dict[str, float]:
    n = len(items)
    if n == 0:
        return {f"precision@{k}": 0.0, f"recall@{k}": 0.0, f"ndcg@{k}": 0.0}
    return {
        f"precision@{k}": sum(m.precision for m in items) / n,
        f"recall@{k}": sum(m.recall for m in items) / n,
        f"ndcg@{k}": sum(m.ndcg for m in items) / n,
    }
