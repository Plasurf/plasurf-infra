"""복구 기한이 지난 계정을 파기한다. 파일은 media 작업이 지우고, 모두 지워진 뒤 탈퇴를 완료한다.

근거: plasurf-docs design/data-lifecycle.md "계정 파기", design/data-model.md account_purge_jobs, infrastructure/operations.md "주기 작업 (worker)"
"""

import time
import uuid
from dataclasses import dataclass
from datetime import timedelta

import psycopg
from psycopg.types.json import Jsonb

from common import LEASE, RUN_SECONDS, Result, log, retry_delay
from expire import ABANDONED, LOCK_TIMEOUT

# 한 번 실행할 때 처리할 계정 수
RUN_LIMIT = 10
# 파일 삭제를 다시 확인할 간격. media 작업의 주기와 같다.
FILE_CHECK_DELAY = timedelta(minutes=10)

# 복구와 같은 계정 행을 잠그고 상태와 기한을 다시 확인한다. 복구 중인 계정은 건너뛴다.
REGISTER = """
WITH due AS (
    SELECT id FROM accounts
    WHERE status = 'WITHDRAWAL_PENDING' AND purge_after <= now()
    ORDER BY purge_after
    LIMIT %s
    FOR NO KEY UPDATE SKIP LOCKED
), purging AS (
    UPDATE accounts a SET status = 'PURGING', updated_at = now()
    FROM due WHERE a.id = due.id
    RETURNING a.id
)
INSERT INTO account_purge_jobs (id, account_id, status, created_at, updated_at)
SELECT uuidv7(), id, 'QUEUED', now(), now() FROM purging
"""

CLAIM = """
WITH due AS (
    SELECT id FROM account_purge_jobs
    WHERE status = 'QUEUED'
        OR (status = 'RETRY_WAIT' AND next_attempt_at <= now())
        OR (status = 'RUNNING' AND lease_until <= now())
    ORDER BY coalesce(next_attempt_at, created_at), id
    LIMIT 1
    FOR UPDATE SKIP LOCKED
)
UPDATE account_purge_jobs AS j
SET status = 'RUNNING', claim_token = %s, lease_until = now() + %s, attempt_count = attempt_count + 1, updated_at = now()
FROM due
WHERE j.id = due.id
RETURNING j.id, j.account_id, j.claim_token, j.attempt_count, j.db_cleanup_completed_at IS NOT NULL
"""

# 다른 실행이 다시 맡았으면 claim_token이 달라 갱신하지 않는다.
CLEANED = "UPDATE account_purge_jobs SET db_cleanup_completed_at = now(), updated_at = now() WHERE id = %s AND claim_token = %s"

COMPLETE = """
UPDATE account_purge_jobs
SET status = 'COMPLETED', completed_at = now(), updated_at = now(), next_attempt_at = NULL, lease_until = NULL, claim_token = NULL,
    last_error_code = NULL
WHERE id = %s AND claim_token = %s
"""

# 실패한 뒤 다시 시도할 때와 파일 삭제를 기다릴 때 함께 쓴다. 기다릴 때는 오류 코드를 비운다.
RETRY = """
UPDATE account_purge_jobs
SET status = 'RETRY_WAIT', next_attempt_at = now() + %s, last_error_code = %s, updated_at = now(), lease_until = NULL, claim_token = NULL
WHERE id = %s AND claim_token = %s
"""

# 계정이 가진 콘텐츠와 관계. 참조하는 쪽을 먼저 지운다. 신고, 조치와 동의 이력은 별도 기한에 따라 expire 작업이 지운다.
DELETE_CONTENT = [
    "DELETE FROM notifications WHERE recipient_profile_id = ANY(%(profiles)s) OR actor_profile_id = ANY(%(profiles)s)",
    "DELETE FROM follow_requests WHERE requester_profile_id = ANY(%(profiles)s) OR target_profile_id = ANY(%(profiles)s)",
    "DELETE FROM follows WHERE follower_profile_id = ANY(%(profiles)s) OR followed_profile_id = ANY(%(profiles)s)",
    "DELETE FROM profile_blocks WHERE blocker_profile_id = ANY(%(profiles)s) OR blocked_profile_id = ANY(%(profiles)s)",
    "DELETE FROM post_photos WHERE post_id IN (SELECT id FROM posts WHERE author_profile_id = ANY(%(profiles)s))",
    "DELETE FROM posts WHERE author_profile_id = ANY(%(profiles)s)",
    "DELETE FROM post_creation_keys WHERE profile_id = ANY(%(profiles)s)",
    "DELETE FROM profile_place_photos WHERE profile_place_id IN (SELECT id FROM profile_places WHERE profile_id = ANY(%(profiles)s))",
    "DELETE FROM profile_places WHERE profile_id = ANY(%(profiles)s)",
    "UPDATE profiles SET photo_media_id = NULL WHERE id = ANY(%(profiles)s) AND photo_media_id IS NOT NULL",
]

