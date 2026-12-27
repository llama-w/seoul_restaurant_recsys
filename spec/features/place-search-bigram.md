# 2자 검색어 인덱스 (place 검색 속도)

- 서비스: place
- 상태: **승인됨** (2026-12-27, 승인 항목 1~2)
- 선행: [place-location-search.md](place-location-search.md) (검색 동작), [infra-loadtest-prod.md](infra-loadtest-prod.md) (측정)

## 외부에 보이는 변경 목록
없음. `GET /api/v1/places/search` 결과는 같고 응답 시간만 바뀐다.

## 문제 (2026-12-27 운영 측정)
| 검색어 | 서버 처리 | DB: 지역 묶음 | DB: 가게 이름 | 읽는 방식 |
|---|---|---|---|---|
| 국밥 (2자) | 0.8~1.4 s | 393 ms | 346 ms | 344,254행 전부 (Seq Scan) |
| 스타벅스 (4자) | 0.01 s | 0.8 ms | 1.9 ms | trigram 인덱스 |

- 기존 trigram 인덱스(V4)는 3글자 조각으로 찾는다. 2자 검색어에는 3글자 조각이 없어 인덱스를 못 쓴다
- 검색어는 2자 이상만 받는다 (`LocationQuery.MIN_LENGTH = 2`). 그래서 **정확히 2자**인 검색어만 문제다. 국밥, 카페, 치킨, 초밥, 냉면처럼 2자 음식 이름이 많다
- 네트워크는 약 0.05초다. 시간은 거의 DB에서 쓴다

## 동작
### 인덱스 (V15)
| 이름 | 대상 | 키 | 이유 |
|---|---|---|---|
| `idx_restaurant_name_bigram` | `name` | 이름의 모든 2글자 조각 (`bigrams(name)`) | 가게 이름은 가운데 포함도 찾는다 ("할매순대국밥") |
| `idx_restaurant_jibun_prefix2` | `jibun_address` | 공백으로 나눈 단어마다 앞 2글자 (`word_prefixes2`) | 지역 묶음은 단어의 앞부분만 비교한다 (구 = 검색어, 동·도로명 LIKE '검색어%') |
| `idx_restaurant_road_prefix2` | `road_address` | 같음 | 같음 |

- 두 함수는 `IMMUTABLE`인 SQL 함수다. 식 인덱스(expression index)라 테이블을 다시 쓰지 않는다
- 주소 전체 2글자 조각 인덱스는 버린다. 로컬 빌드가 110초로 단어 앞부분(26초)의 4배다

### 조회 (`LocationSearchPersistenceAdapter`)
검색어가 정확히 2글자(코드 포인트 기준)일 때만 조건을 바꾼다. 3글자 이상은 지금 SQL 그대로다.
1. 가게 이름(`findPlacesByName`)과 역(`findStationCluster`): `bigrams(name) @> ARRAY[검색어]`를 더한다. `name LIKE '%검색어%'`는 그대로 둔다 (2글자에서는 두 조건이 같은 행을 고른다)
2. 지역 묶음(`findAreaGroups`): 후보 조건 `jibun LIKE '%검색어%' OR road LIKE '%검색어%'`를 `word_prefixes2(jibun) @> ARRAY[검색어] OR word_prefixes2(road) @> ARRAY[검색어]`로 바꾼다. 뒤의 SI·GU·DONG·ROAD 조건은 모두 어떤 단어의 앞부분과 비교하므로, 바꾼 후보에서도 결과 묶음이 같다
3. 주소 묶음(`findAddressGroups`): 바꾸지 않는다. 숫자가 든 검색어에서만 돌고, 2자(예 "2가")는 드물다

### 배포
- V15는 place가 뜰 때 Flyway가 인덱스 3개를 만든다. 로컬 44초, 운영 CPU는 3.3~5.4배 느려서 **약 2.5~4분 place가 응답하지 않는다** (한 번만)
- `pull-deploy.sh` 공개 확인을 이번 배포에 맞춰 5분(60회 × 5초)으로 늘린다. place는 healthcheck가 없다
- 지도 타일 캐시가 있는 화면은 그동안에도 일부 보인다. 나머지 화면은 오류가 난다

## 결정 사항
| 항목 | 추천 | 버린 대안 |
|---|---|---|
| 방식 | 2글자 조각·단어 앞부분 식 인덱스 | Redis 검색 결과 캐시: 첫 검색은 여전히 1초, 검색어가 다양해 적중이 낮다 |
| | | pg_bigm 확장: postgis 이미지에 없어 이미지를 바꿔야 한다 |
| 주소 인덱스 | 단어 앞 2글자 | 주소 전체 2글자 조각: 빌드 4배, 크기 3.5배 |
| 적용 범위 | 정확히 2글자일 때만 | 모든 길이: 3글자 이상은 trigram이 이미 빠르다 |
| 배포 | 한 번 2.5~4분 중단을 받아들인다 | 인덱스를 Flyway 밖에서 `CONCURRENTLY`로 만들기: 마이그레이션 정본이 둘이 된다 |

## 인수 조건
1. Given 이름 "할매순대국밥", "국밥집", "순대", When `findPlacesByName("국밥")`, Then 앞의 두 가게만 나오고 순서 규칙(같음 → 시작함 → 포함)은 지금과 같다
2. Given 2자 검색어, When 가게 이름 조회, Then 실행 계획에 `idx_restaurant_name_bigram`이 있다
3. Given 지번 "서울특별시 강남구 역삼동 1", When `findAreaGroups("역삼")`, Then 지금처럼 DONG "강남구 역삼동" 묶음이 나온다
4. Given 지번 "서울특별시 중구 명동2가 1", When `findAreaGroups("중구")`, Then GU "중구" 묶음이 나온다
5. Given 도로명 "서울특별시 마포구 와우산로 1", When `findAreaGroups("와우")`, Then ROAD "마포구 와우산로" 묶음이 나온다
6. Given 2자 검색어, When 지역 묶음 조회, Then 실행 계획에 `idx_restaurant_jibun_prefix2` 또는 `idx_restaurant_road_prefix2`가 있다
7. Given `%`, `_`, `\`가 든 2자 검색어(예 "a%"), Then 글자 그대로 찾는다 (LIKE 이스케이프와 같은 결과)
8. Given 3자 이상 검색어, Then SQL과 결과가 지금과 같다 (기존 테스트 통과)
9. Given `bigrams`, `word_prefixes2`, Then 빈 문자열·1글자·공백 여러 개에서 오류 없이 빈 배열 또는 해당 조각을 돌려준다
10. 운영: 배포 뒤 `sh loadtest/run-remote.sh search 3`의 p50이 배포 전보다 낮고, "국밥" 한 요청의 서버 처리가 100ms 이하다

## 배포 기록 (2026-12-27)
- V15 운영 빌드 2분 9초 (11:42:37 → 11:44:46). place 응답 없음 약 2.6분
- 인수 조건 10: search p50 220 → 31ms, p95 1,662 → 110ms. "국밥" 서버 처리 9~10ms
- 배포는 서버에 "실패"로 기록됐다. `pull-deploy.sh`는 시작할 때 함수를 메모리에 읽은 뒤 새 커밋으로 `git checkout`한다. 그래서 이 배포는 바뀌기 전 확인(2분)으로 돌았고, 마이그레이션이 끝나기 13초 전에 포기했다. 서비스는 새 버전으로 정상이었다

