-- 이름을 소문자로 바꾼 뒤 한 글자와 두 글자 조각으로 나눈다. 두 글자 한글 검색어에도 인덱스를 쓰기 위해서다.
-- 인덱스 식에 사용하므로 결과가 달라지게 바꾸려면 인덱스도 다시 만들어야 한다.
CREATE FUNCTION name_grams(t text) RETURNS text[]
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
STRICT
AS $$
    SELECT coalesce(array_agg(DISTINCT gram), '{}')
    FROM (
        SELECT substr(lowered, start, size) AS gram
        FROM (SELECT lower(t) AS lowered) AS source,
            generate_series(1, char_length(lowered)) AS start,
            generate_series(1, 2) AS size
        WHERE start + size - 1 <= char_length(lowered)
    ) AS grams
$$;

-- 이름 검색 후보를 좁힌다. 조회에서 name_grams(name) @> name_grams(검색어)와 실제 이름 조건을 함께 사용한다.
CREATE INDEX idx_places_name_grams
    ON places USING gin (name_grams(name));

-- 지도 영역 조회
CREATE INDEX idx_places_lat_lon
    ON places (latitude, longitude);

-- 장소 검색의 코드 포인트 순 정렬과 다음 페이지 조회
CREATE INDEX idx_places_name_order
    ON places (name COLLATE "C", id);
