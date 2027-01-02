"""상호명과 지점명으로 장소명을 만든다. 기준은 plasurf-docs design/place-import/semas.md "장소명 만들기"에 있다."""

import re
import unicodedata
from typing import NamedTuple

MAX_LENGTH = 100
GOLF_RANGE = "R10311"

# 관리자 API의 일반 텍스트와 같은 기준(Java Character.isWhitespace). 줄바꿈 없는 공백은 지우지 않는다.
TEXT_SPACE = "\t\n\x0b\x0c\r\x1c\x1d\x1e\x1f \u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2008\u2009\u200a\u2028\u2029\u205f\u3000"
HALF_WIDTH = {code: code - 0xFEE0 for code in range(0xFF01, 0xFF5F)} | {0x3000: 0x20}
# 점으로 끝나지만 지점이 아니라 업종을 나타내는 말
BUSINESS_WORDS = ("편의점", "전문점", "백화점", "음식점", "주점", "서점", "상점", "제과점", "할인점", "매점")


class PlaceName(NamedTuple):
    value: str
    # 보류해야 하는 사유. 보류하면 지점명은 판단하지 않는다.
    held: str | None
    # 적용한 문자 정리
    cleaned: tuple[str, ...] = ()
    # 지점명을 붙였는지와 그 조건. 지점명이 없으면 None
    branch: str | None = None


def text(value: str) -> str:
    return unicodedata.normalize("NFC", value.strip(TEXT_SPACE))


def unpaired(name: str) -> list[int]:
    """짝이 없는 소괄호의 위치"""
    opened, closed = [], []
    for i, char in enumerate(name):
        if char == "(":
            opened.append(i)
        elif char == ")":
            if opened:
                opened.pop()
            else:
                closed.append(i)
    return opened + closed


def without_leading_symbols(name: str) -> str:
    while name and (name[0] in "_-" or (name[0] == "(" and 0 in unpaired(name))):
        name = text(name[1:])
    return name


def compact(name: str) -> str:
    return "".join(name.split())


def join(name: str, branch: str, code: str) -> tuple[str, str]:
    """지점명을 붙인 이름과 판단한 조건. 위치를 알 수 없는 지점명은 붙이지 않는다."""
    if branch in ("백화점", "전문점"):
        return name, "SKIPPED_BUSINESS_WORD"
    if name.endswith(branch):
        return name, "SKIPPED_ALREADY_IN_NAME"
    if branch.endswith("점"):
        if name.endswith("점") and not name.endswith(BUSINESS_WORDS):
            return name, "SKIPPED_OTHER_BRANCH_IN_NAME"
        return name + branch, "JOINED_BRANCH"
    if name == "스타벅스":
        return name + branch, "JOINED_STARBUCKS"
    if branch == "골프연습장" and code == GOLF_RANGE:
        return name + branch, "JOINED_GOLF_RANGE"
    return name, "SKIPPED_UNKNOWN_POSITION"


def build(store: str, branch: str, code: str, category: str) -> PlaceName:
    """code와 category는 그 행의 공식 소분류코드와 소분류명이다."""
    half = text(store.translate(HALF_WIDTH))
    name = without_leading_symbols(half)
    cleaned = tuple(
        kind for kind, changed in (("FULL_WIDTH", half != text(store)), ("LEADING_SYMBOL", name != half)) if changed
    )
    if compact(name) in ("", "업소명없음"):
        return PlaceName(name, "NAME_MISSING", cleaned)
    category = compact(category)
    if compact(name) == category and (category.endswith("업") or "/" in category):
        return PlaceName(name, "NAME_IS_CATEGORY", cleaned)
    if "*" in name:
        return PlaceName(name, "NAME_HAS_ASTERISK", cleaned)

    joined = None
    branch = text(branch.translate(HALF_WIDTH))
    if branch:
        name, joined = join(name, branch, code)
    return PlaceName(name, None if len(name) <= MAX_LENGTH else "INVALID_NAME_LENGTH", cleaned, joined)


def review_reasons(name: str) -> list[str]:
    """등록하지만 SUPERADMIN이 확인해야 하는 이유"""
    return ["STARTS_WITH_AMPERSAND"] * name.startswith("&") + ["UNPAIRED_PARENTHESIS"] * bool(unpaired(name))
