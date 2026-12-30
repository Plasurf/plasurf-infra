# 관리자 API. 관리자 웹과 같은 도메인의 /api 아래에서 제공한다.
locals {
  admin_api_env = merge({
    DB_R2DBC_URL     = local.database_r2dbc_url
    DB_USERNAME      = "plasurf_admin"
    DB_POOL_MAX_SIZE = "4" # 최대 2대 기준 8개

    # 요청 출처 검증과 초대·재설정 메일의 링크에 함께 쓴다.
    ADMIN_ALLOWED_ORIGIN = "https://${var.admin_domain}"

    # 앱 지표. 켰는데 프로젝트나 리전이 없으면 앱이 시작하지 않는다.
    ADMIN_METRICS_ENABLED    = "true"
    ADMIN_METRICS_PROJECT_ID = var.project_id
    ADMIN_METRICS_LOCATION   = var.region
    },
    # 발송기를 지정하지 않으면 메일 발송은 늘 실패로 기록된다.
    var.enable_admin_email ? { ADMIN_MAIL_SENDER = "resend" } : {},
    var.enable_media_processor ? {
      ADMIN_STORAGE_MEDIA_BUCKET   = google_storage_bucket.media[0].name
      ADMIN_STORAGE_UPLOADS_BUCKET = google_storage_bucket.uploads[0].name
    } : {},
    # 둘 다 없으면 증빙 사진 열람만 실패한다. 서명 계정만 있으면 앱이 시작하지 않는다.
    var.enable_evidence_bucket ? {
      ADMIN_STORAGE_EVIDENCE_BUCKET         = google_storage_bucket.evidence[0].name
      ADMIN_STORAGE_EVIDENCE_SIGNER_ACCOUNT = google_service_account.evidence_signer[0].email
    } : {},
  )

  admin_api_secret_env = merge({
    DB_PASSWORD                   = "db-password-admin"
    ADMIN_LOGIN_THROTTLE_HMAC_KEY = "admin-login-throttle-hmac-key"
    ADMIN_PASSWORD_RESET_HMAC_KEY = "admin-password-reset-hmac-key"
    },
    var.enable_admin_email ? { ADMIN_RESEND_API_KEY = "admin-resend-api-key" } : {},
    var.enable_admin_api_storage_signing ? {
      ADMIN_STORAGE_HMAC_ACCESS_ID = "admin-storage-hmac-access-id"
      ADMIN_STORAGE_HMAC_SECRET    = "admin-storage-hmac-secret"
    } : {},
    # 장소의 행정구역을 조회하는 SGIS 인증 정보
    var.enable_admin_sgis ? {
      ADMIN_SGIS_CONSUMER_KEY    = "admin-sgis-consumer-key"
      ADMIN_SGIS_CONSUMER_SECRET = "admin-sgis-consumer-secret"
    } : {},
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

  # 관리자 세션과 역할은 앱이 확인한다. 조직 정책이 allUsers 권한을 막으므로 도메인을 공개할 때 호출 권한 검사를 끈다.
  invoker_iam_disabled = var.enable_admin_load_balancer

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

  # 이미지와 트래픽은 앱 저장소의 배포 워크플로와 롤백이 바꾼다. gcloud가 남기는 표시도 되돌리지 않는다.
  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
      template[0].labels,
      traffic,
      client,
      client_version,
    ]
  }

  depends_on = [google_project_iam_member.metrics_writer, google_secret_manager_secret_iam_member.reader]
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
