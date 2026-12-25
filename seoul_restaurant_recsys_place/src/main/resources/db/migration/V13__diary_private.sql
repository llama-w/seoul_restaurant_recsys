-- spec/features/front-visit-diary.md "공개 일기 없애기".
-- 일기는 항상 비공개 (2026-12-25 사용자 결정). 공개 여부 열과 가게 공개 일기 인덱스를 지운다. 일기 행은 그대로 남는다.
DROP INDEX idx_review_restaurant_public_visit;
ALTER TABLE review DROP CONSTRAINT ck_review_visibility;
ALTER TABLE review DROP COLUMN visibility;
