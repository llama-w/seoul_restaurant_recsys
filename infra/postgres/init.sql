CREATE EXTENSION IF NOT EXISTS postgis;

-- 서비스별 스키마 분리. 다른 서비스 스키마의 테이블은 조인하지 않는다.
CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS place;
CREATE SCHEMA IF NOT EXISTS recommend;
