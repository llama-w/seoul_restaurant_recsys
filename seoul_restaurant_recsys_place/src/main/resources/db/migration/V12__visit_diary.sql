-- 맛집 일기 (spec/features/place-visit-diary.md): 같은 가게에 여러 편, 간 날짜, 공개 여부
ALTER TABLE review ADD COLUMN visited_on date;
ALTER TABLE review ADD COLUMN visibility varchar(10);

-- 기존 리뷰는 남에게 보이는 글로 썼으므로 공개 일기로 옮긴다. 간 날짜는 쓴 날(한국 시간)이다
UPDATE review SET visited_on = (created_at AT TIME ZONE 'Asia/Seoul')::date, visibility = 'PUBLIC';

ALTER TABLE review ALTER COLUMN visited_on SET NOT NULL;
ALTER TABLE review ALTER COLUMN visibility SET NOT NULL;
ALTER TABLE review ALTER COLUMN visibility SET DEFAULT 'PRIVATE';
ALTER TABLE review ADD CONSTRAINT ck_review_visibility CHECK (visibility IN ('PRIVATE', 'PUBLIC'));

ALTER TABLE review DROP CONSTRAINT uq_review_user_restaurant;
DROP INDEX idx_review_user_created;

-- 반영 별점 찾기 (사람·가게마다 최근 1개)
CREATE INDEX idx_review_user_restaurant_visit ON review (user_id, restaurant_id, visited_on DESC, id DESC);
-- 내 일기 목록
CREATE INDEX idx_review_user_visit ON review (user_id, visited_on DESC, id DESC);
-- 가게의 공개 일기 목록
CREATE INDEX idx_review_restaurant_public_visit ON review (restaurant_id, visited_on DESC, id DESC) WHERE visibility = 'PUBLIC';
