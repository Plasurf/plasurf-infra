import unicodedata
import unittest

import place_name


def build(store, branch="", code="I21201", category="카페"):
    return place_name.build(store, branch, code, category)


class PlaceNameTest(unittest.TestCase):
    def test_cleaning(self):
        for store, expected, cleaned in (
            (" 밥집 ", "밥집", ()),
            ("세븐대치６호점주", "세븐대치6호점주", ("FULL_WIDTH",)),
            ("본죽＆비빔밥", "본죽&비빔밥", ("FULL_WIDTH",)),
            ("～！", "~!", ("FULL_WIDTH",)),
            ("가\u3000나", "가 나", ("FULL_WIDTH",)),
            ("\u3000가게", "가게", ()),
            ("_네일그라프", "네일그라프", ("LEADING_SYMBOL",)),
            ("－현대자동차", "현대자동차", ("FULL_WIDTH", "LEADING_SYMBOL")),
            ("_ -(가게", "가게", ("LEADING_SYMBOL",)),
            ("(가게(본점)", "가게(본점)", ("LEADING_SYMBOL",)),
            ("(쉼)", "(쉼)", ()),
            ("(쉼)가게(", "(쉼)가게(", ()),
            ("브레드_히어_", "브레드_히어_", ()),
            ("공릉볼링센타;공릉카페", "공릉볼링센타;공릉카페", ()),
            (unicodedata.normalize("NFD", "가게"), "가게", ()),
            ("\u00a0가게", "\u00a0가게", ()),
        ):
            with self.subTest(store):
                self.assertEqual(build(store), (expected, None, cleaned, None))

    def test_held(self):
        for store, category, reason in (
            (" ", "카페", "NAME_MISSING"),
            ("_", "카페", "NAME_MISSING"),
            ("업소명없음", "카페", "NAME_MISSING"),
            ("업소명 없음", "카페", "NAME_MISSING"),
            ("기타의류소매업", "기타 의류 소매업", "NAME_IS_CATEGORY"),
            ("기타 의류 소매업", "기타 의류 소매업", "NAME_IS_CATEGORY"),
            ("백반／한정식", "백반/한정식", "NAME_IS_CATEGORY"),
            ("파쇼*빅파이브", "카페", "NAME_HAS_ASTERISK"),
            ("파쇼＊빅파이브", "카페", "NAME_HAS_ASTERISK"),
            # 실제 상호일 수 있는 이름
            ("이름없는파스타", "파스타/스테이크", None),
            ("펜션", "펜션", None),
            ("약국", "약국", None),
            ("기타의류소매업", "카페", None),
            ("이신희공유숙박업", "펜션", None),
        ):
            with self.subTest(store=store, category=category):
                self.assertEqual(build(store, category=category).held, reason)

    def test_branch(self):
        golf = {"code": "R10311", "category": "골프 연습장"}
        for store, branch, options, expected, kind in (
            ("레드텅서래", "마을점", {}, "레드텅서래마을점", "JOINED_BRANCH"),
            ("염색편의점", " 종암점 ", {}, "염색편의점종암점", "JOINED_BRANCH"),
            ("세븐대치", "６호점", {}, "세븐대치6호점", "JOINED_BRANCH"),
            ("스타벅스", "방배역점", {}, "스타벅스방배역점", "JOINED_BRANCH"),
            ("스타벅스", "여의도KBS R", {}, "스타벅스여의도KBS R", "JOINED_STARBUCKS"),
            ("신안", "골프연습장", golf, "신안골프연습장", "JOINED_GOLF_RANGE"),
            ("그린", "골프연습장", {}, "그린", "SKIPPED_UNKNOWN_POSITION"),
            ("더치앤빈점", "역삼역", {}, "더치앤빈점", "SKIPPED_UNKNOWN_POSITION"),
            ("페타", "코리아", {}, "페타", "SKIPPED_UNKNOWN_POSITION"),
            ("농민2호점", "본점", {}, "농민2호점", "SKIPPED_OTHER_BRANCH_IN_NAME"),
            ("크린토피아일원점", "일원점", {}, "크린토피아일원점", "SKIPPED_ALREADY_IN_NAME"),
            ("라라코스트목동행복한", "백화점", {}, "라라코스트목동행복한", "SKIPPED_BUSINESS_WORD"),
            ("동태", "전문점", {}, "동태", "SKIPPED_BUSINESS_WORD"),
            ("가게", " ", {}, "가게", None),
        ):
            with self.subTest(store=store, branch=branch):
                self.assertEqual(build(store, branch, **options), (expected, None, build(store).cleaned, kind))

    def test_every_business_word_is_not_a_branch(self):
        for word in ("편의점", "전문점", "백화점", "음식점", "주점", "서점", "상점", "제과점", "할인점", "매점"):
            with self.subTest(word):
                self.assertEqual(build(f"가{word}", "강남점").value, f"가{word}강남점")

    def test_length_is_checked_after_joining(self):
        self.assertIsNone(build("🍜" * 100).held)
        self.assertIsNone(build(unicodedata.normalize("NFD", "각" * 100)).held)
        self.assertIsNone(build("가" * 97, "강남점").held)
        self.assertEqual(build("가" * 98, "강남점").held, "INVALID_NAME_LENGTH")

    def test_review(self):
        for name, expected in {
            "&지헤어": ["STARTS_WITH_AMPERSAND"], "헤어위로(영": ["UNPAIRED_PARENTHESIS"], "목비)": ["UNPAIRED_PARENTHESIS"],
            "가)나(다": ["UNPAIRED_PARENTHESIS"], "&가(": ["STARTS_WITH_AMPERSAND", "UNPAIRED_PARENTHESIS"],
            "가&나": [], "가(나)(다(라))": [], "몽그리다:": [],
        }.items():  # fmt: skip
            with self.subTest(name):
                self.assertEqual(place_name.review_reasons(name), expected)
