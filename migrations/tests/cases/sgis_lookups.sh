# shellcheck shell=bash
# V22: 기존 장소와 이전 앱의 등록을 유지하면서 SGIS 조회 상태의 조합과 호출 집계를 제한하는지 확인한다.

P="INSERT INTO places(id,name,latitude,longitude,created_at,updated_at)"
migrate -target=21
sql <<SQL
CREATE ROLE plasurf_admin LOGIN;
$P VALUES ('00000000-0000-0000-0000-000000000001','기존',33,126,now(),now());
SQL
migrate
flyway validate >/dev/null

equals "기존 장소는 관리자 변경 시각이 비어 있음" "t" <<<"SELECT admin_location_changed_at IS NULL FROM places"
equals "관리자 API의 이전 등록과 새 컬럼 기록" "1" <<<"SET ROLE plasurf_admin; $P VALUES (uuidv7(),'새 장소',33,126,now(),now()); UPDATE places SET admin_location_changed_at=now() WHERE name='새 장소'; SELECT count(*) FROM places WHERE admin_location_changed_at IS NOT NULL"

L="INSERT INTO place_region_lookups(place_id,latitude,longitude,created_at,updated_at,status,attempt_count,next_attempt_at,last_error_code) VALUES ('00000000-0000-0000-0000-000000000001',33,126,now(),now()"
for state in "'RETRY_WAIT',1,now(),'TIMEOUT'" "'RETRY_WAIT',4,now(),'TIMEOUT'" "'FAILED',5,NULL,'TIMEOUT'" "'NO_CODE',1,NULL,NULL" "'NO_CODE',5,NULL,NULL"; do
  equals "허용: $state" "ok" <<<"BEGIN; $L,$state); ROLLBACK; SELECT 'ok'"
done
for state in "'RETRY_WAIT',0,now(),'TIMEOUT'" "'RETRY_WAIT',5,now(),'TIMEOUT'" "'RETRY_WAIT',1,NULL,'TIMEOUT'" "'RETRY_WAIT',1,now(),NULL" \
  "'FAILED',4,NULL,'TIMEOUT'" "'FAILED',5,now(),'TIMEOUT'" "'FAILED',5,NULL,NULL" "'NO_CODE',6,NULL,NULL" "'NO_CODE',1,now(),NULL" "'NO_CODE',1,NULL,'X'" "'CONFIRMED',1,NULL,NULL"; do
  rejects "거절: $state" "chk_place_region_lookups_state" <<<"$L,$state)"
done
rejects "없는 장소 거절" "fk_place_region_lookups_place_id" <<<"INSERT INTO place_region_lookups(place_id,latitude,longitude,created_at,updated_at,status,attempt_count) VALUES (uuidv7(),33,126,now(),now(),'NO_CODE',1)"

U="INSERT INTO sgis_daily_usage(usage_date,created_at,updated_at,call_count,stop_reason,stopped_at) VALUES ('2026-01-01',now(),now()"
for usage in "0,NULL,NULL" "1,'DAILY_CAP',now()" "1,'PROVIDER_LIMIT',now()" "1,'AUTH_OR_CONFIG',now()"; do
  equals "허용: $usage" "ok" <<<"BEGIN; $U,$usage); ROLLBACK; SELECT 'ok'"
done
rejects "음수 호출 수 거절" "chk_sgis_daily_usage_call_count" <<<"$U,-1,NULL,NULL)"
rejects "모르는 사유 거절" "chk_sgis_daily_usage_stop_reason" <<<"$U,1,'OTHER',now())"
rejects "시각 없는 사유 거절" "chk_sgis_daily_usage_stopped_at" <<<"$U,1,'DAILY_CAP',NULL)"
rejects "사유 없는 시각 거절" "chk_sgis_daily_usage_stopped_at" <<<"$U,1,NULL,now())"
