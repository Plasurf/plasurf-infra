# 가짜 provider로 실행하므로 GCP 계정이 필요 없고 실제 리소스를 만들지 않는다.
mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      member = "serviceAccount:x@test-project.iam.gserviceaccount.com"
      email  = "x@test-project.iam.gserviceaccount.com"
      name   = "projects/test-project/serviceAccounts/x@test-project.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_iam_workload_identity_pool" {
    defaults = { name = "projects/1/locations/global/workloadIdentityPools/github" }
  }
  mock_resource "google_compute_network" {
    defaults = { id = "projects/test-project/global/networks/plasurf-vpc" }
  }
  mock_resource "google_sql_database_instance" {
    defaults = { private_ip_address = "10.0.0.3" }
  }
}
mock_provider "google-beta" {}
mock_provider "google" {
  alias = "billing"
}

variables {
  project_id      = "test-project"
  web_image       = "web:1"
  api_image       = "api:1"
  migrate_image   = "migrate:1"
  admin_web_image = "admin-web:1"
  admin_api_image = "admin-api:1"
}

run "defaults_off" {
  command = plan
  assert {
    condition     = length(google_secret_manager_secret.app) == 0 && length(google_secret_manager_secret_version.generated) == 0 && length(google_cloud_run_v2_service.api) == 0 && length(google_cloud_run_v2_job.migrate) == 0 && length(google_cloud_run_v2_job.consent) == 0 && length(google_cloud_run_v2_job.first_owner) == 0 && length(google_iam_workload_identity_pool.github) == 0 && length(google_service_account.image_push) == 0 && length(google_storage_bucket.audit) == 0 && length(google_storage_bucket.evidence) == 0 && length(google_storage_bucket.imports) == 0 && length(google_cloud_run_v2_job.place_import) == 0 && length(google_project_iam_custom_role.blob_signer) == 0 && length(google_cloud_run_v2_job.worker) == 0 && length(google_cloud_scheduler_job.worker) == 0 && length(google_logging_project_exclusion.api_coordinates) == 0
    error_message = "기본값에서 생성됨"
  }
  assert {
    condition     = length(google_project_iam_member.metrics_writer) == 0
    error_message = "앱 없이 지표 쓰기 권한 생성"
  }
  assert {
    condition     = length(setintersection(keys(google_project_service.api), ["monitoring.googleapis.com", "telemetry.googleapis.com"])) == 2
    error_message = "앱 지표를 받을 API가 빠짐"
  }
}

run "alerts_off" {
  command = plan
  assert {
    condition     = length(google_monitoring_alert_policy.metric) + length(google_monitoring_alert_policy.backup) + length(google_monitoring_alert_policy.uptime) + length(google_monitoring_uptime_check_config.web) + length(google_monitoring_notification_channel.email) + length(google_billing_budget.monthly) == 0 && !contains(keys(google_project_service.api), "billingbudgets.googleapis.com")
    error_message = "꺼진 상태에서 알림이나 예산 생성"
  }
}

run "alerts_without_workers" {
  command = plan
  variables {
    enable_alerts = true
    alert_emails  = ["a@example.com", "b@example.com"]
  }
  assert {
    condition     = join(",", keys(google_monitoring_alert_policy.metric)) == "account_purge_retry,audit_delay,database_connections,database_cpu,database_disk,database_memory,job_failed,login_blocks_admin,login_blocks_member,mail_failures,mail_quota,media_deletion_retry,media_failures,media_stuck,oauth_interruptions,server_errors,slow_responses"
    error_message = "알림 목록"
  }
  assert {
    condition     = length(google_monitoring_notification_channel.email) == 2 && length(google_monitoring_uptime_check_config.web) == 0 && length(google_billing_budget.monthly) == 0
    error_message = "수신처, 또는 함께 켜진 업타임 체크나 예산"
  }
  assert {
    condition     = alltrue([for policy in google_monitoring_alert_policy.metric : policy.conditions[0].condition_prometheus_query_language[0].disable_metric_validation])
    error_message = "지표가 들어오기 전에 만들 수 없는 알림"
  }
  # 초기 기준값
  assert {
    condition = { for key, policy in google_monitoring_alert_policy.metric : key => "${regex("[<>=]+ [0-9.]+$", policy.conditions[0].condition_prometheus_query_language[0].query)} ${policy.conditions[0].condition_prometheus_query_language[0].duration}" } == {
      account_purge_retry  = ">= 1 10800s"
      audit_delay          = "> 3600 0s"
      database_connections = "> 40 300s"
      database_cpu         = "> 0.8 900s"
      database_disk        = "> 0.9 300s"
      database_memory      = "> 0.9 900s"
      job_failed           = "> 0 0s"
      login_blocks_admin   = ">= 3 0s"
      login_blocks_member  = ">= 20 0s"
      mail_failures        = ">= 3 0s"
      mail_quota           = ">= 1 0s"
      media_deletion_retry = ">= 10 7200s"
      media_failures       = ">= 10 0s"
      media_stuck          = ">= 20 3600s"
      oauth_interruptions  = ">= 3 0s"
      server_errors        = ">= 0.05 0s"
      slow_responses       = ">= 20 600s"
    }
    error_message = "알림 기준값"
  }
  assert {
    condition     = strcontains(google_monitoring_alert_policy.backup[0].conditions[0].condition_matched_log[0].filter, "windowStatus=(\"STATUS_FAILED\" OR \"STATUS_SKIPPED\")") && strcontains(google_monitoring_alert_policy.backup[0].conditions[0].condition_matched_log[0].filter, "projects/test-project/logs/")
    error_message = "백업 실패 로그 조건"
  }
}

run "alerts_for_scheduled_workers" {
  command = plan
  variables {
    enable_alerts               = true
    alert_emails                = ["a@example.com"]
    enable_database             = true
    enable_media_processor      = true
    media_bucket_name           = "media-x"
    uploads_bucket_name         = "uploads-x"
    media_processor_image       = "api:1"
    enable_audit_bucket         = true
    audit_bucket_name           = "audit-x"
    worker_image                = "worker:1"
    enable_worker_audit_job     = true
    enable_worker_media_job     = true
    enable_worker_expire_job    = true
    enable_worker_metrics_job   = true
    enable_worker_purge_job     = true
    enable_worker_sgis_job      = true
    enable_worker_sgis_schedule = true
  }
  assert {
    condition     = { for key, policy in google_monitoring_alert_policy.metric : key => join(" ", regex("job_name=\"([a-z-]+)\"}\\[([0-9a-z]+)\\]", policy.conditions[0].condition_prometheus_query_language[0].query)) if startswith(key, "job_missing_") } == { for task, window in { audit = "1h", expire = "25h", media = "2h", metrics = "1h", purge = "3h", sgis = "1h" } : "job_missing_${task}" => "plasurf-worker-${task} ${window}" }
    error_message = "미실행 알림의 작업 또는 시간"
  }
}

run "no_missing_alert_without_schedule" {
  command = plan
  variables {
    enable_alerts          = true
    alert_emails           = ["a@example.com"]
    enable_database        = true
    worker_image           = "worker:1"
    enable_worker_sgis_job = true
  }
  assert {
    condition     = !contains(keys(google_monitoring_alert_policy.metric), "job_missing_sgis")
    error_message = "일정이 없는 작업에 미실행 알림 생성"
  }
}

run "reject_alerts_without_email" {
  command = plan
  variables { enable_alerts = true }
  expect_failures = [var.enable_alerts]
}

run "reject_prefixed_alert_email" {
  command = plan
  variables { alert_emails = ["user:a@example.com"] }
  expect_failures = [var.alert_emails]
}

run "reject_uptime_without_load_balancer" {
  command = plan
  variables {
    enable_alerts        = true
    alert_emails         = ["a@example.com"]
    uptime_check_targets = ["web"]
  }
  expect_failures = [var.uptime_check_targets]
}

run "reject_admin_uptime_without_load_balancer" {
  command = plan
  variables {
    enable_alerts            = true
    alert_emails             = ["a@example.com"]
    enable_web               = true
    enable_web_load_balancer = true
    uptime_check_targets     = ["admin"]
  }
  expect_failures = [var.uptime_check_targets]
}

run "reject_uptime_without_alerts" {
  command = plan
  variables {
    enable_web               = true
    enable_web_load_balancer = true
    uptime_check_targets     = ["web"]
  }
  expect_failures = [var.uptime_check_targets]
}

run "reject_budget_without_account" {
  command = plan
  variables {
    enable_alerts       = true
    alert_emails        = ["a@example.com"]
    enable_budget_alert = true
    project_number      = "123"
  }
  expect_failures = [var.enable_budget_alert]
}

