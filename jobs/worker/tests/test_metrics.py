"""실제 마이그레이션과 plasurf_worker 권한, 가짜 수신 서버로 지표 집계와 전송을 확인한다. run.sh가 실행한다."""

import contextlib
import http.server
import io
import json
import os
import threading
import unittest
import uuid
from unittest import mock

import google.auth.credentials
import psycopg
import requests
from google.auth.exceptions import DefaultCredentialsError
from opentelemetry.proto.collector.metrics.v1.metrics_service_pb2 import ExportMetricsServiceRequest

import audit
import expire
import media
import metrics
import purge
import telemetry
import worker
from common import Result, connect

ENV = {"PLASURF_METRICS_ENABLED": "true", "PLASURF_METRICS_PROJECT_ID": "test-project", "PLASURF_METRICS_LOCATION": "asia-northeast3"}
TABLES = "audit_outbox, media_deletion_jobs, account_purge_jobs, media, place_photo_uploads, login_throttles, accounts"


class Receiver(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        self.server.requests.append((self.path, dict(self.headers), self.rfile.read(int(self.headers["Content-Length"]))))
        status, body = self.server.answer
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "/elsewhere")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class MetricsTest(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Receiver)
        self.server.requests, self.server.answer = [], (200, b"")
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        for patch in (
            mock.patch.dict(os.environ, ENV),
            mock.patch.object(telemetry, "URL", f"http://127.0.0.1:{self.server.server_port}/v1/metrics"),
            mock.patch.object(telemetry, "connect", requests.Session),
        ):
            patch.start()
            self.addCleanup(patch.stop)
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("SET session_replication_role = replica")
        self.admin.execute(f"TRUNCATE {TABLES} CASCADE")
        self.addCleanup(self.admin.execute, f"TRUNCATE {TABLES} CASCADE")
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def sent(self):
        """받은 값. (이름, 라벨) -> (값, 단위)"""
        result = {}
        for _, _, body in self.server.requests:
            for resource in ExportMetricsServiceRequest.FromString(body).resource_metrics:
                for scope in resource.scope_metrics:
                    for metric in scope.metrics:
                        self.assertEqual("gauge", metric.WhichOneof("data"))
                        for point in metric.gauge.data_points:
                            labels = tuple(sorted((label.key, label.value.string_value) for label in point.attributes))
                            result[(metric.name, *labels)] = (point.as_double or point.as_int, metric.unit)
        return result

    # 집계

    def test_counts_backlog(self):
        self.admin.execute("""
            INSERT INTO audit_outbox (event_id, event_type, payload, occurred_at, next_attempt_at, published_at) VALUES
                (uuidv7(), 'X', '{}', now() - interval '2 hours', now(), NULL), (uuidv7(), 'X', '{}', now(), now() + interval '1 hour', NULL),
                (uuidv7(), 'X', '{}', now() - interval '9 days', now(), now())""")
        for status, count in (("QUEUED", 1), ("RUNNING", 1), ("RETRY_WAIT", 3), ("COMPLETED", 1)):
            for _ in range(count):
                self.admin.execute("INSERT INTO media_deletion_jobs (id, bucket_code, object_key, status, created_at, updated_at) VALUES (uuidv7(), 'media', 'secret-key', %s, now(), now())", (status,))
            for _ in range(2 if status == "RETRY_WAIT" else 1):
                self.admin.execute("INSERT INTO account_purge_jobs (id, account_id, status, created_at, updated_at) VALUES (uuidv7(), gen_random_uuid(), %s, now(), now())", (status,))
        for status, upload, count in (("PENDING", "-5 minutes -1 second", 4), ("PENDING", "-4 minutes", 1), ("READY", "-1 day", 1)):
            for _ in range(count):
                self.admin.execute(
                    "INSERT INTO media (id, owner_profile_id, storage_key, content_type, size_bytes, status, upload_expires_at, created_at, updated_at)"
                    " VALUES (uuidv7(), gen_random_uuid(), gen_random_uuid(), 'image/webp', 1, %s, now() + %s::interval, now(), now())",
                    (status, upload),
                )
            self.admin.execute(
                "INSERT INTO place_photo_uploads (id, created_by_admin_id, status, upload_expires_at, created_at) VALUES (uuidv7(), gen_random_uuid(), %s, now() + %s::interval, now())",
                (status, upload),
            )

        self.assertEqual(0, worker.main(["metrics"]), self.output.getvalue())

        sent = self.sent()
        age, unit = sent.pop(("plasurf.audit_outbox.oldest_age",))
        self.assertTrue(7200 <= age < 7260 and unit == "s", age)
        self.assertEqual(
            {
                ("plasurf.audit_outbox.unpublished",): (2, "1"),
                ("plasurf.media_deletion_jobs.retry_wait",): (3, "1"),
                ("plasurf.account_purge_jobs.retry_wait",): (2, "1"),
                ("plasurf.media.stuck_pending", ("kind", "MEMBER")): (4, "1"),
                ("plasurf.media.stuck_pending", ("kind", "PLACE")): (1, "1"),
            },
            sent,
        )
        self.assertNotIn("secret", self.output.getvalue())

    def test_sends_zero_when_nothing_is_waiting(self):
        self.assertEqual(0, worker.main(["metrics"]))
        self.assertEqual({0}, {value for value, _ in self.sent().values()})
        self.assertEqual(6, len(self.sent()))

    def test_metrics_job_fails_when_not_sent(self):
        for answer, reason in (((403, b"project 123"), "HTTP_403"), ((200, b"rejected"), "PARTIALLY_REJECTED"), ((302, b""), "HTTP_302")):
            with self.subTest(reason):
                self.server.answer = answer
                self.assertEqual(1, worker.main(["metrics"]))
                self.assertIn(reason, self.output.getvalue())
        self.assertEqual({"/v1/metrics"}, {path for path, _, _ in self.server.requests})
        self.assertNotIn("123", self.output.getvalue())

    def test_metrics_job_needs_settings(self):
        with mock.patch.dict(os.environ, {"PLASURF_METRICS_ENABLED": "false"}):
            self.assertEqual(1, worker.main(["metrics"]))
        with mock.patch.dict(os.environ, {"PLASURF_METRICS_LOCATION": ""}):
            self.assertEqual(1, worker.main(["metrics"]))
        self.assertEqual([], self.server.requests)

    # 전송

    def test_resource_is_the_same_for_every_run(self):
        for _ in range(2):
            worker.main(["metrics"])
        for _, headers, body in self.server.requests:
            self.assertEqual("application/x-protobuf", headers["Content-Type"])
            resource = ExportMetricsServiceRequest.FromString(body).resource_metrics[0].resource
            self.assertEqual(
                {"gcp.project_id": "test-project", "cloud.region": "asia-northeast3", "cloud.platform": "gcp_cloud_run", "service.name": "worker", "service.instance.id": "metrics"},
                {attribute.key: attribute.value.string_value for attribute in resource.attributes},
            )

    def test_missing_credentials_are_reported(self):
        with mock.patch.object(telemetry, "connect", side_effect=DefaultCredentialsError("secret")):
            self.assertEqual("DefaultCredentialsError", telemetry.send("audit", [telemetry.Gauge("x", 1)]))

    def test_token_is_limited_to_writing_metrics(self):
        mock.patch.stopall()
        credentials = mock.create_autospec(google.auth.credentials.Credentials, instance=True)
        with mock.patch("google.auth.default", return_value=(credentials, None)) as default:
            self.assertIs(credentials, telemetry.connect().credentials)
        default.assert_called_once_with(scopes=["https://www.googleapis.com/auth/monitoring.write"])
        self.assertEqual("https://telemetry.googleapis.com/v1/metrics", telemetry.URL)

    # 작업별 실행 결과

    def run_task(self, result, task="audit"):
        with mock.patch.dict(worker.TASKS, {task: lambda connection: result}):
            return worker.main([task])

    def test_reports_each_run(self):
        self.assertEqual(1, self.run_task(Result(succeeded=5, failed=2, limited=True), "purge"))
        sent = self.sent()
        task = ("task", "purge")
        self.assertEqual("s", sent.pop(("plasurf.worker.run.duration", task))[1])
        self.assertEqual({("plasurf.worker.run.succeeded", task): (5, "1"), ("plasurf.worker.run.failed", task): (2, "1"), ("plasurf.worker.run.limit_reached", task): (1, "1")}, sent)

    def test_finished_work_is_not_failed_by_metrics(self):
        self.server.answer = (500, b"")
        self.assertEqual(0, self.run_task(Result(succeeded=1)))
        with mock.patch.object(telemetry, "connect", side_effect=requests.ConnectionError):
            self.assertEqual(0, self.run_task(Result(succeeded=1)))
        self.assertEqual(2, self.output.getvalue().count("지표를 보내지 못했다"))

    def test_sends_nothing_when_disabled(self):
        with mock.patch.dict(os.environ, {"PLASURF_METRICS_ENABLED": ""}):
            self.assertEqual(0, self.run_task(Result(succeeded=1)))
        self.assertEqual([], self.server.requests)

    def test_limit_reached(self):
        """상한만큼 처리했거나 시간이 다 됐을 때만 표시한다."""
        bucket = mock.Mock()
        with connect() as connection:
            idle = [audit.send(connection, bucket), media.remove(connection, {"media": bucket}), purge.purge(connection), expire.clean(connection, {"x": lambda _: 0})]
            timed_out = [
                audit.send(connection, bucket, run_seconds=0), media.remove(connection, {"media": bucket}, run_seconds=0),
                purge.purge(connection, run_seconds=0), expire.clean(connection, {"x": lambda _: 0}, run_seconds=0),
            ]  # fmt: skip
            self.assertEqual([False] * 4, [result.limited for result in idle])
            self.assertEqual([True] * 4, [result.limited for result in timed_out])
            self.admin.execute("INSERT INTO media_deletion_jobs (id, object_key, bucket_code, status, created_at, updated_at) SELECT uuidv7(), 'k', 'media', 'QUEUED', now(), now() FROM generate_series(1, 3)")
            with mock.patch.object(media, "RUN_LIMIT", 2):
                self.assertTrue(media.remove(connection, {"media": bucket}).limited)
                self.assertFalse(media.remove(connection, {"media": bucket}).limited)
            self.admin.execute("INSERT INTO accounts (id, email, status, withdrawal_requested_at, purge_after, created_at, updated_at) SELECT id, id::text, 'PURGING', now(), now(), now(), now() FROM (SELECT uuidv7() AS id FROM generate_series(1, 3))")
            self.admin.execute("INSERT INTO account_purge_jobs (id, account_id, status, created_at, updated_at) SELECT uuidv7(), id, 'QUEUED', now(), now() FROM accounts")
            with mock.patch.object(purge, "RUN_LIMIT", 2):
                self.assertTrue(purge.purge(connection).limited)
                self.assertFalse(purge.purge(connection).limited)


if __name__ == "__main__":
    unittest.main()
