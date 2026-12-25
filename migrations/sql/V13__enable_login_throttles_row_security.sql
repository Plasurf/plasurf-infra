-- 회원·관리자 백엔드는 자기 영역의 행만, worker는 만료된 행만 다룬다.
-- 역할은 스키마와 따로 준비할 수 있으므로 V9와 같이 current_user로 구분한다.
ALTER TABLE login_throttles ENABLE ROW LEVEL SECURITY;

CREATE POLICY login_throttles_member ON login_throttles
    USING (current_user = 'plasurf_member' AND realm = 'MEMBER')
    WITH CHECK (current_user = 'plasurf_member' AND realm = 'MEMBER');

CREATE POLICY login_throttles_admin ON login_throttles
    USING (current_user = 'plasurf_admin' AND realm = 'ADMIN')
    WITH CHECK (current_user = 'plasurf_admin' AND realm = 'ADMIN');

CREATE POLICY login_throttles_worker_select ON login_throttles
    FOR SELECT USING (current_user = 'plasurf_worker' AND expires_at <= statement_timestamp());

CREATE POLICY login_throttles_worker_delete ON login_throttles
    FOR DELETE USING (current_user = 'plasurf_worker' AND expires_at <= statement_timestamp());
