"""audit_outbox의 감사 이벤트를 audit 버킷으로 보낸다.

근거: plasurf-docs design/data-lifecycle.md "감사 이벤트 전송", infrastructure/operations.md "주기 작업 (worker)"
"""

import json
import time
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

import psycopg
from google.api_core.exceptions import GoogleAPIError, PreconditionFailed
from google.auth.exceptions import GoogleAuthError
from google.cloud import storage
from google.cloud.storage.retry import DEFAULT_RETRY
from requests.exceptions import RequestException

from common import Result, log, required_env, retry_delay

# 한 번 실행할 때 처리할 건수
RUN_LIMIT = 500
CLAIM_SIZE = 50
# 새 전송을 시작할 수 있는 시간. worker.tf의 실행 제한 시간은 이 값에 접속과 마지막 전송 시간을 더한 것보다 길어야 한다.
RUN_SECONDS = 150
# 실행 제한 시간보다 길게 두어 실행 중인 작업을 다른 실행이 가져가지 않게 한다.
LEASE = timedelta(minutes=5)

CLAIM = """
WITH due AS (
    SELECT event_id FROM audit_outbox
    WHERE published_at IS NULL
        AND next_attempt_at <= now()
        AND (lease_until IS NULL OR lease_until <= now())
    ORDER BY next_attempt_at, event_id
    LIMIT %(limit)s
    FOR UPDATE SKIP LOCKED
)
UPDATE audit_outbox AS o
SET claim_token = %(token)s, lease_until = now() + %(lease)s, attempt_count = attempt_count + 1
FROM due
WHERE o.event_id = due.event_id
RETURNING o.event_id, o.event_type, o.payload, o.occurred_at, o.attempt_count
"""

# 다른 실행이 다시 맡았으면 claim_token이 달라 갱신하지 않는다.
COMPLETE = """
UPDATE audit_outbox SET published_at = now(), lease_until = NULL, claim_token = NULL
WHERE event_id = %s AND claim_token = %s
"""

RETRY = """
UPDATE audit_outbox SET next_attempt_at = now() + %s, lease_until = NULL, claim_token = NULL
WHERE event_id = %s AND claim_token = %s
"""


@dataclass(frozen=True)
class Event:
    event_id: uuid.UUID
    event_type: str
    payload: dict
    occurred_at: datetime
    attempt_count: int

    def body(self) -> bytes:
        return json.dumps(
            {
                "eventId": str(self.event_id),
                "eventType": self.event_type,
                "occurredAt": self.occurred_at.astimezone(UTC).isoformat().replace("+00:00", "Z"),
                "payload": self.payload,
            },
            ensure_ascii=False,
        ).encode()


def claim(connection: psycopg.Connection, limit: int) -> tuple[uuid.UUID, list[Event]]:
    token = uuid.uuid4()
    rows = connection.execute(CLAIM, {"limit": limit, "token": token, "lease": LEASE}).fetchall()
    return token, [Event(*row) for row in rows]


def store(bucket: storage.Bucket, event: Event) -> None:
    """처음 한 번만 만든다. 이미 있으면 앞선 실행이 저장한 것이므로 성공으로 본다."""
    try:
        bucket.blob(str(event.event_id)).upload_from_string(
            event.body(),
            content_type="application/json",
            if_generation_match=0,
            timeout=10,
            retry=DEFAULT_RETRY.with_timeout(20),
        )
    except PreconditionFailed:
        pass


def send(connection: psycopg.Connection, bucket: storage.Bucket, run_seconds: float = RUN_SECONDS) -> Result:
    result = Result()
    deadline = time.monotonic() + run_seconds
    remaining = RUN_LIMIT
    while remaining > 0 and time.monotonic() < deadline:
        token, events = claim(connection, min(CLAIM_SIZE, remaining))
        if not events:
            break
        remaining -= len(events)
        for event in events:
            # 남은 이벤트는 점유 시한이 지난 뒤 다음 실행이 맡는다.
            if time.monotonic() >= deadline:
                break
            try:
                store(bucket, event)
            except (GoogleAPIError, GoogleAuthError, RequestException) as e:
                result.failed += 1
                log(
                    "ERROR",
                    "감사 이벤트를 저장하지 못했다",
                    task="audit",
                    eventId=str(event.event_id),
                    attempt=event.attempt_count,
                    error=type(e).__name__,
                )
                connection.execute(RETRY, (retry_delay(event.attempt_count), event.event_id, token))
                continue
            if connection.execute(COMPLETE, (event.event_id, token)).rowcount:
                result.succeeded += 1
            else:
                result.lost += 1
    return result


def run(connection: psycopg.Connection) -> Result:
    return send(connection, storage.Client().bucket(required_env("AUDIT_BUCKET")))
