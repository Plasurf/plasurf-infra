"""상가 목록 CSV와 업종 코드표를 읽어 등록할 장소를 고른다. 기준은 plasurf-docs design/place-import/semas.md에 있다."""

import csv
import hashlib
import io
import json
import math
import re
import unicodedata
from collections import Counter
from dataclasses import dataclass, field
from typing import BinaryIO, NamedTuple

import place_name
from place_name import text

SEOUL = "11"
DISTRICTS = {
    "11110": "종로구", "11140": "중구", "11170": "용산구", "11200": "성동구", "11215": "광진구",
    "11230": "동대문구", "11260": "중랑구", "11290": "성북구", "11305": "강북구", "11320": "도봉구",
    "11350": "노원구", "11380": "은평구", "11410": "서대문구", "11440": "마포구", "11470": "양천구",
    "11500": "강서구", "11530": "구로구", "11545": "금천구", "11560": "영등포구", "11590": "동작구",
    "11620": "관악구", "11650": "서초구", "11680": "강남구", "11710": "송파구", "11740": "강동구",
}  # fmt: skip
# 서울을 조금 넉넉하게 감싸는 범위. 경도와 위도가 바뀌거나 다른 지역인 좌표를 막는다.
LONGITUDE = (126.7, 127.3)
LATITUDE = (37.4, 37.75)

STORE_COLUMNS = (
    "상가업소번호", "상호명", "지점명", "상권업종소분류코드", "상권업종소분류명", "시도코드", "시도명", "시군구코드", "시군구명",
    "행정동명", "지번주소", "도로명주소", "층정보", "경도", "위도",
)  # fmt: skip
CODE_COLUMNS = ("소분류코드", "소분류명")

# 유니코드 White_Space. 정규식 \s와 달리 U+001C~U+001F를 포함하지 않는다.
WHITE_SPACE = re.compile("[\t-\r \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+")


class SourceError(Exception):
    """입력 파일을 읽을 수 없다."""


class Place(NamedTuple):
    external_id: str
    name: str
    road_address: str | None
    lot_address: str | None
    detail_location: str | None
    sido: str | None
    sigungu: str | None
    eupmyeondong: str | None
    longitude: float
    latitude: float
    source_category: str


@dataclass(frozen=True)
class Mapping:
    version: str
    sha256: str
    base_date: str
    expected_rows: int
    expected_candidates: dict[str, int]
    # 장소명 보류 사유와 지점명을 붙인 조건별 행 수
    expected_names: dict[str, int]
    icons: dict[str, str]
    excluded: dict[str, str]
    names: dict[str, str]
    categories: dict[str, str]


@dataclass
class Scan:
    rows: int = 0
    out_of_region: int = 0
    excluded: Counter = field(default_factory=Counter)
    unmapped: Counter = field(default_factory=Counter)
    district_rows: Counter = field(default_factory=Counter)
    district_candidates: Counter = field(default_factory=Counter)
    category_candidates: Counter = field(default_factory=Counter)
    unreadable_floors: Counter = field(default_factory=Counter)
    # 후보 행의 장소명을 보류한 사유, 문자 정리, 지점명 판단별 행 수
    names: Counter = field(default_factory=Counter)
    duplicates: int = 0
    # 보류한 후보 행의 상가업소번호와 사유
    held: list[tuple[str, str]] = field(default_factory=list)
    places: list[Place] = field(default_factory=list)
    # 등록하지만 적재 뒤 이름을 확인해야 하는 장소의 상가업소번호와 사유
    review: list[tuple[str, str]] = field(default_factory=list)
    # 이 입력으로는 적재할 수 없는 이유
    issues: list[str] = field(default_factory=list)


def load_mapping(path: str) -> Mapping:
    with open(path, "rb") as file:
        content = file.read()
    data = json.loads(content)
    return Mapping(
        version=data["version"],
        sha256=hashlib.sha256(content).hexdigest(),
        base_date=data["baseDate"],
        expected_rows=data["expectedSourceRows"],
        expected_candidates=data["expectedCandidates"],
        expected_names=data["expectedNames"],
        icons=data["categoryIcons"],
        excluded=data["excluded"],
        names={item["code"]: item["name"] for item in data["mappings"]},
        categories={item["code"]: item["category"] for item in data["mappings"]},
    )


