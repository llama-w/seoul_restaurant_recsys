# README 수치 정리
- 서비스: 문서 (README), loadtest / 관련 일차: 7 (D7-T5)
- 상태: 승인됨 (2026-11-28)
- 선행: [infra-loadtest-k6](infra-loadtest-k6.md) (부하 수치)
- 승인 질문: [infra-observability](infra-observability.md)의 "7일차 승인 질문" 9번

## 목적
기획서 §10 "확보할 수치" 다섯 줄을 README 한 표에 채우고, 각 값이 어떤 명령·조건·커밋에서 나왔는지 따라갈 수 있게 한다. 합성 데이터 기반임을 표에 함께 적는다 (기획서 §4 "시뮬레이션 기반 검증").

## 동작

### README 수치표 (새 절 "수치", "로컬 실행" 앞)
| 항목 | 값 | 조건 | 출처 |
|---|---|---|---|
| 데이터 규모 | 음식점 N건(실데이터/합성 구분), 합성 유저 N명, 이벤트 N건 | 측정일 | 아래 1 |
| 추천 정확도 | ALS / 인기순 / 거리순의 precision@10, NDCG@10 (recall@10 함께) | 화면 평균, 시간순 80/20 분할, `model_run` id | 아래 2 |
| 공간 검색 | bbox 조회 실행 시간 인덱스 사용/미사용 (화면 크기 3종) | `EXPLAIN ANALYZE` 중앙값 | 아래 3 |
| 추천 API | VU 10/30/50의 처리량(req/s), p95(ms), 에러율 | gateway 경유, Kong 워커 2, 개발 PC 사양 | 아래 4 |
| 타일 캐시 | bbox API 대 타일 API p50/p95, 적중률, HIT 대 MISS p95 | 80/20 hot 분포, VU 30 | 아래 4 |

- 값 옆에 "합성 데이터, 개발 PC 1대 기준" 문구를 표 바로 위에 둔다
- 표 아래에 대시보드 캡처 1장(k6 부하 중), 요청 추적 캡처 1장(`requestId` 검색), 지도 페이지 캡처 1장(T4를 했으면)
- README 맨 위 "상태: init 단계" 문구를 현재 상태(7일차 MVP 완료)로 고친다. gateway 행의 "Kong (예정)"도 고친다

### 수치를 만드는 절차
1. **데이터 규모**: `docker compose exec postgres psql`로 `place.restaurant` 건수(`is_active`), `rc.interaction` 건수와 `count(DISTINCT user_id)`. 쿼리는 `loadtest/README.md`에 적는다
2. **추천 정확도**: 3일차 평가가 `rc.model_run.metrics`에 남긴 값을 그대로 쓴다. 기존 `app/adapter/inbound/batch/report.py`의 마크다운 표 출력(`format_report`)을 붙여 넣는다. 새로 학습·평가하지 않는다 (5~6일차 리뷰 이벤트로 interaction이 늘었어도 표의 `model_run` id를 함께 적어 어느 학습인지 밝힌다)
3. **공간 검색 인덱스 전/후**: `loadtest/bbox_index.sh`가 place DB에 같은 bbox 쿼리(place 어댑터의 SQL과 동일, `limit 50`)를 화면 크기 3종(줌 15 화면 0.02°×0.012°, 줌 13 화면 4배, 서울 전체)으로 각각 실행
   - 인덱스 사용: 기본 설정
   - 인덱스 미사용: 같은 세션에서 `SET enable_indexscan = off; SET enable_bitmapscan = off;` (인덱스를 지우지 않는다)
   - 각 조합 워밍업 1회 후 `EXPLAIN (ANALYZE, BUFFERS)` 5회, `Execution Time` 중앙값과 계획 노드 종류(Index/Bitmap/Seq Scan)를 표로 출력
4. **부하**: [infra-loadtest-k6](infra-loadtest-k6.md)의 요약 JSON(`loadtest/results/*.json`)에서 옮긴다. 대표 행은 "에러율 1% 미만인 가장 높은 VU"
5. 표의 "출처" 칸에 결과 파일 경로나 명령, 커밋 SHA를 적는다

