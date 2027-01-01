# 동의 문서 등록 CLI

`legal` 버킷에 올린 동의 문서를 확인하고 `consent_document_versions`에 등록한다. 절차는 [동의 문서 등록](../../../plasurf-docs/infrastructure/operations.md#동의-문서-등록)을 따른다. 운영에서는 Cloud Run Job으로 실행한다. [실행 방법](../../terraform/environments/production/README.md#동의-문서-등록)

## 사용법

원문을 `gs://LEGAL_BUCKET/{code}/{version}.md`에 올린 뒤 `preview`로 확인하고 `apply`로 등록한다.

```sh
python consent.py preview --code privacy --version 2027-01-01 \
  --title "개인정보 수집 및 이용" --effective-at 2027-01-01T00:00:00+09:00

python consent.py apply --code privacy --version 2027-01-01 \
  --title "개인정보 수집 및 이용" --effective-at 2027-01-01T00:00:00+09:00 \
  --sha256 PREVIEW에서_확인한_값
```

| 입력 | 기준 |
|---|---|
| `--code` | `termsOfService`, `privacy`, `locationInformation` 중 하나 |
| `--version` | 한국 시간 기준 시행일 `YYYY-MM-DD` |
| `--title` | 가입이나 현재 위치 동의 화면에 표시할 제목 |
| `--effective-at` | 시간대를 포함한 적용 시각. 한국 날짜가 버전과 같고, 등록하는 시각보다 빠르지 않아야 한다 |
| `--sha256` | `apply`에만 필요하다. 확인한 뒤 파일이 바뀌었으면 중단한다 |

파일이 없거나, 비어 있거나, 1 MiB를 넘거나, UTF-8이 아니면 중단한다. 같은 코드에 버전이나 적용 시각이 같은 행이 있어도 중단한다. `preview`는 DB를 바꾸지 않는다. 게시 시각은 `apply`를 실행한 시각이다.

성공하면 종료 코드 0, 중단하면 1, 인자가 잘못되면 2다. **등록한 행은 이 CLI로 고치거나 지울 수 없으므로** 제목과 적용 시각을 `preview`에서 확인한다.

## 환경 변수

| 이름 | 값 |
|---|---|
| `LEGAL_BUCKET` | 원문 버킷 이름 |
| `DB_URL` | `postgresql://HOST:5432/plasurf?sslmode=require` |
| `DB_USERNAME`, `DB_PASSWORD` | `plasurf_consent` 계정. 비밀번호는 Secret Manager에 둔다 |

버킷은 실행 환경의 서비스 계정으로 읽는다. 로컬에서 가짜 저장소를 쓸 때는 `STORAGE_EMULATOR_HOST`를 지정한다.

## 테스트와 의존성

이 폴더에서 실행한다. 테스트는 DB와 저장소 없이 입력과 파일 검사만 확인한다.

```sh
docker build -t plasurf-consent .
docker run --rm -v "$PWD/test_consent.py:/app/test_consent.py:ro" --entrypoint python plasurf-consent -m unittest -v
```

의존성을 바꿀 때는 `requirements.in`을 고치고 `requirements.txt`를 다시 만든다.

```sh
uv pip compile requirements.in --generate-hashes --python-version 3.14 --universal --no-header -o requirements.txt
```
