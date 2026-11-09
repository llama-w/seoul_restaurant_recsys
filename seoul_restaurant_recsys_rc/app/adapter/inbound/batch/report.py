"""평가 metrics 를 README 에 옮길 수 있는 마크다운 표로 만든다."""

METRIC_KEYS = ("precision@10", "recall@10", "ndcg@10")
TASTE_KEYS = ("spearman_mean", "top1_accuracy")


def _table(header: list[str], rows: list[list[str]]) -> str:
    lines = [
        "| " + " | ".join(header) + " |",
        "|" + "|".join("---" for _ in header) + "|",
    ]
    lines += ["| " + " | ".join(r) + " |" for r in rows]
    return "\n".join(lines)


def format_report(metrics: dict) -> str:
    screen, glob, taste, data = (
        metrics["screen"],
        metrics["global"],
        metrics["taste"],
        metrics["data"],
    )
    rows = [
        [proto, method, *(f"{part[method][k]:.4f}" for k in METRIC_KEYS)]
        for proto, part in (("screen", screen), ("global", glob))
        for method in ("als", "popularity", "distance")
    ]
    taste_rows = [
        [method, *(f"{taste[method][k]:.4f}" for k in TASTE_KEYS)]
        for method in ("als", "history", "popularity")
    ]
    data_rows = [
        ["n_screens", str(screen["n_screens"])],
        ["skipped_screens", str(screen["skipped_screens"])],
        ["screen n_users", str(screen["n_users"])],
        ["global n_users", str(glob["n_users"])],
        ["taste n_users", str(taste["n_users"])],
        *[[k, f"{v:.4f}" if isinstance(v, float) else str(v)] for k, v in data.items()],
    ]
    return "\n\n".join(
        [
            "## Ranking (precision/recall/NDCG@10)",
            _table(["protocol", "method", *METRIC_KEYS], rows),
            "## Taste recovery",
            _table(["method", *TASTE_KEYS], taste_rows),
            "## Data",
            _table(["item", "value"], data_rows),
        ]
    )
