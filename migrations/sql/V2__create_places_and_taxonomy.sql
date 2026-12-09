-- 초기 스키마: create_places_and_taxonomy. 외래키는 V7에서 설정한다.

CREATE TABLE places (
    id uuid NOT NULL,
    name text NOT NULL,
    description text,
    business_status text NOT NULL DEFAULT 'OPERATING',
    business_status_source text,
    business_status_verified_at timestamptz,
    road_address text,
    lot_address text,
    detail_location text,
    opened_on date,
    opening_source text,
    sido text,
    sigungu text,
    sigungu_code text,
    eupmyeondong text,
    legal_dong_code text,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    edit_version bigint NOT NULL DEFAULT 1,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE place_photos (
    id uuid NOT NULL,
    place_id uuid NOT NULL,
    position smallint NOT NULL,
    storage_key text NOT NULL,
    source text,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE place_photo_uploads (
    id uuid NOT NULL,
    created_by_admin_id uuid NOT NULL,
    status text NOT NULL,
    source_storage_key text,
    display_storage_key text,
    error_code text,
    upload_expires_at timestamptz NOT NULL,
    unattached_expires_at timestamptz,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE place_categories (
    id uuid NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    icon_code text NOT NULL,
    sort_order integer NOT NULL DEFAULT 0,
    active boolean NOT NULL,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE place_category_assignments (
    place_id uuid NOT NULL,
    category_id uuid NOT NULL,
    is_primary boolean NOT NULL DEFAULT false,
    PRIMARY KEY (place_id, category_id)
);

CREATE TABLE place_labels (
    id uuid NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    active boolean NOT NULL,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE place_label_assignments (
    place_id uuid NOT NULL,
    label_id uuid NOT NULL,
    PRIMARY KEY (place_id, label_id)
);

CREATE TABLE place_external_ids (
    provider text NOT NULL,
    external_id text NOT NULL,
    place_id uuid NOT NULL,
    source_category text,
    source_payload jsonb,
    fetched_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (provider, external_id)
);

CREATE TABLE place_category_mappings (
    provider text NOT NULL,
    source_category text NOT NULL,
    category_id uuid,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (provider, source_category)
);
