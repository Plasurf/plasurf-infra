#!/usr/bin/env bash
# 장소 적재 검사. 임시 PostgreSQL에 실제 마이그레이션을 적용하고 가짜 저장소와 함께 적재 이미지로 테스트한다.
# 사용법: jobs/place-import/tests/run.sh
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ID="plasurf-place-import-test-$$"
# migrations/tests/case.sh, jobs/worker/tests/run.sh와 같은 버전을 사용한다.
POSTGRES_IMAGE=postgres:18.7@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328
STORAGE_IMAGE=fsouza/fake-gcs-server@sha256:797ce226d62f947c009dc40246b30cfb456b8473d8241407f9d6f2c04e4d69ef
export POSTGRES_PASSWORD=test-only FLYWAY_PASSWORD=test-only DB_PASSWORD=test-only
trap 'docker rm -fv "$ID-db" "$ID-storage" >/dev/null 2>&1 || true; docker image rm "$ID" "$ID-migrate" >/dev/null 2>&1 || true' EXIT

docker build -q -t "$ID" "$ROOT/jobs/place-import" >/dev/null
docker build -q -t "$ID-migrate" "$ROOT/migrations" >/dev/null

docker run -d --name "$ID-db" -e POSTGRES_DB=plasurf -e POSTGRES_PASSWORD "$POSTGRES_IMAGE" >/dev/null
docker run -d --name "$ID-storage" --network "container:$ID-db" "$STORAGE_IMAGE" \
  -scheme http -port 4443 -backend memory -public-host 127.0.0.1:4443 >/dev/null
# 초기화 중인 서버는 소켓만 열므로 TCP로 확인한다.
for _ in $(seq 60); do
  if docker exec "$ID-db" pg_isready -q -h 127.0.0.1 -U postgres -d plasurf; then break; fi
  sleep 1
done
docker exec -i "$ID-db" psql -X -U postgres -d plasurf -v ON_ERROR_STOP=1 -q <<'SQL'
CREATE ROLE plasurf_migrate LOGIN PASSWORD 'test-only';
CREATE ROLE plasurf_import LOGIN PASSWORD 'test-only';
ALTER DATABASE plasurf OWNER TO plasurf_migrate;
SQL
docker run --rm --network "container:$ID-db" -e FLYWAY_URL=jdbc:postgresql://127.0.0.1:5432/plasurf \
  -e FLYWAY_USER=plasurf_migrate -e FLYWAY_PASSWORD "$ID-migrate" -q migrate

docker run --rm --network "container:$ID-db" -v "$ROOT/jobs/place-import/tests:/tests:ro" \
  -e PYTHONPATH=/app -e PYTHONDONTWRITEBYTECODE=1 \
  -e DB_URL=postgresql://127.0.0.1:5432/plasurf -e DB_USERNAME=plasurf_import -e DB_PASSWORD \
  -e ADMIN_DB_URL=postgresql://postgres:test-only@127.0.0.1:5432/plasurf \
  -e IMPORTS_BUCKET=imports-x -e TARGET_ENVIRONMENT=test -e "IMAGE_DIGEST=sha256:$(printf 'a%.0s' {1..64})" \
  -e STORAGE_EMULATOR_HOST=http://127.0.0.1:4443 -e GOOGLE_CLOUD_PROJECT=test \
  --entrypoint python "$ID" -m unittest discover -s /tests -v
