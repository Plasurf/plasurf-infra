"""카테고리와 업종 매핑을 확인하고 장소를 추가한다."""

import time
import uuid
from collections import Counter
from dataclasses import dataclass, field
from datetime import datetime

import psycopg
from source import Mapping, Place

PROVIDER = "semas"
BATCH = 1000
# 한 건씩 저장해도 이만큼 실패하면 데이터가 아니라 환경 문제로 보고 멈춘다.
MAX_FAILURES = 100
CONNECT_ATTEMPTS = 5
# 적재를 한 번에 하나만 실행하게 하는 잠금 번호
LOCK = 2026093001


@dataclass
class Applied:
    created: Counter = field(default_factory=Counter)
    failed: list[tuple[str, str]] = field(default_factory=list)
    # 중단돼 시도하지 못했거나 저장 여부를 알 수 없는 건수
    unfinished: int = 0
    stopped: str | None = None


def connect(url: str, user: str, password: str, read_only: bool) -> psycopg.Connection:
    """문장마다 바로 커밋하는 연결. 시작 직후 VPC 연결이 늦을 수 있어 접속을 다시 시도한다."""
    options = "-c statement_timeout=120s" + (" -c default_transaction_read_only=on" if read_only else "")
    for attempt in range(1, CONNECT_ATTEMPTS + 1):
        try:
            return psycopg.connect(url, user=user, password=password, connect_timeout=5, autocommit=True, options=options)
        except psycopg.OperationalError:
            if attempt == CONNECT_ATTEMPTS:
                raise
            time.sleep(2)


def check_categories(connection: psycopg.Connection, mapping: Mapping) -> tuple[dict[str, uuid.UUID], list[str]]:
    rows = connection.execute("SELECT code, id, icon_code, active FROM place_categories").fetchall()
    found = {code: (id_, icon, active) for code, id_, icon, active in rows}
    used = set(mapping.categories.values())
    issues = []
    for code, icon in mapping.icons.items():
        if code not in found:
            issues.append(f"카테고리가 등록되지 않았다: {code}")
            continue
        if found[code][1] != icon:
            issues.append(f"카테고리 {code}의 아이콘이 다르다: 기준 {icon}, 실제 {found[code][1]}")
        if code in used and not found[code][2]:
            issues.append(f"카테고리가 비활성 상태다: {code}")
    return {code: value[0] for code, value in found.items()}, issues


def check_mappings(connection: psycopg.Connection, mapping: Mapping, categories: dict[str, uuid.UUID]) -> tuple[list[str], list[str]]:
    """아직 등록하지 않은 업종 코드와, 이미 등록된 매핑이 다른 경우의 문제"""
    rows = connection.execute(
        "SELECT source_category, category_id FROM place_category_mappings WHERE provider = %s", (PROVIDER,)
    ).fetchall()
    registered = dict(rows)
    missing = [code for code in mapping.categories if code not in registered]
    issues = [
        f"이미 등록된 업종 매핑이 다르다: {code}"
        for code, category in mapping.categories.items()
        if code in registered and registered[code] != categories.get(category)
    ]
    return missing, issues


def existing_ids(connection: psycopg.Connection) -> set[str]:
    return {row[0] for row in connection.execute("SELECT external_id FROM place_external_ids WHERE provider = %s", (PROVIDER,))}


def lock(connection: psycopg.Connection) -> bool:
    return connection.execute("SELECT pg_try_advisory_lock(%s)", (LOCK,)).fetchone()[0]


def add_mappings(connection: psycopg.Connection, codes: list[str], mapping: Mapping, categories: dict[str, uuid.UUID]) -> None:
    connection.execute(
        """
        INSERT INTO place_category_mappings (provider, source_category, category_id, created_at)
        SELECT %s, code, category_id, now() FROM unnest(%s::text[], %s::uuid[]) AS r (code, category_id)
        """,
        (PROVIDER, codes, [categories[mapping.categories[code]] for code in codes]),
    )


# 한 문장이므로 장소, 대표 카테고리, 외부 ID가 함께 저장되거나 모두 취소된다.
ADD_PLACES = """
WITH r AS (
    SELECT * FROM unnest(
        %s::uuid[], %s::uuid[], %s::text[], %s::text[], %s::text[], %s::text[], %s::text[], %s::text[], %s::text[],
        %s::text[], %s::float8[], %s::float8[], %s::text[]
    ) AS t (id, category_id, external_id, name, road_address, lot_address, detail_location, sido, sigungu,
            eupmyeondong, longitude, latitude, source_category)
), place AS (
    INSERT INTO places (id, name, road_address, lot_address, detail_location, sido, sigungu, eupmyeondong,
                        longitude, latitude, created_at, updated_at)
    SELECT id, name, road_address, lot_address, detail_location, sido, sigungu, eupmyeondong,
           longitude, latitude, now(), now() FROM r
), assignment AS (
    INSERT INTO place_category_assignments (place_id, category_id, is_primary) SELECT id, category_id, true FROM r
)
INSERT INTO place_external_ids (provider, external_id, place_id, source_category, fetched_at, created_at)
SELECT %s, external_id, id, source_category, %s, now() FROM r
"""


def add_places(connection: psycopg.Connection, places: list[Place], mapping: Mapping, categories: dict, fetched_at: datetime) -> None:
    columns = [list(column) for column in zip(*places)]
    ids = [uuid.uuid7() for _ in places]
    category_ids = [categories[mapping.categories[place.source_category]] for place in places]
    connection.execute(ADD_PLACES, (ids, category_ids, *columns, PROVIDER, fetched_at))


def add_all(connection: psycopg.Connection, places: list[Place], mapping: Mapping, categories: dict, fetched_at: datetime, progress) -> Applied:
    applied = Applied()
    for start in range(0, len(places), BATCH):
        batch = places[start : start + BATCH]
        done = 0
        # 묶음이 실패하면 한 건씩 저장해 문제가 있는 건만 남긴다.
        for group in ([batch], [[place] for place in batch]):
            error = None
            for item in group:
                try:
                    add_places(connection, item, mapping, categories, fetched_at)
                except psycopg.Error as e:
                    error = e.sqlstate or type(e).__name__
                    if connection.closed:
                        applied.stopped = f"DB 연결이 끊겼다 ({error})"
                    elif len(item) == 1:
                        applied.failed.append((item[0].external_id, error))
                        done += 1
                        if len(applied.failed) >= MAX_FAILURES:
                            applied.stopped = f"실패가 {MAX_FAILURES}건에 이르렀다 ({error})"
                    if applied.stopped:
                        applied.unfinished = len(places) - start - done
                        return applied
                else:
                    done += len(item)
                    for place in item:
                        applied.created[mapping.categories[place.source_category]] += 1
            if done == len(batch):
                break
        progress(start + len(batch), len(places))
    return applied


def count_registered(connection: psycopg.Connection) -> int:
    return connection.execute("SELECT count(*) FROM place_external_ids WHERE provider = %s", (PROVIDER,)).fetchone()[0]
