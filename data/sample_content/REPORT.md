# 샘플 콘텐츠 출처 리포트

> 이 데이터는 **합성 데이터**다. 실제 사용자가 만든 리스트가 아니다. 포트폴리오 시연을 위해 `data/sample_content`가 규칙으로 만들었다. 생성 규칙은 [data-sample-content.md](../../spec/features/data-sample-content.md)에 있다.

## 실행 정보
| 항목 | 값 |
|---|---|
| 실행 시각 | 2026-12-27 18:30 KST |
| 코드 커밋 | `b59ce98` |
| 인자 | `--seed 42 --users 1000 --lists 2000` |
| 가짜 사용자 id 범위 | 34 ~ 1033 |

## 생성 규칙
- 가짜 사용자: `auth.users.is_synthetic = true`. 이메일·비밀번호·소셜 연결이 없어 로그인할 수 없다
- 동네: 서울 25개 구마다 한 곳, 중심 반경 1,500m 안 활성 음식점. 리스트를 동네에 고르게 나눈다
- 리스트: 동네 하나와 테마 하나(20종)를 고르고, 테마 업종 가게 5~15곳을 담는다. 모두 공개
- 좋아요: 리스트당 평균 10개를 파레토 분포로 쏠리게 나눈다. 주인은 누르지 않는다
- 날짜: 2026-01-01 ~ 2026-12-26 (KST)에 고르게. 담은 시각과 좋아요는 리스트 생성 이후
- 같은 seed와 같은 음식점 집합이면 같은 데이터가 나온다 (테스트로 확인)

## 건수
| 항목 | 건수 |
|---|---|
| 가짜 사용자 | 1,000 |
| 리스트 | 2,000 |
| 담은 가게 | 20,094 |
| 좋아요 | 19,996 |

## 분포
- 리스트당 가게 수: 최소 5, 중앙값 10, 최대 15
- 리스트당 좋아요: 최소 3, 중앙값 5, 최대 474

### 구별 리스트 수
| 구 | 동네 | 리스트 |
|---|---|---|
| 금천구 | 가산 | 80 |
| 광진구 | 건대 | 80 |
| 노원구 | 공릉 | 80 |
| 강서구 | 마곡 | 80 |
| 양천구 | 목동 | 80 |
| 영등포구 | 문래 | 80 |
| 중랑구 | 상봉 | 80 |
| 강북구 | 수유 | 80 |
| 서대문구 | 신촌 | 80 |
| 도봉구 | 창동 | 80 |
| 강동구 | 천호 | 80 |
| 동대문구 | 회기 | 80 |
| 동작구 | 노량진 | 80 |
| 성동구 | 성수동 | 80 |
| 구로구 | 신도림 | 80 |
| 마포구 | 연남동 | 80 |
| 은평구 | 연신내 | 80 |
| 중구 | 을지로 | 80 |
| 용산구 | 이태원 | 80 |
| 종로구 | 익선동 | 80 |
| 강남구 | 가로수길 | 80 |
| 관악구 | 샤로수길 | 80 |
| 서초구 | 서래마을 | 80 |
| 성북구 | 성신여대 | 80 |
| 송파구 | 송리단길 | 80 |

### 월별 리스트 생성 수
| 월 | 리스트 |
|---|---|
| 2026-01 | 166 |
| 2026-02 | 176 |
| 2026-03 | 171 |
| 2026-04 | 161 |
| 2026-05 | 165 |
| 2026-06 | 176 |
| 2026-07 | 174 |
| 2026-08 | 157 |
| 2026-09 | 187 |
| 2026-10 | 171 |
| 2026-11 | 170 |
| 2026-12 | 126 |

### 좋아요 상위 10개 리스트
| 리스트 | 좋아요 |
|---|---|
| 👯 성수동 친구랑 가기 | 474 |
| ⭐ 이태원 단골집 | 367 |
| 💕 건대 데이트 코스 | 281 |
| 🍝 샤로수길 파스타 양식 | 270 |
| 🥐 연신내 주말 브런치 | 269 |
| 👯 성수동 친구랑 가기 | 233 |
| 🍚 서래마을 혼밥 맛집 | 217 |
| 🍱 신도림 점심 맛집 | 192 |
| 💕 상봉 데이트 코스 | 185 |
| 🍻 샤로수길 술 한잔 | 179 |

## 검증 SQL
운영 DB에서 아래를 실행하면 위 건수와 같아야 한다. `:first_id`, `:last_id`는 auth 쿼리 결과의 min, max 다.

```sql
-- auth DB
SELECT count(*), min(id), max(id) FROM users WHERE is_synthetic;
-- place DB
SELECT count(*) FROM bookmark_folder WHERE user_id BETWEEN :first_id AND :last_id;
SELECT count(*) FROM bookmark_folder_item i JOIN bookmark_folder f ON f.id = i.folder_id WHERE f.user_id BETWEEN :first_id AND :last_id;
SELECT count(*) FROM folder_like WHERE user_id BETWEEN :first_id AND :last_id;
SELECT split_part(name, ' ', 1) AS district, count(*) FROM bookmark_folder WHERE user_id BETWEEN :first_id AND :last_id GROUP BY 1 ORDER BY 1;
SELECT to_char(created_at AT TIME ZONE 'Asia/Seoul', 'YYYY-MM') AS month, count(*) FROM bookmark_folder WHERE user_id BETWEEN :first_id AND :last_id GROUP BY 1 ORDER BY 1;
```
