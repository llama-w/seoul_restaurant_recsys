-- 서비스별 데이터베이스. 다른 서비스 DB는 조회하지 않는다.
-- (개발용 계정 postgres/postgres 공통. 운영에서는 서비스별 롤로 분리한다)
CREATE DATABASE auth;
CREATE DATABASE place;
CREATE DATABASE rc;

\connect place
CREATE EXTENSION IF NOT EXISTS postgis;
