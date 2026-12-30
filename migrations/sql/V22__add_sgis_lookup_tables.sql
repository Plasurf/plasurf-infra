-- 관리자가 장소를 등록하거나 좌표를 바꾼 시각. SGIS 배치가 이 장소를 먼저 조회한다. 값을 쓰지 않는 앱 버전도 동작하도록 빈 값을 허용한다.
ALTER TABLE places
    ADD COLUMN admin_location_changed_at timestamptz;

-- 코드가 빈 장소를 등록 순서대로 찾는다.
CREATE INDEX idx_places_sigungu_code_missing
    ON places (created_at, id)
    WHERE sigungu_code IS NULL;

-- 시·군·구 코드를 확인하지 못한 장소의 조회 상태. 코드를 확인하면 지운다.
CREATE TABLE place_region_lookups (
    place_id uuid NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    admin_location_changed_at timestamptz,
    status text NOT NULL,
    attempt_count integer NOT NULL,
    next_attempt_at timestamptz,
    last_error_code text,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (place_id),
    CONSTRAINT fk_place_region_lookups_place_id
        FOREIGN KEY (place_id)
        REFERENCES places (id),
    CONSTRAINT chk_place_region_lookups_state CHECK (
        (status = 'RETRY_WAIT' AND attempt_count BETWEEN 1 AND 4 AND next_attempt_at IS NOT NULL AND last_error_code IS NOT NULL)
        OR (status = 'FAILED' AND attempt_count = 5 AND next_attempt_at IS NULL AND last_error_code IS NOT NULL)
        OR (status = 'NO_CODE' AND attempt_count BETWEEN 1 AND 5 AND next_attempt_at IS NULL AND last_error_code IS NULL)
    )
);

-- SGIS 배치의 한국 날짜별 호출 수와 중단 사유
CREATE TABLE sgis_daily_usage (
    usage_date date NOT NULL,
    call_count integer NOT NULL DEFAULT 0,
    stop_reason text,
    stopped_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (usage_date),
    CONSTRAINT chk_sgis_daily_usage_call_count
        CHECK (call_count >= 0),
    CONSTRAINT chk_sgis_daily_usage_stop_reason
        CHECK (stop_reason IN ('DAILY_CAP', 'PROVIDER_LIMIT', 'AUTH_OR_CONFIG')),
    CONSTRAINT chk_sgis_daily_usage_stopped_at
        CHECK ((stop_reason IS NULL) = (stopped_at IS NULL))
);
