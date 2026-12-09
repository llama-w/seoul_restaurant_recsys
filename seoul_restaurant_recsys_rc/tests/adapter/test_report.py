from app.adapter.inbound.batch.report import format_report


def metrics():
    m3 = {"precision@10": 0.1, "recall@10": 0.2, "ndcg@10": 0.3}
    tw = {"spearman_mean": 0.4, "top1_accuracy": 0.5}
    return {
        "screen": {
            "n_screens": 123,
            "skipped_screens": 7,
            "n_users": 50,
            "als": m3,
            "popularity": m3,
            "distance": m3,
        },
        "global": {"n_users": 50, "als": m3, "popularity": m3, "distance": m3},
        "taste": {"n_users": 60, "als": tw, "history": tw, "popularity": tw},
        "data": {
            "train_pairs": 1000,
            "test_pairs": 200,
            "eval_users": 50,
            "test_positives": 80,
            "cold_positive_rate": 0.125,
            "dropped_unknown_restaurant_pairs": 3,
        },
    }


def test_report_contains_all_protocols_methods_metrics_and_data():
    text = format_report(metrics())
    for proto in ("screen", "global"):
        assert proto in text
    for method in ("als", "popularity", "distance", "history"):
        assert method in text
    for name in (
        "precision@10",
        "recall@10",
        "ndcg@10",
        "spearman_mean",
        "top1_accuracy",
    ):
        assert name in text
    assert "n_screens" in text and "123" in text
    assert "skipped_screens" in text and "7" in text
    assert "cold_positive_rate" in text and "0.1250" in text
    assert text.count("|") > 30  # 마크다운 표
