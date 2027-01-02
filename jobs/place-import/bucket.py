"""imports 버킷의 입력을 읽고 실행 결과를 새 파일로 남긴다."""

import json
from typing import BinaryIO

from google.api_core.exceptions import Forbidden, PreconditionFailed
from google.cloud import storage


class MissingObject(Exception):
    """파일이 없거나 읽을 수 없다."""


class ImportsBucket:
    def __init__(self, name: str, prefix: str):
        self.bucket = storage.Client().bucket(name)
        self.prefix = prefix

    def _blob(self, path: str) -> storage.Blob:
        key = f"{self.prefix}/{path}"
        try:
            blob = self.bucket.get_blob(key, timeout=30)
        except Forbidden:
            # 목록 권한이 없어 없는 파일도 403으로 답한다.
            blob = None
        if blob is None:
            raise MissingObject(f"파일이 없거나 읽을 권한이 없다: {key}")
        return blob

    def read(self, path: str, max_bytes: int) -> bytes:
        blob = self._blob(path)
        if blob.size > max_bytes:
            raise MissingObject(f"파일이 너무 크다: {self.prefix}/{path}")
        return blob.download_as_bytes(if_generation_match=blob.generation, timeout=60)

    def open(self, path: str) -> BinaryIO:
        blob = self._blob(path)
        # 읽는 도중 파일이 바뀌면 실패한다.
        return blob.open("rb", if_generation_match=blob.generation, timeout=60)

    def create(self, path: str, data: dict) -> None:
        """같은 이름이 있으면 덮어쓰지 않는다. 실행 ID가 겹치지 않으므로 412는 재시도 전에 이미 저장된 경우다."""
        try:
            self.bucket.blob(f"{self.prefix}/{path}").upload_from_string(
                json.dumps(data, ensure_ascii=False, indent=1),
                content_type="application/json",
                if_generation_match=0,
                timeout=60,
            )
        except PreconditionFailed:
            pass
