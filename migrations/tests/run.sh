#!/usr/bin/env bash
# 마이그레이션 검사. cases/의 파일마다 임시 PostgreSQL을 하나씩 띄워 동시에 실행한다.
# 사용법: migrations/tests/run.sh [검사 이름...]   예: migrations/tests/run.sh admin_grants
set -euo pipefail

TESTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LOGS=$(mktemp -d)
export FLYWAY_IMAGE="plasurf-migrations-test:$$"
trap 'rm -rf "$LOGS"; docker image rm "$FLYWAY_IMAGE" >/dev/null 2>&1 || true' EXIT

# 운영과 같은 Dockerfile로 만든 이미지를 검사한다.
docker build -q -t "$FLYWAY_IMAGE" "$TESTS/.." >/dev/null

if [ $# -eq 0 ]; then
  for file in "$TESTS"/cases/*.sh; do set -- "$@" "$(basename "$file" .sh)"; done
fi

pids=()
for name in "$@"; do
  bash "$TESTS/case.sh" "$name" >"$LOGS/$name" 2>&1 &
  pids+=("$!")
done

failed=0
i=0
for name in "$@"; do
  status=0
  wait "${pids[$i]}" || status=$?
  i=$((i + 1))
  echo "== $name"
  cat "$LOGS/$name"
  if [ "$status" -ne 0 ]; then
    echo "== $name 실패"
    failed=1
  fi
done
exit "$failed"
