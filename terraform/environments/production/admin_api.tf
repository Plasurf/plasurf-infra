# 관리자 API. 관리자 웹과 같은 도메인의 /api 아래에서 제공한다.
locals {
  admin_api_env = merge({
    DB_R2DBC_URL     = local.database_r2dbc_url
    DB_USERNAME      = "plasurf_admin"
    DB_POOL_MAX_SIZE = "4" # 최대 2대 기준 8개

    # 요청 출처 검증과 초대·재설정 메일의 링크에 함께 쓴다.
    ADMIN_ALLOWED_ORIGIN = "https://${var.admin_domain}"
    },
    # 발송기를 지정하지 않으면 메일 발송은 늘 실패로 기록된다.
    var.enable_admin_email ? { ADMIN_MAIL_SENDER = "resend" } : {},
  )

  admin_api_secret_env = merge({
    DB_PASSWORD                   = "db-password-admin"
    ADMIN_LOGIN_THROTTLE_HMAC_KEY = "admin-login-throttle-hmac-key"
    ADMIN_PASSWORD_RESET_HMAC_KEY = "admin-password-reset-hmac-key"
    },
    var.enable_admin_email ? { ADMIN_RESEND_API_KEY = "admin-resend-api-key" } : {},
  )
}

resource "google_service_account" "admin_api" {
  count        = var.enable_admin_api ? 1 : 0
  account_id   = "plasurf-admin-api"
  display_name = "Plasurf admin API runtime"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_service" "admin_api" {
  count    = var.enable_admin_api ? 1 : 0
  name     = "plasurf-admin-api"
  location = var.region

  # run.app으로 직접 들어오면 X-Forwarded-For를 위조할 수 있으므로 로드밸런서와 내부 요청만 받는다.
  ingress             = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  deletion_protection = true

  template {
    service_account = google_service_account.admin_api[0].email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    containers {
      image = var.admin_api_image

      ports {
        container_port = 8080
      }

      # CPU와 메모리는 초기 제안값이다. 운영 지표를 보고 조정한다.
      resources {
        limits = {
          cpu    = "1"
          memory = "1Gi"
        }
        # 비밀번호 재설정 메일을 응답 뒤에 보내므로 요청이 없을 때도 CPU를 할당한다.
        cpu_idle          = false
        startup_cpu_boost = true
      }

      dynamic "env" {
        for_each = local.admin_api_env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.admin_api_secret_env
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.app[env.value].secret_id
              version = local.secret_versions[env.value]
            }
          }
        }
      }
    }

    vpc_access {
      network_interfaces {
        network    = google_compute_network.main.name
        subnetwork = google_compute_subnetwork.workloads["admin"].name
      }
      egress = "PRIVATE_RANGES_ONLY"
    }
  }

  depends_on = [google_secret_manager_secret_iam_member.reader]
}

# 관리자 세션과 역할은 앱이 확인하므로 로드밸런서를 거친 익명 호출을 허용한다.
resource "google_cloud_run_v2_service_iam_member" "admin_api_public" {
  count    = var.enable_admin_load_balancer ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.admin_api[0].name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

resource "google_cloud_run_v2_service_iam_member" "admin_web_public" {
  count    = var.enable_admin_load_balancer ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.web["admin"].name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# 초대·재설정 화면의 일회용 토큰이 쿼리에 있으면 요청 로그에 남으므로 저장하지 않는다.
resource "google_logging_project_exclusion" "admin_link_token" {
  count       = var.enable_admin_web ? 1 : 0
  name        = "plasurf-admin-link-token"
  description = "관리자 초대·비밀번호 재설정 링크의 token 쿼리가 있는 요청 로그 제외"
  filter      = <<-EOT
    resource.type="cloud_run_revision"
    resource.labels.service_name="plasurf-admin-web"
    httpRequest.requestUrl=~"/(invitation|password-reset/confirm)/?[?](.*&)?token="
  EOT
  depends_on  = [google_project_service.api]
}
