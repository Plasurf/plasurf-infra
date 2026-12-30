# PostgreSQL 마이그레이션

[전체 ERD](ERD.md)에 47개 테이블의 관계, 컬럼과 제약을 정리한다. 원본 데이터 모델이 변경되면 ERD도 함께 갱신한다.

`sql/`의 `V1__...sql`부터 버전 순서대로 Flyway가 실행한다. V1~V6은 영역별 테이블, V7은 외래키, V8은 주요 제약과 인덱스를 정의한다. V9는 비밀번호 재설정 요청 집계 테이블·인덱스·행 수준 보안을, V10은 신고 사유 코드 제약을, V11은 분류 설명·레이블 타입과 이름·코드 제약을 추가한다. V12는 관리자 역할 코드를 등록하고, V13은 로그인 실패 집계의 행 수준 보안을, V14는 영구 삭제한 대상의 노출 제한을 종료하는 함수를 추가한다. V15는 장소별 기록 인덱스를, V16은 장소의 이름·좌표·정렬 인덱스와 이름 검색 함수를 추가한다. V17은 회원 이미지의 실패 사유와 이미지 실패 사유 제약을 추가하고, V18은 레이블 타입을 필수로 바꾼다. V19는 파일 삭제 작업에 버킷 코드를 추가하고, V20은 만료된 세션을, V21은 팔로우 요청을 지울 때 쓰는 인덱스를 추가한다. V22는 SGIS 행정구역 조회 상태와 하루 호출 집계 테이블, 장소의 관리자 위치 변경 시각을 추가한다. Flyway가 적용 이력을 관리하며, `main`에 합친 파일은 수정하지 않고 새 버전으로 보완한다.

현재 SQL은 초기 초안이다. 로컬 PostgreSQL 18.7에서 V22까지의 적용과 V11~V14·V17~V19·V22의 주요 제약·권한, V15~V16 인덱스의 실행 계획을 확인했다. Cloud SQL에서의 적용 검증이 필요하며, 운영 DB에 적용하기 전 나머지 제약도 상세 설계와 대조해야 한다. 서비스 역할 생성과 worker의 나머지 테이블 권한은 아직 구현하지 않았다. 여러 행이나 외부 저장소에 걸친 업무 규칙은 SQL의 단순 제약만으로 보장되지 않으므로 애플리케이션 트랜잭션과 작업자 구현에서 처리해야 한다.

