-- 팔로우 요청을 지울 때 참조하는 알림을 찾는 인덱스. 없으면 지우는 요청마다 외래 키 확인이 알림 전체를 읽어, 요청이 많은 계정의 파기가 끝나지 않는다.
CREATE INDEX idx_notifications_follow_request
    ON notifications (follow_request_id)
    WHERE follow_request_id IS NOT NULL;
