# shellcheck shell=bash
# plasurf_worker의 감사 이벤트와 파일 삭제 작업 권한을 확인한다. 처리 흐름은 jobs/worker/tests/run.sh가 확인한다.

sql -c "CREATE ROLE plasurf_worker LOGIN"
migrate
sql -c "INSERT INTO audit_outbox(event_id,event_type,payload,occurred_at,next_attempt_at) VALUES ('00000000-0000-0000-0000-000000000001','ACCOUNT_PURGED','{}',now(),now())"
sql -c "INSERT INTO media_deletion_jobs(id,object_key,bucket_code,status,created_at,updated_at) VALUES (uuidv7(),'k','media','QUEUED',now(),now())"

W="SET ROLE plasurf_worker;"
equals "worker의 테이블 권한은 이것뿐" "audit_outbox:SELECT,login_throttles:DELETE,login_throttles:SELECT,media_deletion_jobs:SELECT,password_reset_requests:DELETE,password_reset_requests:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name,privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_worker'"
equals "바꿀 수 있는 컬럼은 처리 상태뿐" "audit_outbox:attempt_count,audit_outbox:claim_token,audit_outbox:lease_until,audit_outbox:next_attempt_at,audit_outbox:published_at,media_deletion_jobs:attempt_count,media_deletion_jobs:claim_token,media_deletion_jobs:completed_at,media_deletion_jobs:last_error_code,media_deletion_jobs:lease_until,media_deletion_jobs:next_attempt_at,media_deletion_jobs:status,media_deletion_jobs:updated_at" <<<"SELECT string_agg(table_name||':'||column_name,',' ORDER BY table_name,column_name) FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='UPDATE'"
equals "행 잠금 뒤 전송 완료 기록" "t" <<<"$W BEGIN; SELECT event_id FROM audit_outbox FOR UPDATE SKIP LOCKED; UPDATE audit_outbox SET published_at=now(), lease_until=NULL, claim_token=NULL; COMMIT; SELECT published_at IS NOT NULL FROM audit_outbox"
equals "행 잠금 뒤 삭제 완료 기록" "COMPLETED" <<<"$W BEGIN; SELECT id FROM media_deletion_jobs FOR UPDATE SKIP LOCKED; UPDATE media_deletion_jobs SET status='COMPLETED', completed_at=now(), updated_at=now(); COMMIT; SELECT status FROM media_deletion_jobs"
for statement in \
  "UPDATE audit_outbox SET payload='{}'" \
  "UPDATE audit_outbox SET occurred_at=now()" \
  "INSERT INTO audit_outbox SELECT * FROM audit_outbox" \
  "DELETE FROM audit_outbox" \
  "SELECT 1 FROM accounts" \
  "UPDATE media_deletion_jobs SET bucket_code='uploads'" \
  "UPDATE media_deletion_jobs SET object_key='x'" \
  "INSERT INTO media_deletion_jobs SELECT * FROM media_deletion_jobs" \
  "DELETE FROM media_deletion_jobs" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$W $statement"
done
