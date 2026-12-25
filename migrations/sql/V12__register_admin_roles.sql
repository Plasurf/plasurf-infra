-- 최초 OWNER 발급 전에 필요한 역할 코드. 이미 등록한 환경의 값은 유지한다.
INSERT INTO admin_roles (code, name, created_at)
VALUES
    ('OWNER', 'Owner', now()),
    ('SUPERADMIN', 'Super Admin', now())
ON CONFLICT (code) DO NOTHING;
