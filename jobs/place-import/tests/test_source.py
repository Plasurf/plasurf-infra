import dataclasses
import io
import unicodedata
import unittest
from collections import Counter

import samples
import source
from samples import MAPPING, base, codes, mapping_for, row, stores


def scan(rows, mapping=None, code_table=None):
    return source.scan_stores(io.BytesIO(stores(rows)), source.read_codes(code_table or codes()), mapping or mapping_for(rows))


class MappingTest(unittest.TestCase):
    def test_matches_policy(self):
        """plasurf-docs design/place-import/semas.md "서울 후보 행 수"와 "초기 카테고리와 기본 아이콘\""""
        self.assertEqual(
            Counter(MAPPING.categories.values()),
            {"restaurant": 34, "cafe": 4, "bar": 3, "shopping": 19, "services": 8, "culture": 4, "sports": 5, "travel": 5, "health": 3, "education": 4},
        )
        self.assertEqual(len(MAPPING.categories), 89)
        self.assertEqual(sum(MAPPING.expected_candidates.values()), 300_727)
        self.assertEqual(len(MAPPING.icons), 11)
        held = ("NAME_MISSING", "NAME_IS_CATEGORY", "NAME_HAS_ASTERISK", "INVALID_NAME_LENGTH")
        self.assertEqual(sum(MAPPING.expected_names[kind] for kind in held), 411)
        self.assertEqual(sum(count for kind, count in MAPPING.expected_names.items() if kind.startswith("JOINED_")), 37_160)
        self.assertEqual(set(MAPPING.expected_candidates), set(MAPPING.icons) - {"other"})
        self.assertFalse(set(MAPPING.excluded) & set(MAPPING.categories))


class ValueTest(unittest.TestCase):
    def test_floor(self):
        cases = {
            "1": ("1층", None), "01": ("1층", None), "63": ("63층", None), "B1": ("B1", None), " 2 ": ("2층", None),
            "": (None, None), " ": (None, None), "지": (None, "지"), "반지층": (None, "반지층"), "0": (None, "9"), "00": (None, "99"),
            "101": (None, "999"), "B103": (None, "B999"), "B0": (None, "B9"), "1-2": (None, "9-9"), "１": (None, "１"),
        }  # fmt: skip
        for value, expected in cases.items():
            with self.subTest(value):
                self.assertEqual(source.floor(value), expected)

    def test_address(self):
        self.assertEqual(source.address("\u00a0서울\u00a0 \t종로구\u3000"), "서울 종로구")
        self.assertEqual(source.address(unicodedata.normalize("NFD", "서울")), "서울")
        self.assertEqual(source.address("가\x1c나"), "가\x1c나")
        self.assertIsNone(source.address(" \u00a0 "))

    def test_name_keeps_inner_and_no_break_space(self):
        self.assertEqual(source.text("\u3000 가  게\n"), "가  게")
        self.assertEqual(source.text("\u00a0가게"), "\u00a0가게")
        self.assertEqual(source.text(unicodedata.normalize("NFD", "가게")), "가게")

    def test_coordinate(self):
        for value in ("", "abc", "nan", "inf", "37.5", "129.0"):
            with self.subTest(value):
                self.assertIsNone(source.coordinate(value, source.LONGITUDE))
        self.assertEqual(source.coordinate("126.97", source.LONGITUDE), 126.97)

    def test_codes_encoding(self):
        for encoding in ("cp949", "utf-8", "utf-8-sig"):
            with self.subTest(encoding):
                self.assertEqual(source.read_codes(codes(encoding)), MAPPING.names)
        with self.assertRaisesRegex(source.SourceError, "소분류명"):
            source.read_codes(b"a,b\n1,2")
        with self.assertRaisesRegex(source.SourceError, "인코딩"):
            source.read_codes(b"\xff\xff\xff")


