# 워커

주기 작업의 공통 이미지다. 작업 종류를 인자로 받아 한 번 실행하고 끝난다. 운영에서는 작업마다 별도 Cloud Run Job과 일정으로 실행한다. 작업 목록과 주기는 [운영 기준](../../../plasurf-docs/infrastructure/operations.md#주기-작업-worker)을 따른다.

| 인자 | 하는 일 | 상태 |
|---|---|---|
| `audit` | 감사 이벤트를 `audit` 버킷에 전송 | 구현 |
| `media` | `media_deletion_jobs`에 등록된 파일을 버킷에서 삭제 | 구현 |
| | 계정 파기, 만료 정리, 적체 집계, SGIS 행정구역 조회 | 미구현 |

- `worker.py`: 진입점, 종료 코드와 실행 결과 로그
- `common.py`: 환경 변수, JSON 로그, DB 접속, 점유 시간과 재시도 간격
- `audit.py`: 감사 이벤트 전송
- `media.py`: 파일 삭제

모두 처리하면 종료 코드 0, 하나라도 실패하거나 시작하지 못하면 1, 인자가 잘못되면 2다. 로그에는 건수와 이벤트·작업 ID, 오류 종류만 남기고 이벤트 내용과 파일 키는 남기지 않는다.

## 점유와 재시도

`audit`와 `media`에 함께 적용한다. [명세](../../../plasurf-docs/design/data-lifecycle.md#파일-작업과-재시도)

| 항목 | 값 |
|---|---|
| Job 제한 시간 | 4분 |
| 점유 시간 | 5분. 실행이 중단되면 이 시간이 지난 뒤 다음 실행이 처리한다 |
| 재시도 간격 | 1분부터 두 배씩, 최대 1시간. 횟수 제한 없음 |
| 새 건을 시작하는 시간 | 실행 후 150초까지. 명세에 없어 이 저장소에서 정했다 |

## 감사 이벤트 전송

`audit_outbox`에서 보낼 이벤트를 50건씩 맡아 한 번에 최대 500건을 보낸다. 이벤트 한 건을 `event_id` 이름의 JSON 파일 하나로 저장한다. [객체 형식](../../../plasurf-docs/design/data-lifecycle.md#감사-버킷-객체-형식)

- 파일이 이미 있으면 앞선 실행이 저장한 것이므로 덮어쓰지 않고 완료로 기록한다.
- 저장에 실패하면 그 이벤트만 뒤로 미루고 나머지를 계속 보낸다.
- 전송을 마친 행은 지우지 않는다. 30일 뒤 만료 정리 작업이 지우며 아직 구현하지 않았다.

## 파일 삭제

`media_deletion_jobs`에서 50건씩 맡아 한 번에 최대 200건을 지운다. 작업에 기록된 `bucket_code`의 버킷에서만 지우고, `object_version`이 있으면 그 버전만 지운다.

- 파일이 이미 없으면 완료로 기록한다. 버킷 이름이 틀린 경우를 이와 혼동하지 않도록 시작할 때 연결된 버킷을 모두 확인하고, 하나라도 확인하지 못하면 아무 작업도 맡지 않고 실패로 끝낸다.
- `bucket_code`가 비어 있거나 버킷이 연결되지 않은 작업은 그대로 둔다. 남아 있으면 경고 로그에 건수(`held`)를 남긴다.
- 삭제에 실패하면 그 작업만 뒤로 미루고 나머지를 계속 처리한다. 오류 종류는 `last_error_code`에 남긴다.

## 환경 변수

| 이름 | 값 |
|---|---|
| `DB_URL` | `postgresql://HOST:5432/plasurf?sslmode=require` |
| `DB_USERNAME`, `DB_PASSWORD` | `plasurf_worker` 계정. 비밀번호는 Secret Manager에 둔다 |
| `AUDIT_BUCKET` | `audit` 작업의 버킷 이름 |
| `UPLOADS_BUCKET`, `MEDIA_BUCKET` | `media` 작업의 원본·표시용 파일 버킷 이름 |
| `EVIDENCE_BUCKET` | `media` 작업의 신고 증빙 버킷 이름. 비워 두면 증빙 삭제 작업을 처리하지 않는다 |

## 테스트와 의존성

Docker가 필요하다. 임시 PostgreSQL에 실제 마이그레이션을 적용하고, `plasurf_worker` 권한과 가짜 저장소로 테스트한다.

```sh
jobs/worker/tests/run.sh
```

의존성을 바꿀 때는 이 폴더에서 `requirements.in`을 고치고 `requirements.txt`를 다시 만든다.

```sh
uv pip compile requirements.in --generate-hashes --python-version 3.14 --universal --no-header -o requirements.txt
```
