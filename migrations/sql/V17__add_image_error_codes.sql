-- 회원 이미지의 실패 사유를 저장하고, 회원 이미지와 장소 사진에 같은 규칙을 적용한다.
ALTER TABLE media
    ADD COLUMN error_code text;

-- 이전 실패 행은 구체적인 사유를 알 수 없으므로 공통 처리 실패로 둔다.
UPDATE media
SET error_code = 'PROCESSING_FAILED'
WHERE status = 'FAILED';

UPDATE place_photo_uploads
SET error_code = 'PROCESSING_FAILED'
WHERE status = 'FAILED' AND error_code IS NULL;

ALTER TABLE media
    ADD CONSTRAINT chk_media_error_code
        CHECK (error_code IN ('UNSUPPORTED_TYPE', 'TOO_LARGE', 'PROCESSING_FAILED')),
    ADD CONSTRAINT chk_media_failed_error_code
        CHECK (status <> 'FAILED' OR error_code IS NOT NULL);

ALTER TABLE place_photo_uploads
    ADD CONSTRAINT chk_place_photo_uploads_error_code
        CHECK (error_code IN ('UNSUPPORTED_TYPE', 'TOO_LARGE', 'PROCESSING_FAILED')),
    ADD CONSTRAINT chk_place_photo_uploads_failed_error_code
        CHECK (status <> 'FAILED' OR error_code IS NOT NULL);
