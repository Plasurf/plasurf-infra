# Plasurf 전체 ERD

기준: [관계형 데이터 모델](../../../plasurf-docs/design/data-model.md)의 2026-12-05 초기 모델에 재설정 요청 집계와 신고 사유 제약을 반영했다. 전체 관계도 아래에 48개 테이블의 컬럼과 제약을 정리한다.

> Mermaid의 실선과 점선은 식별 관계를 나타내며 FK 유무를 뜻하지 않는다. 관계 설명에 논리 대상이라고 표시된 연결은 일반 FK가 아니다. 원본 관계도에서 생략한 FK나 복합 제약도 있으므로 이 그림만으로 마이그레이션을 작성하지 않는다.

## 전체 관계도

```mermaid
erDiagram
    accounts ||..|{ profiles : "프로필 소유"
    accounts ||--o| password_credentials : "비밀번호 인증"
    accounts ||..o{ oauth_identities : "소셜 인증"
    accounts ||--o{ account_consents : "가입 동의"
    consent_document_versions ||--o{ account_consents : "동의한 문서 버전"
    accounts ||--o{ account_location_consents : "현재 위치 이용 동의"
    consent_document_versions ||--o{ account_location_consents : "동의한 위치정보 약관 버전"
    accounts ||..o{ member_sessions : "로그인 세션"
    member_sessions |o..o{ member_oauth_requests : "연동을 시작한 세션"
    member_sessions ||..o{ member_refresh_tokens : "갱신 토큰"
    member_refresh_tokens |o..o| member_refresh_tokens : "후속 토큰"
    member_sessions |o..o{ email_verifications : "인증 요청 세션"
    signup_sessions |o..o{ email_verifications : "논리 대상 가입"
    accounts |o..o{ email_verifications : "논리 대상 계정"
    profiles |o..o{ email_verifications : "논리 대상 프로필"
    places ||..o{ place_photos : "공용 사진"
    admin_accounts ||..o{ place_photo_uploads : "사진 업로드 요청"
    places ||--|{ place_category_assignments : "장소"
    place_categories ||--o{ place_category_assignments : "카테고리"
    places ||--o{ place_label_assignments : "장소"
    place_labels ||--o{ place_label_assignments : "레이블"
    places ||..o{ place_external_ids : "외부 출처"
    places ||--o| place_region_lookups : "SGIS 배치 조회 상태"
    place_categories |o..o{ place_category_mappings : "외부 업종 매핑"
    profiles ||..o{ profile_places : "내 장소 기록"
    places ||..o{ profile_places : "기록 대상"
    profiles ||..o{ posts : "작성"
    profiles ||..o{ post_creation_keys : "게시글 작성 재시도"
    places ||..o{ posts : "게시글의 장소"
    profiles ||..o{ media : "이미지 소유"
    media |o..o| profiles : "프로필 사진"
    profile_places ||--o{ profile_place_photos : "대표 리뷰 사진"
    posts ||--o{ post_photos : "게시글 사진"
    media ||..o{ profile_place_photos : "이미지 참조"
    media ||..o{ post_photos : "이미지 참조"
    profiles ||--o{ follows : "팔로우 주체"
    profiles ||--o{ follows : "팔로우 대상"
    profiles ||..o{ follow_requests : "요청자"
    profiles ||..o{ follow_requests : "요청 대상"
    profiles ||--o{ profile_blocks : "차단 주체"
    profiles ||--o{ profile_blocks : "차단 대상"
    profiles ||..o{ notifications : "받는 프로필"
    profiles ||..o{ notifications : "행위자 프로필"
    follow_requests |o..o{ notifications : "관련 요청"
    accounts ||..o{ reports : "접수 당시 대상 계정"
    profiles ||..o{ reports : "신고 프로필"
    profiles ||..o{ reports : "접수 당시 소유자"
    report_snapshots ||..o{ reports : "버전별 공유 증빙"
    profiles |o..o{ report_snapshots : "논리 대상 프로필"
    posts |o..o{ report_snapshots : "논리 대상 게시글"
    profile_places |o..o{ report_snapshots : "논리 대상 대표 리뷰 ID"
    profiles ||..o{ moderation_actions : "조치 당시 소유자"
    profiles |o..o{ moderation_actions : "논리 대상 프로필"
    posts |o..o{ moderation_actions : "논리 대상 게시글"
    profile_places |o..o{ moderation_actions : "논리 대상 대표 리뷰 ID"
    admin_accounts ||..o{ moderation_actions : "조치 수행"
    reports ||--o{ moderation_action_reports : "근거 신고"
    moderation_actions ||--o{ moderation_action_reports : "관리자 조치"
    moderation_actions |o..o| moderation_actions : "이전 제한 해제"
    accounts ||..o| account_purge_jobs : "계정 파기 작업"
    account_purge_jobs |o..o{ media_deletion_jobs : "계정 파기의 파일 작업"
    profiles |o..o{ media_deletion_jobs : "회원 파일의 소유 프로필"
    admin_accounts ||..o{ admin_role_assignments : "역할을 받은 계정"
    admin_roles ||..o{ admin_role_assignments : "부여된 역할"
    admin_accounts |o..o{ admin_role_assignments : "역할 부여자"
    admin_accounts |o..o{ admin_role_assignments : "역할 해제자"
    admin_accounts ||..o{ admin_account_tokens : "링크 대상 계정"
    admin_accounts |o..o{ admin_account_tokens : "링크 발급 관리자"
    admin_accounts ||..o{ admin_sessions : "관리자 로그인"
    accounts {
        uuid id
        text email
        timestamptz email_verified_at
        text status
        bigint auth_version
        timestamptz withdrawal_requested_at
        timestamptz purge_after
        timestamptz withdrawn_at
        timestamptz created_at
        timestamptz updated_at
    }
    profiles {
        uuid id
        uuid account_id
        text status
        boolean is_default
        text username
        text nickname
        text bio
        uuid photo_media_id
        text visibility
        bigint content_version
        timestamptz deleted_at
        timestamptz created_at
        timestamptz updated_at
    }
    profile_username_reservations {
        text username
        timestamptz reserved_until
    }
    signup_sessions {
        uuid id
        bytea session_token_hash
        text provider
        text provider_subject
        timestamptz created_at
        timestamptz expires_at
        timestamptz consumed_at
    }
    account_consents {
        uuid account_id
        text consent_code
        text version
        timestamptz accepted_at
    }
    account_location_consents {
        uuid id
        uuid account_id
        text consent_code
        text version
        timestamptz accepted_at
        timestamptz ended_at
        text end_reason
    }
    consent_document_versions {
        text consent_code
        text version
        text title
        text content_key
        bytea content_hash
        timestamptz published_at
        timestamptz effective_at
    }
    password_credentials {
        uuid account_id
        text password_hash
        timestamptz created_at
        timestamptz updated_at
    }
    oauth_identities {
        uuid id
        uuid account_id
        text provider
        text provider_subject
        timestamptz linked_at
    }
    member_oauth_requests {
        uuid id
        bytea state_hash
        text provider
        text purpose
        bytea browser_binding_hash
        uuid member_session_id
        text return_path
        text pkce_verifier
        bytea oidc_nonce_hash
        timestamptz created_at
        timestamptz expires_at
    }
    member_sessions {
        uuid id
        uuid account_id
        timestamptz created_at
        timestamptz last_seen_at
        timestamptz idle_expires_at
        timestamptz absolute_expires_at
        timestamptz revoked_at
        text revoke_reason
    }
    member_refresh_tokens {
        uuid id
        uuid session_id
        bytea token_hash
        text status
        timestamptz issued_at
        timestamptz expires_at
        timestamptz consumed_at
        timestamptz revoked_at
        uuid replaced_by_id
    }
    email_verifications {
        uuid id
        text purpose
        text target_type
        uuid target_id
        text email
        uuid session_id
        bytea secret_digest
        text send_status
        timestamptz send_deadline_at
        timestamptz accepted_at
        integer failed_attempts
        timestamptz issued_at
        timestamptz expires_at
        timestamptz verified_at
        timestamptz consumed_at
        timestamptz invalidated_at
    }
    login_throttles {
        text realm
        text scope_type
        bytea scope_key
        timestamptz window_started_at
        integer failure_count
        integer penalty_level
        timestamptz blocked_until
        timestamptz last_failed_at
        timestamptz expires_at
    }
    password_reset_requests {
        uuid id PK
        text realm
        text scope_type
        bytea scope_key
        timestamptz requested_at
        timestamptz expires_at
    }
    places {
        uuid id
        text name
        text description
        text business_status
        text business_status_source
        timestamptz business_status_verified_at
        text road_address
        text lot_address
        text detail_location
        date opened_on
        text opening_source
        text sido
        text sigungu
        text sigungu_code
        text eupmyeondong
        text legal_dong_code
        double_precision latitude
        double_precision longitude
        timestamptz admin_location_changed_at
        bigint edit_version
        timestamptz created_at
        timestamptz updated_at
    }
    place_photos {
        uuid id
        uuid place_id
        smallint position
        text storage_key
        text source
        timestamptz created_at
    }
    place_photo_uploads {
        uuid id
        uuid created_by_admin_id
        text status
        text source_storage_key
        text display_storage_key
        text error_code
        timestamptz upload_expires_at
        timestamptz unattached_expires_at
        timestamptz created_at
    }
    place_categories {
        uuid id
        text code
        text name
        text description
        text icon_code
        integer sort_order
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }
    place_category_assignments {
        uuid place_id
        uuid category_id
        boolean is_primary
    }
    place_labels {
        uuid id
        text code
        text name
        text description
        text type
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }
    place_label_assignments {
        uuid place_id
        uuid label_id
    }
    place_external_ids {
        text provider
        text external_id
        uuid place_id
        text source_category
        jsonb source_payload
        timestamptz fetched_at
        timestamptz created_at
    }
    place_category_mappings {
        text provider
        text source_category
        uuid category_id
        timestamptz created_at
    }
    place_region_lookups {
        uuid place_id
        double_precision latitude
        double_precision longitude
        timestamptz admin_location_changed_at
        text status
        integer attempt_count
        timestamptz next_attempt_at
        text last_error_code
        timestamptz created_at
        timestamptz updated_at
    }
    sgis_daily_usage {
        date usage_date
        integer call_count
        text stop_reason
        timestamptz stopped_at
        timestamptz created_at
        timestamptz updated_at
    }
    profile_places {
        uuid id
        uuid profile_id
        uuid place_id
        timestamptz saved_at
        text saved_icon_code
        text memo
        text status
        text visibility
        uuid review_id
        bigint review_version
        numeric_2_1_ rating
        text review
        timestamptz review_created_at
        timestamptz review_updated_at
        timestamptz created_at
        timestamptz updated_at
    }
    posts {
        uuid id
        uuid author_profile_id
        uuid place_id
        text body
        bigint content_version
        timestamptz created_at
        timestamptz updated_at
    }
    post_creation_keys {
        uuid profile_id
        text key
        bytea request_digest
        uuid post_id
        timestamptz expires_at
    }
    media {
        uuid id
        uuid owner_profile_id
        text storage_key
        text source_storage_key
        text content_type
        bigint size_bytes
        integer width
        integer height
        text status
        text error_code
        timestamptz upload_expires_at
        timestamptz unattached_expires_at
        timestamptz created_at
        timestamptz updated_at
    }
    profile_place_photos {
        uuid profile_place_id
        uuid media_id
        smallint position
    }
    post_photos {
        uuid post_id
        uuid media_id
        smallint position
    }
    follows {
        uuid follower_profile_id
        uuid followed_profile_id
        timestamptz close_friend_at
        timestamptz created_at
    }
    follow_requests {
        uuid id
        uuid requester_profile_id
        uuid target_profile_id
        text status
        timestamptz created_at
        timestamptz resolved_at
    }
    profile_blocks {
        uuid blocker_profile_id
        uuid blocked_profile_id
        timestamptz created_at
    }
    notifications {
        uuid id
        uuid recipient_profile_id
        uuid actor_profile_id
        text kind
        uuid follow_request_id
        timestamptz created_at
        timestamptz read_at
    }
    reports {
        uuid id
        uuid snapshot_id
        uuid owner_profile_id_at_report
        uuid owner_account_id_at_report
        uuid reporter_profile_id
        text reason_code
        text description
        timestamptz created_at
        timestamptz retain_until
    }
    report_snapshots {
        uuid id
        text target_type
        uuid target_id
        bigint target_version
        jsonb payload
        timestamptz created_at
    }
    moderation_actions {
        uuid id
        text target_type
        uuid target_id
        uuid subject_profile_id
        text action_type
        text reason_text
        uuid actor_admin_id
        uuid reverses_action_id
        timestamptz created_at
        timestamptz ended_at
        timestamptz retain_until
    }
    moderation_action_reports {
        uuid action_id
        uuid report_id
    }
    account_purge_jobs {
        uuid id
        uuid account_id
        text status
        integer attempt_count
        timestamptz next_attempt_at
        timestamptz lease_until
        uuid claim_token
        text last_error_code
        timestamptz db_cleanup_completed_at
        timestamptz created_at
        timestamptz updated_at
        timestamptz completed_at
    }
    media_deletion_jobs {
        uuid id
        uuid account_purge_job_id
        uuid owner_profile_id
        text bucket_code
        text object_key
        text object_version
        text status
        integer attempt_count
        timestamptz next_attempt_at
        timestamptz lease_until
        uuid claim_token
        text last_error_code
        timestamptz created_at
        timestamptz updated_at
        timestamptz completed_at
    }
    admin_accounts {
        uuid id
        text email
        text password_hash
        text status
        timestamptz created_at
        timestamptz updated_at
        timestamptz activated_at
        uuid last_invitation_token_id
        text invitation_delivery_status
        timestamptz invitation_delivery_updated_at
    }
    admin_roles {
        text code
        text name
        timestamptz created_at
    }
    admin_role_assignments {
        uuid id
        uuid admin_account_id
        text role_code
        uuid granted_by_admin_id
        timestamptz granted_at
        uuid revoked_by_admin_id
        timestamptz revoked_at
    }
    admin_account_tokens {
        uuid id
        uuid admin_account_id
        text purpose
        bytea token_hash
        uuid issued_by_admin_id
        timestamptz issued_at
        timestamptz expires_at
        timestamptz activated_at
        timestamptz consumed_at
        timestamptz revoked_at
    }
    admin_sessions {
        uuid id
        uuid admin_account_id
        bytea session_token_hash
        timestamptz created_at
        timestamptz last_seen_at
        timestamptz idle_expires_at
        timestamptz expires_at
        timestamptz revoked_at
    }
    audit_outbox {
        uuid event_id
        text event_type
        jsonb payload
        timestamptz occurred_at
        integer attempt_count
        timestamptz next_attempt_at
        timestamptz lease_until
        uuid claim_token
        timestamptz published_at
    }
```

