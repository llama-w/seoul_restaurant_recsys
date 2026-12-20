-- 공개 리스트의 좋아요와 신고 (spec/features/place-public-lists.md). user_id 는 auth 소유라 FK 가 없다
-- 좋아요 수는 저장하지 않고 센다
CREATE TABLE folder_like (
    folder_id bigint NOT NULL REFERENCES bookmark_folder (id) ON DELETE CASCADE,
    user_id bigint NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (folder_id, user_id)
);

-- 이번 주 TOP 10 은 최근 7일 좋아요만 읽는다
CREATE INDEX idx_folder_like_created ON folder_like (created_at);

CREATE TABLE folder_report (
    folder_id bigint NOT NULL REFERENCES bookmark_folder (id) ON DELETE CASCADE,
    user_id bigint NOT NULL,
    reason varchar(200),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (folder_id, user_id)
);
