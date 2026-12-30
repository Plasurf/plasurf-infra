# shellcheck shell=bash
# plasurf_member의 테이블 권한을 확인한다. 테이블을 추가하면 권한 없는 테이블 목록도 검토한다.

GRANTED="SELECT count(*) FROM information_schema.role_table_grants WHERE grantee='plasurf_member' AND table_name='accounts'"

migrate -target=5
equals "V5까지만 적용하면 건너뜀" "0" <<<"$GRANTED"
migrate
equals "최신 버전에서 권한 부여" "4" <<<"$GRANTED"
sql -c "REVOKE ALL ON ALL TABLES IN SCHEMA public FROM plasurf_member"
migrate
equals "다시 실행하면 권한 복구" "4" <<<"$GRANTED"

equals "권한 없는 테이블" "admin_account_tokens,admin_accounts,admin_role_assignments,admin_roles,admin_sessions,flyway_schema_history,place_region_lookups,sgis_daily_usage" <<<"SELECT string_agg(relname,',' ORDER BY relname) FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r' AND NOT has_table_privilege('plasurf_member',oid,'SELECT,INSERT,UPDATE,DELETE')"

A="SET ROLE plasurf_member;"
for statement in \
  "DELETE FROM places" \
  "UPDATE consent_document_versions SET title='x'" \
  "UPDATE media_deletion_jobs SET status='RUNNING'" \
  "DELETE FROM audit_outbox" \
  "INSERT INTO account_purge_jobs DEFAULT VALUES" \
  "SELECT 1 FROM admin_accounts" \
  "TRUNCATE posts" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$A $statement"
done
rejects "로그인 집계의 ADMIN 행 거절" "row-level security" <<<"$A INSERT INTO login_throttles(realm,scope_type,scope_key,window_started_at,failure_count,last_failed_at,expires_at) VALUES ('ADMIN','ACCOUNT','a',now(),1,now(),now())"
