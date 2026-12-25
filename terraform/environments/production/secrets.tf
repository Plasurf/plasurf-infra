# 비밀값 항목과 읽기 권한만 정의한다. 값은 Secret Manager에 직접 등록하며 Terraform이 읽지 않는다.
locals {
  # 비밀값 이름과 그 값을 읽는 실행 주체
  secrets = {
    "db-password-migrate"             = "migrate"
    "db-password-member"              = "api"
    "db-password-admin"               = "admin_api"
    "db-password-consent"             = "consent"
    "member-access-token-signing-key" = "api"
    "member-email-code-hmac-key"      = "api"
    "member-login-throttle-hmac-key"  = "api"
    "member-password-reset-hmac-key"  = "api"
    "member-oauth-google-secret"      = "api"
    "member-oauth-kakao-secret"       = "api"
    "member-resend-api-key"           = "api"
    "admin-login-throttle-hmac-key"   = "admin_api"
    "admin-password-reset-hmac-key"   = "admin_api"
    "admin-resend-api-key"            = "admin_api"
  }

  secret_readers = merge(
    var.enable_migrate_job ? { migrate = google_service_account.migrate[0].member } : {},
    var.enable_api ? { api = google_service_account.api[0].member } : {},
    var.enable_admin_api ? { admin_api = google_service_account.admin_api[0].member } : {},
    var.enable_consent_job ? { consent = google_service_account.consent[0].member } : {},
  )
  enabled_secret_readers = concat(
    var.enable_migrate_job ? ["migrate"] : [],
    var.enable_api ? ["api"] : [],
    var.enable_admin_api ? ["admin_api"] : [],
    var.enable_consent_job ? ["consent"] : [],
  )

  # 교체 시점을 배포로 통제하도록 버전을 고정한다.
  secret_versions = { for name in keys(local.secrets) : name => lookup(var.secret_versions, name, "1") }
}

resource "google_secret_manager_secret" "app" {
  for_each  = var.enable_database ? local.secrets : {}
  secret_id = "plasurf-${each.key}"

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

resource "google_secret_manager_secret_iam_member" "reader" {
  for_each  = { for name, reader in local.secrets : name => reader if contains(local.enabled_secret_readers, reader) }
  secret_id = google_secret_manager_secret.app[each.key].id
  role      = "roles/secretmanager.secretAccessor"
  member    = local.secret_readers[each.value]
}