class ScanTest(unittest.TestCase):
    def test_fields(self):
        result = scan(base() + [row("A1", "I20101", 상호명=" 밥집 ", 도로명주소="", 층정보="B1", 행정동명=" ")])
        self.assertEqual(result.issues, [])
        self.assertEqual(
            result.places[-1],
            source.Place("A1", "밥집", None, "서울특별시 종로구 청운동 1", "B1", "서울특별시", "종로구", None, 126.97, 37.58, "I20101"),
        )
        self.assertEqual(result.district_rows["11110"], 2)
        self.assertEqual(result.district_candidates["11110"], 2)

    def test_held_rows(self):
        cases = {
            "MISSING_EXTERNAL_ID": row(" "),
            "NAME_MISSING": row("H1", 상호명=" "),
            "NAME_IS_CATEGORY": row("H4", "G20905", 상호명="기타의류소매업"),
            "INVALID_NAME_LENGTH": row("H5", 상호명="가" * 101),
            "INVALID_COORDINATE": row("H2", 경도="37.58", 위도="126.97"),
            "UNSTORABLE_CHARACTER": row("H3", 지번주소="가\0나"),
        }
        for reason, bad in cases.items():
            with self.subTest(reason):
                result = scan([*base(), bad])
                self.assertEqual(result.held, [(bad["상가업소번호"].strip(), reason)])
                self.assertEqual(len(result.places), 25)
                self.assertEqual(result.issues, [])

    def test_names(self):
        rows = [
            *base(),
            row("A", 상호명="업소명없음", 지점명="강남점"),
            row("B", 상호명="_레드텅서래", 지점명="마을점"),
            row("C", "R10311", 상호명="＆신안", 지점명="골프연습장"),
            row("D", 상호명="더치앤빈점(", 지점명="역삼역"),
        ]
        counts = {
            "NAME_MISSING": 1, "JOINED_BRANCH": 1, "JOINED_GOLF_RANGE": 1, "SKIPPED_UNKNOWN_POSITION": 1, "FULL_WIDTH": 1, "LEADING_SYMBOL": 1,
        }  # fmt: skip
        result = scan(rows, dataclasses.replace(mapping_for(rows), expected_names={**counts, "NAME_HAS_ASTERISK": 0}))
        self.assertEqual(result.issues, [])
        self.assertEqual(result.names, counts)
        self.assertEqual([p.name for p in result.places[-3:]], ["레드텅서래마을점", "&신안골프연습장", "더치앤빈점("])
        self.assertEqual(result.review, [("C", "STARTS_WITH_AMPERSAND"), ("D", "UNPAIRED_PARENTHESIS")])
        self.assertRegex("\n".join(scan(rows, dataclasses.replace(mapping_for(rows), expected_names={"NAME_MISSING": 2})).issues), "NAME_MISSING 행 수가 다르다: 기준 2, 실제 1")

    def test_excluded_and_unmapped(self):
        result = scan([*base(), row("A", "I21102"), row("B", "L10203"), row("C", "Z99999"), row("D", "")])
        self.assertEqual(result.excluded, {"I21102": 1, "L10203": 1})
        self.assertEqual(result.unmapped, {"Z99999": 1, "": 1})
        self.assertEqual((result.held, len(result.places)), ([], 25))

    def test_unreadable_floor_does_not_hold(self):
        result = scan([*base(), row("A", 층정보="지"), row("B", 층정보="101")])
        self.assertEqual(result.unreadable_floors, {"지": 1, "999": 1})
        self.assertEqual([p.detail_location for p in result.places[-2:]], [None, None])

    def test_duplicates(self):
        same = scan([*base(), row("A"), row("A", 지점명="쓰지 않는 값"), row("A")])
        self.assertEqual((len(same.places), same.duplicates, same.held), (26, 2, []))

        for name, other in {"이름": row("A", 상호명="다른"), "지점명": row("A", 지점명="강남점"), "업종": row("A", "I20101"), "보류": row("A", 위도="0")}.items():
            with self.subTest(name):
                result = scan([*base(), row("A"), other, row("A")])
                self.assertEqual(result.held, [("A", "CONFLICTING_DUPLICATE")] * 3)
                self.assertEqual(len(result.places), 25)
        # 매핑하지 않은 업종의 행과 번호가 겹쳐도 어느 쪽이 맞는지 알 수 없다.
        for rows in ([row("A"), row("A", "Z99999")], [row("A", "Z99999"), row("A")]):
            self.assertEqual(scan([*base(), *rows]).held, [("A", "CONFLICTING_DUPLICATE")])

    def test_input_issues(self):
        rows = base()
        cases = {
            "원천 행 수": (rows + [row("A", "Z99999")], mapping_for(rows), None),
            "cafe 후보 수": (rows + [row("A")], mapping_for(rows + [row("A", "I20101")]), None),
            "서울 25개 구가 아닌": (rows + [row("A", 시도코드="26")], None, None),
            "25개 구가 아닌": (rows + [row("A", district="11999")], None, None),
            "행이 없는 자치구": (rows[:-1], None, None),
            "공식 코드표와 다르다": (rows, None, codes(I21201="커피")),
            "상가 목록과 다르다": (rows + [row("A", 상권업종소분류명="커피")], None, None),
        }
        for message, (data, mapping, table) in cases.items():
            with self.subTest(message):
                self.assertRegex("\n".join(scan(data, mapping, table).issues), message)

    def test_broken_file(self):
        good = samples.stores(base())
        for message, content in {
            "열이 없다": good.replace("층정보".encode(), b"x"),
            "열 개수": good + b'"a","b"\r\n',
            "UTF-8": good + b"\xff",
            "읽을 수 없다": good + b'"a',
        }.items():
            with self.subTest(message), self.assertRaisesRegex(source.SourceError, message):
                source.scan_stores(io.BytesIO(content), {}, MAPPING)
