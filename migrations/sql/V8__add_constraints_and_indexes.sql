-- 테이블별 고유 제약, 검증 조건, 조회 인덱스를 정의한다.

-- accounts
CREATE UNIQUE INDEX uq_accounts_email
    ON accounts (lower(email))
    WHERE email IS NOT NULL;

ALTER TABLE accounts
    ADD CHECK (status IN ('ACTIVE', 'WITHDRAWAL_PENDING', 'PURGING', 'WITHDRAWN')),
    ADD CHECK (auth_version > 0);

-- profiles
CREATE UNIQUE INDEX uq_profiles_active_default
    ON profiles (account_id)
    WHERE status = 'ACTIVE' AND is_default;

CREATE UNIQUE INDEX uq_profiles_username
    ON profiles (lower(username))
    WHERE username IS NOT NULL;

CREATE INDEX idx_profiles_active_account
    ON profiles (account_id)
    WHERE status = 'ACTIVE';

ALTER TABLE profiles
    ADD CHECK (status IN ('ACTIVE', 'DELETED')),
    ADD CHECK (visibility IN ('PUBLIC', 'PRIVATE')),
    ADD CHECK (content_version > 0);

-- signup_sessions
ALTER TABLE signup_sessions
    ADD UNIQUE (session_token_hash),
    ADD CHECK ((provider IS NULL) = (provider_subject IS NULL));

-- consent_document_versions
ALTER TABLE consent_document_versions
    ADD UNIQUE (consent_code, effective_at);

-- oauth_identities
ALTER TABLE oauth_identities
    ADD UNIQUE (provider, provider_subject),
    ADD UNIQUE (account_id, provider),
    ADD CHECK (provider IN ('kakao', 'naver', 'google'));

-- member_oauth_requests
ALTER TABLE member_oauth_requests
    ADD UNIQUE (state_hash),
    ADD CHECK (provider IN ('kakao', 'naver', 'google')),
    ADD CHECK ((purpose = 'LINK'
        AND member_session_id IS NOT NULL)
        OR (purpose = 'SIGN_IN'
        AND member_session_id IS NULL)),
    ADD CHECK (expires_at > created_at);

CREATE INDEX idx_member_oauth_requests_expiry
    ON member_oauth_requests (expires_at, id);

CREATE INDEX idx_member_oauth_requests_session
    ON member_oauth_requests (member_session_id);

-- member_refresh_tokens
ALTER TABLE member_refresh_tokens
    ADD UNIQUE (token_hash),
    ADD CHECK (status IN ('ACTIVE', 'USED', 'REVOKED'));

CREATE UNIQUE INDEX uq_refresh_active_session
    ON member_refresh_tokens (session_id)
    WHERE status = 'ACTIVE';

-- email_verifications
ALTER TABLE email_verifications
    ADD CHECK ((purpose = 'SIGNUP'
        AND target_type = 'SIGNUP_SESSION')
        OR (purpose IN ('PASSWORD_RESET', 'WITHDRAWAL_REQUEST')
        AND target_type = 'ACCOUNT')
        OR (purpose = 'PROFILE_DELETE'
        AND target_type = 'PROFILE')),
    ADD CHECK (send_status IN ('PENDING', 'ACCEPTED', 'FAILED', 'UNKNOWN')),
    ADD CHECK (failed_attempts >= 0);

CREATE INDEX idx_email_verifications_signup
    ON email_verifications (purpose, email, accepted_at);

CREATE INDEX idx_email_verifications_target
    ON email_verifications (purpose, target_id, accepted_at);

-- login_throttles
ALTER TABLE login_throttles
    ADD CHECK (realm IN ('MEMBER', 'ADMIN')),
    ADD CHECK (scope_type IN ('ACCOUNT', 'SOURCE')),
    ADD CHECK (failure_count >= 0 AND penalty_level >= 0);

CREATE INDEX idx_login_throttles_expiry
    ON login_throttles (expires_at);

-- places
ALTER TABLE places
    ADD CHECK (business_status IN ('OPERATING', 'TEMPORARILY_CLOSED', 'CLOSED')),
    ADD CHECK (latitude BETWEEN -90 AND 90),
    ADD CHECK (longitude BETWEEN -180 AND 180),
    ADD CHECK (description IS NULL OR char_length(description) BETWEEN 1 AND 500),
    ADD CHECK (edit_version > 0);

