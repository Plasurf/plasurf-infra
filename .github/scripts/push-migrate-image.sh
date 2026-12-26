#!/usr/bin/env bash
# 마이그레이션 이미지를 올린다. 사용법: push-migrate-image.sh IMAGE
# 태그는 이미지 내용을 마지막으로 바꾼 커밋이다. 같은 태그가 이미 있으면 다시 만들지 않는다.
set -euo pipefail

image=${1:?이미지 주소를 지정하세요.}
cd "$(git rev-parse --show-toplevel)"

if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
  echo "전체 기록이 필요합니다. checkout에 fetch-depth: 0을 지정하세요." >&2
  exit 1
fi
if [ -n "$(git status --porcelain -- migrations)" ]; then
  echo "커밋하지 않은 마이그레이션 변경이 있습니다." >&2
  exit 1
fi

tag=$(git log -1 --format=%H -- migrations/Dockerfile migrations/sql)

digest() { docker buildx imagetools inspect "$image:$tag" --format '{{.Manifest.Digest}}'; }

if found=$(digest 2>&1); then
  result="이미 있음"
elif [[ $found == *"not found"* ]]; then
  # provenance를 빼서 이미지 하나가 저장소에서 버전 하나만 차지하게 한다.
  docker buildx build --platform linux/amd64 --provenance=false --load -t "$image:$tag" migrations
  docker push --quiet "$image:$tag" >/dev/null
  found=$(digest)
  result="올림"
else
  echo "이미지 저장소를 확인하지 못했습니다: $found" >&2
  exit 1
fi

echo "migrate $result: 커밋 $tag, $found" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
