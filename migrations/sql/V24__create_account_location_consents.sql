-- 현재 위치 기능의 동의와 철회 이력. 가입 때 받은 동의는 account_consents에 그대로 둔다.
CREATE TABLE account_location_consents (
    id uuid NOT NULL,
    account_id uuid NOT NULL,
    consent_code text NOT NULL,
    version text NOT NULL,
    accepted_at timestamptz NOT NULL,
    ended_at timestamptz,
    end_reason text,
    PRIMARY KEY (id),
    CONSTRAINT fk_account_location_consents_account_id
        FOREIGN KEY (account_id)
        REFERENCES accounts (id),
    CONSTRAINT fk_account_location_consents_document
        FOREIGN KEY (consent_code, version)
        REFERENCES consent_document_versions (consent_code, version),
    CONSTRAINT chk_account_location_consents_code
        CHECK (consent_code = 'locationInformation'),
    CONSTRAINT chk_account_location_consents_end_reason
        CHECK (end_reason IN ('WITHDRAWN', 'REPLACED')),
    CONSTRAINT chk_account_location_consents_ended
        CHECK ((ended_at IS NULL) = (end_reason IS NULL)),
    CONSTRAINT chk_account_location_consents_ended_at
        CHECK (ended_at >= accepted_at)
);

-- 종료되지 않은 동의는 계정당 하나만 둔다.
CREATE UNIQUE INDEX uq_account_location_consents_active
    ON account_location_consents (account_id)
    WHERE ended_at IS NULL;
