#!/usr/bin/env bash
# 검사 하나를 실행한다. run.sh가 호출한다.
# cases/의 파일이 이 함수와 변수를 사용한다.
# shellcheck disable=SC2034,SC2119,SC2120
set -euo pipefail

TESTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# local/compose.yaml과 같은 버전을 사용한다.
POSTGRES_IMAGE=postgres:18.7@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328
DB="plasurf-migrations-test-$1-$$"
export POSTGRES_PASSWORD=test-only FLYWAY_PASSWORD=test-only
trap 'docker rm -fv "$DB" >/dev/null 2>&1 || true' EXIT

FAILURES=0
pass() { echo "PASS $1"; }
fail() {
  echo "FAIL $1"
  echo "     $2"
  FAILURES=$((FAILURES + 1))
}

# 슈퍼유저로 SQL을 실행한다. SQL은 표준 입력이나 -c로 전달한다.
sql() { docker exec -i "$DB" psql -X -U postgres -d plasurf -v ON_ERROR_STOP=1 -qAt "$@"; }

flyway() {
  docker run --rm --network "container:$DB" \
    -e FLYWAY_URL=jdbc:postgresql://127.0.0.1:5432/plasurf \
    -e FLYWAY_USER=plasurf_migrate -e FLYWAY_PASSWORD "$FLYWAY_IMAGE" "$@"
}

# 실패하면 Flyway 출력을 남기고 검사를 끝낸다.
migrate() {
  local out
  out=$(flyway "$@" migrate 2>&1) || {
    echo "$out"
    return 1
  }
}

# 결과의 마지막 줄이 기대값과 같아야 한다.
equals() {
  local name=$1 want=$2 out
  if out=$(sql 2>&1) && [ "$(tail -n 1 <<<"$out")" = "$want" ]; then
    pass "$name"
  else
    fail "$name" "기대: [$want] 결과: [$out]"
  fi
}

# SQL이 실패하고 오류에 지정한 문구가 있어야 한다.
rejects() {
  local name=$1 want=$2 out
  if out=$(sql 2>&1); then
    fail "$name" "오류가 나지 않음: [$out]"
  elif [[ "$out" == *"$want"* ]]; then
    pass "$name"
  else
    fail "$name" "기대: [$want] 결과: [$out]"
  fi
}

LATEST=$(find "$TESTS/../sql" -name 'V*__*.sql' | sed -E 's/.*\/V([0-9]+)__.*/\1/' | sort -n | tail -n 1)
VERSION="SELECT max(version::int) FROM flyway_schema_history WHERE success"

docker run -d --name "$DB" -e POSTGRES_DB=plasurf -e POSTGRES_PASSWORD "$POSTGRES_IMAGE" >/dev/null
# 초기화 중인 서버는 소켓만 열므로 TCP로 확인한다.
for _ in $(seq 60); do
  if docker exec "$DB" pg_isready -q -h 127.0.0.1 -U postgres -d plasurf; then break; fi
  sleep 1
done
# 운영 README의 DB 역할과 같다. plasurf_admin, plasurf_worker, plasurf_consent, plasurf_import, plasurf_media는 필요한 검사에서 만든다.
sql <<'SQL'
CREATE ROLE plasurf_migrate LOGIN PASSWORD 'test-only';
CREATE ROLE plasurf_member LOGIN;
ALTER DATABASE plasurf OWNER TO plasurf_migrate;
SQL

# shellcheck source=/dev/null
source "$TESTS/cases/$1.sh"
[ "$FAILURES" -eq 0 ]
