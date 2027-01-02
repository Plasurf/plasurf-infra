-- 장소명 비교에 쓰는 값. NFC로 정규화한 뒤 유니코드 White_Space 문자를 모두 뺀다.
-- 인덱스 식에 사용하므로 결과가 달라지게 바꾸려면 인덱스도 다시 만들어야 한다.
CREATE FUNCTION place_search_name(t text) RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
    SELECT translate(
        normalize(t, NFC),
        U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000',
        ''
    )
$$;

-- 띄어쓰기를 무시하는 이름 검색의 후보를 좁힌다. 조회에서 name_grams(place_search_name(name)) @> name_grams(place_search_name(검색어))와
-- 실제 이름 조건을 함께 사용한다. 두 API가 전환될 때까지 idx_places_name_grams도 유지한다.
CREATE INDEX idx_places_search_name_grams
    ON places USING gin (name_grams(place_search_name(name)));