class HashingReader(io.RawIOBase):
    """읽은 바이트의 크기와 SHA-256을 함께 구한다."""

    def __init__(self, raw: BinaryIO):
        self.raw = raw
        self.size = 0
        self.digest = hashlib.sha256()

    def readable(self) -> bool:
        return True

    def readinto(self, buffer) -> int:
        data = self.raw.read(len(buffer))
        buffer[: len(data)] = data
        self.size += len(data)
        self.digest.update(data)
        return len(data)


def optional(value: str) -> str | None:
    return text(value) or None


def address(value: str) -> str | None:
    return WHITE_SPACE.sub(" ", unicodedata.normalize("NFC", value)).strip(" ") or None


def floor(value: str) -> tuple[str | None, str | None]:
    """저장할 층 표기와, 해석하지 못했으면 그 표기 유형. 숫자는 9로 바꿔 유형을 묶는다."""
    value = text(value)
    if not value:
        return None, None
    # 세 자리 이상은 층이 아니라 호수가 들어간 값이 대부분이라 층으로 쓰지 않는다.
    if re.fullmatch(r"0?[1-9]|[1-9][0-9]", value, re.ASCII):
        return f"{int(value)}층", None
    if re.fullmatch(r"B[1-9]", value, re.ASCII):
        return value, None
    return None, re.sub(r"[0-9]", "9", value)[:20]


def coordinate(value: str, bounds: tuple[float, float]) -> float | None:
    try:
        number = float(value)
    except ValueError:
        return None
    return number if math.isfinite(number) and bounds[0] <= number <= bounds[1] else None


def read_codes(content: bytes) -> dict[str, str]:
    """업종 코드표의 소분류코드와 이름. 공공데이터포털의 CSV는 인코딩이 UTF-8이거나 CP949다."""
    try:
        decoded = content.decode("utf-8-sig")
    except UnicodeDecodeError:
        try:
            decoded = content.decode("cp949")
        except UnicodeDecodeError:
            raise SourceError("업종 코드표의 인코딩을 알 수 없다") from None
    reader = csv.DictReader(io.StringIO(decoded, newline=""))
    missing = [name for name in CODE_COLUMNS if name not in (reader.fieldnames or [])]
    if missing:
        raise SourceError(f"업종 코드표에 열이 없다: {', '.join(missing)}")
    return {row["소분류코드"].strip(): (row["소분류명"] or "").strip() for row in reader if row["소분류코드"]}


def parse(row: dict[str, str], code: str, category_name: str, scan: Scan) -> Place | str:
    """등록할 장소. 보류해야 하면 사유를 돌려준다."""
    if not row["상가업소번호"].strip():
        return "MISSING_EXTERNAL_ID"
    if any("\0" in row[column] for column in STORE_COLUMNS):
        return "UNSTORABLE_CHARACTER"
    name = place_name.build(row["상호명"], row["지점명"], code, category_name)
    scan.names.update(kind for kind in (name.held, name.branch, *name.cleaned) if kind)
    if name.held:
        return name.held
    longitude, latitude = coordinate(row["경도"], LONGITUDE), coordinate(row["위도"], LATITUDE)
    if longitude is None or latitude is None:
        return "INVALID_COORDINATE"
    detail, unreadable = floor(row["층정보"])
    if unreadable:
        scan.unreadable_floors[unreadable] += 1
    return Place(
        external_id=row["상가업소번호"].strip(),
        name=name.value,
        road_address=address(row["도로명주소"]),
        lot_address=address(row["지번주소"]),
        detail_location=detail,
        sido=optional(row["시도명"]),
        sigungu=optional(row["시군구명"]),
        eupmyeondong=optional(row["행정동명"]),
        longitude=longitude,
        latitude=latitude,
        source_category=code,
    )


