"""보관 기한이 지난 데이터를 지우고, 쓰지 않는 파일의 삭제 작업을 등록한다. 파일은 media 작업이 지운다.

근거: plasurf-docs infrastructure/operations.md "만료 데이터 정리", design/data-lifecycle.md
"""

import os
import re
import time
from collections.abc import Callable, Iterator
from datetime import UTC, datetime, timedelta

import psycopg
from google.cloud import storage
from google.cloud.storage.retry import DEFAULT_RETRY

from common import RUN_SECONDS, STORAGE_ERRORS, Result, log

# 트랜잭션 하나에서 처리할 건수
BATCH = 1000
# DB의 교착 검사(1초)보다 먼저 포기해, 회원 요청이 이 작업 때문에 취소되지 않게 한다.
LOCK_TIMEOUT = "SET lock_timeout = '500ms'"
# 접수 중인 신고의 사본을 지우지 않도록 두는 시간
EVIDENCE_GRACE = timedelta(hours=1)
# 회원 API가 만드는 사본의 키. 다른 형식의 파일은 지우지 않는다.
EVIDENCE_KEY = re.compile(r"reports/[0-9a-f-]{36}/[0-9a-f-]{36}\.webp")

# 발송 한도를 세는 10분이 지났고 더 쓸 수 없는 인증 기록. 가입 인증의 확인 결과는 코드가 만료돼도 가입 세션이 끝날 때까지 쓴다.
VERIFICATION_ENDED = """(
    v.send_deadline_at <= now() - interval '10 minutes'
    AND (v.accepted_at IS NULL OR v.accepted_at <= now() - interval '10 minutes')
    AND (v.expires_at IS NULL OR v.expires_at <= now())
    AND NOT EXISTS (
        SELECT 1 FROM signup_sessions s
        WHERE v.purpose = 'SIGNUP' AND s.id = v.target_id AND s.expires_at > now())
)"""

# 동의 이력은 계정 파기를 마친 뒤 90일 동안 남긴다. 철회했거나 새 버전으로 바뀐 이력도 같다.
CONSENT_ENDED = "EXISTS (SELECT 1 FROM accounts a WHERE a.id = t.account_id AND a.withdrawn_at <= now() - interval '90 days')"

# 조건만으로 지울 수 있는 표. LEAST는 빈 값을 빼고 가장 이른 시각을 고른다.
EXPIRED_ROWS = {
    "email_verifications": ("email_verifications v", VERIFICATION_ENDED, "v.send_deadline_at"),
    "signup_sessions": ("signup_sessions t", "t.expires_at <= now()", "t.expires_at"),
    "member_oauth_requests": ("member_oauth_requests t", "t.expires_at <= now()", "t.expires_at, t.id"),
    "login_throttles": ("login_throttles t", "t.expires_at <= now()", "t.expires_at"),
    "password_reset_requests": ("password_reset_requests t", "t.expires_at <= now()", "t.expires_at"),
    "admin_sessions": (
        "admin_sessions t",
        "LEAST(t.idle_expires_at, t.expires_at, t.revoked_at) <= now() - interval '7 days'",
        "t.expires_at",
    ),
    # 활성화한 초대 링크는 만료 뒤에도 관리자 화면에 표시하므로 남긴다. 활성화하지 못한 초대는 1분 뒤 실패로 본다.
    "admin_account_tokens": (
        "admin_account_tokens t",
        "(t.consumed_at IS NOT NULL OR t.revoked_at IS NOT NULL"
        " OR (t.purpose = 'PASSWORD_RESET' AND t.expires_at <= now())"
        " OR (t.purpose = 'INVITATION' AND t.activated_at IS NULL AND t.issued_at <= now() - interval '1 minute'))",
        "t.issued_at",
    ),
    "profile_username_reservations": ("profile_username_reservations t", "t.reserved_until <= now()", "t.reserved_until"),
    "post_creation_keys": ("post_creation_keys t", "t.expires_at <= now()", "t.expires_at"),
    "account_consents": ("account_consents t", CONSENT_ENDED, "t.accepted_at"),
    "account_location_consents": ("account_location_consents t", CONSENT_ENDED, "t.accepted_at"),
    "audit_outbox": ("audit_outbox t", "t.published_at <= now() - interval '30 days'", "t.published_at"),
}

FIND_MEMBER_SESSIONS = f"""
SELECT t.id FROM member_sessions t
WHERE LEAST(t.idle_expires_at, t.absolute_expires_at, t.revoked_at) <= now() - interval '7 days'
    AND NOT EXISTS (SELECT 1 FROM email_verifications v WHERE v.session_id = t.id AND NOT {VERIFICATION_ENDED})
ORDER BY t.absolute_expires_at
LIMIT %s
"""

