# 회원 탈퇴와 서비스 간 데이터 삭제

- 서비스: auth, place, recommend-worker, contracts, infra (gateway 설정 변경 없음: `/api/v1/auth/me` 라우트가 이미 JWT를 검증한다)
- 상태: **승인됨** (2026-12-24, 초안대로). `(추정)`은 로드맵이나 기존 스펙에 근거가 없어 새로 정한 것
- 근거: [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) R1 "계정 탈퇴". 로드맵의 Kafka 전달은 [infra-redis-streams-events.md](infra-redis-streams-events.md)에 맞춰 Redis Streams로 바꿨다
- 관련: [auth-logout-session.md](auth-logout-session.md), [place-public-lists.md](place-public-lists.md), [recommend-worker-review-events.md](recommend-worker-review-events.md)

## 목적
유저가 앱에서 직접 계정을 지우고, 세 서비스에 있는 그 유저의 데이터가 모두 삭제되게 한다 (App Store 심사 필수 요건).

## 흐름
1. 앱이 `DELETE /api/v1/auth/me`를 부른다.
2. auth가 한 트랜잭션에서 계정을 지우고 아웃박스에 한 행을 남긴 뒤 `200`을 준다. 이때 로그인과 토큰 갱신은 바로 막힌다.
3. auth 안의 릴레이가 아웃박스를 읽어 Redis 스트림 `auth.user-deleted`에 발행한다.
4. place와 recommend-worker가 각자 이벤트를 받아 자기 DB와 Redis의 데이터를 지운다.

auth 삭제는 응답 전에 끝나고, place와 recommend는 보통 몇 초 안에 따라온다. Redis가 멈춰 있어도 탈퇴는 성공하고, 복구되면 이어서 지운다.

## 지우는 데이터
| 서비스 | 대상 | 함께 하는 일 |
|---|---|---|
| auth | `refresh_token`, `users`. `user_identity`, `oauth_attempt`는 FK `CASCADE`로 함께 | 아웃박스 행 추가 |
| place | `review` (`review_tag`는 `CASCADE`) | 리뷰가 있던 음식점의 `restaurant_stat` 재집계, 커밋 뒤 타일 캐시 삭제 |
| place | `bookmark`, `user_food_preference` | |
| place | `bookmark_folder` (`bookmark_folder_item`과 그 폴더가 받은 좋아요·신고는 `CASCADE`) | 공개 리스트와 프로필은 바로 404 |
| place | 남의 폴더에 누른 `folder_like` | 좋아요 수는 매번 세므로 저절로 줄어든다 |
| place | 남의 폴더를 신고한 `folder_report` | 아래 "신고 삭제의 영향" |
| recommend | `interaction` | |
| recommend | Redis `rc:model:*:users`의 유저 벡터 | 남아 있는 모든 run에서 `HDEL` |

남는 것:
- 탈퇴한 유저 id. auth 아웃박스와 place·rc의 묘비 테이블에 숫자 id와 시각만 남는다. id는 다시 쓰이지 않는다.
- 이미 학습된 음식점 벡터. 개인별로 떼어 낼 수 없고, 다음 학습부터 그 유저가 빠진다.
- Redis 스트림 `place.review-created`의 과거 이벤트(유저 id, 음식점 id, 별점). 최근 약 1만 건만 보관되어 밀려나며 지워진다. `(추정: 따로 지우지 않아도 된다고 봄)`
- 로그와 백업. 보관 기간(7일)이 지나면 지워지고 개인정보처리방침에 적는다 (로드맵 결정).

### 신고 삭제의 영향
신고 3명이면 리스트를 숨기는데, 신고자가 탈퇴해 신고가 지워지면 숨겨졌던 리스트가 다시 보일 수 있다. 이 초안은 "모두 삭제"를 따라 **신고도 지운다**. 숨김을 유지하려면 폴더에 익명 신고 수만 더해 두는 방법이 있다 (결정 5).

## API
| 메서드 | 경로 | 로그인 | 응답 |
|---|---|---|---|
| DELETE | `/api/v1/auth/me` | 필수 | `200 {"code":200,"result":{"id":42,"deleted":true}}` |

- 토큰이 없거나 이미 탈퇴한 유저면 `401 AUTH_AUTH_REQUIRED` (`GET /me`와 같은 규칙)
- 비밀번호를 다시 묻지 않는다. 카카오 유저는 비밀번호가 없다. 확인 창은 앱이 띄운다. `(추정)`
- 유예 기간과 복구는 없다. 같은 이메일이나 카카오 계정으로 바로 다시 가입할 수 있고, 새 유저 id를 받는다. `(추정)`

## 이벤트 계약 `contracts/events/auth.user-deleted.json`
```json
{ "eventId": "uuid", "occurredAt": "2026-12-24T01:00:00Z", "userId": 42, "requestId": "gw-1" }
```
- 스트림 키는 이벤트 이름, 필드는 `payload` 하나 (기존 규칙). `requestId`만 선택이다.
- `MAXLEN`을 두지 않는다. 잘리면 삭제가 빠지고, 탈퇴는 건수가 적어 메모리 부담이 없다. `(추정)`
- 소비자 그룹은 `place`와 `recommend-worker` 둘이다.

