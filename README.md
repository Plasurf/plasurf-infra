# Plasurf 인프라와 작업

Terraform, PostgreSQL 마이그레이션, Cloud Run Job 워커를 함께 관리하는 프로젝트다. 현재는 디렉터리와 운영 기준만 준비했으며, 실제 리소스와 작업은 구현하지 않았다.

```text
terraform/
  environments/production/  운영 환경
  modules/                  재사용할 인프라 모듈
migrations/                PostgreSQL 스키마 변경 이력
jobs/
  worker/                   공통 워커 이미지와 작업별 실행 코드
  shared/                   여러 Job에서 공유하는 코드
```

인프라는 [배치 구성](../plasurf-docs/infrastructure/deployment.md)과 [운영 기준](../plasurf-docs/infrastructure/operations.md)을 따른다. 현재 운영 환경만 구성하며 로컬 개발은 PostgreSQL을 사용한다.

DB는 Cloud SQL for PostgreSQL 18을 기준으로 하며 로컬 개발도 PostgreSQL 18을 사용한다. Cloud SQL 마이너 버전은 자동 유지 관리에 따른다.

## 관리 원칙

- Terraform은 환경별로 실행하고 상태는 접근이 제한되고 객체 버전 관리가 켜진 별도 GCS 버킷에 보관한다. 백엔드 초기 설정은 실제 프로젝트와 버킷이 정해지면 추가한다.
- 비밀값은 Secret Manager에 직접 버전으로 등록한다. Terraform은 시크릿 리소스, 필요한 서비스 계정의 접근 권한과 Job의 시크릿 참조만 관리하며 값을 읽거나 상태에 넣지 않는다.
- 워커는 하나의 이미지로 빌드하고 작업 종류를 인자로 받는 별도 Cloud Run Job으로 실행한다. 실행 주기와 재시도 등은 Job별로 설정한다.
- 마이그레이션은 배포 직전 별도 Job으로 실행하고 성공을 확인한 뒤 앱을 배포한다. 마이그레이션 도구와 실행 방식은 구현 시 정한다.
- Terraform과 이미지 배포가 같은 Job 설정을 덮어쓰지 않도록 이미지 버전을 Terraform 입력으로 전달한다. 실제 CI 구성은 배포 방식을 정한 뒤 추가한다.

민감값, 로컬 환경 설정, Terraform 상태와 실행 계획은 Git에 커밋하지 않는다.
