-- 만료된 세션을 지울 때 참조하는 행을 찾는 인덱스. 없으면 지우는 행마다 외래 키 확인이 표 전체를 읽는다.
CREATE INDEX idx_member_refresh_tokens_session
    ON member_refresh_tokens (session_id);

CREATE INDEX idx_member_refresh_tokens_replaced_by
    ON member_refresh_tokens (replaced_by_id)
    WHERE replaced_by_id IS NOT NULL;

CREATE INDEX idx_email_verifications_session
    ON email_verifications (session_id)
    WHERE session_id IS NOT NULL;
