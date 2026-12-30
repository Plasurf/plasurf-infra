"""시·군·구 코드가 빈 장소를 SGIS에서 좌표로 조회해 행정구역을 채운다.

근거: plasurf-docs design/external-integrations.md "상권정보 최초 적재의 후속 배치", infrastructure/operations.md "SGIS 배치 실행",
design/data-model.md place_region_lookups, sgis_daily_usage
API: https://sgis.mods.go.kr/developer/upload/doc/SGIS_OpenAPI_%EC%A0%95%EC%9D%98%EC%84%9C.pdf (1. 인증, 20. 리버스 지오코딩(WGS84))

인증 정보와 토큰이 요청 주소에 들어간다. 주소, 응답 본문과 예외 문구를 로그나 DB에 남기지 않는다.
"""

import time
import uuid
from collections import Counter
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import Decimal

import psycopg
import requests

from common import ConfigError, Result, log, required_env
from expire import LOCK_TIMEOUT

BASE_URL = "https://sgisapi.mods.go.kr/OpenAPI3/"
# 최초 조회와 재시도를 합한 한 번의 조회 수
RUN_LIMIT = 100
# 새 조회를 시작할 수 있는 시간
RUN_SECONDS = 180
# 호출을 시작하는 간격(초)
CALL_INTERVAL = 1.0
CALL_TIMEOUT = 10
RETRY_DELAYS = (timedelta(minutes=15), timedelta(hours=1), timedelta(hours=6), timedelta(hours=24))
UNKNOWN_ERROR_LIMIT = 5

SUCCESS, NO_RESULT, MISSING_PARAMETER = 0, -100, -401
# 공급자의 하루 한도를 뜻하는 errCd. 정의서에 없어 비워 둔다. 운영 키 시험에서 확인하면 넣는다. 그 전에는 알 수 없는 오류로 처리된다.
PROVIDER_LIMIT_CODES: frozenset[int] = frozenset()

# 실행이 겹치면 뒤에 시작한 쪽이 물러난다. 연결이 끊기면 저절로 풀린다. 다른 작업은 이 번호를 쓰지 않는다.
RUN_LOCK = "SELECT pg_try_advisory_lock(7401)"

# 좌표나 관리자 변경 시각이 달라진 상태는 없는 것으로 보고 첫 시도로 센다.
DUE = """
SELECT p.id, p.latitude, p.longitude, p.admin_location_changed_at, coalesce(l.attempt_count, 0) + 1
FROM places p
LEFT JOIN place_region_lookups l ON l.place_id = p.id AND l.latitude = p.latitude AND l.longitude = p.longitude
    AND l.admin_location_changed_at IS NOT DISTINCT FROM p.admin_location_changed_at
WHERE p.sigungu_code IS NULL AND (l.place_id IS NULL OR (l.status = 'RETRY_WAIT' AND l.next_attempt_at <= now()))
ORDER BY p.admin_location_changed_at IS NULL, p.created_at, p.id
LIMIT %s
"""

# 조회하는 동안 장소가 바뀌었거나 관리자 API가 코드를 채웠으면 결과를 남기지 않는다.
LOCK_PLACE = """
SELECT 1 FROM places
WHERE id = %s AND latitude = %s AND longitude = %s AND admin_location_changed_at IS NOT DISTINCT FROM %s AND sigungu_code IS NULL
FOR NO KEY UPDATE
"""

SAVE_STATE = """
INSERT INTO place_region_lookups AS l
    (place_id, latitude, longitude, admin_location_changed_at, status, attempt_count, next_attempt_at, last_error_code, created_at, updated_at)
VALUES (%s, %s, %s, %s, %s, %s, now() + %s, %s, now(), now())
ON CONFLICT (place_id) DO UPDATE
SET latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude, admin_location_changed_at = EXCLUDED.admin_location_changed_at,
    status = EXCLUDED.status, attempt_count = EXCLUDED.attempt_count, next_attempt_at = EXCLUDED.next_attempt_at,
    last_error_code = EXCLUDED.last_error_code, updated_at = EXCLUDED.updated_at,
    created_at = CASE WHEN EXCLUDED.attempt_count = 1 THEN EXCLUDED.created_at ELSE l.created_at END
"""

