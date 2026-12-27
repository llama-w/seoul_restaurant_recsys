-- 지도 추천 후보 표본 계산 (spec/features/place-recommend-sample.md)
-- sample_bucket = scatterKey(id) 의 위 6비트 (0~63). SpreadGrid.sampleBucket 과 같은 식이다
ALTER TABLE restaurant
    ADD COLUMN sample_bucket smallint
    GENERATED ALWAYS AS ((((id % 4294967296) * 1597334677) % 4294967296) / 67108864) STORED;

-- 단계 조건(SpreadSample)과 같은 상수를 쓴다. 쿼리도 상수로 써야 부분 인덱스를 탄다
CREATE INDEX idx_restaurant_geom_sample16 ON restaurant USING gist (geom) WHERE is_active AND sample_bucket < 4;
CREATE INDEX idx_restaurant_geom_sample64 ON restaurant USING gist (geom) WHERE is_active AND sample_bucket < 1;
