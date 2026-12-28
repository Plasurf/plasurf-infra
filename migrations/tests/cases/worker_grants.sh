# shellcheck shell=bash
# plasurf_worker의 감사 이벤트, 파일 삭제와 만료 정리 권한을 확인한다. 처리 흐름은 jobs/worker/tests/run.sh가 확인한다.

sql -c "CREATE ROLE plasurf_worker LOGIN"
migrate
sql -c "INSERT INTO audit_outbox(event_id,event_type,payload,occurred_at,next_attempt_at) VALUES ('00000000-0000-0000-0000-000000000001','ACCOUNT_PURGED','{}',now(),now())"
sql -c "INSERT INTO media_deletion_jobs(id,object_key,bucket_code,status,created_at,updated_at) VALUES (uuidv7(),'k','media','QUEUED',now(),now())"

W="SET ROLE plasurf_worker;"
equals "worker의 테이블 권한은 이것뿐" "account_consents:DELETE,account_consents:SELECT,admin_account_tokens:DELETE,admin_account_tokens:SELECT,admin_sessions:DELETE,admin_sessions:SELECT,audit_outbox:DELETE,audit_outbox:SELECT,email_verifications:DELETE,email_verifications:SELECT,login_throttles:DELETE,login_throttles:SELECT,media:SELECT,media_deletion_jobs:INSERT,media_deletion_jobs:SELECT,member_oauth_requests:DELETE,member_oauth_requests:SELECT,member_refresh_tokens:DELETE,member_refresh_tokens:SELECT,member_sessions:DELETE,member_sessions:SELECT,moderation_action_reports:DELETE,moderation_action_reports:SELECT,moderation_actions:DELETE,moderation_actions:SELECT,password_reset_requests:DELETE,password_reset_requests:SELECT,place_photo_uploads:SELECT,post_creation_keys:DELETE,post_creation_keys:SELECT,profile_username_reservations:DELETE,profile_username_reservations:SELECT,report_snapshots:DELETE,report_snapshots:SELECT,reports:DELETE,reports:SELECT,signup_sessions:DELETE,signup_sessions:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name COLLATE \"C\",privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_worker'"
equals "바꿀 수 있는 컬럼은 처리 상태와 잠금용 id뿐" "audit_outbox:attempt_count,audit_outbox:claim_token,audit_outbox:lease_until,audit_outbox:next_attempt_at,audit_outbox:published_at,media:error_code,media:source_storage_key,media:status,media:updated_at,media_deletion_jobs:attempt_count,media_deletion_jobs:claim_token,media_deletion_jobs:completed_at,media_deletion_jobs:last_error_code,media_deletion_jobs:lease_until,media_deletion_jobs:next_attempt_at,media_deletion_jobs:status,media_deletion_jobs:updated_at,place_photo_uploads:display_storage_key,place_photo_uploads:error_code,place_photo_uploads:source_storage_key,place_photo_uploads:status,profiles:id,report_snapshots:id,reports:id" <<<"SELECT string_agg(table_name||':'||column_name,',' ORDER BY table_name COLLATE \"C\",column_name COLLATE \"C\") FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='UPDATE'"
equals "행 잠금 뒤 전송 완료 기록" "t" <<<"$W BEGIN; SELECT event_id FROM audit_outbox FOR UPDATE SKIP LOCKED; UPDATE audit_outbox SET published_at=now(), lease_until=NULL, claim_token=NULL; COMMIT; SELECT published_at IS NOT NULL FROM audit_outbox"
equals "행 잠금 뒤 삭제 완료 기록" "COMPLETED" <<<"$W BEGIN; SELECT id FROM media_deletion_jobs FOR UPDATE SKIP LOCKED; UPDATE media_deletion_jobs SET status='COMPLETED', completed_at=now(), updated_at=now(); COMMIT; SELECT status FROM media_deletion_jobs"
equals "계정과 프로필은 정리에 쓰는 컬럼만 읽음" "accounts:id,accounts:withdrawn_at,post_photos:media_id,profile_place_photos:media_id,profiles:id,profiles:photo_media_id" <<<"SELECT string_agg(table_name||':'||column_name,',' ORDER BY table_name COLLATE \"C\",column_name COLLATE \"C\") FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='SELECT' AND table_name IN ('accounts','profiles','post_photos','profile_place_photos')"
for statement in \
  "UPDATE audit_outbox SET payload='{}'" \
  "UPDATE audit_outbox SET occurred_at=now()" \
  "INSERT INTO audit_outbox SELECT * FROM audit_outbox" \
  "SELECT email FROM accounts" \
  "DELETE FROM accounts" \
  "SELECT username FROM profiles" \
  "UPDATE profiles SET username='x'" \
  "UPDATE reports SET retain_until=now()" \
  "UPDATE report_snapshots SET payload='{}'" \
  "UPDATE moderation_actions SET retain_until=now()" \
  "UPDATE member_sessions SET revoked_at=NULL" \
  "UPDATE media SET storage_key='x'" \
  "DELETE FROM media" \
  "DELETE FROM place_photo_uploads" \
  "SELECT 1 FROM password_credentials" \
  "SELECT 1 FROM posts" \
  "UPDATE media_deletion_jobs SET bucket_code='uploads'" \
  "UPDATE media_deletion_jobs SET object_key='x'" \
  "DELETE FROM media_deletion_jobs" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$W $statement"
done