# 끝난 제한과 그 해제 기록은 함께 지운다. 하나라도 기한이 남았으면 둘 다 남긴다.
FIND_ACTIONS = """
SELECT a.id FROM moderation_actions a
WHERE a.action_type = 'RESTRICT_VISIBILITY' AND a.ended_at IS NOT NULL AND a.retain_until <= now()
    AND NOT EXISTS (
        SELECT 1 FROM moderation_actions r
        WHERE r.reverses_action_id = a.id AND (r.retain_until IS NULL OR r.retain_until > now()))
ORDER BY a.retain_until
LIMIT %s
"""

# 연결된 조치 가운데 적용 중이거나 기한이 남은 것이 있으면 신고를 남긴다.
REPORT_ENDED = """r.retain_until <= now() AND NOT EXISTS (
    SELECT 1 FROM moderation_action_reports l JOIN moderation_actions a ON a.id = l.action_id
    WHERE l.report_id = r.id AND (a.retain_until IS NULL OR a.retain_until > now()))"""
SNAPSHOT_UNUSED = "NOT EXISTS (SELECT 1 FROM reports r WHERE r.snapshot_id = s.id)"

# owner_profile_id는 회원 파일에만 있다.
QUEUE_DELETION = """
INSERT INTO media_deletion_jobs (id, owner_profile_id, bucket_code, object_key, object_version, status, created_at, updated_at)
"""

NOT_ATTACHED = """NOT EXISTS (SELECT 1 FROM profiles x WHERE x.photo_media_id = m.id)
    AND NOT EXISTS (SELECT 1 FROM profile_place_photos x WHERE x.media_id = m.id)
    AND NOT EXISTS (SELECT 1 FROM post_photos x WHERE x.media_id = m.id)"""

# 연결할 수 있는 기한이 지난 이미지
UNATTACHED = "m.status = 'READY' AND m.unattached_expires_at <= now()"
# 업로드하지 않았거나 처리가 끝나지 않은 이미지. 마감 직전에 시작한 업로드와 처리 시한 5분을 기다린다.
ABANDONED = "m.status = 'PENDING' AND m.upload_expires_at <= now() - interval '1 hour'"

Step = Callable[[psycopg.Connection], int]


def delete_rows(table: str, condition: str, order: str) -> Step:
    """조건을 바깥에도 두어, 잠금을 기다리는 사이 기한이 늘어난 행은 지우지 않는다."""
    alias = table.split()[1]
    statement = f"""
        DELETE FROM {table}
        WHERE {alias}.ctid = ANY(ARRAY(SELECT {alias}.ctid FROM {table} WHERE {condition} ORDER BY {order} LIMIT {BATCH}))
            AND {condition}
    """
    return lambda connection: connection.execute(statement).rowcount


def ids(connection: psycopg.Connection, query: str, *parameters) -> list:
    return [row[0] for row in connection.execute(query, parameters)]


def delete_member_sessions(connection: psycopg.Connection) -> int:
    """세션을 참조하는 인증 기록과 갱신 토큰을 먼저 지운다. OAuth 요청은 외래 키가 함께 지운다."""
    with connection.transaction():
        sessions = ids(connection, FIND_MEMBER_SESSIONS, BATCH)
        connection.execute("DELETE FROM email_verifications WHERE session_id = ANY(%s)", (sessions,))
        connection.execute("DELETE FROM member_refresh_tokens WHERE session_id = ANY(%s)", (sessions,))
        return connection.execute("DELETE FROM member_sessions WHERE id = ANY(%s)", (sessions,)).rowcount


def delete_moderation_actions(connection: psycopg.Connection) -> int:
    with connection.transaction():
        actions = ids(connection, FIND_ACTIONS, BATCH)
        both = ids(connection, "SELECT id FROM moderation_actions WHERE id = ANY(%s) OR reverses_action_id = ANY(%s)", actions, actions)
        connection.execute("DELETE FROM moderation_action_reports WHERE action_id = ANY(%s)", (both,))
        connection.execute("DELETE FROM moderation_actions WHERE id = ANY(%s)", (both,))
        return len(actions)


def delete_reports(connection: psycopg.Connection) -> int:
    """새 조치에 연결하는 중인 신고는 잠겨 있어 건너뛴다. 잠근 뒤 새 문장으로 연결을 다시 확인한다."""
    with connection.transaction():
        locked = ids(
            connection, f"SELECT r.id FROM reports r WHERE {REPORT_ENDED} ORDER BY r.retain_until LIMIT %s FOR UPDATE OF r SKIP LOCKED", BATCH
        )
        ended = ids(connection, f"SELECT r.id FROM reports r WHERE r.id = ANY(%s) AND {REPORT_ENDED}", locked)
        connection.execute("DELETE FROM moderation_action_reports WHERE report_id = ANY(%s)", (ended,))
        return connection.execute("DELETE FROM reports WHERE id = ANY(%s)", (ended,)).rowcount


