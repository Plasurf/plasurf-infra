# 회원 API. 같은 이미지를 media-processor와 함께 쓰고 프로필로 실행 모드를 정한다.
locals {
  api_env = merge(local.metrics_env, {
    SPRING_PROFILES_ACTIVE = "api"
    DB_URL                 = local.database_jdbc_url
    DB_USERNAME            = "plasurf_member"
    # 최대 3대 기준 18개. DB 최대 연결 50개를 서비스별로 나눈 값이다.
    SPRING_DATASOURCE_HIKARI_MAXIMUM_POOL_SIZE = "6"

    PLASURF_ALLOWED_ORIGINS         = "https://${var.web_domain}"
    PLASURF_WEB_BASE_URL            = "https://${var.web_domain}"
    PLASURF_OAUTH_CALLBACK_BASE_URL = "https://${var.api_domain}"
    PLASURF_OAUTH_GOOGLE_CLIENT_ID  = var.oauth_google_client_id
    PLASURF_OAUTH_KAKAO_CLIENT_ID   = var.oauth_kakao_client_id
    PLASURF_OAUTH_NAVER_CLIENT_ID   = var.oauth_naver_client_id
    },
    # 발송기를 정하지 않으면 회원 메일 발송이 모두 실패한다.
    var.enable_api_email ? { PLASURF_MAIL_SENDER = "resend" } : {},
    # 버킷이 없으면 동의 문서 원문 조회만 503이다.
    var.enable_legal_bucket ? { PLASURF_STORAGE_LEGAL_BUCKET = google_storage_bucket.legal[0].name } : {},
    var.enable_media_processor ? {
      PLASURF_STORAGE_MEDIA_BUCKET   = google_storage_bucket.media[0].name
      PLASURF_STORAGE_UPLOADS_BUCKET = google_storage_bucket.uploads[0].name
    } : {},
    # 버킷이 없으면 사진이 있는 대상의 신고만 503이다.
    var.enable_evidence_bucket ? { PLASURF_STORAGE_EVIDENCE_BUCKET = google_storage_bucket.evidence[0].name } : {},
  )

  # 등록되지 않은 버전을 참조하면 배포가 실패하므로 소셜 로그인 비밀은 클라이언트 ID가 있을 때만 연결한다.
  api_secret_env = merge(
    {
      DB_PASSWORD                      = "db-password-member"
      PLASURF_ACCESS_TOKEN_SIGNING_KEY = "member-access-token-signing-key"
      PLASURF_EMAIL_CODE_HMAC_KEY      = "member-email-code-hmac-key"
      PLASURF_LOGIN_THROTTLE_HMAC_KEY  = "member-login-throttle-hmac-key"
      PLASURF_PASSWORD_RESET_HMAC_KEY  = "member-password-reset-hmac-key"
    },
    var.oauth_google_client_id != "" ? { PLASURF_OAUTH_GOOGLE_CLIENT_SECRET = "member-oauth-google-secret" } : {},
    var.oauth_kakao_client_id != "" ? { PLASURF_OAUTH_KAKAO_CLIENT_SECRET = "member-oauth-kakao-secret" } : {},
    var.oauth_naver_client_id != "" ? { PLASURF_OAUTH_NAVER_CLIENT_SECRET = "member-oauth-naver-secret" } : {},
    var.enable_api_email ? { PLASURF_RESEND_API_KEY = "member-resend-api-key" } : {},
    # 둘 중 하나만 있으면 회원 API가 시작하지 않으므로 함께 연결한다.
    var.enable_api_storage_signing ? {
      PLASURF_STORAGE_HMAC_ACCESS_ID = "member-storage-hmac-access-id"
      PLASURF_STORAGE_HMAC_SECRET    = "member-storage-hmac-secret"
    } : {},
  )
}

resource "google_service_account" "api" {
  count        = var.enable_api ? 1 : 0
  account_id   = "plasurf-api"
  display_name = "Plasurf member API runtime"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_service" "api" {
  count    = var.enable_api ? 1 : 0
  name     = "plasurf-api"
  location = var.region

  # run.app으로 직접 들어오면 X-Forwarded-For를 위조할 수 있으므로 로드밸런서와 내부 요청만 받는다.
  ingress             = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  deletion_protection = true

  # 회원 인증은 앱이 처리한다. 조직 정책이 allUsers 권한을 막으므로 도메인을 공개할 때 호출 권한 검사를 끈다.
  invoker_iam_disabled = var.enable_api_load_balancer

  template {
    service_account = google_service_account.api[0].email

    scaling {
      min_instance_count = 0
      max_instance_count = 3
    }

    containers {
      image = var.api_image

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
        for_each = local.api_env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.api_secret_env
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
        subnetwork = google_compute_subnetwork.workloads["member"].name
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

  depends_on = [
    google_project_iam_member.metrics_writer,
    google_secret_manager_secret_iam_member.reader,
    google_storage_bucket_iam_member.api_create_evidence,
    google_storage_bucket_iam_member.api_read_legal,
    google_storage_bucket_iam_member.api_read_media,
  ]
}

# 지도 영역과 중심 좌표가 쿼리에 있으면 요청 로그에 남으므로 저장하지 않는다. 요청 수와 응답 시간 지표는 그대로 집계된다.
resource "google_logging_project_exclusion" "api_coordinates" {
  count       = var.enable_api ? 1 : 0
  name        = "plasurf-api-coordinates"
  description = "회원 API의 지도 조회처럼 좌표 쿼리가 있는 요청 로그 제외"
  filter      = <<-EOT
    resource.type="cloud_run_revision"
    resource.labels.service_name="plasurf-api"
    httpRequest.requestUrl=~"[?&](south|west|north|east|centerLatitude|centerLongitude)="
  EOT
  depends_on  = [google_project_service.api]
}
