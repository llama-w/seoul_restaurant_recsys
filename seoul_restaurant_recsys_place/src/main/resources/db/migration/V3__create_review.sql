CREATE TABLE review (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    restaurant_id bigint NOT NULL REFERENCES restaurant (id),
    user_id bigint NOT NULL,
    rating smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
    content text NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_review_user_restaurant UNIQUE (user_id, restaurant_id)
);

CREATE INDEX idx_review_restaurant ON review (restaurant_id);
CREATE INDEX idx_review_user_created ON review (user_id, created_at);
