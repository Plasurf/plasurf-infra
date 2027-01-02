# AGENTS.md

Plasurf의 GCP 인프라(Terraform), PostgreSQL 스키마(Flyway), 운영 Job을 관리하는 **공개 저장소**다. 실제 GCP에는 네트워크와 이미지 저장소만 적용했고, DB와 앱은 아직 없다.

브랜치, 커밋, 마이그레이션, Terraform, 공개 저장소 규칙은 [CONTRIBUTING.md](CONTRIBUTING.md)를 따른다. 이 문서에는 에이전트에게 더 필요한 것만 적는다.

## 작업별로 읽을 문서

설계의 원본은 비공개 저장소 `plasurf-docs`다. 이 저장소와 같은 폴더에 받아 둔 경우 `../plasurf-docs`에서 읽고, 없으면 확인하지 못했다고 알린다.

| 작업 | 이 저장소 | 설계 원본 (`plasurf-docs`) |
|---|---|---|
| 전체 구조 | [terraform/README.md](terraform/README.md) | `infrastructure/deployment.md` |
| Terraform, 배포 순서, 남은 일 | [운영 안내](terraform/environments/production/README.md) | `infrastructure/deployment.md`, `infrastructure/operations.md` |
| 스키마와 제약 | [migrations/README.md](migrations/README.md), [ERD](migrations/ERD.md) | `design/data-model.md` |
| DB 계정과 권한 | `migrations/sql/afterMigrate__zz_service_role_grants.sql` | `infrastructure/postgresql.md` |
| 동의 문서 등록 | [jobs/consent/README.md](jobs/consent/README.md) | `infrastructure/operations.md` |
| 주기 작업 | [jobs/worker/README.md](jobs/worker/README.md) | `infrastructure/operations.md`, `design/data-lifecycle.md` |
| 상권정보 첫 적재 | [jobs/place-import/README.md](jobs/place-import/README.md) | `design/place-import/semas.md` |
| 로컬 실행 | [README.md](README.md#로컬-compose) | |

## 검사

바꾼 영역의 검사를 실행하고 작업을 마친다. 명령은 [README의 검사](README.md#검사)에 있다. GCP 계정은 필요 없다.

| 바꾼 것 | 실행할 검사 |
|---|---|
| `terraform/` | `fmt -check`, `validate`, `test` |
| `migrations/` | `migrations/tests/run.sh` |
| `jobs/consent/` | [CLI 단위 테스트](jobs/consent/README.md#테스트와-의존성) |
| `jobs/worker/` | `jobs/worker/tests/run.sh` |
| `jobs/place-import/` | `jobs/place-import/tests/run.sh` |
| `local/` | `docker compose config`를 `.env.example`로 실행 |

동작을 바꾸면 그 동작을 확인하는 검사도 추가한다.

## 사용자가 요청할 때만 하는 것

- 커밋, 푸시, PR 생성과 병합, 이슈와 댓글 작성
- `terraform plan`처럼 실제 GCP 계정이나 상태 버킷에 접속하는 명령

다음은 대상과 영향을 설명하고 승인을 받은 뒤에만 한다.

- `terraform apply`, `destroy`, `import`, `state` 변경과 실제 GCP 리소스 변경
- 운영 DB 접속, migrate Job과 동의 문서 등록 Job 실행
- 저장소 설정과 브랜치 룰 변경

비밀값과 `.env`의 내용은 열람하거나 출력하지 않는다. 다른 저장소의 파일은 고치지 않는다.

## 자주 틀리는 것

- **테이블만 추가하고 권한을 빠뜨린다.** 새 테이블은 콜백에 적기 전까지 앱에서 읽을 수 없다.
- **콜백에서 `GRANT`를 지우면 권한이 회수된다고 생각한다.** 이미 준 권한은 남으므로 새 버전에 `REVOKE`가 필요하다.
- **행을 잠그는 데 읽기 권한이면 된다고 생각한다.** `FOR SHARE`에는 컬럼 하나 이상의 `UPDATE` 권한이 필요하다.
- **Terraform 비밀값 맵의 값을 실제 비밀값으로 착각한다.** `api_secret_env` 등의 값은 Secret Manager 항목 이름이다. 실제 값을 넣지 않는다.
- **응답 뒤에 실행되는 작업을 놓친다.** Cloud Run의 `cpu_idle = true`에서는 응답 뒤의 메일 발송이 멈출 수 있다.
- **CPU를 항상 할당한 API에 주기적인 점검을 건다.** 인스턴스가 꺼지지 않아 비용이 계속 나온다.
- **`.terraform.lock.hcl`에 현재 운영체제의 체크섬만 넣는다.** 리눅스에서 도는 CI가 실패한다.

## 설계와 다를 때

문서끼리 다르거나 값이 정해지지 않았으면 임의로 정하지 않고 사용자에게 알린다. 설계를 바꿔야 하면 `plasurf-docs`에 남길 이슈나 댓글의 초안을 제안한다.

## 보고

확인한 것과 확인하지 못한 것을 나눠 적는다. 가짜 provider와 로컬 DB로 통과한 검사를 실제 GCP나 Cloud SQL에서 확인한 것처럼 쓰지 않는다.
