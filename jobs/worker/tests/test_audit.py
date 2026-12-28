"""실제 마이그레이션과 plasurf_worker 권한, 가짜 저장소로 감사 전송을 확인한다. run.sh가 실행한다."""

import contextlib
import io
import json
import os
import unittest
import uuid
from unittest import mock

import psycopg
from google.api_core.exceptions import ServiceUnavailable
from google.cloud import storage

import audit
import worker
from common import connect

BUCKET = os.environ["AUDIT_BUCKET"]
PAYLOAD = {"schemaVersion": 1, "actor": {"type": "SYSTEM", "id": None}, "details": {"사유": "한글"}}


class AuditTest(unittest.TestCase):
    def setUp(self):
        # 이벤트 등록과 확인은 관리자 계정으로 하고, 전송은 worker 계정으로 한다.
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("TRUNCATE audit_outbox")
        self.connection = connect()
        self.addCleanup(self.connection.close)
        self.bucket = storage.Client().bucket(BUCKET)
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def add(self, count=1, occurred_at="2026-12-24 00:55:56+09", **columns):
        ids = [uuid.uuid4() for _ in range(count)]
        for event_id in ids:
            self.admin.execute(
                "INSERT INTO audit_outbox (event_id, event_type, payload, occurred_at, next_attempt_at)"
                " VALUES (%s, 'ACCOUNT_PURGED', %s, %s, now())",
                (event_id, json.dumps(PAYLOAD), occurred_at),
            )
            for name, value in columns.items():
                self.admin.execute(f"UPDATE audit_outbox SET {name} = {value} WHERE event_id = %s", (event_id,))
        return ids

    def row(self, event_id):
        return self.admin.execute(
            "SELECT published_at IS NOT NULL, attempt_count, lease_until, claim_token,"
            " round(extract(epoch FROM next_attempt_at - now()) / 60)::int FROM audit_outbox WHERE event_id = %s",
            (event_id,),
        ).fetchone()

    def stored(self, event_id):
        return self.bucket.get_blob(str(event_id))

    def test_stores_event_and_marks_published(self):
        [event_id] = self.add()

        result = audit.send(self.connection, self.bucket)

        self.assertEqual((1, 0, 0), (result.succeeded, result.failed, result.lost))
        self.assertEqual((True, 1, None, None), self.row(event_id)[:4])
        blob = self.stored(event_id)
        self.assertEqual("application/json", blob.content_type)
        self.assertEqual(
            {"eventId": str(event_id), "eventType": "ACCOUNT_PURGED", "occurredAt": "2026-12-23T15:55:56Z", "payload": PAYLOAD},
            json.loads(blob.download_as_bytes()),
        )

    def test_existing_object_is_kept_and_counts_as_published(self):
        # 저장한 직후 중단돼 완료를 기록하지 못한 경우
        [event_id] = self.add()
        self.bucket.blob(str(event_id)).upload_from_string(b"first")

        result = audit.send(self.connection, self.bucket)

        self.assertEqual((1, 0), (result.succeeded, result.failed))
        self.assertTrue(self.row(event_id)[0])
        self.assertEqual(b"first", self.stored(event_id).download_as_bytes())

    def test_failure_is_retried_later_and_does_not_stop_others(self):
        broken, healthy = self.add(2)
        self.admin.execute("UPDATE audit_outbox SET attempt_count = 2 WHERE event_id = %s", (broken,))
        original = audit.store

        def store(bucket, event):
            if event.event_id == broken:
                raise ServiceUnavailable("down")
            original(bucket, event)

        with mock.patch.object(audit, "store", store):
            result = audit.send(self.connection, self.bucket)

        self.assertEqual((1, 1), (result.succeeded, result.failed))
        self.assertEqual((False, 3, None, None, 4), self.row(broken))
        self.assertTrue(self.row(healthy)[0])
        # 다시 시도할 시각 전에는 가져가지 않는다.
        self.assertEqual(0, audit.send(self.connection, self.bucket).succeeded)

    def test_claims_only_due_events(self):
        [published] = self.add(published_at="now()")
        [waiting] = self.add(next_attempt_at="now() + interval '1 minute'")
        [leased] = self.add(lease_until="now() + interval '1 minute'", claim_token="gen_random_uuid()")
        [expired] = self.add(lease_until="now() - interval '1 second'", claim_token="gen_random_uuid()")

        self.assertEqual(1, audit.send(self.connection, self.bucket).succeeded)

        self.assertTrue(self.row(expired)[0])
        for event_id in (published, waiting, leased):
            self.assertEqual(0, self.row(event_id)[1])
            self.assertIsNone(self.stored(event_id))

    def test_concurrent_claims_do_not_overlap(self):
        self.add(4)
        with self.connection.transaction():
            _, first = audit.claim(self.connection, 2)
            with connect() as other:
                _, second = audit.claim(other, 10)
        self.assertEqual((2, 2), (len(first), len(second)))
        self.assertFalse({e.event_id for e in first} & {e.event_id for e in second})

    def test_does_not_update_event_claimed_by_another_run(self):
        for error in (None, ServiceUnavailable("down")):
            with self.subTest(error=error):
                [event_id] = self.add()
                other = uuid.uuid4()

                def store(bucket, event):
                    self.admin.execute("UPDATE audit_outbox SET claim_token = %s WHERE event_id = %s", (other, event_id))
                    if error:
                        raise error

                with mock.patch.object(audit, "store", store):
                    result = audit.send(self.connection, self.bucket)

                self.assertEqual(0, result.succeeded)
                self.assertEqual((False, 1, other), (self.row(event_id)[0], self.row(event_id)[1], self.row(event_id)[3]))

    def test_stops_at_run_limit(self):
        self.add(audit.CLAIM_SIZE + 5)
        with mock.patch.object(audit, "RUN_LIMIT", audit.CLAIM_SIZE + 2), mock.patch.object(audit, "store"):
            result = audit.send(self.connection, self.bucket)
        self.assertEqual(audit.CLAIM_SIZE + 2, result.succeeded)

    def test_starts_nothing_after_time_limit(self):
        [event_id] = self.add()
        self.assertEqual(0, audit.send(self.connection, self.bucket, run_seconds=0).succeeded)
        self.assertEqual(0, self.row(event_id)[1])

    def test_exit_code_and_log(self):
        [event_id] = self.add()
        self.assertEqual(0, worker.main(["audit"]))
        self.assertTrue(self.row(event_id)[0])
        self.assertEqual(1, json.loads(self.output.getvalue().splitlines()[-1])["succeeded"])

        self.add()
        with mock.patch.object(audit, "store", side_effect=ServiceUnavailable("down")):
            self.assertEqual(1, worker.main(["audit"]))
        self.assertNotIn("한글", self.output.getvalue())

        for name in ("AUDIT_BUCKET", "DB_PASSWORD"):
            with self.subTest(name), mock.patch.dict(os.environ, {name: ""}):
                self.assertEqual(1, worker.main(["audit"]))
        self.assertIn("환경 변수 DB_PASSWORD", self.output.getvalue())


if __name__ == "__main__":
    unittest.main()
