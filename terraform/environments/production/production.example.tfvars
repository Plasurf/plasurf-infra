project_id = "REPLACE_WITH_GCP_PROJECT_ID"
region     = "asia-northeast3"

# 실제 배포 준비가 된 항목만 활성화한다.
enable_github_actions            = false
enable_web                       = false
enable_admin_web                 = false
enable_web_load_balancer         = false
enable_database                  = false
enable_media_processor           = false
enable_cloud_dns                 = false
enable_web_dns_record            = false
enable_migrate_job               = false
enable_api                       = false
enable_api_email                 = false
enable_api_load_balancer         = false
enable_api_dns_record            = false
enable_api_storage_signing       = false
enable_admin_api                 = false
enable_admin_email               = false
enable_admin_api_storage_signing = false
enable_admin_sgis                = false
enable_first_owner_job           = false
enable_admin_load_balancer       = false
enable_admin_dns_record          = false
enable_legal_bucket              = false
enable_consent_job               = false
enable_imports_bucket            = false
enable_place_import_job          = false
enable_audit_bucket              = false
enable_worker_audit_job          = false
enable_worker_media_job          = false
enable_worker_expire_job         = false
enable_worker_metrics_job        = false
enable_worker_purge_job          = false
enable_worker_sgis_job           = false
enable_worker_sgis_schedule      = false
# 상권정보 첫 적재분을 처리하는 동안에만 5
worker_sgis_interval_minutes = 15
enable_evidence_bucket       = false

# web_image             = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/web:TAG"
# admin_web_image       = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/admin-web:TAG"
# media_processor_image = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/api:TAG"
# migrate_image         = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/migrate:TAG"
# api_image             = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/api:TAG"
# admin_api_image       = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/admin-api:TAG"
# consent_image         = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/consent:TAG"
# worker_image          = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/worker:TAG"
# 상권정보 적재 이미지는 digest로 지정한다.
# place_import_image    = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/place-import@sha256:DIGEST"
# uploads_bucket_name   = "GLOBALLY_UNIQUE_UPLOADS_BUCKET"
# media_bucket_name     = "GLOBALLY_UNIQUE_MEDIA_BUCKET"
# legal_bucket_name     = "GLOBALLY_UNIQUE_LEGAL_BUCKET"
# imports_bucket_name   = "GLOBALLY_UNIQUE_IMPORTS_BUCKET"
# audit_bucket_name     = "GLOBALLY_UNIQUE_AUDIT_BUCKET"
# evidence_bucket_name  = "GLOBALLY_UNIQUE_EVIDENCE_BUCKET"

# 동의 문서 등록 Job을 실행할 운영자
# consent_job_operators = ["user:OPERATOR_EMAIL"]

# 상권정보를 올리고 적재 Job을 실행할 운영자
# place_import_operators = ["user:OPERATOR_EMAIL"]

enable_alerts       = false
enable_budget_alert = false

# 운영 알림을 받을 이메일. 접두사 없이 주소만 적는다.
# alert_emails = ["OPERATOR_EMAIL"]

# 도메인이 열린 웹부터 추가한다.
# uptime_check_targets = ["web", "admin"]

# 예산 알림에 쓰는 결제 계정과 프로젝트 번호
# billing_account_id = "XXXXXX-XXXXXX-XXXXXX"
# project_number     = "PROJECT_NUMBER"

# 감사 이벤트를 읽을 운영자
# audit_bucket_viewers = ["user:OPERATOR_EMAIL"]

# 최초 OWNER 발급 Job을 실행할 운영자
# first_owner_job_operators = ["user:OPERATOR_EMAIL"]

# 소셜 로그인 클라이언트 ID. 비밀값은 Secret Manager에 등록한다.
# oauth_google_client_id = "GOOGLE_CLIENT_ID"
# oauth_kakao_client_id  = "KAKAO_CLIENT_ID"
# oauth_naver_client_id  = "NAVER_CLIENT_ID"

# Terraform이 만드는 비밀값을 새로 만들 때 올리는 번호. 서비스는 아래 secret_versions를 바꿔야 새 값을 쓴다.
# secret_generations = { "db-password-member" = 2 }

# 비밀값을 교체했을 때 사용할 버전 번호. 비밀값 자체를 넣지 않는다.
# secret_versions = { "db-password-member" = "2" }

# 예시일 뿐이다. 기존 DNS 제공업체에서 확인한 실제 값만 입력한다.
# dns_existing_records = {
#   mail = {
#     name    = "plasurf.com."
#     type    = "MX"
#     ttl     = 300
#     rrdatas = ["10 mail.example.com."]
#   }
# }
