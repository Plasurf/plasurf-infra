# Terraform

`environments/production`에 운영 환경의 루트 구성을 둔다. 재사용할 리소스가 생기면 `modules/`에 구현한다. 구체적인 리소스와 provider 버전, 원격 백엔드는 GCP 프로젝트와 상태 버킷을 정한 후 추가한다.

시크릿 값은 Terraform 입력값이나 데이터 소스로 가져오지 않는다. Secret Manager의 시크릿과 IAM, Cloud Run의 시크릿 참조만 정의하고 값은 별도로 등록한다. 환경 변수로 주입하는 경우 명시적인 시크릿 버전을 사용한다.
