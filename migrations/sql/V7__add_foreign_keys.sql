-- 테이블 생성 후 외래키와 복합 참조를 연결한다.

-- profiles
ALTER TABLE profiles
    ADD CONSTRAINT fk_profiles_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- account_consents
ALTER TABLE account_consents
    ADD CONSTRAINT fk_account_consents_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- password_credentials
ALTER TABLE password_credentials
    ADD CONSTRAINT fk_password_credentials_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- oauth_identities
ALTER TABLE oauth_identities
    ADD CONSTRAINT fk_oauth_identities_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- member_oauth_requests
ALTER TABLE member_oauth_requests
    ADD CONSTRAINT fk_member_oauth_requests_member_session_id
        FOREIGN KEY (member_session_id)
        REFERENCES member_sessions (id)
        ON DELETE CASCADE;

-- member_sessions
ALTER TABLE member_sessions
    ADD CONSTRAINT fk_member_sessions_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- member_refresh_tokens
ALTER TABLE member_refresh_tokens
    ADD CONSTRAINT fk_member_refresh_tokens_session_id
        FOREIGN KEY (session_id)
        REFERENCES member_sessions (id);

ALTER TABLE member_refresh_tokens
    ADD CONSTRAINT fk_member_refresh_tokens_replaced_by_id
        FOREIGN KEY (replaced_by_id)
        REFERENCES member_refresh_tokens (id);

-- email_verifications
ALTER TABLE email_verifications
    ADD CONSTRAINT fk_email_verifications_session_id
        FOREIGN KEY (session_id)
        REFERENCES member_sessions (id);

-- place_photos
ALTER TABLE place_photos
    ADD CONSTRAINT fk_place_photos_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

-- place_photo_uploads
ALTER TABLE place_photo_uploads
    ADD CONSTRAINT fk_place_photo_uploads_created_by_admin_id
        FOREIGN KEY (created_by_admin_id)
        REFERENCES admin_accounts (id);

-- place_category_assignments
ALTER TABLE place_category_assignments
    ADD CONSTRAINT fk_place_category_assignments_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

ALTER TABLE place_category_assignments
    ADD CONSTRAINT fk_place_category_assignments_category_id
        FOREIGN KEY (category_id)
        REFERENCES place_categories (id);

-- place_label_assignments
ALTER TABLE place_label_assignments
    ADD CONSTRAINT fk_place_label_assignments_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

ALTER TABLE place_label_assignments
    ADD CONSTRAINT fk_place_label_assignments_label_id
        FOREIGN KEY (label_id)
        REFERENCES place_labels (id);

-- place_external_ids
ALTER TABLE place_external_ids
    ADD CONSTRAINT fk_place_external_ids_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

-- place_category_mappings
ALTER TABLE place_category_mappings
    ADD CONSTRAINT fk_place_category_mappings_category_id
        FOREIGN KEY (category_id)
        REFERENCES place_categories (id);

-- profile_places
ALTER TABLE profile_places
    ADD CONSTRAINT fk_profile_places_profile_id
        FOREIGN KEY (profile_id)
        REFERENCES profiles (id);

ALTER TABLE profile_places
    ADD CONSTRAINT fk_profile_places_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

-- posts
ALTER TABLE posts
    ADD CONSTRAINT fk_posts_author_profile_id
        FOREIGN KEY (author_profile_id)
        REFERENCES profiles (id);

ALTER TABLE posts
    ADD CONSTRAINT fk_posts_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id);

-- post_creation_keys
ALTER TABLE post_creation_keys
    ADD CONSTRAINT fk_post_creation_keys_profile_id
        FOREIGN KEY (profile_id)
        REFERENCES profiles (id);

-- media
ALTER TABLE media
    ADD CONSTRAINT fk_media_owner_profile_id
        FOREIGN KEY (owner_profile_id)
        REFERENCES profiles (id);

-- profile_place_photos
ALTER TABLE profile_place_photos
    ADD CONSTRAINT fk_profile_place_photos_profile_place_id
        FOREIGN KEY (profile_place_id)
        REFERENCES profile_places (id);

ALTER TABLE profile_place_photos
    ADD CONSTRAINT fk_profile_place_photos_media_id
        FOREIGN KEY (media_id)
        REFERENCES media (id);

-- post_photos
ALTER TABLE post_photos
    ADD CONSTRAINT fk_post_photos_post_id
        FOREIGN KEY (post_id)
        REFERENCES posts (id);

ALTER TABLE post_photos
    ADD CONSTRAINT fk_post_photos_media_id
        FOREIGN KEY (media_id)
        REFERENCES media (id);

-- follows
ALTER TABLE follows
    ADD CONSTRAINT fk_follows_follower_profile_id
        FOREIGN KEY (follower_profile_id)
        REFERENCES profiles (id);

ALTER TABLE follows
    ADD CONSTRAINT fk_follows_followed_profile_id
        FOREIGN KEY (followed_profile_id)
        REFERENCES profiles (id);

-- follow_requests
ALTER TABLE follow_requests
    ADD CONSTRAINT fk_follow_requests_requester_profile_id
        FOREIGN KEY (requester_profile_id)
        REFERENCES profiles (id);

ALTER TABLE follow_requests
    ADD CONSTRAINT fk_follow_requests_target_profile_id
        FOREIGN KEY (target_profile_id)
        REFERENCES profiles (id);

