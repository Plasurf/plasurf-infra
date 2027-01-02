#!/bin/sh
# 로컬 DB에 관리자 API 계정을 만든다. 이미 있으면 비밀번호만 맞춘다.
# 데이터 볼륨을 처음 만들 때만 도는 initdb와 달리 매번 실행하므로 기존 볼륨에도 적용된다.
# 테이블 권한은 이어서 실행하는 마이그레이션의 afterMigrate__zz_service_role_grants.sql이 준다.
set -eu

psql -X -q -v ON_ERROR_STOP=1 -v password="$PLASURF_ADMIN_PASSWORD" <<'SQL'
SELECT 'CREATE ROLE plasurf_admin LOGIN' WHERE to_regrole('plasurf_admin') IS NULL \gexec
ALTER ROLE plasurf_admin PASSWORD :'password';
SQL