# 인증 기록은 대상과 세션 양쪽으로 찾는다. 세션을 참조하므로 세션보다 먼저 지운다. OAuth 요청은 외래 키가 세션과 함께 지운다.
DELETE_CREDENTIALS = [
    """
    DELETE FROM email_verifications
    WHERE (target_type = 'ACCOUNT' AND target_id = %(account)s)
        OR (target_type = 'PROFILE' AND target_id = ANY(%(profiles)s))
        OR session_id IN (SELECT id FROM member_sessions WHERE account_id = %(account)s)
    """,
    "DELETE FROM member_refresh_tokens WHERE session_id IN (SELECT id FROM member_sessions WHERE account_id = %(account)s)",
    "DELETE FROM member_sessions WHERE account_id = %(account)s",
    "DELETE FROM password_credentials WHERE account_id = %(account)s",
    "DELETE FROM oauth_identities WHERE account_id = %(account)s",
]

# 삭제한 게시글과 리뷰의 ID는 제한 기록에서 찾는다. 프로필의 제한은 프로필을 DELETED로 바꾼 뒤에만 끝낼 수 있다.
END_RESTRICTIONS = """
SELECT end_deleted_target_restriction(target_type, target_id) FROM moderation_actions
WHERE subject_profile_id = ANY(%s) AND (target_type = 'PROFILE') = %s AND action_type = 'RESTRICT_VISIBILITY' AND ended_at IS NULL
"""

# 표시용 이미지와 처리가 끝나지 않은 이미지의 삭제를 등록한다. 처리기는 이 행을 잠그고 상태를 확인하므로 뒤늦게 이미지를 확정하지 못한다.
DELETE_FILES = f"""
WITH gone AS (
    UPDATE media m
    SET status = CASE m.status WHEN 'READY' THEN 'DELETING' ELSE 'FAILED' END,
        error_code = CASE m.status WHEN 'READY' THEN NULL ELSE 'PROCESSING_FAILED' END,
        source_storage_key = NULL, updated_at = now()
    WHERE m.owner_profile_id = ANY(%(profiles)s) AND (m.status = 'READY' OR {ABANDONED})
    RETURNING m.owner_profile_id, m.storage_key, old.source_storage_key
)
INSERT INTO media_deletion_jobs (id, account_purge_job_id, owner_profile_id, bucket_code, object_key, status, created_at, updated_at)
SELECT uuidv7(), %(job)s, gone.owner_profile_id, f.bucket, f.key, 'QUEUED', now(), now()
FROM gone, LATERAL (VALUES ('uploads', gone.source_storage_key), ('media', gone.storage_key)) AS f(bucket, key)
WHERE f.key IS NOT NULL
"""

# 파기 전에 시작한 삭제 작업과 이미 삭제한 프로필의 파일도 센다. 한 문장으로 세어 그 사이 처리가 끝난 이미지를 놓치지 않는다.
COUNT_FILES = """
SELECT (SELECT count(*) FROM media WHERE owner_profile_id = ANY(%(profiles)s) AND status IN ('PENDING', 'READY'))
    + (SELECT count(*) FROM media_deletion_jobs WHERE owner_profile_id = ANY(%(profiles)s) AND status <> 'COMPLETED')
"""

# 값을 비우기 전에 사용자명의 재사용 제한을 남긴다. 만료된 예약이 아직 있으면 덮어쓴다.
RESERVE_USERNAMES = """
INSERT INTO profile_username_reservations (username, reserved_until)
SELECT username, now() + interval '30 days' FROM profiles WHERE id = ANY(%s) AND username IS NOT NULL ORDER BY username
ON CONFLICT (username) DO UPDATE SET reserved_until = EXCLUDED.reserved_until
"""

# 이미 삭제된 프로필의 삭제 시각은 바꾸지 않는다.
DELETE_PROFILES = """
UPDATE profiles
SET status = 'DELETED', is_default = false, username = NULL, nickname = NULL, bio = NULL, photo_media_id = NULL, visibility = NULL,
    deleted_at = now(), updated_at = now()
WHERE id = ANY(%s) AND status = 'ACTIVE'
"""

WITHDRAW = """
UPDATE accounts SET status = 'WITHDRAWN', email = NULL, email_verified_at = NULL, withdrawn_at = now(), updated_at = now() WHERE id = %s
"""

RECORD_AUDIT = """
INSERT INTO audit_outbox (event_id, event_type, payload, occurred_at, next_attempt_at) VALUES (uuidv7(), 'ACCOUNT_PURGED', %s, now(), now())
"""


class LostClaim(Exception):
    """점유 시한이 지나 다른 실행이 맡았다. 트랜잭션을 되돌린다."""