def delete_snapshots(connection: psycopg.Connection) -> int:
    """어떤 신고도 참조하지 않는 스냅샷을 지우면서 증빙 사진의 삭제를 등록한다."""
    with connection.transaction():
        locked = ids(
            connection, f"SELECT s.id FROM report_snapshots s WHERE {SNAPSHOT_UNUSED} ORDER BY s.created_at LIMIT %s FOR UPDATE OF s SKIP LOCKED", BATCH
        )
        return connection.execute(
            f"""
            WITH deleted AS (DELETE FROM report_snapshots s WHERE s.id = ANY(%s) AND {SNAPSHOT_UNUSED} RETURNING s.payload),
            queued AS (
                {QUEUE_DELETION}
                SELECT uuidv7(), NULL, 'evidence', photo ->> 'objectKey', photo ->> 'objectVersion', 'QUEUED', now(), now()
                FROM deleted, jsonb_array_elements(deleted.payload -> 'photos') AS photo
            )
            SELECT count(*) FROM deleted
            """,
            (locked,),
        ).fetchone()[0]


def lock_media(connection: psycopg.Connection, condition: str) -> list:
    """프로필 삭제와 같은 순서가 되도록 프로필을 함께 잡는다. 이미 잠긴 것은 건너뛴다."""
    return ids(
        connection,
        f"""
        SELECT m.id FROM media m JOIN profiles p ON p.id = m.owner_profile_id
        WHERE {condition} ORDER BY m.created_at LIMIT %s
        FOR KEY SHARE OF p SKIP LOCKED FOR NO KEY UPDATE OF m SKIP LOCKED
        """,
        BATCH,
    )


def expire_unattached_media(connection: psycopg.Connection) -> int:
    condition = f"{UNATTACHED} AND {NOT_ATTACHED}"
    with connection.transaction():
        locked = lock_media(connection, condition)
        return connection.execute(
            f"""
            WITH expired AS (
                UPDATE media m SET status = 'DELETING', updated_at = now()
                WHERE m.id = ANY(%s) AND {condition} RETURNING m.owner_profile_id, m.storage_key
            )
            {QUEUE_DELETION}
            SELECT uuidv7(), owner_profile_id, 'media', storage_key, NULL, 'QUEUED', now(), now() FROM expired
            """,
            (locked,),
        ).rowcount


def fail_abandoned_media(connection: psycopg.Connection) -> int:
    """이미지 처리기가 시한이 지난 이미지를 끝낼 때와 같게 기록한다. 앞선 시도가 파일을 남겼을 수 있어 두 파일을 모두 등록한다."""
    with connection.transaction():
        locked = lock_media(connection, ABANDONED)
        connection.execute(
            f"""
            {QUEUE_DELETION}
            SELECT uuidv7(), m.owner_profile_id, f.bucket, f.key, NULL, 'QUEUED', now(), now()
            FROM media m, LATERAL (VALUES ('uploads', m.source_storage_key), ('media', m.storage_key)) AS f(bucket, key)
            WHERE m.id = ANY(%s) AND f.key IS NOT NULL
            """,
            (locked,),
        )
        return connection.execute(
            "UPDATE media SET status = 'FAILED', error_code = 'PROCESSING_FAILED', source_storage_key = NULL, updated_at = now() WHERE id = ANY(%s)",
            (locked,),
        ).rowcount


def expire_place_photos(connection: psycopg.Connection) -> int:
    """장소에 연결하지 않은 사진. 연결할 때 표시용 키를 옮기므로 이 표에 남은 키는 다른 곳에서 쓰지 않는다."""
    with connection.transaction():
        locked = ids(
            connection,
            f"SELECT m.id FROM place_photo_uploads m WHERE {UNATTACHED} OR {ABANDONED} ORDER BY m.created_at LIMIT %s FOR NO KEY UPDATE SKIP LOCKED",
            BATCH,
        )
        connection.execute(
            f"""
            {QUEUE_DELETION}
            SELECT uuidv7(), NULL, f.bucket, f.key, NULL, 'QUEUED', now(), now()
            FROM place_photo_uploads m, LATERAL (VALUES ('uploads', m.source_storage_key), ('media', m.display_storage_key)) AS f(bucket, key)
            WHERE m.id = ANY(%s) AND f.key IS NOT NULL
            """,
            (locked,),
        )
        return connection.execute(
            """
            UPDATE place_photo_uploads
            SET status = CASE status WHEN 'READY' THEN 'DELETING' ELSE 'FAILED' END,
                error_code = CASE status WHEN 'READY' THEN NULL ELSE 'PROCESSING_FAILED' END,
                source_storage_key = NULL, display_storage_key = NULL
            WHERE id = ANY(%s)
            """,
            (locked,),
        ).rowcount


