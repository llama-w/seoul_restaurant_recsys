# bbox 조회 인덱스 사용/미사용 (2026-12-03)

`sh loadtest/bbox_index.sh` 출력. 음식점 합성 11,371건(활성), 커밋 0745853, k6 측정이 돌지 않을 때 실행.

| 화면 | 인덱스 | Execution Time 중앙값 (ms, 5회) | 계획의 스캔 노드 | bbox 안 활성 행 |
|---|---|---|---|---|
| 줌 15 (0.02°×0.012°) | 사용 | 0.110 | Seq Scan on restaurant_stat, Bitmap Heap Scan on restaurant, Bitmap Index Scan on idx_restaurant_geom | 248 |
| 줌 15 (0.02°×0.012°) | 미사용 | 0.944 | Seq Scan on restaurant_stat, Seq Scan on restaurant | 248 |
| 줌 13 (0.08°×0.048°) | 사용 | 0.624 | Bitmap Heap Scan on restaurant, Bitmap Index Scan on idx_restaurant_geom, Seq Scan on restaurant_stat | 2475 |
| 줌 13 (0.08°×0.048°) | 미사용 | 1.164 | Seq Scan on restaurant, Seq Scan on restaurant_stat | 2475 |
| 서울 전체 (0.42°×0.29°) | 사용 | 2.361 | Seq Scan on restaurant, Seq Scan on restaurant_stat | 11371 |
| 서울 전체 (0.42°×0.29°) | 미사용 | 2.335 | Seq Scan on restaurant, Seq Scan on restaurant_stat | 11371 |
