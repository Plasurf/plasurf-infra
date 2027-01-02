# shellcheck shell=bash
# V25: 띄어쓰기를 뺀 이름 인덱스를 기존 장소에 추가하고, 두 백엔드 역할의 이름 검색이 이전 인덱스와 함께 쓰는지 확인한다.

P="INSERT INTO places(id,name,latitude,longitude,created_at,updated_at)"
migrate -target=24
sql <<SQL
CREATE ROLE plasurf_admin LOGIN;
$P VALUES (uuidv7(),'스타벅스 강남점',37,127,now(),now()), (uuidv7(),'스타 벅스강남점',37,127,now(),now()),
  (uuidv7(),'Cafe_100%',37,127,now(),now()), (uuidv7(),'다른 가게',37,127,now(),now());
SQL
migrate
flyway validate >/dev/null

# 유니코드 White_Space 25자를 모두 빼고, 비슷하지만 속성이 없는 문자는 남긴다.
equals "공백 문자 25개 제거" "가나" <<<"SELECT place_search_name('가' || string_agg(chr(code), '') || '나') FROM unnest(ARRAY[9,10,11,12,13,32,133,160,5760,8192,8193,8194,8195,8196,8197,8198,8199,8200,8201,8202,8232,8233,8239,8287,12288]) AS code"
equals "공백이 아닌 문자는 유지" "t" <<<"SELECT bool_and(char_length(place_search_name('가' || chr(code) || '나')) = 3) FROM unnest(ARRAY[28,31,6158,8203,8204,8205,8288,65279]) AS code"
equals "NFC 정규화" "t" <<<"SELECT place_search_name(normalize('강남 카페', NFD)) = '강남카페'"
equals "공백만 있으면 빈 값" "t" <<<"SELECT place_search_name(U&' \00A0\3000') = ''"
equals "기호와 대소문자는 유지" 'A%_\;&(b' <<<"SELECT place_search_name('A %_\\ ;& (b')"

equals "인덱스 두 개가 유효함" "2" <<<"SELECT count(*) FROM pg_index WHERE indexrelid IN ('idx_places_name_grams'::regclass,'idx_places_search_name_grams'::regclass) AND indisvalid"
# 유지보수 명령은 search_path를 좁혀 인덱스 식을 계산한다.
equals "인덱스를 다시 만들 수 있음" "ok" <<<"REINDEX INDEX idx_places_search_name_grams; ANALYZE places; SELECT 'ok'"

NEW="name_grams(place_search_name(name)) @> name_grams(place_search_name(Q)) AND place_search_name(name) ILIKE '%' || place_search_name(Q) || '%'"
OLD="name_grams(name) @> name_grams(Q) AND name ILIKE '%' || Q || '%'"
CAFE="'cafe _'" STARBUCKS="'스타벅스'"
for role in plasurf_member plasurf_admin; do
  for q in "'스타벅스강남'" "'스타벅 스 강남점'" "'스'"; do
    equals "$role 검색 $q" "2" <<<"SET ROLE $role; SELECT count(*) FROM places WHERE ${NEW//Q/$q}"
  done
  equals "$role 대소문자 무시" "1" <<<"SET ROLE $role; SELECT count(*) FROM places WHERE ${NEW//Q/$CAFE}"
  equals "$role 새 인덱스 사용" "t" <<<"SET ROLE $role; SET enable_seqscan=off; SET enable_indexscan=off; SET enable_indexonlyscan=off; CREATE TEMP TABLE p(line text); DO \$\$ DECLARE l text; BEGIN FOR l IN EXPLAIN SELECT id FROM places WHERE ${NEW//Q/$STARBUCKS} LOOP INSERT INTO p VALUES (l); END LOOP; END \$\$; SELECT bool_or(line LIKE '%idx_places_search_name_grams%') FROM p"
  equals "$role 이전 조회는 이전 인덱스 사용" "t" <<<"SET ROLE $role; SET enable_seqscan=off; SET enable_indexscan=off; SET enable_indexonlyscan=off; CREATE TEMP TABLE p(line text); DO \$\$ DECLARE l text; BEGIN FOR l IN EXPLAIN SELECT id FROM places WHERE ${OLD//Q/$STARBUCKS} LOOP INSERT INTO p VALUES (l); END LOOP; END \$\$; SELECT bool_or(line LIKE '%idx_places_name_grams%') FROM p"
done
