-- Run after the local member callback, which resets all table grants.
-- Also runs when no new migration is due, so roles added later receive access.
DO $$
BEGIN
    -- Flyway may be run with a target version earlier than V9.
    IF to_regclass('password_reset_requests') IS NULL THEN
        RETURN;
    END IF;

    IF to_regrole('plasurf_member') IS NOT NULL THEN
        GRANT SELECT, INSERT ON password_reset_requests TO plasurf_member;
    END IF;

    IF to_regrole('plasurf_admin') IS NOT NULL THEN
        GRANT SELECT, INSERT ON password_reset_requests TO plasurf_admin;
    END IF;

    IF to_regrole('plasurf_worker') IS NOT NULL THEN
        GRANT SELECT, DELETE ON password_reset_requests TO plasurf_worker;
    END IF;
END
$$;
