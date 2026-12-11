# 추천 후보 확대 (place + recommend)

상태: 초안 (승인 대기, 2026-12-11).

## 목적
실제 음식점(서울 137,173곳)을 넣은 뒤, 화면 안 가게의 대부분이 추천 후보에 들지 못하는 문제를 고친다. 시청 화면(줌 15)에는 3,709곳이 있는데 앞 500곳만 후보가 되고, 리뷰가 거의 없어 그 500곳은 등록 순서로 정해진다.

## 동작
- place `place.recommend.candidate-limit`: 500 → **5000**
- 내부 계약 `contracts/openapi/recommend-internal.yml`의 `candidateIds.maxItems`와 recommend 검증: 1000 → **5000**
- 정렬·폴백·응답은 그대로다. [place-recommend.md](place-recommend.md)와 [recommend-rank-api.md](recommend-rank-api.md)의 해당 수치를 이 스펙으로 대체한다
- 배포 순서: recommend 먼저. place가 먼저 바뀌면 옛 recommend가 400을 주어 인기순으로 폴백된다

## 근거 (2026-12-11 로컬 측정, 같은 컨테이너에서 40회)
| 후보 수 | 순위 계산(Redis 조회 포함) 중앙값 | p95 |
|---|---|---|
| 500 | 0.7ms | 0.8ms |
| 1000 | 1.4ms | 1.7ms |
| 5000 | 7.4ms | 8.4ms |

HTTP 전송·파싱은 빠진 값이다. place의 읽기 제한 시간은 300ms다.

## 인수 조건
- [ ] Given 5000개 후보 When rank를 부르면 Then 200이고 순열이다. 5001개면 `400 RECOMMEND_INVALID_CANDIDATES`
- [ ] Given bbox 안에 501번째 이후로 밀리는 음식점이 유저 취향 1위 When 추천하면 Then 1위로 나온다
- [ ] Given bbox 안에 5000곳 초과 When 추천하면 Then 후보는 5000곳이고 200이다
- [ ] Given 실제 데이터, 시청 화면, 합성 유저 When gateway로 추천을 50회 부르면 Then 모두 `als`(폴백 0회)이고 p95 200ms 이하다. 수치를 리포트에 적는다
- [ ] 계약·스펙·코드의 상한이 모두 5000으로 같다

## 비범위
5000곳이 넘는 넓은 화면(줌 13 이하)의 후보 고르기, 모델 튜닝, 부하 테스트 수치 갱신

## 결정 사항 (승인 필요)
| # | 결정 | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | 후보를 최대 5000곳으로 | 기본 화면(3,709곳)을 다 담고 계산이 7ms 수준 | 상한 없음: 서울 전체를 보면 13만 곳을 보내게 된다 |
