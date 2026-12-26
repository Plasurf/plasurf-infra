# shellcheck shell=bash
# V17: 이미지 실패 사유와 plasurf_consent 권한을 확인한다.

migrate -target=16
sql <<'SQL'
SET session_replication_role=replica;
INSERT INTO media(id,owner_profile_id,storage_key,content_type,size_bytes,status,upload_expires_at,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-000000000001',gen_random_uuid(),'k1','image/png',1,'FAILED',now(),now(),now()),
 ('00000000-0000-0000-0000-000000000002',gen_random_uuid(),'k2','image/png',1,'PENDING',now(),now(),now());
INSERT INTO place_photo_uploads(id,created_by_admin_id,status,error_code,upload_expires_at,created_at) VALUES
 ('00000000-0000-0000-0000-000000000003',gen_random_uuid(),'FAILED',NULL,now(),now()),
 ('00000000-0000-0000-0000-000000000004',gen_random_uuid(),'FAILED','TOO_LARGE',now(),now()),
 ('00000000-0000-0000-0000-000000000005',gen_random_uuid(),'PENDING',NULL,now(),now());
CREATE ROLE plasurf_consent LOGIN;
SQL
migrate
flyway validate >/dev/null

equals "기존 회원 실패 행 채움" "PROCESSING_FAILED,-" <<<"SELECT string_agg(coalesce(error_code,'-'),',' ORDER BY id) FROM media"
equals "기존 장소 실패 행 채움과 보존" "PROCESSING_FAILED,TOO_LARGE,-" <<<"SELECT string_agg(coalesce(error_code,'-'),',' ORDER BY id) FROM place_photo_uploads"

for target in media:2 place_photo_uploads:5; do
  n=${target%:*}
  id="00000000-0000-0000-0000-00000000000${target#*:}"
  rejects "$n 사유 없는 실패 거절" "chk_${n}_failed_error_code" <<<"UPDATE $n SET status='FAILED' WHERE id='$id'"
  rejects "$n 모르는 사유 거절" "chk_${n}_error_code" <<<"UPDATE $n SET status='FAILED', error_code='BAD' WHERE id='$id'"
  equals "$n 허용 사유 저장" "UNSUPPORTED_TYPE" <<<"UPDATE $n SET status='FAILED', error_code='UNSUPPORTED_TYPE' WHERE id='$id' RETURNING error_code"
  equals "$n 실패 뒤 정리 전환" "DELETING" <<<"UPDATE $n SET status='DELETING' WHERE id='$id' RETURNING status"
done

A="SET ROLE plasurf_consent;"
equals "동의 계정 추가와 조회" "v1" <<<"$A INSERT INTO consent_document_versions(consent_code,version,title,content_key,content_hash,published_at,effective_at) VALUES ('privacy','v1','t','privacy/v1.md',sha256('x'),now(),now()); SELECT version FROM consent_document_versions"
rejects "동의 계정 수정 거절" "permission denied" <<<"$A UPDATE consent_document_versions SET title='z'"
rejects "동의 계정 삭제 거절" "permission denied" <<<"$A DELETE FROM consent_document_versions"
equals "동의 계정의 테이블 권한은 이것뿐" "consent_document_versions:INSERT,consent_document_versions:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name,privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_consent'"
rejects "동의 계정의 제한 종료 함수 거절" "permission denied" <<<"$A SELECT end_deleted_target_restriction('POST',gen_random_uuid())"
