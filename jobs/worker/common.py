"""작업들이 함께 쓰는 설정, 로그, DB 접속과 재시도 간격."""

import json
import os
import time
from dataclasses import dataclass
from datetime import timedelta

import psycopg
from google.api_core.exceptions import GoogleAPIError
from google.auth.exceptions import GoogleAuthError
from requests.exceptions import RequestException

CONNECT_ATTEMPTS = 5
# 한 번에 맡을 건수
CLAIM_SIZE = 50
# 새 건을 시작할 수 있는 시간. worker.tf의 실행 제한 시간은 이 값에 접속과 마지막 건의 처리 시간을 더한 것보다 길어야 한다.
RUN_SECONDS = 150
# 실행 제한 시간보다 길게 두어 실행 중인 건을 다른 실행이 가져가지 않게 한다.
LEASE = timedelta(minutes=5)
# Cloud Storage 요청이 실패할 때 나는 예외
STORAGE_ERRORS = (GoogleAPIError, GoogleAuthError, RequestException)


class ConfigError(Exception):
    """실행 설정이 잘못됐다."""


@dataclass
class Result:
    succeeded: int = 0
    failed: int = 0
    # 처리하는 사이 다른 실행이 맡아 결과를 남기지 못한 건
    lost: int = 0
    # 실패했지만 다시 시도하도록 예약한 건. Job을 실패로 만들지 않는다.
    deferred: int = 0
    # 건수나 시간 상한까지 실행했다. 이어지면 처리가 밀리고 있는 것이다.
    limited: bool = False


def required_env(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise ConfigError(f"환경 변수 {name}이 필요하다")
    return value


def log(severity: str, message: str, **fields) -> None:
    """Cloud Logging이 읽는 JSON 한 줄. 이벤트 내용과 개인정보는 넣지 않는다."""
    execution = os.environ.get("CLOUD_RUN_EXECUTION")
    print(json.dumps({"severity": severity, "message": message, "executionId": execution, **fields}, ensure_ascii=False), flush=True)


def retry_delay(attempt: int) -> timedelta:
    """attempt번째 시도가 실패한 뒤 기다릴 시간. 1분에서 시작해 두 배씩 늘리고 1시간을 넘지 않는다."""
    return timedelta(minutes=min(60, 2 ** min(attempt - 1, 6)))


def connect() -> psycopg.Connection:
    """문장마다 바로 커밋하는 연결. 시작 직후 VPC 연결이 늦을 수 있어 접속을 다시 시도한다."""
    url, user, password = required_env("DB_URL"), required_env("DB_USERNAME"), required_env("DB_PASSWORD")
    for attempt in range(1, CONNECT_ATTEMPTS + 1):
        try:
            return psycopg.connect(
                url,
                user=user,
                password=password,
                connect_timeout=5,
                autocommit=True,
                options="-c statement_timeout=30s",
            )
        except psycopg.OperationalError:
            if attempt == CONNECT_ATTEMPTS:
                raise
            time.sleep(2)
