# shellcheck shell=bash
# plasurf_worker의 감사 이벤트, 파일 삭제, 만료 정리, 계정 파기와 SGIS 조회 권한을 확인한다. 처리 흐름은 jobs/worker/tests/run.sh가 확인한다.

sql -c "CREATE ROLE plasurf_worker LOGIN"
migrate
sql -c "INSERT INTO audit_outbox(event_id,event_type,payload,occurred_at,next_attempt_at) VALUES ('00000000-0000-0000-0000-000000000001','ACCOUNT_PURGED','{}',now(),now())"
sql -c "INSERT INTO media_deletion_jobs(id,object_key,bucket_code,status,created_at,updated_at) VALUES (uuidv7(),'k','media','QUEUED',now(),now())"

W="SET ROLE plasurf_worker;"
equals "worker의 테이블 권한은 이것뿐" "account_consents:DELETE,account_consents:SELECT,account_location_consents:DELETE,account_location_consents:SELECT,account_purge_jobs:INSERT,account_purge_jobs:SELECT,admin_account_tokens:DELETE,admin_account_tokens:SELECT,admin_sessions:DELETE,admin_sessions:SELECT,audit_outbox:DELETE,audit_outbox:INSERT,audit_outbox:SELECT,email_verifications:DELETE,email_verifications:SELECT,follow_requests:DELETE,follow_requests:SELECT,follows:DELETE,follows:SELECT,login_throttles:DELETE,login_throttles:SELECT,media:SELECT,media_deletion_jobs:INSERT,media_deletion_jobs:SELECT,member_oauth_requests:DELETE,member_oauth_requests:SELECT,member_refresh_tokens:DELETE,member_refresh_tokens:SELECT,member_sessions:DELETE,member_sessions:SELECT,moderation_action_reports:DELETE,moderation_action_reports:SELECT,moderation_actions:DELETE,moderation_actions:SELECT,notifications:DELETE,notifications:SELECT,oauth_identities:DELETE,password_credentials:DELETE,password_reset_requests:DELETE,password_reset_requests:SELECT,place_photo_uploads:SELECT,place_region_lookups:DELETE,place_region_lookups:INSERT,place_region_lookups:SELECT,place_region_lookups:UPDATE,post_creation_keys:DELETE,post_creation_keys:SELECT,post_photos:DELETE,posts:DELETE,profile_blocks:DELETE,profile_blocks:SELECT,profile_place_photos:DELETE,profile_places:DELETE,profile_username_reservations:DELETE,profile_username_reservations:INSERT,profile_username_reservations:SELECT,report_snapshots:DELETE,report_snapshots:SELECT,reports:DELETE,reports:SELECT,sgis_daily_usage:INSERT,sgis_daily_usage:SELECT,sgis_daily_usage:UPDATE,signup_sessions:DELETE,signup_sessions:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name COLLATE \"C\",privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_worker'"
equals "바꿀 수 있는 컬럼은 처리 상태, 파기할 식별 정보와 잠금용 id뿐" "account_purge_jobs:attempt_count,account_purge_jobs:claim_token,account_purge_jobs:completed_at,account_purge_jobs:db_cleanup_completed_at,account_purge_jobs:last_error_code,account_purge_jobs:lease_until,account_purge_jobs:next_attempt_at,account_purge_jobs:status,account_purge_jobs:updated_at,accounts:email,accounts:email_verified_at,accounts:status,accounts:updated_at,accounts:withdrawn_at,audit_outbox:attempt_count,audit_outbox:claim_token,audit_outbox:lease_until,audit_outbox:next_attempt_at,audit_outbox:published_at,media:error_code,media:source_storage_key,media:status,media:updated_at,media_deletion_jobs:attempt_count,media_deletion_jobs:claim_token,media_deletion_jobs:completed_at,media_deletion_jobs:last_error_code,media_deletion_jobs:lease_until,media_deletion_jobs:next_attempt_at,media_deletion_jobs:status,media_deletion_jobs:updated_at,place_photo_uploads:display_storage_key,place_photo_uploads:error_code,place_photo_uploads:source_storage_key,place_photo_uploads:status,place_region_lookups:admin_location_changed_at,place_region_lookups:attempt_count,place_region_lookups:created_at,place_region_lookups:last_error_code,place_region_lookups:latitude,place_region_lookups:longitude,place_region_lookups:next_attempt_at,place_region_lookups:place_id,place_region_lookups:status,place_region_lookups:updated_at,places:eupmyeondong,places:sido,places:sigungu,places:sigungu_code,profile_username_reservations:reserved_until,profiles:bio,profiles:deleted_at,profiles:is_default,profiles:nickname,profiles:photo_media_id,profiles:status,profiles:updated_at,profiles:username,profiles:visibility,report_snapshots:id,reports:id,sgis_daily_usage:call_count,sgis_daily_usage:created_at,sgis_daily_usage:stop_reason,sgis_daily_usage:stopped_at,sgis_daily_usage:updated_at,sgis_daily_usage:usage_date" <<<"SELECT string_agg(table_name||':'||column_name,',' ORDER BY table_name COLLATE \"C\",column_name COLLATE \"C\") FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='UPDATE'"
equals "행 잠금 뒤 전송 완료 기록" "t" <<<"$W BEGIN; SELECT event_id FROM audit_outbox FOR UPDATE SKIP LOCKED; UPDATE audit_outbox SET published_at=now(), lease_until=NULL, claim_token=NULL; COMMIT; SELECT published_at IS NOT NULL FROM audit_outbox"
equals "행 잠금 뒤 삭제 완료 기록" "COMPLETED" <<<"$W BEGIN; SELECT id FROM media_deletion_jobs FOR UPDATE SKIP LOCKED; UPDATE media_deletion_jobs SET status='COMPLETED', completed_at=now(), updated_at=now(); COMMIT; SELECT status FROM media_deletion_jobs"
equals "회원 자료는 정리에 쓰는 컬럼만 읽음" "accounts:id,accounts:purge_after,accounts:status,accounts:withdrawn_at,oauth_identities:account_id,password_credentials:account_id,post_photos:media_id,post_photos:post_id,posts:author_profile_id,posts:id,profile_place_photos:media_id,profile_place_photos:profile_place_id,profile_places:id,profile_places:profile_id,profiles:account_id,profiles:id,profiles:photo_media_id,profiles:status,profiles:username" <<<"SELECT string_agg(table_name||':'||column_name,',' ORDER BY table_name COLLATE \"C\",column_name COLLATE \"C\") FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='SELECT' AND table_name IN ('accounts','profiles','post_photos','profile_place_photos','posts','profile_places','password_credentials','oauth_identities')"
for statement in \
  "UPDATE audit_outbox SET payload='{}'" \
  "UPDATE audit_outbox SET occurred_at=now()" \
  "SELECT email FROM accounts" \
  "DELETE FROM accounts" \
  "SELECT nickname FROM profiles" \
  "UPDATE profiles SET account_id=id" \
  "DELETE FROM profiles" \
  "UPDATE accounts SET auth_version=9" \
  "UPDATE accounts SET purge_after=now()" \
  "DELETE FROM account_purge_jobs" \
  "UPDATE reports SET retain_until=now()" \
  "UPDATE report_snapshots SET payload='{}'" \
  "UPDATE moderation_actions SET retain_until=now()" \
  "UPDATE member_sessions SET revoked_at=NULL" \
  "UPDATE media SET storage_key='x'" \
  "DELETE FROM media" \
  "DELETE FROM place_photo_uploads" \
  "SELECT password_hash FROM password_credentials" \
  "SELECT provider_subject FROM oauth_identities" \
  "SELECT body FROM posts" \
  "SELECT memo FROM profile_places" \
  "UPDATE media_deletion_jobs SET bucket_code='uploads'" \
  "UPDATE media_deletion_jobs SET object_key='x'" \
  "DELETE FROM media_deletion_jobs" \
  "SELECT name FROM places" \
  "UPDATE places SET latitude=0" \
  "UPDATE places SET edit_version=9" \
  "UPDATE places SET admin_location_changed_at=now()" \
  "DELETE FROM places" \
  "DELETE FROM sgis_daily_usage" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$W $statement"
done
