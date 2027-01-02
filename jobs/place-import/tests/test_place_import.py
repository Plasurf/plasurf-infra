import contextlib
import dataclasses
import hashlib
import io
import json
import os
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

import database
import place_import
import psycopg
import source
from google.cloud import storage
from samples import MAPPING, base, codes, mapping_for, row, stores

PREFIX = "semas/20260930"
STORES_NAME = "소상공인시장진흥공단_상가(상권)정보_서울_202609.csv"


def execute(argv, mapping):
    out = io.StringIO()
    with mock.patch.object(source, "load_mapping", return_value=mapping), contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        status = place_import.main(argv)
    return status, out.getvalue()


class PrepareTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.rows = base()
        (self.folder / "codes.csv").write_bytes(codes())
        self.write_zip({f"폴더/{STORES_NAME}": stores(self.rows), "다른_부산_202609.csv": b"x"})

    def write_zip(self, files):
        with zipfile.ZipFile(self.folder / "a.zip", "w") as archive:
            for name, content in files.items():
                archive.writestr(name, content)

    def prepare(self, mapping=None, at="2026-11-07T14:55:00+09:00"):
        argv = ["prepare", "--zip", f"{self.folder}/a.zip", "--codes", f"{self.folder}/codes.csv", "--output", f"{self.folder}/out"]
        return execute([*argv, "--stores-fetched-at", at, "--codes-fetched-at", "2026-11-08T00:00:00+09:00"], mapping or mapping_for(self.rows))

    def test_manifest(self):
        status, out = self.prepare()
        self.assertEqual(status, 0, out)
        root = self.folder / "out" / PREFIX
        content = stores(self.rows)
        self.assertEqual((root / "source/stores-seoul.csv").read_bytes(), content)
        self.assertEqual((root / "source/category-codes.csv").read_bytes(), codes())
        manifest = json.loads((root / "manifest.json").read_text())
        self.assertEqual(
            manifest["files"]["source/stores-seoul.csv"],
            {"datasetId": "15083033", "originalName": STORES_NAME, "fetchedAt": "2026-11-07T14:55:00+09:00", "size": len(content), "sha256": hashlib.sha256(content).hexdigest()},
        )
        self.assertEqual(manifest["archive"]["sha256"], hashlib.sha256((self.folder / "a.zip").read_bytes()).hexdigest())
        self.assertIn("이미 있는 폴더", self.prepare()[1])

    def test_rejects(self):
        for message, kwargs in {"시간대": {"at": "2026-11-07T14:55:00"}, "미래": {"at": "2999-01-01T00:00:00+09:00"}, "원천 행 수": {"mapping": MAPPING}}.items():
            with self.subTest(message):
                status, out = self.prepare(**kwargs)
                self.assertEqual(status, 1)
                self.assertIn(message, out)
        self.assertFalse((self.folder / "out" / PREFIX / "manifest.json").exists())

    def test_rejects_zip_without_seoul(self):
        self.write_zip({"다른.csv": b"x"})
        self.assertIn("하나가 아니다", self.prepare()[1])