## 인수 조건
- [ ] Given `sh loadtest/bbox_index.sh` (전체 기동, 음식점 적재 후) Then 6행(화면 3종 × 인덱스 사용/미사용) 표를 출력하고, 줌 15·13 인덱스 사용 행의 계획에 `idx_restaurant_geom`이 있고 미사용 3행에는 없다. 서울 전체 사용 행은 플래너 선택(기본 설정에서 Seq Scan일 수 있음)을 그대로 기록한다 (D7-T5 QA 스펙 문제 반영)
- [ ] Given 같은 스크립트 실행 후 When place DB 인덱스 목록 Then `idx_restaurant_geom`이 그대로 있다 (세션 설정만 바꿈)
- [ ] Given README 수치표 When 각 행의 출처 Then 결과 파일 경로·명령이 저장소에 실제로 있다
- [ ] Given README 수치표 When 부하 값 Then `loadtest/results/` 요약 JSON 값과 같다 (반올림만 허용)
- [ ] Given README When "합성 데이터" 문구 Then 수치표 바로 위에 있다
- [ ] Given README 첫 화면 Then "init 단계", "Kong (예정)" 문구가 없다

## 비범위
- 재학습·재평가, 실데이터셋 검증 (기획서 §9, 1주일 이후)
- 포트폴리오 별도 문서(PDF·노션) 작성, 볼트 기록 (팀장이 memo로 넘김)
- 수치 그래프 이미지 생성 (대시보드 캡처로 대신)
- 100만 유저 규모 수치

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 인덱스 전/후는 세션 설정으로 비교 | 인덱스를 지웠다 다시 만드는 동안 서비스 쿼리가 느려지거나 마이그레이션 상태와 어긋날 위험이 없다. 같은 데이터·같은 세션 | `DROP INDEX` 후 재생성: 되돌리기를 잊으면 위험, Flyway 기준 스키마와 다른 상태가 잠시 생김. 부하 테스트로 비교: 인덱스 없는 상태로 서비스를 띄워야 함 |
| 측정은 `EXPLAIN ANALYZE` 실행 시간 (DB 단독) | 기획서 §10 "bbox 조회 응답 시간 (인덱스 전/후)"의 차이는 DB에서 나며, HTTP 왕복은 k6 수치가 따로 보여 준다 | API 응답 시간으로 비교: 인덱스 없는 서비스 상태가 필요 |
| 정확도는 기존 `model_run.metrics` 재사용 | 3일차에 이미 같은 조건으로 확보. 7일차는 정리만 | 재평가: 시간 소요, 5~6일차 리뷰가 섞여 3일차 수치와 비교가 흐려짐 |
| 수치표는 README 한 곳 | 포트폴리오 첫 화면. 출처 칸으로 근거 파일과 연결 | 별도 `docs/metrics.md`: 링크 한 번 더 |

### 기존 문서와 어긋남
- `data-semas-load.md`·`place-bbox-search.md`가 "인덱스 전/후 측정은 별도 스펙"으로 미뤄 둔 항목을 이 스펙이 가져온다
- 기획서 §9 7일차 표의 체크 표시·README 상태 문구는 팀장이 마감 때 고친다

## 근거가 약한 부분
- 음식점 수가 실데이터 14만인지 합성 5만인지 측정 환경에 따라 다르다. 표에 반드시 구분해 적는다
- 서울 전체 bbox는 활성 행 전부를 덮어 기본 설정에서도 플래너가 Seq Scan을 고른다 (D7-T5 확인, 11,371/11,371행). 그 자체로 "줌아웃 문제" 설명 근거가 된다
- `enable_bitmapscan`·`enable_indexscan`을 꺼도 플래너가 다른 인덱스(`idx_restaurant_stat_review_count`)를 쓰는 계획을 고를 수 있다. 인수 조건은 `idx_restaurant_geom` 유무만 본다