run "github_image_push" {
  variables { enable_github_actions = true }
  assert {
    condition = toset([for m in google_service_account_iam_member.image_push_github : m.member]) == toset([
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-infra/.github/workflows/ci.yml@refs/heads/main",
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-api/.github/workflows/image.yml@refs/heads/main",
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-api/.github/workflows/image.yml@refs/heads/dev",
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-admin-api/.github/workflows/image.yml@refs/heads/main",
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-web/.github/workflows/image.yml@refs/heads/main",
      "principalSet://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/attribute.workflow_ref/Plasurf/plasurf-admin-web/.github/workflows/image.yml@refs/heads/main",
    ])
    error_message = "정해진 워크플로와 브랜치가 아닌 곳 허용"
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.github[0].attribute_condition == "assertion.repository_owner_id == '277665445'"
    error_message = "다른 조직의 저장소 허용"
  }
  assert {
    condition     = google_artifact_registry_repository_iam_member.image_push[0].role == "roles/artifactregistry.writer" && google_artifact_registry_repository_iam_member.image_push[0].repository == google_artifact_registry_repository.images.name
    error_message = "이미지 업로드 권한 범위"
  }
  assert {
    condition     = output.github_actions.GCP_IMAGE_REPOSITORY == "asia-northeast3-docker.pkg.dev/test-project/plasurf-images"
    error_message = "이미지 저장소 주소"
  }
}

run "database_only" {
  command = plan
  variables { enable_database = true }
  assert {
    condition     = length(google_secret_manager_secret.app) > 0 && length(google_secret_manager_secret_iam_member.reader) == 0
    error_message = "비밀값 항목 또는 권한"
  }
}

run "migrate_only" {
  command = plan
  variables {
    enable_database    = true
    enable_migrate_job = true
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-migrate migrate"
    error_message = "migrate 권한 범위"
  }
}

run "api_without_oauth" {
  command = plan
  variables {
    enable_database = true
    enable_api      = true
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-member api,member-access-token-signing-key api,member-email-code-hmac-key api,member-login-throttle-hmac-key api,member-oauth-google-secret api,member-oauth-kakao-secret api,member-oauth-naver-secret api,member-password-reset-hmac-key api,member-resend-api-key api,member-storage-hmac-access-id api,member-storage-hmac-secret api"
    error_message = "api 권한 범위"
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e if length(e.value_source) > 0]) == 5
    error_message = "소셜 비밀이나 메일 키가 연결됨"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "PLASURF_OAUTH_NAVER_") || e.name == "PLASURF_MAIL_SENDER" } == { PLASURF_OAUTH_NAVER_CLIENT_ID = "" }
    error_message = "꺼진 네이버 로그인 또는 메일 설정"
  }
  assert {
    condition = { for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "PLASURF_METRICS_") } == {
      PLASURF_METRICS_ENABLED    = "true"
      PLASURF_METRICS_PROJECT_ID = "test-project"
      PLASURF_METRICS_LOCATION   = "asia-northeast3"
    }
    error_message = "회원 API의 지표 설정"
  }
  assert {
    condition     = keys(google_project_iam_member.metrics_writer) == ["api"]
    error_message = "꺼진 이미지 처리기에 지표 쓰기 권한 생성"
  }
  # 필터의 정규식을 꺼내 실제 요청 주소에 대 본다.
  assert {
    condition = [for query in ["places/map?south=37.5&west=126.9&north=37.6&east=127", "places/map?limit=20&centerLatitude=37.5", "places/map?centerLongitude=126.9", "discovery/map-highlights?south=37.5", "places?q=south", "places?northern=1", "places/southeast"] :
      can(regex(regex("requestUrl=~\"(.+)\"", google_logging_project_exclusion.api_coordinates[0].filter)[0], "https://api.plasurf.com/api/v1/${query}"))
    ] == [true, true, true, true, false, false, false]
    error_message = "좌표 요청 로그의 제외 범위"
  }
  assert {
    condition     = !google_cloud_run_v2_service.api[0].invoker_iam_disabled
    error_message = "공개 호출 허용"
  }
}

run "web_lb_without_api" {
  command = plan
  variables {
    enable_web               = true
    enable_web_load_balancer = true
  }
  assert {
    condition     = length(google_compute_url_map.web[0].host_rule) == 0 && length(google_compute_url_map.web[0].default_url_redirect) == 0
    error_message = "api 경로나 이동이 생김"
  }
}

run "reject_api_without_db" {
  command = plan
  variables { enable_api = true }
  expect_failures = [var.enable_api]
}

run "reject_api_lb_without_web_lb" {
  command = plan
  variables {
    enable_database          = true
    enable_api               = true
    enable_api_load_balancer = true
  }
  expect_failures = [var.enable_api_load_balancer]
}

run "reject_unknown_secret" {
  command = plan
  variables { secret_versions = { nope = "1" } }
  expect_failures = [var.secret_versions]
}

run "admin_api_only" {
  command = plan
  variables {
    enable_database  = true
    enable_admin_api = true
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "admin-login-throttle-hmac-key admin_api,admin-password-reset-hmac-key admin_api,admin-resend-api-key admin_api,admin-sgis-consumer-key admin_api,admin-sgis-consumer-secret admin_api,admin-storage-hmac-access-id admin_api,admin-storage-hmac-secret admin_api,db-password-admin admin_api"
    error_message = "관리자 비밀값 권한 범위"
  }
  assert {
    condition = { for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.name => e.value if strcontains(e.name, "METRICS_") } == {
      ADMIN_METRICS_ENABLED    = "true"
      ADMIN_METRICS_PROJECT_ID = "test-project"
      ADMIN_METRICS_LOCATION   = "asia-northeast3"
    }
    error_message = "관리자 API의 지표 전송 설정"
  }
  assert {
    condition     = keys(google_project_iam_member.metrics_writer) == ["admin_api"]
    error_message = "관리자 API의 지표 쓰기 권한"
  }
  assert {
    condition     = !google_cloud_run_v2_service.admin_api[0].invoker_iam_disabled && google_cloud_run_v2_service.admin_api[0].ingress == "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
    error_message = "관리자 API 공개"
  }
}

run "admin_web_stays_private" {
  command = plan
  variables {
    enable_admin_web         = true
    enable_web               = true
    enable_web_load_balancer = true
  }
  assert {
    condition     = !google_cloud_run_v2_service.web["admin"].invoker_iam_disabled && length(google_compute_url_map.web[0].host_rule) == 0 && length(google_logging_project_exclusion.admin_link_token) == 1
    error_message = "관리자 웹 공개"
  }
}

run "reject_admin_lb_without_admin_web" {
  command = plan
  variables {
    enable_database            = true
    enable_admin_api           = true
    enable_web                 = true
    enable_web_load_balancer   = true
    enable_admin_load_balancer = true
  }
  expect_failures = [var.enable_admin_load_balancer]
}

run "admin_domain_only" {
  command = apply
  # DNS 영역은 지울 수 없게 막아 두어, 다음 테스트와 상태를 나눈다.
  state_key = "admin_domain_only"
  variables {
    enable_database            = true
    enable_admin_api           = true
    enable_admin_web           = true
    enable_web                 = true
    enable_admin_load_balancer = true
    enable_cloud_dns           = true
    enable_admin_dns_record    = true
  }
  assert {
    condition     = !google_cloud_run_v2_service.web["web"].invoker_iam_disabled && length(google_compute_backend_service.web) == 0 && length(google_compute_region_network_endpoint_group.web) == 0 && length(google_compute_managed_ssl_certificate.web) == 0 && length(google_dns_record_set.web) == 0
    error_message = "회원 웹이 함께 열림"
  }
  assert {
    condition     = google_cloud_run_v2_service.web["admin"].invoker_iam_disabled && google_cloud_run_v2_service.admin_api[0].invoker_iam_disabled
    error_message = "관리자 서비스가 호출을 막음"
  }
  assert {
    condition     = google_compute_url_map.web[0].default_service == null && one(google_compute_url_map.web[0].default_url_redirect).host_redirect == "admin.plasurf.com" && one(google_compute_url_map.web[0].default_url_redirect).redirect_response_code == "FOUND" && one(google_compute_url_map.web[0].default_url_redirect).strip_query
    error_message = "다른 도메인의 요청 처리"
  }
  assert {
    condition     = one(google_compute_url_map.web[0].host_rule).hosts == toset(["admin.plasurf.com"]) && one(google_compute_url_map.web[0].path_matcher).default_service == google_compute_backend_service.admin["web"].id && one(one(google_compute_url_map.web[0].path_matcher).path_rule).service == google_compute_backend_service.admin["api"].id
    error_message = "관리자 경로"
  }
  assert {
    condition     = google_compute_target_https_proxy.web[0].ssl_certificates == tolist([google_compute_managed_ssl_certificate.admin[0].id]) && length(google_compute_global_forwarding_rule.https) == 1 && length(google_compute_global_forwarding_rule.http) == 1
    error_message = "인증서와 진입점"
  }
  assert {
    condition     = google_dns_record_set.admin[0].rrdatas == tolist([google_compute_global_address.web[0].address])
    error_message = "관리자 DNS 주소"
  }
}

run "no_load_balancer_by_default" {
  command = plan
  variables {
    enable_database  = true
    enable_admin_api = true
    enable_admin_web = true
    enable_web       = true
  }
  assert {
    condition     = length(google_compute_global_address.web) + length(google_compute_url_map.web) + length(google_compute_url_map.http_redirect) + length(google_compute_global_forwarding_rule.https) + length(google_compute_global_forwarding_rule.http) == 0
    error_message = "끈 로드밸런서가 생김"
  }
}

