-- 초기 스키마: create_background_jobs_and_audit. 외래키는 V7에서 설정한다.

CREATE TABLE account_purge_jobs (
    id uuid NOT NULL,
    account_id uuid NOT NULL,
    status text NOT NULL,
    attempt_count integer NOT NULL DEFAULT 0,
    next_attempt_at timestamptz,
    lease_until timestamptz,
    claim_token uuid,
    last_error_code text,
    db_cleanup_completed_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    completed_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE media_deletion_jobs (
    id uuid NOT NULL,
    account_purge_job_id uuid,
    owner_profile_id uuid,
    object_key text NOT NULL,
    object_version text,
    status text NOT NULL,
    attempt_count integer NOT NULL DEFAULT 0,
    next_attempt_at timestamptz,
    lease_until timestamptz,
    claim_token uuid,
    last_error_code text,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    completed_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE audit_outbox (
    event_id uuid NOT NULL,
    event_type text NOT NULL,
    payload jsonb NOT NULL,
    occurred_at timestamptz NOT NULL,
    attempt_count integer NOT NULL DEFAULT 0,
    next_attempt_at timestamptz NOT NULL,
    lease_until timestamptz,
    claim_token uuid,
    published_at timestamptz,
    PRIMARY KEY (event_id)
);