관계선이 없는 독립 테이블도 실제 컬럼과 함께 표시한다.

## 테이블 상세와 제약

## 1. 계정·프로필·인증·동의

```mermaid
erDiagram
    accounts ||..|{ profiles : "프로필 소유"
    accounts ||--o| password_credentials : "비밀번호 인증"
    accounts ||..o{ oauth_identities : "소셜 인증"
    accounts ||--o{ account_consents : "가입 동의"
    consent_document_versions ||--o{ account_consents : "동의한 문서 버전"
    accounts ||--o{ account_location_consents : "현재 위치 이용 동의"
    consent_document_versions ||--o{ account_location_consents : "동의한 위치정보 약관 버전"
    accounts ||..o{ member_sessions : "로그인 세션"
    member_sessions |o..o{ member_oauth_requests : "연동을 시작한 세션"
    member_sessions ||..o{ member_refresh_tokens : "갱신 토큰"
    member_refresh_tokens |o..o| member_refresh_tokens : "후속 토큰"
    member_sessions |o..o{ email_verifications : "인증 요청 세션"
    signup_sessions |o..o{ email_verifications : "논리 대상 가입"
    accounts |o..o{ email_verifications : "논리 대상 계정"
    profiles |o..o{ email_verifications : "논리 대상 프로필"
    profile_username_reservations {
        text username PK
        timestamptz reserved_until
    }
    login_throttles {
        text realm PK
        text scope_type PK
        bytea scope_key PK
        timestamptz blocked_until
    }
    password_reset_requests {
        uuid id PK
        text realm
        text scope_type
        bytea scope_key
        timestamptz requested_at
        timestamptz expires_at
    }
```

### `accounts`

이메일·비밀번호 로그인과 소셜 로그인이 공유하는 계정이다. 가입을 완료한 뒤 생성한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 내부 계정 식별자 |
| `email` | `text` | 조건부 | 정규화한 로그인·인증 이메일. `WITHDRAWN`에서 비움 |
| `email_verified_at` | `timestamptz` | 조건부 | 이 주소의 소유 확인 시각. `WITHDRAWN`에서 비움 |
| `status` | `text` | 필수 | `ACTIVE`, `WITHDRAWAL_PENDING`, `PURGING`, `WITHDRAWN` |
| `auth_version` | `bigint` | 필수 | 기본값 `1`. 계정 전체의 기존 Access JWT를 폐기할 때 증가 |
| `withdrawal_requested_at` | `timestamptz` | 조건부 | 탈퇴 예약을 확정한 시각 |
| `purge_after` | `timestamptz` | 조건부 | 예약 시각부터 30일 뒤. 복구 마감이자 파기 가능 시각 |
| `withdrawn_at` | `timestamptz` | 조건부 | 계정 파기가 최종 완료된 시각 |
| `created_at` | `timestamptz` | 필수 | 가입 완료 시각 |
| `updated_at` | `timestamptz` | 필수 | 계정 갱신 시각 |

