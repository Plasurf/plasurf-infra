# shellcheck shell=bash
# 기존 데이터가 있는 DB를 최신 버전까지 올리고 V11~V14의 제약, 행 수준 보안, 제한 종료 함수를 확인한다.

migrate -target=10
sql <<'SQL'
SET session_replication_role=replica;
INSERT INTO place_labels(id,code,name,active,created_at,updated_at) VALUES (gen_random_uuid(),'pet_ok','반려동물',true,now(),now());
INSERT INTO profiles(id,account_id,status,is_default,username,visibility,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-0000000000a1',gen_random_uuid(),'ACTIVE',true,'live','PUBLIC',now(),now());
INSERT INTO profiles(id,account_id,status,is_default,deleted_at,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-0000000000a2',gen_random_uuid(),'DELETED',false,now(),now(),now());
INSERT INTO posts(id,author_profile_id,place_id,body,created_at,updated_at) VALUES ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-0000000000a1',gen_random_uuid(),'x',now(),now());
INSERT INTO moderation_actions(id,target_type,target_id,subject_profile_id,action_type,reason_text,actor_admin_id,created_at)
SELECT gen_random_uuid(),t,i::uuid,'00000000-0000-0000-0000-0000000000a1','RESTRICT_VISIBILITY','r',gen_random_uuid(),now() FROM (VALUES
 ('PROFILE','00000000-0000-0000-0000-0000000000a1'),('PROFILE','00000000-0000-0000-0000-0000000000a2'),
 ('POST','00000000-0000-0000-0000-0000000000b1'),('POST','00000000-0000-0000-0000-0000000000b9'),
 ('REPRESENTATIVE_REVIEW','00000000-0000-0000-0000-0000000000c9')) v(t,i);
SQL
# V18은 타입이 없는 레이블이 있으면 실패하므로 먼저 지정한다.
migrate -target=17
sql <<<"UPDATE place_labels SET type='amenity' WHERE type IS NULL"
migrate

# 역할을 나중에 만들면 다시 실행해 권한을 준다.
sql -c "CREATE ROLE plasurf_admin LOGIN; CREATE ROLE plasurf_worker LOGIN; CREATE ROLE stranger LOGIN"
migrate
flyway validate >/dev/null

equals "최신 버전" "$LATEST" <<<"$VERSION"
equals "역할 등록" "OWNER,SUPERADMIN" <<<"SELECT string_agg(code,',' ORDER BY code) FROM admin_roles"
equals "남아 있던 삭제 대상 제한 정리" "3" <<<"SELECT count(*) FROM moderation_actions WHERE ended_at IS NOT NULL AND retain_until=ended_at+interval '90 days'"
equals "존재하는 대상 제한 유지" "2" <<<"SELECT count(*) FROM moderation_actions WHERE ended_at IS NULL"
rejects "잘못된 타입 거절" "chk_place_labels_type" <<<"INSERT INTO place_labels(id,code,name,type,created_at,updated_at) VALUES (gen_random_uuid(),'aa','a','bad',now(),now())"
rejects "잘못된 코드 거절" "chk_place_labels_code" <<<"INSERT INTO place_labels(id,code,name,type,created_at,updated_at) VALUES (gen_random_uuid(),'A','a','menu',now(),now())"
rejects "빈 설명 거절" "chk_place_categories_description" <<<"INSERT INTO place_categories(id,code,name,description,icon_code,created_at,updated_at) VALUES (gen_random_uuid(),'aa','a','','coffee',now(),now())"
equals "active 기본값" "t" <<<"INSERT INTO place_labels(id,code,name,type,created_at,updated_at) VALUES (gen_random_uuid(),'bb','b','menu',now(),now()) RETURNING active"

I="INSERT INTO login_throttles AS x(realm,scope_type,scope_key,window_started_at,failure_count,last_failed_at,expires_at) VALUES"
C="ON CONFLICT (realm,scope_type,scope_key) DO UPDATE SET failure_count=x.failure_count+1 RETURNING failure_count"
equals "회원 원자적 누적" "2" <<<"SET ROLE plasurf_member; $I ('MEMBER','ACCOUNT','a',now(),1,now(),now()+interval '1 day') $C; $I ('MEMBER','ACCOUNT','a',now(),1,now(),now()+interval '1 day') $C;"
rejects "회원의 ADMIN 행 쓰기 거절" "row-level security" <<<"SET ROLE plasurf_member; $I ('ADMIN','ACCOUNT','a',now(),1,now(),now())"
equals "관리자 자기 행 쓰기" "1" <<<"SET ROLE plasurf_admin; $I ('ADMIN','ACCOUNT','a',now(),1,now(),now()-interval '1 day') RETURNING failure_count"
equals "회원은 MEMBER만 조회" "MEMBER:1" <<<"SET ROLE plasurf_member; SELECT string_agg(DISTINCT realm,',')||':'||count(*) FROM login_throttles"
equals "관리자는 ADMIN만 조회" "ADMIN:1" <<<"SET ROLE plasurf_admin; SELECT string_agg(DISTINCT realm,',')||':'||count(*) FROM login_throttles"
rejects "회원의 realm 변경 거절" "row-level security" <<<"SET ROLE plasurf_member; UPDATE login_throttles SET realm='ADMIN'"
rejects "worker 수정 거절" "permission denied" <<<"SET ROLE plasurf_worker; UPDATE login_throttles SET failure_count=0"
equals "worker는 만료 행만 삭제" "ADMIN" <<<"SET ROLE plasurf_worker; DELETE FROM login_throttles RETURNING realm"
equals "만료 전 행 유지" "1" <<<"SELECT count(*) FROM login_throttles"

F="SELECT end_deleted_target_restriction"
rejects "남아 있는 게시글 거절" "not permanently deleted" <<<"SET ROLE plasurf_member; $F('POST','00000000-0000-0000-0000-0000000000b1')"
rejects "활성 프로필 거절" "not permanently deleted" <<<"SET ROLE plasurf_member; $F('PROFILE','00000000-0000-0000-0000-0000000000a1')"
rejects "잘못된 종류 거절" "unsupported" <<<"SET ROLE plasurf_member; $F('PLACE','00000000-0000-0000-0000-0000000000a1')"
equals "활성 제한 없음" "f" <<<"SET ROLE plasurf_member; $F('POST','00000000-0000-0000-0000-0000000000b9')"
rejects "회원의 제한 직접 수정 거절" "permission denied for table" <<<"SET ROLE plasurf_member; UPDATE moderation_actions SET ended_at=now()"
rejects "다른 역할 실행 거절" "permission denied for function" <<<"SET ROLE stranger; $F('POST','00000000-0000-0000-0000-0000000000b9')"
rejects "관리자 역할 실행 거절" "permission denied for function" <<<"SET ROLE plasurf_admin; $F('POST','00000000-0000-0000-0000-0000000000b9')"
equals "같은 트랜잭션에서 삭제 후 종료" "t" <<<"BEGIN; SET ROLE plasurf_member; DELETE FROM posts WHERE id='00000000-0000-0000-0000-0000000000b1'; $F('POST','00000000-0000-0000-0000-0000000000b1'); ROLLBACK;"
equals "롤백하면 제한도 유지" "1" <<<"SELECT count(*) FROM moderation_actions WHERE target_id='00000000-0000-0000-0000-0000000000b1' AND ended_at IS NULL"
equals "worker 실행 가능" "f" <<<"SET ROLE plasurf_worker; $F('POST','00000000-0000-0000-0000-0000000000b9')"

# 빈 DB에 전체를 적용한다.
sql -c "SET client_min_messages=warning; DROP SCHEMA public CASCADE; CREATE SCHEMA public AUTHORIZATION pg_database_owner; GRANT USAGE ON SCHEMA public TO PUBLIC"
migrate
equals "빈 DB에서 최신 버전" "$LATEST" <<<"$VERSION"
