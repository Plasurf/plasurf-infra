#!/usr/bin/env bash
# 운영 마이그레이션을 승인받기 전에 요청과 승인 설정을 확인하고, 승인자가 볼 내용을 남긴다.
# 환경 변수: COMMIT, DIGEST, GITHUB_REF, GITHUB_REPOSITORY, GH_TOKEN
set -euo pipefail

fail() { echo "$1" >&2; exit 1; }

[ "$GITHUB_REF" = refs/heads/main ] || fail "main에서만 실행할 수 있습니다."
[[ $COMMIT =~ ^[0-9a-f]{40}$ ]] || fail "commit에는 40자리 커밋을 입력하세요."
[[ $DIGEST =~ ^sha256:[0-9a-f]{64}$ ]] || fail "digest에는 sha256:으로 시작하는 값을 입력하세요."
git merge-base --is-ancestor "$COMMIT" HEAD || fail "main에 없는 커밋입니다."
[ "$(git log -1 --format=%H "$COMMIT" -- migrations/Dockerfile migrations/sql)" = "$COMMIT" ] || fail "마이그레이션 이미지를 만든 커밋이 아닙니다. CI 결과 요약의 커밋을 입력하세요."

environment=$(gh api "repos/$GITHUB_REPOSITORY/environments/production") || fail "production 환경을 확인하지 못했습니다. 환경과 승인자를 먼저 설정하세요."
jq -e 'any(.protection_rules[]; .type == "required_reviewers" and (.reviewers | length > 0))' <<<"$environment" >/dev/null ||
  fail "production 환경에 필수 승인자가 없습니다."
jq -e '.deployment_branch_policy.custom_branch_policies == true' <<<"$environment" >/dev/null ||
  fail "production 환경을 쓸 수 있는 브랜치가 main으로 제한되지 않았습니다."
branches=$(gh api "repos/$GITHUB_REPOSITORY/environments/production/deployment-branch-policies" --jq '[.branch_policies[] | "\(.type) \(.name)"] | join(",")') ||
  fail "production 환경의 브랜치 제한을 확인하지 못했습니다."
[ "$branches" = "branch main" ] || fail "production 환경은 main 브랜치만 허용해야 합니다."

latest=$(git log -1 --format=%H -- migrations/Dockerfile migrations/sql)
version=$(git ls-tree --name-only "$COMMIT" migrations/sql/ | sed -n 's#^migrations/sql/V\([0-9]*\)__.*#\1#p' | sort -n | tail -1)
[ -n "$version" ] || fail "이 커밋에는 마이그레이션이 없습니다."

{
  echo "## 운영 DB 마이그레이션 요청"
  echo
  echo "- 커밋: \`$COMMIT\`"
  echo "- 이미지: \`$DIGEST\`"
  echo "- 포함된 마지막 버전: V$version"
  if [ "$COMMIT" != "$latest" ]; then
    echo "- **주의: main의 최신 마이그레이션이 아닙니다.** 최신은 \`$latest\`입니다. 이미 더 새 버전을 적용했다면 회수한 권한이 다시 부여될 수 있으므로 승인하지 마세요."
  fi
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
