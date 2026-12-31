# shellcheck shell=bash
# plasurf_admin의 테이블 권한을 확인한다. 테이블을 추가하면 권한 없는 테이블 목록도 검토한다.

sql -c "CREATE ROLE plasurf_admin LOGIN"
migrate

A="SET ROLE plasurf_admin;"
equals "관리자 권한 없는 테이블" "account_consents,account_location_consents,account_purge_jobs,consent_document_versions,email_verifications,flyway_schema_history,follow_requests,follows,member_oauth_requests,member_refresh_tokens,member_sessions,notifications,oauth_identities,password_credentials,place_region_lookups,post_creation_keys,profile_blocks,profile_username_reservations,sgis_daily_usage,signup_sessions" <<<"SELECT string_agg(relname,',' ORDER BY relname) FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r' AND NOT has_table_privilege('plasurf_admin',oid,'SELECT,INSERT,UPDATE,DELETE')"
for statement in \
  "UPDATE reports SET reason_code='SPAM'" \
  "DELETE FROM reports" \
  "UPDATE accounts SET status='ACTIVE'" \
  "DELETE FROM posts" \
  "DELETE FROM moderation_actions" \
  "UPDATE audit_outbox SET published_at=now()" \
  "UPDATE media_deletion_jobs SET status='RUNNING'" \
  "SELECT 1 FROM password_credentials" \
  "SELECT 1 FROM member_sessions" \
  "SELECT end_deleted_target_restriction('POST',gen_random_uuid())" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$A $statement"
done
equals "UPDATE를 허용한 회원 자료의 컬럼" "posts.id,profile_places.id,profiles.id,reports.id" <<<"SELECT string_agg(table_name||'.'||column_name,',' ORDER BY table_name,column_name) FROM information_schema.column_privileges WHERE grantee='plasurf_admin' AND privilege_type='UPDATE' AND table_name IN ('accounts','profiles','profile_places','posts','media','profile_place_photos','post_photos','reports','report_snapshots','place_external_ids','place_category_mappings')"
equals "신고 FOR SHARE 잠금" "0" <<<"$A SELECT count(*) FROM (SELECT id FROM reports FOR SHARE) r"
equals "분류 등록·수정·삭제" "3" <<<"$A INSERT INTO place_labels(id,code,name,type,created_at,updated_at) VALUES (gen_random_uuid(),'zz','z','menu',now(),now()); UPDATE place_labels SET name='y' WHERE code='zz'; DELETE FROM place_labels WHERE code='zz'; SELECT 3"
