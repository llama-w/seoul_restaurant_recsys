-- 리뷰 선택 버튼 (spec/features/place-review-tags.md). 코드 검증은 앱(ReviewTag)이 한다
CREATE TABLE review_tag (
    review_id bigint NOT NULL REFERENCES review (id) ON DELETE CASCADE,
    tag varchar(20) NOT NULL,
    PRIMARY KEY (review_id, tag)
);
