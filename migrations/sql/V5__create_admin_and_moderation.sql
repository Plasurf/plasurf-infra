-- 초기 스키마: create_admin_and_moderation. 외래키는 V7에서 설정한다.

CREATE TABLE reports (
    id uuid NOT NULL,
    snapshot_id uuid NOT NULL,
    owner_profile_id_at_report uuid NOT NULL,
    owner_account_id_at_report uuid NOT NULL,
    reporter_profile_id uuid NOT NULL,
    reason_code text NOT NULL,
    description text,
    created_at timestamptz NOT NULL,
    retain_until timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE report_snapshots (
    id uuid NOT NULL,
    target_type text NOT NULL,
    target_id uuid NOT NULL,
    target_version bigint NOT NULL,
    payload jsonb NOT NULL,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE moderation_actions (
    id uuid NOT NULL,
    target_type text NOT NULL,
    target_id uuid NOT NULL,
    subject_profile_id uuid NOT NULL,
    action_type text NOT NULL,
    reason_text text NOT NULL,
    actor_admin_id uuid NOT NULL,
    reverses_action_id uuid,
    created_at timestamptz NOT NULL,
    ended_at timestamptz,
    retain_until timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE moderation_action_reports (
    action_id uuid NOT NULL,
    report_id uuid NOT NULL,
    PRIMARY KEY (action_id, report_id)
);

CREATE TABLE admin_accounts (
    id uuid NOT NULL,
    email text NOT NULL,
    password_hash text NOT NULL,
    status text NOT NULL,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    activated_at timestamptz,
    last_invitation_token_id uuid,
    invitation_delivery_status text,
    invitation_delivery_updated_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE admin_roles (
    code text NOT NULL,
    name text NOT NULL,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (code)
);

CREATE TABLE admin_role_assignments (
    id uuid NOT NULL,
    admin_account_id uuid NOT NULL,
    role_code text NOT NULL,
    granted_by_admin_id uuid,
    granted_at timestamptz NOT NULL,
    revoked_by_admin_id uuid,
    revoked_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE admin_account_tokens (
    id uuid NOT NULL,
    admin_account_id uuid NOT NULL,
    purpose text NOT NULL,
    token_hash bytea NOT NULL,
    issued_by_admin_id uuid,
    issued_at timestamptz NOT NULL,
    expires_at timestamptz,
    activated_at timestamptz,
    consumed_at timestamptz,
    revoked_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE admin_sessions (
    id uuid NOT NULL,
    admin_account_id uuid NOT NULL,
    session_token_hash bytea NOT NULL,
    created_at timestamptz NOT NULL,
    last_seen_at timestamptz NOT NULL,
    idle_expires_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    revoked_at timestamptz,
    PRIMARY KEY (id)
);
