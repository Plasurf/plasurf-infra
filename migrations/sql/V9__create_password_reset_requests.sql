CREATE TABLE password_reset_requests (
    id uuid PRIMARY KEY,
    realm text NOT NULL,
    scope_type text NOT NULL,
    scope_key bytea NOT NULL,
    requested_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    CONSTRAINT chk_password_reset_requests_realm CHECK (realm IN ('MEMBER', 'ADMIN')),
    CONSTRAINT chk_password_reset_requests_scope_type CHECK (scope_type IN ('SOURCE', 'EMAIL')),
    CONSTRAINT chk_password_reset_requests_expiry CHECK (expires_at = requested_at + interval '60 minutes')
);

CREATE INDEX idx_password_reset_requests_scope_requested
    ON password_reset_requests (realm, scope_type, scope_key, requested_at);

CREATE INDEX idx_password_reset_requests_expiry
    ON password_reset_requests (expires_at);

ALTER TABLE password_reset_requests ENABLE ROW LEVEL SECURITY;

-- Service roles can be provisioned separately from the schema. The Flyway
-- permission callback grants table access only to the roles that exist.
CREATE POLICY password_reset_requests_member_select ON password_reset_requests
    FOR SELECT USING (current_user = 'plasurf_member' AND realm = 'MEMBER');

CREATE POLICY password_reset_requests_member_insert ON password_reset_requests
    FOR INSERT WITH CHECK (current_user = 'plasurf_member' AND realm = 'MEMBER');

CREATE POLICY password_reset_requests_admin_select ON password_reset_requests
    FOR SELECT USING (current_user = 'plasurf_admin' AND realm = 'ADMIN');

CREATE POLICY password_reset_requests_admin_insert ON password_reset_requests
    FOR INSERT WITH CHECK (current_user = 'plasurf_admin' AND realm = 'ADMIN');

CREATE POLICY password_reset_requests_worker_select ON password_reset_requests
    FOR SELECT USING (current_user = 'plasurf_worker' AND expires_at <= statement_timestamp());

CREATE POLICY password_reset_requests_worker_delete ON password_reset_requests
    FOR DELETE USING (current_user = 'plasurf_worker' AND expires_at <= statement_timestamp());