-- place_photos
ALTER TABLE place_photos
    ADD UNIQUE (storage_key),
    ADD CONSTRAINT uq_place_photos_position UNIQUE (place_id, position) DEFERRABLE INITIALLY IMMEDIATE,
    ADD CHECK (position BETWEEN 1 AND 5);

-- place_photo_uploads
ALTER TABLE place_photo_uploads
    ADD CHECK (status IN ('PENDING', 'READY', 'FAILED', 'ATTACHED', 'DELETING'));

-- place_categories
ALTER TABLE place_categories
    ADD UNIQUE (code);

-- place_labels
ALTER TABLE place_labels
    ADD UNIQUE (code);

-- place_category_assignments
CREATE UNIQUE INDEX uq_place_primary_category
    ON place_category_assignments (place_id)
    WHERE is_primary;

-- profile_places
ALTER TABLE profile_places
    ADD UNIQUE (profile_id, place_id),
    ADD UNIQUE (review_id),
    ADD CHECK (status IN ('NONE', 'WANT_TO_VISIT', 'VISITED')),
    ADD CHECK (visibility IN ('PUBLIC', 'CLOSE_FRIENDS', 'PRIVATE')),
    ADD CHECK (rating BETWEEN 1 AND 5 AND mod(rating * 2, 1) = 0),
    ADD CHECK ((review_id IS NULL
        AND review_version IS NULL
        AND review_created_at IS NULL
        AND review_updated_at IS NULL)
        OR (review_id IS NOT NULL
        AND review_version IS NOT NULL
        AND review_version > 0
        AND review_created_at IS NOT NULL
        AND review_updated_at IS NOT NULL)),
    ADD CHECK (saved_icon_code IS NULL OR saved_at IS NOT NULL);

-- posts
ALTER TABLE posts
    ADD CHECK (content_version > 0);

-- media
ALTER TABLE media
    ADD UNIQUE (storage_key),
    ADD CHECK (status IN ('PENDING', 'READY', 'FAILED', 'DELETING'));

-- profile_place_photos
ALTER TABLE profile_place_photos
    ADD UNIQUE (profile_place_id, media_id),
    ADD CHECK (position BETWEEN 1 AND 10);

-- post_photos
ALTER TABLE post_photos
    ADD UNIQUE (post_id, media_id),
    ADD CHECK (position BETWEEN 1 AND 10);

-- follows
ALTER TABLE follows
    ADD CHECK (follower_profile_id <> followed_profile_id);

-- profile_blocks
ALTER TABLE profile_blocks
    ADD CHECK (blocker_profile_id <> blocked_profile_id);

-- follow_requests
ALTER TABLE follow_requests
    ADD CHECK (requester_profile_id <> target_profile_id),
    ADD CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED', 'CANCELED'));

CREATE UNIQUE INDEX uq_follow_requests_pending
    ON follow_requests (requester_profile_id, target_profile_id)
    WHERE status = 'PENDING';

-- notifications
ALTER TABLE notifications
    ADD CHECK (kind IN ('FOLLOW_REQUEST_RECEIVED', 'FOLLOW_REQUEST_APPROVED', 'FOLLOWER_ADDED'));

-- report_snapshots
ALTER TABLE report_snapshots
    ADD UNIQUE (target_type, target_id, target_version),
    ADD CHECK (target_type IN ('PROFILE', 'POST', 'REPRESENTATIVE_REVIEW')),
    ADD CHECK (target_version > 0);

-- reports
ALTER TABLE reports
    ADD UNIQUE (reporter_profile_id, snapshot_id);

CREATE INDEX idx_reports_snapshot_created
    ON reports (snapshot_id, created_at DESC, id DESC);

CREATE INDEX idx_reports_created
    ON reports (created_at DESC, id DESC);

CREATE INDEX idx_reports_owner_created
    ON reports (owner_profile_id_at_report, created_at DESC, id DESC);

-- moderation_actions
ALTER TABLE moderation_actions
    ADD UNIQUE (reverses_action_id),
    ADD CHECK (target_type IN ('PROFILE', 'POST', 'REPRESENTATIVE_REVIEW')),
    ADD CHECK (action_type IN ('RESTRICT_VISIBILITY', 'RELEASE_VISIBILITY')),
    ADD CHECK (char_length(reason_text) BETWEEN 1 AND 1000);

