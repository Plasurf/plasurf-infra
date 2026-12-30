"""주기 작업의 진입점. 작업 종류를 인자로 받아 한 번 실행한다. 사용법은 README.md에 있다."""

import argparse
import sys
import time

import psycopg
from google.auth.exceptions import GoogleAuthError

import audit
import expire
import media
import purge
from common import ConfigError, connect, log

TASKS = {"audit": audit.run, "expire": expire.run, "media": media.run, "purge": purge.run}


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="worker", description="주기 작업을 한 번 실행한다")
    parser.add_argument("task", choices=TASKS)
    task = parser.parse_args(argv).task

    started = time.monotonic()
    try:
        with connect() as connection:
            result = TASKS[task](connection)
    except (ConfigError, GoogleAuthError) as e:
        log("ERROR", f"작업을 시작하지 못했다: {e}", task=task, error=type(e).__name__)
        return 1
    except psycopg.Error as e:
        # DETAIL에는 행의 값이 들어갈 수 있어 첫 문장만 남긴다.
        log("ERROR", f"DB 작업에 실패했다: {e.diag.message_primary or e}", task=task, error=type(e).__name__)
        return 1

    log(
        "ERROR" if result.failed else "INFO",
        "작업을 마쳤다",
        task=task,
        succeeded=result.succeeded,
        failed=result.failed,
        lost=result.lost,
        seconds=round(time.monotonic() - started, 1),
    )
    return 1 if result.failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
