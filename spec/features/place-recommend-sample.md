# 지도 추천 후보 표본 계산 (넓은 화면 속도)

- 서비스: place
- 상태: **승인됨** (2026-12-27, 승인 항목 1~5)
- 선행: [front-map-dots.md](front-map-dots.md) (칸 퍼뜨리기, `SpreadGrid.scatterKey`), [place-recommend-candidates.md](place-recommend-candidates.md)

## 외부에 보이는 변경 목록
- API·필드·상태코드·에러코드 변경: **없음**
- 응답 시간: 넓은 화면의 `GET /api/v1/places/recommend`가 빨라진다

## 문제 (2026-12-27 운영 측정)
| 화면 범위 | 범위 안 활성 가게 | 응답 |
|---|---|---|
| 동네 (약 1km) | 1,763 | 0.08초 |
| 구 2~3개 | 25,805 | 0.43초 |
| 서울 대부분 | 112,032 | 1.9~2.9초 |

칸 퍼뜨리기 SQL(`SPREAD_SQL`)은 범위 안 가게 전부에 칸 번호와 칸 안 순번(`row_number`)을 매긴 뒤 정렬한다. 범위 거르기는 GiST 인덱스를 쓰지만, 번호 매기기와 정렬은 범위 안 가게 수에 비례한다. 서버가 뜬 뒤 첫 요청도 범위와 관계없이 약 2초다.

## 동작
### 표본 번호
- `restaurant.sample_bucket`(0~63)을 둔다. 값은 `scatterKey(id)`의 위 6비트(`scatterKey / 2^26`)다. 생성 컬럼이라 새 가게도 자동으로 채워진다
- 칸 안 순서도 `scatterKey` 오름차순이다. 그래서 `sample_bucket`이 작은 가게만 남겨도, 칸마다 먼저 뽑히는 가게는 그대로 남는다

### 단계 고르기
1. 범위 안 활성 가게를 상한 `SAMPLE_CAP = 16,000`까지 센다 (`LIMIT` 를 둔 count)
2. 단계는 순서대로 `ALL`(전부) → `SIXTEENTH`(`sample_bucket < 4`, 1/16) → `SIXTY_FOURTH`(`sample_bucket < 1`, 1/64)다. 센 수가 상한보다 작은 첫 단계를 고른다. 모두 상한 이상이면 `SIXTY_FOURTH`다
3. 고른 단계의 가게에 대해서만 지금의 칸 퍼뜨리기 SQL을 돌린다
4. **리뷰가 있는 가게(`review_count > 0`)는 단계와 관계없이 항상 후보에 넣는다**
5. 업종·싫은 음식·좋아하는 음식 조건은 지금과 같다. 칸 퍼뜨리기를 쓰지 않는 `ORDERED_SQL`은 바꾸지 않는다

### 인덱스
- 단계마다 부분 GiST 인덱스를 둔다: `WHERE is_active AND sample_bucket < 4`, `WHERE is_active AND sample_bucket < 1`
- 부분 인덱스가 쓰이도록 단계 조건은 SQL에 상수로 쓴다 (바인딩 변수로 쓰지 않는다)

### 첫 요청 준비
- place가 뜨면(`ApplicationReadyEvent`) 서울 전체 범위로 칸 퍼뜨리기 후보 조회를 한 번 실행한다. 별도 데몬 스레드에서 돌려서 DB가 느리거나 멈춰도 서버 시작을 막지 않는다. 실패하면 WARN 로그만 남긴다 (QA 1회차 Important)

### 마이그레이션 시간 (QA 1회차 Important)
- V14는 생성 컬럼을 붙이며 `restaurant`를 다시 쓴다 (배타 잠금). 로컬에서 344,254행으로 재니 컬럼 3.7초, 인덱스 2개 0.1초였다 (2026-12-27, Mac 에뮬레이션)
- 운영 place는 배포 때 재시작하므로, Flyway가 도는 몇 초 동안 place 응답이 늦어진다. 다른 서비스는 `restaurant`를 쓰지 않는다

### 로컬 측정 (129,677곳 범위, 같은 SQL 모양)
| 쿼리 | JIT 켬 | JIT 끔 |
|---|---|---|
| 전부 계산 | 380ms | 179ms |
| 표본 1/16 | 24ms | 15ms |

## 결정 사항
| 항목 | 추천 | 버린 대안 |
|---|---|---|
| 속도 개선 방식 | 넓은 화면은 고정 표본만 계산 | Redis 캐시: 지도를 조금만 움직여도 범위가 달라져 캐시가 거의 맞지 않는다. 줌별 요약 테이블: 테이블과 갱신 배치가 늘어난다 |
| 표본 기준 | `scatterKey` 위 6비트 | 별도 난수 컬럼: 칸 안 순서와 따로 놀아 결과가 더 많이 바뀐다 |
| 상한 | 16,000곳 (운영에서 약 0.3초) | 5,000곳: 구 단위 화면도 표본이 되어 결과가 바뀐다 |
| 리뷰 있는 가게 | 항상 포함 | 표본에만 맡기기: 평점 높은 가게가 넓은 화면에서 빠질 수 있다 |
| 검색 속도(0.75초) | 이번 범위 밖 | |

## 인수 조건
단위 (DB 없음)
1. Given 단계별 센 수 (ALL 20,000 / SIXTEENTH 1,250), When 단계 고르기, Then `SIXTEENTH`
2. Given ALL 센 수 15,999, Then `ALL`
3. Given 모든 단계가 상한 이상, Then `SIXTY_FOURTH`
4. Given 단계 고르기, Then 상한 아래 단계를 찾으면 그 뒤 단계는 세지 않는다
5. Given 여러 id, Then Kotlin `sampleBucket(id)`는 `scatterKey(id) / 2^26`이고 0~63이다
6. Given 준비 실행에서 조회가 예외를 던짐, When 준비, Then 예외가 밖으로 나가지 않는다. Given 조회가 멈춤, Then 준비 시작은 바로 돌아온다

DB (Testcontainers)
7. Given 여러 id의 가게, Then `sample_bucket` 컬럼 값이 Kotlin `sampleBucket(id)`와 같다
8. Given 범위 안 가게가 상한보다 적음, When 칸 퍼뜨리기 조회, Then 지금과 같은 결과다 (표본 없음)
9. Given 범위 안 가게가 상한 이상, When 칸 퍼뜨리기 조회, Then 리뷰 없는 후보는 모두 `sample_bucket < 4`다
10. Given 9와 같고 `sample_bucket >= 4`인 가게에 리뷰가 있음, Then 그 가게가 후보에 들어 있다
11. Given 9와 같음, Then limit이 표본보다 작으면 limit만큼, 크면 표본 수만큼 나온다. 9는 limit을 표본보다 크게 줘서 확인한다 (limit이 작으면 표본 없이도 칸마다 `sample_bucket`이 작은 가게가 먼저 뽑혀 결과가 같기 때문, 2026-12-27 구현 중 확인)

운영 확인 (수동)
12. 배포 뒤 서울 대부분 범위(112,032곳) 추천이 0.5초 이하다
