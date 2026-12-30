"""지표를 Google Telemetry API(OTLP)로 보내 Cloud Monitoring에 쌓는다.

근거: plasurf-docs infrastructure/operations.md "수집 방식", "앱에서 보내는 지표"
"""

import os
from dataclasses import dataclass, field

import google.auth
from google.auth.exceptions import GoogleAuthError
from google.auth.transport.requests import AuthorizedSession
from opentelemetry.exporter.otlp.proto.common.metrics_encoder import encode_metrics
from opentelemetry.sdk.metrics import MeterProvider
from opentelemetry.sdk.metrics.export import InMemoryMetricReader
from opentelemetry.sdk.resources import Resource
from requests.exceptions import RequestException

from common import ConfigError, required_env

URL = "https://telemetry.googleapis.com/v1/metrics"
SCOPE = "https://www.googleapis.com/auth/monitoring.write"


@dataclass(frozen=True)
class Gauge:
    """보내는 순간의 값. worker는 실행마다 끝나 누적값을 이어 갈 수 없으므로 모든 값을 이 형식으로 보낸다."""

    name: str
    value: float
    unit: str = "1"
    # 작업 종류처럼 값의 종류가 정해진 것만 쓴다. ID와 개인정보는 넣지 않는다.
    labels: dict[str, str] = field(default_factory=dict)


def enabled() -> bool:
    return os.environ.get("PLASURF_METRICS_ENABLED") == "true"


def encode(task: str, gauges: list[Gauge]) -> bytes:
    resource = Resource(
        {
            "gcp.project_id": required_env("PLASURF_METRICS_PROJECT_ID"),
            "cloud.region": required_env("PLASURF_METRICS_LOCATION"),
            "cloud.platform": "gcp_cloud_run",
            "service.name": "worker",
            # 실행마다 바꾸면 시계열이 실행 수만큼 늘어난다. 같은 작업은 겹쳐 실행되지 않으므로 작업 이름으로 고정한다.
            "service.instance.id": task,
        }
    )
    reader = InMemoryMetricReader()
    provider = MeterProvider(metric_readers=[reader], resource=resource, shutdown_on_exit=False)
    meter = provider.get_meter("plasurf.worker")
    instruments = {}
    for gauge in gauges:
        if gauge.name not in instruments:
            instruments[gauge.name] = meter.create_gauge(gauge.name, unit=gauge.unit)
        instruments[gauge.name].set(gauge.value, gauge.labels)
    return encode_metrics(reader.get_metrics_data()).SerializeToString()


def connect() -> AuthorizedSession:
    credentials, _ = google.auth.default(scopes=[SCOPE])
    return AuthorizedSession(credentials)


def send(task: str, gauges: list[Gauge]) -> str | None:
    """받아들였으면 None, 아니면 로그에 남길 이유. 응답 본문에는 프로젝트 정보가 있을 수 있어 종류만 돌려준다."""
    try:
        body = encode(task, gauges)
        with connect() as session:
            response = session.post(URL, data=body, headers={"Content-Type": "application/x-protobuf"}, timeout=10, allow_redirects=False)
    except (ConfigError, GoogleAuthError, RequestException) as e:
        return type(e).__name__
    if response.status_code != 200:
        return f"HTTP_{response.status_code}"
    # 일부 값만 거절해도 200이고, 그때만 본문에 내용이 있다. 비었으면 0바이트나 2바이트다.
    return "PARTIALLY_REJECTED" if len(response.content) > 2 else None
