# shellcheck shell=bash
# 회원의 삭제와 관리자의 제한이 겹칠 때 지워진 대상에 활성 제한이 남지 않는지 확인한다.
# 관리자 API가 대상을 FOR SHARE로 잠근다고 가정한 SQL이다.

sql -c "CREATE ROLE plasurf_admin LOGIN"
migrate

ADMIN=00000000-0000-0000-0000-000000000001
AUTHOR=00000000-0000-0000-0000-000000000010
sql <<SQL
SET session_replication_role=replica;
INSERT INTO admin_accounts(id,email,password_hash,status,created_at,updated_at) VALUES ('$ADMIN','a@example.com','x','ACTIVE',now(),now());
INSERT INTO profiles(id,account_id,is_default,username,visibility,created_at,updated_at)
SELECT ('00000000-0000-0000-0000-0000000000'||n)::uuid,gen_random_uuid(),false,'user'||n,'PUBLIC',now(),now() FROM generate_series(10,12) n;
INSERT INTO posts(id,author_profile_id,place_id,created_at,updated_at)
SELECT ('00000000-0000-0000-0000-0000000000'||n)::uuid,'$AUTHOR',gen_random_uuid(),now(),now() FROM generate_series(21,22) n;
INSERT INTO profile_places(id,profile_id,place_id,status,rating,review,review_id,review_version,review_created_at,review_updated_at,created_at,updated_at)
SELECT gen_random_uuid(),'$AUTHOR',gen_random_uuid(),'VISITED',4,'r',('00000000-0000-0000-0000-0000000000'||n)::uuid,1,now(),now(),now(),now() FROM generate_series(31,32) n;
SQL

# 다른 연결이 이 트랜잭션의 잠금을 기다릴 때까지 커밋하지 않는다. 20초 안에 기다리지 않으면 실패한다.
HOLD="DO \$\$ BEGIN
  FOR i IN 1..400 LOOP
    PERFORM pg_stat_clear_snapshot();
    IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE pg_backend_pid() = ANY(pg_blocking_pids(pid))) THEN RETURN; END IF;
    PERFORM pg_sleep(0.05);
  END LOOP;
  RAISE EXCEPTION 'nobody waited';
END \$\$; SELECT 'waited';"

# overlap 이름 먼저_실행할_SQL 나중에_실행할_SQL 먼저_결과에_있을_문구 나중_결과(정규식) 대상_ID
overlap() {
  local name=$1 first second held left log
  log=$(mktemp)
  sql <<<"BEGIN; $2 $HOLD COMMIT;" >"$log" 2>&1 &
  held=$!
  for _ in $(seq 100); do
    if [ "$(sql <<<"SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep'")" = 1 ]; then break; fi
    sleep 0.1
  done
  second=$(sql <<<"BEGIN; $3 SELECT 'end'; COMMIT;" 2>&1) || true
  wait "$held" || true
  first=$(cat "$log")
  rm -f "$log"
  left=$(sql <<<"SELECT count(*) FROM moderation_actions WHERE target_id='$6' AND ended_at IS NULL")
  if [[ "$first" == *"$4"*waited* && "$second" =~ $5 && "$left" = 0 ]]; then
    pass "$name"
  else
    fail "$name" "먼저: [$first] 나중: [$second] 남은 제한: $left"
  fi
}

# check 종류 조회_SQL 삭제_SQL 삭제가_먼저인_ID 제한이_먼저인_ID. SQL의 @는 대상 ID로 바꾼다.
check() {
  local type=$1 id subject delete restrict
  for id in "$4" "$5"; do
    subject=$AUTHOR
    if [ "$type" = PROFILE ]; then subject=$id; fi
    delete="SET ROLE plasurf_member; ${3//@/$id}; SELECT 'ended='||end_deleted_target_restriction('$type','$id');"
    restrict="SET ROLE plasurf_admin; WITH target AS MATERIALIZED (${2//@/$id} FOR SHARE)
      INSERT INTO moderation_actions(id,target_type,target_id,subject_profile_id,action_type,reason_text,actor_admin_id,created_at)
      SELECT gen_random_uuid(),'$type','$id','$subject','RESTRICT_VISIBILITY','r','$ADMIN',now() FROM target RETURNING 'restricted';"
    if [ "$id" = "$4" ]; then
      overlap "$type 삭제가 먼저면 제한하지 않음" "$delete" "$restrict" "ended=false" '^end$' "$id"
    else
      overlap "$type 제한이 먼저면 삭제가 제한을 종료" "$restrict" "$delete" "restricted" 'ended=true' "$id"
    fi
  done
}

ID=00000000-0000-0000-0000-0000000000
check POST "SELECT id FROM posts WHERE id='@'" "DELETE FROM posts WHERE id='@'" "${ID}21" "${ID}22"
check REPRESENTATIVE_REVIEW "SELECT id FROM profile_places WHERE review_id='@'" \
  "UPDATE profile_places SET review_id=NULL,review_version=NULL,rating=NULL,review=NULL,review_created_at=NULL,review_updated_at=NULL WHERE review_id='@'" "${ID}31" "${ID}32"
check PROFILE "SELECT id FROM profiles WHERE id='@' AND status='ACTIVE'" \
  "UPDATE profiles SET status='DELETED',username=NULL,visibility=NULL,deleted_at=now() WHERE id='@'" "${ID}11" "${ID}12"
