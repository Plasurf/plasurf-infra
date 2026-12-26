#!/usr/bin/env bash
# 지정한 이미지로 운영 migrate Job을 실행하고 끝날 때까지 기다린다.
# 환경 변수: COMMIT, DIGEST, REPOSITORY(REGION-docker.pkg.dev/PROJECT/저장소), CLOUDSDK_AUTH_ACCESS_TOKEN
# gcloud 출력에는 프로젝트 ID가 있어 공개 로그에 그대로 남기지 않는다.
set -euo pipefail

IFS=/ read -r host project _ <<<"$REPOSITORY"
region=${host%-docker.pkg.dev}
output=$(mktemp)

run_gcloud() { gcloud "$@" --project "$project" --region "$region" --quiet; }
summary() { echo "$1" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; }
fail() {
  summary "$1"
  sed -E -e 's#https?://[^[:space:]]+#<주소>#g' -e "s#$project#<프로젝트>#g" "$output" >&2
  exit 1
}

# 태그는 옮길 수 있으므로 승인받은 커밋과 digest가 여전히 같은 이미지인지 확인한다.
docker login -u oauth2accesstoken --password-stdin "https://$host" <<<"$CLOUDSDK_AUTH_ACCESS_TOKEN" >"$output" 2>&1 ||
  fail "이미지 저장소에 로그인하지 못했습니다. 마이그레이션은 실행하지 않았습니다."
found=$(docker buildx imagetools inspect "$REPOSITORY/migrate:$COMMIT" --format '{{.Manifest.Digest}}' 2>"$output") ||
  fail "이 커밋의 이미지를 확인하지 못했습니다. 마이그레이션은 실행하지 않았습니다."
[ "$found" = "$DIGEST" ] || fail "커밋의 이미지는 $found이며 승인받은 digest와 다릅니다. 마이그레이션은 실행하지 않았습니다."

run_gcloud run jobs update plasurf-migrate --image "$REPOSITORY/migrate@$DIGEST" >"$output" 2>&1 ||
  fail "Job의 이미지를 바꾸지 못했습니다. 마이그레이션은 실행하지 않았습니다."
execution=$(run_gcloud run jobs execute plasurf-migrate --wait --format 'value(metadata.name)' 2>"$output") ||
  fail "마이그레이션의 성공을 확인하지 못했습니다. 이 변경이 필요한 앱을 배포하지 말고 Cloud Run Job plasurf-migrate의 실행 기록을 확인하세요."

summary "마이그레이션 성공: 커밋 $COMMIT, $DIGEST, 실행 $execution"
