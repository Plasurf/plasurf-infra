-- 분류 설명과 레이블 타입, 데이터 모델에 정한 이름·코드 제약을 추가한다.
ALTER TABLE place_categories
    ADD COLUMN description text,
    ALTER COLUMN active SET DEFAULT true,
    ADD CONSTRAINT chk_place_categories_code CHECK (code ~ '^[a-z][a-z0-9_]{1,31}$'),
    ADD CONSTRAINT chk_place_categories_name CHECK (char_length(name) BETWEEN 1 AND 50),
    ADD CONSTRAINT chk_place_categories_description CHECK (char_length(description) BETWEEN 1 AND 500);

-- 관리자 API가 type을 저장하기 전까지 NULL을 허용한다. 필수 제약은 기존 레이블에
-- 타입을 지정한 뒤 별도 마이그레이션으로 추가한다.
ALTER TABLE place_labels
    ADD COLUMN description text,
    ADD COLUMN type text,
    ALTER COLUMN active SET DEFAULT true,
    ADD CONSTRAINT chk_place_labels_code CHECK (code ~ '^[a-z][a-z0-9_]{1,31}$'),
    ADD CONSTRAINT chk_place_labels_name CHECK (char_length(name) BETWEEN 1 AND 50),
    ADD CONSTRAINT chk_place_labels_description CHECK (char_length(description) BETWEEN 1 AND 500),
    ADD CONSTRAINT chk_place_labels_type
        CHECK (type IN ('cuisine', 'menu', 'atmosphere', 'amenity', 'visit_condition'));
