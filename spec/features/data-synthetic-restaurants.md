# 합성 음식점 시드 생성기

- 서비스: data (`data/`)
- 관련 일차: 1일차 (실데이터 확보 전까지의 대체 데이터)
- 상태: 승인됨 (구현 완료)

## 목적
실데이터가 없어도 `place` DB에 서울 범위의 음식점을 채워서, bbox 조회 데모와 부하 테스트(응답 시간 측정)를 할 수 있게 한다. 실데이터가 확보되면 같은 테이블에 `source`만 달리해서 적재한다 ([db-design.md](../plan/db-design.md)의 소스 독립 설계).

## 동작
- CLI: `uv run python -m seed_restaurants --count 50000 --seed 42`
- `random.Random(seed)`로 음식점을 생성하고 `place.restaurant`에 upsert한다 (`source = 'synthetic'`, `source_id = 'syn-000001'`부터 순번)
- 같은 `seed`와 `count`면 항상 같은 결과를 만든다 (재현성)
- 좌표: 서울 범위(경도 126.76~127.18, 위도 37.43~37.70) 안에서 **핫스팟 중심 가우시안 혼합**으로 생성. 핫스팟은 강남, 홍대, 종로, 여의도 등 약 18곳과 가중치를 코드에 상수로 둔다. 점의 약 10%는 외곽을 채우는 **서울 범위 균등 배경 분포**에서 뽑는다 (핫스팟만 쓰면 외곽이 비어 보이기 때문). 범위를 벗어난 점은 다시 뽑는다
- 업종(`category_code`): `place.category`의 10개 코드를 현실적인 가중치로 뽑는다 (한식 최다, 카페/치킨/주점 다음 등). `raw_category`에는 합성임을 표시하는 값(`SYN_<code>`)을 넣는다
- 이름: 지역/수식어 + 업종 명사 + 순번 조합으로 중복 없이 생성 (예: `홍대 정든 한식당 17`). 현실감은 목표가 아니다
- 영업 상태: 약 5%를 `is_active = false`로 둔다
- 주소는 비워 둔다 (`NULL`)
- 연결 정보는 환경변수(`PLACE_DB_URL` 또는 `POSTGRES_*`)에서 읽는다. 기본은 compose의 `place` DB
- 실행 결과로 적재 건수를 출력한다

## 인수 조건
- [ ] Given 같은 `seed`와 `count` When 두 번 생성하면 Then 결과가 완전히 같다
- [ ] Given `count = N` When 생성하면 Then 정확히 N개이고 `source_id`가 모두 유일하다
- [ ] Given 생성된 모든 점 Then 서울 범위(경도 126.76~127.18, 위도 37.43~37.70) 안에 있다
- [ ] Given 생성된 모든 음식점 Then `category_code`가 `place.category`의 코드 중 하나다
- [ ] Given `count`가 충분히 클 때 Then 한식 비중이 가장 크고, 핫스팟 근처 밀도가 외곽보다 높다 (통계 검증, 허용 오차 포함)
- [ ] Given `count = 10000` When 생성하면 Then 비활성 비율이 약 5%(±1%p)다
- [ ] Given 빈 `place` DB When 적재하면 Then `restaurant`에 N건이 들어가고 `geom`이 SRID 4326 점이다
- [ ] Given 이미 적재된 상태 When 같은 인자로 다시 적재하면 Then 건수가 늘지 않는다 (멱등)
- [ ] Given 적재 후 When place API로 서울 전체 bbox를 조회하면 Then 활성 음식점이 `limit`만큼 반환된다 (종단 확인)

## 구현 범위
- `data/`를 uv 프로젝트로 구성 (`pyproject.toml`, `app` 레이아웃은 쓰지 않고 `seed_restaurants/` 패키지)
- 순수 생성 함수(`generate_restaurants(count, seed)`)와 적재 코드(DB 접속)를 분리한다. 생성 함수는 DB 없이 단위 테스트한다
- 적재 테스트는 Testcontainers(PostGIS)에 place의 Flyway `V1` SQL을 적용해서 검증한다 (스키마 단일 출처 유지)
- 의존성: `psycopg[binary]`, 테스트용 `testcontainers[postgres]`, `pytest`, `ruff`
- CI(`ci-python`)에 `data` 프로젝트를 매트릭스로 추가한다

## 비범위
- 실데이터 적재 (소상공인 상가정보, 서울시 인허가 정보 등은 별도 스펙)
- 합성 유저, 리뷰, 이벤트 생성과 `restaurant_stat` 계산 (2일차 생성기에서 리뷰와 함께 만들고 재집계한다)
- 서울 행정구역 경계 폴리곤 기반 필터 (범위는 bbox 근사이며 한강, 경기도 일부가 섞일 수 있음)
- 대량(100만 건) 적재 최적화. 필요해지면 `COPY`로 바꾼다

## 결정 사항 (승인 필요)
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 기본 규모 50,000건 | 서울 전체 bbox 조회와 인덱스 효과를 보이기에 충분하고 몇 초 안에 적재됨. 부하 테스트 때 `--count`로 확대 | 1만 건(수치가 약함), 처음부터 100만 건 |
| 핫스팟 혼합 분포 | 줌아웃 시 밀집/희소 지역이 생겨야 인기순 상위 N개의 쏠림 문제를 재현할 수 있음 | 균등 랜덤(현실과 달라 데모와 측정이 무의미) |
| `restaurant_stat`은 여기서 만들지 않음 | 통계는 `review`에서 파생되는 값이라 출처를 하나로 유지. 2일차 리뷰 생성기가 재집계 | 지금 Zipf 분포로 미리 채움 (나중에 덮어써야 하고 출처가 둘이 됨) |
| 적재는 upsert | 같은 인자로 다시 돌려도 멱등 | 매번 truncate 후 insert |
| 스키마 단일 출처는 place의 Flyway | data는 스키마를 정의하지 않고 사용만 함 | data에 별도 DDL 복제 |
| Python(`psycopg`) 적재 | 기획서의 `data/` 방향, 2일차 생성기와 같은 프로젝트로 확장 | SQL 스크립트(재현성과 테스트가 약함) |

## 열린 질문
- (결정됨) 기본 건수 5만 건
- (결정됨) 핫스팟 약 18곳 + 외곽 균등 배경 10%를 코드 상수로 둔다