class JobTest(unittest.TestCase):
    def setUp(self):
        self.db = psycopg.connect(os.environ["ADMIN_DB_URL"], autocommit=True)
        self.addCleanup(self.db.close)
        self.db.execute("TRUNCATE places, place_categories, place_external_ids, place_category_mappings CASCADE")
        for code, icon in MAPPING.icons.items():
            self.db.execute("INSERT INTO place_categories (id, code, name, icon_code, created_at, updated_at) VALUES (uuidv7(), %s, %s, %s, now(), now())", (code, code, icon))
        self.client = storage.Client()
        self.bucket = self.client.bucket(os.environ["IMPORTS_BUCKET"])
        if not self.bucket.exists():
            self.bucket.create()
        for blob in list(self.client.list_blobs(self.bucket)):
            blob.delete()
        self.rows = [*base(), row("A1", 상호명="_첫 가게)", 지점명="강남점", 층정보="2"), row("A2", 상호명=" "), row("A3", "Z99999")]
        self.upload(self.rows)

    def upload(self, rows, **changes):
        self.mapping = mapping_for(rows)
        files = {"source/stores-seoul.csv": ("15083033", stores(rows)), "source/category-codes.csv": ("15067631", codes())}
        manifest = {
            "provider": "semas",
            "baseDate": "20260930",
            "files": {
                path: {"datasetId": dataset, "fetchedAt": "2026-11-07T14:55:00+09:00", "size": len(content), "sha256": hashlib.sha256(content).hexdigest()}
                for path, (dataset, content) in files.items()
            },
            **changes,
        }
        for path, (_, content) in files.items():
            self.put(path, content)
        self.put("manifest.json", json.dumps(manifest).encode())

    def put(self, path, content):
        self.bucket.blob(f"{PREFIX}/{path}").upload_from_string(content)

    def run_cli(self, *argv, mapping=None):
        """종료 코드, 출력과 결과 파일"""
        status, out = execute(list(argv), mapping or self.mapping)
        run_id = out.split("실행 ID: ")[1].split("\n")[0]
        result = json.loads(self.bucket.blob(f"{PREFIX}/runs/{run_id}/result.json").download_as_bytes())
        self.assertEqual(result["runId"], run_id)
        self.assertEqual(result["succeeded"], status == 0, out)
        return status, out, result

    def preview(self, **kwargs):
        status, out, result = self.run_cli("preview", **kwargs)
        self.assertEqual(status, 0, out)
        return result["runId"]

    def count(self, table):
        return self.db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]

    def test_preview_then_apply(self):
        status, out, result = self.run_cli("preview")
        self.assertEqual(status, 0, out)
        self.assertEqual([self.count(t) for t in ("places", "place_category_mappings")], [0, 0])
        self.assertEqual(result["places"]["new"], 26)
        self.assertEqual(result["places"]["held"], 2)
        self.assertEqual(result["newMappings"], 89)
        self.assertEqual(result["source"]["heldRows"], [{"externalId": "A2", "reason": "NAME_MISSING"}])
        self.assertEqual(result["source"]["heldByReason"], {"UNMAPPED_CATEGORY": 1, "NAME_MISSING": 1})
        self.assertEqual(result["source"]["districts"]["11110"], {"name": "종로구", "sourceRows": 4, "candidates": 3})
        self.assertEqual(result["source"]["names"], {"JOINED_BRANCH": 1, "LEADING_SYMBOL": 1, "NAME_MISSING": 1})
        self.assertEqual(result["source"]["nameReview"], [{"externalId": "A1", "reason": "UNPAIRED_PARENTHESIS"}])
        self.assertEqual(result["input"]["environment"], "test")
        self.assertNotIn("첫 가게", json.dumps(result, ensure_ascii=False) + out)

        status, out, applied = self.run_cli("apply", "--preview", result["runId"])
        self.assertEqual(status, 0, out)
        self.assertEqual(applied["previewRunId"], result["runId"])
        self.assertEqual((applied["applied"]["created"], applied["applied"]["registeredTotal"]), (26, 26))
        self.assertEqual(self.count("place_category_mappings"), 89)
        saved = self.db.execute(
            """
            SELECT p.name, p.detail_location, p.sido, p.sigungu, p.eupmyeondong, p.sigungu_code, p.legal_dong_code, p.longitude, p.latitude,
                   p.business_status, p.business_status_source, p.description, c.code, a.is_primary, e.source_category, e.source_payload,
                   e.fetched_at = '2026-11-07T05:55:00Z', uuid_extract_version(p.id)
            FROM places p JOIN place_external_ids e ON e.place_id = p.id
            JOIN place_category_assignments a ON a.place_id = p.id JOIN place_categories c ON c.id = a.category_id
            WHERE e.external_id = 'A1'
            """
        ).fetchall()
        self.assertEqual(
            saved,
            [("첫 가게)강남점", "2층", "서울특별시", "종로구", "청운동", None, None, 126.97, 37.58, "OPERATING", None, None, "cafe", True, "I21201", None, True, 7)],
        )

        # 다시 실행하면 이미 적재한 장소는 건너뛴다.
        status, out, again = self.run_cli("apply", "--preview", result["runId"])
        self.assertEqual((status, again["applied"]["created"], again["places"]["existing"]), (0, 0, 26), out)
        self.assertEqual(self.count("places"), 26)

    def test_failed_row_is_isolated_and_retried(self):
        run_id = self.preview()
        # DB에서만 거절되는 행을 흉내 낸다.
        self.db.execute("ALTER TABLE places ADD CONSTRAINT test_only CHECK (name <> '첫 가게)강남점')")
        try:
            status, out, result = self.run_cli("apply", "--preview", run_id)
        finally:
            self.db.execute("ALTER TABLE places DROP CONSTRAINT test_only")
        self.assertEqual(status, 1)
        self.assertEqual(result["applied"]["failedRows"], [{"externalId": "A1", "reason": "23514"}])
        self.assertEqual(result["applied"]["created"], 25)
        self.assertEqual([self.count(t) for t in ("places", "place_category_assignments", "place_external_ids")], [25, 25, 25])
        self.assertNotIn("첫 가게", out)

        status, out, result = self.run_cli("apply", "--preview", run_id)
        self.assertEqual((status, result["applied"]["created"]), (0, 1), out)
        self.assertEqual(self.count("places"), 26)

    def test_stops_when_every_row_fails(self):
        run_id = self.preview()
        self.db.execute("ALTER TABLE places ADD CONSTRAINT test_only CHECK (false)")
        try:
            with mock.patch.object(database, "MAX_FAILURES", 3):
                status, out, result = self.run_cli("apply", "--preview", run_id)
        finally:
            self.db.execute("ALTER TABLE places DROP CONSTRAINT test_only")
        self.assertEqual((status, result["applied"]["failed"], result["applied"]["unfinished"]), (1, 3, 23))
        self.assertIn("실패가 3건에 이르렀다", out)

    def test_lost_connection(self):
        run_id = self.preview()
        original = database.add_places
        calls = []

        def drop(connection, *args):
            calls.append(1)
            if len(calls) == 2:
                self.db.execute("SELECT pg_terminate_backend(%s)", (connection.info.backend_pid,))
            original(connection, *args)

        with mock.patch.object(database, "BATCH", 10), mock.patch.object(database, "add_places", drop):
            status, out, result = self.run_cli("apply", "--preview", run_id)
        self.assertEqual((status, result["applied"]["created"], result["applied"]["unfinished"]), (1, 10, 16))
        self.assertIn("연결이 끊겼다", out)
        self.assertEqual(self.run_cli("apply", "--preview", run_id)[2]["applied"]["registeredTotal"], 26)

    def test_apply_requires_same_preview(self):
        run_id = self.preview()
        other_image = {"IMAGE_DIGEST": "sha256:" + "b" * 64}
        cases = {
            "imageDigest": (other_image, None),
            "environment": ({"TARGET_ENVIRONMENT": "other"}, None),
            "mappingVersion": ({}, dataclasses.replace(self.mapping, version="other")),
            "mappingSha256": ({}, dataclasses.replace(self.mapping, sha256="other")),
        }
        for name, (env, mapping) in cases.items():
            with self.subTest(name), mock.patch.dict(os.environ, env):
                status, out, result = self.run_cli("apply", "--preview", run_id, mapping=mapping)
                self.assertEqual(status, 1)
                self.assertIn(f"preview와 다르다: {name}.", out)
        self.upload([*self.rows, row("A9")])
        self.assertIn("preview와 다르다: manifestSha256, fileSha256.", self.run_cli("apply", "--preview", run_id)[1])
        self.assertEqual([self.count(t) for t in ("places", "place_category_mappings")], [0, 0])

    def test_apply_rejects_other_runs(self):
        good = self.preview()
        self.db.execute("UPDATE place_categories SET active = false WHERE code = 'cafe'")
        status, out, failed = self.run_cli("preview")
        self.assertEqual(status, 1)
        self.db.execute("UPDATE place_categories SET active = true")
        self.assertIn("성공한 preview가 아니다", self.run_cli("apply", "--preview", failed["runId"])[1])
        self.assertIn("파일이 없거나", self.run_cli("apply", "--preview", good[:-8] + "00000000")[1])
        for bad in ("../x", good.replace("preview", "apply")):
            self.assertIn("실행 ID를 적는다", self.run_cli("apply", "--preview", bad)[1])
        self.assertEqual(self.count("places"), 0)

    def test_changed_file_is_rejected(self):
        for path in ("source/stores-seoul.csv", "source/category-codes.csv"):
            with self.subTest(path):
                self.upload(self.rows)
                run_id = self.preview()
                blob = self.bucket.blob(f"{PREFIX}/{path}")
                self.put(path, blob.download_as_bytes().replace("카페".encode("cp949" if "codes" in path else "utf-8"), "커피".encode("cp949" if "codes" in path else "utf-8")))
                for argv in (["preview"], ["apply", "--preview", run_id]):
                    self.assertIn(f"{path}의 크기나 SHA-256", self.run_cli(*argv)[1])
        self.assertEqual(self.count("places"), 0)

    def test_manifest_is_checked(self):
        for message, changes in {"배포본": {"baseDate": "20261231"}, "형식": {"files": {}}}.items():
            with self.subTest(message):
                self.upload(self.rows, **changes)
                self.assertIn(message, self.run_cli("preview")[1])

    def test_category_problems(self):
        run_id = self.preview()
        for message, sql in {
            "등록되지 않았다: other": "DELETE FROM place_categories WHERE code = 'other'",
            "아이콘이 다르다": "UPDATE place_categories SET icon_code = 'x' WHERE code = 'bar'",
            "비활성 상태다: cafe": "UPDATE place_categories SET active = false WHERE code = 'cafe'",
        }.items():
            self.db.execute(sql)
            with self.subTest(message):
                for argv in (["preview"], ["apply", "--preview", run_id]):
                    status, out, result = self.run_cli(*argv)
                    self.assertIn(message, out)
                    self.assertTrue(result["issues"])
        self.assertEqual([self.count(t) for t in ("places", "place_category_mappings")], [0, 0])

    def test_unused_category_may_be_inactive(self):
        self.db.execute("UPDATE place_categories SET active = false WHERE code = 'other'")
        self.preview()

    def test_existing_mappings(self):
        add = "INSERT INTO place_category_mappings (provider, source_category, category_id, created_at) SELECT 'semas', 'I21201', id, now() FROM place_categories WHERE code = %s"
        self.db.execute(add, ("cafe",))
        status, out, result = self.run_cli("preview")
        self.assertEqual((status, result["newMappings"]), (0, 88), out)
        self.assertEqual(self.run_cli("apply", "--preview", result["runId"])[0], 0)
        self.assertEqual(self.count("place_category_mappings"), 89)

        self.db.execute("UPDATE place_category_mappings SET category_id = (SELECT id FROM place_categories WHERE code = 'bar') WHERE source_category = 'I21201'")
        self.assertIn("매핑이 다르다: I21201", self.run_cli("apply", "--preview", result["runId"])[1])

    def test_one_apply_at_a_time(self):
        run_id = self.preview()
        self.db.execute("SELECT pg_advisory_lock(%s)", (database.LOCK,))
        self.assertIn("다른 apply가 실행 중", self.run_cli("apply", "--preview", run_id)[1])
        self.assertEqual(self.count("places"), 0)

    def test_result_must_be_writable_before_db(self):
        run_id = self.preview()
        with mock.patch.object(place_import.ImportsBucket, "create", side_effect=OSError("쓸 수 없음")):
            self.assertEqual(execute(["apply", "--preview", run_id], self.mapping)[0], 1)
        self.assertEqual(self.count("places"), 0)

    def test_preview_cannot_write(self):
        with database.connect(os.environ["DB_URL"], os.environ["DB_USERNAME"], os.environ["DB_PASSWORD"], read_only=True) as connection:
            with self.assertRaises(psycopg.errors.ReadOnlySqlTransaction):
                connection.execute("INSERT INTO place_category_mappings (provider, source_category, created_at) VALUES ('x', 'x', now())")