# 호출하기 전에 세어 커밋한다. 상한에 닿았거나 그날 멈췄으면 아무 행도 돌려주지 않는다.
COUNT_CALL = """
INSERT INTO sgis_daily_usage AS u (usage_date, call_count, created_at, updated_at)
VALUES ((now() AT TIME ZONE 'Asia/Seoul')::date, 1, now(), now())
ON CONFLICT (usage_date) DO UPDATE SET call_count = u.call_count + 1, updated_at = now()
WHERE u.call_count < %s AND (u.stop_reason IS NULL OR u.stop_reason = 'AUTH_OR_CONFIG')
RETURNING usage_date
"""

# 상한에 닿은 날을 기록한다. 이미 멈춘 날의 사유와 시각은 바꾸지 않는다.
MARK_CAPPED = """
UPDATE sgis_daily_usage SET stop_reason = 'DAILY_CAP', stopped_at = now(), updated_at = now()
WHERE usage_date = (now() AT TIME ZONE 'Asia/Seoul')::date AND call_count >= %s AND (stop_reason IS NULL OR stop_reason = 'AUTH_OR_CONFIG')
"""

STOP = "UPDATE sgis_daily_usage SET stop_reason = %s, stopped_at = now(), updated_at = now() WHERE usage_date = %s"

# 정상 응답을 받으면 앞선 인증·설정 오류는 끝난 것이다.
RECOVERED = "UPDATE sgis_daily_usage SET stop_reason = NULL, stopped_at = NULL, updated_at = now() WHERE stop_reason = 'AUTH_OR_CONFIG'"


class DailyLimit(Exception):
    """배치 상한이나 공급자의 하루 한도에 닿았다. 다음 한국 날짜에 다시 시작한다."""


class AccessError(Exception):
    """인증이나 설정이 잘못됐다. 모든 장소에 적용되는 오류다."""


class LookupFailed(Exception):
    """조회에 실패했다. 다시 시도한다."""

    def __init__(self, code: str, unknown: bool = False):
        super().__init__(code)
        self.code = code
        # 알 수 없는 오류 코드나 해석할 수 없는 응답
        self.unknown = unknown


@dataclass(frozen=True)
class Place:
    id: uuid.UUID
    latitude: float
    longitude: float
    admin_location_changed_at: datetime | None
    # 이번 조회가 이 좌표의 몇 번째 시도인지
    attempt: int

    @property
    def version(self) -> tuple:
        return self.id, self.latitude, self.longitude, self.admin_location_changed_at


@dataclass(frozen=True)
class Region:
    sido: str | None = None
    sigungu: str | None = None
    eupmyeondong: str | None = None
    sigungu_code: str | None = None


