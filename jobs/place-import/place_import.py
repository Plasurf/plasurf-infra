"""상권정보 첫 적재 CLI. 사용법은 README.md에 있다."""

import argparse
import hashlib
import io
import json
import os
import re
import secrets
import sys
import unicodedata
import zipfile
from collections import Counter
from datetime import UTC, datetime
from pathlib import Path

import database
import psycopg
import source
from bucket import ImportsBucket, MissingObject
from google.api_core.exceptions import GoogleAPIError
from google.auth.exceptions import GoogleAuthError
from requests.exceptions import RequestException

MAPPING_PATH = str(Path(__file__).with_name("mapping.json"))
STORES = "source/stores-seoul.csv"
CODES = "source/category-codes.csv"
DATASETS = {STORES: "15083033", CODES: "15067631"}
MAX_SMALL_FILE = 1024 * 1024
STORAGE_ERRORS = (GoogleAPIError, GoogleAuthError, RequestException)


class Rejected(Exception):
    """중단해야 하는 이유. 메시지를 운영자에게 그대로 보여 준다."""


def prefix(mapping: source.Mapping) -> str:
    return f"{database.PROVIDER}/{mapping.base_date}"


def required_env(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise Rejected(f"환경 변수 {name}이 필요하다")
    return value


def parse_time(value: str, name: str) -> datetime:
    try:
        at = datetime.fromisoformat(value)
    except ValueError:
        raise Rejected(f"{name}을 읽을 수 없다. 예: 2026-11-07T14:55:00+09:00") from None
    if at.tzinfo is None:
        raise Rejected(f"{name}에 시간대가 없다. 예: 2026-11-07T14:55:00+09:00")
    if at > datetime.now(UTC):
        raise Rejected(f"{name}이 미래다: {value}")
    return at


# prepare: 운영자 PC에서 배포 ZIP과 코드표로 업로드할 폴더를 만든다.


def find_stores(archive: zipfile.ZipFile, mapping: source.Mapping) -> zipfile.ZipInfo:
    name = f"소상공인시장진흥공단_상가(상권)정보_서울_{mapping.base_date[:6]}.csv"
    found = [item for item in archive.infolist() if unicodedata.normalize("NFC", Path(item.filename).name) == name]
    if len(found) != 1:
        raise Rejected(f"ZIP에 서울 상가 목록이 하나가 아니다: {name} {len(found)}개")
    return found[0]


def copy_hashed(reader, path: Path) -> dict:
    size, digest = 0, hashlib.sha256()
    with open(path, "xb") as out:
        while chunk := reader.read(1024 * 1024):
            out.write(chunk)
            size += len(chunk)
            digest.update(chunk)
    return {"size": size, "sha256": digest.hexdigest()}


def prepare(args: argparse.Namespace, mapping: source.Mapping) -> None:
    times = {
        STORES: parse_time(args.stores_fetched_at, "--stores-fetched-at"),
        CODES: parse_time(args.codes_fetched_at, "--codes-fetched-at"),
    }
    root = Path(args.output) / prefix(mapping)
    if root.exists():
        raise Rejected(f"이미 있는 폴더다. 지우거나 다른 폴더를 지정한다: {root}")
    try:
        archive = zipfile.ZipFile(args.zip)
    except zipfile.BadZipFile:
        raise Rejected("ZIP 파일이 아니다") from None
    with archive:
        item = find_stores(archive, mapping)
        (root / "source").mkdir(parents=True)
        with archive.open(item) as reader:
            stores = copy_hashed(reader, root / STORES)
        stores_name = Path(item.filename).name
    with open(args.codes, "rb") as reader:
        codes = copy_hashed(reader, root / CODES)
    with open(args.zip, "rb") as reader:
        archive_sha256 = hashlib.file_digest(reader, "sha256").hexdigest()

    with open(root / STORES, "rb") as stream:
        scan = source.scan_stores(stream, source.read_codes((root / CODES).read_bytes()), mapping)
    print_scan(scan)
    if scan.issues:
        raise Rejected("입력이 기준과 달라 입력 명세를 만들지 않았다:\n- " + "\n- ".join(scan.issues))

    def entry(path: str, name: str, facts: dict) -> dict:
        return {
            "datasetId": DATASETS[path],
            "originalName": unicodedata.normalize("NFC", name),
            "fetchedAt": times[path].isoformat(),
            **facts,
        }

    manifest = {
        "provider": database.PROVIDER,
        "baseDate": mapping.base_date,
        "archive": {
            "datasetId": DATASETS[STORES],
            "originalName": unicodedata.normalize("NFC", Path(args.zip).name),
            "sha256": archive_sha256,
        },
        "files": {STORES: entry(STORES, stores_name, stores), CODES: entry(CODES, Path(args.codes).name, codes)},
    }
    content = json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    (root / "manifest.json").write_text(content, encoding="utf-8")
    print(f"만들었다: {root}")
    print(f"manifest.json SHA-256: {hashlib.sha256(content.encode()).hexdigest()}")


# preview, apply: Cloud Run Job에서 버킷의 입력으로 실행한다.


def read_manifest(imports: ImportsBucket, mapping: source.Mapping) -> tuple[dict, str]:
    content = imports.read("manifest.json", MAX_SMALL_FILE)
    try:
        manifest = json.loads(content)
        files = manifest["files"]
        facts = {path: (files[path]["size"], files[path]["sha256"], files[path]["datasetId"]) for path in DATASETS}
        fetched = datetime.fromisoformat(files[STORES]["fetchedAt"])
        provider, base_date = manifest["provider"], manifest["baseDate"]
    except (ValueError, KeyError, TypeError):
        raise Rejected("manifest.json의 형식이 다르다") from None
    if (provider, base_date) != (database.PROVIDER, mapping.base_date):
        raise Rejected(f"manifest.json의 배포본이 다르다: {provider} {base_date}")
    if any(facts[path][2] != dataset for path, dataset in DATASETS.items()):
        raise Rejected("manifest.json의 데이터셋 번호가 다르다")
    if fetched.tzinfo is None:
        raise Rejected("manifest.json의 수집 시각에 시간대가 없다")
    return manifest, hashlib.sha256(content).hexdigest()


def read_source(imports: ImportsBucket, manifest: dict, mapping: source.Mapping) -> source.Scan:
    """CSV를 끝까지 읽어 크기와 SHA-256을 확인한 결과만 돌려준다."""
    codes = imports.read(CODES, MAX_SMALL_FILE)
    verify(manifest, CODES, len(codes), hashlib.sha256(codes).hexdigest())
    with imports.open(STORES) as raw:
        reader = source.HashingReader(raw)
        scan = source.scan_stores(io.BufferedReader(reader, 1024 * 1024), source.read_codes(codes), mapping)
    verify(manifest, STORES, reader.size, reader.digest.hexdigest())
    return scan


def verify(manifest: dict, path: str, size: int, sha256: str) -> None:
    expected = manifest["files"][path]
    if (size, sha256) != (expected["size"], expected["sha256"]):
        raise Rejected(f"{path}의 크기나 SHA-256이 manifest.json과 다르다")


def input_facts(manifest: dict, manifest_sha256: str, mapping: source.Mapping) -> dict:
    """preview와 apply에서 같아야 하는 값"""
    return {
        "environment": required_env("TARGET_ENVIRONMENT"),
        "baseDate": mapping.base_date,
        "manifestSha256": manifest_sha256,
        "fileSha256": {path: manifest["files"][path]["sha256"] for path in DATASETS},
        "mappingVersion": mapping.version,
        "mappingSha256": mapping.sha256,
        "imageDigest": image_digest(),
    }


def image_digest() -> str:
    value = required_env("IMAGE_DIGEST")
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", value):
        raise Rejected("환경 변수 IMAGE_DIGEST가 이미지 digest가 아니다")
    return value


def check_preview(imports: ImportsBucket, run_id: str, facts: dict) -> None:
    if not re.fullmatch(r"[0-9]{8}T[0-9]{6}Z-preview-[0-9a-f]{8}", run_id):
        raise Rejected("--preview에는 성공한 preview의 실행 ID를 적는다")
    try:
        result = json.loads(imports.read(f"runs/{run_id}/result.json", 64 * MAX_SMALL_FILE))
        mode, succeeded, previous = result["mode"], result["succeeded"], result["input"]
    except (ValueError, KeyError, TypeError):
        raise Rejected("preview 결과의 형식이 다르다") from None
    if mode != "preview" or succeeded is not True:
        raise Rejected("성공한 preview가 아니다")
    different = [name for name in facts if not isinstance(previous, dict) or previous.get(name) != facts[name]]
    if different:
        raise Rejected(f"preview와 다르다: {', '.join(different)}. 새 preview를 검토한다")


def summarize(scan: source.Scan, mapping: source.Mapping) -> dict:
    reasons = Counter(reason for _, reason in scan.held)
    return {
        "sourceRows": scan.rows,
        "candidates": scan.category_candidates.total(),
        "sameDuplicates": scan.duplicates,
        "districts": {
            code: {"name": name, "sourceRows": scan.district_rows[code], "candidates": scan.district_candidates[code]}
            for code, name in source.DISTRICTS.items()
        },
        "categories": {code: scan.category_candidates[code] for code in mapping.icons},
        "excludedByCode": dict(sorted(scan.excluded.items())),
        # 매핑하지 않은 업종은 행이 많아 업종별 건수만 남긴다.
        "heldUnmappedByCode": dict(sorted(scan.unmapped.items())),
        "heldByReason": {"UNMAPPED_CATEGORY": scan.unmapped.total(), **dict(sorted(reasons.items()))},
        "heldRows": [{"externalId": external_id, "reason": reason} for external_id, reason in scan.held],
        "names": dict(sorted(scan.names.items())),
        "nameReview": [{"externalId": external_id, "reason": reason} for external_id, reason in scan.review],
        "unreadableFloors": dict(scan.unreadable_floors.most_common()),
    }


def print_scan(scan: source.Scan) -> None:
    print(f"원천 {scan.rows}행, 후보 {scan.category_candidates.total()}행, 등록할 수 있는 장소 {len(scan.places)}곳")
    print("카테고리별 후보: " + ", ".join(f"{code} {count}" for code, count in scan.category_candidates.most_common()))
    print(f"제외 {scan.excluded.total()}행, 매핑하지 않은 업종 {scan.unmapped.total()}행, 같은 값의 중복 {scan.duplicates}행")
    held = Counter(reason for _, reason in scan.held)
    print("보류한 후보: " + (", ".join(f"{reason} {count}" for reason, count in held.most_common()) or "없음"))
    print("장소명 처리: " + (", ".join(f"{kind} {count}" for kind, count in sorted(scan.names.items())) or "없음"))
    review = Counter(reason for _, reason in scan.review)
    print("적재 뒤 확인할 이름: " + (", ".join(f"{reason} {count}" for reason, count in review.most_common()) or "없음"))
    floors = ", ".join(f"{kind} {count}" for kind, count in scan.unreadable_floors.most_common(10))
    print(f"해석하지 못한 층 표기 {scan.unreadable_floors.total()}건: {floors or '없음'}", flush=True)


def run_job(args: argparse.Namespace, mapping: source.Mapping) -> None:
    started = datetime.now(UTC)
    run_id = f"{started:%Y%m%dT%H%M%SZ}-{args.mode}-{secrets.token_hex(4)}"
    imports = ImportsBucket(required_env("IMPORTS_BUCKET"), prefix(mapping))
    result = {
        "runId": run_id,
        "mode": args.mode,
        "succeeded": False,
        "startedAt": started.isoformat(),
        **({"previewRunId": args.preview} if args.mode == "apply" else {}),
    }
    print(f"실행 ID: {run_id}", flush=True)
    # 결과를 남길 수 있는지 DB에 쓰기 전에 확인한다. 강제로 멈춘 실행도 이 파일로 찾을 수 있다.
    imports.create(f"runs/{run_id}/started.json", result)
    try:
        execute(args, mapping, imports, result)
        result["succeeded"] = True
    except Exception as e:
        # 예상하지 못한 오류의 메시지에는 행의 값이 들어갈 수 있어 종류만 남긴다.
        result["error"] = str(e) if isinstance(e, (Rejected, MissingObject, source.SourceError)) else type(e).__name__
        raise
    finally:
        result["finishedAt"] = datetime.now(UTC).isoformat()
        imports.create(f"runs/{run_id}/result.json", result)
        print(f"결과 파일: {imports.prefix}/runs/{run_id}/result.json", flush=True)


def execute(args: argparse.Namespace, mapping: source.Mapping, imports: ImportsBucket, result: dict) -> None:
    manifest, manifest_sha256 = read_manifest(imports, mapping)
    facts = result["input"] = input_facts(manifest, manifest_sha256, mapping)
    if args.mode == "apply":
        check_preview(imports, args.preview, facts)

    scan = read_source(imports, manifest, mapping)
    result["source"] = summarize(scan, mapping)
    print_scan(scan)
    issues = list(scan.issues)

    with database.connect(
        required_env("DB_URL"), required_env("DB_USERNAME"), required_env("DB_PASSWORD"), read_only=args.mode == "preview"
    ) as connection:
        if args.mode == "apply" and not database.lock(connection):
            raise Rejected("다른 apply가 실행 중이다")
        categories, found = database.check_categories(connection, mapping)
        issues += found
        missing, found = database.check_mappings(connection, mapping, categories)
        issues += found
        result["issues"] = issues

        existing = database.existing_ids(connection)
        new = [place for place in scan.places if place.external_id not in existing]
        counts = result["places"] = {
            "new": len(new),
            "existing": len(scan.places) - len(new),
            "held": scan.unmapped.total() + len(scan.held),
            "newByCategory": dict(Counter(mapping.categories[place.source_category] for place in new)),
        }
        result["newMappings"] = len(missing)
        print(f"신규 {counts['new']}곳, 이미 적재 {counts['existing']}곳, 새 업종 매핑 {len(missing)}개", flush=True)
        if issues:
            raise Rejected("확인할 문제가 있다:\n- " + "\n- ".join(issues))
        if args.mode == "preview":
            return
        apply(connection, manifest, mapping, categories, missing, new, result)


def apply(connection, manifest: dict, mapping: source.Mapping, categories: dict, missing: list, new: list, result: dict) -> None:
    if missing:
        database.add_mappings(connection, missing, mapping, categories)
    fetched_at = datetime.fromisoformat(manifest["files"][STORES]["fetchedAt"])

    def progress(done: int, total: int) -> None:
        if done % 20000 < database.BATCH or done == total:
            print(f"진행 {done}/{total}", flush=True)

    applied = database.add_all(connection, new, mapping, categories, fetched_at, progress)
    result["applied"] = {
        "created": applied.created.total(),
        "createdByCategory": dict(applied.created),
        "failed": len(applied.failed),
        "failedByReason": dict(Counter(reason for _, reason in applied.failed)),
        "failedRows": [{"externalId": external_id, "reason": reason} for external_id, reason in applied.failed],
        "unfinished": applied.unfinished,
    }
    print(f"등록 {applied.created.total()}곳, 실패 {len(applied.failed)}곳, 끝내지 못함 {applied.unfinished}곳", flush=True)
    if applied.stopped:
        raise Rejected(f"{applied.stopped}. 원인을 해결하고 같은 preview로 다시 실행한다")
    result["applied"]["registeredTotal"] = database.count_registered(connection)
    print(f"DB에 등록된 상권정보 장소: {result['applied']['registeredTotal']}곳")
    if applied.failed:
        raise Rejected("저장하지 못한 장소가 있다. 결과 파일의 failedRows를 확인한다")


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="place_import", description="상권정보를 확인하고 공용 장소로 적재한다")
    modes = parser.add_subparsers(dest="mode", required=True)
    command = modes.add_parser("prepare", help="운영자 PC에서 업로드할 폴더와 입력 명세를 만든다")
    command.add_argument("--zip", required=True, help="공공데이터포털에서 받은 배포 ZIP")
    command.add_argument("--codes", required=True, help="공식 업종 코드표 CSV")
    command.add_argument("--stores-fetched-at", required=True, help="ZIP을 내려받은 시각. 예: 2026-11-07T14:55:00+09:00")
    command.add_argument("--codes-fetched-at", required=True, help="업종 코드표를 내려받은 시각")
    command.add_argument("--output", required=True, help="만들 위치")
    modes.add_parser("preview", help="DB에 쓰지 않고 입력과 반영할 건수를 확인한다")
    command = modes.add_parser("apply", help="확인한 preview와 같은 입력을 등록한다")
    command.add_argument("--preview", required=True, metavar="RUN_ID", help="검토한 성공 preview의 실행 ID")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        mapping = source.load_mapping(MAPPING_PATH)
        if args.mode == "prepare":
            prepare(args, mapping)
        else:
            run_job(args, mapping)
    except STORAGE_ERRORS as e:
        print(f"중단: 저장소 작업에 실패했다 ({type(e).__name__}): {e}", file=sys.stderr)
        return 1
    except (Rejected, MissingObject, source.SourceError, OSError) as e:
        print(f"중단: {e}", file=sys.stderr)
        return 1
    except psycopg.Error as e:
        # DB 오류 메시지에는 행의 값이 들어갈 수 있어 코드만 남긴다.
        print(f"중단: DB 작업에 실패했다 ({type(e).__name__} {e.sqlstate or ''})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