class UnexpectedStatus(Exception):
    """파기 작업이 있는데 계정이 PURGING이 아니다."""


@dataclass(frozen=True)
class Job:
    id: uuid.UUID
    account_id: uuid.UUID
    claim_token: uuid.UUID
    attempt_count: int
    cleaned: bool


def lock(connection: psycopg.Connection, job: Job) -> list[uuid.UUID]:
    """계정과 모든 프로필을 잠근다. 회원 API와 같이 계정, 프로필, 이미지 순서로 잠근다.

    회원 요청과 서로 기다리게 되면 LOCK_TIMEOUT이 먼저 끝나 이 작업이 물러난다.
    """
    row = connection.execute("SELECT status FROM accounts WHERE id = %s FOR UPDATE", (job.account_id,)).fetchone()
    if row is None or row[0] != "PURGING":
        raise UnexpectedStatus
    rows = connection.execute("SELECT id FROM profiles WHERE account_id = %s ORDER BY id FOR UPDATE", (job.account_id,))
    return [row[0] for row in rows]


def keep_claim(connection: psycopg.Connection, statement: str, job: Job) -> None:
    if not connection.execute(statement, (job.id, job.claim_token)).rowcount:
        raise LostClaim


def clean(connection: psycopg.Connection, job: Job) -> None:
    """DB 정리, 파일 삭제 등록과 완료 기록을 함께 커밋한다."""
    with connection.transaction():
        profiles = lock(connection, job)
        parameters = {"account": job.account_id, "profiles": profiles, "job": job.id}
        for statement in DELETE_CONTENT + DELETE_CREDENTIALS:
            connection.execute(statement, parameters)
        connection.execute(END_RESTRICTIONS, (profiles, False))
        connection.execute(DELETE_FILES, parameters)
        keep_claim(connection, CLEANED, job)


def finish(connection: psycopg.Connection, job: Job) -> int:
    """남은 파일이 없으면 탈퇴를 완료한다. 남은 파일 수를 돌려준다."""
    with connection.transaction():
        profiles = lock(connection, job)
        parameters = {"profiles": profiles, "job": job.id}
        # DB를 정리할 때 처리 중이던 이미지를 마저 등록한다.
        connection.execute(DELETE_FILES, parameters)
        if files := connection.execute(COUNT_FILES, parameters).fetchone()[0]:
            return files
        connection.execute(RESERVE_USERNAMES, (profiles,))
        connection.execute(DELETE_PROFILES, (profiles,))
        connection.execute(END_RESTRICTIONS, (profiles, True))
        connection.execute(WITHDRAW, (job.account_id,))
        event = {
            "schemaVersion": 1,
            "source": "worker",
            "actor": {"type": "SYSTEM", "id": None},
            "target": {"type": "ACCOUNT", "id": str(job.account_id)},
            "result": "SUCCEEDED",
            "requestId": None,
            "details": {"purgeJobId": str(job.id)},
        }
        connection.execute(RECORD_AUDIT, (Jsonb(event),))
        keep_claim(connection, COMPLETE, job)
        return 0


def purge(connection: psycopg.Connection, run_seconds: float = RUN_SECONDS) -> Result:
    result = Result()
    deadline = time.monotonic() + run_seconds
    for _ in range(RUN_LIMIT):
        if time.monotonic() >= deadline:
            result.limited = True
            break
        row = connection.execute(CLAIM, (uuid.uuid4(), LEASE)).fetchone()
        if row is None:
            break
        job = Job(*row)
        try:
            if not job.cleaned:
                clean(connection, job)
            files = finish(connection, job)
        except LostClaim:
            result.lost += 1
        except (psycopg.Error, UnexpectedStatus) as e:
            if connection.closed:
                raise
            # 오류 문구에는 행의 값이 있을 수 있어 종류만 남긴다.
            error = type(e).__name__
            result.failed += 1
            log("ERROR", "계정을 파기하지 못했다", task="purge", jobId=str(job.id), attempt=job.attempt_count, error=error)
            connection.execute(RETRY, (retry_delay(job.attempt_count), error, job.id, job.claim_token))
        else:
            if files:
                log("INFO", "파일 삭제를 기다린다", task="purge", jobId=str(job.id), attempt=job.attempt_count, files=files)
                connection.execute(RETRY, (FILE_CHECK_DELAY, None, job.id, job.claim_token))
            else:
                result.succeeded += 1
    else:
        result.limited = True
    return result


def run(connection: psycopg.Connection) -> Result:
    connection.execute(LOCK_TIMEOUT)
    registered = connection.execute(REGISTER, (RUN_LIMIT,)).rowcount
    if registered:
        log("INFO", "계정 파기를 등록했다", task="purge", registered=registered)
    return purge(connection)