## auth
- Alembic `0005`: `user_deletion_outbox(id, event_id uuid UNIQUE, user_id, request_id, occurred_at, published_at NULL)`
- 삭제 순서는 `refresh_token`, `oauth_attempt`, `users`다. 갱신과 카카오 토큰 교환은 자기 행을 잠근 뒤 `users`를 FK로 확인하므로, `users`부터 지우면 동시 요청과 교착된다.
- 로그인·갱신·카카오 토큰 교환이 탈퇴와 겹쳐 유저 행이 사라졌으면 500이 아니라 각 API의 기존 401로 답한다.
- 릴레이는 앱 lifespan에서 도는 비동기 작업이다. 1초마다 `published_at IS NULL`을 `FOR UPDATE SKIP LOCKED`로 읽어 `XADD`하고 `published_at`을 채운다. 실패하면 WARN을 남기고 다음 주기에 다시 한다. 중복 발행은 소비자가 견딘다.
- 새 설정 `AUTH_REDIS_URL`, 새 의존성 `redis`(redis-py). `/health/ready`에는 Redis를 넣지 않는다. Redis가 멈춰도 로그인은 되어야 한다.
- 발행한 행도 지우지 않는다. Redis가 죽어 최근 1초의 스트림을 잃으면 `published_at`을 비워 다시 보낼 수 있다.

## place
- Flyway `deleted_user(user_id PK, deleted_at)` 묘비 테이블. 번호는 구현할 때 `develop`의 다음 번호로 한다(지금 기준 V10).
- 첫 이벤트 소비자다 (`adapter/in/messaging`). 1초마다 블로킹 없이 `XREADGROUP`한다. 지금 Redis 명령 타임아웃이 200ms라 블로킹 읽기를 쓰지 않는다.
- 삭제는 한 트랜잭션이다: 유저 잠금 → 묘비 추가 → 리뷰가 있는 음식점을 id 순으로 잠금 → 삭제 → 통계 재집계. 커밋 뒤 타일 캐시를 지우고 `XACK`한다.
- **탈퇴 뒤 쓰기 차단**: 남은 액세스 토큰(최대 15분)으로 쓰기가 오면 `401 PLACE_AUTH_REQUIRED`. 대상은 리뷰, 즐겨찾기, 폴더, 취향, 좋아요, 신고다.
  - 쓰기는 유저별 advisory lock을 공유 모드로 잡고 묘비를 확인한다. 삭제는 같은 락을 배타 모드로 잡는다. 확인과 저장 사이에 삭제가 끼어들어 데이터가 남는 일을 막는다.
  - 조회는 막지 않는다. 지워진 뒤라 빈 결과가 나온다.

## recommend
- Alembic `0003`: 묘비 테이블 `deleted_user(user_id PK, deleted_at)`
- 같은 worker 프로세스가 `auth.user-deleted`도 읽는다. 새 컨테이너는 없다. 묘비 추가와 `interaction` 삭제를 한 트랜잭션으로 하고, 이어서 모든 run의 유저 벡터를 지운다.
- 늦게 온 리뷰 이벤트: 묘비가 있으면 저장도 fold-in도 하지 않고 `review event skipped`(`reason=deleted-user`)를 남긴 뒤 확인한다. 두 이벤트는 worker 안의 락 하나로 차례대로 처리한다 (worker는 1개라는 기존 전제).
- 학습 배치: 탈퇴 전에 읽은 데이터로 학습하면 유저 벡터가 되살아날 수 있다. 벡터를 다 쓴 뒤, 서빙 run을 바꾸기 전에 묘비의 유저를 새 run에서 지운다.

## 소비 실패 처리 (두 소비자 공통)
| 상황 | 처리 |
|---|---|
| DB·Redis 연결 오류 | 확인하지 않고 다시. worker는 1~30초 백오프, place는 DB 오류면 아래와 같이 60초마다 |
| 그 밖의 예외 | `ERROR user deletion failed`, 확인하지 않는다. 60초마다(worker는 최대 2분) 다시 시도하고 다음 이벤트는 계속 처리한다. 리뷰 이벤트처럼 3회 뒤 버리지 않는다 |
| 파싱 실패 | `ERROR`, 확인하고 건너뜀 |
| 같은 이벤트가 다시 옴 | 결과가 같다. 성공으로 확인 |

성공하면 `INFO user data deleted`(`eventId`, `userId`, `lagMs`)를 남긴다.

