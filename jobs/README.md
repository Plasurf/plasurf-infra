# Cloud Run Job 코드

`consent/`는 운영자가 수동으로 실행하는 [동의 문서 등록 CLI](consent/README.md)다. `worker/`에 공통 워커 이미지와 작업별 코드를 둔다. 작업 종류를 인자로 선택하고, Cloud Run Job마다 실행 명령과 스케줄을 별도로 설정한다. 여러 Job이 공유할 코드가 생기면 `shared/`에 둔다.

작업은 성공 시 종료 코드 0, 실패 시 0이 아닌 코드로 종료한다. 재시도와 중복 실행에 안전하도록 설계하고 실행 ID, 처리 건수와 오류를 기록한다. `consent/`는 Python을 사용한다. 워커의 런타임과 빌드 구성은 첫 작업을 구현할 때 정한다.

작업 목록과 주기는 [운영 기준](../../plasurf-docs/infrastructure/operations.md#주기-작업-worker)을 따른다.