run "reject_same_admin_domain" {
  command = plan
  variables { admin_domain = "api.plasurf.com" }
  expect_failures = [var.admin_domain]
}

run "reject_duplicate_admin_record" {
  command = plan
  variables {
    enable_database            = true
    enable_admin_api           = true
    enable_admin_web           = true
    enable_web                 = true
    enable_web_load_balancer   = true
    enable_admin_load_balancer = true
    enable_cloud_dns           = true
    enable_admin_dns_record    = true
    dns_existing_records       = { a = { name = "admin.plasurf.com.", type = "CNAME", ttl = 300, rrdatas = ["x."] } }
  }
  expect_failures = [var.dns_existing_records]
}

run "legal_bucket_only" {
  command = plan
  variables {
    enable_legal_bucket = true
    legal_bucket_name   = "legal-x"
  }
  assert {
    condition     = google_storage_bucket.legal[0].soft_delete_policy[0].retention_duration_seconds == 604800 && google_storage_bucket.legal[0].public_access_prevention == "enforced" && length(google_storage_bucket_iam_member.api_read_legal) == 0
    error_message = "버킷 설정"
  }
}

run "api_without_legal" {
  command = plan
  variables {
    enable_database = true
    enable_api      = true
  }
  assert {
    condition     = length(google_storage_bucket.legal) == 0 && !contains([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name], "PLASURF_STORAGE_LEGAL_BUCKET")
    error_message = "버킷 없이 연결됨"
  }
}

run "reject_legal_without_name" {
  command = plan
  variables { enable_legal_bucket = true }
  expect_failures = [var.legal_bucket_name]
}

run "reject_shared_legal_name" {
  command = plan
  variables {
    enable_legal_bucket = true
    legal_bucket_name   = "same"
    media_bucket_name   = "same"
  }
  expect_failures = [var.legal_bucket_name]
}

run "imports_bucket_only" {
  command = plan
  variables {
    enable_imports_bucket  = true
    imports_bucket_name    = "imports-x"
    place_import_operators = ["user:op@example.com"]
  }
  assert {
    condition     = google_storage_bucket.imports[0].soft_delete_policy[0].retention_duration_seconds == 604800 && google_storage_bucket.imports[0].public_access_prevention == "enforced" && google_storage_bucket.imports[0].uniform_bucket_level_access && length(google_storage_bucket.imports[0].lifecycle_rule) == 0
    error_message = "버킷 공개 차단 또는 보관 설정"
  }
  assert {
    condition     = join(",", keys(google_storage_bucket_iam_member.imports_operator)) == "user:op@example.com roles/storage.objectCreator,user:op@example.com roles/storage.objectViewer" && length(google_cloud_run_v2_job.place_import) == 0 && length(google_cloud_run_v2_job_iam_member.place_import_operator) == 0
    error_message = "운영자 권한"
  }
}

run "place_import_job" {
  command = plan
  variables {
    enable_database         = true
    enable_imports_bucket   = true
    imports_bucket_name     = "imports-x"
    enable_place_import_job = true
    place_import_image      = "r/place-import@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    place_import_operators  = ["user:op@example.com"]
  }
  assert {
    condition     = { for e in google_cloud_run_v2_job.place_import[0].template[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" : e.value if e.name != "DB_URL" } == { DB_PASSWORD = "plasurf-db-password-import:1", DB_USERNAME = "plasurf_import", IMAGE_DIGEST = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", IMPORTS_BUCKET = "imports-x", TARGET_ENVIRONMENT = "production" }
    error_message = "적재 Job 환경 변수"
  }
  assert {
    condition     = google_cloud_run_v2_job.place_import[0].template[0].template[0].max_retries == 0 && join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-import place_import" && join(",", keys(google_cloud_run_v2_job_iam_member.place_import_operator)) == "user:op@example.com roles/run.jobsExecutorWithOverrides,user:op@example.com roles/run.viewer"
    error_message = "재시도, 비밀값 또는 실행 권한"
  }
  # 이 배포본의 폴더만 읽고, 결과 폴더에만 새로 만든다.
  assert {
    condition     = google_storage_bucket_iam_member.place_import_read[0].role == "roles/storage.objectViewer" && google_storage_bucket_iam_member.place_import_read[0].condition[0].expression == "resource.name.startsWith(\"projects/_/buckets/imports-x/objects/semas/20260930/\")" && google_storage_bucket_iam_member.place_import_create_runs[0].role == "roles/storage.objectCreator" && google_storage_bucket_iam_member.place_import_create_runs[0].condition[0].expression == "resource.name.startsWith(\"projects/_/buckets/imports-x/objects/semas/20260930/runs/\")"
    error_message = "버킷 경로별 권한"
  }
}

run "reject_place_import_image_tag" {
  command = plan
  variables {
    enable_database         = true
    enable_imports_bucket   = true
    imports_bucket_name     = "imports-x"
    enable_place_import_job = true
    place_import_image      = "r/place-import:1"
  }
  expect_failures = [var.place_import_image]
}

run "reject_place_import_without_bucket" {
  command = plan
  variables {
    enable_database         = true
    enable_place_import_job = true
    place_import_image      = "r/place-import@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  expect_failures = [var.enable_place_import_job]
}

run "reject_place_import_without_db" {
  command = plan
  variables {
    enable_imports_bucket   = true
    imports_bucket_name     = "imports-x"
    enable_place_import_job = true
    place_import_image      = "r/place-import@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  expect_failures = [var.enable_place_import_job]
}

run "reject_shared_imports_bucket" {
  command = plan
  variables {
    enable_legal_bucket   = true
    legal_bucket_name     = "same"
    enable_imports_bucket = true
    imports_bucket_name   = "same"
  }
  expect_failures = [var.imports_bucket_name]
}

run "reject_public_import_operator" {
  command = plan
  variables {
    place_import_operators = ["allUsers"]
  }
  expect_failures = [var.place_import_operators]
}

run "consent_job" {
  command = plan
  variables {
    enable_database     = true
    enable_legal_bucket = true
    legal_bucket_name   = "legal-x"
    enable_consent_job  = true
    consent_image       = "consent:1"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-consent consent" && length(google_cloud_run_v2_job_iam_member.consent_operator) == 0 && length(google_storage_bucket_iam_member.api_read_legal) == 0
    error_message = "권한 범위"
  }
}

run "reject_consent_without_bucket" {
  command = plan
  variables {
    enable_database    = true
    enable_consent_job = true
    consent_image      = "c:1"
  }
  expect_failures = [var.enable_consent_job]
}

run "reject_consent_without_db" {
  command = plan
  variables {
    enable_legal_bucket = true
    legal_bucket_name   = "l"
    enable_consent_job  = true
    consent_image       = "c:1"
  }
  expect_failures = [var.enable_consent_job]
}

run "reject_consent_without_image" {
  command = plan
  variables {
    enable_database     = true
    enable_legal_bucket = true
    legal_bucket_name   = "legal-x"
    enable_consent_job  = true
  }
  expect_failures = [var.consent_image]
}

run "database_backup" {
  command = plan
  variables { enable_database = true }
  assert {
    condition     = google_sql_database_instance.postgres[0].settings[0].backup_configuration[0].location == "asia-northeast3"
    error_message = "DB 백업이 서울 밖에 저장됨"
  }
  assert {
    condition     = google_sql_database_instance.postgres[0].settings[0].backup_configuration[0].enabled && google_sql_database_instance.postgres[0].settings[0].backup_configuration[0].point_in_time_recovery_enabled
    error_message = "자동 백업과 시점 복구"
  }
}

run "worker_audit_job" {
  command = plan
  variables {
    enable_database         = true
    enable_audit_bucket     = true
    audit_bucket_name       = "audit-x"
    audit_bucket_viewers    = ["group:ops@example.com"]
    enable_worker_audit_job = true
    worker_image            = "worker:1"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-worker worker_audit"
    error_message = "비밀값 권한 범위"
  }
  assert {
    condition     = google_storage_bucket_iam_member.worker_create_audit[0].bucket == "audit-x" && google_storage_bucket_iam_member.worker_create_audit[0].role == "roles/storage.objectCreator" && join(",", [for m in google_storage_bucket_iam_member.audit_viewer : "${m.bucket}/${m.member}/${m.role}"]) == "audit-x/group:ops@example.com/roles/storage.objectViewer"
    error_message = "버킷 권한 범위"
  }
  assert {
    condition     = google_storage_bucket.audit[0].retention_policy[0].retention_period == "31622400" && !coalesce(google_storage_bucket.audit[0].retention_policy[0].is_locked, false) && one(one(google_storage_bucket.audit[0].lifecycle_rule).condition).age == 366 && google_storage_bucket.audit[0].soft_delete_policy[0].retention_duration_seconds == 0 && google_storage_bucket.audit[0].public_access_prevention == "enforced"
    error_message = "보관 기간 또는 공개 설정"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.worker["audit"].template[0].template[0].containers[0].args) == "audit" && google_cloud_run_v2_job.worker["audit"].template[0].template[0].timeout == "240s" && google_cloud_run_v2_job.worker["audit"].template[0].template[0].max_retries == 0
    error_message = "작업 종류, 제한 시간 또는 재시도"
  }
  assert {
    condition     = google_cloud_scheduler_job.worker["audit"].schedule == "*/15 * * * *" && google_cloud_scheduler_job.worker["audit"].http_target[0].uri == "https://run.googleapis.com/v2/projects/test-project/locations/asia-northeast3/jobs/plasurf-worker-audit:run"
    error_message = "실행 일정"
  }
  assert {
    condition     = google_cloud_run_v2_job_iam_member.scheduler_worker["audit"].role == "roles/run.invoker" && google_cloud_run_v2_job_iam_member.scheduler_worker["audit"].name == "plasurf-worker-audit"
    error_message = "일정 계정의 권한"
  }
}

run "worker_media_job" {
  command = plan
  variables {
    enable_database         = true
    enable_media_processor  = true
    media_processor_image   = "media:1"
    uploads_bucket_name     = "uploads-x"
    media_bucket_name       = "media-x"
    enable_worker_media_job = true
    worker_image            = "worker:1"
  }
  assert {
    condition     = join(",", keys(google_cloud_run_v2_job.worker)) == "media" && join(",", keys(google_cloud_scheduler_job.worker)) == "media" && join(",", keys(google_service_account.worker)) == "media"
    error_message = "켜지 않은 작업 생성"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-media media,db-password-worker worker_media"
    error_message = "비밀값 권한 범위"
  }
  assert {
    condition     = join(",", [for m in google_storage_bucket_iam_member.worker_delete_media : m.bucket]) == "media-x,uploads-x" && toset(google_project_iam_custom_role.object_deleter[0].permissions) == toset(["storage.objects.delete", "storage.objects.list"]) && length(google_storage_bucket_iam_member.worker_create_audit) == 0
    error_message = "버킷 권한 범위"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.worker["media"].template[0].template[0].containers[0].args) == "media" && google_cloud_run_v2_job.worker["media"].template[0].template[0].timeout == "240s" && google_cloud_run_v2_job.worker["media"].template[0].template[0].max_retries == 0
    error_message = "작업 종류, 제한 시간 또는 재시도"
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_job.worker["media"].template[0].template[0].containers[0].env : e.name => e.value if endswith(e.name, "_BUCKET") }) == jsonencode({ MEDIA_BUCKET = "media-x", UPLOADS_BUCKET = "uploads-x" })
    error_message = "버킷 환경 변수"
  }
  assert {
    condition     = google_cloud_scheduler_job.worker["media"].schedule == "*/30 * * * *" && google_cloud_scheduler_job.worker["media"].http_target[0].uri == "https://run.googleapis.com/v2/projects/test-project/locations/asia-northeast3/jobs/plasurf-worker-media:run" && google_cloud_run_v2_job_iam_member.scheduler_worker["media"].name == "plasurf-worker-media"
    error_message = "실행 일정"
  }
}

