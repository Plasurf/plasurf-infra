# Terraform

첫 출시는 운영 환경만 구성하며, 컨테이너 이미지 저장소를 포함한 리소스는 [environments/production](environments/production/README.md)에 정의되어 있다. [개발 환경](environments/development/README.md)은 첫 출시 이후 필요할 때 별도 프로젝트와 상태로 추가한다. 실제 GCP에는 기본으로 켜진 공통 리소스(API, 네트워크, 이미지 저장소)만 적용했다. 기본 리전은 서울(`asia-northeast3`)이고, 운영의 선택적 서비스는 모두 기본적으로 비활성화되어 있다.

## 인프라 구성

다음은 운영 구성에서 선택적 리소스를 모두 활성화했을 때의 모습이다. 점선은 별도 활성화가 필요한 리소스를 나타낸다.

```mermaid
flowchart LR
  user[사용자] --> dns[외부 DNS]
  dns -.-> lb[외부 HTTPS 로드밸런서\n고정 IP · 관리형 인증서]
  lb -.-> web[회원 웹\nCloud Run]
  lb -.-> api[회원 API\nCloud Run]
  lb -.-> admin[관리자 웹\nCloud Run]
  lb -. /api .-> adminapi[관리자 API\nCloud Run]

  subgraph gcp[Google Cloud · 서울 리전]
    lb
    web
    api
    adminapi
    secrets[Secret Manager]
    migrate[migrate\nCloud Run Job]
    consent[동의 문서 등록\nCloud Run Job]
    owner[최초 OWNER 발급\nCloud Run Job]
    admin
    registry[Artifact Registry\n컨테이너 이미지]
    subgraph vpc[plasurf-vpc]
      subnets[서브넷\nmember · admin · worker · media]
      psa[Private Services Access]
    end
    psa -.-> db[Cloud SQL\nPostgreSQL 18 · 사설 IP]
    uploads[원본 업로드 버킷] -. OBJECT_FINALIZE .-> topic[Pub/Sub 토픽 · 푸시 구독]
    topic -. 인증된 푸시 .-> processor[media-processor\nCloud Run]
    processor -. 원본 읽기 .-> uploads
    processor -. 결과 쓰기 .-> media[변환 미디어 버킷]
    processor -. Direct VPC egress .-> subnets
    api -. Direct VPC egress .-> subnets
    migrate -. Direct VPC egress .-> subnets
    adminapi -. Direct VPC egress .-> subnets
    api -. 동의 문서 읽기 .-> legal[동의 문서 버킷]
    consent -. 동의 문서 읽기 .-> legal
    consent -. Direct VPC egress .-> subnets
    owner -. Direct VPC egress .-> subnets
    import[상권정보 첫 적재\nCloud Run Job] -. 입력 읽기 · 결과 생성 .-> imports[외부 장소 데이터 버킷]
    import -. Direct VPC egress .-> subnets
    scheduler[Cloud Scheduler\n15분마다] -.-> audit[감사 이벤트 전송 Job]
    audit -. 기록 생성 .-> auditbucket[감사 이벤트 버킷]
    audit -. Direct VPC egress .-> subnets
    secrets -.-> audit
    secrets -.-> consent
    secrets -.-> owner
    secrets -.-> import
    secrets -.-> api
    secrets -.-> adminapi
    secrets -.-> migrate
  end
```

| 구분 | Terraform에 정의된 내용 | 기본 상태 |
| --- | --- | --- |
| 공통 | 필요한 GCP API, Docker용 Artifact Registry, VPC와 4개 서브넷 | 생성 대상 |
| GitHub Actions | 장기 키 없는 GitHub 인증 연결, 이미지 업로드 전용 서비스 계정과 저장소 쓰기 권한 | 비활성화 |
| 회원 웹 | Cloud Run 서비스와 전용 서비스 계정 | 비활성화 |
| 회원 웹 로드밸런서 | 외부 HTTPS 로드밸런서, 고정 IP, 관리형 인증서, HTTP→HTTPS 리디렉션. 회원 웹 활성화 필요 | 비활성화 |
| 회원 API | Cloud Run 서비스와 전용 서비스 계정, 로드밸런서의 API 도메인 경로와 인증서. 데이터베이스 활성화 필요 | 비활성화 |
| 동의 문서 | 원문 버킷과 회원 API의 읽기 권한. 수동으로 실행하는 등록 Job과 운영자의 실행 권한은 데이터베이스와 버킷 활성화 필요 | 비활성화 |
| 장소 적재 | 외부 장소 데이터 버킷과 운영자의 등록 권한. 수동으로 실행하는 상권정보 첫 적재 Job은 데이터베이스와 버킷 활성화 필요 | 비활성화 |
| 감사 이벤트 | 보관 버킷과 운영자의 읽기 권한, 15분마다 실행하는 전송 Job과 일정. Job은 데이터베이스와 버킷 활성화 필요 | 비활성화 |
| 비밀값 | Secret Manager 항목과 실행 주체별 읽기 권한. 데이터베이스와 함께 생성하며 내부용 값은 자동 생성, 외부에서 받는 값은 직접 등록 | 비활성화 |
| 마이그레이션 | Flyway를 실행하는 Cloud Run Job과 전용 서비스 계정. 데이터베이스 활성화 필요 | 비활성화 |
| 관리자 API | Cloud Run 서비스와 전용 서비스 계정. 데이터베이스 활성화 필요 | 비활성화 |
| 최초 OWNER 발급 | 첫 관리자를 초대하는 수동 실행 Job과 운영자의 실행 권한. 관리자 메일 발송 활성화 필요 | 비활성화 |
| 관리자 웹 | Cloud Run 서비스와 전용 서비스 계정 | 비활성화 |
| 관리자 도메인 | 로드밸런서의 `/api` 경로와 관리자 웹 연결, 인증서, 익명 호출 허용. 관리자 웹·API와 회원 웹 로드밸런서 활성화 필요 | 비활성화 |
| 데이터베이스 | Private Services Access와 Cloud SQL for PostgreSQL 18. 사설 IP, 서울 리전에 저장하는 자동 백업 및 시점 복구 | 비활성화 |
| 미디어 처리 | 업로드·결과 버킷, Storage 알림, Pub/Sub 인증 푸시, 내부 Cloud Run 서비스. 데이터베이스 활성화 필요 | 비활성화 |

회원 웹 도메인의 DNS는 Terraform 외부에서 설정한다. 관리자 도메인은 실제 API를 사용하는 관리자 웹 이미지를 준비한 뒤 공개한다. 서브넷 자체가 서비스 간 격리를 보장하지 않는다. 그 외 워커와 배포 자동화도 아직 이 구성에 포함되지 않는다.

## 디렉터리와 운영

- `environments/production/`: 운영 환경의 리소스, 입력값 및 출력값. 적용 전 준비와 미완료 사항은 [운영 Terraform 안내](environments/production/README.md)를 따른다.
- `environments/development/`: 첫 출시 이후 추가할 개발 환경을 위한 자리. 현재 리소스 정의는 없다.
- `modules/`: 재사용 모듈을 위한 디렉터리. 필요해지면 모듈을 추가한다.

Terraform 상태는 사전에 별도로 준비한 접근 제한 GCS 버킷에 저장한다. 시크릿 값은 Terraform 입력값이나 데이터 소스로 가져오지 않는다. 내부용 값은 상태에 남지 않는 쓰기 전용 속성으로 만들고, 나머지는 별도로 등록한다. 실제 tfvars, 비밀값, 상태와 plan 파일은 커밋하지 않는다.
