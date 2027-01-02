# 운영 Terraform 구성

서울 리전의 VPC와 서브넷, Artifact Registry, 선택적인 Cloud SQL·웹·회원 API·관리자 API·migrate Job·동의 문서 등록 Job·상권정보 첫 적재 Job·주기 작업 Job·media-processor를 정의한다. 실제 GCP에는 선택 기능을 모두 끈 공통 리소스만 적용했다.

## 파일

- `main.tf`: 필요한 API와 컨테이너 이미지 저장소
- `github.tf`: GitHub Actions 인증 연결과 이미지 업로드 권한
- `deploy.tf`: 앱별 배포 계정과 권한
- `network.tf`: 단일 VPC, 회원·관리자·작업자·미디어용 서브넷 및 Cloud SQL 사설 연결
- `database.tf`: PostgreSQL 18, Enterprise, 내부 IP, 서울 리전에 저장하는 자동 백업과 시점 복구
- `dns.tf`: Cloud DNS 공개 영역, 기존 레코드와 선택적인 회원 웹·API·관리자 A 레코드
- `web.tf`, `load_balancer.tf`: 웹 Cloud Run 서비스와 회원 웹·API·관리자 도메인용 HTTPS 로드밸런서
- `secrets.tf`: Secret Manager 항목과 실행 주체별 읽기 권한
- `migrate.tf`: 앱 배포 전에 실행하는 Flyway Job과 GitHub Actions의 실행 계정
- `api.tf`: 회원 API Cloud Run 서비스와 좌표가 있는 요청의 로그 제외
- `legal.tf`: 동의 문서 원문 버킷과 회원 API의 읽기 권한
- `consent.tf`: 동의 문서 등록 Job과 운영자의 실행 권한
- `place_import.tf`: 외부 장소 데이터 버킷, 상권정보 첫 적재 Job과 운영자의 권한
- `audit.tf`: 감사 이벤트 보관 버킷과 운영자의 읽기 권한
- `worker.tf`: 주기 작업 Job과 실행 일정
- `admin_api.tf`: 관리자 API Cloud Run 서비스와 관리자 링크 토큰의 로그 제외
- `first_owner.tf`: 최초 `OWNER` 발급 Job과 운영자의 실행 권한
- `evidence.tf`: 신고 증빙 사진 버킷과 회원 API의 복사 권한, 관리자 API의 열람 서명 권한
- `storage_signer.tf`: 회원 API와 관리자 API의 사진 서명 URL 전용 계정과 버킷 권한
- `media.tf`: 이미지 처리기의 내부 Cloud Run 서비스, 사진 버킷, Storage 알림과 인증된 Pub/Sub 푸시
- `metrics.tf`: 회원 API, 관리자 API, 이미지 처리기와 주기 작업의 앱 지표 설정과 쓰기 권한
- `alerts.tf`: 운영 알림 규칙과 수신 이메일, 웹 업타임 체크, 월 비용 예산
- `variables.tf`, `outputs.tf`: 운영 입력과 주요 결과

## 실행 전 준비

1. 별도 GCS 버킷에 원격 상태를 저장한다. 버킷은 Terraform 설정을 실행하기 전에 별도로 준비하며 버전 관리와 접근 제한을 설정한다.
2. `production.example.tfvars`를 참고해 로컬 `production.tfvars`를 만들고 프로젝트 ID와 필요한 이미지 등을 지정한다. 실제 tfvars, 비밀값, 상태와 plan 파일을 커밋하지 않는다.
3. 이미 존재하는 API와 리소스는 신규 생성 전에 상태로 가져와야 하는지 확인한다. CIDR은 제안값이므로 다른 네트워크와 중복되지 않는지 확인한다.
4. `terraform init -backend-config="bucket=STATE_BUCKET" -backend-config="prefix=plasurf/production"`을 실행한다. 버킷명은 환경에 맞게 바꾼다.
5. `terraform validate`, `terraform plan -var-file=production.tfvars` 결과를 검토한 후에만 별도로 적용한다. 이미지에 따라 플랜은 실제 배포 성공을 보장하지 않는다.

변경 전에는 항상 계획의 삭제·교체를 확인한다. 활성화한 옵션을 다시 `false`로 바꾸는 것은 해당 리소스의 삭제를 계획할 수 있다. Cloud SQL과 Cloud Run은 삭제 방지 설정을 사용한다. 원격 상태에는 비밀값이 포함될 수도 있으므로 접근을 제한한다.

## GitHub Actions 이미지 업로드

기준 브랜치에 병합된 커밋이 검사를 통과하면 GitHub Actions가 이미지를 `plasurf-images`에 올린다. GCP 키를 GitHub에 저장하지 않고, 아래 파일이 해당 브랜치에서 실행될 때만 이미지 업로드 계정을 쓸 수 있다. PR과 다른 워크플로는 거절된다. 파일 이름이나 브랜치를 바꾸면 `github.tf`의 목록도 바꾼다.

| 저장소 | 워크플로 파일 | 브랜치 |
|---|---|---|
| `plasurf-infra` (마이그레이션, worker) | `ci.yml` | `main` |
| `plasurf-api` | `image.yml` | `main`, 전환 중에는 `dev`도 허용 |
| `plasurf-admin-api` | `image.yml` | `main` |
| `plasurf-web` | `image.yml` | `main` |
| `plasurf-admin-web` | `image.yml` | `main` |

회원 API는 기준 브랜치를 `dev`에서 `main`으로 옮기는 중이다. `main`에서 이미지 업로드와 digest 기록을 확인하고, `dev`에서는 CI만 실행되는 것을 확인한 뒤 `github.tf`에서 `dev` 항목을 지워 적용한다.

다섯 저장소가 같은 계정을 쓰며, 이 계정은 다른 저장소의 이미지 태그도 바꿀 수 있다. 그래서 배포에는 태그가 아니라 커밋에 기록된 digest를 사용한다. 이 계정으로 배포는 할 수 없다.

1. `enable_github_actions = true`로 적용한다.
2. `terraform output github_actions`의 세 값을 이미지를 올릴 저장소마다 Actions **비밀값**으로 등록한다. 키는 아니지만 공개 실행 로그에 프로젝트 ID가 보이지 않게 하기 위해서다.
3. 같은 저장소의 **변수** `GCP_IMAGE_PUSH`를 `true`로 등록한다. 등록하기 전에는 업로드 작업을 건너뛴다.
4. `plasurf-infra`는 Actions에서 CI를 main으로 직접 실행하고 결과 요약의 digest를 확인한다. 앱 저장소는 각 저장소의 배포 문서를 따른다.

