-- 로컬 회원 권한 콜백이 테이블 권한을 초기화한 뒤 실행한다.
-- 새 마이그레이션이 없어도 실행되므로 나중에 만든 역할에도 권한을 준다.
DO $$
BEGIN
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
