"""media_deletion_jobs에 등록된 파일을 버킷에서 지운다.

근거: plasurf-docs design/data-lifecycle.md "파일 작업과 재시도", infrastructure/operations.md "주기 작업 (worker)"
"""

import os
import time
import uuid
from dataclasses import dataclass

import psycopg
from google.api_core.exceptions import NotFound
from google.cloud import storage
from google.cloud.storage.retry import DEFAULT_RETRY

from common import CLAIM_SIZE, LEASE, RUN_SECONDS, STORAGE_ERRORS, ConfigError, Result, log, required_env, retry_delay

# 한 번 실행할 때 처리할 건수
RUN_LIMIT = 200

# 버킷이 비어 있거나 이 실행에 연결되지 않은 작업은 가져가지 않는다.
CLAIM = """
WITH due AS (
    SELECT id FROM media_deletion_jobs
    WHERE bucket_code = ANY(%(buckets)s)
        AND (status = 'QUEUED'
            OR (status = 'RETRY_WAIT' AND next_attempt_at <= now())
            OR (status = 'RUNNING' AND lease_until <= now()))
    ORDER BY coalesce(next_attempt_at, created_at), id
    LIMIT %(limit)s
    FOR UPDATE SKIP LOCKED
)
UPDATE media_deletion_jobs AS j
SET status = 'RUNNING', claim_token = %(token)s, lease_until = now() + %(lease)s,
    attempt_count = attempt_count + 1, updated_at = now()
FROM due
WHERE j.id = due.id
RETURNING j.id, j.bucket_code, j.object_key, j.object_version, j.attempt_count
"""

# 다른 실행이 다시 맡았으면 claim_token이 달라 갱신하지 않는다.
COMPLETE = """
UPDATE media_deletion_jobs
SET status = 'COMPLETED', completed_at = now(), updated_at = now(), next_attempt_at = NULL, lease_until = NULL, claim_token = NULL
WHERE id = %s AND claim_token = %s
"""

RETRY = """
UPDATE media_deletion_jobs
SET status = 'RETRY_WAIT', next_attempt_at = now() + %s, last_error_code = %s, updated_at = now(), lease_until = NULL, claim_token = NULL
WHERE id = %s AND claim_token = %s
"""

COUNT_HELD = """
SELECT count(*) FROM media_deletion_jobs
WHERE status <> 'COMPLETED' AND (bucket_code IS NULL OR bucket_code <> ALL(%s))
"""


@dataclass(frozen=True)
class Job:
    id: uuid.UUID
    bucket_code: str
    object_key: str
    object_version: str | None
    attempt_count: int


def connect_buckets(client: storage.Client) -> dict[str, storage.Bucket]:
    """버킷 코드와 실제 버킷. 버킷이 없어도 삭제 응답은 파일이 없을 때와 같은 404일 수 있어 먼저 확인한다."""
    names = {"uploads": required_env("UPLOADS_BUCKET"), "media": required_env("MEDIA_BUCKET")}
    if evidence := os.environ.get("EVIDENCE_BUCKET"):
        names["evidence"] = evidence
    for code, name in names.items():
        try:
            next(iter(client.list_blobs(name, max_results=1, timeout=10, retry=DEFAULT_RETRY.with_timeout(20))), None)
        except STORAGE_ERRORS as e:
            raise ConfigError(f"{code} 버킷을 확인하지 못했다({type(e).__name__})") from e
    return {code: client.bucket(name) for code, name in names.items()}


def claim(connection: psycopg.Connection, buckets: list[str], limit: int) -> tuple[uuid.UUID, list[Job]]:
    token = uuid.uuid4()
    rows = connection.execute(CLAIM, {"buckets": buckets, "limit": limit, "token": token, "lease": LEASE}).fetchall()
    return token, [Job(*row) for row in rows]


def delete(bucket: storage.Bucket, job: Job) -> None:
    """버전이 있으면 그 버전만 지운다. 이미 없으면 성공으로 본다."""
    generation = None if job.object_version is None else int(job.object_version)
    try:
        bucket.delete_blob(job.object_key, generation=generation, timeout=10, retry=DEFAULT_RETRY.with_timeout(20))
    except NotFound:
        pass


def remove(connection: psycopg.Connection, buckets: dict[str, storage.Bucket], run_seconds: float = RUN_SECONDS) -> Result:
    result = Result()
    deadline = time.monotonic() + run_seconds
    remaining = RUN_LIMIT
    while remaining > 0 and time.monotonic() < deadline:
        token, jobs = claim(connection, list(buckets), min(CLAIM_SIZE, remaining))
        if not jobs:
            break
        remaining -= len(jobs)
        for job in jobs:
            # 남은 작업은 점유 시한이 지난 뒤 다음 실행이 맡는다.
            if time.monotonic() >= deadline:
                break
            try:
                delete(buckets[job.bucket_code], job)
            # ValueError는 버전이 숫자가 아닐 때 난다.
            except (*STORAGE_ERRORS, ValueError) as e:
                error = type(e).__name__
                result.failed += 1
                log("ERROR", "파일을 지우지 못했다", task="media", jobId=str(job.id), bucket=job.bucket_code, attempt=job.attempt_count, error=error)
                connection.execute(RETRY, (retry_delay(job.attempt_count), error, job.id, token))
                continue
            if connection.execute(COMPLETE, (job.id, token)).rowcount:
                result.succeeded += 1
            else:
                result.lost += 1
    else:
        result.limited = True
    return result


def run(connection: psycopg.Connection) -> Result:
    buckets = connect_buckets(storage.Client())
    result = remove(connection, buckets)
    held = connection.execute(COUNT_HELD, (list(buckets),)).fetchone()[0]
    if held:
        log("WARNING", "버킷이 비어 있거나 연결되지 않아 처리하지 않은 작업이 있다", task="media", held=held)
    return result
