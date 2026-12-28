-- 삭제할 파일이 있는 버킷을 기록한다. 값을 쓰지 않는 앱 버전도 동작하도록 빈 값을 허용한다.
-- 모든 등록 경로가 값을 쓰고 기존 행을 채운 뒤 별도 마이그레이션에서 필수로 바꾼다.
ALTER TABLE media_deletion_jobs
    ADD COLUMN bucket_code text
        CONSTRAINT chk_media_deletion_jobs_bucket_code
            CHECK (bucket_code IN ('uploads', 'media', 'evidence'));