class Client:
    """호출 간격과 하루 호출 수를 지키며 SGIS를 호출한다."""

    def __init__(self, connection: psycopg.Connection, session: requests.Session, key: str, secret: str, daily_cap: int):
        self.connection = connection
        self.session = session
        self.key = key
        self.secret = secret
        self.daily_cap = daily_cap
        self.token = ""
        self.next_call = 0.0

    def authenticate(self) -> None:
        """실행마다 토큰을 새로 발급받는다."""
        day, body = self.get("auth/authentication.json", {"consumer_key": self.key, "consumer_secret": self.secret})
        result = body.get("result")
        token = result.get("accessToken") if isinstance(result, dict) else None
        if error_code(body) != SUCCESS or not isinstance(token, str) or not token:
            self.stop(day, "AUTH_OR_CONFIG")
            raise AccessError(f"authentication SGIS_{error_code(body)}")
        self.token = token

    def region(self, place: Place) -> Region:
        parameters = {
            "accessToken": self.token,
            "x_coor": plain(place.longitude),
            "y_coor": plain(place.latitude),
            # 행정동
            "addr_type": "20",
        }
        day, body = self.get("addr/rgeocodewgs84.json", parameters)
        code = error_code(body)
        if code == NO_RESULT:
            return Region()
        if code == MISSING_PARAMETER:
            self.stop(day, "AUTH_OR_CONFIG")
            raise AccessError(f"rgeocodewgs84 SGIS_{code}")
        if code in PROVIDER_LIMIT_CODES:
            self.stop(day, "PROVIDER_LIMIT")
            raise DailyLimit
        if code is None:
            raise LookupFailed("INVALID_RESPONSE", unknown=True)
        if code != SUCCESS:
            raise LookupFailed(f"SGIS_{code}", unknown=True)
        areas = body.get("result")
        if not isinstance(areas, list) or not all(isinstance(area, dict) for area in areas):
            raise LookupFailed("INVALID_RESPONSE", unknown=True)
        area = areas[0] if areas else {}
        sido_code, sigungu_code = text(area, "sido_cd"), text(area, "sgg_cd")
        return Region(
            sido=text(area, "sido_nm"),
            sigungu=text(area, "sgg_nm"),
            eupmyeondong=text(area, "emdong_nm"),
            sigungu_code=sido_code + sigungu_code if sido_code and sigungu_code else None,
        )

    def get(self, path: str, parameters: dict[str, str]) -> tuple[date, dict]:
        time.sleep(max(0.0, self.next_call - time.monotonic()))
        row = self.connection.execute(COUNT_CALL, (self.daily_cap,)).fetchone()
        if row is None:
            self.connection.execute(MARK_CAPPED, (self.daily_cap,))
            raise DailyLimit
        day = row[0]
        self.next_call = time.monotonic() + CALL_INTERVAL
        try:
            # 다른 주소로 인증 정보를 보내지 않도록 리다이렉트를 따라가지 않는다.
            response = self.session.get(BASE_URL + path, params=parameters, timeout=CALL_TIMEOUT, allow_redirects=False)
        except requests.Timeout:
            raise LookupFailed("TIMEOUT") from None
        except requests.RequestException:
            raise LookupFailed("NETWORK") from None
        status = response.status_code
        if status in (401, 403):
            self.stop(day, "AUTH_OR_CONFIG")
            raise AccessError(f"HTTP_{status}")
        if status != 200:
            raise LookupFailed(f"HTTP_{status}", unknown=status < 500)
        try:
            body = response.json()
        except ValueError:
            body = None
        if not isinstance(body, dict):
            raise LookupFailed("INVALID_RESPONSE", unknown=True)
        return day, body

    def stop(self, day: date, reason: str) -> None:
        """호출을 센 날짜에 기록한다. 응답을 기다리는 사이 자정이 지나도 다음 날을 멈추지 않는다."""
        self.connection.execute(STOP, (reason, day))


def error_code(body: dict) -> int | None:
    code = body.get("errCd")
    return code if type(code) is int else None


def text(area: dict, name: str) -> str | None:
    value = area.get(name)
    return value.strip() or None if isinstance(value, str) else None


def plain(value: float) -> str:
    """지수 표기(1e-05)를 쓰지 않는다."""
    digits = f"{Decimal(repr(value)):f}"
    return digits.removesuffix(".0")


def save(connection: psycopg.Connection, place: Place, region: Region) -> bool:
    """확인한 행정구역과 조회 상태를 함께 저장한다. 그사이 장소가 바뀌었으면 저장하지 않고 False를 돌려준다."""
    with connection.transaction():
        if connection.execute(LOCK_PLACE, place.version).fetchone() is None:
            return False
        # 확인한 이름이 하나도 없으면 기존 지역명을 유지한다.
        if region.sido or region.sigungu or region.eupmyeondong:
            names = (region.sido, region.sigungu, region.eupmyeondong, place.id)
            connection.execute("UPDATE places SET sido = %s, sigungu = %s, eupmyeondong = %s WHERE id = %s", names)
        if region.sigungu_code:
            connection.execute("UPDATE places SET sigungu_code = %s WHERE id = %s", (region.sigungu_code, place.id))
            connection.execute("DELETE FROM place_region_lookups WHERE place_id = %s", (place.id,))
        else:
            connection.execute(SAVE_STATE, (*place.version, "NO_CODE", place.attempt, None, None))
        return True


