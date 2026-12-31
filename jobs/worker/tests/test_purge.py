"""실제 마이그레이션과 plasurf_worker 권한, 외래 키로 계정 파기를 확인한다. run.sh가 실행한다."""

import contextlib
import io
import json
import os
import threading
import unittest
import uuid
from unittest import mock

import psycopg
from psycopg import sql
from psycopg.types.json import Jsonb

import expire
import purge
import worker
from common import connect

ADMIN_ID = uuid.UUID(int=1)
HASH = b"x" * 32


class PurgeTest(unittest.TestCase):
    def setUp(self):
        # expire 검사와 달리 외래 키를 켜 둔다. 삭제 순서가 틀리면 실패해야 한다.
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("TRUNCATE accounts, signup_sessions, email_verifications, audit_outbox, profile_username_reservations, places, admin_accounts, report_snapshots CASCADE")
        self.addCleanup(self.admin.execute, "TRUNCATE accounts, admin_accounts, places, report_snapshots, email_verifications, audit_outbox, profile_username_reservations, consent_document_versions CASCADE")
        self.add("admin_accounts", id=ADMIN_ID, email="admin@example.com", password_hash="x", status="ACTIVE", created_at="now", updated_at="now")
        self.place = self.add("places", id=uuid.uuid4(), name="바다", latitude=33, longitude=126, created_at="now", updated_at="now")
        self.connection = connect()
        self.addCleanup(self.connection.close)
        self.connection.execute(expire.LOCK_TIMEOUT)
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def add(self, table, **columns):
        names = sql.SQL(", ").join(map(sql.Identifier, columns))
        values = sql.SQL(", ").join([sql.Placeholder()] * len(columns))
        self.admin.execute(sql.SQL("INSERT INTO {} ({}) VALUES ({})").format(sql.Identifier(table), names, values), list(columns.values()))
        return columns.get("id")

    def one(self, query, *parameters):
        row = self.admin.execute(query, parameters).fetchone()
        return row[0] if row and len(row) == 1 else row

    def count(self, table, condition="true", *parameters):
        return self.one(f"SELECT count(*) FROM {table} WHERE {condition}", *parameters)

    def ago(self, interval):
        return self.one("SELECT now() + %s::interval", interval)

    def account(self, purge_after="-1 minute", status="WITHDRAWAL_PENDING"):
        booked = status != "ACTIVE"
        account = uuid.uuid4()
        return self.add(
            "accounts", id=account, email=f"{account}@example.com", email_verified_at="now", status=status,
            withdrawal_requested_at=self.ago("-30 days") if booked else None, purge_after=self.ago(purge_after) if booked else None,
            created_at="now", updated_at="now",
        )  # fmt: skip

    def profile(self, account, name=None, default=True, deleted=False):
        return self.add(
            "profiles", id=uuid.uuid4(), account_id=account, status="DELETED" if deleted else "ACTIVE", is_default=default and not deleted,
            username=None if deleted else name or f"u{uuid.uuid4().hex[:20]}", nickname=None if deleted else "별명", bio=None if deleted else "소개",
            visibility=None if deleted else "PUBLIC", deleted_at=self.ago("-50 days") if deleted else None, created_at="now", updated_at="now",
        )  # fmt: skip

    def image(self, owner, status="READY", upload="-1 day", source=None):
        image = uuid.uuid4()
        return self.add(
            "media", id=image, owner_profile_id=owner, storage_key=f"members/{image}.webp",
            source_storage_key=f"members/{image}" if status == "PENDING" else source, content_type="image/webp", size_bytes=1, status=status,
            error_code="TOO_LARGE" if status == "FAILED" else None, upload_expires_at=self.ago(upload), created_at="now", updated_at="now",
        )  # fmt: skip

    def post(self, author, *images):
        post = self.add("posts", id=uuid.uuid4(), author_profile_id=author, place_id=self.place, body="글", created_at="now", updated_at="now")
        for position, image in enumerate(images, 1):
            self.add("post_photos", post_id=post, media_id=image, position=position)
        self.add("post_creation_keys", profile_id=author, key=str(post), request_digest=HASH, post_id=post, expires_at=self.ago("1 day"))
        return post

    def record(self, profile, *images):
        review = uuid.uuid4()
        record = self.add(
            "profile_places", id=uuid.uuid4(), profile_id=profile, place_id=self.place, status="VISITED", review_id=review, review_version=1,
            review="리뷰", review_created_at="now", review_updated_at="now", created_at="now", updated_at="now",
        )  # fmt: skip
        for position, image in enumerate(images, 1):
            self.add("profile_place_photos", profile_place_id=record, media_id=image, position=position)
        return review

    def relate(self, one, other):
        for left, right in ((one, other), (other, one)):
            self.add("follows", follower_profile_id=left, followed_profile_id=right, created_at="now")
            self.add("profile_blocks", blocker_profile_id=left, blocked_profile_id=right, created_at="now")
            request = self.add("follow_requests", id=uuid.uuid4(), requester_profile_id=left, target_profile_id=right, status="PENDING", created_at="now")
            self.add("notifications", id=uuid.uuid4(), recipient_profile_id=right, actor_profile_id=left, kind="FOLLOW_REQUEST_RECEIVED", follow_request_id=request, created_at="now")

    def verification(self, purpose, target, session=None):
        target_type = "PROFILE" if purpose == "PROFILE_DELETE" else "SIGNUP_SESSION" if purpose == "SIGNUP" else "ACCOUNT"
        return self.add(
            "email_verifications", id=uuid.uuid4(), purpose=purpose, target_type=target_type, target_id=target, email="a@example.com", session_id=session,
            secret_digest=HASH, send_status="ACCEPTED", send_deadline_at="now", accepted_at="now",
        )  # fmt: skip

    def session(self, account):
        session = self.add(
            "member_sessions", id=uuid.uuid4(), account_id=account, created_at="now", last_seen_at="now", idle_expires_at="now", absolute_expires_at="now",
        )  # fmt: skip
        token = None
        for status in ("ACTIVE", "USED"):
            token = self.add(
                "member_refresh_tokens", id=uuid.uuid4(), session_id=session, token_hash=uuid.uuid4().bytes, status=status, issued_at="now",
                expires_at="now", replaced_by_id=token,
            )  # fmt: skip
        self.add(
            "member_oauth_requests", id=uuid.uuid4(), state_hash=uuid.uuid4().bytes, provider="kakao", purpose="LINK", browser_binding_hash=HASH,
            member_session_id=session, created_at="now", expires_at=self.ago("5 minutes"),
        )  # fmt: skip
        return session

    def login(self, account):
        self.add("password_credentials", account_id=account, password_hash="x", created_at="now", updated_at="now")
        self.add("oauth_identities", id=uuid.uuid4(), account_id=account, provider="kakao", provider_subject=str(account), linked_at="now")

    def restrict(self, target_type, target, subject):
        return self.add(
            "moderation_actions", id=uuid.uuid4(), target_type=target_type, target_id=target, subject_profile_id=subject,
            action_type="RESTRICT_VISIBILITY", reason_text="x", actor_admin_id=ADMIN_ID, created_at="now",
        )  # fmt: skip

    def finish_files(self):
        """media 작업이 파일을 모두 지우고 확인 시각이 됐다."""
        self.admin.execute("UPDATE media_deletion_jobs SET status = 'COMPLETED', completed_at = now()")
        self.admin.execute("UPDATE account_purge_jobs SET next_attempt_at = now() WHERE status = 'RETRY_WAIT'")

    def status(self, account):
        return self.one("SELECT status FROM accounts WHERE id = %s", account)

    def job(self, account, columns="status"):
        return self.one(f"SELECT {columns} FROM account_purge_jobs WHERE account_id = %s", account)

    # 등록

    def test_registers_only_after_deadline(self):
        due, waiting, active = self.account(), self.account("1 minute"), self.account(status="ACTIVE")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual(["WITHDRAWN", "WITHDRAWAL_PENDING", "ACTIVE"], [self.status(account) for account in (due, waiting, active)])
        self.assertEqual(1, self.count("account_purge_jobs"))

    def test_does_not_purge_account_being_recovered(self):
        account = self.account()
        with psycopg.connect(os.environ["ADMIN_DB_URL"]) as other:
            other.execute("SELECT id FROM accounts WHERE id = %s FOR NO KEY UPDATE", (account,))
            self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("WITHDRAWAL_PENDING", self.status(account))
        self.assertEqual(0, self.count("account_purge_jobs"))

    def test_limits_accounts_per_run(self):
        for _ in range(purge.RUN_LIMIT + 1):
            self.account()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual(purge.RUN_LIMIT, self.count("accounts", "status = 'WITHDRAWN'"))
        self.assertEqual(1, self.count("accounts", "status = 'WITHDRAWAL_PENDING'"))

    # 전체 흐름

    def test_purges_everything_of_the_account_only(self):
        mine, other = self.account(), self.account(status="ACTIVE")
        default, second, removed = self.profile(mine, "mine"), self.profile(mine, "second", default=False), self.profile(mine, deleted=True)
        friend, stranger = self.profile(other, "friend"), self.profile(other, "stranger", default=False)
        photos = [self.image(default) for _ in range(3)]
        friend_photo = self.image(friend)
        self.admin.execute("UPDATE profiles SET photo_media_id = %s WHERE id = %s", (photos[0], default))
        self.admin.execute("UPDATE profiles SET photo_media_id = %s WHERE id = %s", (friend_photo, friend))
        post, review = self.post(default, photos[1]), self.record(default, photos[2])
        friend_post = self.post(friend, friend_photo)
        self.record(friend, friend_photo)
        self.post(second)
        self.relate(default, friend)
        self.relate(default, second)
        self.relate(friend, stranger)
        for account in (mine, other):
            self.login(account)
        session, friend_session = self.session(mine), self.session(other)
        self.verification("WITHDRAWAL_REQUEST", mine, session)
        self.verification("PASSWORD_RESET", mine)
        self.verification("PROFILE_DELETE", second)
        self.verification("PROFILE_DELETE", removed)
        # 대상만으로는 찾을 수 없는, 세션으로만 연결된 기록
        self.verification("PROFILE_DELETE", uuid.uuid4(), session)
        kept_verifications = {self.verification("PASSWORD_RESET", other, friend_session), self.verification("PROFILE_DELETE", friend), self.verification("SIGNUP", uuid.uuid4())}
        self.add("consent_document_versions", consent_code="terms", version="1", title="t", content_key="k", content_hash=HASH, published_at="now", effective_at="now")
        self.add("account_consents", account_id=mine, consent_code="terms", version="1", accepted_at="now")
        self.add("consent_document_versions", consent_code="locationInformation", version="1", title="t", content_key="l", content_hash=HASH, published_at="now", effective_at="now")
        self.add("account_location_consents", id=uuid.uuid4(), account_id=mine, consent_code="locationInformation", version="1", accepted_at="now")
        snapshot = self.add("report_snapshots", id=uuid.uuid4(), target_type="POST", target_id=post, target_version=1, payload=Jsonb({"photos": []}), created_at="now")
        self.add("reports", id=uuid.uuid4(), snapshot_id=snapshot, owner_profile_id_at_report=default, owner_account_id_at_report=mine, reporter_profile_id=friend, reason_code="SPAM", created_at="now", retain_until=self.ago("90 days"))
        restrictions = {self.restrict("POST", post, default), self.restrict("REPRESENTATIVE_REVIEW", review, default)}
        profile_restriction, friend_restriction = self.restrict("PROFILE", default, default), self.restrict("POST", friend_post, friend)
        removed_at = self.one("SELECT deleted_at FROM profiles WHERE id = %s", removed)

        self.assertEqual(0, worker.main(["purge"]), self.output.getvalue())

        # 파일이 남아 있어 DB만 정리하고 기다린다.
        self.assertEqual("PURGING", self.status(mine))
        self.assertEqual(("RETRY_WAIT", None, True, True), self.job(mine, "status, last_error_code, db_cleanup_completed_at IS NOT NULL, next_attempt_at BETWEEN now() + interval '9 minutes' AND now() + interval '10 minutes'"))
        self.assertEqual("mine", self.one("SELECT username FROM profiles WHERE id = %s", default))
        self.assertEqual(0, self.count("profile_username_reservations"))
        self.assertEqual(0, self.count("audit_outbox"))
        self.assertEqual({friend}, {row[0] for row in self.admin.execute("SELECT author_profile_id FROM posts UNION SELECT profile_id FROM profile_places UNION SELECT profile_id FROM post_creation_keys")})
        self.assertEqual({friend_photo}, {row[0] for row in self.admin.execute("SELECT media_id FROM post_photos UNION SELECT media_id FROM profile_place_photos")})
        for table in ("follows", "profile_blocks", "follow_requests", "notifications"):
            self.assertEqual(2, self.count(table), table)
        for table in ("password_credentials", "oauth_identities", "member_sessions"):
            self.assertEqual([(other,)], self.admin.execute(f"SELECT account_id FROM {table}").fetchall(), table)
        self.assertEqual(2, self.count("member_refresh_tokens"))
        self.assertEqual(1, self.count("member_oauth_requests"))
        self.assertEqual(kept_verifications, {row[0] for row in self.admin.execute("SELECT id FROM email_verifications")})
        self.assertEqual(restrictions, {row[0] for row in self.admin.execute("SELECT id FROM moderation_actions WHERE ended_at IS NOT NULL")})
        job_id = self.job(mine, "id")
        self.assertEqual({("media", f"members/{photo}.webp", default, job_id) for photo in photos}, set(self.admin.execute("SELECT bucket_code, object_key, owner_profile_id, account_purge_job_id FROM media_deletion_jobs").fetchall()))
        self.assertEqual("READY", self.one("SELECT status FROM media WHERE id = %s", friend_photo))

        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]), self.output.getvalue())

        self.assertEqual(("WITHDRAWN", None, None, True), self.one("SELECT status, email, email_verified_at, withdrawn_at IS NOT NULL FROM accounts WHERE id = %s", mine))
        self.assertEqual({("DELETED", None, None, None, None, None, False)}, set(self.admin.execute("SELECT status, username, nickname, bio, photo_media_id, visibility, is_default FROM profiles WHERE account_id = %s", (mine,))))
        self.assertEqual(removed_at, self.one("SELECT deleted_at FROM profiles WHERE id = %s", removed))
        self.assertEqual({("mine", True), ("second", True)}, set(self.admin.execute("SELECT username, reserved_until BETWEEN now() + interval '29 days 23 hours' AND now() + interval '30 days' FROM profile_username_reservations")))
        self.assertEqual({(friend_restriction,)}, set(self.admin.execute("SELECT id FROM moderation_actions WHERE ended_at IS NULL")))
        self.assertIsNotNone(self.one("SELECT ended_at FROM moderation_actions WHERE id = %s", profile_restriction))
        self.assertEqual((1, 1, 1, 1), (self.count("account_consents"), self.count("account_location_consents"), self.count("reports"), self.count("report_snapshots")))
        self.assertEqual(("COMPLETED", True, None, None), self.job(mine, "status, completed_at IS NOT NULL, claim_token, lease_until"))
        self.assertEqual(
            ("ACCOUNT_PURGED", {"schemaVersion": 1, "source": "worker", "actor": {"type": "SYSTEM", "id": None}, "target": {"type": "ACCOUNT", "id": str(mine)}, "result": "SUCCEEDED", "requestId": None, "details": {"purgeJobId": str(job_id)}}),
            self.one("SELECT event_type, payload FROM audit_outbox"),
        )  # fmt: skip
        self.assertEqual(("ACTIVE", True), self.one("SELECT status, email IS NOT NULL FROM accounts WHERE id = %s", other))
        self.assertEqual(2, self.count("profiles", "account_id = %s AND status = 'ACTIVE' AND username IS NOT NULL", other))

        # 다시 실행해도 이벤트와 재사용 제한이 늘지 않는다.
        reserved = self.one("SELECT min(reserved_until) FROM profile_username_reservations")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual((1, reserved), (self.count("audit_outbox"), self.one("SELECT max(reserved_until) FROM profile_username_reservations")))
        for secret in ("mine", "example.com", "members/"):
            self.assertNotIn(secret, self.output.getvalue())

    def test_account_without_files_completes_in_one_run(self):
        account = self.account()
        self.profile(account)
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("WITHDRAWN", self.status(account))
        self.assertEqual(1, json.loads(self.output.getvalue().splitlines()[-1])["succeeded"])

    def test_overwrites_expired_username_reservation(self):
        self.add("profile_username_reservations", username="mine", reserved_until=self.ago("-1 day"))
        self.profile(self.account(), "mine")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertTrue(self.one("SELECT reserved_until > now() + interval '29 days' FROM profile_username_reservations"))

    # 파일 확인

    def test_waits_for_earlier_deletion_of_removed_profile(self):
        account = self.account()
        self.profile(account)
        removed = self.profile(account, deleted=True)
        self.add("media_deletion_jobs", id=uuid.uuid4(), owner_profile_id=removed, bucket_code="media", object_key="k", status="RETRY_WAIT", created_at="now", updated_at="now")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("PURGING", self.status(account))
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("WITHDRAWN", self.status(account))

    def test_files_still_being_processed(self):
        account = self.account()
        profile = self.profile(account)
        abandoned, processing = self.image(profile, "PENDING", upload="-61 minutes"), self.image(profile, "PENDING", upload="-59 minutes")
        self.image(profile, "FAILED")

        self.assertEqual(0, worker.main(["purge"]))

        self.assertEqual({(abandoned, "FAILED", "PROCESSING_FAILED", None), (processing, "PENDING", None, f"members/{processing}")}, set(self.admin.execute("SELECT id, status, error_code, source_storage_key FROM media WHERE id = ANY(%s)", ([abandoned, processing],))))
        self.assertEqual({("uploads", f"members/{abandoned}"), ("media", f"members/{abandoned}.webp")}, set(self.admin.execute("SELECT bucket_code, object_key FROM media_deletion_jobs")))

        # 등록한 파일을 모두 지웠어도 처리 중인 이미지가 있으면 끝내지 않는다. 그 이미지가 확정되면 마저 등록한다.
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("PURGING", self.status(account))
        self.admin.execute("UPDATE media SET status = 'READY', source_storage_key = NULL WHERE id = %s", (processing,))
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual(("PURGING", "DELETING"), (self.status(account), self.one("SELECT status FROM media WHERE id = %s", processing)))
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("WITHDRAWN", self.status(account))

    # 재시도와 점유

    def test_cleanup_rolls_back_together(self):
        account = self.account()
        profile = self.profile(account)
        self.post(profile, self.image(profile))
        with mock.patch.object(purge, "DELETE_FILES", "SELECT 1/0"):
            self.assertEqual(1, worker.main(["purge"]))
        self.assertEqual((1, 0), (self.count("posts"), self.count("media_deletion_jobs")))
        self.assertEqual(("RETRY_WAIT", "DivisionByZero", None), self.job(account, "status, last_error_code, db_cleanup_completed_at"))
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual((0, 1), (self.count("posts"), self.count("media_deletion_jobs")))

    def test_failure_does_not_stop_other_accounts(self):
        blocked, free = self.account("-2 minutes"), self.account()
        profile = self.profile(blocked)
        with psycopg.connect(os.environ["ADMIN_DB_URL"]) as other:
            # 회원 API가 이 프로필을 참조하는 행을 쓰는 중이다.
            other.execute("SELECT id FROM profiles WHERE id = %s FOR KEY SHARE", (profile,))
            self.assertEqual(1, worker.main(["purge"]))
        self.assertEqual(["PURGING", "WITHDRAWN"], [self.status(blocked), self.status(free)])
        self.assertEqual("LockNotAvailable", self.job(blocked, "last_error_code"))

    def test_skips_completed_cleanup(self):
        account = self.account()
        self.image(self.profile(account))
        self.assertEqual(0, worker.main(["purge"]))
        self.finish_files()
        with mock.patch.object(purge, "clean") as clean:
            self.assertEqual(0, worker.main(["purge"]))
        clean.assert_not_called()
        self.assertEqual("WITHDRAWN", self.status(account))

    def test_lost_claim_changes_nothing(self):
        account = self.account()
        profile = self.profile(account)
        self.post(profile)
        self.connection.execute(purge.REGISTER, (10,))
        stale = purge.Job(self.job(account, "id"), account, uuid.uuid4(), 1, False)
        for step in (purge.clean, purge.finish):
            with self.assertRaises(purge.LostClaim):
                step(self.connection, stale)
        self.assertEqual(("PURGING", 1, 0, 0), (self.status(account), self.count("posts"), self.count("audit_outbox"), self.count("profile_username_reservations")))

    def test_running_job_is_taken_only_after_lease(self):
        account = self.account()
        self.connection.execute(purge.REGISTER, (10,))
        self.admin.execute("UPDATE account_purge_jobs SET status = 'RUNNING', claim_token = gen_random_uuid(), lease_until = now() + interval '1 minute'")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("PURGING", self.status(account))
        self.admin.execute("UPDATE account_purge_jobs SET lease_until = now()")
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual("WITHDRAWN", self.status(account))

    def test_unexpected_account_status_is_left_alone(self):
        account = self.account(status="ACTIVE")
        self.post(self.profile(account))
        self.add("account_purge_jobs", id=uuid.uuid4(), account_id=account, status="QUEUED", created_at="now", updated_at="now")
        self.assertEqual(1, worker.main(["purge"]))
        self.assertEqual(("ACTIVE", 1), (self.status(account), self.count("posts")))

    def test_stops_at_time_limit(self):
        account = self.account()
        self.connection.execute(purge.REGISTER, (10,))
        purge.purge(self.connection, run_seconds=0)
        self.assertEqual("QUEUED", self.job(account))

    def test_backs_off_before_member_request_is_cancelled(self):
        """요청을 자동 승인하는 회원은 요청 행을 쥔 채 이 프로필을 기다린다. 이 작업이 물러나야 한다."""
        account, other_account = self.account(), self.account(status="ACTIVE")
        profile, friend = self.profile(account), self.profile(other_account)
        self.add("follow_requests", id=uuid.uuid4(), requester_profile_id=profile, target_profile_id=friend, status="PENDING", created_at="now")
        errors, holding = [], threading.Event()

        def approve():
            try:
                with psycopg.connect(os.environ["ADMIN_DB_URL"]) as member:
                    member.execute("UPDATE follow_requests SET status = 'APPROVED', resolved_at = now()")
                    holding.set()
                    member.execute("SELECT pg_sleep(0.3)")
                    member.execute("INSERT INTO follows VALUES (%s, %s, NULL, now())", (profile, friend))
            except psycopg.Error as e:
                errors.append(e)

        thread = threading.Thread(target=approve)
        thread.start()
        holding.wait(5)
        code = worker.main(["purge"])
        thread.join()
        self.assertEqual(([], 1), (errors, code))
        self.assertEqual("PURGING", self.status(account))
        self.finish_files()
        self.assertEqual(0, worker.main(["purge"]))
        self.assertEqual(("WITHDRAWN", 0), (self.status(account), self.count("follows")))


if __name__ == "__main__":
    unittest.main()
