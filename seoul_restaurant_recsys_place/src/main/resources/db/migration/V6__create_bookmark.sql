-- 즐겨찾기 (spec/features/place-bookmarks.md). user_id 는 auth 소유라 FK 가 없다 (review 와 같음)
-- 문 닫은 가게의 행도 남긴다 (목록에서만 뺀다). 한 사람 500곳 상한은 저장할 때 유저별 advisory lock 으로 지킨다
CREATE TABLE bookmark (
    user_id bigint NOT NULL,
    restaurant_id bigint NOT NULL REFERENCES restaurant (id),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, restaurant_id)
);

-- 목록: 최근 저장 순
CREATE INDEX idx_bookmark_user_created ON bookmark (user_id, created_at DESC);