run "both_workers" {
  command = plan
  variables {
    enable_database         = true
    enable_media_processor  = true
    media_processor_image   = "media:1"
    uploads_bucket_name     = "uploads-x"
    media_bucket_name       = "media-x"
    enable_audit_bucket     = true
    audit_bucket_name       = "audit-x"
    enable_worker_audit_job = true
    enable_worker_media_job = true
    worker_image            = "worker:1"
  }
  assert {
    condition     = jsonencode({ for task, account in google_service_account.worker : task => account.account_id }) == jsonencode({ audit = "plasurf-worker-audit", media = "plasurf-worker-media" }) && length(google_service_account.scheduler) == 1 && length(google_cloud_run_v2_job_iam_member.scheduler_worker) == 2
    error_message = "작업별 계정 또는 일정 권한"
  }
}

run "reject_worker_media_without_buckets" {
  command = plan
  variables {
    enable_database         = true
    enable_worker_media_job = true
    worker_image            = "w:1"
  }
  expect_failures = [var.enable_worker_media_job]
}

run "reject_worker_media_without_image" {
  command = plan
  variables {
    enable_database         = true
    enable_media_processor  = true
    media_processor_image   = "media:1"
    uploads_bucket_name     = "uploads-x"
    media_bucket_name       = "media-x"
    enable_worker_media_job = true
  }
  expect_failures = [var.worker_image]
}

run "evidence_bucket" {
  command = plan
  # 권한이 어느 계정에 붙는지 구분한다.
  override_resource {
    target          = google_service_account.evidence_signer[0]
    override_during = plan
    values          = { email = "signer-account@test-project.iam.gserviceaccount.com", member = "serviceAccount:signer-account@test-project.iam.gserviceaccount.com", name = "projects/test-project/serviceAccounts/signer-account@test-project.iam.gserviceaccount.com" }
  }
  override_resource {
    target          = google_service_account.admin_api[0]
    override_during = plan
    values          = { email = "admin-account@test-project.iam.gserviceaccount.com", member = "serviceAccount:admin-account@test-project.iam.gserviceaccount.com", name = "projects/test-project/serviceAccounts/admin-account@test-project.iam.gserviceaccount.com" }
  }
  override_resource {
    target          = google_service_account.api[0]
    override_during = plan
    values          = { email = "api-account@test-project.iam.gserviceaccount.com", member = "serviceAccount:api-account@test-project.iam.gserviceaccount.com", name = "projects/test-project/serviceAccounts/api-account@test-project.iam.gserviceaccount.com" }
  }
  override_resource {
    target          = google_service_account.worker["media"]
    override_during = plan
    values          = { email = "worker-account@test-project.iam.gserviceaccount.com", member = "serviceAccount:worker-account@test-project.iam.gserviceaccount.com", name = "projects/test-project/serviceAccounts/worker-account@test-project.iam.gserviceaccount.com" }
  }
  override_resource {
    target          = google_service_account.worker["expire"]
    override_during = plan
    values          = { email = "expire-account@test-project.iam.gserviceaccount.com", member = "serviceAccount:expire-account@test-project.iam.gserviceaccount.com", name = "projects/test-project/serviceAccounts/expire-account@test-project.iam.gserviceaccount.com" }
  }
  variables {
    enable_database          = true
    enable_media_processor   = true
    media_processor_image    = "media:1"
    uploads_bucket_name      = "uploads-x"
    media_bucket_name        = "media-x"
    enable_worker_media_job  = true
    enable_worker_expire_job = true
    worker_image             = "worker:1"
    enable_api               = true
    enable_admin_api         = true
    enable_evidence_bucket   = true
    evidence_bucket_name     = "evidence-x"
  }
  assert {
    condition     = google_storage_bucket.evidence[0].public_access_prevention == "enforced" && google_storage_bucket.evidence[0].uniform_bucket_level_access && google_storage_bucket.evidence[0].soft_delete_policy[0].retention_duration_seconds == 0 && google_storage_bucket.evidence[0].location == google_storage_bucket.media[0].location && google_storage_bucket.evidence[0].storage_class == google_storage_bucket.media[0].storage_class
    error_message = "버킷 설정"
  }
  assert {
    condition     = google_storage_bucket_iam_member.worker_list_evidence[0].bucket == "evidence-x" && toset(google_project_iam_custom_role.object_lister[0].permissions) == toset(["storage.objects.list"]) && google_storage_bucket_iam_member.worker_list_evidence[0].member == "serviceAccount:expire-account@test-project.iam.gserviceaccount.com" && one([for e in google_cloud_run_v2_job.worker["expire"].template[0].template[0].containers[0].env : e.value if e.name == "EVIDENCE_BUCKET"]) == "evidence-x"
    error_message = "만료 정리 연결"
  }
  assert {
    condition     = "${google_storage_bucket_iam_member.api_read_media[0].member} ${google_storage_bucket_iam_member.api_read_media[0].bucket} ${google_storage_bucket_iam_member.api_read_media[0].role}" == "serviceAccount:api-account@test-project.iam.gserviceaccount.com media-x roles/storage.objectViewer" && "${google_storage_bucket_iam_member.api_create_evidence[0].member} ${google_storage_bucket_iam_member.api_create_evidence[0].bucket} ${google_storage_bucket_iam_member.api_create_evidence[0].role}" == "serviceAccount:api-account@test-project.iam.gserviceaccount.com evidence-x roles/storage.objectCreator"
    error_message = "회원 API 권한"
  }
  assert {
    condition     = google_service_account.evidence_signer[0].account_id == "plasurf-evidence-signer" && "${google_storage_bucket_iam_member.signer_read_evidence[0].member} ${google_storage_bucket_iam_member.signer_read_evidence[0].bucket} ${google_storage_bucket_iam_member.signer_read_evidence[0].role}" == "serviceAccount:signer-account@test-project.iam.gserviceaccount.com evidence-x roles/storage.objectViewer" && alltrue([for m in concat(values(google_storage_bucket_iam_member.signer_read_media), values(google_storage_bucket_iam_member.signer_create_uploads)) : m.bucket != "evidence-x"])
    error_message = "서명 계정 권한"
  }
  assert {
    condition     = toset(google_project_iam_custom_role.blob_signer[0].permissions) == toset(["iam.serviceAccounts.signBlob"]) && "${google_service_account_iam_member.admin_api_sign_evidence[0].member} ${google_service_account_iam_member.admin_api_sign_evidence[0].service_account_id}" == "serviceAccount:admin-account@test-project.iam.gserviceaccount.com projects/test-project/serviceAccounts/signer-account@test-project.iam.gserviceaccount.com"
    error_message = "관리자 API가 서명 외의 권한을 가짐"
  }
  assert {
    condition     = join(",", [for m in google_storage_bucket_iam_member.worker_delete_media : m.bucket]) == "evidence-x,media-x,uploads-x" && alltrue([for m in google_storage_bucket_iam_member.worker_delete_media : m.member == "serviceAccount:worker-account@test-project.iam.gserviceaccount.com"]) && one([for e in google_cloud_run_v2_job.worker["media"].template[0].template[0].containers[0].env : e.value if e.name == "EVIDENCE_BUCKET"]) == "evidence-x"
    error_message = "삭제 작업 연결"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value if e.name == "PLASURF_STORAGE_EVIDENCE_BUCKET"]) == "evidence-x" && one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.value if e.name == "ADMIN_STORAGE_EVIDENCE_BUCKET"]) == "evidence-x" && one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.value if e.name == "ADMIN_STORAGE_EVIDENCE_SIGNER_ACCOUNT"]) == "signer-account@test-project.iam.gserviceaccount.com"
    error_message = "API 환경 변수"
  }
}