def save_failure(connection: psycopg.Connection, place: Place, code: str) -> bool:
    """다음 시도를 예약한다. 네 번 재시도한 뒤에는 운영자를 기다린다."""
    retry = place.attempt <= len(RETRY_DELAYS)
    delay = RETRY_DELAYS[place.attempt - 1] if retry else None
    with connection.transaction():
        if connection.execute(LOCK_PLACE, place.version).fetchone() is None:
            return False
        connection.execute(SAVE_STATE, (*place.version, "RETRY_WAIT" if retry else "FAILED", place.attempt, delay, code))
        return True


def look_up(connection: psycopg.Connection, client: Client, run_seconds: float = RUN_SECONDS) -> Result:
    result = Result()
    deadline = time.monotonic() + run_seconds
    places = [Place(*row) for row in connection.execute(DUE, (RUN_LIMIT,))]
    if not places:
        return result
    counts = Counter()
    unknown_errors = 0
    recovered = False
    try:
        client.authenticate()
        for place in places:
            if time.monotonic() >= deadline:
                result.limited = True
                break
            failure = None
            try:
                region = client.region(place)
            except LookupFailed as e:
                failure = e
            if failure is None and not recovered:
                connection.execute(RECOVERED)
                recovered = True
            try:
                saved = save_failure(connection, place, failure.code) if failure else save(connection, place, region)
            except (psycopg.errors.LockNotAvailable, psycopg.errors.DeadlockDetected):
                # 관리자가 수정하고 있다. 결과를 버리고 다음 실행에서 다시 조회한다.
                saved = False
            if not saved:
                result.lost += 1
            elif failure:
                result.deferred += 1
                counts[failure.code] += 1
            else:
                result.succeeded += 1
                counts["CONFIRMED" if region.sigungu_code else "NO_CODE"] += 1
            unknown_errors = unknown_errors + 1 if failure and failure.unknown else 0
            if unknown_errors == UNKNOWN_ERROR_LIMIT:
                result.failed += 1
                log("ERROR", "알 수 없는 오류가 이어져 조회를 멈췄다", task="sgis", error=failure.code)
                break
        else:
            result.limited = len(places) == RUN_LIMIT
    except DailyLimit:
        result.limited = True
        log("WARNING", "하루 호출 한도에 닿아 다음 날까지 조회하지 않는다", task="sgis")
    except AccessError as e:
        result.failed += 1
        log("ERROR", "SGIS 인증이나 설정이 잘못됐다", task="sgis", error=str(e))
    except LookupFailed as e:
        # 토큰을 받지 못했다. 장소는 조회하지 않았으므로 시도 횟수를 늘리지 않는다.
        result.failed += 1
        log("ERROR", "SGIS 토큰을 발급받지 못했다", task="sgis", error=e.code)
    log("INFO", "조회 결과별 건수", task="sgis", counts=dict(counts))
    return result


def daily_cap() -> int:
    value = required_env("SGIS_DAILY_CAP")
    if not value.isdecimal() or int(value) < 1:
        raise ConfigError("SGIS_DAILY_CAP은 1 이상의 정수여야 한다")
    return int(value)


def run(connection: psycopg.Connection) -> Result:
    key, secret, cap = required_env("SGIS_CONSUMER_KEY"), required_env("SGIS_CONSUMER_SECRET"), daily_cap()
    if not connection.execute(RUN_LOCK).fetchone()[0]:
        log("INFO", "앞 실행이 끝나지 않아 건너뛴다", task="sgis")
        return Result()
    connection.execute(LOCK_TIMEOUT)
    with requests.Session() as session:
        return look_up(connection, Client(connection, session, key, secret, cap))
