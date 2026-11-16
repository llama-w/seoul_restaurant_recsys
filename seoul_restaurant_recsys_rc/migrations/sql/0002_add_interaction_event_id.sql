-- 리뷰 이벤트 소비 멱등성 키. 합성 행은 NULL (PostgreSQL 유일 인덱스는 NULL 끼리 충돌하지 않는다).
-- Alembic 리비전(0002_add_interaction_event_id)과 통합 테스트 픽스처가 같은 파일을 읽는다.
-- 주의: 리비전이 드라이버로 직접 실행하므로 이 파일에 퍼센트 기호를 쓰지 않는다.

ALTER TABLE public.interaction ADD COLUMN IF NOT EXISTS event_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS uq_interaction_event_id ON public.interaction (event_id);