`Dockerfile`은 Flyway와 `sql/`을 담은 이미지를 만든다. 운영에서는 앱 배포와 별도로 [승인을 받아 실행](../terraform/environments/production/README.md#운영-db-마이그레이션)하고 성공한 경우에만 앱을 배포한다. 실패하면 자동으로 다시 실행하지 않는다. 먼저 적용되므로 이전 앱 버전에서도 동작하게 작성한다. DB 접속 정보는 Secret Manager를 통해 전달하며 이 폴더에 저장하지 않는다.

## 검사

저장소 루트에서 `migrations/tests/run.sh`를 실행한다. `Dockerfile`로 만든 이미지를 임시 PostgreSQL 18.7에 적용해 버전 올리기, 제약, 서비스 역할의 권한과 동시 실행을 확인한다. 하나만 실행하려면 `migrations/tests/run.sh admin_grants`처럼 이름을 지정한다. V15~V16 인덱스의 실행 계획과 Cloud SQL 적용은 확인하지 않는다.

검사는 `tests/cases/`에 파일로 추가한다. 테이블을 추가하면 두 백엔드의 권한 없는 테이블 목록이 달라져 검사가 실패할 수 있다. 권한이 의도와 맞는지 확인한 뒤 콜백이나 목록을 고친다.

## 재설정 집계 권한과 신고 사유 제약

재설정 집계 권한은 PostgreSQL 서비스 역할 `plasurf_member`, `plasurf_admin`, `plasurf_worker`에 부여한다. 실제 서비스는 각각 테이블 소유자나 슈퍼유저 권한이 없는 해당 역할로 접속한다. 역할은 환경에서 준비한다. 역할을 나중에 준비한 경우 Flyway `migrate`를 다시 실행하면 기존 역할에 권한을 부여한다. 로컬 Compose의 회원 권한 초기화 뒤에도 이 권한을 다시 부여한다.

기존 환경에 신고 행이 있으면 V10 적용 전에 `reason_code`가 허용 목록을 따르는지 확인한다. 허용되지 않는 행이 있으면 사유를 확인해 교정한 뒤 적용한다. V10은 기존 행도 검증한다.

## 회원·관리자 백엔드의 테이블 권한

`plasurf_member`의 테이블 권한은 `afterMigrate__zz_service_role_grants.sql`에서 부여한다. 담당 테이블은 읽고 쓰며, 파일 삭제 작업과 감사 이벤트는 조회와 등록만, 장소·분류·제한 기록·동의 문서는 조회만 할 수 있다. 관리자 테이블과 Flyway 이력에는 권한이 없다. 회원 API가 쓰는 테이블을 추가하면 이 파일도 함께 고친다.

`plasurf_admin`은 관리자 테이블과 장소·분류를 읽고 쓴다. 제한 기록은 삭제할 수 없고, 신고와 회원 자료는 조회만 할 수 있다. 회원의 비밀번호·세션·소셜 계정과 소셜 관계에는 권한이 없다. `reports.id`의 `UPDATE` 권한은 조치에 연결할 신고를, `posts.id`·`profiles.id`·`profile_places.id`의 `UPDATE` 권한은 제한할 대상을 `FOR SHARE`로 잠그기 위한 것이다. 대상을 잠그는 관리자 API를 배포하기 전에 migrate Job을 실행해 이 권한을 먼저 적용한다.

콜백은 권한을 추가만 한다. 이미 부여한 권한을 줄일 때는 `REVOKE`를 새 마이그레이션에 넣고 콜백에서도 뺀다. 회원 API 저장소의 `flyway-callbacks/afterMigrate__member_grants.sql`은 로컬·테스트용이며 이 파일보다 먼저 실행된다.

## 분류, 역할 권한과 제한 종료 함수

- 기존 분류의 이름이 1~50자가 아니거나 코드가 `^[a-z][a-z0-9_]{1,31}$`를 따르지 않으면 V11이 실패한다. 값을 교정한 뒤 적용한다.
- V18은 `type`이 없는 레이블이 하나라도 있으면 실패하고 아무것도 바꾸지 않는다. 레이블마다 타입을 지정한 뒤 다시 적용한다. `type`을 저장하지 않는 이전 관리자 API로는 레이블을 등록할 수 없다.
- 로그인 실패 집계는 `plasurf_member`와 `plasurf_admin`이 자기 영역의 행만, `plasurf_worker`가 만료된 행만 다룬다. 역할별 권한은 `afterMigrate__zz_service_role_grants.sql`에서 부여한다.
- `end_deleted_target_restriction(target_type, target_id)`는 삭제와 같은 트랜잭션에서 대상을 삭제한 뒤 호출한다. 대상이 남아 있으면 오류를 내고, 활성 제한이 없으면 `false`를 반환한다. 회원 백엔드와 worker만 실행할 수 있다.

## 장소 조회 인덱스

- 좌표·정렬 인덱스와 장소별 기록 인덱스는 기존 조회에 그대로 사용된다.
- 이름 검색에서 `idx_places_name_grams`를 사용하려면 기존 이름 조건에 `name_grams(name) @> name_grams(검색어)`를 추가한다. 이 조건은 후보만 좁히므로 이름 조건을 대신하지 않는다. 검색어에는 `LIKE`용 이스케이프를 적용하지 않은 원래 값을 전달한다.
- 서울 장소를 처음 적재하기 전에 V16을 적용한다.

## 이미지 실패 사유와 동의 문서 등록 계정

- `media`와 `place_photo_uploads`의 `error_code`는 `UNSUPPORTED_TYPE`, `TOO_LARGE`, `PROCESSING_FAILED`만 허용한다. `FAILED`로 바꿀 때 같은 문장에서 함께 저장한다.
- V17은 사유가 없는 기존 실패 행을 `PROCESSING_FAILED`로 채운다. `place_photo_uploads`에 다른 값이 있으면 실패하므로 교정한 뒤 적용한다.
- 동의 문서 등록 Job은 `plasurf_consent`로 접속한다. `consent_document_versions` 조회와 추가만 할 수 있다. 다른 서비스 역할처럼 환경에서 준비하고, 나중에 준비했다면 Flyway `migrate`를 다시 실행한다.
- 이미지 처리기는 `plasurf_media`로 접속한다. `media`와 `place_photo_uploads` 조회와 수정, `media_deletion_jobs` 추가만 할 수 있다.

## SGIS 조회 상태

`place_region_lookups`와 `sgis_daily_usage`는 `plasurf_worker`만 읽고 쓴다. `places.admin_location_changed_at`은 관리자 API가 기록하며, 값을 쓰지 않는 이전 버전과도 함께 쓸 수 있다. V22를 먼저 적용한 뒤 이 값을 쓰는 관리자 API를 배포한다.

## 파일 삭제 작업의 버킷

`media_deletion_jobs.bucket_code`는 `uploads`(원본), `media`(표시용 파일), `evidence`(신고 증빙)만 허용한다. 작업을 등록하는 앱이 파일을 만든 경로에 따라 기록한다. V19는 비어 있는 값도 허용하므로 이전 앱 버전과 함께 쓸 수 있다.

1. V19를 적용한 뒤 회원 API, 이미지 처리기, 관리자 API가 값을 쓰도록 배포한다.
2. [기존 작업 이관](../../plasurf-docs/design/data-lifecycle.md#기존-파일-삭제-작업-이관)에 따라 버킷을 확정할 수 있는 행만 채운다. 확정하지 못한 행은 비워 두고 직접 확인한다. 파일을 지우는 worker는 비어 있는 행을 처리하지 않는다.
3. 빈 값이 없으면 새 마이그레이션으로 `NOT NULL`을 적용한다.
