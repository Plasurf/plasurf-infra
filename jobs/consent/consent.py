"""동의 문서를 등록하는 CLI. 사용법은 README.md에 있다."""

import argparse
import hashlib
import os
import re
import sys
from dataclasses import dataclass
from datetime import date, datetime
from zoneinfo import ZoneInfo

import psycopg
from google.api_core.exceptions import GoogleAPIError
from google.auth.exceptions import GoogleAuthError
from google.cloud import storage
from requests.exceptions import RequestException

# plasurf-docs design/data-model.md "동의 문서 종류"
CODES = ("termsOfService", "privacy", "locationInformation")
# plasurf-docs infrastructure/deployment.md "객체 저장소"
MAX_BYTES = 1024 * 1024
KST = ZoneInfo("Asia/Seoul")


class Rejected(Exception):
    """등록하지 않고 중단해야 하는 이유. 메시지를 운영자에게 그대로 보여 준다."""


@dataclass(frozen=True)
class Document:
    code: str
    version: str
    title: str
    effective_at: datetime

    @property
    def key(self) -> str:
        return f"{self.code}/{self.version}.md"


def parse_document(code: str, version: str, title: str, effective_at: str) -> Document:
    if code not in CODES:
        raise Rejected(f"문서 코드는 {', '.join(CODES)} 중 하나여야 한다: {code}")
    if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", version):
        raise Rejected(f"버전은 시행일을 YYYY-MM-DD로 적는다: {version}")
    try:
        effective_date = date.fromisoformat(version)
    except ValueError:
        raise Rejected(f"버전이 없는 날짜다: {version}") from None
    title = title.strip()
    if not title or not title.isprintable():
        raise Rejected("제목은 비어 있거나 줄바꿈 같은 제어 문자를 포함할 수 없다")
    try:
        at = datetime.fromisoformat(effective_at)
    except ValueError:
        raise Rejected(f"적용 시각을 읽을 수 없다. 예: {version}T00:00:00+09:00") from None
    if at.tzinfo is None:
        raise Rejected(f"적용 시각에 시간대가 없다. 예: {version}T00:00:00+09:00")
    if at.astimezone(KST).date() != effective_date:
        raise Rejected(f"적용 시각의 한국 날짜가 버전과 다르다: {at.astimezone(KST).isoformat()}")
    return Document(code, version, title, at)


def check_content(content: bytes) -> None:
    if len(content) > MAX_BYTES:
        raise Rejected("파일이 1 MiB를 넘는다")
    try:
        text = content.decode("utf-8")
    except UnicodeDecodeError:
        raise Rejected("파일이 UTF-8이 아니다") from None
    if not text.strip():
        raise Rejected("파일이 비어 있다")


def read_content(client: storage.Client, bucket: str, key: str) -> bytes:
    blob = client.bucket(bucket).get_blob(key, timeout=30)
    if blob is None:
        raise Rejected(f"파일이 없다: gs://{bucket}/{key}")
    # 큰 파일은 내려받기 전에 막는다.
    if blob.size > MAX_BYTES:
        raise Rejected("파일이 1 MiB를 넘는다")
    # 크기를 확인한 그 파일만 읽는다. 사이에 교체되면 실패한다.
    return blob.download_as_bytes(if_generation_match=blob.generation, timeout=30)


def check_registrable(connection: psycopg.Connection, document: Document) -> None:
    """등록할 수 없는 상태를 미리 알린다. 동시에 등록하는 경우는 register의 INSERT가 막는다."""
    if connection.execute(
        "SELECT 1 FROM consent_document_versions WHERE consent_code = %s AND version = %s",
        (document.code, document.version),
    ).fetchone():
        raise Rejected(f"이미 등록된 버전이다: {document.code} {document.version}")
    same_time = connection.execute(
        "SELECT version FROM consent_document_versions WHERE consent_code = %s AND effective_at = %s",
        (document.code, document.effective_at),
    ).fetchone()
    if same_time:
        raise Rejected(f"같은 적용 시각의 버전이 있다: {document.code} {same_time[0]}")
    if connection.execute("SELECT %s < now()", (document.effective_at,)).fetchone()[0]:
        raise Rejected("적용 시각이 이미 지났다. 게시 시각보다 빠를 수 없다")


def register(connection: psycopg.Connection, document: Document, digest: bytes) -> datetime:
    row = connection.execute(
        """
        INSERT INTO consent_document_versions
            (consent_code, version, title, content_key, content_hash, published_at, effective_at)
        VALUES (%s, %s, %s, %s, %s, now(), %s)
        ON CONFLICT DO NOTHING
        RETURNING published_at
        """,
        (document.code, document.version, document.title, document.key, digest, document.effective_at),
    ).fetchone()
    if row is None:
        raise Rejected("다른 실행이 같은 버전이나 적용 시각을 먼저 등록했다")
    return row[0]


def run(args: argparse.Namespace) -> None:
    document = parse_document(args.code, args.version, args.title, args.effective_at)
    content = read_content(storage.Client(), required_env("LEGAL_BUCKET"), document.key)
    check_content(content)
    digest = hashlib.sha256(content)

    print(f"문서: {document.code} {document.version}")
    print(f"제목: {document.title}")
    print(f"파일: {document.key} ({len(content)}바이트)")
    print(f"SHA-256: {digest.hexdigest()}")
    print(f"적용 시각: {document.effective_at.astimezone(KST).isoformat()}")

    if args.mode == "apply" and args.sha256.lower() != digest.hexdigest():
        raise Rejected("파일이 preview에서 확인한 것과 다르다")

    # 블록을 정상적으로 빠져나올 때 커밋하고, 예외가 나면 되돌린다.
    with psycopg.connect(
        required_env("DB_URL"),
        user=required_env("DB_USERNAME"),
        password=required_env("DB_PASSWORD"),
        connect_timeout=10,
    ) as connection:
        check_registrable(connection, document)
        published_at = register(connection, document, digest.digest()) if args.mode == "apply" else None

    if published_at:
        print(f"등록했다. 게시 시각: {published_at.astimezone(KST).isoformat()}")
    else:
        print("등록할 수 있다. 아직 등록하지 않았다.")


def required_env(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise Rejected(f"환경 변수 {name}이 필요하다")
    return value


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="consent", description="동의 문서를 확인하고 등록한다")
    modes = parser.add_subparsers(dest="mode", required=True)
    for mode, description in (("preview", "파일과 등록 가능 여부만 확인한다"), ("apply", "문서를 등록한다")):
        command = modes.add_parser(mode, help=description, description=description)
        command.add_argument("--code", required=True, help=", ".join(CODES))
        command.add_argument("--version", required=True, help="한국 시간 기준 시행일 YYYY-MM-DD")
        command.add_argument("--title", required=True, help="가입 화면에 표시할 제목")
        command.add_argument("--effective-at", required=True, help="적용 시각. 예: 2027-01-01T00:00:00+09:00")
        if mode == "apply":
            command.add_argument("--sha256", required=True, help="preview에서 확인한 SHA-256")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        run(args)
    except Rejected as e:
        print(f"중단: {e}", file=sys.stderr)
        return 1
    except (GoogleAPIError, GoogleAuthError, RequestException) as e:
        print(f"중단: 저장소를 읽지 못했다 ({type(e).__name__}): {e}", file=sys.stderr)
        return 1
    except psycopg.Error as e:
        print(f"중단: DB 작업에 실패했다 ({type(e).__name__}): {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
