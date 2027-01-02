# Plasurf 인프라와 작업

Terraform, PostgreSQL 마이그레이션, Cloud Run Job 워커를 함께 관리하는 프로젝트다. Terraform 운영 구성의 초안을 작성했으며, 실제 GCP 리소스는 생성하지 않았다. 상세한 범위와 적용 전제는 [Terraform 안내](terraform/environments/production/README.md)를 따른다. 전체 구조는 [인프라 구성도](terraform/README.md#인프라-구성)에서 볼 수 있다.

```text
.github/workflows/          PR마다 실행하는 검사와 main의 이미지 업로드
terraform/
  environments/production/  운영 환경
  modules/                  재사용할 인프라 모듈
migrations/                PostgreSQL 스키마 변경 이력
local/                     로컬 Compose와 환경 변수 예시
jobs/
  consent/                  동의 문서 등록 CLI
  place-import/             상권정보 첫 적재 CLI
  worker/                   공통 워커 이미지와 작업별 실행 코드
  shared/                   여러 Job에서 공유하는 코드
```

인프라는 [배치 구성](../plasurf-docs/infrastructure/deployment.md)과 [운영 기준](../plasurf-docs/infrastructure/operations.md)을 따른다. 로컬 개발에는 Compose와 PostgreSQL을 사용한다.

DB는 Cloud SQL for PostgreSQL 18을 기준으로 하며 로컬 개발도 PostgreSQL 18을 사용한다. Cloud SQL 마이너 버전은 자동 유지 관리에 따른다.

브랜치, 커밋, 마이그레이션과 공개 저장소에서 지킬 규칙은 [작업 규칙](CONTRIBUTING.md)에 있다.

## 관리 원칙

- Terraform은 환경별로 실행하고 상태는 접근이 제한되고 객체 버전 관리가 켜진 별도 GCS 버킷에 보관한다. 백엔드 초기화 시 사전에 준비한 버킷을 지정한다.
- 비밀값은 Secret Manager에 두고 Terraform 상태에 남기지 않는다. DB 비밀번호처럼 내부에서만 쓰는 값은 Terraform이 쓰기 전용 속성으로 만들고, 외부에서 받는 값은 직접 등록한다. 이미 등록된 값을 Terraform으로 읽지 않는다.
- 워커는 하나의 이미지로 빌드하고 작업 종류를 인자로 받는 별도 Cloud Run Job으로 실행한다. 실행 주기와 재시도 등은 Job별로 설정한다.
- 마이그레이션은 Flyway로 관리하고, 앱 배포에 포함하지 않는다. DB 담당자가 [별도 워크플로](terraform/environments/production/README.md#운영-db-마이그레이션)로 승인을 받아 실행하고, 성공을 확인한 뒤 앱을 배포한다. 운영 Job은 `migrations/Dockerfile`로 빌드한 이미지를 사용한다.
- Terraform과 이미지 배포가 같은 Job 설정을 덮어쓰지 않도록 Terraform은 앱과 마이그레이션 Job을 처음 만들 때만 이미지를 지정한다. 이후 이미지는 배포 워크플로가 바꾼다.

민감값, 로컬 환경 설정, Terraform 상태와 실행 계획은 Git에 커밋하지 않는다.

## 검사

PR을 올리거나 main에 병합하면 GitHub Actions가 아래 검사를 실행한다. 검사는 GCP에 접속하지 않으며 배포도 하지 않는다. main에서는 검사를 통과한 뒤 [마이그레이션, worker와 장소 적재 이미지를 올린다](terraform/environments/production/README.md#github-actions-이미지-업로드). 로컬에서는 저장소 루트에서 실행한다. 마이그레이션, worker와 장소 적재 검사에는 Docker가 필요하고, 다른 저장소는 필요 없다.

```sh
# Terraform 형식, 문법, 활성화 조합과 권한 범위
terraform fmt -check -recursive terraform
terraform -chdir=terraform/environments/production init -backend=false
terraform -chdir=terraform/environments/production validate
terraform -chdir=terraform/environments/production test

# 마이그레이션 적용, 제약과 DB 계정별 권한
migrations/tests/run.sh

# 주기 작업의 전송과 재시도. 임시 PostgreSQL과 가짜 저장소를 사용한다.
jobs/worker/tests/run.sh

# 상권정보 적재의 행 판정, 권한과 재실행
jobs/place-import/tests/run.sh
```

이미 운영 상태 버킷으로 초기화한 폴더에서는 `init`을 다시 실행하지 않는다. 동의 문서 등록 CLI의 테스트는 [CLI 안내](jobs/consent/README.md#테스트와-의존성)를 따른다.

## 로컬 Compose

Docker와 Docker Compose가 필요하다. 기본 경로는 이 저장소와 `plasurf-api`, `plasurf-admin-api`, `plasurf-web`, `plasurf-admin-web`이 같은 디렉터리 아래에 있는 구성이다. DB 초기 계정과 회원 권한 콜백을 `plasurf-api/docker/postgres/`에서, 예시 동의 문서를 `plasurf-api/docker/local-consents/`에서 읽으므로 DB만 실행할 때도 회원 API 저장소가 필요하다. 이 폴더가 없다는 오류가 나면 회원 API 저장소를 최신 `dev`로 맞춘다. 회원 API 저장소의 자체 Compose와 동시에 실행하면 포트가 충돌한다. 아래 명령은 `plasurf-infra`에서 시작한다.

```sh
git clone --recurse-submodules https://github.com/Plasurf/plasurf-api.git ../plasurf-api
cd local
cp .env.example .env
docker compose run --rm migrate
```

예시 값은 로컬 전용이며 운영에 사용하지 않는다. 필요하면 `.env`의 비밀번호를 바꾸고 여섯 키를 서로 다른 32바이트 이상 값으로 바꾼다 (`openssl rand -hex 32`). `plasurf_admin`을 뺀 DB 계정과 비밀번호는 데이터 볼륨을 처음 만들 때만 설정된다. `migrate`는 DB 준비 후 이 저장소의 `migrations/sql`을 적용하고 회원 API 저장소의 권한 콜백과 예시 동의 문서 콜백을 실행한다. 회원 API가 요구하는 스키마와 이 저장소의 SQL 버전이 호환되는지 확인한다.

예전에 만든 `.env`에는 나중에 필수가 된 키가 없을 수 있다. 키가 없거나 32바이트보다 짧으면 해당 API가 시작하지 않는다.

| 키 | 없으면 시작하지 않는 앱 |
|---|---|
| `PLASURF_PASSWORD_RESET_HMAC_KEY` | 회원 API |
| `ADMIN_LOGIN_THROTTLE_HMAC_KEY`, `ADMIN_PASSWORD_RESET_HMAC_KEY` | 관리자 API |

`local`에서 아래 명령을 실행하면 빠진 키만 서로 다른 임의 값으로 추가한다. 이미 있는 줄은 바꾸지 않으므로, 값이 비어 있거나 짧은 키는 직접 고친다. 소셜 로그인 키와 저장소 경로는 없어도 된다.

```sh
for key in PLASURF_PASSWORD_RESET_HMAC_KEY ADMIN_LOGIN_THROTTLE_HMAC_KEY ADMIN_PASSWORD_RESET_HMAC_KEY; do
  grep -q "^$key=" .env || printf '\n%s=%s\n' "$key" "$(openssl rand -hex 32)" >> .env
done
```

저장소가 다른 위치에 있으면 `local/.env`에서 `PLASURF_API_PATH`, `PLASURF_ADMIN_API_PATH`, `PLASURF_WEB_PATH`, `PLASURF_ADMIN_WEB_PATH`를 각각 지정한다. 절대 경로 또는 `local/compose.yaml`을 기준으로 한 상대 경로를 사용할 수 있다. 예를 들어 `PLASURF_WEB_PATH=/Users/example/work/plasurf-web`으로 지정하면 회원 웹은 그 위치에서 실행한다. 회원 API 경로는 빌드뿐 아니라 DB 초기화, 마이그레이션 콜백과 예시 동의 문서에도 사용한다.

```sh
docker compose up -d db                       # DB만
docker compose --profile member up --build    # 회원 API + Mailpit + 가짜 저장소 + 마이그레이션
docker compose --profile admin up --build     # 관리자 API + Mailpit + 마이그레이션
docker compose --profile web up               # 회원 웹
docker compose --profile admin-web up         # 관리자 웹
docker compose --profile member --profile admin --profile web --profile admin-web up --build
docker compose down                           # 데이터 유지
```

회원 API는 `127.0.0.1:8080`, 관리자 API는 `127.0.0.1:8081`, 회원 웹은 `127.0.0.1:3000`, 관리자 웹은 `127.0.0.1:5173`, Mailpit은 `127.0.0.1:8025`(받은 메일 화면)다. 회원·관리자 API 컨테이너는 Mailpit으로 메일을 보내고, 앱을 IDE·Gradle로 직접 실행할 때는 SMTP `127.0.0.1:1025`로 보낸다. 관리자 API의 허용 출처는 로컬 관리자 웹 주소 `http://127.0.0.1:5173`이다. 웹 개발 서버는 소스를 마운트하고 컨테이너 전용 의존성 볼륨을 사용한다. 변경한 마이그레이션 적용은 `docker compose run --rm migrate`를 다시 실행한다.

웹은 기본으로 가짜 데이터를 사용한다. 로컬 API에 연결하려면 `local/.env`에 아래 값을 넣고 해당 API와 웹을 함께 실행한다. 이미 실행 중이면 `up`을 다시 실행한다.

| 웹 | `.env` 값 | 함께 켤 프로필 |
|---|---|---|
| 회원 웹 | `NEXT_PUBLIC_API_BASE_URL=http://127.0.0.1:8080/api/v1` | `member`, `web` |
| 관리자 웹 | `VITE_API_MODE=http` | `admin`, `admin-web` |

브라우저 주소는 `localhost`가 아니라 `127.0.0.1`을 사용한다. API가 허용하는 출처와 로그인 쿠키가 이 주소에 맞춰져 있다. 관리자 웹에 처음 로그인할 계정은 관리자 API 저장소의 README에 따라 만든다. 가짜 데이터로 돌아가려면 추가한 줄을 지운다.

3000번 포트가 이미 사용 중이면 `.env`에 `WEB_PORT=13000`처럼 지정한다. 회원 API의 허용 출처, 재설정 메일의 링크와 소셜 로그인 결과 주소도 해당 포트로 바뀐다.

회원가입에 필요한 동의 문서는 로컬 확인용 예시가 들어간다. 소셜 로그인은 `.env`에 공급자의 앱 키를 넣고, 공급자 콘솔에 `http://127.0.0.1:8080/api/v1/auth/oauth/{provider}/callback`을 콜백 주소로 등록해야 쓸 수 있다. 장소 사진은 응답에 주소만 나오고 이미지는 열리지 않는다.

관리자 API는 운영과 같은 제한 계정 `plasurf_admin`으로 접속한다. `admin` 프로필을 켜면 마이그레이션 전에 `admin-role` 컨테이너가 이 계정을 만들고 비밀번호를 `.env`의 `PLASURF_ADMIN_PASSWORD`로 맞춘다. 이미 만든 데이터 볼륨에도 적용되며, 이 키가 없는 예전 `.env`에서는 `POSTGRES_PASSWORD` 값을 쓴다. DB를 호스트에서 쓸 때 주소는 `127.0.0.1:5432`, 컨테이너 내부에서는 `db:5432`다. 웹의 브라우저에서 API 호출 시에는 `db` 같은 컨테이너 이름이 아니라 호스트 주소를 사용한다.

초기화가 필요하면 `docker compose down -v`를 실행할 수 있다. 이 명령은 DB 데이터와 웹 의존성 볼륨을 모두 삭제한다. SQL은 아직 초안이므로 [마이그레이션 안내](migrations/README.md)의 검증 및 미구현 사항도 확인한다.
