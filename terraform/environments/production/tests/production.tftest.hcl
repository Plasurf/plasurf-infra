# 가짜 provider로 실행하므로 GCP 계정이 필요 없고 실제 리소스를 만들지 않는다.
mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      member = "serviceAccount:x@test-project.iam.gserviceaccount.com"
      email  = "x@test-project.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_compute_network" {
    defaults = { id = "projects/test-project/global/networks/plasurf-vpc" }
  }
  mock_resource "google_sql_database_instance" {
    defaults = { private_ip_address = "10.0.0.3" }
  }
}
mock_provider "google-beta" {}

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
    condition     = length(google_secret_manager_secret.app) == 0 && length(google_cloud_run_v2_service.api) == 0 && length(google_cloud_run_v2_job.migrate) == 0 && length(google_cloud_run_v2_job.consent) == 0
    error_message = "기본값에서 생성됨"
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
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-migrate"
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
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-member,member-access-token-signing-key,member-email-code-hmac-key,member-login-throttle-hmac-key,member-oauth-google-secret,member-oauth-kakao-secret,member-password-reset-hmac-key,member-resend-api-key"
    error_message = "api 권한 범위"
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e if length(e.value_source) > 0]) == 5
    error_message = "소셜 비밀이 연결됨"
  }
  assert {
    condition     = length(google_cloud_run_v2_service_iam_member.api_public) == 0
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
    condition     = length(google_compute_url_map.web[0].host_rule) == 0
    error_message = "api 경로가 생김"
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
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "admin-login-throttle-hmac-key,admin-password-reset-hmac-key,admin-resend-api-key,db-password-admin"
    error_message = "관리자 비밀값 권한 범위"
  }
  assert {
    condition     = length(google_cloud_run_v2_service_iam_member.admin_api_public) == 0 && google_cloud_run_v2_service.admin_api[0].ingress == "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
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
    condition     = length(google_cloud_run_v2_service_iam_member.admin_web_public) == 0 && length(google_compute_url_map.web[0].host_rule) == 0 && length(google_logging_project_exclusion.admin_link_token) == 1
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
    condition     = join(",", keys(google_secret_manager_secret_iam_member.reader)) == "db-password-consent" && length(google_cloud_run_v2_job_iam_member.consent_operator) == 0 && length(google_storage_bucket_iam_member.api_read_legal) == 0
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

run "reject_email_without_admin_api" {
  command = plan
  variables { enable_admin_email = true }
  expect_failures = [var.enable_admin_email]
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
    enable_consent_job         = true
    consent_image              = "consent:1"
    consent_job_operators      = ["user:op@example.com", "group:ops@example.com"]
    enable_legal_bucket        = true
    legal_bucket_name          = "legal-x"
    oauth_google_client_id     = "gid"
    secret_versions            = { "db-password-member" = "3" }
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
    condition     = jsonencode({ for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value_source[0].secret_key_ref[0].version if length(e.value_source) > 0 }) == jsonencode({ DB_PASSWORD = "3", PLASURF_ACCESS_TOKEN_SIGNING_KEY = "1", PLASURF_EMAIL_CODE_HMAC_KEY = "1", PLASURF_LOGIN_THROTTLE_HMAC_KEY = "1", PLASURF_OAUTH_GOOGLE_CLIENT_SECRET = "1", PLASURF_PASSWORD_RESET_HMAC_KEY = "1" })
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
    condition     = one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : e.value if e.name == "ADMIN_MAIL_SENDER"]) == "resend" && one([for e in google_cloud_run_v2_service.admin_api[0].template[0].containers[0].env : "${e.value_source[0].secret_key_ref[0].secret}:${e.value_source[0].secret_key_ref[0].version}" if e.name == "ADMIN_RESEND_API_KEY"]) == "plasurf-admin-resend-api-key:1" && contains(keys(google_secret_manager_secret_iam_member.reader), "admin-resend-api-key")
    error_message = "관리자 메일 설정"
  }
  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].containers[0].resources[0].cpu_idle == false && google_cloud_run_v2_service.admin_api[0].template[0].containers[0].resources[0].cpu_idle == false && google_cloud_run_v2_service.api[0].template[0].scaling[0].min_instance_count == 0
    error_message = "CPU 할당"
  }
  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value_source[0].secret_key_ref[0].secret if e.name == "PLASURF_PASSWORD_RESET_HMAC_KEY"]) == "plasurf-member-password-reset-hmac-key"
    error_message = "재설정 집계 키"
  }
}
