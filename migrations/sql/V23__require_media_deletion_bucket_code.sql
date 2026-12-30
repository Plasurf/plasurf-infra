-- 모든 삭제 작업에 버킷을 기록한다. 버킷이 비어 있는 기존 행이 있으면 실패하므로 먼저 확인해 채운다.
ALTER TABLE media_deletion_jobs
    ALTER COLUMN bucket_code SET NOT NULL;