run "evidence_bucket_without_apis" {
  command = plan
  variables {
    enable_database          = true
    enable_media_processor   = true
    media_processor_image    = "media:1"
    uploads_bucket_name      = "uploads-x"
    media_bucket_name        = "media-x"
    enable_worker_media_job  = true
    enable_worker_expire_job = true
    worker_image             = "worker:1"
    enable_evidence_bucket   = true
    evidence_bucket_name     = "evidence-x"
  }
  assert {
    condition     = length(google_storage_bucket_iam_member.api_read_media) == 0 && length(google_storage_bucket_iam_member.api_create_evidence) == 0 && length(google_service_account_iam_member.admin_api_sign_evidence) == 0
    error_message = "꺼진 API에 권한 생성"
  }
}

run "reject_evidence_without_expire" {
  command = plan
  variables {
    enable_database         = true
    enable_media_processor  = true
    media_processor_image   = "media:1"
    uploads_bucket_name     = "uploads-x"
    media_bucket_name       = "media-x"
    enable_worker_media_job = true
    worker_image            = "worker:1"
    enable_evidence_bucket  = true
    evidence_bucket_name    = "evidence-x"
  }
  expect_failures = [var.enable_evidence_bucket]
}

run "worker_expire_job" {
  command = plan
  variables {
    enable_database          = true
    enable_worker_expire_job = true
    worker_image             = "worker:1"
  }
  assert {
    condition     = join(",", keys(google_cloud_run_v2_job.worker)) == "expire" && join(" ", google_cloud_run_v2_job.worker["expire"].template[0].template[0].containers[0].args) == "expire" && google_cloud_scheduler_job.worker["expire"].schedule == "0 4 * * *" && google_cloud_scheduler_job.worker["expire"].time_zone == "Asia/Seoul"
    error_message = "만료 정리 Job과 일정"
  }
  assert {
    condition     = length(google_storage_bucket_iam_member.worker_list_evidence) == 0 && length(google_storage_bucket_iam_member.worker_delete_media) == 0 && length([for e in google_cloud_run_v2_job.worker["expire"].template[0].template[0].containers[0].env : e if endswith(e.name, "_BUCKET")]) == 0
    error_message = "버킷 없이 권한이나 환경 변수 생성"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-worker worker_expire"
    error_message = "다른 비밀값을 읽음"
  }
}

run "worker_metrics_job" {
  command = plan
  variables {
    enable_database           = true
    enable_worker_metrics_job = true
    worker_image              = "worker:1"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.worker["metrics"].template[0].template[0].containers[0].args) == "metrics" && google_cloud_scheduler_job.worker["metrics"].schedule == "*/15 * * * *"
    error_message = "적체 집계 Job과 일정"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_job.worker["metrics"].template[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "PLASURF_") } == { PLASURF_METRICS_ENABLED = "true", PLASURF_METRICS_PROJECT_ID = "test-project", PLASURF_METRICS_LOCATION = "asia-northeast3" }
    error_message = "지표 전송 설정"
  }
  assert {
    condition     = keys(google_project_iam_member.metrics_writer) == ["worker_metrics"] && google_project_iam_member.metrics_writer["worker_metrics"].role == "roles/telemetry.metricsWriter"
    error_message = "지표 쓰기 권한"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-worker worker_metrics"
    error_message = "다른 비밀값을 읽음"
  }
}

run "reject_worker_metrics_without_db" {
  command = plan
  variables {
    enable_worker_metrics_job = true
    worker_image              = "worker:1"
  }
  expect_failures = [var.enable_worker_metrics_job]
}

run "worker_sgis_job" {
  command = plan
  variables {
    enable_database        = true
    enable_worker_sgis_job = true
    worker_image           = "worker:1"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.worker["sgis"].template[0].template[0].containers[0].args) == "sgis" && length(google_cloud_scheduler_job.worker) == 0 && length(google_cloud_run_v2_job_iam_member.scheduler_worker) == 0 && length(google_service_account.scheduler) == 0
    error_message = "시험 전에 SGIS 일정 생성"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_job.worker["sgis"].template[0].template[0].containers[0].env : e.value if e.name == "SGIS_DAILY_CAP"]) == "30000"
    error_message = "SGIS 하루 상한"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_job.worker["sgis"].template[0].template[0].containers[0].env : e.name => e.value_source[0].secret_key_ref[0].secret if length(e.value_source) > 0 } == { DB_PASSWORD = "plasurf-db-password-worker", SGIS_CONSUMER_KEY = "plasurf-admin-sgis-consumer-key", SGIS_CONSUMER_SECRET = "plasurf-admin-sgis-consumer-secret" }
    error_message = "SGIS Job의 비밀값 연결"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "admin-sgis-consumer-key worker_sgis,admin-sgis-consumer-secret worker_sgis,db-password-worker worker_sgis"
    error_message = "SGIS Job이 다른 비밀값을 읽음"
  }
}

run "worker_sgis_schedule" {
  command = plan
  variables {
    enable_database             = true
    enable_worker_sgis_job      = true
    enable_worker_sgis_schedule = true
    enable_worker_metrics_job   = true
    worker_image                = "worker:1"
  }
  assert {
    condition     = google_cloud_scheduler_job.worker["sgis"].schedule == "*/15 * * * *" && keys(google_cloud_run_v2_job_iam_member.scheduler_worker) == ["metrics", "sgis"]
    error_message = "SGIS 일정"
  }
  assert {
    condition     = !contains(keys(google_secret_manager_secret_iam_member.reader), "admin-sgis-consumer-key worker_metrics") && length([for e in google_cloud_run_v2_job.worker["metrics"].template[0].template[0].containers[0].env : e if startswith(e.name, "SGIS_")]) == 0
    error_message = "다른 Job에 SGIS 설정 연결"
  }
}

run "worker_sgis_initial_load" {
  command = plan
  variables {
    enable_database              = true
    enable_worker_sgis_job       = true
    enable_worker_sgis_schedule  = true
    worker_sgis_interval_minutes = 5
    worker_image                 = "worker:1"
  }
  assert {
    condition     = google_cloud_scheduler_job.worker["sgis"].schedule == "*/5 * * * *"
    error_message = "SGIS 첫 적재 일정"
  }
}

run "reject_worker_sgis_interval" {
  command = plan
  variables { worker_sgis_interval_minutes = 10 }
  expect_failures = [var.worker_sgis_interval_minutes]
}

run "reject_worker_sgis_without_db" {
  command = plan
  variables {
    enable_worker_sgis_job = true
    worker_image           = "worker:1"
  }
  expect_failures = [var.enable_worker_sgis_job]
}

run "reject_worker_sgis_schedule_without_job" {
  command = plan
  variables { enable_worker_sgis_schedule = true }
  expect_failures = [var.enable_worker_sgis_schedule]
}

run "reject_worker_sgis_cap_at_key_limit" {
  command = plan
  variables { worker_sgis_daily_cap = 50000 }
  expect_failures = [var.worker_sgis_daily_cap]
}

