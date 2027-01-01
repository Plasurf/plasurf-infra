# shellcheck shell=bash
# V24: 가입 동의를 유지하면서 현재 위치 동의의 제약과 회원 API, worker의 권한을 확인한다.

migrate -target=23
sql <<'SQL'
CREATE ROLE plasurf_worker LOGIN;
INSERT INTO consent_document_versions(consent_code,version,title,content_key,content_hash,published_at,effective_at) VALUES
 ('locationInformation','v1','t','k1','x',now(),now()-interval '2 days'),
 ('locationInformation','v2','t','k2','x',now(),now()-interval '1 day'),
 ('privacy','v1','t','k3','x',now(),now());
SET session_replication_role=replica;
INSERT INTO accounts(id,status,email,created_at,updated_at) VALUES
 ('00000000-0000-0000-0000-000000000001','ACTIVE','a@example.com',now(),now()),
 ('00000000-0000-0000-0000-000000000002','ACTIVE','b@example.com',now(),now());
INSERT INTO account_consents(account_id,consent_code,version,accepted_at) VALUES ('00000000-0000-0000-0000-000000000001','locationInformation','v1',now());
SQL
migrate
flyway validate >/dev/null

equals "가입 동의는 남기고 현재 위치 동의로 옮기지 않음" "1:0" <<<"SELECT (SELECT count(*) FROM account_consents)||':'||(SELECT count(*) FROM account_location_consents)"

row() { echo "INSERT INTO account_location_consents(id,account_id,consent_code,version,accepted_at,ended_at,end_reason) VALUES (uuidv7(),'00000000-0000-0000-0000-00000000000$1',$2);"; }
for state in "NULL,NULL" "now(),'WITHDRAWN'" "now()+interval '1 day','REPLACED'"; do
  equals "허용: $state" "ok" <<<"BEGIN; $(row 1 "'locationInformation','v1',now(),$state") ROLLBACK; SELECT 'ok'"
done
rejects "다른 문서 거절" "chk_account_location_consents_code" <<<"$(row 1 "'privacy','v1',now(),NULL,NULL")"
rejects "없는 버전 거절" "fk_account_location_consents_document" <<<"$(row 1 "'locationInformation','v9',now(),NULL,NULL")"
rejects "없는 계정 거절" "fk_account_location_consents_account_id" <<<"$(row 9 "'locationInformation','v1',now(),NULL,NULL")"
rejects "모르는 사유 거절" "chk_account_location_consents_end_reason" <<<"$(row 1 "'locationInformation','v1',now(),now(),'OTHER'")"
rejects "사유 없는 종료 거절" "chk_account_location_consents_ended" <<<"$(row 1 "'locationInformation','v1',now(),now(),NULL")"
rejects "시각 없는 사유 거절" "chk_account_location_consents_ended" <<<"$(row 1 "'locationInformation','v1',now(),NULL,'WITHDRAWN'")"
rejects "동의보다 이른 종료 거절" "chk_account_location_consents_ended_at" <<<"$(row 1 "'locationInformation','v1',now(),now()-interval '1 second','WITHDRAWN'")"

# 회원 API: 동의, 새 버전으로 교체, 철회, 같은 버전에 다시 동의
M="SET ROLE plasurf_member;"
LOCK="SELECT id FROM accounts WHERE id='00000000-0000-0000-0000-000000000001' FOR UPDATE;"
end() { echo "UPDATE account_location_consents SET ended_at=now(), end_reason='$1' WHERE account_id='00000000-0000-0000-0000-000000000001' AND ended_at IS NULL;"; }
equals "회원의 동의" "1" <<<"$M $LOCK $(row 1 "'locationInformation','v1',now(),NULL,NULL") SELECT count(*) FROM account_location_consents"
rejects "종료되지 않은 동의 두 건 거절" "uq_account_location_consents_active" <<<"$M $(row 1 "'locationInformation','v2',now(),NULL,NULL")"
equals "다른 계정의 동의" "2" <<<"$M $(row 2 "'locationInformation','v1',now(),NULL,NULL") SELECT count(*) FROM account_location_consents WHERE ended_at IS NULL"
equals "새 버전으로 교체, 철회, 다시 동의" "v1:REPLACED,v2:WITHDRAWN,v2:-" <<<"$M BEGIN; $LOCK $(end REPLACED) $(row 1 "'locationInformation','v2',now(),NULL,NULL") COMMIT; BEGIN; $(end WITHDRAWN) COMMIT; $(row 1 "'locationInformation','v2',now(),NULL,NULL") SELECT string_agg(version||':'||coalesce(end_reason,'-'),',' ORDER BY id) FROM account_location_consents WHERE account_id='00000000-0000-0000-0000-000000000001'"
for statement in "DELETE FROM account_location_consents" "UPDATE account_location_consents SET version='v1'" "UPDATE account_location_consents SET accepted_at=now()"; do
  rejects "회원 거절: $statement" "permission denied" <<<"$M $statement"
done

W="SET ROLE plasurf_worker;"
rejects "worker의 등록 거절" "permission denied" <<<"$W $(row 1 "'locationInformation','v1',now(),NULL,NULL")"
rejects "worker의 종료 거절" "permission denied" <<<"$W $(end WITHDRAWN)"
equals "worker의 조회와 삭제" "0" <<<"$W DELETE FROM account_location_consents; SELECT count(*) FROM account_location_consents"
