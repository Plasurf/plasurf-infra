# shellcheck shell=bash
# plasurf_media의 권한을 확인한다. 회원 이미지의 SQL은 plasurf-api의 ProcessedMediaRepository가 실행하는 것과 같다.
# 장소 사진의 SQL은 앱 구현 전이라 plasurf-api#161의 작업 내용을 따른다.

sql -c "CREATE ROLE plasurf_media LOGIN"
migrate
sql <<'SQL'
SET session_replication_role=replica;
INSERT INTO profiles(id,account_id,is_default,username,nickname,visibility,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-0000000000a1',gen_random_uuid(),true,'media_owner','n','PUBLIC',now(),now());
INSERT INTO media(id,owner_profile_id,storage_key,source_storage_key,content_type,size_bytes,status,upload_expires_at,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000a1','k1','s1','image/png',1,'PENDING',now(),now(),now()),
 ('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000a1','k2','s2','image/png',1,'PENDING',now(),now(),now());
INSERT INTO place_photo_uploads(id,created_by_admin_id,status,source_storage_key,display_storage_key,upload_expires_at,created_at) VALUES
 ('00000000-0000-0000-0000-000000000003',gen_random_uuid(),'PENDING','places/3','places/3.webp',now(),now()),
 ('00000000-0000-0000-0000-000000000004',gen_random_uuid(),'PENDING','places/4','places/4.webp',now(),now());
SQL

A="SET ROLE plasurf_media;"
equals "이미지 처리기의 테이블 권한은 이것뿐" "media:SELECT,media:UPDATE,media_deletion_jobs:INSERT,place_photo_uploads:SELECT,place_photo_uploads:UPDATE" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name,privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_media'"
equals "행 잠금 뒤 READY 전환" "READY" <<<"$A BEGIN; SELECT status FROM media WHERE id='00000000-0000-0000-0000-000000000001' FOR NO KEY UPDATE; UPDATE media SET status='READY', content_type='image/webp', size_bytes=1, width=1, height=1, unattached_expires_at=now(), source_storage_key=NULL, updated_at=now() WHERE id='00000000-0000-0000-0000-000000000001'; COMMIT; SELECT status FROM media WHERE id='00000000-0000-0000-0000-000000000001'"
equals "FAILED 전환" "TOO_LARGE" <<<"$A UPDATE media SET status='FAILED', error_code='TOO_LARGE', source_storage_key=NULL, updated_at=now() WHERE id='00000000-0000-0000-0000-000000000002'; SELECT error_code FROM media WHERE id='00000000-0000-0000-0000-000000000002'"
equals "삭제 작업 등록" "s1:QUEUED" <<<"$A INSERT INTO media_deletion_jobs(id,owner_profile_id,bucket_code,object_key,status,attempt_count,created_at,updated_at) VALUES (uuidv7(),'00000000-0000-0000-0000-0000000000a1','uploads','s1','QUEUED',0,now(),now()); RESET ROLE; SELECT object_key||':'||status FROM media_deletion_jobs"
equals "장소 사진의 행 잠금 뒤 READY 전환과 소유자 없는 삭제 작업 등록" "READY:places/3" <<<"$A BEGIN; SELECT status FROM place_photo_uploads WHERE id='00000000-0000-0000-0000-000000000003' FOR NO KEY UPDATE; UPDATE place_photo_uploads SET status='READY', unattached_expires_at=now(), source_storage_key=NULL WHERE id='00000000-0000-0000-0000-000000000003'; INSERT INTO media_deletion_jobs(id,owner_profile_id,bucket_code,object_key,status,attempt_count,created_at,updated_at) VALUES (uuidv7(),NULL,'uploads','places/3','QUEUED',0,now(),now()); COMMIT; RESET ROLE; SELECT u.status||':'||j.object_key FROM place_photo_uploads u, media_deletion_jobs j WHERE u.id='00000000-0000-0000-0000-000000000003' AND j.owner_profile_id IS NULL"
equals "장소 사진의 FAILED 전환" "UNSUPPORTED_TYPE" <<<"$A UPDATE place_photo_uploads SET status='FAILED', error_code='UNSUPPORTED_TYPE', source_storage_key=NULL, display_storage_key=NULL WHERE id='00000000-0000-0000-0000-000000000004'; SELECT error_code FROM place_photo_uploads WHERE id='00000000-0000-0000-0000-000000000004'"
for statement in \
  "SELECT 1 FROM media_deletion_jobs" \
  "UPDATE media_deletion_jobs SET status='COMPLETED'" \
  "DELETE FROM media_deletion_jobs" \
  "INSERT INTO media SELECT * FROM media" \
  "DELETE FROM media" \
  "SELECT 1 FROM profiles" \
  "SELECT 1 FROM accounts" \
  "INSERT INTO place_photo_uploads SELECT * FROM place_photo_uploads" \
  "DELETE FROM place_photo_uploads" \
  "SELECT 1 FROM places" \
  "SELECT 1 FROM place_photos" \
  "SELECT end_deleted_target_restriction('POST',gen_random_uuid())" \
  "CREATE TABLE x(a int)"
do
  rejects "거절: $statement" "permission denied" <<<"$A $statement"
done
