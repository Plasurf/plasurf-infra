"""실제 마이그레이션과 plasurf_worker 권한, 가짜 SGIS 서버로 행정구역 조회를 확인한다. run.sh가 실행한다."""

import contextlib
import http.server
import io
import json
import os
import threading
import time
import unittest
import urllib.parse
import uuid
from datetime import timedelta
from unittest import mock

import psycopg

import sgis
import worker
from common import connect

ENV = {"SGIS_CONSUMER_KEY": "test-key", "SGIS_CONSUMER_SECRET": "test-secret", "SGIS_DAILY_CAP": "1000"}
AREA = {"sido_nm": "부산광역시", "sido_cd": "21", "sgg_nm": "수영구", "sgg_cd": "150", "emdong_nm": "광안2동", "emdong_cd": "560"}
OK = {"errCd": 0, "errMsg": "Success", "result": [AREA]}
TOKEN = {"errCd": 0, "errMsg": "Success", "result": {"accessToken": "test-token", "accessTimeout": "1"}}


class Server(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        name = url.path.rsplit("/", 1)[1]
        self.server.calls.append((name, query, time.monotonic()))
        answer = self.server.token if name == "authentication.json" else self.server.answer
        if callable(answer):
            answer = answer(query)
        status, body = answer if isinstance(answer, tuple) else (200, answer)
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "/elsewhere/other.json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        with contextlib.suppress(OSError):
            self.wfile.write(body)

    def log_message(self, *args):
        pass


class SgisTest(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server)
        self.server.calls, self.server.token, self.server.answer = [], TOKEN, OK
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        for patch in (
            mock.patch.dict(os.environ, ENV),
            mock.patch.object(sgis, "BASE_URL", f"http://127.0.0.1:{self.server.server_port}/OpenAPI3/"),
            mock.patch.object(sgis, "CALL_INTERVAL", 0),
        ):
            patch.start()
            self.addCleanup(patch.stop)
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("TRUNCATE places, sgis_daily_usage CASCADE")
        self.addCleanup(self.admin.execute, "TRUNCATE places, sgis_daily_usage CASCADE")
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def place(self, latitude=35.1, longitude=129.1, admin=None, created="-1 day", names=("CSV시", "CSV구", "CSV동"), code=None):
        return self.admin.execute(
            "INSERT INTO places (id, name, latitude, longitude, admin_location_changed_at, sido, sigungu, eupmyeondong, sigungu_code, created_at, updated_at)"
            " VALUES (%s, '바다', %s, %s, now() + %s::interval, %s, %s, %s, %s, now() + %s::interval, '2026-01-01') RETURNING id",
            (uuid.uuid4(), latitude, longitude, admin, *names, code, created),
        ).fetchone()[0]

    def one(self, query, *parameters):
        row = self.admin.execute(query, parameters).fetchone()
        return row[0] if row and len(row) == 1 else row

    def region(self, place):
        return self.one("SELECT sido, sigungu, eupmyeondong, sigungu_code FROM places WHERE id = %s", place)

    def state(self, place):
        return self.one("SELECT status, attempt_count, last_error_code FROM place_region_lookups WHERE place_id = %s", place)

    def usage(self):
        return self.one("SELECT call_count, stop_reason, stopped_at IS NOT NULL FROM sgis_daily_usage WHERE usage_date = (now() AT TIME ZONE 'Asia/Seoul')::date")

    def lookups(self):
        return [query for name, query, _ in self.server.calls if name == "rgeocodewgs84.json"]

    def main(self, status=0):
        self.assertEqual(status, worker.main(["sgis"]), self.output.getvalue())

    def due_now(self):
        self.admin.execute("UPDATE place_region_lookups SET next_attempt_at = now() WHERE next_attempt_at IS NOT NULL")

    # 결과별 처리

    def test_confirmed(self):
        place = self.place(latitude=33.00001, longitude=126.5)
        self.main()
        self.assertEqual(("부산광역시", "수영구", "광안2동", "21150"), self.region(place))
        self.assertIsNone(self.state(place))
        self.assertEqual([{"accessToken": "test-token", "x_coor": "126.5", "y_coor": "33.00001", "addr_type": "20"}], self.lookups())
        self.assertEqual({"consumer_key": "test-key", "consumer_secret": "test-secret"}, self.server.calls[0][1])
        self.assertEqual((2, None, False), self.usage())
        self.assertEqual((1, True), self.one("SELECT edit_version, updated_at = '2026-01-01' FROM places"))
        self.main()
        self.assertEqual(1, len(self.lookups()))

    def test_coordinates_never_use_exponents(self):
        self.assertEqual(["0.00001", "-126.123456789012", "33", "0"], [sgis.plain(v) for v in (1e-05, -126.123456789012, 33.0, 0.0)])

    def test_no_code(self):
        cases = {
            "결과 없음": ({"errCd": -100, "errMsg": "x"}, ("CSV시", "CSV구", "CSV동", None)),
            "빈 결과": ({"errCd": 0, "result": []}, ("CSV시", "CSV구", "CSV동", None)),
            "이름만": ({"errCd": 0, "result": [{"sido_nm": "제주", "sido_cd": "39", "sgg_nm": " "}]}, ("제주", None, None, None)),
        }
        for name, (answer, region) in cases.items():
            with self.subTest(name):
                self.server.answer = answer
                place = self.place()
                self.main()
                self.assertEqual(region, self.region(place))
                self.assertEqual(("NO_CODE", 1, None), self.state(place))
        calls = len(self.lookups())
        self.main()
        self.assertEqual(calls, len(self.lookups()))
        # 운영자가 상태 행을 지우면 다시 조회한다.
        self.admin.execute("DELETE FROM place_region_lookups WHERE place_id = %s", (place,))
        self.server.answer = OK
        self.main()
        self.assertEqual("21150", self.region(place)[3])

    def test_code_without_names_keeps_names(self):
        self.server.answer = {"errCd": 0, "result": [{"sido_cd": "21", "sgg_cd": "150"}]}
        place = self.place()
        self.main()
        self.assertEqual(("CSV시", "CSV구", "CSV동", "21150"), self.region(place))

    def test_retries_then_waits_for_operator(self):
        self.server.answer = (503, b"")
        place = self.place()
        for attempt, delay in enumerate((timedelta(minutes=15), timedelta(hours=1), timedelta(hours=6), timedelta(hours=24)), 1):
            self.main()
            self.assertEqual(("RETRY_WAIT", attempt, "HTTP_503"), self.state(place))
            self.assertEqual(delay, self.one("SELECT next_attempt_at - updated_at FROM place_region_lookups"))
            self.main()
            self.assertEqual(attempt, len(self.lookups()))
            self.due_now()
        self.main()
        self.assertEqual(("FAILED", 5, "HTTP_503"), self.state(place))
        self.main()
        self.assertEqual(5, len(self.lookups()))
        self.assertEqual(("CSV시", "CSV구", "CSV동", None), self.region(place))

    def test_success_after_retry(self):
        place = self.place()
        self.server.answer = (500, b"")
        self.main()
        self.due_now()
        self.server.answer = {"errCd": -100}
        self.main()
        self.assertEqual(("NO_CODE", 2, None), self.state(place))

    def test_timeout_and_network(self):
        place = self.place()
        self.server.answer = lambda query: time.sleep(0.5) or OK
        with mock.patch.object(sgis, "CALL_TIMEOUT", 0.2):
            self.main()
        self.assertEqual(("RETRY_WAIT", 1, "TIMEOUT"), self.state(place))
        self.due_now()
        self.server.answer = lambda query: self.server.shutdown_request(self.server.last) or OK
        real = self.server.process_request
        self.server.process_request = lambda request, address: (setattr(self.server, "last", request), real(request, address))
        self.main()
        self.assertEqual(("RETRY_WAIT", 2, "NETWORK"), self.state(place))

    # 멈추는 오류

    def test_unknown_errors_stop_the_run(self):
        answers = [{"errCd": -999}, {"errCd": "0", "result": [AREA]}, b"<html>", {"errCd": 0}, (302, b""), {"errCd": 0, "result": ["x"]}]
        self.server.answer = lambda query: answers[len(self.lookups()) - 1]
        places = [self.place(created=f"-{9 - i} days") for i in range(7)]
        self.main(1)
        codes = ["SGIS_-999", "INVALID_RESPONSE", "INVALID_RESPONSE", "INVALID_RESPONSE", "HTTP_302"]
        self.assertEqual([("RETRY_WAIT", 1, code) for code in codes] + [None, None], [self.state(place) for place in places])
        self.assertEqual((6, None, False), self.usage())
        self.assertNotIn("other.json", [name for name, _, _ in self.server.calls])

    def test_unknown_errors_must_be_consecutive(self):
        self.server.answer = lambda query: OK if len(self.lookups()) == 5 else {"errCd": -999}
        for _ in range(9):
            self.place()
        self.main()
        self.assertEqual(9, len(self.lookups()))

    def test_access_errors_stop_without_counting_attempts(self):
        place = self.place()
        self.place()
        for answer in ({"errCd": -401}, (401, b""), (403, b"")):
            with self.subTest(answer):
                self.server.calls.clear()
                self.server.answer = answer
                self.main(1)
                self.assertEqual(1, len(self.lookups()))
                self.assertIsNone(self.state(place))
                self.assertEqual(("AUTH_OR_CONFIG", True), self.usage()[1:])
        # 어제 멈췄더라도 다음 실행은 토큰부터 다시 확인하고, 정상 응답을 받으면 사유를 비운다.
        self.admin.execute("UPDATE sgis_daily_usage SET usage_date = usage_date - 1")
        self.server.answer = OK
        self.main()
        self.assertEqual("21150", self.region(place)[3])
        self.assertEqual(0, self.one("SELECT count(*) FROM sgis_daily_usage WHERE stop_reason IS NOT NULL OR stopped_at IS NOT NULL"))

    def test_token_failures(self):
        place = self.place()
        for answer, reason in (({"errCd": -401}, "AUTH_OR_CONFIG"), ({"errCd": 0, "result": {}}, "AUTH_OR_CONFIG"), ({"errCd": 0, "result": []}, "AUTH_OR_CONFIG"), ((503, b""), None)):
            with self.subTest(answer):
                self.admin.execute("TRUNCATE sgis_daily_usage")
                self.server.token = answer
                self.main(1)
                self.assertEqual((1, reason, reason is not None), self.usage())
        self.assertEqual([], self.lookups())
        self.assertIsNone(self.state(place))

    def test_provider_limit(self):
        place = self.place()
        self.place()
        self.server.answer = {"errCd": -777}
        with mock.patch.object(sgis, "PROVIDER_LIMIT_CODES", frozenset({-777})):
            self.main()
        self.assertEqual((2, "PROVIDER_LIMIT", True), self.usage())
        self.assertIsNone(self.state(place))
        self.main()
        self.assertEqual(2, len(self.server.calls))

    def test_daily_cap_is_shared_and_resumes_next_day(self):
        for _ in range(4):
            self.place()
        with mock.patch.dict(os.environ, {"SGIS_DAILY_CAP": "3"}):
            self.main()
            self.assertEqual((3, "DAILY_CAP", True), self.usage())
            stopped = self.one("SELECT stopped_at FROM sgis_daily_usage")
            self.main()
            self.assertEqual(3, len(self.server.calls))
            self.assertEqual(stopped, self.one("SELECT stopped_at FROM sgis_daily_usage"))
            self.admin.execute("UPDATE sgis_daily_usage SET usage_date = usage_date - 1")
            self.main()
        self.assertEqual(0, self.one("SELECT count(*) FROM places WHERE sigungu_code IS NULL"))
        self.assertEqual((3, None, False), self.usage())

    def test_stop_is_recorded_on_the_day_of_the_call(self):
        self.place()

        def midnight(query):
            self.admin.execute("UPDATE sgis_daily_usage SET usage_date = usage_date - 1")
            return {"errCd": -401}

        self.server.answer = midnight
        with mock.patch.object(sgis, "COUNT_CALL", sgis.COUNT_CALL.replace("RETURNING usage_date", "RETURNING usage_date - 1")):
            self.main(1)
        self.assertEqual("AUTH_OR_CONFIG", self.one("SELECT stop_reason FROM sgis_daily_usage"))

    # 대상과 순서

    def test_admin_changes_come_first(self):
        self.place(longitude=1, created="-9 days")
        self.place(longitude=2, created="-2 days", admin="-1 hour")
        self.place(longitude=3, created="-3 days", admin="-1 minute")
        self.place(longitude=4, created="-10 days")
        self.place(longitude=5, code="11010")
        self.main()
        self.assertEqual(["3", "2", "4", "1"], [query["x_coor"] for query in self.lookups()])

    def test_changed_location_starts_over(self):
        self.server.answer = (503, b"")
        place = self.place()
        for change in ("latitude = 34", "longitude = 128", "admin_location_changed_at = now()"):
            with self.subTest(change):
                self.main()
                self.due_now()
                self.main()
                self.assertEqual(2, self.state(place)[1])
                self.admin.execute(f"UPDATE places SET {change}")
                self.main()
                self.assertEqual(("RETRY_WAIT", 1, "HTTP_503"), self.state(place))
                self.assertTrue(self.one("SELECT l.created_at = l.updated_at AND l.latitude = p.latitude AND l.longitude = p.longitude AND l.admin_location_changed_at IS NOT DISTINCT FROM p.admin_location_changed_at FROM place_region_lookups l JOIN places p ON p.id = l.place_id"))
                self.admin.execute("TRUNCATE place_region_lookups")

    def test_change_during_lookup_is_not_overwritten(self):
        for change in ("latitude = 34", "longitude = 128", "admin_location_changed_at = now()", "sigungu_code = '11010'"):
            for answer in (OK, {"errCd": -100}, (503, b"")):
                with self.subTest(change=change, answer=answer):
                    self.admin.execute("TRUNCATE places CASCADE")
                    place = self.place()
                    self.server.answer = lambda query, change=change, answer=answer: self.admin.execute(f"UPDATE places SET {change}") and answer
                    self.main()
                    self.assertEqual("CSV시", self.region(place)[0])
                    self.assertIn(self.region(place)[3], (None, "11010"))
                    self.assertIsNone(self.state(place))

    def test_locked_place_is_left_for_next_run(self):
        first, second = self.place(created="-2 days"), self.place()
        with psycopg.connect(os.environ["ADMIN_DB_URL"]) as editor:
            editor.execute("SELECT 1 FROM places WHERE id = %s FOR UPDATE", (first,))
            self.main()
        self.assertEqual([None, "21150"], [self.region(first)[3], self.region(second)[3]])
        self.main()
        self.assertEqual("21150", self.region(first)[3])

    # 실행 한도

    def test_run_limit(self):
        for _ in range(3):
            self.place()
        with mock.patch.object(sgis, "RUN_LIMIT", 2):
            self.main()
            self.assertEqual(2, len(self.lookups()))
            self.assertIn('"limitReached": true', self.output.getvalue())
            self.main()
        self.assertEqual(3, len(self.lookups()))

    def test_time_limit(self):
        self.place()
        with connect() as connection, sgis.requests.Session() as session:
            result = sgis.look_up(connection, sgis.Client(connection, session, "k", "s", 10), run_seconds=0)
        self.assertTrue(result.limited)
        self.assertEqual([], self.lookups())

    def test_one_call_per_interval(self):
        for _ in range(3):
            self.place()
        with mock.patch.object(sgis, "CALL_INTERVAL", 0.3):
            self.main()
        times = [at for _, _, at in self.server.calls]
        self.assertEqual(4, len(times))
        self.assertTrue(all(b - a > 0.27 for a, b in zip(times, times[1:])), times)

    def test_overlapping_run_is_skipped(self):
        self.place()
        with connect() as running:
            running.execute(sgis.RUN_LOCK)
            self.main()
            self.assertEqual([], self.server.calls)
        self.main()
        self.assertEqual(1, len(self.lookups()))

    def test_nothing_to_do_makes_no_call(self):
        self.place(code="11010")
        self.main()
        self.assertEqual([], self.server.calls)

    # 설정과 로그

    def test_settings_are_required(self):
        self.place()
        for name, value in (("SGIS_CONSUMER_KEY", ""), ("SGIS_CONSUMER_SECRET", ""), ("SGIS_DAILY_CAP", ""), ("SGIS_DAILY_CAP", "0"), ("SGIS_DAILY_CAP", "x")):
            with self.subTest(name=name, value=value), mock.patch.dict(os.environ, {name: value}):
                self.main(1)
        self.assertEqual([], self.server.calls)

    def test_secrets_are_not_logged_or_stored(self):
        self.place()
        self.server.answer = (500, b"test-secret")
        self.main()
        self.server.shutdown()
        self.server.server_close()
        self.due_now()
        self.main(1)
        stored = str(self.admin.execute("SELECT l::text FROM place_region_lookups l").fetchall())
        for value in ("test-key", "test-secret", "test-token", "129.1", "127.0.0.1"):
            self.assertNotIn(value, self.output.getvalue())
        self.assertNotIn("test-", stored)

    def test_failures_are_reported_as_metrics(self):
        self.place()
        self.server.answer = (503, b"")
        with mock.patch.object(worker.telemetry, "enabled", return_value=True), mock.patch.object(worker.telemetry, "send", return_value=None) as send:
            self.main()
        values = {gauge.name: gauge.value for gauge in send.call_args.args[1]}
        self.assertEqual((0, 1), (values["plasurf.worker.run.succeeded"], values["plasurf.worker.run.failed"]))


if __name__ == "__main__":
    unittest.main()
