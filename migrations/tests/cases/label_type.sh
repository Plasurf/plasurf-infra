# shellcheck shell=bash
# V18: 타입이 없는 레이블이 있으면 실패하고, 교정한 뒤 적용되는지 확인한다.

migrate -target=17
sql <<<"CREATE ROLE plasurf_admin LOGIN; INSERT INTO place_labels(id,code,name,type,created_at,updated_at) VALUES (gen_random_uuid(),'aa','a',NULL,now(),now()),(gen_random_uuid(),'bb','b','menu',now(),now())"
if out=$(flyway migrate 2>&1); then
  fail "타입 없는 행이 있으면 실패" "적용됨"
elif [[ "$out" == *"contains null values"* ]]; then
  pass "타입 없는 행이 있으면 실패"
else
  fail "타입 없는 행이 있으면 실패" "$out"
fi
equals "실패 뒤 버전 유지" "17" <<<"$VERSION"
equals "실패 뒤 행 유지" "2" <<<"SELECT count(*) FROM place_labels"
sql <<<"UPDATE place_labels SET type='amenity' WHERE code='aa'"
migrate
flyway validate >/dev/null
equals "교정 뒤 적용" "$LATEST" <<<"$VERSION"
equals "기존 값 유지" "aa:amenity,bb:menu" <<<"SELECT string_agg(code||':'||type,',' ORDER BY code) FROM place_labels"

A="SET ROLE plasurf_admin;"
I="INSERT INTO place_labels(id,code,name"
rejects "타입 생략 등록 거절" "null value in column \"type\"" <<<"$A $I,created_at,updated_at) VALUES (gen_random_uuid(),'cc','c',now(),now())"
rejects "타입 비우기 거절" "null value in column \"type\"" <<<"$A UPDATE place_labels SET type=NULL WHERE code='aa'"
rejects "모르는 타입 거절" "chk_place_labels_type" <<<"$A UPDATE place_labels SET type='x' WHERE code='aa'"
equals "타입을 넣은 등록" "visit_condition" <<<"$A $I,type,created_at,updated_at) VALUES (gen_random_uuid(),'dd','d','visit_condition',now(),now()) RETURNING type"
