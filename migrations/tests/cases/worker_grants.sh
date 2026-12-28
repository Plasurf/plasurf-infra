# shellcheck shell=bash
# plasurf_worker의 감사 이벤트 권한을 확인한다. 전송 흐름은 jobs/worker/tests/run.sh가 확인한다.

sql -c "CREATE ROLE plasurf_worker LOGIN"
migrate
sql -c "INSERT INTO audit_outbox(event_id,event_type,payload,occurred_at,next_attempt_at) VALUES ('00000000-0000-0000-0000-000000000001','ACCOUNT_PURGED','{}',now(),now())"

W="SET ROLE plasurf_worker;"
equals "worker의 테이블 권한은 이것뿐" "audit_outbox:SELECT,login_throttles:DELETE,login_throttles:SELECT,password_reset_requests:DELETE,password_reset_requests:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name,privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_worker'"
equals "바꿀 수 있는 컬럼은 전송 상태뿐" "attempt_count,claim_token,lease_until,next_attempt_at,published_at" <<<"SELECT string_agg(column_name,',' ORDER BY column_name) FROM information_schema.role_column_grants WHERE grantee='plasurf_worker' AND privilege_type='UPDATE'"
equals "행 잠금 뒤 전송 완료 기록" "t" <<<"$W BEGIN; SELECT event_id FROM audit_outbox FOR UPDATE SKIP LOCKED; UPDATE audit_outbox SET published_at=now(), lease_until=NULL, claim_token=NULL; COMMIT; SELECT published_at IS NOT NULL FROM audit_outbox"
for statement in \
  "UPDATE audit_outbox SET payload='{}'" \
  "UPDATE audit_outbox SET occurred_at=now()" \
  "INSERT INTO audit_outbox SELECT * FROM audit_outbox" \
  "DELETE FROM audit_outbox" \
  "SELECT 1 FROM accounts" \
  "SELECT 1 FROM media_deletion_jobs" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$W $statement"
done
