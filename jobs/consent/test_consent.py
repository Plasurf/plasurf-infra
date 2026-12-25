import unittest

from consent import MAX_BYTES, Rejected, check_content, parse_args, parse_document

VALID = {"code": "privacy", "version": "2027-01-01", "title": "개인정보 수집 및 이용", "effective_at": "2027-01-01T00:00:00+09:00"}


class ParseDocumentTest(unittest.TestCase):
    def test_accepts_valid_document(self):
        document = parse_document(**VALID | {"title": " 개인정보 수집 및 이용 "})

        self.assertEqual("privacy/2027-01-01.md", document.key)
        self.assertEqual("개인정보 수집 및 이용", document.title)

    def test_compares_version_with_korean_date(self):
        # UTC로는 전날이지만 한국 시간으로는 시행일이다.
        parse_document(**VALID | {"effective_at": "2026-12-31T15:00:00Z"})

    def test_rejects_invalid_input(self):
        cases = {
            "목록에 없는 코드": {"code": "marketing"},
            "대소문자가 다른 코드": {"code": "Privacy"},
            "날짜가 아닌 버전": {"version": "v1"},
            "구분자가 없는 버전": {"version": "20270101"},
            "없는 날짜": {"version": "2027-02-30"},
            "경로를 벗어나는 버전": {"version": "../2027-01-01"},
            "빈 제목": {"title": "  "},
            "줄바꿈이 있는 제목": {"title": "개인\n정보"},
            "읽을 수 없는 적용 시각": {"effective_at": "내일"},
            "시간대가 없는 적용 시각": {"effective_at": "2027-01-01T00:00:00"},
            "한국 날짜가 버전과 다른 적용 시각": {"effective_at": "2027-01-01T15:00:00Z"},
        }
        for name, change in cases.items():
            with self.subTest(name), self.assertRaises(Rejected):
                parse_document(**VALID | change)


class CheckContentTest(unittest.TestCase):
    def test_accepts_utf8_up_to_limit(self):
        check_content("# 약관\n".encode())
        check_content(b"a" * MAX_BYTES)

    def test_rejects_unusable_content(self):
        cases = {"상한 초과": b"a" * (MAX_BYTES + 1), "UTF-8이 아님": "약관".encode("euc-kr"), "빈 파일": b"", "공백뿐인 파일": b" \n"}
        for name, content in cases.items():
            with self.subTest(name), self.assertRaises(Rejected):
                check_content(content)


class ParseArgsTest(unittest.TestCase):
    def test_apply_requires_previewed_hash(self):
        common = ["--code=privacy", "--version=2027-01-01", "--title=t", "--effective-at=2027-01-01T00:00:00+09:00"]

        self.assertEqual("preview", parse_args(["preview", *common]).mode)
        with self.assertRaises(SystemExit):
            parse_args(["apply", *common])


if __name__ == "__main__":
    unittest.main()