- **이메일**은 앞뒤 공백을 정리하고 영문 대소문자를 구분하지 않는 형태로 저장한다. DB의 고유 제약으로 동시 가입도 막는다. 예약·파기 중에는 주소의 사용권을 유지하고, 최종 완료 시 주소와 인증 시각을 비운다.
- `ACTIVE`의 탈퇴 시각은 비어 있다. 예약과 파기 진행 상태에는 요청·마감 시각이 필수이고, `WITHDRAWN`에는 완료 시각도 필수다. 복구 시 요청·마감 시각을 비운다.
- 탈퇴 예약 시 `auth_version`을 올리고 복구 시 되돌리지 않는다. 프로필 전환은 버전을 변경하지 않는다. 버전의 검사 시점은 [회원 세션과 갱신](../../../plasurf-docs/design/authentication.md#회원-세션과-갱신)을 따른다.
- [탈퇴 복구 토큰](../../../plasurf-docs/design/authentication.md#탈퇴-복구-인증)은 계정 ID와 현재 `auth_version`에 묶이고, 사용 시 `status`와 `purge_after`를 확인한다. 철회는 계정 상태 변경과 새 회원 세션·갱신 토큰 발급을 같은 트랜잭션에서 처리한다.

### `profiles`

한 계정이 소유하는 활동 주체다. 게시글·팔로우와 열람 권한을 이 ID로 판단한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 프로필 식별자 |
| `account_id` | `uuid` | 필수 | FK → `accounts.id`. 생성 후 소유 계정은 바꾸지 않음 |
| `status` | `text` | 필수 | `ACTIVE` 또는 `DELETED`. 기본값 `ACTIVE` |
| `is_default` | `boolean` | 필수 | 활성 프로필의 기본 프로필 표시 |
| `username` | `text` | 조건부 | `ACTIVE`에서 필수·고유. 영문 소문자·숫자·`_`·`.`로 1~30자. 삭제 시 비움 |
| `nickname` | `text` | 선택 | 중복 가능한 표시 이름. 최대 20자 |
| `bio` | `text` | 선택 | 프로필 소개. 최대 200자 |
| `photo_media_id` | `uuid` | 선택 | 자신의 미디어를 프로필 사진으로 연결 |
| `visibility` | `text` | 조건부 | `PUBLIC` 또는 `PRIVATE`. 삭제된 행에서는 비움 |
| `content_version` | `bigint` | 필수 | 신고 증빙을 구분하는 양의 프로필 콘텐츠 버전. 기본값 `1` |
| `deleted_at` | `timestamptz` | 조건부 | `DELETED`로 전환한 시각. `ACTIVE`에서는 비움 |
| `created_at` | `timestamptz` | 필수 | 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 수정 시각 |

- `status = 'ACTIVE' AND is_default`인 행에 계정별 부분 고유 인덱스를 둔다. 가입·기본 프로필 전환·삭제는 계정 단위로 잠그고, 정상 이용 중인 계정에 활성 기본 프로필이 정확히 하나 남도록 처리한다. 마지막 프로필인지 판단할 때는 `ACTIVE` 행만 센다.
- 계정당 `status = 'ACTIVE'`인 프로필은 기본 프로필을 포함해 최대 5개다. 비공개·노출 제한된 활성 프로필도 포함하고 `DELETED`는 제외한다. 생성은 계정 행을 잠근 뒤 활성 개수가 5개 미만인지 확인하고 같은 트랜잭션에서 삽입한다. 가입·삭제·복구 등 개수에 영향을 주는 처리도 같은 계정 단위 잠금 규칙을 적용한다. 활성 개수 조회에는 `status = 'ACTIVE'`인 `account_id` 부분 인덱스를 사용한다.
- 프로필 사진은 `(photo_media_id, id)`가 `media(id, owner_profile_id)`를 참조하도록 복합 FK를 둔다. 첨부 시 미디어 상태도 `READY`인지 확인한다.
- 사용자명·닉네임·소개·사진 중 실제로 달라진 값이 있으면 변경과 같은 트랜잭션에서 `content_version`을 한 번 올린다. 공개 설정과 상태는 조회 시점에 별도로 판정한다. 삭제 후에도 마지막 버전 값을 보관한다.
- 삭제된 프로필은 감사 연결을 위해 행과 마지막 콘텐츠 버전을 유지한다. `DELETED` 전환 시 `deleted_at`을 기록하고 프로필 정보·사진 참조·공개 범위와 기본 표시를 비운다. 계정 탈퇴 예약 중에는 프로필 상태를 유지한다. [삭제와 복구 흐름](../../../plasurf-docs/design/data-lifecycle.md#프로필-삭제)
- 일반 조회·토큰 발급·행위자 권한 판정은 `profiles.status = 'ACTIVE'`와 `accounts.status = 'ACTIVE'`를 모두 요구한다. 감사 기록에서는 기존 ID로 보관된 프로필 행을 참조할 수 있다.
- 사용자명은 영문 대문자를 소문자로 바꾼 뒤 고유성을 확인한다. 영문·숫자 최소 하나, 처음·끝·연속 마침표 금지와 제품 정책의 예약어를 검사한다. 사용자명 변경·개별 삭제·최종 탈퇴로 기존 이름을 반환할 때 재사용 방지 예약을 함께 저장한다. 탈퇴 예약 중에는 기존 이름을 그대로 유지한다.
- 닉네임·소개는 앞뒤 공백 제거 후 NFC 정규화해 저장하며 비어 있으면 `NULL`이다. 소개 내부의 줄바꿈·공백은 보존한다. 닉네임의 이모지·기호를 허용하되 표시를 속이는 제어문자는 제한한다. 길이는 최종 값의 코드 포인트 수로 검사한다.

### `profile_username_reservations`

반환한 사용자명을 30일 동안 재사용하지 못하도록 보관한다. 계정·프로필 연결과 추가 개인 정보는 저장하지 않는다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `username` | `text` | 필수 | PK. 정규화한 이전 사용자명 |
| `reserved_until` | `timestamptz` | 필수 | 이름 반환 시점부터 30일 뒤 |

- 사용자명 등록·변경은 현재 사용 중인 이름과 아직 만료되지 않은 예약을 함께 검사한다. 같은 이름의 확인·사용·반환을 직렬화하고 프로필 변경과 예약 저장을 한 트랜잭션에서 처리한다.
- 재사용 방지 기한이 지나면 예약을 정리한다. 만료된 행이 정리 작업을 기다리고 있어도 새 사용을 막지 않는다. 최종 탈퇴의 일반 식별 정보 정리와 구분한 최소 보관 정보이며, 계정 파기 작업이 이 30일 기한을 기다리지는 않는다.

### `signup_sessions`

가입이 끝나기 전 이메일 인증과 최종 제출을 묶는 임시 세션이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 가입 세션 식별자 |
| `session_token_hash` | `bytea` | 필수 | 브라우저의 임시 가입 토큰 해시. 고유 |
| `provider` | `text` | 선택 | 소셜 가입의 인증 제공자 코드. `oauth_identities.provider`와 같은 값 사용 |
| `provider_subject` | `text` | 선택 | 제공자가 발급한 사용자 식별자 |
| `created_at` | `timestamptz` | 필수 | 시작 시각 |
| `expires_at` | `timestamptz` | 필수 | [가입 세션](../../../plasurf-docs/design/authentication.md#회원-가입과-동의)의 만료 시각 |
| `consumed_at` | `timestamptz` | 선택 | 가입 완료에 사용한 시각 |

- 소셜 제공자와 외부 ID는 함께 입력하거나 비운다. 가입 확정은 세션·이메일 인증 소비와 계정·첫 프로필·동의·최초 인증 수단 생성을 한 트랜잭션에서 처리한다. [회원 가입과 동의](../../../plasurf-docs/design/authentication.md#회원-가입과-동의)

### `account_consents`

계정이 언제 어떤 버전의 문서에 동의했는지 기록한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `account_id` | `uuid` | 필수 | FK → `accounts.id` |
| `consent_code` | `text` | 필수 | 동의 문서 종류 |
| `version` | `text` | 필수 | 당시 동의한 문서 버전 |
| `accepted_at` | `timestamptz` | 필수 | 동의 시각 |

- PK는 `(account_id, consent_code, version)`이다. `(consent_code, version)`은 `consent_document_versions`의 복합 PK를 FK로 참조한다.
- 신규 가입에는 `termsOfService`와 `privacy`에 동의한 실제 버전을 기록한다. 가입 과정에서 기록한 기존 `locationInformation` 동의는 보존하며 현재 위치 기능의 유효 동의로 쓰지 않는다. [동의 이력과 원문 보관](../../../plasurf-docs/design/data-lifecycle.md#동의-이력과-문서-원문)

### `account_location_consents`

현재 위치 기능의 동의와 철회를 계정 단위로 기록한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `account_id` | `uuid` | 필수 | FK → `accounts.id` |
| `consent_code` | `text` | 필수 | `locationInformation`으로 제한 |
| `version` | `text` | 필수 | 동의한 위치정보 이용약관 버전 |
| `accepted_at` | `timestamptz` | 필수 | 동의 시각 |
| `ended_at` | `timestamptz` | 조건부 | 동의가 끝난 시각 |
| `end_reason` | `text` | 조건부 | `WITHDRAWN`(철회), `REPLACED`(새 버전 동의) |

- `(consent_code, version)`은 `consent_document_versions`의 복합 PK를 FK로 참조한다. `ended_at`과 `end_reason`은 함께 기록하고 종료 시각은 동의 시각보다 앞설 수 없다. `ended_at IS NULL`인 행은 계정당 하나만 허용한다.
- 현재 시행 버전에 대한 종료되지 않은 동의만 유효하다. 새 버전에 동의하면 이전 행을 종료하고 새 행을 같은 트랜잭션에 저장한다. 철회 후 다시 동의하면 새 행을 만든다. [동의 이력과 원문 보관](../../../plasurf-docs/design/data-lifecycle.md#동의-이력과-문서-원문)

### `consent_document_versions`

게시된 동의 문서의 원문과 적용 시점을 추적한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `consent_code` | `text` | 필수 | 문서 종류 코드 |
| `version` | `text` | 필수 | 문서 버전 식별자 |
| `title` | `text` | 필수 | 이 버전의 표시 제목. 가입 필수 동의 목록 또는 현재 위치 동의 조회에 반환 |
| `content_key` | `text` | 필수 | 보관된 원문을 읽는 저장소 키 |
| `content_hash` | `bytea` | 필수 | 원문 무결성 확인값 |
| `published_at` | `timestamptz` | 필수 | 게시 시각 |
| `effective_at` | `timestamptz` | 필수 | 적용 시작 시각 |

- PK는 `(consent_code, version)`이다. 이미 게시한 버전의 내용은 고정하고 변경 시 새 버전을 만든다. 가입과 현재 위치 동의에는 문서 종류별로 현재 시각까지 적용된 버전 중 `effective_at`이 가장 늦은 버전을 사용한다. 같은 문서의 동일 적용 시각은 고유하게 둔다.
- 보존 중인 동의 이력에서 참조하는 문서 버전과 원문은 유지한다.

### `password_credentials`

회원의 이메일 로그인에 필요한 비밀번호 해시를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `account_id` | `uuid` | 필수 | PK 및 FK → `accounts.id`. 계정당 최대 한 행 |
| `password_hash` | `text` | 필수 | 비밀번호 전용 해시 |
| `created_at` | `timestamptz` | 필수 | 최초 설정 시각 |
| `updated_at` | `timestamptz` | 필수 | 마지막 비밀번호 변경 시각 |

- 소셜 전용 회원은 첫 비밀번호 설정 때 이 행을 만든다. 비밀번호 재설정은 해시 갱신·인증 소비·기존 세션과 갱신 토큰 폐기·계정 버전 증가를 함께 커밋한다. [비밀번호 설정과 재설정](../../../plasurf-docs/design/authentication.md#비밀번호-설정과-재설정)

### `oauth_identities`

검증한 소셜 계정 식별자를 Plasurf 계정에 연결한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `account_id` | `uuid` | 필수 | FK → `accounts.id` |
| `provider` | `text` | 필수 | 초기 인증 제공자 코드 `kakao`·`naver`·`google` |
| `provider_subject` | `text` | 필수 | 제공자 내 사용자 식별자 |
| `linked_at` | `timestamptz` | 필수 | 연결 시각 |

- `(provider, provider_subject)`와 `(account_id, provider)`를 각각 고유하게 둔다.
- [내 계정 조회](../../../plasurf-docs/design/api/authentication.md#내-계정-조회)의 `linkedProviders`는 이 계정의 `oauth_identities.provider` 목록이며, `hasPassword`는 `password_credentials` 행의 존재 여부다. 두 값은 계정 단위로 조회한다.
- 최종 계정 탈퇴 시 연결을 제거한다. 발급과 연동은 [소셜 로그인과 연동](../../../plasurf-docs/design/authentication.md#소셜-로그인과-연동)을 따른다.

### `member_oauth_requests`

공급자에게 소셜 인증을 요청할 때 만든 일회용 상태를 PostgreSQL에 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `state_hash` | `bytea` | 필수 | 공급자에 전달한 무작위 OAuth `state`의 고유 해시 |
| `provider` | `text` | 필수 | `kakao`·`naver`·`google` |
| `purpose` | `text` | 필수 | `SIGN_IN` 또는 `LINK` |
| `browser_binding_hash` | `bytea` | 필수 | 시작 브라우저의 OAuth 확인용 쿠키 값 해시 |
| `member_session_id` | `uuid` | 조건부 | FK → `member_sessions.id`. `LINK`에 필수이며 `SIGN_IN`에는 `NULL` |
| `return_path` | `text` | 선택 | 시작 요청에서 허용한 서비스 내부 복귀 경로 |
| `pkce_verifier` | `text` | 선택 | 공급자와 인증 코드를 교환할 때 사용하는 PKCE 검증값 |
| `oidc_nonce_hash` | `bytea` | 선택 | 공급자가 발급한 ID 토큰을 확인하는 OIDC nonce 해시 |
| `created_at` | `timestamptz` | 필수 | 인증 시도 생성 시각 |
| `expires_at` | `timestamptz` | 필수 | 인증 시도 만료 시각 |

- `state_hash`에 고유 제약을 두고 `(expires_at, id)`에 만료 정리용 인덱스를 둔다. `CHECK`로 용도에 따른 세션 ID 조건과 `expires_at > created_at`을 보장한다.
- 세션을 물리 삭제할 때 해당 세션이 시작한 인증 시도도 삭제한다(`ON DELETE CASCADE`). 세션에 연결된 행을 찾을 수 있도록 `member_session_id`에 인덱스를 둔다.
- [인증 설계](../../../plasurf-docs/design/authentication.md#소셜-로그인과-연동)에 따라 콜백에서 유효한 행을 한 번 소비한다. 남은 만료 행은 [배치에서 정리](../../../plasurf-docs/design/data-lifecycle.md#oauth-인증-시도-정리)한다.

### `member_sessions`

회원의 로그인 한 번을 나타내는 계정 단위 세션이다. 관리자용 `admin_sessions`와 별도 테이블이며, 두 종류의 세션 모두 PostgreSQL에 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. Access JWT의 `sid`에 해당 |
| `account_id` | `uuid` | 필수 | FK → `accounts.id` |
| `created_at` | `timestamptz` | 필수 | 로그인 시각 |
| `last_seen_at` | `timestamptz` | 필수 | 로그인 또는 마지막 성공한 토큰 갱신 시각 |
| `idle_expires_at` | `timestamptz` | 필수 | `last_seen_at`부터 7일이 지난 시각 |
| `absolute_expires_at` | `timestamptz` | 필수 | 로그인부터 30일이 지난 시각 |
| `revoked_at` | `timestamptz` | 선택 | 폐기 시각 |
| `revoke_reason` | `text` | 선택 | 폐기 사유 코드 |

- 세션은 계정에 귀속된다. 행위자 프로필은 각 탭이 쓰는 Access JWT에 담아 여러 탭이 같은 세션에서 다른 프로필을 사용할 수 있다. 토큰 발급·폐기 조건은 [회원 세션과 갱신](../../../plasurf-docs/design/authentication.md#회원-세션과-갱신)을 따른다.

### `member_refresh_tokens`

회원의 같은 로그인에서 새 Access JWT를 발급받는 갱신 토큰을 PostgreSQL에서 관리한다. 관리자 세션 쿠키와 구분하며 `member_sessions`에만 연결한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `session_id` | `uuid` | 필수 | FK → `member_sessions.id` |
| `token_hash` | `bytea` | 필수 | 무작위 갱신 토큰의 고유 해시 |
| `status` | `text` | 필수 | `ACTIVE`, `USED`, `REVOKED` |
| `issued_at` | `timestamptz` | 필수 | 발급 시각 |
| `expires_at` | `timestamptz` | 필수 | 만료 시각 |
| `consumed_at` | `timestamptz` | 선택 | 회전으로 사용한 시각 |
| `revoked_at` | `timestamptz` | 선택 | 폐기 시각 |
| `replaced_by_id` | `uuid` | 선택 | FK → `member_refresh_tokens.id`. 같은 세션의 후속 토큰 |

- 세션당 활성 갱신 토큰 최대 하나를 부분 고유 인덱스로 보장한다. 회전은 이전 토큰 소비와 후속 토큰 발급을 원자적으로 처리한다.
- 전달 방식과 요청 검증은 [회원 세션과 갱신](../../../plasurf-docs/design/authentication.md#회원-세션과-갱신)을 따른다.

### `email_verifications`

회원 이메일 인증의 발송 접수와 코드·링크 검증을 용도별로 한 테이블에서 관리한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 인증 요청 식별자 |
| `purpose` | `text` | 필수 | 인증 결과를 사용할 동작 |
| `target_type` | `text` | 필수 | `SIGNUP_SESSION`, `ACCOUNT`, `PROFILE` 중 하나 |
| `target_id` | `uuid` | 필수 | 대상 타입에 해당하는 논리 식별자 |
| `email` | `text` | 필수 | 발급 당시 확인할 이메일 주소 |
| `session_id` | `uuid` | 조건부 | FK → `member_sessions.id`. 로그인 상태에서 인증을 시작한 세션 |
| `secret_digest` | `bytea` | 필수 | 일회용 코드·링크 토큰 검증값 |
| `send_status` | `text` | 필수 | `PENDING`, `ACCEPTED`, `FAILED`, `UNKNOWN` |
| `send_deadline_at` | `timestamptz` | 필수 | 발송 요청의 접수 여부를 확인할 시한 |
| `accepted_at` | `timestamptz` | 조건부 | 발송 서비스의 접수 확인 시각. `ACCEPTED`에서 필수 |
| `failed_attempts` | `integer` | 필수 | 검증 실패 횟수. 기본값 `0` |
| `issued_at` | `timestamptz` | 조건부 | 발송이 접수된 코드·링크를 활성화한 시각. 미활성 행에서는 비움 |
| `expires_at` | `timestamptz` | 조건부 | 활성화된 코드·링크의 만료 시각. 미활성 행에서는 비움 |
| `verified_at` | `timestamptz` | 선택 | 코드·링크의 검증을 마친 시각 |
| `consumed_at` | `timestamptz` | 선택 | 최종 동작에 인증 결과를 사용한 시각 |
| `invalidated_at` | `timestamptz` | 선택 | 재발급 또는 상태 변경으로 무효화한 시각 |

| 용도 | 대상 및 범위 |
|---|---|
| `SIGNUP` | `SIGNUP_SESSION` · 발급한 가입 세션과 해당 이메일 |
| `PASSWORD_RESET` | `ACCOUNT` · 발급 당시 등록 이메일. 활성 계정과 복구 마감 전의 탈퇴 예약 계정에 사용. 링크 확인과 제출에 회원 세션을 요구하지 않음 |
| `PROFILE_DELETE` | `PROFILE` · 삭제할 프로필과 인증을 시작한 로그인 세션 |
| `WITHDRAWAL_REQUEST` | `ACCOUNT` · 로그인한 계정과 인증을 시작한 로그인 세션 |

- DB `CHECK`로 용도와 대상 타입의 조합을 제한한다. 최종 동작과 인증 소비를 같은 트랜잭션에 넣는다.
- 가입은 용도와 정규화 이메일, 탈퇴 예약은 용도와 계정 ID를 기준으로 발송을 집계한다. 집계 범위와 `accepted_at`에 인덱스를 둔다. 한도 확인과 `PENDING` 등록을 직렬화하고, 코드 활성화와 이전 코드 무효화는 함께 커밋한다.
- 회원 비밀번호 재설정 링크는 `issued_at`부터 30분 뒤에 만료한다. 탈퇴 예약 중 발급한 링크는 `purge_after`가 더 이르면 그 시각에 만료한다. [재설정 요청 한도](../../../plasurf-docs/design/authentication.md#비밀번호-재설정-요청-한도)는 별도로 집계한다.
- `SIGNUP`에서 만료 전 검증을 마친 결과는 가입 세션이 만료되거나 다른 주소로 바뀌거나 최종 소비될 때까지 유지한다. 코드 만료만으로 이미 검증된 결과를 정리하지 않는다.
- 발송 상태 전환·유효기간·만료 정리는 [이메일 확인과 발송](../../../plasurf-docs/design/authentication.md#이메일-확인과-발송)을 따른다. 최종 계정 파기에서는 다형 대상 참조에 연결된 인증 행도 정리한다.

### `login_throttles`

회원과 관리자의 비밀번호 로그인 실패를 PostgreSQL에서 계정별·접속 출처별로 집계해 대기시간을 적용한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `realm` | `text` | 필수 | PK 구성. `MEMBER`, `ADMIN` |
| `scope_type` | `text` | 필수 | PK 구성. `ACCOUNT`(로그인 이메일), `SOURCE`(접속 출처) |
| `scope_key` | `bytea` | 필수 | PK 구성. 정규화한 로그인 이메일 또는 접속 출처 IP의 HMAC. IPv6는 /64 단위로 묶는다 |
| `window_started_at` | `timestamptz` | 필수 | 현재 집계 구간의 시작 시각 |
| `failure_count` | `integer` | 필수 | 현재 구간의 실패 횟수. 기본값 `0` |
| `penalty_level` | `integer` | 필수 | 반복 차단에 따른 대기 증가 단계. 기본값 `0` |
| `blocked_until` | `timestamptz` | 선택 | 이 시각 전에는 비밀번호를 검증하지 않고 거절 |
| `last_failed_at` | `timestamptz` | 필수 | 마지막 실패 시각 |
| `expires_at` | `timestamptz` | 필수 | 이 행을 정리해도 되는 시각 |

- 계정과 FK로 연결하지 않는다. `expires_at`이 지난 행을 만료 작업에서 정리한다. 원문 이메일과 IP 대신 Secret Manager의 키로 만든 HMAC을 보관한다.
- 실패는 `INSERT ... ON CONFLICT DO UPDATE`로 원자적으로 누적한다. 실제 검사와 초기화 대상은 [로그인 실패 제한](../../../plasurf-docs/design/authentication.md#로그인-실패-제한)을, DB 계정별 행 권한은 [PostgreSQL 접근과 권한](../../../plasurf-docs/design/../infrastructure/postgresql.md#접근과-권한)을 따른다.

### `password_reset_requests`

회원과 관리자의 비밀번호 설정·재설정 요청을 인증 영역과 접속 출처·대상 이메일별로 집계한다. 계정 FK 없이 각 범위에서 허용한 요청마다 한 행을 기록한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `realm` | `text` | 필수 | `MEMBER`, `ADMIN` |
| `scope_type` | `text` | 필수 | `SOURCE`, `EMAIL` |
| `scope_key` | `bytea` | 필수 | 정규화한 IP 또는 이메일의 HMAC |
| `requested_at` | `timestamptz` | 필수 | 집계 기준 요청 시각 |
| `expires_at` | `timestamptz` | 필수 | 요청 시각에서 60분 뒤 |

- 집계에는 `(realm, scope_type, scope_key, requested_at)`, 만료 정리에는 `(expires_at)` 인덱스를 사용한다.
- 행 수준 보안으로 회원·관리자 API는 자기 영역만 조회·삽입할 수 있다. worker는 두 영역에서 만료된 행만 조회·삭제할 수 있다. [서비스 역할](README.md#재설정-집계-권한과-신고-사유-제약)

## 2. 공용 장소·카테고리·레이블

```mermaid
erDiagram
    places ||..o{ place_photos : "공용 사진"
    admin_accounts ||..o{ place_photo_uploads : "사진 업로드 요청"
    places ||--|{ place_category_assignments : "장소"
    place_categories ||--o{ place_category_assignments : "카테고리"
    places ||--o{ place_label_assignments : "장소"
    place_labels ||--o{ place_label_assignments : "레이블"
    places ||..o{ place_external_ids : "외부 출처"
    places ||--o| place_region_lookups : "SGIS 배치 조회 상태"
    place_categories |o..o{ place_category_mappings : "외부 업종 매핑"
```

### `places`

여러 회원과 외부 출처가 함께 참조하는 공용 장소 원장이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `name` | `text` | 필수 | 장소명 |
| `description` | `text` | 선택 | 관리자가 작성한 장소 상세용 소개. NFC 정규화한 일반 텍스트로 1~500 코드 포인트 |
| `business_status` | `text` | 필수 | `OPERATING`(영업 중), `TEMPORARILY_CLOSED`(휴업), `CLOSED`(폐업). 기본값 `OPERATING` |
| `business_status_source` | `text` | 선택 | 현재 영업 상태를 확인한 출처·근거 |
| `business_status_verified_at` | `timestamptz` | 선택 | 현재 영업 상태를 확인한 시각. 기본값으로 간주한 상태는 비움 |
| `road_address` | `text` | 선택 | 확인된 전체 도로명주소 |
| `lot_address` | `text` | 선택 | 확인된 전체 지번주소 |
| `detail_location` | `text` | 선택 | 층·호수·출입구 안내. 최대 100자 |
| `opened_on` | `date` | 선택 | 실제로 확인된 개업일. 서비스 등록일로 대신하지 않음 |
| `opening_source` | `text` | 선택 | 개업일의 확인 출처 |
| `sido` | `text` | 선택 | 좌표로 확인된 시·도 이름 |
| `sigungu` | `text` | 선택 | 좌표로 확인된 시·군·구 이름 |
| `sigungu_code` | `text` | 선택 | 시·도 간에도 고유한 시·군·구 코드. HOT 지역 집계에 사용 |
| `eupmyeondong` | `text` | 선택 | 좌표로 확인된 행정 읍·면·동 이름 |
| `legal_dong_code` | `text` | 선택 | 별도로 확인한 법정동코드 |
| `latitude` | `double precision` | 필수 | WGS84 방문 위치의 위도. 범위 -90~90 |
| `longitude` | `double precision` | 필수 | WGS84 방문 위치의 경도. 범위 -180~180 |
| `admin_location_changed_at` | `timestamptz` | 선택 | 관리자가 장소를 등록하거나 방문 좌표를 실제로 바꾼 시각 |
| `edit_version` | `bigint` | 필수 | 양의 장소 편집 버전. 최초값 `1` |
| `created_at` | `timestamptz` | 필수 | 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 수정 시각 |

- 장소를 등록·적재할 때 방문 좌표가 있어야 한다. 제공된 도로명주소와 지번주소는 전체 표기를 저장하며 빈 문자열과 공백만 있는 값은 저장하지 않는다. 목록의 축약 표시는 조회·표시 계층에서 처리한다. 상세 위치는 주소와 별도로 저장한다.
- 장소 소개는 관리자 등록·수정에서만 기록한다. 비어 있으면 `NULL`이며, `CHECK (char_length(description) BETWEEN 1 AND 500)`으로 저장 값의 길이를 검사한다. 소개가 바뀌면 기존 장소 편집 버전과 수정 시각 갱신 규칙을 적용한다. [장소 정보 정책](../../../plasurf-docs/design/../policies/product-policy.md#공용-장소-정보)
- 등록하거나 좌표를 변경할 때 [리버스 지오코딩](../../../plasurf-docs/design/external-integrations.md#장소-행정구역-조회)으로 확인한 행정구역 이름과 코드를 저장한다. 미확인 값은 `NULL`로 둔다. 행정동 조회 결과는 `legal_dong_code`에 저장하지 않는다.
- 좌표가 바뀌면 이전 좌표에서 얻은 행정구역을 새 좌표 값과 함께 교체한다. 새 좌표에 대한 조회 결과가 없거나 실패하면 해당 행정구역 값은 비우고, 일시 실패는 재시도한다. 조회 결과는 조회에 사용한 좌표가 여전히 현재 좌표일 때만 저장한다.
- 관리자 수정은 장소 행을 잠근 뒤 조회 시 받은 편집 버전을 비교한다. 편집 가능한 값이나 카테고리·레이블·사진 연결과 순서가 실제로 바뀌면 해당 변경과 `edit_version` 증가, `updated_at` 갱신을 같은 트랜잭션에서 처리한다. 외부 적재가 같은 값을 바꿀 때도 버전을 올린다. 좌표의 비동기 행정구역 조회 결과나 공유 카테고리의 아이콘만 갱신될 때는 편집 버전을 유지한다. [장소 수정 API](../../../plasurf-docs/design/api/admin.md#공용-장소-수정)
- 계정이나 프로필을 지워도 다른 회원이 공유하는 장소는 유지한다.
- 공용 사진과 대표 이미지 순서는 [place_photos](#place_photos)에서 조회한다.
- `opened_on`과 `opening_source`는 함께 입력하거나 함께 비운다. OPEN 판정은 한국 날짜 기준으로 개업일이 미래가 아니고 개업일로부터 30일이 지나지 않았는지 확인한다.
- `business_status`는 허용한 세 값으로 제한한다. 등록 시 폐업·휴업이 확인되지 않았으면 `OPERATING`을 적용하며 모든 장소의 사전 영업 확인을 요구하지 않는다. 미확인을 별도 상태로 저장하지 않는다.
- `business_status_source`와 `business_status_verified_at`은 함께 저장하거나 함께 비운다. 기본값으로 영업 중을 간주할 때는 둘 다 비울 수 있다. 휴업·폐업 상태는 두 값이 필수다. 관리자 요청으로 상태를 바꾸거나 확인 정보를 갱신할 때는 새 요청에 두 값을 함께 제출한다. 확인 시각은 저장 시점보다 미래일 수 없다.
- 새 확인 정보가 없는 재적재에서는 기존 상태와 확인 정보를 보존한다. 원천에서 누락됐다는 이유만으로 `CLOSED`로 바꾸지 않는다. 상태 변경과 확인 정보 저장은 함께 커밋한다. 확인 근거 인정 기준·원천별 우선순위는 장소 운영 기능에서 정한다.
- 폐업만으로 장소와 연결 기록을 삭제하지 않는다. 같은 업소의 이전·재영업이 확인되면 같은 `id`로 필요한 정보를 갱신하고 연결을 유지한다. 동일성 판단이 불확실하면 관리자가 확인하며 자동으로 병합하지 않는다. 일반 검색·새 장소 추천은 `CLOSED`를 제외하고 기존 저장·기록·직접 링크에서는 상태와 함께 제공한다. `TEMPORARILY_CLOSED`는 상태를 표시하면서 검색에 포함한다.
- 이름 조각 GIN 인덱스, `(latitude, longitude)` 인덱스와 `(name COLLATE "C", id)` 인덱스를 둔다. [장소 조회 인덱스](README.md#장소-조회-인덱스)

### `place_photos`

장소에 연결한 공용 사진과 표시 순서를 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 재정렬해도 유지하는 사진 식별자 |
| `place_id` | `uuid` | 필수 | FK → `places.id` |
| `position` | `smallint` | 필수 | 1~5. `1`이 대표 이미지 |
| `storage_key` | `text` | 필수 | 검증·변환된 표시용 객체 키. 고유 |
| `source` | `text` | 선택 | 사진 출처. 입력된 값이 없으면 `NULL` |
| `created_at` | `timestamptz` | 필수 | 장소에 최초 연결한 시각 |

- `(place_id, position)`은 고유하며 장소당 순번은 `1`부터 연속으로 매긴다. 순서가 비어 있으면 사진이 없는 장소다. 순서 교체 중에는 고유 제약 검사를 커밋 시점까지 유예한다.
- 장소 행을 잠근 트랜잭션에서 새 업로드를 소비하고 사진 목록을 바꾼다. 최종 목록에서 제거된 사진의 키만 삭제 작업에 등록한다. [공용 장소 사진 생명주기](../../../plasurf-docs/design/data-lifecycle.md#공용-장소-사진)

### `place_photo_uploads`

장소에 연결하기 전 운영자가 업로드한 공용 사진의 처리 상태를 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 업로드 식별자 |
| `created_by_admin_id` | `uuid` | 필수 | FK → `admin_accounts.id`. 업로드를 시작한 관리자 |
| `status` | `text` | 필수 | `PENDING`, `READY`, `FAILED`, `ATTACHED`, `DELETING` |
| `source_storage_key` | `text` | 선택 | 업로드할 원본 키. 삭제 작업 등록 후 비움 |
| `display_storage_key` | `text` | 선택 | 표시용 객체 키. 장소에 연결하거나 삭제 작업을 등록한 뒤 비움 |
| `error_code` | `text` | 조건부 | 처리 실패 코드. `UNSUPPORTED_TYPE`, `TOO_LARGE`, `PROCESSING_FAILED` 중 하나. `FAILED`에서는 필수 |
| `upload_expires_at` | `timestamptz` | 필수 | 업로드 주소의 만료 시각 |
| `unattached_expires_at` | `timestamptz` | 선택 | 변환을 마친 미첨부 사진의 정리 기준 시각 |
| `created_at` | `timestamptz` | 필수 | 업로드 요청 시각 |

- 장소에 연결할 때 행을 잠근 뒤 요청 관리자와 `READY` 상태, 미첨부 만료 여부를 재확인한다. 표시용 키를 `place_photos`로 옮기고 `ATTACHED`로 전환하는 작업은 한 트랜잭션에서 처리한다. 정리 대상은 잠근 뒤 `DELETING`으로 전환하고 파일 삭제 작업에 등록한다. [공용 장소 사진 생명주기](../../../plasurf-docs/design/data-lifecycle.md#공용-장소-사진)

### `place_categories`

서비스에서 관리하는 평면 카테고리 목록이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `code` | `text` | 필수 | 등록 후 고정하는 카테고리 코드. 카테고리 내 고유 |
| `name` | `text` | 필수 | 앞뒤 공백을 제거하고 NFC로 정규화한 표시 이름. 1~50 코드 포인트 |
| `description` | `text` | 선택 | 관리자용 적용 범위 설명. NFC 정규화한 일반 텍스트로 1~500 코드 포인트 |
| `icon_code` | `text` | 필수 | 관리자가 [허용 목록](../../../plasurf-docs/design/api/admin.md#카테고리-아이콘-코드)에서 선택한 카테고리 아이콘 |
| `sort_order` | `integer` | 필수 | 표시 순서. 기본값 `0` |
| `active` | `boolean` | 필수 | 사용 여부. 기본값 `true` |
| `created_at` | `timestamptz` | 필수 | 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 수정 시각 |

`code`에 `UNIQUE`를 두고 [분류 코드 형식](../../../plasurf-docs/design/api/admin.md#분류-코드-형식과-오류)을 `CHECK`로 보장한다. 카테고리 수정 시 등록한 코드를 유지한다.

장소의 대표 카테고리 아이콘은 연결된 카테고리의 현재 `icon_code`를 사용한다. 아이콘 변경은 카테고리 행에 저장하며 해당 분류를 대표로 쓰는 장소의 표시에도 반영한다. 회원이 고른 저장 장소 아이콘의 우선순위는 [저장 장소 아이콘 정책](../../../plasurf-docs/design/../policies/product-policy.md#저장-장소-아이콘)을 따른다. 비활성 카테고리는 신규 부여와 대표 지정에서 제외한다. 기존 대표 참조가 있으면 모두 대체한 뒤 비활성화한다.

### `place_category_assignments`

한 장소의 카테고리 목록과 대표 표시를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `place_id` | `uuid` | 필수 | FK → `places.id` |
| `category_id` | `uuid` | 필수 | FK → `place_categories.id` |
| `is_primary` | `boolean` | 필수 | 대표 카테고리 여부. 기본값 `false` |

- `(place_id, category_id)` 복합 PK로 같은 카테고리의 중복 부여를 막는다. `place_id WHERE is_primary` 부분 고유 인덱스로 대표를 최대 하나로 제한한다.
- 장소 생성·수정·적재 모두 작업이 끝날 때 대표가 하나 존재하도록 보장한다. 대표 변경은 장소 행을 잠근 뒤 기존 대표 해제와 새 대표 지정을 함께 커밋한다. 대표 지정과 카테고리 비활성화는 해당 카테고리 행을 잠근 뒤 각각 활성 상태와 대표 참조를 다시 확인한다.

### `place_labels`

관리자가 만드는 공용 장소 레이블 목록이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `code` | `text` | 필수 | 등록 후 고정하는 레이블 코드. 레이블 내 고유 |
| `name` | `text` | 필수 | 앞뒤 공백을 제거하고 NFC로 정규화한 표시 이름. 1~50 코드 포인트 |
| `description` | `text` | 선택 | 관리자용 부여 기준 설명. NFC 정규화한 일반 텍스트로 1~500 코드 포인트 |
| `type` | `text` | 필수 | `cuisine`, `menu`, `atmosphere`, `amenity`, `visit_condition` 중 하나 |
| `active` | `boolean` | 필수 | 사용 여부. 기본값 `true` |
| `created_at` | `timestamptz` | 필수 | 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 수정 시각 |

`code`에 `UNIQUE`를 두고 [분류 코드 형식](../../../plasurf-docs/design/api/admin.md#분류-코드-형식과-오류)을 `CHECK`로 보장한다. 레이블 수정 시 등록한 코드를 유지한다.

### `place_label_assignments`

장소와 레이블 사이의 다대다 관계다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `place_id` | `uuid` | 필수 | FK → `places.id` |
| `label_id` | `uuid` | 필수 | FK → `place_labels.id` |

- `(place_id, label_id)` 복합 PK를 둔다. 관리자가 장소당 0개 이상 부여할 수 있고 개수 상한은 없다. 비활성 레이블은 기존 연결을 유지하며 새로 부여할 수 없다.

### `place_external_ids`

외부 데이터의 장소 식별자를 서비스의 공용 장소에 연결한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `provider` | `text` | 필수 | 외부 데이터 제공자 코드 |
| `external_id` | `text` | 필수 | 제공자의 장소 식별자 |
| `place_id` | `uuid` | 필수 | FK → `places.id` |
| `source_category` | `text` | 선택 | 외부 업종 코드 |
| `source_payload` | `jsonb` | 선택 | 적재에 사용한 외부 원본 데이터 |
| `fetched_at` | `timestamptz` | 필수 | 마지막 수집 시각 |
| `created_at` | `timestamptz` | 필수 | 연결 생성 시각 |

- PK는 `(provider, external_id)`다. 여러 출처가 같은 내부 장소를 참조할 수 있다.

### `place_category_mappings`

외부 업종 코드를 서비스 카테고리에 매핑한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `provider` | `text` | 필수 | 외부 데이터 제공자 코드 |
| `source_category` | `text` | 필수 | 제공자의 업종 코드 |
| `category_id` | `uuid` | 선택 | FK → `place_categories.id`. 매핑 대상 |
| `created_at` | `timestamptz` | 필수 | 매핑 생성 시각 |

- PK는 `(provider, source_category)`다. 적재기는 실제 매핑이 있는 코드에서 사용할 카테고리를 찾아 장소에 부여한다.

### `place_region_lookups`

`worker-sgis`가 시·군·구 코드를 확인하지 못한 장소의 조회 상태를 보관한다. 장소당 한 행이며 배치만 읽고 쓴다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `place_id` | `uuid` | 필수 | PK 및 FK → `places.id` |
| `latitude` | `double precision` | 필수 | 조회에 사용한 위도 |
| `longitude` | `double precision` | 필수 | 조회에 사용한 경도 |
| `admin_location_changed_at` | `timestamptz` | 선택 | 조회를 시작할 때의 `places.admin_location_changed_at` |
| `status` | `text` | 필수 | `RETRY_WAIT`(재시도 대기), `NO_CODE`(코드 미확인), `FAILED`(재시도 소진) |
| `attempt_count` | `integer` | 필수 | 해당 좌표의 배치 시도 횟수. `RETRY_WAIT` 1~4, `FAILED` 5, `NO_CODE` 1~5 |
| `next_attempt_at` | `timestamptz` | 조건부 | `RETRY_WAIT`의 다음 시도 시각 |
| `last_error_code` | `text` | 조건부 | `RETRY_WAIT` 또는 `FAILED`의 마지막 실패 유형 |
| `created_at` | `timestamptz` | 필수 | 행 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 마지막 조회 결과 기록 시각 |

### `sgis_daily_usage`

`worker-sgis`가 한국 날짜별 호출량과 배치 중단 사유를 보관한다. 배치만 읽고 쓴다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `usage_date` | `date` | 필수 | PK. 호출을 기록한 한국 날짜 |
| `call_count` | `integer` | 필수 | 배치가 호출 직전에 기록한 요청 수. 0 이상, 기본값 `0` |
| `stop_reason` | `text` | 선택 | `DAILY_CAP`, `PROVIDER_LIMIT`, `AUTH_OR_CONFIG` |
| `stopped_at` | `timestamptz` | 선택 | 중단 시각. 중단 사유와 함께 기록하거나 비움 |
| `created_at` | `timestamptz` | 필수 | 행 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 마지막 갱신 시각 |

## 3. 장소 기록·게시글·이미지

```mermaid
erDiagram
    profiles ||..o{ profile_places : "내 장소 기록"
    places ||..o{ profile_places : "기록 대상"
    profiles ||..o{ posts : "작성"
    profiles ||..o{ post_creation_keys : "게시글 작성 재시도"
    places ||..o{ posts : "게시글의 장소"
    profiles ||..o{ media : "이미지 소유"
    media |o..o| profiles : "프로필 사진"
    profile_places ||--o{ profile_place_photos : "대표 리뷰 사진"
    posts ||--o{ post_photos : "게시글 사진"
    media ||..o{ profile_place_photos : "이미지 참조"
    media ||..o{ post_photos : "이미지 참조"
```

### `profile_places`

프로필과 장소 조합당 하나인 내 장소 기록이다. 저장 표시, 개인 메모, 방문 상태, 대표 리뷰를 함께 담는다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 내 장소 기록의 식별자 |
| `profile_id` | `uuid` | 필수 | FK → `profiles.id` |
| `place_id` | `uuid` | 필수 | FK → `places.id` |
| `saved_at` | `timestamptz` | 선택 | 장소 저장 시각. 비어 있으면 미저장 |
| `saved_icon_code` | `text` | 선택 | 저장한 장소에 선택한 아이콘 |
| `memo` | `text` | 선택 | 소유자만 보는 개인 메모. 최대 500자 |
| `status` | `text` | 필수 | `NONE`, `WANT_TO_VISIT`, `VISITED` |
| `visibility` | `text` | 필수 | 저장 사실과 대표 리뷰의 공개 범위. `PUBLIC`, `CLOSE_FRIENDS`, `PRIVATE` 중 하나. 기본값 `PUBLIC` |
| `review_id` | `uuid` | 선택 | 현재 대표 리뷰의 고유 ID. 신고·조치가 이 ID를 참조 |
| `review_version` | `bigint` | 조건부 | 현재 대표 리뷰의 양의 콘텐츠 버전. 새 리뷰는 `1`, 리뷰가 없으면 비움 |
| `rating` | `numeric(2,1)` | 선택 | 1~5점, 0.5점 단위 |
| `review` | `text` | 선택 | 대표 리뷰 본문. 최대 2,000자 |
| `review_created_at` | `timestamptz` | 조건부 | 현재 대표 리뷰의 최초 작성 시각. NEW 판정에 사용 |
| `review_updated_at` | `timestamptz` | 조건부 | 대표 리뷰 작성 또는 마지막 내용 수정 시각. 리뷰가 없으면 비움 |
| `created_at` | `timestamptz` | 필수 | 내 장소 기록 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 내 장소 기록의 수정 시각 |

- `(profile_id, place_id)`와 `review_id`를 각각 고유하게 둔다. 저장 해제 시 저장 시각과 아이콘만 비우고, 메모·방문 상태·리뷰는 유지한다.
- `visibility`는 메모만 있는 기록에도 필수이며 메모 자체는 공개하지 않는다. 저장 해제·리뷰 삭제·재작성에도 기존 값을 유지한다. 명시적인 공개 범위 변경 없이 `PUBLIC`으로 초기화하지 않는다.
- 신규 리뷰 작성 요청에서 별점·본문·사진이 모두 없으면 거절한다. 공백만 있는 본문은 없는 것으로 판단한다. 기존 리뷰 수정에서 세 항목이 모두 없어지면 리뷰 삭제 규칙을 적용하고 저장·메모·방문 상태는 유지한다. 리뷰 작성 없이 다른 장소 기록만 변경하는 요청에는 신규 리뷰 작성 검증을 적용하지 않는다.
- 저장하지 않은 장소에도 메모·방문 상태·리뷰를 둘 수 있다. 저장 아이콘 선택은 저장된 장소에만 허용한다. 특정 프로필의 개별 저장 장소 표시는 `saved_icon_code`를 우선하고, 없으면 현재 대표 카테고리 아이콘을 사용한다. 카테고리 변경만으로 `saved_icon_code`를 변경하지 않는다.
- 별점·본문·사진 중 하나가 생기면 리뷰 ID를 발급하고 `review_version = 1`, `review_created_at`과 `review_updated_at`을 기록한다. 별점·본문·사진·첨부 순서가 바뀌면 ID와 최초 작성 시각을 유지하고 같은 트랜잭션에서 버전을 한 번 올리고 `review_updated_at`만 갱신한다. 저장·메모·방문 상태·공개 범위 변경은 리뷰 버전이나 정렬 시각에 영향을 주지 않는다.
- 리뷰를 삭제하면 첨부 연결을 정리하고 리뷰 ID·버전·두 시각을 비운다. 다시 작성하면 새 ID와 버전 `1`을 사용한다. `CHECK`로 ID·버전·최초 작성 시각·수정 시각이 함께 존재하거나 모두 비어 있도록 보장한다. 열람 권한은 현재 공개 범위·관계·차단·노출 제한과 함께 판정한다.
- `(place_id)` 인덱스로 장소별 저장 표시와 리뷰를 찾는다.

### `posts`

한 프로필이 장소에 남긴 게시글이다. 같은 장소에 여러 개 작성할 수 있다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 게시글과 신고 대상 식별자 |
| `author_profile_id` | `uuid` | 필수 | FK → `profiles.id` |
| `place_id` | `uuid` | 필수 | FK → `places.id`. 게시글을 작성할 때 정하고 이후 유지 |
| `body` | `text` | 선택 | 본문. 최대 2,000자 |
| `content_version` | `bigint` | 필수 | 신고 증빙을 구분하는 양의 게시글 콘텐츠 버전. 기본값 `1` |
| `created_at` | `timestamptz` | 필수 | 작성 시각 |
| `updated_at` | `timestamptz` | 필수 | 수정 시각 |

- 본문 또는 사진이 하나 이상 있어야 한다. 공통 입력 처리 후 빈 본문은 `NULL`로 저장한다. 신규 작성과 수정 모두 본문·사진이 없으면 요청 전체를 거절하고 기존 내용을 유지한다. 빈 수정 요청을 삭제로 해석하지 않고 별도 삭제 동작을 사용한다. 사진은 게시글당 최대 10장이다. 첨부 개수·순서와 본문 저장을 같은 트랜잭션에서 검사한다. 작성자는 장소 저장 여부와 관계없이 게시글을 작성할 수 있다.
- 본문·사진·첨부 순서가 실제로 바뀌면 같은 트랜잭션에서 `content_version`을 한 번 올리고 `updated_at`을 갱신한다. 게시글의 열람 권한은 작성자 프로필의 공개 설정과 현재 관계·차단·노출 제한을 따른다.

### `post_creation_keys`

게시글 작성 재시도에 사용하는 `Idempotency-Key`의 완료 결과를 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `profile_id` | `uuid` | 필수 | FK → `profiles.id`. 작성 프로필 |
| `key` | `text` | 필수 | 클라이언트가 생성한 멱등 키 |
| `request_digest` | `bytea` | 필수 | 장소 ID와 정규화된 요청 본문을 비교하는 값 |
| `post_id` | `uuid` | 필수 | 생성 결과의 논리 식별자. 글 삭제 후에도 키 만료까지 유지 |
| `expires_at` | `timestamptz` | 필수 | [재시도 계약](../../../plasurf-docs/design/api/README.md#오류와-재시도)에 따른 보관 만료 시각 |

- `(profile_id, key)`를 PK로 두고 같은 키의 요청을 직렬화한다. 게시글 생성과 결과 저장을 함께 커밋한다. 프로필 삭제·계정 파기에서 그 프로필의 키를 함께 정리하며 만료된 행은 만료 작업에서 정리한다.

### `media`

프로필이 업로드한 파일의 메타데이터를 저장한다. 실제 파일은 객체 저장소에 둔다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `owner_profile_id` | `uuid` | 필수 | FK → `profiles.id` |
| `storage_key` | `text` | 필수 | 최종 표시용 파일의 고유 객체 키. 처리 완료 전에 미리 할당 |
| `source_storage_key` | `text` | 선택 | 아직 정리하지 않은 업로드 원본의 임시 객체 키 |
| `content_type` | `text` | 필수 | 파일 형식 |
| `size_bytes` | `bigint` | 필수 | 파일 크기 |
| `width` | `integer` | 선택 | 이미지 너비 |
| `height` | `integer` | 선택 | 이미지 높이 |
| `status` | `text` | 필수 | `PENDING`, `READY`, `FAILED`, `DELETING`. `DELETING`은 표시용 파일까지 삭제하기로 확정한 상태 |
| `error_code` | `text` | 조건부 | 처리 실패 코드. `UNSUPPORTED_TYPE`, `TOO_LARGE`, `PROCESSING_FAILED` 중 하나. `FAILED`에서는 필수 |
| `upload_expires_at` | `timestamptz` | 필수 | 서명 업로드 주소의 만료 시각 |
| `unattached_expires_at` | `timestamptz` | 선택 | 변환 완료한 미첨부 파일의 정리 기준 시각 |
| `created_at` | `timestamptz` | 필수 | 업로드 등록 시각 |
| `updated_at` | `timestamptz` | 필수 | 상태 변경 시각 |

- 프로필 사진의 복합 FK를 지원하도록 `(id, owner_profile_id)`에 고유 제약을 둔다. 이미지 바이트를 바꾸는 업로드는 새로운 미디어 ID와 파일 키를 사용하고 기존 파일의 바이트는 덮어쓰지 않는다. 기존 미디어를 다른 기록에 재사용할 때는 같은 ID·키를 유지한다. 객체 버전이 있다면 신고 증빙을 복사할 때 해당 버전도 고정한다.
- 프로필 사진·게시글·리뷰에 연결하기 전에 대상 프로필의 소유 파일이며 `READY`이고 미첨부 만료 시각이 지나지 않았는지 확인한다. 최초 연결이 성공하면 `unattached_expires_at`을 비운다. 최종 삭제 시 객체 키와 필요한 버전은 파일 삭제 작업에 먼저 기록한다.
- 연결 추가·제거와 미사용 파일 정리는 같은 미디어 행을 잠근 뒤 상태와 참조를 다시 확인한다. 마지막 연결을 제거할 때 `profiles.photo_media_id`, `profile_place_photos`, `post_photos`를 모두 확인하고 `DELETING` 전환과 표시용 파일 삭제 작업 등록을 함께 커밋한다. `DELETING` 상태에서는 새 연결을 만들 수 없으며 삭제 완료 후 메타데이터 행을 정리할 수 있다.
- 변환 완료 시 삭제 작업에 원본 키를 기록한 뒤 `source_storage_key`를 비운다. 원본만 지울 때는 표시용 파일과 연결을 유지한다. 변환·접근의 순서는 [이미지 업로드와 열람](../../../plasurf-docs/design/data-lifecycle.md#이미지-업로드와-열람)을 따른다.

### `profile_place_photos`

대표 리뷰에 첨부한 사진과 표시 순서를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `profile_place_id` | `uuid` | 필수 | FK → `profile_places.id` |
| `media_id` | `uuid` | 필수 | FK → `media.id` |
| `position` | `smallint` | 필수 | 표시 순서 1~10 |

- `(profile_place_id, position)`이 PK이고 `(profile_place_id, media_id)`도 고유하다. 서버는 장소 기록 소유자의 `READY` 미디어만 연결한다.

### `post_photos`

게시글에 첨부한 사진과 표시 순서를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `post_id` | `uuid` | 필수 | FK → `posts.id` |
| `media_id` | `uuid` | 필수 | FK → `media.id` |
| `position` | `smallint` | 필수 | 표시 순서 1~10 |

- `(post_id, position)`이 PK이고 `(post_id, media_id)`도 고유하다. 서버는 게시글 작성자의 `READY` 미디어만 연결한다.

#### 공개 조회·피드·지도

- 로그인하지 않은 조회에는 공용 장소 정보만 조회한다. 로그인하면 화면을 구성하기 전에 각 프로필·콘텐츠·저장 사실의 상태와 현재 열람 조건을 적용한다. 프로필 제한은 그 프로필의 게시글·리뷰·저장 사실과 첨부까지 가리고, 콘텐츠 제한은 그 콘텐츠와 첨부에 적용한다.
- 홈 피드는 팔로우 중인 프로필에서 열람할 수 있는 게시글과 대표 리뷰를 합친다. 게시글은 `posts.created_at`, 대표 리뷰는 `profile_places.review_updated_at`을 활동 시각으로 사용한다. 활동 시각 내림차순, 게시글 우선, 유형 안에서 콘텐츠 ID 내림차순으로 정렬한다. 페이지를 이어서 조회할 때도 세 정렬 키를 함께 사용한다.
- 지도는 `places.id`로 중복을 없애고, 현재 확대 수준에서 화면상 인접한 핀을 묶어 고유 장소 수를 표시한다. 단일 핀의 대표 카테고리는 `place_category_assignments.is_primary`로 찾는다. 내 저장과 지인 저장 표시는 따로 계산하며, 지인 저장 표시는 팔로우 중이고 볼 수 있는 저장 사실의 존재 여부로 결정한다.
- 장소 저장 수와 관계 수는 현재 열람 가능한 프로필·관계만 집계하고 목록과 같은 조건을 적용한다. 관계 목록을 볼 수 없으면 숫자도 제공하지 않는다.
- NEW는 `review_created_at` 기준 최근 7일의 열람 가능한 지인 리뷰, OPEN은 확인된 `opened_on` 기준 최근 30일이다.
- HOT은 `places.sigungu_code`가 있는 장소만 대상으로 하며, 같은 코드의 장소를 같은 지역으로 본다. 최근 7일의 현재 공개 프로필·전체 공개·현재 저장 상태인 `profile_places` 행을 세고, 최소 5개 프로필을 후보 조건으로 사용한다. `(profile_id, place_id)`가 고유하므로 계정 ID의 `DISTINCT` 집계를 추가하지 않는다. 계정·프로필의 활성 상태와 열람 권한 확인에 필요한 연결은 유지한다. 제공 단계에는 현재 열람자의 차단·제한 조건도 적용한다. 신고의 계정별 고유 신고자 집계와는 별개다.

## 4. 팔로우·차단·알림

```mermaid
erDiagram
    profiles ||--o{ follows : "팔로우 주체"
    profiles ||--o{ follows : "팔로우 대상"
    profiles ||..o{ follow_requests : "요청자"
    profiles ||..o{ follow_requests : "요청 대상"
    profiles ||--o{ profile_blocks : "차단 주체"
    profiles ||--o{ profile_blocks : "차단 대상"
    profiles ||..o{ notifications : "받는 프로필"
    profiles ||..o{ notifications : "행위자 프로필"
    follow_requests |o..o{ notifications : "관련 요청"
```

### `follows`

이미 성립한 팔로우와 친한 친구 지정을 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `follower_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 팔로우하는 프로필 |
| `followed_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 대상 프로필 |
| `close_friend_at` | `timestamptz` | 선택 | 팔로우하는 쪽이 친한 친구로 지정한 시각 |
| `created_at` | `timestamptz` | 필수 | 팔로우 성립 시각 |

- 두 프로필 ID가 방향을 가진 복합 PK다. 자기 자신을 팔로우할 수 없다. 관계를 제거하면 해당 방향의 친한 친구 지정도 사라진다.

### `follow_requests`

비공개 프로필에 보낸 팔로우 요청과 처리 상태를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `requester_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 요청자 |
| `target_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 요청을 받은 프로필 |
| `status` | `text` | 필수 | `PENDING`, `APPROVED`, `REJECTED`, `CANCELED` |
| `created_at` | `timestamptz` | 필수 | 접수 시각 |
| `resolved_at` | `timestamptz` | 조건부 | 대기가 끝난 시각 |

- 같은 방향의 `PENDING` 요청은 부분 고유 인덱스로 최대 하나만 허용한다. 대상은 승인·거절할 수 있고 요청자는 취소할 수 있다. 승인 상태 갱신과 팔로우 생성은 함께 처리하고, 상태가 여전히 `PENDING`일 때만 처리를 확정한다.
- 공개 프로필은 바로 팔로우한다. 비공개에서 공개로 바꿔 대기 요청을 자동 승인할 때도 승인과 관계 생성, 요청자에게 보내는 승인 알림 하나를 함께 기록한다. 승인 전환에서 `FOLLOWER_ADDED`는 생성하지 않는다. 차단 관계에서는 신규 팔로우·요청이나 기존 요청 승인이 성립하지 않도록 확인한다.

### `profile_blocks`

프로필이 차단한 상대를 방향과 함께 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `blocker_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 차단한 프로필 |
| `blocked_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 차단 대상 |
| `created_at` | `timestamptz` | 필수 | 차단 시각 |

- 두 ID가 방향을 가진 복합 PK이며 자기 차단은 금지한다. 차단을 기록할 때 양방향 팔로우·친한 친구 관계와 대기 요청을 같은 트랜잭션에서 정리한다. 팔로우 생성·요청 승인과 차단이 겹칠 수 있으므로 두 작업은 프로필에 같은 순서로 잠금을 걸고 관계를 다시 확인한다.
- 양쪽은 서로의 콘텐츠·관계 목록을 볼 수 없고, 기본 프로필은 직접 링크로만 표시한다. 검색·추천에서 제외하고 차단 알림은 보내지 않는다. 해제 시 이전 팔로우·친한 친구 관계는 복구하지 않는다.

### `notifications`

프로필별 앱 내 팔로우 알림과 읽음 상태를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `recipient_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 받는 프로필 |
| `actor_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 행동한 프로필 |
| `kind` | `text` | 필수 | `FOLLOW_REQUEST_RECEIVED`, `FOLLOW_REQUEST_APPROVED`, `FOLLOWER_ADDED` |
| `follow_request_id` | `uuid` | 선택 | FK → `follow_requests.id`. 관련 요청 |
| `created_at` | `timestamptz` | 필수 | 알림 생성 시각 |
| `read_at` | `timestamptz` | 선택 | 읽은 시각. 비어 있으면 미읽음 |

- 종류·행위자·관련 요청에서 화면 문구와 동작을 구성한다. 수신자가 알림 하나를 열 때 최초 `read_at`을 기록한다. 목록 조회에서는 읽음 시각을 갱신하지 않는다.
- 요청 알림의 행위자와 수신자는 관련 요청의 방향과 알림 종류에 맞아야 한다. 이미 처리됐거나 권한이 사라진 요청에는 처리 버튼을 표시하지 않는다. 차단·삭제·탈퇴 예약에 따른 현재 열람 조건을 표시 이름·사진·링크에도 적용한다.

## 5. 신고·관리자 조치

```mermaid
erDiagram
    accounts ||..o{ reports : "접수 당시 대상 계정"
    profiles ||..o{ reports : "신고 프로필"
    profiles ||..o{ reports : "접수 당시 소유자"
    report_snapshots ||..o{ reports : "버전별 공유 증빙"
    profiles |o..o{ report_snapshots : "논리 대상 프로필"
    posts |o..o{ report_snapshots : "논리 대상 게시글"
    profile_places |o..o{ report_snapshots : "논리 대상 대표 리뷰 ID"
    profiles ||..o{ moderation_actions : "조치 당시 소유자"
    profiles |o..o{ moderation_actions : "논리 대상 프로필"
    posts |o..o{ moderation_actions : "논리 대상 게시글"
    profile_places |o..o{ moderation_actions : "논리 대상 대표 리뷰 ID"
    admin_accounts ||..o{ moderation_actions : "조치 수행"
    reports ||--o{ moderation_action_reports : "근거 신고"
    moderation_actions ||--o{ moderation_action_reports : "관리자 조치"
    moderation_actions |o..o| moderation_actions : "이전 제한 해제"
```

### `reports`

한 프로필의 신고 접수 기록이다. 신고자·사유·접수 시각은 건마다 보존하고, 같은 대상과 버전의 신고는 증빙을 공유한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `snapshot_id` | `uuid` | 필수 | FK → `report_snapshots.id`. 대상 ID·종류·버전과 당시 증빙 |
| `owner_profile_id_at_report` | `uuid` | 필수 | FK → `profiles.id`. 대상이 프로필이면 대상 프로필, 게시글·대표 리뷰면 당시 작성 프로필 |
| `owner_account_id_at_report` | `uuid` | 필수 | FK → `accounts.id`. 당시 소유 계정 |
| `reporter_profile_id` | `uuid` | 필수 | FK → `profiles.id`. JWT에서 확인한 신고 프로필 |
| `reason_code` | `text` | 필수 | `CHECK`로 `SPAM`, `HARASSMENT`, `HATE`, `SEXUAL_CONTENT`, `IMPERSONATION`, `OTHER`만 허용 |
| `description` | `text` | 선택 | 추가 설명. 최대 1,000자 |
| `created_at` | `timestamptz` | 필수 | 접수 시각 |
| `retain_until` | `timestamptz` | 필수 | 접수 후 90일인 기본 보관 기한. 조회와 파기 시 연결된 조치의 보존 조건도 적용 |

- 대상 종류·ID·버전은 `snapshot_id`로 조회한다. 대상별 신고 조회에는 스냅샷의 유니크 키와 신고의 `(snapshot_id, created_at DESC, id DESC)` 인덱스를 사용한다. 신고가 참조하는 스냅샷의 삭제는 FK로 제한한다.
- [신고 목록 API](../../../plasurf-docs/design/api/admin.md#신고-목록-조회)의 `ownerProfileId` 필터와 응답의 `ownerProfileIdAtReport`는 `owner_profile_id_at_report`를 사용한다. 커서는 `created_at DESC, id DESC` 순서를 기준으로 한다. 전체 목록에는 `(created_at DESC, id DESC)`, 소유 프로필 조회에는 `(owner_profile_id_at_report, created_at DESC, id DESC)` 인덱스를 둔다.
- 신고 프로필과 대상 소유 프로필은 삭제 후에도 행이 남는다. 대상 소유 계정과 소유 프로필의 일치 여부는 접수 시 검증한다. 운영자가 실제로 한 조치는 별도 행에 기록한다.
- `(reporter_profile_id, snapshot_id)`를 고유하게 둔다. 같은 프로필·대상·버전의 반복 요청에는 보관 중인 기존 신고를 반환한다. 다른 버전은 다른 스냅샷으로 접수하고, 기존 신고가 보관 기한에 따라 파기된 후에는 새 신고를 만들 수 있다. 회원의 재검토 요청은 이번 모델에 추가하지 않는다.

#### 고유 신고자 수 집계

- `reports.snapshot_id → report_snapshots.id`를 연결해 대상 종류·ID와 접수 기간으로 신고를 걸러낸다. 그 결과의 `reports.reporter_profile_id → profiles.id`를 연결해 버전 전체에서 `COUNT(DISTINCT profiles.account_id)`를 계산한다.
- 한 계정의 여러 프로필이 같은 대상을 신고하면 신고 기록은 각각 남고, 고유 신고 계정 수는 하나로 집계된다. 프로필 삭제 후에도 행과 소유 계정 ID가 남으므로 보존 중인 과거 신고에도 같은 집계 규칙을 적용한다.
- [대상별 신고 목록](../../../plasurf-docs/design/api/admin.md#대상별-신고-목록-조회)은 보관 중인 신고를 스냅샷의 `(target_type, target_id)`로 묶는다. 그룹의 최대 접수 시각과 대상 유형·ID를 정렬 키로 사용한다. 같은 유형·ID의 활성 제한을 연결해 `restricted`를 판정한다. [관리자 홈 집계](../../../plasurf-docs/design/api/admin.md#관리자-홈-운영-요약)에서 제한 없는 신고 대상 수에도 같은 그룹과 필터를 사용한다.
- 신고 응답의 `retainUntil`은 저장된 기본 기한인 `reports.retain_until`과 연결된 조치들의 보관 기한 중 가장 늦은 시각을 조회 시 계산한다. 연결된 제한이 적용 중이면 `null`을 반환한다. 대상별 응답의 `nextPurgeAt`은 그룹에서 날짜가 정해진 `retainUntil` 중 가장 이른 시각이며, 날짜가 정해진 신고가 없으면 `null`이다. [보관 기한 응답](../../../plasurf-docs/design/api/admin.md#신고와-조치의-보관-기한)

### `report_snapshots`

신고가 접수된 콘텐츠 버전의 고정 증빙이다. 게시글이나 대표 리뷰가 삭제된 뒤에도 당시의 논리 식별자와 증빙을 조회할 수 있다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 신고가 참조하는 증빙 식별자 |
| `target_type` | `text` | 필수 | `PROFILE`, `POST`, `REPRESENTATIVE_REVIEW` |
| `target_id` | `uuid` | 필수 | 타입에 해당하는 대상의 논리 식별자 |
| `target_version` | `bigint` | 필수 | 접수 시 확인한 대상의 양의 콘텐츠 버전 |
| `payload` | `jsonb` | 필수 | `schemaVersion`과 유형별 콘텐츠·증빙 사진 키 및 필요한 객체 버전 |
| `created_at` | `timestamptz` | 필수 | 이 스냅샷을 저장한 시각 |

| 유형 | 대상 ID | 버전 | 스냅샷에 담을 값 |
|---|---|---|---|
| `PROFILE` | `profiles.id` | `profiles.content_version` | 사용자명, 닉네임, 소개, 증빙 사진 키 |
| `POST` | `posts.id` | `posts.content_version` | 본문, 장소 ID, 순서 있는 증빙 사진 목록 |
| `REPRESENTATIVE_REVIEW` | `profile_places.review_id` | `profile_places.review_version` | 별점, 본문, 장소 ID, 순서 있는 증빙 사진 목록 |

- `(target_type, target_id, target_version)`을 고유하게 두고 저장한 증빙은 제자리에서 수정하지 않는다. `target_version`은 대상의 콘텐츠 버전이고, JSON의 `schemaVersion`은 증빙 형식을 해석하는 데 사용한다. 원본 수정 때는 현재 버전만 갱신한다. 신고를 접수할 때 보존 중인 스냅샷이 없으면 생성한다.

- 스냅샷과 신고 접수는 함께 커밋한다. 대상 버전·권한 변경과 직렬화하거나 충돌 시 재검증한다. 공유 스냅샷을 연결할 때는 삭제와 경합하지 않도록 보호한다. 마지막 보존 참조가 사라지면 스냅샷 삭제와 증빙 파일 삭제 작업 등록을 함께 처리한다. [신고 접수와 증빙 정리](../../../plasurf-docs/design/data-lifecycle.md#신고-접수와-증빙-정리)

### `moderation_actions`

관리자가 대상에 실제로 적용한 제한과 해제, 그 판단 근거를 기록한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 조치 식별자 |
| `target_type` | `text` | 필수 | `PROFILE`, `POST`, `REPRESENTATIVE_REVIEW` |
| `target_id` | `uuid` | 필수 | 조치 대상의 논리 식별자. 신고와 같은 타입별 매핑 |
| `subject_profile_id` | `uuid` | 필수 | FK → `profiles.id`. 조치 당시 대상 소유 프로필 |
| `action_type` | `text` | 필수 | `RESTRICT_VISIBILITY`, `RELEASE_VISIBILITY` |
| `reason_text` | `text` | 필수 | 앞뒤 공백 제거 후 NFC 정규화한 판단 근거. 1~1,000 코드 포인트 |
| `actor_admin_id` | `uuid` | 필수 | FK → `admin_accounts.id`. 처리 관리자 |
| `reverses_action_id` | `uuid` | 조건부 | FK → `moderation_actions.id`. 해제의 경우 원래 제한 조치 |
| `created_at` | `timestamptz` | 필수 | 조치 시각 |
| `ended_at` | `timestamptz` | 조건부 | 제한이 해제되거나 대상이 영구 삭제된 시각. 활성 제한과 해제 행에서는 비움 |
| `retain_until` | `timestamptz` | 조건부 | 제한 종료 후 90일. 활성 제한은 비우고, 해제 행은 해제한 제한과 같은 기한을 적용 |

- 제한과 해제 모두 정규화한 판단 근거를 저장하며, DB는 `CHECK (char_length(reason_text) BETWEEN 1 AND 1000)`을 적용한다. [조치 요청 검증](../../../plasurf-docs/design/api/admin.md#노출-제한-또는-해제-기록)
- 활성 제한은 대상 종류·ID별로 최대 하나다. 해제는 같은 종류·ID의 활성 제한을 가리키며 `reverses_action_id`를 고유하게 둔다. 대상별 제한과 해제를 직렬화하고 원래 제한의 종료 갱신과 해제 행의 생성을 함께 커밋한다.
- 현재 노출 제한은 대상 종류·ID가 일치하고 `ended_at`이 비어 있는 `RESTRICT_VISIBILITY`로 판정한다. 콘텐츠 버전의 증가와 복구 가능한 탈퇴 예약은 제한을 종료하지 않는다. 해제 또는 대상의 영구 삭제를 확정할 때 종료 시각과 보관 기한을 기록한다. 제한과 해제의 보관 관계는 함께 정리한다.
- 회원 백엔드와 파기 작업자는 자신이 영구 삭제하는 대상의 활성 제한에 한해 `ended_at`과 `retain_until`을 갱신할 수 있다. 삭제와 제한 종료를 같은 트랜잭션으로 처리하는 제한된 DB 함수로 제공하고, 이 경로에는 제한 생성·수동 해제·다른 대상의 조치 변경 권한을 주지 않는다. 삭제에 따른 종료는 `RELEASE_VISIBILITY` 행을 만들지 않으며, 관리자의 직접 제한·해제는 관리자 백엔드에서만 처리한다.
- 조치와 근거 신고 연결, 감사 이벤트 등록은 같은 DB 트랜잭션에 넣는다.
- [대상 미리보기](../../../plasurf-docs/design/api/admin.md#신고-대상-미리보기)는 유형·ID에 해당하는 현재 프로필·게시글·대표 리뷰에서 조회한다. 게시글과 대표 리뷰는 연결된 장소의 ID와 이름을 사용한다. 활성 제한 목록의 미리보기는 근거 신고의 연결 여부와 독립적으로 조회한다.
- [관리자 홈 집계](../../../plasurf-docs/design/api/admin.md#관리자-홈-운영-요약)의 활성 제한 수는 종료 시각이 없는 `RESTRICT_VISIBILITY` 행 수이며, 휴업 장소 수는 `places.business_status = 'TEMPORARILY_CLOSED'`인 행 수다.

### `moderation_action_reports`

관리자가 조치의 근거로 선택한 신고를 연결한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `action_id` | `uuid` | 필수 | FK → `moderation_actions.id` |
| `report_id` | `uuid` | 필수 | FK → `reports.id` |

- `(action_id, report_id)`가 복합 PK다. 게시글·리뷰 조치에는 스냅샷의 종류와 대상 ID가 일치하는 신고를 연결한다. 프로필 조치에는 그 프로필 자체와 그 프로필이 작성한 콘텐츠의 신고를 연결할 수 있다. 이때 신고 시점의 소유 프로필 ID를 사용한다.
- 기본 보관 기한이 지난 신고도 연결된 제한이 적용 중이거나 연결된 조치 중 보관 기한이 남아 있으면 유지한다. 증빙 파기와 조치의 근거 연결이 동시에 진행되면 보존 여부를 같은 트랜잭션에서 확인한다. 신고별 보존 조건을 조회할 때 `report_id` 인덱스를 사용한다.

## 6. 탈퇴·계정 파기·파일 삭제

```mermaid
erDiagram
    accounts ||..o| account_purge_jobs : "계정 파기 작업"
    account_purge_jobs |o..o{ media_deletion_jobs : "계정 파기의 파일 작업"
    profiles |o..o{ media_deletion_jobs : "회원 파일의 소유 프로필"
```

### `account_purge_jobs`

유예가 끝난 계정의 파기를 맡고, 서버가 중단돼도 이어서 진행할 수 있도록 진행 상태를 저장한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `account_id` | `uuid` | 필수 | FK → `accounts.id`. 계정당 작업 최대 하나 |
| `status` | `text` | 필수 | `QUEUED`, `RUNNING`, `RETRY_WAIT`, `COMPLETED` |
| `attempt_count` | `integer` | 필수 | 작업을 맡은 횟수. 기본값 `0` |
| `next_attempt_at` | `timestamptz` | 선택 | 다음 시도 또는 파일 완료 확인 시각 |
| `lease_until` | `timestamptz` | 선택 | 현재 작업자가 맡을 수 있는 시한 |
| `claim_token` | `uuid` | 선택 | 작업 할당마다 새로 만드는 실행 식별자 |
| `last_error_code` | `text` | 선택 | 마지막 실패 원인 코드 |
| `db_cleanup_completed_at` | `timestamptz` | 선택 | DB 정리와 파일 삭제 목록 저장의 완료 시각 |
| `created_at` | `timestamptz` | 필수 | 파기 작업 등록 시각 |
| `updated_at` | `timestamptz` | 필수 | 실행 상태 갱신 시각 |
| `completed_at` | `timestamptz` | 선택 | 계정과 해당 파일을 최종 파기한 시각 |

- 계정 행 잠금 아래 `PURGING` 전환과 작업 생성을 함께 커밋한다. 복구도 같은 계정 잠금을 사용한다. DB 정리와 파일 삭제 작업 목록, `db_cleanup_completed_at`은 같은 트랜잭션에 저장한다.
- 완료 확인은 `media_deletion_jobs.owner_profile_id → profiles.account_id`로 해당 계정의 모든 프로필을 조회한다. 파일 삭제 확인과 `WITHDRAWN` 전환을 계정 행 잠금 아래 처리한다. 회원 파일 삭제 작업 등록도 같은 잠금을 사용한다.
- 반환한 사용자명은 값을 비우기 전에 `profile_username_reservations`에 저장한다. 예약 저장, 계정 상태 전환, 작업 완료를 함께 커밋한다. 진행 중 처리와 파기 완료 순서는 [계정 파기](../../../plasurf-docs/design/data-lifecycle.md#계정-파기)를 따른다.

### `media_deletion_jobs`

DB 참조를 정리한 뒤에도 객체 저장소의 파일 삭제를 재시도할 수 있도록 대상 버킷과 객체 키를 보관한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `account_purge_job_id` | `uuid` | 선택 | FK → `account_purge_jobs.id`. 계정 파기가 기다리는 파일 작업 |
| `owner_profile_id` | `uuid` | 조건부 | FK → `profiles.id`. 회원 업로드 원본·표시용 파일 삭제에는 필수. 공용 장소 사진·신고 증빙에는 비움 |
| `bucket_code` | `text` | 필수 | 삭제 대상 버킷 코드. `uploads`, `media`, `evidence`만 허용. |
| `object_key` | `text` | 필수 | 삭제할 객체 키 |
| `object_version` | `text` | 선택 | 삭제할 특정 객체 버전 |
| `status` | `text` | 필수 | `QUEUED`, `RUNNING`, `RETRY_WAIT`, `COMPLETED` |
| `attempt_count` | `integer` | 필수 | 작업 시도 횟수. 기본값 `0` |
| `next_attempt_at` | `timestamptz` | 선택 | 다음 재시도 시각 |
| `lease_until` | `timestamptz` | 선택 | 현재 작업자가 맡을 수 있는 시한 |
| `claim_token` | `uuid` | 선택 | 현재 할당을 식별하는 실행 ID |
| `last_error_code` | `text` | 선택 | 마지막 실패 원인 코드 |
| `created_at` | `timestamptz` | 필수 | 삭제 작업 생성 시각 |
| `updated_at` | `timestamptz` | 필수 | 실행 상태 갱신 시각 |
| `completed_at` | `timestamptz` | 선택 | 삭제를 확인한 시각 |

- 계정 파기 외에도 개별 프로필 삭제, 만료된 신고 증빙 삭제, 실패한 신고 복사의 잔여 파일 정리에 쓸 수 있다. 이런 작업은 계정 파기 FK 없이 실행한다.
- 회원 파일은 삭제 작업 등록 시 소유 프로필을 기록한다. 원본 키나 `media` 행을 정리한 뒤에도 이 연결을 유지하고, `(owner_profile_id, status)` 인덱스로 미완료 작업을 찾는다. `account_purge_job_id`가 있으면 그 계정과 소유 프로필의 계정이 일치해야 한다. 소유 연결은 파일 삭제 완료까지 지우지 않는다. 신고 증빙 사본은 원래 사진의 프로필에 귀속시키지 않고 별도 증빙 보관 조건을 적용한다.
- 회원 파일의 삭제 대상 확정·작업 등록에서 계정과 미디어를 모두 잠글 때는 계정 → 미디어 순서를 적용한다. 계정 파기와 마지막 연결 제거가 경합해도 같은 순서를 사용한다.
- 작업 등록 시 원본 업로드는 `uploads`, 회원·공용 장소 표시용 파일은 `media`, 신고 증빙 사본은 `evidence`로 기록한다. 버킷 코드는 환경별 실제 버킷에 매핑한다. [기존 파일 삭제 작업 이관](../../plasurf-docs/design/data-lifecycle.md#기존-파일-삭제-작업-이관)
- 점유가 다시 할당되면 이전 `claim_token`으로 상태를 갱신할 수 없다. [작업 점유와 재시도](../../../plasurf-docs/design/data-lifecycle.md#파일-작업과-재시도)

## 7. 관리자 계정·역할·세션

```mermaid
erDiagram
    admin_accounts ||..o{ admin_role_assignments : "역할을 받은 계정"
    admin_roles ||..o{ admin_role_assignments : "부여된 역할"
    admin_accounts |o..o{ admin_role_assignments : "역할 부여자"
    admin_accounts |o..o{ admin_role_assignments : "역할 해제자"
    admin_accounts ||..o{ admin_account_tokens : "링크 대상 계정"
    admin_accounts |o..o{ admin_account_tokens : "링크 발급 관리자"
    admin_accounts ||..o{ admin_sessions : "관리자 로그인"
    admin_accounts ||..o{ moderation_actions : "조치 수행"
```

### `admin_accounts`

운영 화면에 이메일과 비밀번호로 로그인하는 관리자 계정이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 관리자의 식별자 |
| `email` | `text` | 필수 | 정규화한 이메일. 대소문자를 구분하지 않고 고유 |
| `password_hash` | `text` | 필수 | 관리자 비밀번호 해시 |
| `status` | `text` | 필수 | `INVITED` 또는 `ACTIVE` |
| `created_at` | `timestamptz` | 필수 | 계정 발급 시각 |
| `updated_at` | `timestamptz` | 필수 | 갱신 시각 |
| `activated_at` | `timestamptz` | 선택 | 최초 비밀번호 설정을 마친 시각 |
| `last_invitation_token_id` | `uuid` | 선택 | 최근 초대 발송 시도의 논리 식별자. 링크 만료로 토큰이 정리된 뒤에도 결과를 표시할 수 있음 |
| `invitation_delivery_status` | `text` | 선택 | 최근 초대 메일의 `PENDING`, `ACCEPTED`, `FAILED`, `UNKNOWN` |
| `invitation_delivery_updated_at` | `timestamptz` | 선택 | 최근 발송 상태를 기록한 시각 |

- 초대받은 계정은 비밀번호를 최초 설정할 때 `ACTIVE`가 된다. OWNER 복구에서 주소를 바꿀 때도 이메일 고유 제약을 적용한다. [관리자 인증과 접근 복구](../../../plasurf-docs/design/authentication.md#관리자-인증과-접근-복구)
- 초대 링크를 발급하거나 재발급할 때 최근 시도 ID·`PENDING` 상태·시각을 함께 갱신한다. 발송 결과는 해당 시도 ID가 여전히 최근 시도일 때만 반영한다.

### `admin_roles`

관리자 역할의 안정적인 코드를 등록한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `code` | `text` | 필수 | PK. 최초 `OWNER`, `SUPERADMIN` |
| `name` | `text` | 필수 | 역할의 표시 이름 |
| `created_at` | `timestamptz` | 필수 | 역할 등록 시각 |

- 활성 역할의 권한을 합산한다. 권한 목록과 역할 관리 범위는 [관리자 역할 정책](../../../plasurf-docs/design/../policies/product-policy.md#관리자-계정과-역할)을 따른다.

### `admin_role_assignments`

계정에 어떤 역할을 누가 부여했고 언제 해제했는지 관리한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK. 한 번의 역할 부여 이력 |
| `admin_account_id` | `uuid` | 필수 | FK → `admin_accounts.id`. 역할을 받은 계정 |
| `role_code` | `text` | 필수 | FK → `admin_roles.code` |
| `granted_by_admin_id` | `uuid` | 선택 | FK → `admin_accounts.id`. 초기 시스템 발급에는 비울 수 있음 |
| `granted_at` | `timestamptz` | 필수 | 부여 시각 |
| `revoked_by_admin_id` | `uuid` | 선택 | FK → `admin_accounts.id`. 해제한 관리자 |
| `revoked_at` | `timestamptz` | 선택 | 해제 시각. 비어 있으면 현재 부여 상태 |

- `revoked_at IS NULL`인 행의 `(admin_account_id, role_code)`를 고유하게 둔다. 활성 `OWNER`에 대해서도 역할 코드의 부분 고유 인덱스를 두어 전체에서 최대 하나만 허용한다.
- 최초 OWNER는 초기 설정 절차에서 부여한다. 일반 역할 관리에서는 OWNER 부여·해제를 허용하지 않는다. SUPERADMIN 제거는 역할 해제로 처리하고 계정·감사 이력을 유지한다.
- 해제 시 해제자와 시각을 저장한다. 재부여는 새 이력 행으로 처리한다. 역할 변경으로 초대 권한을 잃으면 해당 관리자의 미사용 초대 링크를 폐기하고, 역할 변경·초대 폐기·감사 이벤트를 함께 커밋한다.
- [관리자 역할 이력 조회](../../../plasurf-docs/design/api/admin.md#관리자-역할-이력-조회)는 대상 `admin_account_id`의 부여·해제 행을 `granted_at DESC, id DESC`로 읽는다. 부여자와 해제자는 해당 관리자 계정의 ID와 이메일로 반환한다.

### `admin_account_tokens`

최초 계정 초대와 활성 관리자 비밀번호 재설정에 쓰는 이메일 일회용 링크를 관리한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `admin_account_id` | `uuid` | 필수 | FK → `admin_accounts.id`. 링크를 받는 계정 |
| `purpose` | `text` | 필수 | `INVITATION` 또는 `PASSWORD_RESET` |
| `token_hash` | `bytea` | 필수 | 일회용 토큰의 고유 해시 |
| `issued_by_admin_id` | `uuid` | 조건부 | FK → `admin_accounts.id`. 일반 초대에는 필수. 초기 owner 시스템 발급과 등록 이메일 비밀번호 재설정에서는 비움 |
| `issued_at` | `timestamptz` | 필수 | 링크 발급 시각 |
| `expires_at` | `timestamptz` | 조건부 | 재설정은 발급부터 30분, 초대는 활성화부터 24시간이 지난 시각. 활성화 전 초대에서는 비움 |
| `activated_at` | `timestamptz` | 조건부 | 초대 메일 접수를 확인하고 해당 링크를 사용할 수 있게 만든 시각. 활성화 전이나 재설정 링크에서는 비움 |
| `consumed_at` | `timestamptz` | 선택 | 비밀번호 설정 또는 재설정에 사용한 시각 |
| `revoked_at` | `timestamptz` | 선택 | 재발급·발급자 권한 상실·접근 복구 등으로 폐기한 시각 |

- 계정마다 미사용·미폐기 재설정 링크와 미사용·미폐기 활성 초대 링크를 각각 최대 하나로 제한한다. 새 초대 시도는 계정 행을 잠근 상태에서 이전 미활성 시도를 폐기하고 최신 시도로 등록한다. 발송 접수를 확인하면 같은 잠금 아래에서 최신 시도인지와 대상 상태·발급 권한·접수 확인 시한을 확인하고, 기존 활성 링크 폐기와 새 링크의 `activated_at`·`expires_at` 기록을 함께 처리한다. 사용 시 목적·만료·소비·폐기 여부와 대상 상태를 확인하고, 초대는 `activated_at`도 확인한다.
- [초대 상태 응답](../../../plasurf-docs/design/api/admin.md#관리자-목록-응답-형식)이 만료 시각을 표시할 수 있도록 `INVITED` 계정의 최신 미사용·미폐기 활성 초대 링크는 만료 후에도 유지한다. 소비·폐기한 링크와 접수 확인 시한이 지나도 활성화되지 않은 링크는 정리 대상이다.
- 초대 최초 발급은 계정·부여 역할·링크 검증정보를 함께 저장한다. 수락 시 발급자의 권한 변경과 직렬화하고 비밀번호 갱신·링크 소비·다른 미사용 초대 링크 폐기·`ACTIVE` 전환을 함께 처리한다. 비밀번호 재설정은 비밀번호 갱신·링크 소비·기존 세션 폐기·감사 이벤트 등록을 함께 커밋한다. [관리자 인증 흐름](../../../plasurf-docs/design/authentication.md#관리자-인증과-접근-복구)

### `admin_sessions`

관리자 웹에 로그인한 세션이다. 회원용 `member_sessions`와 별도 PostgreSQL 테이블로 유지하며, 관리 요청은 전용 세션 쿠키를 사용한다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `id` | `uuid` | 필수 | PK |
| `admin_account_id` | `uuid` | 필수 | FK → `admin_accounts.id` |
| `session_token_hash` | `bytea` | 필수 | 관리자 세션 토큰의 고유 해시 |
| `created_at` | `timestamptz` | 필수 | 로그인 시각 |
| `last_seen_at` | `timestamptz` | 필수 | 로그인 또는 마지막으로 세션 검증을 통과한 요청 시각 |
| `idle_expires_at` | `timestamptz` | 필수 | `last_seen_at`부터 30분이 지난 시각 |
| `expires_at` | `timestamptz` | 필수 | 로그인부터 8시간이 지난 절대 만료 시각 |
| `revoked_at` | `timestamptz` | 선택 | 로그아웃 등으로 폐기한 시각 |

- 세션은 관리자 계정에 귀속된다. 검증·권한 변경·폐기 시점은 [관리자 인증과 접근 복구](../../../plasurf-docs/design/authentication.md#관리자-인증과-접근-복구)를 따른다.

## 8. 감사 이벤트 외부 보관

### `audit_outbox`

보안 감사 이벤트를 외부 보관소로 확실하게 전달하기 위해 잠시 저장하는 전송 테이블이다.

| 컬럼 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `event_id` | `uuid` | 필수 | PK. 같은 이벤트의 재전송을 구분하는 고정 ID |
| `event_type` | `text` | 필수 | 관리자 계정 발급·역할 변경·비밀번호 재설정 및 접근 복구·조치·파기 완료 등 |
| `payload` | `jsonb` | 필수 | 행위자·대상 ID, 변경한 역할 코드, 결과, 요청 ID 등 감사 메타데이터 |
| `occurred_at` | `timestamptz` | 필수 | 이벤트가 실제로 발생한 시각 |
| `attempt_count` | `integer` | 필수 | 전송 시도 횟수. 기본값 `0` |
| `next_attempt_at` | `timestamptz` | 필수 | 시도 가능한 다음 시각 |
| `lease_until` | `timestamptz` | 선택 | 전송 작업의 점유 시한 |
| `claim_token` | `uuid` | 선택 | 현재 전송 실행 식별자 |
| `published_at` | `timestamptz` | 선택 | 외부에 보관한 사실을 확인한 시각 |

- 도메인 변경과 감사 이벤트 등록은 한 트랜잭션에 넣는다. 재전송 시 `event_id`는 유지한다. `published_at`은 외부 저장을 확인한 시각이며 해당 객체의 최초 저장 시각과 구분한다. [전송·재시도와 보관](../../../plasurf-docs/design/data-lifecycle.md#감사-이벤트-전송)
