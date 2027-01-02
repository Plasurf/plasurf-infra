# 비밀값 항목과 읽기 권한을 정의한다. 내부에서만 쓰는 값은 Terraform이 만들고, 나머지는 Secret Manager에 직접 등록한다.
# 어느 값도 Terraform 상태와 plan에 남기지 않는다.
locals {
  # 비밀값 이름과 그 값을 읽는 실행 주체
  secrets = {
    "db-password-migrate"             = ["migrate"]
    "db-password-member"              = ["api"]
    "db-password-admin"               = ["admin_api", "first_owner"]
    "db-password-consent"             = ["consent"]
    "db-password-import"              = ["place_import"]
    "db-password-media"               = ["media"]
    "db-password-worker"              = ["worker_audit", "worker_expire", "worker_media", "worker_metrics", "worker_purge", "worker_sgis"]
    "member-access-token-signing-key" = ["api"]
    "member-email-code-hmac-key"      = ["api"]
    "member-login-throttle-hmac-key"  = ["api"]
    "member-password-reset-hmac-key"  = ["api"]
    "member-oauth-google-secret"      = ["api"]
    "member-oauth-kakao-secret"       = ["api"]
    "member-oauth-naver-secret"       = ["api"]
    "member-resend-api-key"           = ["api"]
    "member-storage-hmac-access-id"   = ["api"]
    "member-storage-hmac-secret"      = ["api"]
    "admin-login-throttle-hmac-key"   = ["admin_api"]
    "admin-password-reset-hmac-key"   = ["admin_api"]
    "admin-resend-api-key"            = ["admin_api", "first_owner"]
    "admin-storage-hmac-access-id"    = ["admin_api"]
    "admin-storage-hmac-secret"       = ["admin_api"]
    "admin-sgis-consumer-key"         = ["admin_api", "worker_sgis"]
    "admin-sgis-consumer-secret"      = ["admin_api", "worker_sgis"]
    "admin-first-owner-email"         = ["first_owner"]
  }

  # 외부에서 받는 값이 아니어서 Terraform이 만드는 항목
  generated_secrets = toset([
    "db-password-migrate",
    "db-password-member",
    "db-password-admin",
    "db-password-consent",
    "db-password-import",
    "db-password-media",
    "db-password-worker",
    "member-access-token-signing-key",
    "member-email-code-hmac-key",
    "member-login-throttle-hmac-key",
    "member-password-reset-hmac-key",
    "admin-login-throttle-hmac-key",
    "admin-password-reset-hmac-key",
  ])

  secret_readers = merge(
    var.enable_migrate_job ? { migrate = google_service_account.migrate[0].member } : {},
    var.enable_api ? { api = google_service_account.api[0].member } : {},
    var.enable_admin_api ? { admin_api = google_service_account.admin_api[0].member } : {},
    var.enable_consent_job ? { consent = google_service_account.consent[0].member } : {},
    var.enable_place_import_job ? { place_import = google_service_account.place_import[0].member } : {},
    var.enable_media_processor ? { media = google_service_account.media_runtime[0].member } : {},
    var.enable_first_owner_job ? { first_owner = google_service_account.first_owner[0].member } : {},
    { for task, account in google_service_account.worker : "worker_${task}" => account.member },
  )
  enabled_secret_readers = concat(
    var.enable_migrate_job ? ["migrate"] : [],
    var.enable_api ? ["api"] : [],
    var.enable_admin_api ? ["admin_api"] : [],
    var.enable_consent_job ? ["consent"] : [],
    var.enable_place_import_job ? ["place_import"] : [],
    var.enable_media_processor ? ["media"] : [],
    var.enable_first_owner_job ? ["first_owner"] : [],
    [for task in keys(local.workers) : "worker_${task}"],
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

# 실행할 때마다 새로 만들지만 아래 리소스가 새 버전을 만들 때만 쓰인다. 앱과 DB 접속 주소에서 그대로 쓰도록 영문과 숫자만 사용한다.
ephemeral "random_password" "generated" {
  for_each = var.enable_database ? local.generated_secrets : []
  length   = 64
  special  = false
}

# 쓰기 전용 속성이라 값이 상태에 남지 않는다. secret_generations의 번호를 바꿀 때만 새 버전을 만든다.
resource "google_secret_manager_secret_version" "generated" {
  for_each               = var.enable_database ? local.generated_secrets : []
  secret                 = google_secret_manager_secret.app[each.key].id
  secret_data_wo         = ephemeral.random_password.generated[each.key].result
  secret_data_wo_version = lookup(var.secret_generations, each.key, 1)

  # 이전 버전을 쓰는 리비전이 남아 있을 수 있어 새 버전을 만들어도 지우지 않는다.
  deletion_policy = "ABANDON"
}

resource "google_secret_manager_secret_iam_member" "reader" {
  for_each = {
    for pair in flatten([for name, readers in local.secrets : [for reader in readers : { name = name, reader = reader }]]) :
    "${pair.name} ${pair.reader}" => pair if contains(local.enabled_secret_readers, pair.reader)
  }
  secret_id = google_secret_manager_secret.app[each.value.name].id
  role      = "roles/secretmanager.secretAccessor"
  member    = local.secret_readers[each.value.reader]

  # 서비스와 Job은 이 권한 뒤에 만들어지므로 첫 버전도 그 전에 준비된다.
  depends_on = [google_secret_manager_secret_version.generated]
}
