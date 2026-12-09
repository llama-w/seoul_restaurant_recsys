# model_run 2 평가 리포트

3일차 평가(`purpose=evaluation`, 2026-11-09, seed 42, 시간순 80/20, k=10)가 `rc.model_run.metrics`에 남긴 값을 `format_report`로 그대로 옮겼다. 재학습·재평가 없음.

```bash
docker compose --env-file .env.dev exec -T postgres psql -U postgres -d rc -Atc "SELECT metrics FROM model_run WHERE id = 2" > /tmp/m2.json
(cd seoul_restaurant_recsys_rc && uv run python -c "import json; from app.adapter.inbound.batch.report import format_report; print(format_report(json.load(open('/tmp/m2.json'))))")
```

### Ranking (precision/recall/NDCG@10)

| protocol | method | precision@10 | recall@10 | ndcg@10 |
|---|---|---|---|---|
| screen | als | 0.0133 | 0.1042 | 0.0513 |
| screen | popularity | 0.0043 | 0.0332 | 0.0159 |
| screen | distance | 0.0122 | 0.1056 | 0.0505 |
| global | als | 0.0037 | 0.0115 | 0.0075 |
| global | popularity | 0.0005 | 0.0015 | 0.0011 |
| global | distance | 0.0011 | 0.0033 | 0.0021 |

### Taste recovery

| method | spearman_mean | top1_accuracy |
|---|---|---|
| als | 0.6042 | 0.7162 |
| history | 0.8089 | 0.7862 |
| popularity | 0.4269 | 0.3406 |

### Data

| item | value |
|---|---|
| n_screens | 33721 |
| skipped_screens | 80 |
| screen n_users | 9847 |
| global n_users | 9849 |
| taste n_users | 10000 |
| eval_users | 9849 |
| test_pairs | 56059 |
| train_pairs | 244447 |
| test_positives | 33801 |
| cold_positive_rate | 0.0005 |
| dropped_unknown_restaurant_pairs | 0 |
