"""실제 마이그레이션과 plasurf_worker 권한, 가짜 저장소로 파일 삭제를 확인한다. run.sh가 실행한다."""

import contextlib
import io
import json
import os
import unittest
import uuid
from unittest import mock

import psycopg
from google.api_core.exceptions import NotFound, ServiceUnavailable
from google.cloud import storage

import media
import worker
from common import CLAIM_SIZE, connect


class MediaTest(unittest.TestCase):
    def setUp(self):
        # 작업 등록과 확인은 관리자 계정으로 하고, 삭제는 worker 계정으로 한다.
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("TRUNCATE media_deletion_jobs")
        self.connection = connect()
        self.addCleanup(self.connection.close)
        self.client = storage.Client()
        self.buckets = media.connect_buckets(self.client)
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def add(self, bucket="media", key=None, version=None, **columns):
        job_id = uuid.uuid4()
        self.admin.execute(
            "INSERT INTO media_deletion_jobs (id, bucket_code, object_key, object_version, status, created_at, updated_at)"
            " VALUES (%s, %s, %s, %s, 'QUEUED', now(), now() - interval '1 day')",
            (job_id, bucket, key or f"members/{job_id}.webp", version),
        )
        for name, value in columns.items():
            self.admin.execute(f"UPDATE media_deletion_jobs SET {name} = {value} WHERE id = %s", (job_id,))
        return job_id

    def upload(self, key, *codes):
        for code in codes or self.buckets:
            self.buckets[code].blob(key).upload_from_string(b"x")

    def left(self, key):
        return [code for code, bucket in self.buckets.items() if bucket.get_blob(key)]

    def row(self, job_id):
        return self.admin.execute(
            "SELECT status, attempt_count, last_error_code, completed_at IS NOT NULL, lease_until, claim_token,"
            " round(extract(epoch FROM next_attempt_at - now()) / 60)::int FROM media_deletion_jobs WHERE id = %s",
            (job_id,),
        ).fetchone()

    def test_deletes_only_from_recorded_bucket(self):
        for code in ("uploads", "media", "evidence"):
            with self.subTest(code):
                key = f"same/{uuid.uuid4()}"
                self.upload(key)
                job_id = self.add(code, key)

                result = media.remove(self.connection, self.buckets)

                self.assertEqual((1, 0, 0), (result.succeeded, result.failed, result.lost))
                self.assertEqual({"uploads", "media", "evidence"} - {code}, set(self.left(key)))
                self.assertEqual(("COMPLETED", 1, None, True, None, None, None), self.row(job_id))
        self.assertEqual(3, self.admin.execute("SELECT count(*) FROM media_deletion_jobs WHERE updated_at > now() - interval '1 minute'").fetchone()[0])

    def test_missing_object_counts_as_deleted(self):
        job_id = self.add()
        self.assertEqual(1, media.remove(self.connection, self.buckets).succeeded)
        self.assertEqual("COMPLETED", self.row(job_id)[0])

    def test_passes_recorded_version(self):
        for version, generation in ((None, None), ("1700000000000001", 1700000000000001)):
            with self.subTest(version):
                self.add("evidence", "reports/a/b.webp", version)
                bucket = mock.Mock()
                self.assertEqual(1, media.remove(self.connection, {"evidence": bucket}).succeeded)
                [call] = bucket.delete_blob.call_args_list
                self.assertEqual((("reports/a/b.webp",), generation), (call.args, call.kwargs["generation"]))

    def test_failure_is_retried_later_and_does_not_stop_others(self):
        broken = self.add(key="broken", attempt_count=2)
        invalid = self.add(key="invalid", version="latest")
        healthy = self.add()
        original = media.delete

        def delete(bucket, job):
            if job.id == broken:
                raise ServiceUnavailable("down")
            original(bucket, job)

        with mock.patch.object(media, "delete", delete):
            result = media.remove(self.connection, self.buckets)

        self.assertEqual((1, 2), (result.succeeded, result.failed))
        self.assertEqual(("RETRY_WAIT", 3, "ServiceUnavailable", False, None, None, 4), self.row(broken))
        self.assertEqual(("RETRY_WAIT", 1, "ValueError", False, None, None, 1), self.row(invalid))
        self.assertEqual("COMPLETED", self.row(healthy)[0])
        # 다시 시도할 시각 전에는 가져가지 않는다.
        self.assertEqual(0, media.remove(self.connection, self.buckets).succeeded)
        self.admin.execute("UPDATE media_deletion_jobs SET next_attempt_at = now() WHERE id = %s", (broken,))
        self.assertEqual(1, media.remove(self.connection, self.buckets).succeeded)
        self.assertEqual(("COMPLETED", 4, None), (self.row(broken)[0], self.row(broken)[1], self.row(broken)[6]))

    def test_claims_only_due_jobs(self):
        lease = {"status": "'RUNNING'", "claim_token": "gen_random_uuid()"}
        skipped = [
            self.add(status="'COMPLETED'"),
            self.add(status="'RETRY_WAIT'", next_attempt_at="now() + interval '1 minute'"),
            self.add(**lease, lease_until="now() + interval '1 minute'"),
        ]
        expired = self.add(**lease, lease_until="now() - interval '1 second'")
        before = [self.row(job_id)[:2] for job_id in skipped]

        self.assertEqual(1, media.remove(self.connection, self.buckets).succeeded)

        self.assertEqual("COMPLETED", self.row(expired)[0])
        self.assertEqual(before, [self.row(job_id)[:2] for job_id in skipped])

    def test_holds_jobs_without_connected_bucket(self):
        key = f"reports/{uuid.uuid4()}/x.webp"
        self.upload(key)
        unknown, evidence = self.add(None, key), self.add("evidence", key)

        with mock.patch.dict(os.environ, {"EVIDENCE_BUCKET": ""}):
            self.assertEqual(0, worker.main(["media"]))

        for job_id in (unknown, evidence):
            self.assertEqual(("QUEUED", 0), self.row(job_id)[:2])
        self.assertEqual({"uploads", "media", "evidence"}, set(self.left(key)))
        warning = json.loads(self.output.getvalue().splitlines()[0])
        self.assertEqual(("WARNING", 2), (warning["severity"], warning["held"]))

    def test_missing_bucket_completes_nothing(self):
        # 이름이 틀린 버킷의 404를 "이미 지워짐"으로 기록하면 안 된다.
        for name in ("UPLOADS_BUCKET", "MEDIA_BUCKET", "EVIDENCE_BUCKET"):
            with self.subTest(name), mock.patch.dict(os.environ, {name: "no-such-bucket"}):
                job_id = self.add(name.removesuffix("_BUCKET").lower())
                self.assertEqual(1, worker.main(["media"]))
                self.assertEqual(("QUEUED", 0), self.row(job_id)[:2])
        with self.assertRaises(NotFound):
            self.client.bucket("no-such-bucket").delete_blob("x")

    def test_concurrent_claims_do_not_overlap(self):
        for _ in range(4):
            self.add()
        with self.connection.transaction():
            _, first = media.claim(self.connection, ["media"], 2)
            with connect() as other:
                _, second = media.claim(other, ["media"], 10)
        self.assertEqual((2, 2), (len(first), len(second)))
        self.assertFalse({j.id for j in first} & {j.id for j in second})

    def test_does_not_update_job_claimed_by_another_run(self):
        for error in (None, ServiceUnavailable("down")):
            with self.subTest(error=error):
                job_id, other = self.add(), uuid.uuid4()

                def delete(bucket, job):
                    self.admin.execute("UPDATE media_deletion_jobs SET claim_token = %s WHERE id = %s", (other, job_id))
                    if error:
                        raise error

                with mock.patch.object(media, "delete", delete):
                    result = media.remove(self.connection, self.buckets)

                self.assertEqual((0, 0 if error else 1), (result.succeeded, result.lost))
                self.assertEqual(("RUNNING", 1, other), (self.row(job_id)[0], self.row(job_id)[1], self.row(job_id)[5]))

    def test_stops_at_run_limit_and_time_limit(self):
        for _ in range(CLAIM_SIZE + 5):
            self.add()
        self.assertEqual(0, media.remove(self.connection, self.buckets, run_seconds=0).succeeded)
        with mock.patch.object(media, "RUN_LIMIT", CLAIM_SIZE + 2), mock.patch.object(media, "delete"):
            self.assertEqual(CLAIM_SIZE + 2, media.remove(self.connection, self.buckets).succeeded)

    def test_exit_code_and_log(self):
        self.add()
        self.assertEqual(0, worker.main(["media"]))
        self.assertEqual(1, json.loads(self.output.getvalue().splitlines()[-1])["succeeded"])

        self.add(key="members/secret-key")
        with mock.patch.object(media, "delete", side_effect=ServiceUnavailable("down")):
            self.assertEqual(1, worker.main(["media"]))
        self.assertNotIn("secret-key", self.output.getvalue())

        for name in ("UPLOADS_BUCKET", "MEDIA_BUCKET"):
            with self.subTest(name), mock.patch.dict(os.environ, {name: ""}):
                self.assertEqual(1, worker.main(["media"]))


if __name__ == "__main__":
    unittest.main()