CREATE UNIQUE INDEX uq_moderation_active
    ON moderation_actions (target_type, target_id)
    WHERE action_type = 'RESTRICT_VISIBILITY' AND ended_at IS NULL;

-- moderation_action_reports
CREATE INDEX idx_moderation_action_reports_report
    ON moderation_action_reports (report_id);

-- admin_accounts
ALTER TABLE admin_accounts
    ADD CHECK (status IN ('INVITED', 'ACTIVE'));

CREATE UNIQUE INDEX uq_admin_accounts_email
    ON admin_accounts (lower(email));

-- admin_role_assignments
CREATE UNIQUE INDEX uq_admin_role_active
    ON admin_role_assignments (admin_account_id, role_code)
    WHERE revoked_at IS NULL;

CREATE UNIQUE INDEX uq_admin_owner_active
    ON admin_role_assignments (role_code)
    WHERE revoked_at IS NULL AND role_code = 'OWNER';

-- admin_account_tokens
ALTER TABLE admin_account_tokens
    ADD UNIQUE (token_hash),
    ADD CHECK (purpose IN ('INVITATION', 'PASSWORD_RESET'));

CREATE UNIQUE INDEX uq_admin_active_reset
    ON admin_account_tokens (admin_account_id)
    WHERE purpose = 'PASSWORD_RESET' AND consumed_at IS NULL AND revoked_at IS NULL;

CREATE UNIQUE INDEX uq_admin_active_invitation
    ON admin_account_tokens (admin_account_id)
    WHERE purpose = 'INVITATION' AND activated_at IS NOT NULL AND consumed_at IS NULL AND revoked_at IS NULL;

-- admin_sessions
ALTER TABLE admin_sessions
    ADD UNIQUE (session_token_hash);

-- account_purge_jobs
ALTER TABLE account_purge_jobs
    ADD UNIQUE (account_id),
    ADD CHECK (status IN ('QUEUED', 'RUNNING', 'RETRY_WAIT', 'COMPLETED')),
    ADD CHECK (attempt_count >= 0);

-- media_deletion_jobs
ALTER TABLE media_deletion_jobs
    ADD CHECK (status IN ('QUEUED', 'RUNNING', 'RETRY_WAIT', 'COMPLETED')),
    ADD CHECK (attempt_count >= 0);

CREATE INDEX idx_media_deletion_owner_status
    ON media_deletion_jobs (owner_profile_id, status);

-- audit_outbox
ALTER TABLE audit_outbox
    ADD CHECK (attempt_count >= 0);

-- accounts
ALTER TABLE accounts
    ADD CHECK ((status = 'ACTIVE'
        AND withdrawal_requested_at IS NULL
        AND purge_after IS NULL
        AND withdrawn_at IS NULL)
        OR (status IN ('WITHDRAWAL_PENDING', 'PURGING')
        AND withdrawal_requested_at IS NOT NULL
        AND purge_after IS NOT NULL
        AND withdrawn_at IS NULL)
        OR (status = 'WITHDRAWN'
        AND withdrawal_requested_at IS NOT NULL
        AND purge_after IS NOT NULL
        AND withdrawn_at IS NOT NULL
        AND email IS NULL
        AND email_verified_at IS NULL));

-- profiles
ALTER TABLE profiles
    ADD CHECK ((status = 'ACTIVE'
        AND username IS NOT NULL
        AND visibility IS NOT NULL
        AND deleted_at IS NULL)
        OR (status = 'DELETED'
        AND username IS NULL
        AND nickname IS NULL
        AND bio IS NULL
        AND photo_media_id IS NULL
        AND visibility IS NULL
        AND NOT is_default
        AND deleted_at IS NOT NULL));

-- profile_places
ALTER TABLE profile_places
    ADD CHECK (memo IS NULL OR char_length(memo) <= 500),
    ADD CHECK (review IS NULL OR char_length(review) <= 2000);

-- posts
ALTER TABLE posts
    ADD CHECK (body IS NULL OR char_length(body) <= 2000);

-- reports
ALTER TABLE reports
    ADD CHECK (description IS NULL OR char_length(description) <= 1000);
