-- 장소 카드의 저장 표시와 지도 NEW처럼 장소 ID로 기록을 찾는 조회에 사용한다.
-- 저장하지 않은 장소의 리뷰도 찾으므로 saved_at 조건을 두지 않는다.
CREATE INDEX idx_profile_places_place
    ON profile_places (place_id);