## 인수 조건
### auth
- [ ] Given 이메일 유저와 카카오 유저 When 탈퇴 Then 200이고 네 테이블에 그 유저의 행이 없으며 아웃박스에 1행이 있다
- [ ] Given 탈퇴한 유저 When 로그인, 갱신, `GET /me`, 다시 탈퇴 Then 모두 401
- [ ] Given 토큰 없음 또는 위조한 `X-User-Id`(gateway) When 탈퇴 Then 401이고 아무것도 지워지지 않는다
- [ ] Given 아웃박스 저장이 실패 Then 계정도 지워지지 않는다
- [ ] Given 탈퇴와 갱신이 동시에 옴 Then 교착이나 500이 없고, 끝난 뒤 쓸 수 있는 리프레시 토큰이 없다
- [ ] Given Redis가 멈춤 When 탈퇴 Then 200. Redis가 돌아오면 이벤트가 발행되고 계약 스키마를 통과한다
- [ ] Given 탈퇴한 이메일·카카오 계정 When 다시 가입 Then 새 id로 가입된다

### place
- [ ] Given 유저 A, B가 리뷰·즐겨찾기·폴더·취향·좋아요·신고를 가짐 When A의 이벤트를 처리 Then A의 행은 모두 없고 B의 행은 그대로다 (A의 폴더에 B가 남긴 좋아요·신고는 폴더와 함께 사라진다)
- [ ] Given A와 B가 같은 음식점에 리뷰 When A 삭제 Then `review_count`와 `rating_avg`가 B 기준으로 바뀌고 그 타일 캐시가 비워진다. A만 리뷰했다면 0건, 평균 NULL
- [ ] Given A의 공개 리스트 When A 삭제 Then 목록에 없고 상세와 프로필은 404
- [ ] Given 탈퇴 처리된 A의 유효한 액세스 토큰 When 위 여섯 가지 쓰기 Then 모두 `401 PLACE_AUTH_REQUIRED`이고 행이 생기지 않는다
- [ ] Given 쓰기와 삭제가 동시에 실행 Then 끝난 뒤 A의 행이 없다
- [ ] Given 같은 이벤트 2번, 확인 못 한 이벤트가 남은 재기동 Then 오류 없이 처리되고 미확인 수가 0
- [ ] Given 삭제가 예외로 실패 Then 확인되지 않고, 다음 이벤트는 처리되며, 재시도에서 성공한다

### recommend
- [ ] Given A의 `interaction`과 두 run의 유저 벡터 When 이벤트 처리 Then 모두 사라지고 B의 것은 그대로다
- [ ] Given A 삭제 뒤 도착한 A의 리뷰 이벤트 Then 행도 벡터도 생기지 않고 `reason=deleted-user`로 확인된다
- [ ] Given 학습이 데이터를 읽은 뒤 A가 탈퇴 When 학습이 끝남 Then 새 run에 A의 벡터가 없다
- [ ] Given 같은 이벤트 2번 Then 결과가 같다

### 계약·종단
- [ ] `auth.user-deleted.json`의 예시가 스키마를 통과하고, 발행자와 두 소비자의 테스트가 이 파일을 쓴다
- [ ] `infra/e2e/account_deletion.sh`: 가입 → 리뷰·즐겨찾기·공개 폴더 → 탈퇴 → 15초 안에 세 DB와 Redis에 그 유저의 데이터가 없다

## 비범위
- iOS 탈퇴 화면과 서버 로그아웃 연동 (이 API가 병합된 뒤 후속 작업)
- 카카오 연결 해제(unlink). 지금 카카오 토큰을 저장하지 않아 관리자 키가 새로 필요하다. 카카오 정책상 필수인지는 출시 전에 확인한다
- 리프레시 재사용 감지, 호출 제한, `meta/app` (R1의 다른 항목), 심사용 데모 계정 재생성
- 탈퇴 사유 수집, 탈퇴 유예와 복구, 데이터 내려받기

## 결정 사항
| # | 결정 (추천) | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | 아웃박스 + Redis Streams | 커밋과 발행 사이에 죽어도 삭제가 빠지지 않는다. 리뷰 이벤트는 유실을 허용하지만 개인정보 삭제는 허용할 수 없다 | 커밋 뒤 바로 `XADD`(유실 가능), auth가 두 서비스를 HTTP로 호출(한쪽이 멈추면 탈퇴도 실패하거나 재시도 코드를 따로 써야 함) |
| 2 | 즉시 완전 삭제 | 심사 요건에 맞고 상태가 단순하다 | 비활성화 뒤 N일 후 삭제 |
| 3 | 묘비 테이블을 place와 rc에 각각 | 남은 액세스 토큰과 늦은 이벤트가 데이터를 되살리지 못한다. 서비스끼리 DB를 읽지 않는다 | gateway에서 토큰 차단(Kong이 상태를 가져야 함) |
| 4 | 실패한 삭제 이벤트는 버리지 않는다 | 조용히 빠지면 개인정보가 남는다 | 리뷰 이벤트처럼 3회 뒤 건너뜀 |
| 5 | 탈퇴자가 한 신고도 삭제 | "그 유저의 데이터를 모두 삭제"에 가장 충실하다 | 폴더에 익명 신고 수만 남겨 숨김을 유지 |
