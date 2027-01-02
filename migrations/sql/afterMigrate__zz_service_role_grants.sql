-- 로컬 회원 권한 콜백이 테이블 권한을 초기화한 뒤 실행한다.
-- 새 마이그레이션이 없어도 실행되므로 나중에 만든 역할에도 권한을 준다.
DO $$
BEGIN
    -- 회원 백엔드. 새 테이블은 여기에 추가하기 전까지 읽거나 쓸 수 없다.
    -- login_throttles, password_reset_requests와 제한 종료 함수의 권한은 따로 부여한다. 관리자 테이블에는 권한을 주지 않는다.
    -- V6보다 앞선 버전까지만 적용하면 일부 테이블이 없으므로 건너뛴다.
    IF to_regclass('audit_outbox') IS NOT NULL AND to_regrole('plasurf_member') IS NOT NULL THEN
        GRANT SELECT, INSERT, UPDATE, DELETE ON
            -- 계정, 프로필, 인증
            accounts, profiles, profile_username_reservations, signup_sessions, account_consents,
            password_credentials, oauth_identities, member_oauth_requests, member_sessions,
            member_refresh_tokens, email_verifications,
            -- 장소 기록, 게시글, 미디어
            profile_places, posts, post_creation_keys, media, profile_place_photos, post_photos,
            -- 소셜 관계, 알림
            follows, follow_requests, profile_blocks, notifications,
            -- 신고, 스냅샷
            reports, report_snapshots
        TO plasurf_member;

        -- 파일 삭제 작업과 감사 이벤트는 등록만 한다. 상태는 worker가 갱신한다.
        GRANT SELECT, INSERT ON media_deletion_jobs, audit_outbox TO plasurf_member;

        -- 관리자 백엔드, worker와 동의 문서 등록 Job이 쓰는 테이블은 읽기만 한다.
        GRANT SELECT ON
            consent_document_versions,
            places, place_photos, place_photo_uploads, place_categories, place_category_assignments,
            place_labels, place_label_assignments, place_external_ids, place_category_mappings,
            moderation_actions, moderation_action_reports,
            account_purge_jobs
        TO plasurf_member;
    END IF;

    -- 관리자 백엔드. 회원의 인증 정보와 소셜 관계에는 권한을 주지 않는다.
    IF to_regclass('audit_outbox') IS NOT NULL AND to_regrole('plasurf_admin') IS NOT NULL THEN
        GRANT SELECT, INSERT, UPDATE, DELETE ON
            -- 관리자 계정, 역할, 인증
            admin_accounts, admin_roles, admin_role_assignments, admin_account_tokens, admin_sessions,
            -- 장소, 사진, 분류
            places, place_photos, place_photo_uploads, place_categories, place_category_assignments,
            place_labels, place_label_assignments
        TO plasurf_admin;

        -- 제한 기록은 지우지 않는다. 보관 기한이 지난 기록은 worker가 정리한다.
        GRANT SELECT, INSERT, UPDATE ON moderation_actions TO plasurf_admin;
        GRANT SELECT, INSERT ON moderation_action_reports TO plasurf_admin;

        -- 파일 삭제 작업과 감사 이벤트는 등록만 한다. 상태는 worker가 갱신한다.
        GRANT SELECT, INSERT ON media_deletion_jobs, audit_outbox TO plasurf_admin;

        -- 신고 처리와 장소 관리에 필요한 회원 자료는 읽기만 한다.
        GRANT SELECT ON
            accounts, profiles, profile_places, posts, media, profile_place_photos, post_photos,
            reports, report_snapshots,
            place_external_ids, place_category_mappings
        TO plasurf_admin;

        -- 조치에 연결할 신고를 FOR SHARE로 잠그려면 한 컬럼 이상의 UPDATE 권한이 필요하다. 신고 내용은 바꿀 수 없다.
        GRANT UPDATE (id) ON reports TO plasurf_admin;

        -- 제한할 대상도 FOR SHARE로 잠가 회원의 삭제와 차례로 처리한다. id 외의 회원 자료는 바꿀 수 없다.
        GRANT UPDATE (id) ON posts, profiles, profile_places TO plasurf_admin;
    END IF;

    -- V13보다 앞선 버전까지만 적용하면 행 수준 보안이 없으므로 권한을 주지 않는다.
    IF EXISTS (SELECT 1 FROM pg_class WHERE oid = to_regclass('login_throttles') AND relrowsecurity) THEN
        IF to_regrole('plasurf_member') IS NOT NULL THEN
            GRANT SELECT, INSERT, UPDATE, DELETE ON login_throttles TO plasurf_member;
        END IF;

        IF to_regrole('plasurf_admin') IS NOT NULL THEN
            GRANT SELECT, INSERT, UPDATE, DELETE ON login_throttles TO plasurf_admin;
        END IF;

        IF to_regrole('plasurf_worker') IS NOT NULL THEN
            GRANT SELECT, DELETE ON login_throttles TO plasurf_worker;
        END IF;
    END IF;

    -- 동의 문서 등록 Job 전용 계정. 등록한 문서를 바꾸거나 지울 수 없다.
    IF to_regclass('consent_document_versions') IS NOT NULL AND to_regrole('plasurf_consent') IS NOT NULL THEN
        GRANT SELECT, INSERT ON consent_document_versions TO plasurf_consent;
    END IF;

    -- 상권정보 첫 적재 Job 전용 계정. 장소를 추가만 하고 기존 행을 바꾸거나 지울 수 없다. 카테고리는 읽기만 한다.
    IF to_regclass('place_category_mappings') IS NOT NULL AND to_regrole('plasurf_import') IS NOT NULL THEN
        GRANT SELECT, INSERT ON
            places, place_category_assignments, place_external_ids, place_category_mappings
        TO plasurf_import;
        GRANT SELECT ON place_categories TO plasurf_import;
    END IF;

    -- 이미지 처리기. 변환 결과를 반영하고 파일 삭제 작업을 등록만 한다. 회원 이미지와 장소 사진 업로드 외의 자료는 읽을 수 없다.
    IF to_regclass('media_deletion_jobs') IS NOT NULL AND to_regrole('plasurf_media') IS NOT NULL THEN
        GRANT SELECT, UPDATE ON media, place_photo_uploads TO plasurf_media;
        GRANT INSERT ON media_deletion_jobs TO plasurf_media;
    END IF;

    -- 주기 작업. 감사 이벤트와 파일 삭제 작업은 처리 상태만 바꾸고 내용은 바꿀 수 없다.
    IF to_regclass('audit_outbox') IS NOT NULL AND to_regrole('plasurf_worker') IS NOT NULL THEN
        GRANT SELECT, UPDATE (attempt_count, next_attempt_at, lease_until, claim_token, published_at)
            ON audit_outbox TO plasurf_worker;
        GRANT SELECT, UPDATE (status, attempt_count, next_attempt_at, lease_until, claim_token, last_error_code, updated_at, completed_at)
            ON media_deletion_jobs TO plasurf_worker;

        -- 만료 정리. 기한이 지난 행을 지우고 파일 삭제 작업을 등록한다.
        GRANT SELECT, DELETE ON
            member_sessions, member_refresh_tokens, email_verifications, member_oauth_requests, signup_sessions,
            account_consents, profile_username_reservations, post_creation_keys,
            admin_sessions, admin_account_tokens,
            reports, report_snapshots, moderation_actions, moderation_action_reports
        TO plasurf_worker;
        GRANT DELETE ON audit_outbox TO plasurf_worker;
        GRANT INSERT ON media_deletion_jobs TO plasurf_worker;

        -- 쓰지 않는 이미지는 상태만 바꾸고 행을 남긴다.
        GRANT SELECT, UPDATE (status, error_code, source_storage_key, updated_at) ON media TO plasurf_worker;
        GRANT SELECT, UPDATE (status, error_code, source_storage_key, display_storage_key) ON place_photo_uploads TO plasurf_worker;

        -- 기한과 이미지 연결을 확인하는 컬럼만 읽는다.
        GRANT SELECT (id, status, purge_after, withdrawn_at) ON accounts TO plasurf_worker;
        GRANT SELECT (id, account_id, status, username, photo_media_id) ON profiles TO plasurf_worker;
        GRANT SELECT (media_id) ON profile_place_photos, post_photos TO plasurf_worker;

        -- 행을 잠그려면 한 컬럼 이상의 UPDATE 권한이 필요하다. id 외의 값은 바꿀 수 없다.
        GRANT UPDATE (id) ON reports, report_snapshots TO plasurf_worker;

        -- 계정 파기. 콘텐츠와 인증 정보는 지울 행을 찾는 컬럼만 읽는다. 계정과 프로필은 행을 남기고 식별 정보를 비운다.
        GRANT DELETE ON
            posts, post_photos, profile_places, profile_place_photos, password_credentials, oauth_identities
        TO plasurf_worker;
        GRANT SELECT (id, author_profile_id) ON posts TO plasurf_worker;
        GRANT SELECT (post_id) ON post_photos TO plasurf_worker;
        GRANT SELECT (id, profile_id) ON profile_places TO plasurf_worker;
        GRANT SELECT (profile_place_id) ON profile_place_photos TO plasurf_worker;
        GRANT SELECT (account_id) ON password_credentials, oauth_identities TO plasurf_worker;
        GRANT SELECT, DELETE ON follows, follow_requests, profile_blocks, notifications TO plasurf_worker;
        GRANT UPDATE (status, email, email_verified_at, withdrawn_at, updated_at) ON accounts TO plasurf_worker;
        GRANT UPDATE (status, is_default, username, nickname, bio, photo_media_id, visibility, deleted_at, updated_at)
            ON profiles TO plasurf_worker;
        GRANT INSERT, UPDATE (reserved_until) ON profile_username_reservations TO plasurf_worker;
        GRANT INSERT ON audit_outbox TO plasurf_worker;
        GRANT SELECT, INSERT, UPDATE (status, attempt_count, next_attempt_at, lease_until, claim_token, last_error_code,
            db_cleanup_completed_at, updated_at, completed_at)
            ON account_purge_jobs TO plasurf_worker;
    END IF;

    -- 현재 위치 동의. 회원 백엔드는 동의를 추가하고 종료만 기록하며, 지난 이력은 worker가 지운다.
    IF to_regclass('account_location_consents') IS NOT NULL THEN
        IF to_regrole('plasurf_member') IS NOT NULL THEN
            GRANT SELECT, INSERT, UPDATE (ended_at, end_reason) ON account_location_consents TO plasurf_member;
        END IF;

        IF to_regrole('plasurf_worker') IS NOT NULL THEN
            GRANT SELECT, DELETE ON account_location_consents TO plasurf_worker;
        END IF;
    END IF;

    -- SGIS 조회. 장소는 행정구역만 바꿀 수 있다. 조회 상태와 호출 집계는 worker만 다룬다.
    IF to_regclass('place_region_lookups') IS NOT NULL AND to_regrole('plasurf_worker') IS NOT NULL THEN
        GRANT SELECT (id, latitude, longitude, sigungu_code, admin_location_changed_at, created_at),
            UPDATE (sido, sigungu, sigungu_code, eupmyeondong)
            ON places TO plasurf_worker;
        GRANT SELECT, INSERT, UPDATE, DELETE ON place_region_lookups TO plasurf_worker;
        GRANT SELECT, INSERT, UPDATE ON sgis_daily_usage TO plasurf_worker;
    END IF;

    IF to_regprocedure('end_deleted_target_restriction(text, uuid)') IS NOT NULL THEN
        IF to_regrole('plasurf_member') IS NOT NULL THEN
            GRANT EXECUTE ON FUNCTION end_deleted_target_restriction(text, uuid) TO plasurf_member;
        END IF;

        IF to_regrole('plasurf_worker') IS NOT NULL THEN
            GRANT EXECUTE ON FUNCTION end_deleted_target_restriction(text, uuid) TO plasurf_worker;
        END IF;
    END IF;
END
$$;