def unlinked_evidence(bucket_name: str) -> Step:
    """어떤 스냅샷에도 연결되지 않은 증빙 사본의 삭제를 등록한다. 호출할 때마다 파일 목록의 다음 쪽을 본다."""
    pages: Iterator | None = None

    def step(connection: psycopg.Connection) -> int:
        nonlocal pages
        if pages is None:
            blobs = storage.Client().list_blobs(
                bucket_name, prefix="reports/", page_size=BATCH, timeout=10, retry=DEFAULT_RETRY.with_timeout(20)
            )
            pages = blobs.pages
        page = next(pages, None)
        if page is None:
            return 0
        limit = datetime.now(UTC) - EVIDENCE_GRACE
        old = [(blob.name, str(blob.generation)) for blob in page if blob.time_created < limit and EVIDENCE_KEY.fullmatch(blob.name)]
        queued = connection.execute(
            f"""
            {QUEUE_DELETION}
            SELECT uuidv7(), NULL, 'evidence', f.key, f.version, 'QUEUED', now(), now()
            FROM unnest(%s::text[], %s::text[]) AS f(key, version)
            WHERE NOT EXISTS (
                    SELECT 1 FROM report_snapshots s, jsonb_array_elements(s.payload -> 'photos') AS photo
                    WHERE photo ->> 'objectKey' = f.key)
                AND NOT EXISTS (
                    SELECT 1 FROM media_deletion_jobs j
                    WHERE j.object_key = f.key AND j.bucket_code = 'evidence' AND j.status <> 'COMPLETED')
            """,
            ([key for key, _ in old], [version for _, version in old]),
        ).rowcount
        if queued:
            log("WARNING", "신고에 연결되지 않은 증빙 사본의 삭제를 등록했다", task="expire", queued=queued)
        # 등록할 것이 없는 쪽이라도 다음 쪽을 계속 본다.
        return BATCH

    return step


def steps() -> dict[str, Step]:
    """참조하는 쪽을 먼저 지우는 순서다."""
    result: dict[str, Step] = {
        "member_sessions": delete_member_sessions,
        **{name: delete_rows(*row) for name, row in EXPIRED_ROWS.items()},
        "moderation_actions": delete_moderation_actions,
        "reports": delete_reports,
        "report_snapshots": delete_snapshots,
        "unattached_media": expire_unattached_media,
        "abandoned_media": fail_abandoned_media,
        "place_photo_uploads": expire_place_photos,
    }
    if evidence := os.environ.get("EVIDENCE_BUCKET"):
        result["unlinked_evidence"] = unlinked_evidence(evidence)
    return result


def clean(connection: psycopg.Connection, todo: dict[str, Step], run_seconds: float = RUN_SECONDS) -> Result:
    """모든 대상을 한 묶음씩 번갈아 처리해, 많이 쌓인 대상 하나가 시간을 다 쓰지 않게 한다."""
    result = Result()
    deadline = time.monotonic() + run_seconds
    counts: dict[str, int] = {}
    remaining = dict(todo)
    while remaining:
        for name, step in list(remaining.items()):
            if time.monotonic() >= deadline:
                log("WARNING", "시간이 다 되어 남은 대상은 다음 실행이 처리한다", task="expire", remaining=list(remaining))
                log("INFO", "정리한 건수", task="expire", counts=counts)
                result.limited = True
                return result
            try:
                count = step(connection)
            except (psycopg.Error, *STORAGE_ERRORS) as e:
                if connection.closed:
                    raise
                # 한 대상이 실패해도 나머지는 정리한다. 오류 문구에는 행의 값이 있을 수 있어 종류만 남긴다.
                log("ERROR", "만료 데이터를 정리하지 못했다", task="expire", target=name, error=type(e).__name__)
                result.failed += 1
                del remaining[name]
                continue
            if name != "unlinked_evidence":
                counts[name] = counts.get(name, 0) + count
                result.succeeded += count
            if count < BATCH:
                del remaining[name]
    log("INFO", "정리한 건수", task="expire", counts=counts)
    return result


def run(connection: psycopg.Connection) -> Result:
    connection.execute(LOCK_TIMEOUT)
    return clean(connection, steps())
