# 상권정보 첫 적재 CLI

소상공인시장진흥공단 상가(상권)정보의 서울 상가 목록을 공용 장소로 적재한다. 기준은 [상권정보 적재 정책](../../../plasurf-docs/design/place-import/semas.md)을 따른다. 운영에서는 Cloud Run Job으로 실행한다. [실행 방법](../../terraform/environments/production/README.md#상권정보-첫-적재)

2026-09-30 기준 배포본의 서울 25개 구만 지원한다. 업종 매핑과 기준 건수는 [mapping.json](mapping.json)에 있고, 내용을 바꾸면 `version`도 올린다.

## 사용법

| 모드 | 실행 위치 | 하는 일 |
|---|---|---|
| `prepare` | 운영자 PC | 배포 ZIP과 업종 코드표로 버킷에 올릴 폴더와 `manifest.json`을 만든다 |
| `preview` | Cloud Run Job | 입력, 카테고리, 기존 장소를 확인하고 반영할 건수를 남긴다. DB에 쓰지 않는다 |
| `apply --preview RUN_ID` | Cloud Run Job | 성공한 `preview`와 환경, 입력, 매핑, 이미지가 모두 같을 때만 등록한다 |

`prepare`는 [상가정보](https://www.data.go.kr/data/15083033/fileData.do)의 `20260930` ZIP과 [업종 코드표](https://www.data.go.kr/data/15067631/fileData.do) CSV를 받은 폴더에서 실행한다. 시각에는 각 파일을 내려받은 시각을 적는다.

```sh
docker build -t plasurf-place-import jobs/place-import
cd DOWNLOAD_FOLDER && mkdir -p semas-upload
docker run --rm --user "$(id -u)" -v "$PWD:/in:ro" -v "$PWD/semas-upload:/out" plasurf-place-import prepare \
  --zip "/in/소상공인시장진흥공단_상가(상권)정보_20260930.zip" --stores-fetched-at 2026-11-07T14:55:00+09:00 \
  --codes "/in/업종코드.csv" --codes-fetched-at 2026-11-07T14:55:00+09:00 --output /out
```

성공하면 종료 코드 0, 중단하면 1, 인자가 잘못되면 2다.

## 처리 기준

- 아래에 하나라도 해당하면 `preview`와 `apply`가 DB에 쓰기 전에 실패한다.
  - 파일의 크기나 SHA-256이 `manifest.json`과 다르다.
  - 원천 행 수, 카테고리별 후보 수, 장소명 보류 사유별 행 수, 지점명을 붙인 행 수가 기준과 다르다.
  - 매핑한 업종의 이름이 공식 코드표나 상가 목록과 다르다.
  - 카테고리 11개가 없거나 아이콘이 다르다. 매핑에 쓰는 10개 중 비활성인 것이 있다.
  - 이미 등록된 업종 매핑이 다르다.
- 번호, 상호명, 좌표에 문제가 있는 행과 번호가 같은데 값이 다른 행은 보류하고 나머지를 등록한다. 매핑하지 않은 업종은 행이 많아 업종별 건수만 남긴다.
- 장소명은 [정책](../../../plasurf-docs/design/place-import/semas.md#장소명-만들기)에 따라 [place_name.py](place_name.py)에서 만든다. 전각 문자와 맨 앞의 기호를 정리하고, `업소명없음`이나 업종명뿐인 이름, `*`가 든 이름은 보류한다. 지점명은 위치가 분명할 때만 공백 없이 뒤에 붙인다.
- `&`로 시작하거나 소괄호 짝이 맞지 않는 이름은 등록하고 결과의 `source.nameReview`에 남긴다. 적재 뒤 `SUPERADMIN`이 관리자 화면에서 확인한다.
- 층은 `1`~`99`와 `B1`~`B9`만 저장한다. 세 자리 이상은 `101`처럼 호수로 보이는 값이 대부분이라 비워 두고 유형별 건수를 남긴다.
- 좌표는 서울을 감싸는 범위(경도 126.7~127.3, 위도 37.4~37.75)만 받는다.
- 장소, 대표 카테고리, 외부 ID는 함께 저장한다. 1,000건씩 저장하고, 묶음이 실패하면 한 건씩 저장해 문제가 있는 건만 실패로 남긴다. 실패가 100건에 이르면 멈춘다.
- 실패하거나 중단되면 원인을 해결하고 같은 `preview`의 실행 ID로 `apply`를 다시 실행한다. 이미 저장한 장소는 건너뛴다.

## 실행 결과

버킷의 `semas/20260930/runs/{실행 ID}/`에 `started.json`과 `result.json`을 만든다. `started.json`만 있으면 실행이 도중에 강제로 끝난 것이다. 개별 행은 상가업소번호와 사유만 남기고 상호명과 주소는 로그와 결과에 넣지 않는다.

| `result.json` | 내용 |
|---|---|
| `succeeded`, `error`, `issues` | 성공 여부와 중단한 이유 |
| `input` | 환경, 기준일, 파일과 매핑의 SHA-256, 이미지 digest |
| `source` | 자치구·카테고리별 건수, 제외와 보류 건수, 장소명 처리별 행 수(`names`)와 확인 목록(`nameReview`), 해석하지 못한 층 표기 |
| `places`, `newMappings` | 신규·기존·보류 건수와 새로 등록할 업종 매핑 수 |
| `applied` | `apply`에서 등록·실패한 건수와 DB에 등록된 전체 건수 |

`source.names`의 값은 다음과 같다. 보류한 행의 번호와 사유는 `source.heldRows`에 있다.

| 값 | 뜻 |
|---|---|
| `NAME_MISSING`, `NAME_IS_CATEGORY`, `NAME_HAS_ASTERISK`, `INVALID_NAME_LENGTH` | 보류. 이름 없음, 업종명뿐인 이름, `*` 포함, 100자 초과 |
| `FULL_WIDTH`, `LEADING_SYMBOL` | 상호명의 전각 문자나 맨 앞 기호를 정리함 |
| `JOINED_BRANCH`, `JOINED_STARBUCKS`, `JOINED_GOLF_RANGE` | 지점명을 붙임 |
| `SKIPPED_BUSINESS_WORD`, `SKIPPED_ALREADY_IN_NAME`, `SKIPPED_OTHER_BRANCH_IN_NAME`, `SKIPPED_UNKNOWN_POSITION` | 지점명을 붙이지 않음. `백화점`·`전문점`, 같은 지점명이나 다른 지점 표기가 이미 있음, 붙일 위치를 알 수 없음 |

## 환경 변수

`prepare`에는 필요 없다.

| 이름 | 값 |
|---|---|
| `IMPORTS_BUCKET` | 입력과 결과를 두는 버킷 이름 |
| `TARGET_ENVIRONMENT` | 대상 환경. 운영은 `production` |
| `IMAGE_DIGEST` | 실행하는 이미지의 `sha256:...` |
| `DB_URL` | `postgresql://HOST:5432/plasurf?sslmode=require` |
| `DB_USERNAME`, `DB_PASSWORD` | `plasurf_import` 계정. 비밀번호는 Secret Manager에 둔다 |

## 테스트와 의존성

저장소 루트에서 실행한다. 임시 PostgreSQL에 실제 마이그레이션을 적용하고 `plasurf_import` 권한으로 확인한다.

```sh
jobs/place-import/tests/run.sh
```

의존성은 [동의 문서 등록 CLI](../consent/README.md#테스트와-의존성)와 같은 방법으로 바꾼다.
