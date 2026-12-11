-- 주소·역·가게 검색 (spec/features/place-location-search.md): LIKE '%검색어%'를 trigram GIN 인덱스로 찾는다.
-- 2글자 검색어처럼 trigram이 없으면 인덱스를 못 타고 seq scan 이 된다 (실측 수십 ms, 목표 안).
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX idx_restaurant_name_trgm ON restaurant USING gin (name gin_trgm_ops);
CREATE INDEX idx_restaurant_road_address_trgm ON restaurant USING gin (road_address gin_trgm_ops);
CREATE INDEX idx_restaurant_jibun_address_trgm ON restaurant USING gin (jibun_address gin_trgm_ops);
