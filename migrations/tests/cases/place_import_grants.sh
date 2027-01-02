# shellcheck shell=bash
# 상권정보 첫 적재 계정(plasurf_import)의 권한을 확인한다.

sql <<<"CREATE ROLE plasurf_import LOGIN"
migrate
sql <<'SQL'
INSERT INTO place_categories(id,code,name,icon_code,active,created_at,updated_at)
VALUES ('00000000-0000-0000-0000-000000000001','cafe','카페','coffee',true,now(),now());
SQL

A="SET ROLE plasurf_import;"
equals "장소, 대표 카테고리, 외부 ID, 업종 매핑 추가" "1" <<<"$A
INSERT INTO place_category_mappings(provider,source_category,category_id,created_at) VALUES ('semas','I21201','00000000-0000-0000-0000-000000000001',now());
INSERT INTO places(id,name,latitude,longitude,created_at,updated_at) VALUES ('00000000-0000-0000-0000-000000000002','가게',37.5,127,now(),now());
INSERT INTO place_category_assignments(place_id,category_id,is_primary) VALUES ('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001',true);
INSERT INTO place_external_ids(provider,external_id,place_id,fetched_at,created_at) VALUES ('semas','A1','00000000-0000-0000-0000-000000000002',now(),now());
SELECT count(*) FROM places p JOIN place_category_assignments a ON a.place_id = p.id JOIN place_external_ids e ON e.place_id = p.id"

for table in places place_category_assignments place_external_ids place_category_mappings place_categories; do
  rejects "$table 삭제 거절" "permission denied" <<<"$A DELETE FROM $table"
done
rejects "장소 수정 거절" "permission denied" <<<"$A UPDATE places SET name='x'"
rejects "카테고리 추가 거절" "permission denied" <<<"$A INSERT INTO place_categories(id,code,name,icon_code,created_at,updated_at) VALUES (gen_random_uuid(),'bar','술집','wine',now(),now())"
rejects "카테고리 잠금 거절" "permission denied" <<<"$A SELECT 1 FROM place_categories FOR SHARE"
equals "이 밖의 테이블 권한 없음" "place_categories:SELECT,place_category_assignments:INSERT,place_category_assignments:SELECT,place_category_mappings:INSERT,place_category_mappings:SELECT,place_external_ids:INSERT,place_external_ids:SELECT,places:INSERT,places:SELECT" <<<"SELECT string_agg(table_name||':'||privilege_type,',' ORDER BY table_name,privilege_type) FROM information_schema.role_table_grants WHERE grantee='plasurf_import'"
equals "컬럼 단위 권한 없음" "0" <<<"SELECT count(*) FROM pg_attribute WHERE attacl::text LIKE '%plasurf_import%'"
rejects "제한 종료 함수 거절" "permission denied" <<<"$A SELECT end_deleted_target_restriction('POST',gen_random_uuid())"