run "worker_purge_job" {
  command = plan
  variables {
    enable_database         = true
    enable_media_processor  = true
    media_processor_image   = "media:1"
    uploads_bucket_name     = "uploads-x"
    media_bucket_name       = "media-x"
    enable_worker_media_job = true
    enable_worker_purge_job = true
    worker_image            = "worker:1"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.worker["purge"].template[0].template[0].containers[0].args) == "purge" && google_cloud_scheduler_job.worker["purge"].schedule == "0 * * * *" && google_cloud_scheduler_job.worker["purge"].time_zone == "Asia/Seoul"
    error_message = "계정 파기 Job과 일정"
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_job.worker["purge"].template[0].template[0].containers[0].env : e if endswith(e.name, "_BUCKET")]) == 0 && contains(keys(google_secret_manager_secret_iam_member.reader), "db-password-worker worker_purge") && keys(google_project_iam_member.metrics_writer) == ["media", "worker_media", "worker_purge"]
    error_message = "계정 파기 Job은 버킷 없이 DB 비밀번호와 지표 쓰기 권한만 가짐"
  }
}

run "reject_worker_purge_without_media" {
  command = plan
  variables {
    enable_database         = true
    enable_worker_purge_job = true
    worker_image            = "worker:1"
  }
  expect_failures = [var.enable_worker_purge_job]
}

run "reject_worker_expire_without_db" {
  command = plan
  variables {
    enable_worker_expire_job = true
    worker_image             = "worker:1"
  }
  expect_failures = [var.enable_worker_expire_job]
}

run "reject_worker_expire_without_image" {
  command = plan
  variables {
    enable_database          = true
    enable_worker_expire_job = true
  }
  expect_failures = [var.worker_image]
}

run "reject_evidence_without_worker" {
  command = plan
  variables {
    enable_database        = true
    enable_media_processor = true
    media_processor_image  = "media:1"
    uploads_bucket_name    = "uploads-x"
    media_bucket_name      = "media-x"
    enable_evidence_bucket = true
    evidence_bucket_name   = "evidence-x"
  }
  expect_failures = [var.enable_evidence_bucket]
}

run "reject_shared_evidence_bucket" {
  command = plan
  variables {
    enable_database          = true
    enable_media_processor   = true
    media_processor_image    = "media:1"
    uploads_bucket_name      = "uploads-x"
    media_bucket_name        = "media-x"
    enable_worker_media_job  = true
    enable_worker_expire_job = true
    worker_image             = "worker:1"
    enable_evidence_bucket   = true
    evidence_bucket_name     = "media-x"
  }
  expect_failures = [var.evidence_bucket_name]
}

run "audit_bucket_only" {
  command = plan
  variables {
    enable_audit_bucket = true
    audit_bucket_name   = "audit-x"
  }
  assert {
    condition     = length(google_cloud_run_v2_job.worker) == 0 && length(google_cloud_scheduler_job.worker) == 0 && length(google_storage_bucket_iam_member.audit_viewer) == 0
    error_message = "버킷만 켰는데 작업이나 권한 생성"
  }
}

run "reject_worker_audit_without_bucket" {
  command = plan
  variables {
    enable_database         = true
    enable_worker_audit_job = true
    worker_image            = "w:1"
  }
  expect_failures = [var.enable_worker_audit_job]
}

run "reject_worker_audit_without_db" {
  command = plan
  variables {
    enable_audit_bucket     = true
    audit_bucket_name       = "a"
    enable_worker_audit_job = true
    worker_image            = "w:1"
  }
  expect_failures = [var.enable_worker_audit_job]
}

run "reject_worker_without_image" {
  command = plan
  variables {
    enable_database         = true
    enable_audit_bucket     = true
    audit_bucket_name       = "audit-x"
    enable_worker_audit_job = true
  }
  expect_failures = [var.worker_image]
}

run "reject_shared_audit_bucket" {
  command = plan
  variables {
    enable_legal_bucket = true
    legal_bucket_name   = "same"
    enable_audit_bucket = true
    audit_bucket_name   = "same"
  }
  expect_failures = [var.audit_bucket_name]
}

run "reject_public_audit_viewer" {
  command = plan
  variables { audit_bucket_viewers = ["allAuthenticatedUsers"] }
  expect_failures = [var.audit_bucket_viewers]
}

run "reject_public_operator" {
  command = plan
  variables {
    consent_job_operators = ["allUsers"]
  }
  expect_failures = [var.consent_job_operators]
}

run "admin_api_without_email" {
  command = plan
  variables {
    enable_database  = true
    enable_admin_api = true
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e if contains(["ADMIN_MAIL_SENDER", "ADMIN_RESEND_API_KEY"], e.name)]) == 0
    error_message = "메일 설정이 연결됨"
  }
}

run "reject_email_without_api" {
  command = plan
  variables { enable_api_email = true }
  expect_failures = [var.enable_api_email]
}

run "reject_email_without_admin_api" {
  command = plan
  variables { enable_admin_email = true }
  expect_failures = [var.enable_admin_email]
}

run "first_owner_job" {
  command = plan
  variables {
    enable_database           = true
    enable_admin_api          = true
    enable_admin_email        = true
    enable_first_owner_job    = true
    first_owner_job_operators = ["user:op@example.com"]
    secret_versions           = { "admin-first-owner-email" = "2" }
  }
  assert {
    condition     = join(",", [for key in keys(google_secret_manager_secret_iam_member.reader) : key if endswith(key, " first_owner")]) == "admin-first-owner-email first_owner,admin-resend-api-key first_owner,db-password-admin first_owner"
    error_message = "비밀값 권한 범위"
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.first_owner[0].template[0].template[0].containers[0].args) == "issue-first-owner" && google_cloud_run_v2_job.first_owner[0].template[0].template[0].max_retries == 0
    error_message = "명령 또는 재시도"
  }
  assert {
    condition     = join(",", sort([for m in google_cloud_run_v2_job_iam_member.first_owner_operator : "${m.name}/${m.member}/${m.role}"])) == "plasurf-first-owner/user:op@example.com/roles/run.invoker,plasurf-first-owner/user:op@example.com/roles/run.viewer"
    error_message = "운영자 권한"
  }
  assert {
    condition     = google_cloud_run_v2_job.first_owner[0].template[0].template[0].containers[0].image == google_cloud_run_v2_service.admin_api[0].template[0].containers[0].image
    error_message = "관리자 API와 다른 이미지"
  }
}

run "first_owner_reissue" {
  command = plan
  variables {
    enable_database        = true
    enable_admin_api       = true
    enable_admin_email     = true
    enable_first_owner_job = true
    first_owner_reissue    = true
  }
  assert {
    condition     = join(" ", google_cloud_run_v2_job.first_owner[0].template[0].template[0].containers[0].args) == "issue-first-owner --reissue" && length(google_cloud_run_v2_job_iam_member.first_owner_operator) == 0
    error_message = "재발급 인자"
  }
}

run "reject_first_owner_without_email" {
  command = plan
  variables {
    enable_database        = true
    enable_admin_api       = true
    enable_first_owner_job = true
  }
  expect_failures = [var.enable_first_owner_job]
}

run "reject_public_first_owner_operator" {
  command = plan
  variables { first_owner_job_operators = ["allAuthenticatedUsers"] }
  expect_failures = [var.first_owner_job_operators]
}

run "media_stays_private" {
  command = plan
  variables {
    enable_database        = true
    enable_media_processor = true
    media_processor_image  = "media:1"
    uploads_bucket_name    = "uploads-x"
    media_bucket_name      = "media-x"
  }
  assert {
    condition     = google_cloud_run_v2_service.media[0].invoker_iam_disabled != true && google_cloud_run_v2_service.media[0].ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY"
    error_message = "미디어 서비스 공개"
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-media media"
    error_message = "이미지 처리기가 다른 비밀값을 읽음"
  }
  assert {
    condition = { for e in google_cloud_run_v2_service.media[0].template[0].containers[0].env : e.name => e.value if e.name != "DB_URL" && length(e.value_source) == 0 } == {
      SPRING_PROFILES_ACTIVE         = "mediaprocessor"
      DB_USERNAME                    = "plasurf_media"
      PLASURF_STORAGE_UPLOADS_BUCKET = "uploads-x"
      PLASURF_STORAGE_MEDIA_BUCKET   = "media-x"
      PLASURF_METRICS_ENABLED        = "true"
      PLASURF_METRICS_PROJECT_ID     = "test-project"
      PLASURF_METRICS_LOCATION       = "asia-northeast3"
    }
    error_message = "이미지 처리기의 환경 변수"
  }
  assert {
    condition     = keys(google_project_iam_member.metrics_writer) == ["media"]
    error_message = "꺼진 회원 API에 지표 쓰기 권한 생성"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_service.media[0].template[0].containers[0].env : e.name => e.value_source[0].secret_key_ref[0].secret if length(e.value_source) > 0 } == { DB_PASSWORD = "plasurf-db-password-media" }
    error_message = "이미지 처리기의 비밀값 연결"
  }
  assert {
    condition     = google_pubsub_subscription.media_push[0].retry_policy[0].minimum_backoff == "10s" && google_pubsub_subscription.media_push[0].retry_policy[0].maximum_backoff == "60s"
    error_message = "실패한 알림의 재시도 간격"
  }
  assert {
    condition     = google_storage_bucket.media[0].cors[0].origin == tolist(["*"]) && google_storage_bucket.media[0].cors[0].method == tolist(["GET"]) && google_storage_bucket.media[0].public_access_prevention == "enforced"
    error_message = "사진 버킷의 CORS나 비공개 설정"
  }
  assert {
    condition     = google_storage_bucket.uploads[0].cors[0].origin == tolist(["https://plasurf.com", "https://admin.plasurf.com"]) && google_storage_bucket.uploads[0].cors[0].method == tolist(["PUT"])
    error_message = "업로드 버킷의 CORS가 넓어짐"
  }
}

