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
