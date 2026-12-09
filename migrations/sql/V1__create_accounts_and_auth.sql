-- 초기 스키마: create_accounts_and_auth. 외래키는 V7에서 설정한다.

CREATE TABLE accounts (
    id uuid NOT NULL,
    email text,
    email_verified_at timestamptz,
    status text NOT NULL,
    auth_version bigint NOT NULL DEFAULT 1,
    withdrawal_requested_at timestamptz,
    purge_after timestamptz,
    withdrawn_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE profiles (
    id uuid NOT NULL,
    account_id uuid NOT NULL,
    status text NOT NULL DEFAULT 'ACTIVE',
    is_default boolean NOT NULL,
    username text,
    nickname text,
    bio text,
    photo_media_id uuid,
    visibility text,
    content_version bigint NOT NULL DEFAULT 1,
    deleted_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE profile_username_reservations (
    username text NOT NULL,
    reserved_until timestamptz NOT NULL,
    PRIMARY KEY (username)
);

CREATE TABLE signup_sessions (
    id uuid NOT NULL,
    session_token_hash bytea NOT NULL,
    provider text,
    provider_subject text,
    created_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    consumed_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE account_consents (
    account_id uuid NOT NULL,
    consent_code text NOT NULL,
    version text NOT NULL,
    accepted_at timestamptz NOT NULL,
    PRIMARY KEY (account_id, consent_code, version)
);

CREATE TABLE consent_document_versions (
    consent_code text NOT NULL,
    version text NOT NULL,
    title text NOT NULL,
    content_key text NOT NULL,
    content_hash bytea NOT NULL,
    published_at timestamptz NOT NULL,
    effective_at timestamptz NOT NULL,
    PRIMARY KEY (consent_code, version)
);

CREATE TABLE password_credentials (
    account_id uuid NOT NULL,
    password_hash text NOT NULL,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (account_id)
);

CREATE TABLE oauth_identities (
    id uuid NOT NULL,
    account_id uuid NOT NULL,
    provider text NOT NULL,
    provider_subject text NOT NULL,
    linked_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE member_oauth_requests (
    id uuid NOT NULL,
    state_hash bytea NOT NULL,
    provider text NOT NULL,
    purpose text NOT NULL,
    browser_binding_hash bytea NOT NULL,
    member_session_id uuid,
    return_path text,
    pkce_verifier text,
    oidc_nonce_hash bytea,
    created_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE member_sessions (
    id uuid NOT NULL,
    account_id uuid NOT NULL,
    created_at timestamptz NOT NULL,
    last_seen_at timestamptz NOT NULL,
    idle_expires_at timestamptz NOT NULL,
    absolute_expires_at timestamptz NOT NULL,
    revoked_at timestamptz,
    revoke_reason text,
    PRIMARY KEY (id)
);

CREATE TABLE member_refresh_tokens (
    id uuid NOT NULL,
    session_id uuid NOT NULL,
    token_hash bytea NOT NULL,
    status text NOT NULL,
    issued_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    consumed_at timestamptz,
    revoked_at timestamptz,
    replaced_by_id uuid,
    PRIMARY KEY (id)
);

CREATE TABLE email_verifications (
    id uuid NOT NULL,
    purpose text NOT NULL,
    target_type text NOT NULL,
    target_id uuid NOT NULL,
    email text NOT NULL,
    session_id uuid,
    secret_digest bytea NOT NULL,
    send_status text NOT NULL,
    send_deadline_at timestamptz NOT NULL,
    accepted_at timestamptz,
    failed_attempts integer NOT NULL DEFAULT 0,
    issued_at timestamptz,
    expires_at timestamptz,
    verified_at timestamptz,
    consumed_at timestamptz,
    invalidated_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE login_throttles (
    realm text NOT NULL,
    scope_type text NOT NULL,
    scope_key bytea NOT NULL,
    window_started_at timestamptz NOT NULL,
    failure_count integer NOT NULL DEFAULT 0,
    penalty_level integer NOT NULL DEFAULT 0,
    blocked_until timestamptz,
    last_failed_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    PRIMARY KEY (realm, scope_type, scope_key)
);