마이그레이션 이미지의 태그는 `migrations/Dockerfile`이나 `migrations/sql/`을 마지막으로 바꾼 커밋이다. 같은 태그가 있으면 다시 만들지 않는다. worker 이미지의 태그는 `jobs/worker/`의 Dockerfile, 의존성, 실행 코드를 마지막으로 바꾼 커밋이다. 태그는 옮길 수 있으므로 [실행할 때](#운영-db-마이그레이션)는 결과 요약의 커밋과 digest를 함께 지정한다.

## 앱 배포 계정

`enable_github_actions`와 앱의 `enable_*`를 함께 켜면 그 앱의 배포 계정이 생긴다. 계정은 자기 서비스를 바꾸고, 그 서비스의 실행 계정을 지정하고, 이미지를 읽을 수만 있다. 이미지 업로드 계정과는 별개다.

1. 앱 저장소에 `production` 환경을 만들고 필수 승인자와 `v*` 태그 제한을 **먼저** 설정한다. GCP는 작업이 `production` 환경에서 실행됐는지만 확인한다. 이 설정이 없으면 승인 없이 배포할 수 있다.
2. 앱을 켜서 적용하고 `terraform output github_deploy_accounts`의 값을 그 저장소의 `production` 환경 비밀값 `GCP_DEPLOY_ACCOUNT`로 등록한다.
3. 첫 배포 뒤 `terraform plan`에 그 서비스의 변경이 나오지 않는지 확인한다.

이미지 처리기는 회원 API와 같은 이미지를 쓰므로 `plasurf-api`의 배포 계정이 함께 배포한다. 배포와 롤백은 서비스마다 따로 한다. 회원 API와 이미지 처리기를 모두 켜면 권한이 생긴다.

`web_image`, `admin_web_image`, `api_image`, `admin_api_image`, `media_processor_image`는 서비스를 처음 만들 때만 쓴다. 이후 이미지와 트래픽은 앱 저장소의 배포와 롤백이 바꾸며 Terraform은 되돌리지 않는다. 롤백으로 트래픽을 이전 리비전에 고정한 동안에는 Terraform으로 바꾼 설정도 새 리비전에만 들어가고 트래픽을 받지 않는다.

앱 배포 계정으로는 마이그레이션을 실행할 수 없다.

## 운영 DB 마이그레이션

운영 DB 변경은 앱 배포에 포함하지 않는다. DB 담당자가 이 저장소의 `migrate.yml`로 먼저 실행하고, 성공을 확인한 뒤 앱을 배포한다. 병합만으로는 운영 DB가 바뀌지 않는다.

처음 한 번 준비한다.

1. `plasurf-infra`에 `production` 환경을 만들고 필수 승인자를 지정한 뒤 `main` 브랜치만 허용한다. GCP는 작업이 이 환경에서 실행됐는지만 확인하므로 **2번보다 먼저** 설정한다. 설정이 없으면 워크플로가 멈춘다.
2. `enable_github_actions`와 `enable_migrate_job`을 켜서 적용한다. `terraform output github_migrate_account`의 값을 이 환경의 비밀값 `GCP_MIGRATE_ACCOUNT`로 등록한다. 나머지는 [이미지 업로드](#github-actions-이미지-업로드)에서 등록한 값을 쓴다.

DB를 바꿀 때마다 아래 순서로 실행한다.

1. main의 CI 결과 요약에서 `migrate` 이미지의 커밋과 digest를 확인한다.
2. Actions의 "운영 DB 마이그레이션"을 main에서 시작하고 두 값을 입력한다.
3. 승인자는 결과 요약에서 마지막 버전과 주의 문구를 확인하고 승인한다.
4. 성공하면 앱을 배포한다. 실패하면 이 변경이 필요한 앱을 배포하지 않고 Cloud Run에서 `plasurf-migrate`의 실행 기록을 확인한다. 자동으로 다시 실행하지 않는다.

워크플로를 취소하거나 제한 시간을 넘겨도 이미 시작한 Job은 계속 실행될 수 있다. 다시 시작하기 전에 Job이 끝났는지 확인한다. 앱을 롤백해도 DB는 되돌리지 않는다.

`migrate_image`는 Job을 처음 만들 때만 쓰며, Terraform은 이후 이미지를 되돌리지 않는다. 첫 실행 뒤 `terraform plan`에 Job의 변경이 나오지 않는지 확인한다.

## API까지 켜는 순서

직접 등록할 비밀값과 DB 역할이 있어야 Job과 서비스가 동작하므로 나눠 적용한다.

1. `enable_database = true`로 Cloud SQL과 비밀값 항목을 만든다. 내부에서만 쓰는 13개(`db-password-*`, 토큰 서명 키, 이메일 코드·로그인 제한·비밀번호 재설정 HMAC 키)는 무작위 값까지 등록된다.
2. 나머지 항목은 필요할 때 첫 버전을 직접 등록한다. 소셜 로그인 비밀은 해당 클라이언트 ID를 입력할 때만 필요하다. 네이버는 [네이버 로그인](#네이버-로그인)을 따른다. `member-storage-hmac-*`와 `admin-storage-hmac-*`는 [사진 서명](#사진-서명), `admin-sgis-consumer-*`는 [SGIS 연결](#sgis-연결)을 켜기 전에 등록한다. `member-resend-api-key`는 [회원 메일 발송](#회원-메일-발송), `admin-resend-api-key`는 [관리자 메일 발송](#관리자-메일-발송)을 켜기 전에, `admin-first-owner-email`은 [최초 OWNER 발급](#최초-owner-발급) 전에 등록한다.
3. DB의 `postgres` 계정으로 접속해 역할을 만든다. 비밀번호는 Secret Manager의 `plasurf-db-password-*`에 등록된 값을 사용한다. Cloud SQL API나 콘솔에서 만든 사용자는 `cloudsqlsuperuser` 권한을 받으므로 SQL로 만든다.

   ```sql
   CREATE ROLE plasurf_migrate LOGIN PASSWORD 'MIGRATE_PASSWORD';
   CREATE ROLE plasurf_member LOGIN PASSWORD 'MEMBER_PASSWORD';
   CREATE ROLE plasurf_admin LOGIN PASSWORD 'ADMIN_PASSWORD';
   CREATE ROLE plasurf_consent LOGIN PASSWORD 'CONSENT_PASSWORD';
   CREATE ROLE plasurf_import LOGIN PASSWORD 'IMPORT_PASSWORD';
   CREATE ROLE plasurf_media LOGIN PASSWORD 'MEDIA_PASSWORD';
   CREATE ROLE plasurf_worker LOGIN PASSWORD 'WORKER_PASSWORD';
   GRANT plasurf_migrate TO postgres;
   ALTER DATABASE plasurf OWNER TO plasurf_migrate;
   ```

4. CI가 올린 이미지의 digest를 `migrate_image`에 `.../migrate@sha256:...` 형식으로 지정하고 `enable_migrate_job = true`로 Job을 만든다. [운영 DB 마이그레이션](#운영-db-마이그레이션) 순서로 실행하고 성공을 확인한다.
5. `enable_api = true`로 회원 API를 만든다. 공개하려면 `enable_web_load_balancer`와 `enable_api_load_balancer`를 켜고, API 도메인의 A 레코드를 출력 IP로 지정한다. Cloud DNS를 사용하면 `enable_api_dns_record`로 만들 수 있다.

6. `enable_admin_api = true`로 관리자 API를 만든다. 관리자 도메인은 `VITE_API_MODE=http`로 빌드한 관리자 웹 이미지를 준비한 뒤 `enable_admin_web`과 `enable_admin_load_balancer`를 켜서 공개한다. 회원 웹의 `enable_web_load_balancer`는 꺼 둔 채로 관리자 도메인만 열 수 있다. 이때 관리자 도메인이 아닌 요청은 관리자 도메인으로 보낸다. DNS는 회원 API와 같은 방식으로 `enable_admin_dns_record`를 사용한다.

7. [아래 순서](#동의-문서-등록)로 동의 문서를 등록한다. 가입을 열기 전에 `termsOfService`와 `privacy`를, 현재 위치 기능을 열기 전에 `locationInformation`을 등록한다.

DB 역할을 마이그레이션 뒤에 만들었다면 migrate Job을 다시 실행해야 테이블 권한이 부여된다.

### 비밀값 교체

직접 등록한 값은 새 버전을 등록하고 `secret_versions`를 그 버전 번호로 바꿔 적용한다.

Terraform이 만든 값은 두 단계로 바꾼다. 새 값을 만드는 것만으로는 서비스가 바뀌지 않는다.

1. `secret_generations`의 번호를 올려 적용하고 Secret Manager에서 새 버전 번호를 확인한다. 번호를 낮춰도 이전 값으로 돌아가지 않고 새 값이 만들어진다.
2. DB 비밀번호라면 DB 역할의 비밀번호를 새 값으로 바꾼다. 이때부터 3번을 마칠 때까지 새 DB 연결이 실패하므로 바로 이어서 진행한다.
3. `secret_versions`를 새 버전 번호로 바꿔 적용한다.

`plan`에는 버전 교체(1개 추가, 1개 삭제)로 표시되지만 Secret Manager의 이전 버전은 지우지 않는다. 새 값으로 동작하는 것을 확인한 뒤 Secret Manager에서 사용 중지한다.

## 사진 서명

사진 버킷은 비공개라 회원 API와 관리자 API가 서명 URL을 만들어 준다. 서명 키는 `media` 읽기와 `uploads` 생성만 할 수 있는 전용 계정에 발급한다. 두 API는 계정과 키를 따로 쓰므로 아래 순서를 API마다 진행한다.

1. `plasurf_media` 역할을 만들고 마이그레이션을 실행한 뒤, `media_processor_image`에 회원 API와 같은 `api` 이미지의 digest를 지정하고 `enable_media_processor = true`로 적용한다. DB에 접속하지 못하면 이미지 처리기가 시작하지 않아 적용이 실패한다. 버킷, 서명 계정과 권한이 생기고, 켜져 있는 API에 버킷 이름도 연결된다.
2. 이 폴더에서 bash로 키를 만들어 바로 등록한다. 키는 화면에 표시되지 않으며, 만든 뒤에는 다시 볼 수 없다. `PROJECT_ID`는 환경에 맞게 바꾸고, `API`는 회원 API면 `member`, 관리자 API면 `admin`으로 지정한다.

   ```bash
   set -o pipefail; API=member
   SIGNER=$(terraform output -json storage_signer_accounts | jq -er ".$API") &&
     KEY=$(gcloud storage hmac create "$SIGNER" --project=PROJECT_ID --format=json) &&
     jq -j '.metadata.accessId' <<<"$KEY" | gcloud secrets versions add "plasurf-$API-storage-hmac-access-id" --project=PROJECT_ID --data-file=- &&
     jq -j '.secret' <<<"$KEY" | gcloud secrets versions add "plasurf-$API-storage-hmac-secret" --project=PROJECT_ID --data-file=-
   unset KEY
   ```

3. 회원 API는 `enable_api_storage_signing`, 관리자 API는 `enable_admin_api_storage_signing`을 켜서 적용한다. 등록하지 않고 켜면 새 리비전을 만들지 못한다.
4. 서명 기능이 포함된 API를 배포하고 장소 사진이 열리는지 확인한다. 관리자 API는 업로드도 확인한다.

키를 교체할 때는 새 키로 두 항목에 새 버전을 등록하고 `secret_versions`의 두 번호를 함께 바꿔 적용한다. 모든 요청이 새 리비전으로 옮겨지고 5분이 지난 뒤 `gcloud storage hmac update ACCESS_ID --deactivate`로 옛 키를 끄고, 문제가 없으면 삭제한다. 먼저 끄면 이미 발급한 URL이 열리지 않는다.

## SGIS 연결

관리자 API와 [행정구역 조회 Job](#sgis-행정구역-조회)이 함께 쓰는 인증 정보다.

1. SGIS 개발자 사이트에서 운영용 서비스를 등록하고 서비스 ID와 보안 키를 받는다.
2. 두 값을 차례로 입력해 등록한다. 입력한 값은 화면에 표시되지 않는다. `PROJECT_ID`는 환경에 맞게 바꾼다.

   ```bash
   read -rs V && printf '%s' "$V" | gcloud secrets versions add plasurf-admin-sgis-consumer-key --project=PROJECT_ID --data-file=-; unset V
   read -rs V && printf '%s' "$V" | gcloud secrets versions add plasurf-admin-sgis-consumer-secret --project=PROJECT_ID --data-file=-; unset V
   ```

3. `enable_admin_sgis = true`로 적용한다. 등록하지 않고 켜면 새 리비전을 만들지 못한다.
4. SGIS 조회가 포함된 관리자 API를 배포하고, 장소를 등록해 행정구역이 채워지는지 확인한다.

## 네이버 로그인

`oauth_naver_client_id`가 비어 있으면 네이버 로그인만 `503`이다.

1. 실제 네이버 계정으로 가입, 다시 로그인, 취소를 확인한 회원 API 이미지(plasurf-api#176 이후)가 배포돼 있는지 확인한다.
2. 네이버 개발자센터에 콜백 주소 `https://api.plasurf.com/api/v1/auth/oauth/naver/callback`을 등록하고 네이버 로그인 검수를 통과한다. 그 전에는 등록된 아이디만 로그인된다.
3. 클라이언트 비밀을 `plasurf-member-oauth-naver-secret`에 등록한다.

   ```sh
   read -rs V && printf '%s' "$V" | gcloud secrets versions add plasurf-member-oauth-naver-secret --project=PROJECT_ID --data-file=-; unset V
   ```

4. `oauth_naver_client_id`를 입력해 적용하고 네이버로 로그인되는지 확인한다.

네이버의 회원 식별자는 클라이언트 ID마다 다르다. 회원이 생긴 뒤 클라이언트 ID를 바꾸면 기존 연결을 찾지 못한다.

## 회원 메일 발송

이메일 가입, 비밀번호 설정, 프로필 삭제, 탈퇴 예약의 메일을 보낸다. 꺼져 있으면 이 메일의 발송이 모두 실패한다.

1. Resend에서 발신 도메인을 인증하고 열람·클릭 추적을 끈다.
2. 회원 웹의 개인정보 처리방침에 Resend 국외 처리위탁을 공개한다. 기준은 `plasurf-docs`의 `design/external-integrations.md`를 따른다.
3. 발송 도메인으로 제한한 발송 전용 키를 관리자 API와 따로 만들어 `plasurf-member-resend-api-key`에 등록한다. 키가 비어 있거나 공백·줄바꿈이 섞이면 회원 API가 시작하지 않는다.

   ```sh
   read -rs KEY && printf '%s' "$KEY" | gcloud secrets versions add plasurf-member-resend-api-key --project=PROJECT_ID --data-file=-; unset KEY
   ```

4. Resend 발송기가 포함된 회원 API 이미지(plasurf-api#174 이후)가 배포돼 있는지 확인하고 `enable_api_email = true`로 적용한다. 이전 이미지는 시작하지만 메일을 보내지 못한다. 서비스를 이미 만들었다면 `api_image`를 바꿔도 이미지가 바뀌지 않는다.
5. 가입 인증 메일과 비밀번호 설정 메일의 접수와 도착을 각각 확인한다. 비밀번호 설정 메일은 `202` 응답 뒤에 발송된다.

## 관리자 메일 발송

1. Resend에서 발신 도메인을 인증하고 열람·클릭 추적을 끈다.
2. 발송 도메인으로 제한한 발송 전용 키를 만들어 `plasurf-admin-resend-api-key`에 등록한다. 키가 비어 있거나 공백·줄바꿈이 섞이면 관리자 API가 시작하지 않으므로, 아래처럼 줄바꿈 없이 등록한다. 키는 화면에 표시되지 않는다.

   ```sh
   read -rs KEY && printf '%s' "$KEY" | gcloud secrets versions add plasurf-admin-resend-api-key --data-file=-; unset KEY
   ```

3. 메일 링크의 `#token=`을 읽는 관리자 웹을 배포한다.
4. Resend 발송기가 포함된 관리자 API 이미지(plasurf-admin-api#89 이후)가 배포돼 있는지 확인하고 `enable_admin_email = true`로 적용한다. 서비스를 이미 만들었다면 `admin_api_image`를 바꿔도 이미지가 바뀌지 않는다. 이전 이미지는 이 설정으로 시작하지 않는다.
5. 관리자 초대 메일을 한 통 보내 접수와 도착을 확인한다. 관리자 계정이 아직 없는 새 환경에서는 최초 `OWNER` 발급으로 확인한다.

## 최초 OWNER 발급

새 환경의 첫 관리자를 초대한다. 절차와 재실행 기준은 `plasurf-docs`의 `infrastructure/initial-setup.md`를 따른다. 관리자 메일 발송을 켜고 관리자 도메인을 공개한 뒤에 진행한다. 링크를 열 화면이 없으면 비밀번호를 설정할 수 없다.

1. 서비스 책임자가 승인한 이메일을 등록한다. 이메일은 Terraform 입력값, Job 인자, 이슈나 PR에 적지 않는다.

   ```sh
   read -r EMAIL && printf '%s' "$EMAIL" | gcloud secrets versions add plasurf-admin-first-owner-email --data-file=-; unset EMAIL
   ```

2. `issue-first-owner` 명령이 포함된 관리자 API 이미지(plasurf-admin-api#93 이후)를 `admin_api_image`에 지정한다. 서비스에 배포된 것과 같은 digest를 쓴다. 이전 이미지는 명령을 무시하고 웹 서버를 띄우므로 Job이 시간 제한에 걸려 실패한다.
3. `enable_first_owner_job = true`와 `first_owner_job_operators`를 적용한다.
4. 대상 프로젝트와 승인된 수신자를 확인하고 실행한다.

   ```sh
   gcloud run jobs execute plasurf-first-owner --region asia-northeast3 --wait
   ```

5. 실패하면 Job 로그에서 원인을 확인한 뒤 다시 실행한다. 자동으로 다시 실행하지 않는다. 이미 보낸 링크가 유효하면 메일을 더 보내지 않고 성공으로 끝난다.
6. 수신자가 로그인해 관리자 초대 화면을 여는지 확인하고 `enable_first_owner_job = false`로 Job을 지운다. 비밀값 항목은 남는다.

유효한 링크가 있어도 다시 보내야 하면 `first_owner_reissue = true`를 적용해 한 번 실행한 뒤 `false`로 되돌린다. 켜 둔 채 실행하면 그때마다 새 메일을 보낸다. 이메일을 바꾸면 새 버전을 등록하고 `secret_versions`의 `admin-first-owner-email` 번호를 올린다.

운영자는 정해진 내용으로 실행하고 결과를 볼 수만 있으며, 인자와 환경 변수는 바꿀 수 없다. 로그를 읽는 권한(`roles/logging.viewer`)은 이 구성에서 부여하지 않는다.

## 동의 문서 등록

1. 저장소 루트에서 `docker buildx build --platform linux/amd64 -t CONSENT_IMAGE --push jobs/consent`로 이미지를 올린다. `enable_legal_bucket`과 `enable_consent_job`을 켜고 `consent_job_operators`에 운영자를 지정한다.
2. 원문을 버킷에 올린다. 이미 있는 파일은 바꾸지 않는다.

   ```sh
   gcloud storage cp --no-clobber FILE gs://LEGAL_BUCKET/privacy/2027-01-01.md
   ```

3. `preview`를 실행하고 Job 로그에서 제목, 적용 시각과 SHA-256을 확인한다. `^|^`는 인자를 쉼표 대신 `|`로 나누는 gcloud 표기다.

   ```sh
   gcloud run jobs execute plasurf-consent --region asia-northeast3 --wait \
     --args='^|^preview|--code=privacy|--version=2027-01-01|--title=개인정보 수집 및 이용|--effective-at=2027-01-01T00:00:00+09:00'
   ```

4. 같은 인자에서 `preview`를 `apply`로 바꾸고 `|--sha256=확인한_값`을 붙여 실행한다. 적용 시각이 지나면 등록할 수 없다.
5. 회원 API의 `GET /api/v1/consent-documents/{code}/{version}`이 `200`인지 확인한다.

입력 기준은 [CLI 안내](../../../jobs/consent/README.md)를 따른다. 버킷에 원문을 올리는 권한과 로그를 읽는 권한(`roles/logging.viewer`)은 이 구성에서 부여하지 않는다. 실행 권한이 있으면 환경 변수도 바꿔 실행할 수 있어 `plasurf_consent` 비밀번호가 외부로 나갈 수 있으므로, 지정된 운영자에게만 준다.

## 상권정보 첫 적재

서울 상가정보 약 30만 곳을 공용 장소로 등록한다. 등록한 장소를 되돌리는 기능은 없으므로 `preview` 결과를 검토한 뒤 `apply`를 실행한다. 처리 기준과 결과 파일의 내용은 [CLI 안내](../../../jobs/place-import/README.md)에 있다.

1. DB에 `plasurf_import` 역할을 만들고 마이그레이션을 실행한다. 역할을 나중에 만들었다면 migrate Job을 다시 실행해야 권한이 부여된다.
2. `imports_bucket_name`과 `place_import_operators`를 지정하고 `enable_imports_bucket = true`로 적용한다.
3. 운영자 PC에서 [`prepare`](../../../jobs/place-import/README.md#사용법)로 폴더를 만들어 버킷에 올린다. 운영자는 이미 올린 파일을 바꾸거나 지울 수 없으므로, 잘못 올렸으면 버킷 관리자가 지운 뒤 다시 올린다.

   ```sh
   gcloud storage cp --recursive --no-clobber semas-upload/semas gs://IMPORTS_BUCKET/
   ```

4. CI 결과 요약의 digest를 `place_import_image`에 `.../place-import@sha256:...` 형식으로 지정하고 `enable_place_import_job = true`로 적용한다.
5. `SUPERADMIN`이 관리자 화면에서 [초기 카테고리 11개](../../../../plasurf-docs/design/place-import/semas.md#초기-카테고리와-기본-아이콘)를 등록한다. 운영자는 반영 결과를 확인할 때까지 카테고리 편집을 중단한다고 알린다.
6. `preview`를 실행하고 결과 파일의 건수, 보류 사유와 [장소명 처리](../../../jobs/place-import/README.md#실행-결과)를 검토한다. 실행 ID는 Job 로그의 첫 줄에 있다.

   ```sh
   gcloud run jobs execute plasurf-place-import --region asia-northeast3 --wait --args=preview
   ```

   ```sh
   gcloud storage cat gs://IMPORTS_BUCKET/semas/20260930/runs/RUN_ID/result.json
   ```

7. 검토한 `preview`의 실행 ID로 `apply`를 실행한다. 실패하면 원인을 해결하고 같은 명령을 다시 실행한다. 이미지나 입력이 바뀌었으면 새 `preview`부터 한다.

   ```sh
   gcloud run jobs execute plasurf-place-import --region asia-northeast3 --wait --args=apply,--preview,RUN_ID
   ```

8. 카테고리별로 몇 곳을 골라 이름, 주소, 지도 위치와 층을 화면에서 확인한 뒤 카테고리 편집을 재개한다. `SUPERADMIN`은 결과의 `source.nameReview`에 있는 장소의 이름을 확인한다.
9. `enable_place_import_job = false`로 Job을 지운다. 버킷은 다음 분기 데이터와 비교할 때까지 남긴다. 이어서 [SGIS 행정구역 조회](#sgis-행정구역-조회)를 시험한다.

Job은 이 배포본의 폴더만 읽고 `runs/`에 새 파일만 만들 수 있다. 실행 권한이 있으면 환경 변수도 바꿔 실행할 수 있어 `plasurf_import` 비밀번호가 외부로 나갈 수 있으므로 지정된 운영자에게만 준다. 로그를 읽는 권한(`roles/logging.viewer`)은 이 구성에서 부여하지 않는다.

## 감사 이벤트 전송

`plasurf-worker-audit` Job이 15분마다 `audit_outbox`의 감사 이벤트를 `audit` 버킷에 보낸다. 동작은 [worker 안내](../../../jobs/worker/README.md#감사-이벤트-전송)에 있다.

1. DB에 `plasurf_worker` 역할을 만들고 마이그레이션을 실행한다. 역할을 나중에 만들었다면 migrate Job을 다시 실행해야 권한이 부여된다.
2. `audit_bucket_name`과 `audit_bucket_viewers`를 지정하고 `enable_audit_bucket = true`로 적용한다. **저장한 기록은 366일 동안 지울 수 없으므로** 시험용 파일을 올리지 않는다. 보관 정책은 아직 잠그지 않아 버킷 관리자가 바꿀 수 있다.
3. CI 결과 요약의 digest를 `worker_image`에 `.../worker@sha256:...` 형식으로 지정하고 `enable_worker_audit_job = true`로 적용한다. 일정이 바로 시작된다. 이미지는 Terraform이 관리하므로 새 버전도 이 값을 바꿔 적용한다.
4. 관리자 초대처럼 감사 이벤트가 생기는 동작을 한 번 하고, 15분 뒤 Job이 성공했는지와 버킷에 파일이 생겼는지 확인한다.
5. 같은 이벤트를 다시 보내도 성공하는지 확인한다. worker에는 덮어쓰기 권한이 없어, 파일이 이미 있을 때 Cloud Storage가 `412`가 아니라 `403`으로 답하면 재전송이 계속 실패한다. 공식 문서에 어느 쪽인지 나와 있지 않다. DB 담당자가 확인용 이벤트 한 건의 `published_at`을 비우고 다음 실행 결과를 본다.

## 파일 삭제

`plasurf-worker-media` Job이 30분마다 `media_deletion_jobs`에 등록된 파일을 `uploads`와 `media` 버킷에서 지운다. **지운 파일은 되돌릴 수 없다.** 동작은 [worker 안내](../../../jobs/worker/README.md#파일-삭제)에 있다.

1. V23까지 마이그레이션을 실행하고 회원 API, 이미지 처리기, 관리자 API가 `bucket_code`를 쓰는 버전인지 확인한다. 이전 버전은 삭제 작업을 등록하지 못한다.
2. 이미지 처리기를 켠 상태에서 `worker_image`를 지정하고 `enable_worker_media_job = true`로 적용한다. 일정이 바로 시작된다.
3. 시험용 사진을 올려 변환한 뒤, 다음 실행에서 원본이 `uploads`에서 없어지고 표시용 파일은 `media`에 남는지 확인한다.
4. 경고 로그 `처리하지 않은 작업이 있다`가 나오면 `evidence` 버킷이 켜져 있는지 확인한다. 켜기 전에는 신고 증빙 삭제 작업을 처리하지 않고 남긴다.

## 만료 데이터 정리

`plasurf-worker-expire` Job이 매일 04:00에 보관 기한이 지난 데이터를 DB에서 지우고 쓰지 않는 파일의 삭제 작업을 등록한다. **지운 데이터는 DB 백업으로만 되돌릴 수 있다.** 대상과 기준은 [worker 안내](../../../jobs/worker/README.md#만료-데이터-정리)에 있다.

1. V24까지 마이그레이션을 실행한다. 이전 버전에는 현재 위치 동의 테이블이 없어 Job이 실패로 끝난다. `plasurf_worker` 역할을 나중에 만들었다면 migrate Job을 다시 실행해야 권한이 부여된다.
2. `worker_image`를 지정하고 `enable_worker_expire_job = true`로 적용한다.
3. 다음 날 Job이 성공했는지와 로그의 `counts`를 확인한다. `시간이 다 되어` 경고가 반복되면 실행 주기나 시간을 늘린다.

## 계정 파기

`plasurf-worker-purge` Job이 매시간 복구 기한이 지난 탈퇴 계정을 파기한다. **파기한 계정은 되돌릴 수 없다.** 순서와 남기는 자료는 [worker 안내](../../../jobs/worker/README.md#계정-파기)에 있다.

1. V21까지 마이그레이션을 실행한다. 인덱스가 없으면 팔로우 요청이 많은 계정의 파기가 시간 제한에 걸려 끝나지 않는다.
2. [파일 삭제](#파일-삭제) Job을 켜고 동작을 확인한다. 파일이 모두 지워져야 파기가 끝나므로 이 Job이 꺼져 있으면 계정 파기 Job을 켤 수 없다.
3. `enable_worker_purge_job = true`로 적용한다. 일정이 바로 시작된다.
4. 파기할 계정이 생기면 로그의 `succeeded`와 `파일 삭제를 기다린다`를 확인한다. 같은 `jobId`가 계속 기다리면 남은 `media_deletion_jobs`를 확인한다.

## 작업 적체 집계

`plasurf-worker-metrics` Job이 15분마다 밀린 작업과 오래 처리되지 않은 이미지를 세어 Cloud Monitoring에 보낸다. 데이터는 바꾸지 않는다. 지표의 뜻은 [worker 안내](../../../jobs/worker/README.md#지표)에 있다.

1. 마이그레이션을 실행하고 `worker_image`를 지정한 뒤 `enable_worker_metrics_job = true`로 적용한다. 다른 주기 작업보다 먼저 켜도 된다.
2. 15분 뒤 Job이 성공했는지, 측정항목 탐색기에서 `plasurf.audit_outbox.unpublished`가 보이는지 확인한다. 권한을 준 직후에는 `HTTP_403`으로 실패할 수 있다.
3. 다른 주기 작업은 켜면 실행 결과(`plasurf.worker.run.*`)를 스스로 보낸다. 별도 설정은 없다.

## SGIS 행정구역 조회

`plasurf-worker-sgis` Job이 시·군·구 코드가 빈 장소를 SGIS에서 조회해 행정구역을 채운다. 결과별 처리는 [worker 안내](../../../jobs/worker/README.md#sgis-행정구역-조회)에 있다. Job과 일정을 따로 켠다.

1. V22까지 마이그레이션을 실행한다. 이미 켠 worker가 있어도 migrate Job이 권한을 추가한다.
2. [SGIS 연결](#sgis-연결)의 1~2번대로 운영용 키를 등록한다. 관리자 API와 같은 키를 쓴다.
3. `worker_image`를 지정하고 `enable_worker_sgis_job = true`로 적용한다. 일정은 만들지 않는다.
4. `gcloud run jobs execute plasurf-worker-sgis --region=asia-northeast3 --project=PROJECT_ID --wait`를 반복해 1,000건을 시험한다. 한 번에 최대 100건이다. 로그의 `counts`와 `place_region_lookups`로 성공률과 오류 종류를 확인한다.
5. 문제가 없으면 `enable_worker_sgis_schedule = true`와 `worker_sgis_interval_minutes = 5`로 적용한다. 첫 적재분을 처리하는 동안에만 5분마다 실행한다.
6. DB 담당자가 남은 건수를 확인한다. `not_tried`가 0이면 첫 적재분을 모두 한 번씩 조회한 것이다.

   ```sql
   SELECT count(*) FILTER (WHERE l.place_id IS NULL) AS not_tried,
          count(*) FILTER (WHERE l.status = 'RETRY_WAIT') AS retry_wait,
          count(*) FILTER (WHERE l.status = 'FAILED') AS failed,
          count(*) FILTER (WHERE l.status = 'NO_CODE') AS no_code
   FROM places p LEFT JOIN place_region_lookups l ON l.place_id = p.id
   WHERE p.sigungu_code IS NULL;
   ```

7. `worker_sgis_interval_minutes = 15`로 되돌려 적용한다. 재시도를 기다리는 건은 15분 주기로 처리한다. 되돌리지 않으면 실행 횟수만큼 비용이 계속 나온다.

하루 상한은 `worker_sgis_daily_cap`(기본 30,000회)이다. 키의 하루 한도 50,000회를 관리자 API와 나눠 쓰므로 그보다 작게 둔다. Job이 실패하면 `sgis_daily_usage`의 `stop_reason`을 확인한다. `AUTH_OR_CONFIG`이면 키를 확인해 고치고, 다음 실행이 성공하면 사유가 저절로 비워진다.

## 신고 증빙 사진

사진이 있는 게시글·리뷰·프로필을 신고하면 회원 API가 사진의 사본을 `evidence` 버킷에 만든다. 버킷이 없으면 이 신고만 `503`이다.

접수가 도중에 끊기면 신고에 연결되지 않은 회원 사진의 사본이 남는다. 만료 정리 Job이 이를 찾고 파일 삭제 Job이 지우므로 두 Job이 꺼져 있으면 버킷을 켤 수 없다.

1. [파일 삭제](#파일-삭제)와 [만료 데이터 정리](#만료-데이터-정리) Job을 켜고 동작을 확인한다.
2. `evidence_bucket_name`을 지정하고 `enable_evidence_bucket = true`로 적용한다. 회원 API, 관리자 API와 두 Job에 버킷이 함께 연결된다.
3. 사진이 있는 시험용 게시글을 신고해 접수되는지, 관리자 화면에서 증빙 사진이 열리는지 확인한다. 권한을 준 직후에는 반영될 때까지 실패할 수 있다.

열람 URL은 전용 계정 `plasurf-evidence-signer`로 서명한다. 관리자 API는 이 계정으로 서명만 할 수 있고 버킷을 직접 읽을 수 없다. 키를 만들거나 등록할 필요는 없다.

## 운영 알림

대상은 `plasurf-docs`의 `infrastructure/operations.md` "알림 기준"을 따른다. 수치는 [alerts.tf](alerts.tf)에 있는 초기값이며 운영하며 조정한다. 알림은 이메일로 받는다.

1. 받을 사람의 이메일을 `production.tfvars`의 `alert_emails`에 넣고 `enable_alerts = true`로 적용한다. DB와 앱을 켠 뒤에 적용한다. 아직 들어오지 않은 지표의 규칙도 함께 만들어지며, 지표가 들어오기 전에는 울리지 않는다.
2. 주기 작업의 일정을 만들면 작업별 미실행 알림도 생긴다. 실행 기록이 없으면 바로 울리므로 작업을 만든 직후 한 번씩 직접 실행한다. 만료 정리는 25시간, 나머지는 1~3시간 동안 실행이 없을 때 울린다.
3. 도메인이 실제로 열린 웹을 `uptime_check_targets`에 추가한다. 관리자 웹을 먼저 열면 `["admin"]`, 회원 웹도 열면 `["web", "admin"]`으로 바꾼다.
4. 예산 알림은 `billing_account_id`와 `project_number`를 넣고 `enable_budget_alert = true`로 적용한다. 적용하는 계정에 결제 계정의 `Billing Account Costs Manager` 역할이 필요하고, 결제 통화가 원화가 아니면 만들 수 없다. 월 7만 원과 10만 원에서 알리며 지출을 막지는 않는다.
5. 수신을 확인한다. 이메일이 오지 않으면 `alerting-noreply@google.com`이 스팸으로 분류됐는지 본다.

- 지표 이름이 틀려도 적용은 성공하고 알림만 울리지 않는다. 첫 적용 뒤 콘솔의 Metrics Explorer에서 각 규칙의 쿼리에 나오는 지표가 실제로 들어오는지 확인한다.
- 5xx와 응답 지연은 로드밸런서의 지표를 쓰므로 로드밸런서를 켠 서비스만 본다. 표본으로 집계한 값이라 실제 요청 수와 정확히 같지 않다.
- 업타임 체크는 API를 점검하지 않는다. 요청이 없는 시간의 API 장애는 바로 알 수 없다.
- 알림 규칙은 빨라도 2027-09-01부터 유료가 된다. [Cloud Monitoring 요금](https://cloud.google.com/stackdriver/pricing)

## 현재 범위와 미완료 사항

- 모든 선택적 서비스는 기본적으로 꺼져 있다. 기본 구성은 API 활성화, VPC·서브넷, Artifact Registry를 포함하며 적용 시 리소스가 생긴다.
- 이미지 저장소 `plasurf-images`는 이 구성에서만 관리한다. 30일이 지난 이미지는 정리하고 이미지별 최근 10개는 남긴다. 이 저장소의 CI는 마이그레이션, worker와 장소 적재 이미지만 올리고 앱 이미지는 각 앱 저장소에서 올린다. 배포에는 검증된 이미지 digest를 사용한다.
- 웹 이미지는 입력값이며 실제 빌드·레지스트리 업로드는 별도다. 로드밸런서는 회원 웹(`enable_web_load_balancer`)과 관리자 도메인(`enable_admin_load_balancer`)을 따로 켤 수 있고, 주소 하나를 함께 쓴다. DNS A 레코드를 출력 IP로 설정해야 관리형 인증서가 발급된다. URL map은 회원 웹, 회원 API, 관리자 도메인을 나눈다. 회원 API는 회원 웹을 켜야 연결할 수 있다.
- 공개 서비스에는 `allUsers` 권한을 주지 않는다. 조직 정책(`iam.allowedPolicyMemberDomains`)이 조직 밖 주체에 권한을 주는 것을 막기 때문이다. 대신 로드밸런서에 도메인을 연결할 때 서비스의 호출 권한 검사를 끈다(`invoker_iam_disabled`). ingress 제한은 그대로여서 로드밸런서와 내부 요청만 들어온다. 실제 GCP에서는 아직 확인하지 않았다.
- 관리자 도메인은 기본적으로 꺼져 있다. 관리자 웹 이미지는 `VITE_API_MODE=http`로 빌드해 실제 API를 사용한다. `enable_admin_load_balancer`를 켜면 `admin.plasurf.com/api/*`는 관리자 API로, 나머지는 관리자 웹으로 보낸다. 관리자 웹의 `/invitation`과 `/password-reset/confirm` 응답에는 웹 이미지에서 `Referrer-Policy: no-referrer`를 적용해야 한다.
- 회원 API와 관리자 API는 비밀번호 재설정 메일을 응답 뒤에 보내므로 CPU를 항상 할당한다. 인스턴스가 떠 있는 동안 요청이 없어도 비용이 나온다. 최소 인스턴스는 0대지만 가동 확인이나 봇이 계속 호출하면 꺼지지 않으므로, 도메인을 공개한 뒤 인스턴스 수를 확인한다.
- 지도 조회 주소에는 이용자의 위치가 될 수 있는 좌표가 들어 있어 Cloud Run 요청 로그에서 제외한다. 이 요청은 5xx가 나도 요청 로그에 남지 않으므로 앱 로그와 지표로 확인한다. 로드밸런서 로그는 꺼져 있으며, 켜려면 같은 제외를 먼저 추가한다. 이미 저장된 로그는 지워지지 않는다.
- DB 백업은 회원 정보가 들어 있어 서울 리전에만 저장한다. 서울 리전 전체에 장애가 나면 백업도 쓰지 못할 수 있다. 위치를 바꿔도 이미 만든 백업은 옮겨지지 않는다. 첫 자동 백업이 생기면 저장 위치를 확인한다.
- Cloud SQL은 기본 비활성화다. DB 역할은 위 순서의 SQL로 직접 만든다. 최대 연결 50개 중 회원 API가 인스턴스당 6개로 최대 18개, 관리자 API가 인스턴스당 4개로 최대 8개를 사용한다. SQL 마이그레이션은 로컬 PostgreSQL 18.7에서 V25까지 적용을 확인했으며 Cloud SQL에서는 검증 전이다.
- 이미지 처리기(media-processor)는 기본 비활성화다. 내부 ingress와 인증 필수이며, 1 vCPU·2GiB 인스턴스가 한 번에 한 건을 처리하고 요청은 75초로 제한한다. 업로드 버킷의 CORS는 `PUT`과 `Content-Type`·`x-goog-content-length-range` 헤더만 허용하므로 API가 발급하는 업로드 메서드·헤더와 맞춰야 한다. 실패한 알림은 10~60초 간격으로 다시 보낸다. 명세에 값이 없어 전체 처리 시한 5분에 맞춘 제안값이다. 운영에서 변환을 확인한 뒤 `media` 버킷 권한을 생성과 조회로 줄인다. 데드레터와 알림은 아직 없다.
- 메일 발송은 회원 API를 `enable_api_email`, 관리자 API를 `enable_admin_email`로 켠다. 회원 메일이 꺼져 있으면 이메일 가입 인증을 완료할 수 없다. 관리자 메일이 꺼져 있으면 초대·비밀번호 재설정 메일은 늘 실패로 기록된다.
- 회원 API, 관리자 API, 이미지 처리기는 켜면 앱 지표를 60초마다 보낸다. 서비스를 켠 뒤 Cloud Monitoring의 측정항목 탐색기에서 회원 API와 이미지 처리기는 `hikaricp.connections.active`, 관리자 API는 `r2dbc.pool.acquired`가 보이는지 확인한다. `plasurf.mail.sends`는 메일을 한 번 보낸 뒤 확인하며, 관리자 API의 값은 `realm`이 `ADMIN`이다. 앱 로그에 `지표를 보내지 못했다`가 이어지면 `reason`을 확인한다. 권한을 준 직후의 `HTTP_403`은 반영을 기다리면 사라질 수 있다. 알림 규칙과 업타임 체크는 [운영 알림](#운영-알림)에서 켠다.
- 주기 작업은 감사 이벤트 전송, 파일 삭제, 만료 정리, 계정 파기, 작업 적체 집계와 SGIS 행정구역 조회가 있다. SGIS는 가짜 서버로만 확인했다.
- 서브넷은 자동 격리 경계가 아니다. API와 워커를 추가할 때 서비스 계정·DB 계정·네트워크 송신 정책을 함께 설정한다.

## 가비아에서 Cloud DNS로 이전

Cloud DNS는 기본적으로 비활성화되어 있다. 영역을 생성해도 가비아의 네임서버는 자동으로 바뀌지 않는다. Terraform 적용 전 생성할 리소스와 비용을 검토한다.

1. 기존 DNS 제공업체에서 A, AAAA, CNAME, MX, TXT(SPF·DKIM·DMARC 포함), CAA 및 기타 사용 중인 레코드 전체를 확인한다. `dns_existing_records`에 확인한 레코드를 입력한다. Cloud DNS가 관리하는 영역 루트 NS·SOA는 입력하지 않는다.
2. DNSSEC과 가비아 부가서비스 사용 여부를 확인한다. DNSSEC이 활성화되어 있다면 DS 레코드와 DNSSEC 이전 절차를 별도로 계획하기 전에는 네임서버를 변경하지 않는다.
3. `enable_cloud_dns = true`로 영역과 기존 레코드를 먼저 생성하고 `terraform output dns_name_servers`로 네임서버를 확인한다. 회원 웹을 아직 이전하지 않는다면 `enable_web_dns_record`는 `false`로 두고 기존 웹 A 레코드도 그대로 입력한다.
4. 새 네임서버 각각에 `dig @NAME_SERVER plasurf.com. A`, `dig @NAME_SERVER plasurf.com. MX`, `dig @NAME_SERVER _dmarc.plasurf.com. TXT` 등으로 실제 사용하는 모든 레코드를 질의해 기존 응답과 비교한다. 예시는 실제 레코드에 맞게 바꾼다.
5. 가비아에서 **My가비아 → 서비스 관리 → 도메인 통합 관리툴 → 도메인 선택 → 네임서버**로 이동해 Cloud DNS가 출력한 네임서버를 모두 등록하고 소유자 인증 후 적용한다. 기존 DNS는 전파와 검증이 끝날 때까지 유지한다.
6. `dig NS plasurf.com +short` 등으로 위임 전환을 확인하고, 기존 웹·메일·도메인 인증 등 실제 서비스도 확인한다. DNS 전파는 시간이 걸릴 수 있다.

로드밸런서로 웹을 전환할 때는 별도 작업으로 계획한다. `enable_web_dns_record = true`를 지정하고 같은 이름·타입의 기존 A 레코드는 목록에서 제거한다. 이미 Terraform이 기존 A 레코드를 관리 중이었다면 서로 다른 리소스 주소 사이의 삭제·생성이 계획될 수 있으므로, 적용 전 상태 이전 등을 검토해 단절이나 충돌을 방지한다. 기존 AAAA나 CNAME, 트래픽 전환과 인증서 검증에 미치는 영향도 확인한다. 회원 API 레코드는 `enable_api_dns_record`, 관리자 레코드는 `enable_admin_dns_record`로 따로 켠다. 예시 tfvars의 DNS 값은 실제 운영값이 아니다.
