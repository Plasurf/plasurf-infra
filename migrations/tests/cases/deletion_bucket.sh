# shellcheck shell=bash
# V19: 기존 삭제 작업과 이전 앱의 등록을 유지하면서 버킷 코드를 기록하는지 확인한다.
# V23: 버킷이 빈 행이 있으면 실패하고, 채운 뒤 필수로 바뀌는지 확인한다.

migrate -target=18
sql <<'SQL'
CREATE ROLE plasurf_admin LOGIN;
CREATE ROLE plasurf_media LOGIN;
INSERT INTO media_deletion_jobs(id,object_key,status,created_at,updated_at,completed_at) VALUES
 (uuidv7(),'old-queued','QUEUED',now(),now(),NULL),
 (uuidv7(),'old-completed','COMPLETED',now(),now(),now());
SQL
migrate -target=22

equals "기존 행은 상태를 바꾸지 않고 비워 둠" "old-completed:COMPLETED:-,old-queued:QUEUED:-" <<<"SELECT string_agg(object_key||':'||status||':'||coalesce(bucket_code,'-'),',' ORDER BY object_key) FROM media_deletion_jobs"

I="INSERT INTO media_deletion_jobs(id,object_key,status,created_at,updated_at"
for role in plasurf_member plasurf_admin plasurf_media; do
  equals "$role: 버킷 없는 이전 등록" "ok" <<<"SET ROLE $role; $I) VALUES (uuidv7(),'k','QUEUED',now(),now()); SELECT 'ok'"
  equals "$role: 허용한 버킷 등록" "ok" <<<"SET ROLE $role; $I,bucket_code) SELECT uuidv7(),'$role','QUEUED',now(),now(),b FROM unnest(ARRAY['uploads','media','evidence']) b; SELECT 'ok'"
done
equals "역할마다 버킷 3개 저장" "9" <<<"SELECT count(*) FROM media_deletion_jobs WHERE bucket_code IS NOT NULL"
for bucket in audit Media ''; do
  rejects "모르는 버킷 거절: [$bucket]" "chk_media_deletion_jobs_bucket_code" <<<"$I,bucket_code) VALUES (uuidv7(),'k','QUEUED',now(),now(),'$bucket')"
done

if out=$(flyway migrate 2>&1); then
  fail "버킷이 빈 행이 있으면 실패" "적용됨"
elif [[ "$out" == *"contains null values"* ]]; then
  pass "버킷이 빈 행이 있으면 실패"
else
  fail "버킷이 빈 행이 있으면 실패" "$out"
fi
equals "실패 뒤 버전 유지" "22" <<<"$VERSION"
equals "실패 뒤 행 유지" "5" <<<"SELECT count(*) FROM media_deletion_jobs WHERE bucket_code IS NULL"
sql <<<"UPDATE media_deletion_jobs SET bucket_code='media' WHERE bucket_code IS NULL"
migrate
flyway validate >/dev/null
equals "채운 뒤 적용" "$LATEST" <<<"$VERSION"
equals "작업 상태 유지" "old-completed:COMPLETED,old-queued:QUEUED" <<<"SELECT string_agg(object_key||':'||status,',' ORDER BY object_key) FROM media_deletion_jobs WHERE object_key LIKE 'old-%'"
for role in plasurf_member plasurf_admin plasurf_media; do
  rejects "$role: 버킷 없는 등록 거절" 'null value in column "bucket_code"' <<<"SET ROLE $role; $I) VALUES (uuidv7(),'k','QUEUED',now(),now())"
  equals "$role: 버킷을 넣은 등록" "ok" <<<"SET ROLE $role; $I,bucket_code) VALUES (uuidv7(),'k','QUEUED',now(),now(),'media'); SELECT 'ok'"
done