run "storage_signer" {
  command = plan
  variables {
    enable_database        = true
    enable_media_processor = true
    media_processor_image  = "media:1"
    uploads_bucket_name    = "uploads-x"
    media_bucket_name      = "media-x"
    enable_api             = true
    enable_admin_api       = true
  }
  assert {
    condition     = { for api, a in google_service_account.storage_signer : api => a.account_id } == { member = "plasurf-storage-signer", admin = "plasurf-admin-storage-signer" }
    error_message = "API별 서명 계정"
  }
  assert {
    condition     = length(google_storage_bucket_iam_member.signer_read_media) == 2 && alltrue([for m in google_storage_bucket_iam_member.signer_read_media : m.bucket == "media-x" && m.role == "roles/storage.objectViewer"]) && length(google_storage_bucket_iam_member.signer_create_uploads) == 2 && alltrue([for m in google_storage_bucket_iam_member.signer_create_uploads : m.bucket == "uploads-x" && m.role == "roles/storage.objectCreator"])
    error_message = "서명 계정 권한"
  }
  assert {
    condition     = jsonencode(merge({ for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "PLASURF_STORAGE_") }, { for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "ADMIN_STORAGE_") })) == jsonencode({ ADMIN_STORAGE_MEDIA_BUCKET = "media-x", ADMIN_STORAGE_UPLOADS_BUCKET = "uploads-x", PLASURF_STORAGE_MEDIA_BUCKET = "media-x", PLASURF_STORAGE_UPLOADS_BUCKET = "uploads-x" })
    error_message = "키 등록 전에 연결되거나 버킷 이름이 다름"
  }
}

run "admin_api_storage_signing" {
  command = plan
  variables {
    enable_database                  = true
    enable_media_processor           = true
    media_processor_image            = "media:1"
    uploads_bucket_name              = "uploads-x"
    media_bucket_name                = "media-x"
    enable_api                       = true
    enable_admin_api                 = true
    enable_admin_api_storage_signing = true
    secret_versions                  = { "admin-storage-hmac-access-id" = "2", "admin-storage-hmac-secret" = "3" }
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.name => [e.value_source[0].secret_key_ref[0].secret, e.value_source[0].secret_key_ref[0].version] if startswith(e.name, "ADMIN_STORAGE_HMAC_") }) == jsonencode({ ADMIN_STORAGE_HMAC_ACCESS_ID = ["plasurf-admin-storage-hmac-access-id", "2"], ADMIN_STORAGE_HMAC_SECRET = ["plasurf-admin-storage-hmac-secret", "3"] })
    error_message = "관리자 서명 키 연결"
  }
  assert {
    condition     = sort([for k in keys(google_secret_manager_secret_iam_member.reader) : k if strcontains(k, "storage-hmac")]) == tolist(["admin-storage-hmac-access-id admin_api", "admin-storage-hmac-secret admin_api", "member-storage-hmac-access-id api", "member-storage-hmac-secret api"])
    error_message = "다른 API의 서명 키를 읽음"
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e if startswith(e.name, "PLASURF_STORAGE_HMAC_")]) == 0
    error_message = "회원 API까지 연결됨"
  }
}

run "admin_sgis" {
  command = plan
  variables {
    enable_database   = true
    enable_admin_api  = true
    enable_admin_sgis = true
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.name => e.value_source[0].secret_key_ref[0].secret if startswith(e.name, "ADMIN_SGIS_") }) == jsonencode({ ADMIN_SGIS_CONSUMER_KEY = "plasurf-admin-sgis-consumer-key", ADMIN_SGIS_CONSUMER_SECRET = "plasurf-admin-sgis-consumer-secret" })
    error_message = "SGIS 인증 정보 연결"
  }
}

run "admin_api_without_integrations" {
  command = plan
  variables {
    enable_database  = true
    enable_admin_api = true
  }
  assert {
    condition     = length(google_service_account.storage_signer) == 0 && length([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e if startswith(e.name, "ADMIN_STORAGE_") || startswith(e.name, "ADMIN_SGIS_")]) == 0
    error_message = "켜지 않은 설정이 연결됨"
  }
}

run "reject_admin_signing_without_media" {
  command = plan
  variables {
    enable_database                  = true
    enable_admin_api                 = true
    enable_admin_api_storage_signing = true
  }
  expect_failures = [var.enable_admin_api_storage_signing]
}

run "reject_sgis_without_admin_api" {
  command = plan
  variables { enable_admin_sgis = true }
  expect_failures = [var.enable_admin_sgis]
}

run "api_storage_signing" {
  command = plan
  variables {
    enable_database            = true
    enable_media_processor     = true
    media_processor_image      = "media:1"
    uploads_bucket_name        = "uploads-x"
    media_bucket_name          = "media-x"
    enable_api                 = true
    enable_api_storage_signing = true
    secret_versions            = { "member-storage-hmac-access-id" = "2", "member-storage-hmac-secret" = "3" }
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => [e.value_source[0].secret_key_ref[0].secret, e.value_source[0].secret_key_ref[0].version] if startswith(e.name, "PLASURF_STORAGE_HMAC_") }) == jsonencode({ PLASURF_STORAGE_HMAC_ACCESS_ID = ["plasurf-member-storage-hmac-access-id", "2"], PLASURF_STORAGE_HMAC_SECRET = ["plasurf-member-storage-hmac-secret", "3"] })
    error_message = "서명 키 연결"
  }
  assert {
    condition     = sort([for k in keys(google_secret_manager_secret_iam_member.reader) : k if strcontains(k, "storage-hmac")]) == tolist(["member-storage-hmac-access-id api", "member-storage-hmac-secret api"])
    error_message = "회원 API 외의 읽기 권한"
  }
}

run "api_without_media" {
  command = plan
  variables {
    enable_database = true
    enable_api      = true
  }
  assert {
    condition     = length(google_service_account.storage_signer) == 0 && length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e if startswith(e.name, "PLASURF_STORAGE_")]) == 0
    error_message = "버킷 없이 연결됨"
  }
}

run "reject_signing_without_media" {
  command = plan
  variables {
    enable_database            = true
    enable_api                 = true
    enable_api_storage_signing = true
  }
  expect_failures = [var.enable_api_storage_signing]
}

run "generated_secrets" {
  command = plan
  variables {
    enable_database    = true
    secret_generations = { "db-password-member" = 2 }
  }
  assert {
    condition     = join(",", keys(google_secret_manager_secret_version.generated)) == "admin-login-throttle-hmac-key,admin-password-reset-hmac-key,db-password-admin,db-password-consent,db-password-import,db-password-media,db-password-member,db-password-migrate,db-password-worker,member-access-token-signing-key,member-email-code-hmac-key,member-login-throttle-hmac-key,member-password-reset-hmac-key"
    error_message = "자동으로 만드는 비밀값 목록"
  }
  assert {
    condition     = [for name in ["db-password-member", "db-password-admin"] : google_secret_manager_secret_version.generated[name].secret_data_wo_version] == [2, 1]
    error_message = "지정한 항목만 새로 만들어야 함"
  }
  assert {
    condition     = alltrue([for v in google_secret_manager_secret_version.generated : v.secret_data == null && v.deletion_policy == "ABANDON"])
    error_message = "값이 상태에 남거나 이전 버전을 지움"
  }
}

run "generation_keeps_used_version" {
  command = plan
  variables {
    enable_database    = true
    enable_api         = true
    secret_generations = { "db-password-member" = 2 }
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value_source[0].secret_key_ref[0].version if e.name == "DB_PASSWORD"]) == "1"
    error_message = "새 값을 만들자마자 서비스가 바뀜"
  }
}

run "reject_generation_of_external_secret" {
  command = plan
  variables { secret_generations = { "admin-resend-api-key" = 2 } }
  expect_failures = [var.secret_generations]
}

