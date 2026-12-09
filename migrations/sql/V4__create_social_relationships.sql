-- 초기 스키마: create_social_relationships. 외래키는 V7에서 설정한다.

CREATE TABLE follows (
    follower_profile_id uuid NOT NULL,
    followed_profile_id uuid NOT NULL,
    close_friend_at timestamptz,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (follower_profile_id, followed_profile_id)
);

CREATE TABLE follow_requests (
    id uuid NOT NULL,
    requester_profile_id uuid NOT NULL,
    target_profile_id uuid NOT NULL,
    status text NOT NULL,
    created_at timestamptz NOT NULL,
    resolved_at timestamptz,
    PRIMARY KEY (id)
);

CREATE TABLE profile_blocks (
    blocker_profile_id uuid NOT NULL,
    blocked_profile_id uuid NOT NULL,
    created_at timestamptz NOT NULL,
    PRIMARY KEY (blocker_profile_id, blocked_profile_id)
);

CREATE TABLE notifications (
    id uuid NOT NULL,
    recipient_profile_id uuid NOT NULL,
    actor_profile_id uuid NOT NULL,
    kind text NOT NULL,
    follow_request_id uuid,
    created_at timestamptz NOT NULL,
    read_at timestamptz,
    PRIMARY KEY (id)
);
