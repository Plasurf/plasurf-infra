#!/usr/bin/env bash
# 커밋 메시지의 Co-Authored-By 줄에 Claude 이름이나 Anthropic 주소가 있으면 실패한다.
# 사용법: .github/scripts/check-co-author.sh 커밋_범위   예: origin/main..HEAD
set -euo pipefail

range=${1:?커밋 범위가 필요하다}
found=$(git log -E -i --grep='^co-authored-by:.*(claude|anthropic)' --format='%h %s' "$range")

if [ -n "$found" ]; then
  echo "Co-Authored-By에 Claude 이름이나 Anthropic 주소가 있는 커밋:"
  echo "$found"
  echo "해당 줄을 지우고 커밋을 다시 만든다."
  exit 1
fi
echo "Co-Authored-By 검사 통과"
