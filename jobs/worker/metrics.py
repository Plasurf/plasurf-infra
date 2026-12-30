"""밀린 작업과 오래 처리되지 않은 이미지를 세어 지표로 보낸다.

근거: plasurf-docs infrastructure/operations.md "앱에서 보내는 지표"
"""

import psycopg

import telemetry
from common import ConfigError, Result, log
from telemetry import Gauge

# 업로드를 마쳤는지는 DB에 없어, 주소만 받고 올리지 않은 이미지도 함께 센다.
# 업로드 주소가 만료되기 직전에 올린 이미지도 5분(전체 처리 시한) 안에 끝나야 한다. 이보다 오래된 것만 센다.
STUCK = "status = 'PENDING' AND upload_expires_at <= now() - interval '5 minutes'"

COUNT = f"""
SELECT
    (SELECT count(*) FROM audit_outbox WHERE published_at IS NULL),
    (SELECT coalesce(extract(epoch FROM now() - min(occurred_at)), 0) FROM audit_outbox WHERE published_at IS NULL),
    (SELECT count(*) FROM media_deletion_jobs WHERE status = 'RETRY_WAIT'),
    (SELECT count(*) FROM account_purge_jobs WHERE status = 'RETRY_WAIT'),
    (SELECT count(*) FROM media WHERE {STUCK}),
    (SELECT count(*) FROM place_photo_uploads WHERE {STUCK})
"""


def collect(connection: psycopg.Connection) -> list[Gauge]:
    """밀린 것이 없어도 0을 보낸다. 값이 끊기면 집계가 멈춘 것이다."""
    unpublished, oldest, deletions, purges, images, place_photos = connection.execute(COUNT).fetchone()
    return [
        Gauge("plasurf.audit_outbox.unpublished", unpublished),
        # 시계 차이로 음수가 되지 않게 한다.
        Gauge("plasurf.audit_outbox.oldest_age", max(0.0, float(oldest)), "s"),
        Gauge("plasurf.media_deletion_jobs.retry_wait", deletions),
        Gauge("plasurf.account_purge_jobs.retry_wait", purges),
        Gauge("plasurf.media.stuck_pending", images, labels={"kind": "MEMBER"}),
        Gauge("plasurf.media.stuck_pending", place_photos, labels={"kind": "PLACE"}),
    ]


def run(connection: psycopg.Connection) -> Result:
    if not telemetry.enabled():
        raise ConfigError("환경 변수 PLASURF_METRICS_ENABLED가 true여야 한다")
    gauges = collect(connection)
    if problem := telemetry.send("metrics", gauges):
        log("ERROR", "지표를 보내지 못했다", task="metrics", reason=problem)
        return Result(failed=1)
    return Result(succeeded=len(gauges))
