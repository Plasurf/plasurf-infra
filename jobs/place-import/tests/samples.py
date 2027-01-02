"""테스트에 쓰는 작은 상가 목록과 업종 코드표"""

import csv
import dataclasses
import io
from collections import Counter

import place_import
import source

MAPPING = source.load_mapping(place_import.MAPPING_PATH)


def row(number: str, code: str = "I21201", district: str = "11110", **values) -> dict:
    return {
        "상가업소번호": number, "상호명": "가게", "지점명": "", "상권업종소분류코드": code,
        "상권업종소분류명": MAPPING.names.get(code, "그 외"), "시도코드": "11", "시도명": "서울특별시",
        "시군구코드": district, "시군구명": source.DISTRICTS.get(district, ""), "행정동명": "청운동",
        "지번주소": "서울특별시 종로구 청운동 1", "도로명주소": "서울특별시 종로구 자하문로 1", "층정보": "1",
        "경도": "126.97", "위도": "37.58", **values,
    }  # fmt: skip


def base() -> list[dict]:
    """자치구마다 한 행씩, 업종 매핑의 코드를 차례로 쓴다."""
    codes = list(MAPPING.categories)
    return [row(f"BASE{i}", codes[i], district) for i, district in enumerate(source.DISTRICTS)]


def stores(rows: list[dict]) -> bytes:
    out = io.StringIO(newline="")
    writer = csv.DictWriter(out, fieldnames=list(row("")), quoting=csv.QUOTE_ALL)
    writer.writeheader()
    writer.writerows(rows)
    return out.getvalue().encode()


def codes(encoding: str = "cp949", **changes) -> bytes:
    lines = ["대분류코드,대분류명,중분류코드,중분류명,소분류코드,소분류명"]
    lines += [f"X,x,X1,x1,{code},{name}" for code, name in {**MAPPING.names, **changes}.items()]
    return "\r\n".join(lines).encode(encoding)


def mapping_for(rows: list[dict]) -> source.Mapping:
    """행 수와 후보 수의 기준을 이 행들에 맞춘 매핑. 장소명 건수는 따로 시험하므로 비운다."""
    found = Counter(MAPPING.categories[r["상권업종소분류코드"]] for r in rows if r["상권업종소분류코드"] in MAPPING.categories)
    expected = {category: found[category] for category in MAPPING.expected_candidates}
    return dataclasses.replace(MAPPING, expected_rows=len(rows), expected_candidates=expected, expected_names={})
