-- 초기 스키마: create_content_and_media. 외래키는 V7에서 설정한다.

CREATE TABLE profile_places (
    id uuid NOT NULL,
    profile_id uuid NOT NULL,
    place_id uuid NOT NULL,
    saved_at timestamptz,
    saved_icon_code text,
    memo text,
    status text NOT NULL,
    visibility text NOT NULL DEFAULT 'PUBLIC',
    review_id uuid,
    review_version bigint,
    rating numeric(2,1),
    review text,
    review_created_at timestamptz,
    review_updated_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE posts (
    id uuid NOT NULL,
    author_profile_id uuid NOT NULL,
    place_id uuid NOT NULL,
    body text,
    content_version bigint NOT NULL DEFAULT 1,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE post_creation_keys (
    profile_id uuid NOT NULL,
    key text NOT NULL,
    request_digest bytea NOT NULL,
    post_id uuid NOT NULL,
    expires_at timestamptz NOT NULL,
    PRIMARY KEY (profile_id, key)
);

CREATE TABLE media (
    id uuid NOT NULL,
    owner_profile_id uuid NOT NULL,
    storage_key text NOT NULL,
    source_storage_key text,
    content_type text NOT NULL,
    size_bytes bigint NOT NULL,
    width integer,
    height integer,
    status text NOT NULL,
    upload_expires_at timestamptz NOT NULL,
    unattached_expires_at timestamptz,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE profile_place_photos (
    profile_place_id uuid NOT NULL,
    media_id uuid NOT NULL,
    position smallint NOT NULL,
    PRIMARY KEY (profile_place_id, position)
);

CREATE TABLE post_photos (
    post_id uuid NOT NULL,
    media_id uuid NOT NULL,
    position smallint NOT NULL,
    PRIMARY KEY (post_id, position)
);