run "full" {
  command = apply
  variables {
    enable_database            = true
    enable_migrate_job         = true
    enable_api                 = true
    enable_web                 = true
    enable_web_load_balancer   = true
    enable_api_load_balancer   = true
    enable_cloud_dns           = true
    enable_web_dns_record      = true
    enable_api_dns_record      = true
    enable_admin_web           = true
    enable_admin_api           = true
    enable_admin_load_balancer = true
    enable_admin_dns_record    = true
    enable_admin_email         = true
    enable_api_email           = true
    enable_alerts              = true
    alert_emails               = ["ops@example.com"]
    uptime_check_targets       = ["web", "admin"]
    enable_budget_alert        = true
    billing_account_id         = "AAAAAA-BBBBBB-CCCCCC"
    project_number             = "123"
    enable_consent_job         = true
    enable_first_owner_job     = true
    consent_image              = "consent:1"
    consent_job_operators      = ["user:op@example.com", "group:ops@example.com"]
    enable_legal_bucket        = true
    legal_bucket_name          = "legal-x"
    oauth_google_client_id     = "gid"
    oauth_naver_client_id      = "nid"
    secret_versions            = { "db-password-member" = "3" }
    enable_imports_bucket      = true
    imports_bucket_name        = "imports-x"
    enable_place_import_job    = true
    place_import_image         = "r/place-import@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    enable_audit_bucket        = true
    audit_bucket_name          = "audit-x"
    enable_worker_audit_job    = true
    worker_image               = "worker:1"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_job.place_import[0].template[0].template[0].containers[0].env : e.value if e.name == "DB_URL"]) == "postgresql://10.0.0.3:5432/plasurf?sslmode=require"
    error_message = "적재 Job DB 주소"
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_job.worker["audit"].template[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" : e.value }) == jsonencode({ AUDIT_BUCKET = "audit-x", DB_PASSWORD = "plasurf-db-password-worker:1", DB_URL = "postgresql://10.0.0.3:5432/plasurf?sslmode=require", DB_USERNAME = "plasurf_worker", PLASURF_METRICS_ENABLED = "true", PLASURF_METRICS_LOCATION = "asia-northeast3", PLASURF_METRICS_PROJECT_ID = "test-project" })
    error_message = "감사 전송 Job 환경 변수"
  }
  assert {
    condition     = length(google_compute_target_https_proxy.web[0].ssl_certificates) == 3 && join(",", sort(flatten([for r in google_compute_url_map.web[0].host_rule : r.hosts]))) == "admin.plasurf.com,api.plasurf.com"
    error_message = "로드밸런서"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value if e.name == "DB_URL"]) == "jdbc:postgresql://10.0.0.3:5432/plasurf?sslmode=require"
    error_message = "DB 주소"
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value_source[0].secret_key_ref[0].version if length(e.value_source) > 0 }) == jsonencode({ DB_PASSWORD = "3", PLASURF_ACCESS_TOKEN_SIGNING_KEY = "1", PLASURF_EMAIL_CODE_HMAC_KEY = "1", PLASURF_LOGIN_THROTTLE_HMAC_KEY = "1", PLASURF_OAUTH_GOOGLE_CLIENT_SECRET = "1", PLASURF_OAUTH_NAVER_CLIENT_SECRET = "1", PLASURF_PASSWORD_RESET_HMAC_KEY = "1", PLASURF_RESEND_API_KEY = "1" })
    error_message = "비밀값 버전"
  }
  assert {
    condition     = one([for m in google_compute_url_map.web[0].path_matcher : m if m.name == "admin"]).default_service == google_compute_backend_service.admin["web"].id && one(one([for m in google_compute_url_map.web[0].path_matcher : m if m.name == "admin"]).path_rule).service == google_compute_backend_service.admin["api"].id && google_compute_backend_service.admin["web"].id != google_compute_backend_service.admin["api"].id
    error_message = "관리자 경로"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.value if e.name == "DB_R2DBC_URL"]) == "r2dbc:postgresql://10.0.0.3:5432/plasurf?sslMode=require"
    error_message = "관리자 DB 주소"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value if e.name == "PLASURF_STORAGE_LEGAL_BUCKET"]) == "legal-x" && google_storage_bucket_iam_member.api_read_legal[0].bucket == "legal-x" && google_storage_bucket_iam_member.api_read_legal[0].role == "roles/storage.objectViewer"
    error_message = "회원 API 연결"
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_job.consent[0].template[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" : e.value }) == jsonencode({ DB_PASSWORD = "plasurf-db-password-consent:1", DB_URL = "postgresql://10.0.0.3:5432/plasurf?sslmode=require", DB_USERNAME = "plasurf_consent", LEGAL_BUCKET = "legal-x" })
    error_message = "등록 Job 환경 변수"
  }
  assert {
    condition     = join(",", sort([for m in google_cloud_run_v2_job_iam_member.consent_operator : "${m.name}/${m.member}/${m.role}"])) == "plasurf-consent/group:ops@example.com/roles/run.jobsExecutorWithOverrides,plasurf-consent/group:ops@example.com/roles/run.viewer,plasurf-consent/user:op@example.com/roles/run.jobsExecutorWithOverrides,plasurf-consent/user:op@example.com/roles/run.viewer" && google_storage_bucket_iam_member.consent_read_legal[0].role == "roles/storage.objectViewer"
    error_message = "등록 Job 권한"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.value if e.name == "ADMIN_MAIL_SENDER"]) == "resend" && one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" if e.name == "ADMIN_RESEND_API_KEY"]) == "plasurf-admin-resend-api-key:1" && contains(keys(google_secret_manager_secret_iam_member.reader), "admin-resend-api-key admin_api")
    error_message = "관리자 메일 설정"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? e.value_source[0].secret_key_ref[0].secret : e.value if contains(["PLASURF_MAIL_SENDER", "PLASURF_RESEND_API_KEY"], e.name) } == { PLASURF_MAIL_SENDER = "resend", PLASURF_RESEND_API_KEY = "plasurf-member-resend-api-key" }
    error_message = "회원 메일 설정"
  }
  assert {
    condition     = { for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? e.value_source[0].secret_key_ref[0].secret : e.value if startswith(e.name, "PLASURF_OAUTH_NAVER_") } == { PLASURF_OAUTH_NAVER_CLIENT_ID = "nid", PLASURF_OAUTH_NAVER_CLIENT_SECRET = "plasurf-member-oauth-naver-secret" }
    error_message = "네이버 로그인 설정"
  }
  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].containers[0].resources[0].cpu_idle == false && google_cloud_run_v2_service.admin_api[0].template[0].containers[0].resources[0].cpu_idle == false && google_cloud_run_v2_service.api[0].template[0].scaling[0].min_instance_count == 0
    error_message = "CPU 할당"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value_source[0].secret_key_ref[0].secret if e.name == "PLASURF_PASSWORD_RESET_HMAC_KEY"]) == "plasurf-member-password-reset-hmac-key"
    error_message = "재설정 집계 키"
  }
  assert {
    condition     = jsonencode({ for e in google_cloud_run_v2_job.first_owner[0].template[0].template[0].containers[0].env : e.name => length(e.value_source) > 0 ? "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" : e.value }) == jsonencode({ ADMIN_ALLOWED_ORIGIN = "https://admin.plasurf.com", ADMIN_FIRST_OWNER_EMAIL = "plasurf-admin-first-owner-email:1", ADMIN_MAIL_SENDER = "resend", ADMIN_RESEND_API_KEY = "plasurf-admin-resend-api-key:1", DB_PASSWORD = "plasurf-db-password-admin:1", DB_R2DBC_URL = "r2dbc:postgresql://10.0.0.3:5432/plasurf?sslMode=require", DB_USERNAME = "plasurf_admin" })
    error_message = "최초 OWNER Job 환경 변수"
  }
  assert {
    condition     = alltrue([for service in concat(values(google_cloud_run_v2_service.web), google_cloud_run_v2_service.api, google_cloud_run_v2_service.admin_api) : service.invoker_iam_disabled && service.ingress == "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"]) && length(google_cloud_run_v2_service.web) == 2
    error_message = "공개 서비스 호출 설정"
  }
  assert {
    condition     = alltrue([for policy in concat(values(google_monitoring_alert_policy.metric), google_monitoring_alert_policy.backup, values(google_monitoring_alert_policy.uptime)) : policy.notification_channels == tolist([google_monitoring_notification_channel.email["ops@example.com"].id])]) && google_billing_budget.monthly[0].all_updates_rule[0].monitoring_notification_channels == tolist([google_monitoring_notification_channel.email["ops@example.com"].id])
    error_message = "수신처가 연결되지 않은 알림"
  }
  assert {
    condition     = { for key, check in google_monitoring_uptime_check_config.web : key => "${check.monitored_resource[0].labels.host}${check.http_check[0].path}" } == { web = "plasurf.com/", admin = "admin.plasurf.com/" } && alltrue([for key, policy in google_monitoring_alert_policy.uptime : strcontains(policy.conditions[0].condition_threshold[0].filter, "\"${google_monitoring_uptime_check_config.web[key].uptime_check_id}\"")])
    error_message = "업타임 체크 대상 또는 알림 연결"
  }
  assert {
    condition     = google_billing_budget.monthly[0].amount[0].specified_amount[0].units == "100000" && google_billing_budget.monthly[0].amount[0].specified_amount[0].currency_code == "KRW" && google_billing_budget.monthly[0].threshold_rules[*].threshold_percent == tolist([0.7, 1]) && google_billing_budget.monthly[0].budget_filter[0].projects == toset(["projects/123"])
    error_message = "예산 금액 또는 범위"
  }
}