def scan_stores(stream: BinaryIO, codes: dict[str, str], mapping: Mapping) -> Scan:
    scan = Scan()
    # 번호별로 적재에 쓰는 값과 그 번호의 후보 행 수. 값이 다른 행이 나오면 그 번호를 모두 보류한다.
    seen: dict[str, object] = {}
    conflicts: Counter = Counter()
    names_in_file: dict[str, str] = {}
    reader = csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8-sig", newline=""), strict=True)
    try:
        missing = [name for name in STORE_COLUMNS if name not in (reader.fieldnames or [])]
        if missing:
            raise SourceError(f"상가 목록에 열이 없다: {', '.join(missing)}")
        for row in reader:
            if None in row or None in row.values():
                raise SourceError(f"상가 목록 {reader.line_num}번째 줄의 열 개수가 다르다")
            add_row(row, mapping, scan, seen, conflicts, names_in_file)
    except UnicodeDecodeError:
        raise SourceError("상가 목록이 UTF-8이 아니다") from None
    except csv.Error as e:
        raise SourceError(f"상가 목록을 읽을 수 없다: {e}") from None

    for external_id, place in seen.items():
        if external_id in conflicts:
            scan.held += [(external_id, "CONFLICTING_DUPLICATE")] * conflicts[external_id]
        elif isinstance(place, Place):
            scan.places.append(place)
        elif isinstance(place, Held):
            scan.held.append((external_id, place.reason))
    scan.review = [(place.external_id, reason) for place in scan.places for reason in place_name.review_reasons(place.name)]
    scan.issues = check(scan, codes, names_in_file, mapping)
    return scan


class Held(NamedTuple):
    reason: str


class NotCandidate(NamedTuple):
    code: str


def add_row(row, mapping: Mapping, scan: Scan, seen: dict, conflicts: Counter, names_in_file: dict) -> None:
    scan.rows += 1
    district = row["시군구코드"].strip()
    if row["시도코드"].strip() != SEOUL or district not in DISTRICTS:
        scan.out_of_region += 1
        return
    scan.district_rows[district] += 1

    code = row["상권업종소분류코드"].strip()
    category = mapping.categories.get(code)
    if category is None:
        (scan.excluded if code in mapping.excluded else scan.unmapped)[code] += 1
        value: object = NotCandidate(code)
    else:
        names_in_file.setdefault(code, row["상권업종소분류명"].strip())
        if names_in_file[code] != row["상권업종소분류명"].strip():
            names_in_file[code] = "(여러 이름)"
        scan.district_candidates[district] += 1
        scan.category_candidates[category] += 1
        parsed = parse(row, code, mapping.names[code], scan)
        value = Held(parsed) if isinstance(parsed, str) else parsed

    external_id = row["상가업소번호"].strip()
    if not external_id:
        # 번호가 없으면 서로 비교할 수 없으므로 한 행씩 보류한다.
        if category is not None:
            scan.held.append(("", "MISSING_EXTERNAL_ID"))
        return
    candidate = 0 if category is None else 1
    if external_id not in seen:
        seen[external_id] = value
    elif external_id in conflicts:
        conflicts[external_id] += candidate
    elif seen[external_id] == value:
        if isinstance(value, Held):
            scan.held.append((external_id, value.reason))
        else:
            scan.duplicates += candidate
    else:
        conflicts[external_id] = candidate + (0 if isinstance(seen[external_id], NotCandidate) else 1)


def check(scan: Scan, codes: dict[str, str], names_in_file: dict[str, str], mapping: Mapping) -> list[str]:
    issues = []
    for code, name in mapping.names.items():
        if codes.get(code) != name:
            issues.append(f"업종 {code}의 이름이 공식 코드표와 다르다: 매핑 {name}, 코드표 {codes.get(code, '없음')}")
        if names_in_file.get(code, name) != name:
            issues.append(f"업종 {code}의 이름이 상가 목록과 다르다: 매핑 {name}, 상가 목록 {names_in_file[code]}")
    if scan.out_of_region:
        issues.append(f"서울 25개 구가 아닌 행이 있다: {scan.out_of_region}행")
    empty = [name for code, name in DISTRICTS.items() if not scan.district_rows[code]]
    if empty:
        issues.append(f"행이 없는 자치구가 있다: {', '.join(empty)}")
    if scan.rows != mapping.expected_rows:
        issues.append(f"원천 행 수가 다르다: 기준 {mapping.expected_rows}, 실제 {scan.rows}")
    for category, expected in mapping.expected_candidates.items():
        if scan.category_candidates[category] != expected:
            issues.append(f"{category} 후보 수가 다르다: 기준 {expected}, 실제 {scan.category_candidates[category]}")
    for kind, expected in mapping.expected_names.items():
        if scan.names[kind] != expected:
            issues.append(f"장소명 {kind} 행 수가 다르다: 기준 {expected}, 실제 {scan.names[kind]}")
    return issues
