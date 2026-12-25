ALTER TABLE reports
    ADD CONSTRAINT chk_reports_reason_code
    CHECK (reason_code IN ('SPAM', 'HARASSMENT', 'HATE', 'SEXUAL_CONTENT', 'IMPERSONATION', 'OTHER'));