-- profile_blocks
ALTER TABLE profile_blocks
    ADD CONSTRAINT fk_profile_blocks_blocker_profile_id
        FOREIGN KEY (blocker_profile_id)
        REFERENCES profiles (id);

ALTER TABLE profile_blocks
    ADD CONSTRAINT fk_profile_blocks_blocked_profile_id
        FOREIGN KEY (blocked_profile_id)
        REFERENCES profiles (id);

-- notifications
ALTER TABLE notifications
    ADD CONSTRAINT fk_notifications_recipient_profile_id
        FOREIGN KEY (recipient_profile_id)
        REFERENCES profiles (id);

ALTER TABLE notifications
    ADD CONSTRAINT fk_notifications_actor_profile_id
        FOREIGN KEY (actor_profile_id)
        REFERENCES profiles (id);

ALTER TABLE notifications
    ADD CONSTRAINT fk_notifications_follow_request_id
        FOREIGN KEY (follow_request_id)
        REFERENCES follow_requests (id);

-- reports
ALTER TABLE reports
    ADD CONSTRAINT fk_reports_snapshot_id
        FOREIGN KEY (snapshot_id)
        REFERENCES report_snapshots (id);

ALTER TABLE reports
    ADD CONSTRAINT fk_reports_owner_profile_id_at_report
        FOREIGN KEY (owner_profile_id_at_report)
        REFERENCES profiles (id);

ALTER TABLE reports
    ADD CONSTRAINT fk_reports_owner_account_id_at_report
        FOREIGN KEY (owner_account_id_at_report)
        REFERENCES accounts (id);

ALTER TABLE reports
    ADD CONSTRAINT fk_reports_reporter_profile_id
        FOREIGN KEY (reporter_profile_id)
        REFERENCES profiles (id);

-- moderation_actions
ALTER TABLE moderation_actions
    ADD CONSTRAINT fk_moderation_actions_subject_profile_id
        FOREIGN KEY (subject_profile_id)
        REFERENCES profiles (id);

ALTER TABLE moderation_actions
    ADD CONSTRAINT fk_moderation_actions_actor_admin_id
        FOREIGN KEY (actor_admin_id)
        REFERENCES admin_accounts (id);

ALTER TABLE moderation_actions
    ADD CONSTRAINT fk_moderation_actions_reverses_action_id
        FOREIGN KEY (reverses_action_id)
        REFERENCES moderation_actions (id);

-- moderation_action_reports
ALTER TABLE moderation_action_reports
    ADD CONSTRAINT fk_moderation_action_reports_action_id
        FOREIGN KEY (action_id)
        REFERENCES moderation_actions (id);

ALTER TABLE moderation_action_reports
    ADD CONSTRAINT fk_moderation_action_reports_report_id
        FOREIGN KEY (report_id)
        REFERENCES reports (id);

-- account_purge_jobs
ALTER TABLE account_purge_jobs
    ADD CONSTRAINT fk_account_purge_jobs_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id);

-- media_deletion_jobs
ALTER TABLE media_deletion_jobs
    ADD CONSTRAINT fk_media_deletion_jobs_account_purge_job_id
        FOREIGN KEY (account_purge_job_id)
        REFERENCES account_purge_jobs (id);

ALTER TABLE media_deletion_jobs
    ADD CONSTRAINT fk_media_deletion_jobs_owner_profile_id
        FOREIGN KEY (owner_profile_id)
        REFERENCES profiles (id);

-- admin_role_assignments
ALTER TABLE admin_role_assignments
    ADD CONSTRAINT fk_admin_role_assignments_admin_account_id
        FOREIGN KEY (admin_account_id)
        REFERENCES admin_accounts (id);

ALTER TABLE admin_role_assignments
    ADD CONSTRAINT fk_admin_role_assignments_role_code
        FOREIGN KEY (role_code)
        REFERENCES admin_roles (code);

ALTER TABLE admin_role_assignments
    ADD CONSTRAINT fk_admin_role_assignments_granted_by_admin_id
        FOREIGN KEY (granted_by_admin_id)
        REFERENCES admin_accounts (id);

ALTER TABLE admin_role_assignments
    ADD CONSTRAINT fk_admin_role_assignments_revoked_by_admin_id
        FOREIGN KEY (revoked_by_admin_id)
        REFERENCES admin_accounts (id);

-- admin_account_tokens
ALTER TABLE admin_account_tokens
    ADD CONSTRAINT fk_admin_account_tokens_admin_account_id
        FOREIGN KEY (admin_account_id)
        REFERENCES admin_accounts (id);

ALTER TABLE admin_account_tokens
    ADD CONSTRAINT fk_admin_account_tokens_issued_by_admin_id
        FOREIGN KEY (issued_by_admin_id)
        REFERENCES admin_accounts (id);

-- admin_sessions
ALTER TABLE admin_sessions
    ADD CONSTRAINT fk_admin_sessions_admin_account_id
        FOREIGN KEY (admin_account_id)
        REFERENCES admin_accounts (id);

-- account_consents
ALTER TABLE account_consents
    ADD CONSTRAINT fk_account_consents_document
        FOREIGN KEY (consent_code, version)
        REFERENCES consent_document_versions (consent_code, version);

-- media
ALTER TABLE media
    ADD CONSTRAINT uq_media_id_owner UNIQUE (id, owner_profile_id);

-- profiles
ALTER TABLE profiles
    ADD CONSTRAINT fk_profiles_photo_owner
        FOREIGN KEY (photo_media_id, id)
        REFERENCES media (id, owner_profile_id);
