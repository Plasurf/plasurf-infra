# 작업 규칙

설계의 원본은 비공개 저장소 `plasurf-docs`다. 구현하면서 설계와 다른 점이나 정해지지 않은 점을 찾으면 그 저장소에 이슈로 남긴다.

## 브랜치와 PR

- `main`에서 브랜치를 만들고 PR로만 합친다. `main`에 직접 푸시할 수 없으며 관리자도 예외가 아니다.
- 브랜치 이름은 `type/내용`이다. 예: `feat/legal-bucket`, `fix/admin-target-lock-grant`
- CI가 통과해야 합칠 수 있다. squash로 합치므로 `main`에는 PR 하나가 커밋 하나로 남는다. 합친 브랜치는 원격에서 자동으로 지워진다.
- PR 하나에 목적 하나를 담는다. 본문에는 바꾼 이유, 적용 순서, 확인한 것과 확인하지 못한 것을 적는다.

## 커밋 메시지

한국어 `type(scope): 요약` 형식을 쓰고 PR 제목도 같게 쓴다. 예: `feat(db): 레이블 타입을 필수로 변경`

| type | 쓰는 경우 |
|---|---|
| `feat` | 기능 추가나 변경 |
| `fix` | 잘못된 동작 수정 |
| `refactor` | 동작을 바꾸지 않는 구조 변경 |
| `test` | 검사만 추가하거나 수정 |
| `docs` | 문서만 수정 |
| `ci` | GitHub Actions |
| `chore` | 의존성, 설정 등 그 밖의 변경 |

scope는 `infra`, `db`, `jobs`, `local` 중 하나이며 여러 영역에 걸치면 생략한다.

`Co-Authored-By` 줄에 Claude 이름이나 Anthropic 주소를 넣지 않는다. AI 도구가 붙인 줄도 지운다. CI가 PR의 커밋을 검사한다.

## 마이그레이션

- `main`에 합친 `V` 파일은 고치거나 지우지 않고 새 버전을 추가한다. 다른 저장소의 테스트와 이미 적용한 DB가 같은 파일을 사용한다.
- 테이블을 추가하면 서비스 역할의 권한(`afterMigrate__zz_service_role_grants.sql`), [ERD](migrations/ERD.md)와 검사를 같은 PR에서 고친다.
- 권한을 줄일 때는 콜백에서 빼고, 새 버전에 `REVOKE`를 넣는다.
- 기존 행 때문에 실패할 수 있는 제약은 PR에 확인 방법과 교정 방법을 적는다.

## Terraform

- 새 기능은 `enable_*` 변수로 만들고 기본값은 `false`로 둔다. 켜고 끄는 조합을 `tests/`에서 검사한다.
- 비밀값을 Terraform 코드, 변수, 상태와 `plan`에 남기지 않는다. 내부에서만 쓰는 무작위 값은 `secrets.tf`의 `generated_secrets`에 추가해 쓰기 전용 속성(`*_wo`)으로 만들고, 외부에서 받는 값은 Secret Manager에 직접 등록한다.
- provider를 올릴 때는 `.terraform.lock.hcl`에 리눅스와 맥의 체크섬을 모두 넣는다. `terraform/environments/production`에서 실행한다.

  ```sh
  terraform providers lock -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64 -platform=darwin_amd64
  ```

- 운영에는 `main`에 합친 구성만 적용한다. `plan` 결과를 확인한 뒤 그 결과를 적용한다.

## 배포 순서

DB 변경을 먼저 적용하고, 그 변경이 필요한 앱을 나중에 배포한다. 이전 앱이 새 DB에서 동작하지 않는 변경은 PR에 적는다.

## 공개 저장소에서 지킬 것

커밋, 이슈, PR과 첨부한 로그가 모두 공개된다. 다음은 올리지 않는다.

- 비밀번호, 키, 토큰과 실제 `.env`
- `*.example.tfvars`가 아닌 `tfvars`, Terraform 상태와 `plan` 파일
- 실제 GCP 프로젝트 ID, 버킷 이름, 운영자 이메일, 회원의 개인정보
- 아직 고치지 않은 보안 취약점의 재현 방법

비밀값을 올렸다면 커밋을 지우는 것으로 끝내지 않고 바로 폐기한 뒤 새로 발급한다.
