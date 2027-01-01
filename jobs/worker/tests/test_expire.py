"""실제 마이그레이션과 plasurf_worker 권한, 가짜 저장소로 만료 정리를 확인한다. run.sh가 실행한다."""

import contextlib
import io
import json
import os
import threading
import unittest
import uuid
from datetime import UTC, datetime, timedelta
from unittest import mock

import psycopg
from google.api_core.exceptions import ServiceUnavailable
from google.cloud import storage

import expire
import media
import worker
from common import connect

TABLES = [
    "member_sessions", "member_refresh_tokens", "email_verifications", "member_oauth_requests", "signup_sessions",
    "login_throttles", "password_reset_requests", "admin_sessions", "admin_account_tokens", "profile_username_reservations",
    "post_creation_keys", "account_consents", "account_location_consents", "audit_outbox", "moderation_action_reports", "moderation_actions", "reports",
    "report_snapshots", "post_photos", "profile_place_photos", "media", "place_photo_uploads", "media_deletion_jobs",
    "profiles", "accounts",
]  # fmt: skip


class ExpireTest(unittest.TestCase):
    def setUp(self):
        # 자료는 관리자 계정으로 넣고, 정리는 worker 계정으로 한다. 외래 키가 가리키는 다른 자료를 생략하려고 트리거를 끈다.
        self.admin = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.admin.close)
        self.admin.execute("SET session_replication_role = replica")
        self.admin.execute(f"TRUNCATE {', '.join(TABLES)} CASCADE")
        self.connection = connect()
        self.addCleanup(self.connection.close)
        self.connection.execute(expire.LOCK_TIMEOUT)
        self.bucket = storage.Client().bucket("evidence-x")
        for blob in list(self.bucket.list_blobs()):
            blob.delete()
        output = contextlib.redirect_stdout(io.StringIO())
        self.output = output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def add(self, table, **columns):
        """값은 SQL 식이다. id가 필요한 표에는 새 값을 넣어 돌려준다."""
        row_id = uuid.uuid4()
        if table not in ("login_throttles", "profile_username_reservations", "post_creation_keys", "account_consents", "moderation_action_reports", "post_photos", "profile_place_photos"):
            columns.setdefault("event_id" if table == "audit_outbox" else "id", f"'{row_id}'")
        self.admin.execute(f"INSERT INTO {table} ({', '.join(columns)}) VALUES ({', '.join(columns.values())})")
        return row_id

    def left(self, table, key="id"):
        return {row[0] for row in self.admin.execute(f"SELECT {key} FROM {table}")}

    def jobs(self):
        return {
            tuple(row)
            for row in self.admin.execute("SELECT bucket_code, object_key, object_version, owner_profile_id FROM media_deletion_jobs WHERE status = 'QUEUED'")
        }

    def expire(self, **options):
        return expire.clean(self.connection, expire.steps(), **options)

    # 회원 세션

    def session(self, idle="6 days", absolute="29 days", revoked=None):
        return self.add(
            "member_sessions", account_id="gen_random_uuid()", created_at="now()", last_seen_at="now()",
            idle_expires_at=f"now() + interval '{idle}'", absolute_expires_at=f"now() + interval '{absolute}'",
            revoked_at="NULL" if revoked is None else f"now() + interval '{revoked}'",
        )  # fmt: skip

    def token(self, session, status="USED", replaced_by=None):
        return self.add(
            "member_refresh_tokens", session_id=f"'{session}'", token_hash="uuid_send(gen_random_uuid())", status=f"'{status}'",
            issued_at="now()", expires_at="now()", replaced_by_id=f"'{replaced_by}'" if replaced_by else "NULL",
        )  # fmt: skip

    def verification(self, purpose="PROFILE_DELETE", target=None, session=None, deadline="-8 days", accepted="-8 days", expires="-8 days", **columns):
        target_type = {"SIGNUP": "SIGNUP_SESSION", "PROFILE_DELETE": "PROFILE"}.get(purpose, "ACCOUNT")
        return self.add(
            "email_verifications", purpose=f"'{purpose}'", target_type=f"'{target_type}'", target_id=f"'{target or uuid.uuid4()}'",
            email="'a@example.com'", session_id=f"'{session}'" if session else "NULL", secret_digest="'x'", send_status="'ACCEPTED'",
            send_deadline_at=f"now() + interval '{deadline}'",
            accepted_at=f"now() + interval '{accepted}'" if accepted else "NULL",
            expires_at=f"now() + interval '{expires}'" if expires else "NULL", **columns,
        )  # fmt: skip

    def test_member_sessions_use_earliest_end(self):
        gone = [self.session(idle="-7 days -1 minute"), self.session(idle="3 days", absolute="-7 days -1 minute"), self.session(revoked="-7 days -1 minute")]
        kept = [self.session(), self.session(idle="-7 days 1 minute"), self.session(absolute="-6 days"), self.session(revoked="-6 days")]
        for session in gone + kept:
            last = self.token(session, "ACTIVE")
            self.token(session, replaced_by=last)
        oauth = {
            session: self.add(
                "member_oauth_requests", state_hash="uuid_send(gen_random_uuid())", provider="'kakao'", purpose="'LINK'", browser_binding_hash="'x'",
                member_session_id=f"'{session}'", created_at="now()", expires_at="now() + interval '5 minutes'",
            )
            for session in (gone[0], kept[0])
        }  # fmt: skip
        self.verification(session=gone[0])

        result = self.expire()

        self.assertEqual(0, result.failed, self.output.getvalue())
        self.assertEqual(set(kept), self.left("member_sessions"))
        self.assertEqual(set(kept), self.left("member_refresh_tokens", "session_id"))
        self.assertEqual(8, len(self.left("member_refresh_tokens")))
        self.assertEqual({oauth[kept[0]]}, self.left("member_oauth_requests"))
        self.assertEqual(set(), self.left("email_verifications"))

    def test_session_waits_for_counted_verification(self):
        session = self.session(revoked="-8 days")
        self.token(session)
        verification = self.verification(session=session, accepted="-9 minutes")

        self.assertEqual(0, self.expire().failed)

        self.assertEqual({session}, self.left("member_sessions"))
        self.assertEqual({session}, self.left("member_refresh_tokens", "session_id"))
        self.assertEqual({verification}, self.left("email_verifications"))

    def test_email_verifications(self):
        live = self.add("signup_sessions", session_token_hash="'a'", created_at="now()", expires_at="now() + interval '5 minutes'")
        ended = self.add("signup_sessions", session_token_hash="'b'", created_at="now()", expires_at="now() - interval '1 minute'")
        kept = {
            "발송 한도 집계 중": self.verification(accepted="-9 minutes"),
            "코드 유효": self.verification("PASSWORD_RESET", expires="1 minute"),
            "발송 결과 대기": self.verification(deadline="-9 minutes", accepted=None, expires=None),
            "가입 세션 유효": self.verification("SIGNUP", target=live, verified_at="now()"),
        }
        self.verification(accepted="-11 minutes", expires="-1 minute")
        self.verification(accepted=None, expires=None)
        self.verification("SIGNUP", target=ended)

        self.expire()

        self.assertEqual(set(kept.values()), self.left("email_verifications"))
        self.assertEqual({live}, self.left("signup_sessions"))

    # 조건만으로 지우는 표

    def test_simple_expiry(self):
        past, future = "now() - interval '1 second'", "now() + interval '1 minute'"
        kept = {}
        for expires in (past, future):
            kept = {
                "member_oauth_requests": self.add(
                    "member_oauth_requests", state_hash="uuid_send(gen_random_uuid())", provider="'kakao'", purpose="'SIGN_IN'", browser_binding_hash="'x'",
                    created_at="now() - interval '1 hour'", expires_at=expires,
                ),
                "password_reset_requests": self.add(
                    "password_reset_requests", realm="'MEMBER'", scope_type="'EMAIL'", scope_key="sha256('x')",
                    requested_at=f"{expires} - interval '60 minutes'", expires_at=expires,
                ),
            }  # fmt: skip
            self.add("login_throttles", realm="'ADMIN'", scope_type="'SOURCE'", scope_key="uuid_send(gen_random_uuid())", window_started_at="now()", last_failed_at="now()", expires_at=expires)
            self.add("profile_username_reservations", username=f"'n{len(kept)}' || gen_random_uuid()", reserved_until=expires)
            self.add("post_creation_keys", profile_id="gen_random_uuid()", key="'k'", request_digest="'x'", post_id="gen_random_uuid()", expires_at=expires)

        result = self.expire()

        self.assertEqual((5, 0), (result.succeeded, result.failed), self.output.getvalue())
        for table, row_id in kept.items():
            self.assertEqual({row_id}, self.left(table), table)
        for table, column in (("login_throttles", "expires_at"), ("profile_username_reservations", "reserved_until"), ("post_creation_keys", "expires_at")):
            self.assertEqual({True}, self.left(table, f"{column} > now()"), table)

    def test_admin_sessions(self):
        def session(idle, absolute, revoked="NULL"):
            return self.add("admin_sessions", admin_account_id="gen_random_uuid()", session_token_hash="uuid_send(gen_random_uuid())", created_at="now()", last_seen_at="now()", idle_expires_at=idle, expires_at=absolute, revoked_at=revoked)

        old, recent = "now() - interval '7 days 1 minute'", "now() - interval '6 days'"
        session(old, recent)
        session(recent, old)
        session(recent, recent, old)
        kept = {session(recent, recent), session(recent, recent, recent)}
        self.expire()
        self.assertEqual(kept, self.left("admin_sessions"))

    def test_admin_tokens_keep_shown_invitation(self):
        def token(purpose="INVITATION", issued="-2 days", **columns):
            return self.add("admin_account_tokens", admin_account_id="gen_random_uuid()", purpose=f"'{purpose}'", token_hash="uuid_send(gen_random_uuid())", issued_at=f"now() + interval '{issued}'", **columns)

        past, future = "now() - interval '1 minute'", "now() + interval '1 minute'"
        kept = {
            token(activated_at=past, expires_at=past),
            token(activated_at=past, expires_at=future),
            token(issued="-50 seconds"),
            token("PASSWORD_RESET", expires_at=future),
        }
        token(activated_at=past, expires_at=future, consumed_at=past)
        token(activated_at=past, expires_at=future, revoked_at=past)
        token(issued="-61 seconds")
        token("PASSWORD_RESET", expires_at=past)
        self.expire()
        self.assertEqual(kept, self.left("admin_account_tokens"))

    def test_consents_after_withdrawal(self):
        def account(withdrawn):
            account_id = self.add("accounts", status="'WITHDRAWN'" if withdrawn else "'ACTIVE'", email="NULL" if withdrawn else "gen_random_uuid()::text", withdrawal_requested_at=withdrawn or "NULL", purge_after=withdrawn or "NULL", withdrawn_at=withdrawn or "NULL", created_at="now()", updated_at="now()")
            self.add("account_consents", account_id=f"'{account_id}'", consent_code="'terms'", version="'1'", accepted_at="now() - interval '3 years'")
            for ended in ("now() - interval '2 years'", "NULL"):
                self.add("account_location_consents", account_id=f"'{account_id}'", consent_code="'locationInformation'", version="'1'", accepted_at="now() - interval '3 years'", ended_at=ended, end_reason="NULL" if ended == "NULL" else "'WITHDRAWN'")
            return account_id

        gone = account("now() - interval '90 days 1 minute'")
        kept = {account(None), account("now() - interval '89 days 23 hours 59 minutes'")}
        result = self.expire()
        self.assertEqual((3, 0), (result.succeeded, result.failed), self.output.getvalue())
        self.assertEqual(kept, self.left("account_consents", "account_id"))
        self.assertEqual(kept, self.left("account_location_consents", "account_id"))
        self.assertEqual(4, len(self.left("account_location_consents")))
        self.assertIn(gone, self.left("accounts"))

    def test_audit_rows_only_after_storage(self):
        def event(published):
            return self.add("audit_outbox", event_type="'X'", payload="'{}'", occurred_at="now() - interval '1 year'", next_attempt_at="now()", published_at=published)

        event("now() - interval '30 days 1 minute'")
        kept = {event("NULL"), event("now() - interval '29 days'")}
        self.expire()
        self.assertEqual(kept, self.left("audit_outbox", "event_id"))

    # 신고와 조치

    def snapshot(self, *photos):
        payload = {"schemaVersion": 1, "content": {}, "photos": [{"id": str(uuid.uuid4()), "objectKey": key, "objectVersion": version} for key, version in photos]}
        return self.add("report_snapshots", target_type="'POST'", target_id="gen_random_uuid()", target_version="1", payload=f"'{json.dumps(payload)}'", created_at="now()")

    def report(self, snapshot, retain="-1 minute"):
        return self.add(
            "reports", snapshot_id=f"'{snapshot}'", owner_profile_id_at_report="gen_random_uuid()", owner_account_id_at_report="gen_random_uuid()",
            reporter_profile_id="gen_random_uuid()", reason_code="'SPAM'", created_at="now()", retain_until=f"now() + interval '{retain}'",
        )  # fmt: skip

    def action(self, retain, *reports, reverses=None):
        action = self.add(
            "moderation_actions", target_type="'POST'", target_id="gen_random_uuid()", subject_profile_id="gen_random_uuid()",
            action_type="'RELEASE_VISIBILITY'" if reverses else "'RESTRICT_VISIBILITY'", reason_text="'x'", actor_admin_id="gen_random_uuid()", created_at="now()",
            reverses_action_id=f"'{reverses}'" if reverses else "NULL", ended_at="NULL" if reverses or retain is None else "now() - interval '90 days'",
            retain_until="NULL" if retain is None else f"now() + interval '{retain}'",
        )  # fmt: skip
        for report in reports:
            self.add("moderation_action_reports", action_id=f"'{action}'", report_id=f"'{report}'")
        return action

    def test_reports_follow_linked_actions(self):
        free, active, ended, mixed, fresh = (self.report(self.snapshot()) for _ in range(5))
        self.admin.execute("UPDATE reports SET retain_until = now() + interval '1 minute' WHERE id = %s", (fresh,))
        restriction = self.action(None, active)
        old = self.action("-1 minute", ended, mixed, fresh)
        self.action("-1 minute", ended, reverses=old)
        later = self.action("1 minute", mixed)
        release = self.action("1 minute", reverses=later)

        result = self.expire()

        self.assertEqual(0, result.failed, self.output.getvalue())
        self.assertEqual({active, mixed, fresh}, self.left("reports"))
        self.assertEqual({restriction, later, release}, self.left("moderation_actions"))
        self.assertEqual({restriction, later}, self.left("moderation_action_reports", "action_id"))
        self.assertEqual(3, len(self.left("report_snapshots")))
        self.assertNotIn(free, self.left("reports"))

    def test_restriction_stays_with_its_release(self):
        restriction = self.action("-1 minute")
        release = self.action("1 minute", reverses=restriction)
        self.expire()
        self.assertEqual({restriction, release}, self.left("moderation_actions"))

    def test_shared_snapshot_waits_for_last_report(self):
        shared, last = self.snapshot(("reports/a/1.webp", "11")), self.snapshot(("reports/b/1.webp", "21"), ("reports/b/2.webp", None))
        self.report(shared)
        kept = self.report(shared, "1 minute")
        self.report(last)
        self.report(last)

        self.expire()

        self.assertEqual({kept}, self.left("reports"))
        self.assertEqual({shared}, self.left("report_snapshots"))
        self.assertEqual({("evidence", "reports/b/1.webp", "21", None), ("evidence", "reports/b/2.webp", None, None)}, self.jobs())

    def test_snapshot_stays_if_its_photos_cannot_be_queued(self):
        broken = self.snapshot((None, None))
        result = self.expire()
        self.assertEqual(1, result.failed)
        self.assertEqual({broken}, self.left("report_snapshots"))

    def test_skips_report_being_linked(self):
        report = self.report(self.snapshot())
        with psycopg.connect(os.environ["ADMIN_DB_URL"]) as other:
            other.execute("SELECT id FROM reports WHERE id = %s FOR SHARE", (report,))
            result = self.expire()
            self.assertEqual({report}, self.left("reports"))
        self.assertEqual(0, result.failed)
        self.assertEqual(1, expire.delete_reports(self.connection))

    def test_rechecks_report_after_locking(self):
        report = self.report(self.snapshot())
        original = expire.ids

        def ids(connection, query, *parameters):
            rows = original(connection, query, *parameters)
            if "FOR UPDATE OF r" in query:
                self.action(None, report)
            return rows

        with mock.patch.object(expire, "ids", ids):
            self.assertEqual(0, expire.delete_reports(self.connection))
        self.assertEqual({report}, self.left("reports"))
        self.assertEqual({report}, self.left("moderation_action_reports", "report_id"))

    # 이미지

    def profile(self, photo=None):
        profile_id = uuid.uuid4()
        return self.add("profiles", id=f"'{profile_id}'", account_id="gen_random_uuid()", status="'ACTIVE'", is_default="false", username=f"'{profile_id}'", nickname="'n'", visibility="'PUBLIC'", photo_media_id=f"'{photo}'" if photo else "NULL", created_at="now()", updated_at="now()") and profile_id

    def image(self, owner, status="READY", unattached="-1 minute", upload="-1 day", key=None):
        media_id = uuid.uuid4()
        self.add(
            "media", id=f"'{media_id}'", owner_profile_id=f"'{owner}'", storage_key=f"'{key or media_id}.webp'", source_storage_key=f"'{media_id}'" if status == "PENDING" else "NULL",
            content_type="'image/webp'", size_bytes="1", status=f"'{status}'", error_code="'TOO_LARGE'" if status == "FAILED" else "NULL",
            upload_expires_at=f"now() + interval '{upload}'", unattached_expires_at=f"now() + interval '{unattached}'" if unattached and status == "READY" else "NULL",
            created_at="now()", updated_at="now() - interval '1 day'",
        )  # fmt: skip
        return media_id

    def states(self, table="media"):
        return dict(self.admin.execute(f"SELECT id, status FROM {table}").fetchall())

    def test_unattached_media(self):
        owner = self.profile()
        expired = self.image(owner)
        kept = [self.image(owner, unattached="1 minute"), self.image(owner, unattached=None)]
        # 연결된 이미지는 기한이 남아 있더라도 지우면 안 된다.
        profile_photo, post_photo, review_photo = (self.image(owner) for _ in range(3))
        self.profile(photo=profile_photo)
        self.add("post_photos", post_id="gen_random_uuid()", media_id=f"'{post_photo}'", position="1")
        self.add("profile_place_photos", profile_place_id="gen_random_uuid()", media_id=f"'{review_photo}'", position="1")

        self.assertEqual(0, self.expire().failed, self.output.getvalue())

        states = self.states()
        self.assertEqual("DELETING", states.pop(expired))
        self.assertEqual({media_id: "READY" for media_id in [*kept, profile_photo, post_photo, review_photo]}, states)
        self.assertEqual({("media", f"{expired}.webp", None, owner)}, self.jobs())
        self.assertEqual(0, self.expire().succeeded)

    def test_abandoned_media(self):
        owner = self.profile()
        abandoned = self.image(owner, "PENDING", upload="-61 minutes")
        waiting = self.image(owner, "PENDING", upload="-59 minutes")
        failed, deleting = self.image(owner, "FAILED"), self.image(owner, "DELETING")

        self.assertEqual(0, self.expire().failed, self.output.getvalue())

        self.assertEqual({abandoned: "FAILED", waiting: "PENDING", failed: "FAILED", deleting: "DELETING"}, self.states())
        self.assertEqual(("PROCESSING_FAILED", None), self.admin.execute("SELECT error_code, source_storage_key FROM media WHERE id = %s", (abandoned,)).fetchone())
        self.assertEqual({("uploads", str(abandoned), None, owner), ("media", f"{abandoned}.webp", None, owner)}, self.jobs())

    def test_media_locked_by_member_is_skipped(self):
        # 프로필 삭제는 프로필 행을 잠근 뒤 이미지를 잠근다. 기다리면 서로 막힌다.
        owner = self.profile()
        image = self.image(owner)
        for lock in (("profiles", owner, "UPDATE"), ("media", image, "NO KEY UPDATE")):
            with self.subTest(lock[0]), psycopg.connect(os.environ["ADMIN_DB_URL"]) as other:
                other.execute(f"SELECT id FROM {lock[0]} WHERE id = %s FOR {lock[2]}", (lock[1],))
                self.assertEqual(0, self.expire().failed)
                self.assertEqual({image: "READY"}, self.states())
        self.expire()
        self.assertEqual({image: "DELETING"}, self.states())

    def test_place_photo_uploads(self):
        def upload(status, unattached=None, expires="-1 day"):
            row = uuid.uuid4()
            return self.add(
                "place_photo_uploads", id=f"'{row}'", created_by_admin_id="gen_random_uuid()", status=f"'{status}'", source_storage_key=f"'places/{row}'" if status == "PENDING" else "NULL",
                display_storage_key="NULL" if status == "ATTACHED" else f"'places/{row}.webp'", upload_expires_at=f"now() + interval '{expires}'",
                unattached_expires_at=f"now() + interval '{unattached}'" if unattached else "NULL", created_at="now()",
            ) and row  # fmt: skip

        expired, abandoned = upload("READY", "-1 minute"), upload("PENDING", expires="-61 minutes")
        kept = {upload("READY", "1 minute"): "READY", upload("PENDING", expires="-59 minutes"): "PENDING", upload("ATTACHED", "-1 day"): "ATTACHED"}

        self.assertEqual(0, self.expire().failed, self.output.getvalue())

        self.assertEqual({expired: "DELETING", abandoned: "FAILED", **kept}, self.states("place_photo_uploads"))
        self.assertEqual({("media", f"places/{expired}.webp", None, None), ("uploads", f"places/{abandoned}", None, None), ("media", f"places/{abandoned}.webp", None, None)}, self.jobs())
        self.assertEqual([(None,)], self.admin.execute("SELECT DISTINCT display_storage_key FROM place_photo_uploads WHERE id = ANY(%s)", ([expired, abandoned],)).fetchall())

    # 연결되지 않은 증빙 사본

    def copy(self, key=None):
        key = key or f"reports/{uuid.uuid4()}/{uuid.uuid4()}.webp"
        blob = self.bucket.blob(key)
        blob.upload_from_string(b"x")
        return key, str(self.bucket.get_blob(key).generation)

    def test_unlinked_evidence(self):
        linked, unlinked, queued, other_bucket, other = self.copy(), self.copy(), self.copy(), self.copy(), self.copy("reports/readme.txt")
        self.report(self.snapshot(linked), "1 minute")
        for key, bucket in ((queued[0], "'evidence'"), (other_bucket[0], "'media'")):
            self.add("media_deletion_jobs", bucket_code=bucket, object_key=f"'{key}'", status="'RETRY_WAIT'", next_attempt_at="now() + interval '1 hour'", created_at="now()", updated_at="now()")

        # 방금 만든 사본은 접수 중일 수 있어 두고 본다.
        self.expire()
        self.assertEqual(set(), self.jobs())

        with mock.patch.object(expire, "EVIDENCE_GRACE", timedelta(0)), mock.patch.object(expire, "BATCH", 2):
            self.assertEqual(0, self.expire().failed, self.output.getvalue())
            self.assertEqual({("evidence", *unlinked, None), ("evidence", *other_bucket, None)}, self.jobs())
            self.expire()
            self.assertEqual(2, len(self.jobs()))

        self.assertEqual(2, media.remove(self.connection, {"evidence": self.bucket}).succeeded)
        self.assertEqual({linked[0], queued[0], other[0]}, {blob.name for blob in self.bucket.list_blobs()})

    def test_evidence_grace_is_one_hour(self):
        now = datetime.now(UTC)
        names = {minutes: f"reports/{uuid.uuid4()}/{uuid.uuid4()}.webp" for minutes in (59, 61)}
        page = [mock.Mock(time_created=now - timedelta(minutes=minutes), generation=7) for minutes in names]
        for blob, name in zip(page, names.values()):
            blob.name = name
        with mock.patch.object(expire.storage, "Client") as client:
            client.return_value.list_blobs.return_value.pages = iter([page])
            expire.unlinked_evidence("evidence-x")(self.connection)
        self.assertEqual({("evidence", names[61], "7", None)}, self.jobs())

    def test_without_evidence_bucket(self):
        with mock.patch.dict(os.environ, {"EVIDENCE_BUCKET": ""}):
            self.assertNotIn("unlinked_evidence", expire.steps())
            self.assertEqual(0, worker.main(["expire"]))

    # 실행

    def throttles(self, count):
        self.admin.execute(
            "INSERT INTO login_throttles (realm, scope_type, scope_key, window_started_at, last_failed_at, expires_at)"
            " SELECT 'MEMBER', 'SOURCE', int4send(n), now(), now(), now() - interval '1 second' FROM generate_series(1, %s) n",
            (count,),
        )

    def test_repeats_batches_until_done(self):
        self.throttles(2 * expire.BATCH + 5)
        self.assertEqual(2 * expire.BATCH + 5, self.expire().succeeded)
        self.assertEqual(set(), self.left("login_throttles", "scope_key"))

    def test_stops_at_time_limit(self):
        self.throttles(1)
        self.assertEqual(0, self.expire(run_seconds=0).succeeded)
        self.assertIn("login_throttles", json.loads(self.output.getvalue().splitlines()[0])["remaining"])

    def test_failure_does_not_stop_others(self):
        self.throttles(1)
        with mock.patch.dict(os.environ, {"EVIDENCE_BUCKET": "no-such-bucket"}):
            self.assertEqual(1, worker.main(["expire"]))
        self.assertEqual(set(), self.left("login_throttles", "scope_key"))
        with mock.patch.object(expire, "unlinked_evidence", return_value=mock.Mock(side_effect=ServiceUnavailable("down"))):
            self.assertEqual(1, worker.main(["expire"]))

    def test_gives_up_before_member_request_does(self):
        self.admin.execute("INSERT INTO profile_username_reservations VALUES ('locked', now() - interval '1 minute')")
        with psycopg.connect(os.environ["ADMIN_DB_URL"]) as other:
            other.execute("SELECT 1 FROM profile_username_reservations FOR UPDATE")
            started = datetime.now(UTC)
            self.assertEqual(1, worker.main(["expire"]))
            self.assertLess(datetime.now(UTC) - started, timedelta(seconds=5))
        self.assertIn("LockNotAvailable", self.output.getvalue())

    def test_does_not_delete_row_renewed_while_waiting(self):
        self.admin.execute("INSERT INTO profile_username_reservations VALUES ('renewed', now() - interval '1 minute')")
        self.connection.execute("SET lock_timeout = 0")
        other = psycopg.connect(os.environ["ADMIN_DB_URL"])
        self.addCleanup(other.close)
        other.execute("UPDATE profile_username_reservations SET reserved_until = now() + interval '30 days'")
        threading.Timer(0.5, other.commit).start()
        self.assertEqual(0, expire.steps()["profile_username_reservations"](self.connection))
        self.assertEqual({"renewed"}, self.left("profile_username_reservations", "username"))

    def test_log_has_counts_without_values(self):
        self.report(self.snapshot(("reports/secret/1.webp", "1")))
        self.assertEqual(0, worker.main(["expire"]))
        lines = [json.loads(line) for line in self.output.getvalue().splitlines()]
        self.assertEqual(1, lines[-2]["counts"]["report_snapshots"])
        self.assertEqual(2, lines[-1]["succeeded"])
        self.assertNotIn("secret", self.output.getvalue())


if __name__ == "__main__":
    unittest.main()
