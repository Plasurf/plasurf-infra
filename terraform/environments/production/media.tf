# 업로드한 원본을 변환하는 이미지 처리기. 회원 API와 같은 이미지를 mediaprocessor 프로필로 실행한다.
locals {
  # DB 연결은 앱이 인스턴스당 2개로 제한한다. 최대 2대 기준 4개다.
  media_env = var.enable_media_processor ? merge(local.metrics_env, {
    SPRING_PROFILES_ACTIVE         = "mediaprocessor"
    DB_URL                         = local.database_jdbc_url
    DB_USERNAME                    = "plasurf_media"
    PLASURF_STORAGE_UPLOADS_BUCKET = google_storage_bucket.uploads[0].name
    PLASURF_STORAGE_MEDIA_BUCKET   = google_storage_bucket.media[0].name
  }) : {}
}

resource "google_service_account" "media_runtime" {
  count        = var.enable_media_processor ? 1 : 0
  account_id   = "media-processor"
  display_name = "Media processor runtime"
  depends_on   = [google_project_service.api]
}

resource "google_service_account" "media_push" {
  count        = var.enable_media_processor ? 1 : 0
  account_id   = "media-pubsub-invoker"
  display_name = "Media Pub/Sub push invoker"
  depends_on   = [google_project_service.api]
}

resource "google_storage_bucket" "uploads" {
  count                       = var.enable_media_processor ? 1 : 0
  name                        = var.uploads_bucket_name
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  # 삭제 작업에서 빠진 원본을 정리하는 안전망.
  lifecycle_rule {
    condition {
      age = 2
    }
    action {
      type = "Delete"
    }
  }

  # 회원·관리자 웹이 서명 URL로 원본을 직접 올린다.
  cors {
    origin          = var.upload_cors_origins
    method          = ["PUT"]
    response_header = ["Content-Type", "x-goog-content-length-range"]
    max_age_seconds = 600
  }
  depends_on = [google_project_service.api]
}

resource "google_storage_bucket" "media" {
  count                       = var.enable_media_processor ? 1 : 0
  name                        = var.media_bucket_name
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  # 웹이 fetch로 받는 사진은 API의 302를 거치며 Origin이 null이 되어 출처를 지정하면 막힌다. 접근은 서명 URL로 제한한다.
  cors {
    origin          = ["*"]
    method          = ["GET"]
    response_header = ["Content-Type"]
    max_age_seconds = 600
  }
  depends_on = [google_project_service.api]
}

resource "google_storage_bucket_iam_member" "media_read_uploads" {
  count  = var.enable_media_processor ? 1 : 0
  bucket = google_storage_bucket.uploads[0].name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.media_runtime[0].email}"
}

# 재시도할 때 같은 키에 다시 저장하려면 생성과 함께 삭제 권한이 필요하다.
resource "google_storage_bucket_iam_member" "media_write_output" {
  count  = var.enable_media_processor ? 1 : 0
  bucket = google_storage_bucket.media[0].name
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${google_service_account.media_runtime[0].email}"
}

resource "google_cloud_run_v2_service" "media" {
  count                = var.enable_media_processor ? 1 : 0
  name                 = "media-processor"
  location             = var.region
  ingress              = "INGRESS_TRAFFIC_INTERNAL_ONLY"
  invoker_iam_disabled = false
  deletion_protection  = true

  template {
    service_account = google_service_account.media_runtime[0].email

    # 큰 이미지를 한 번에 하나씩 처리한다. 제한 시간은 처리 상한 60초와 확인 기한 90초 사이에 둔다.
    max_instance_request_concurrency = 1
    timeout                          = "75s"

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }
    containers {
      image = var.media_processor_image
      resources {
        limits = {
          cpu    = "1"
          memory = "2Gi"
        }
      }

      dynamic "env" {
        for_each = local.media_env
        content {
          name  = env.key
          value = env.value
        }
      }
      env {
        name = "DB_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.app["db-password-media"].secret_id
            version = local.secret_versions["db-password-media"]
          }
        }
      }
    }
    vpc_access {
      network_interfaces {
        network    = google_compute_network.main.name
        subnetwork = google_compute_subnetwork.workloads["media"].name
      }
      egress = "PRIVATE_RANGES_ONLY"
    }
  }

  # 이미지와 트래픽은 회원 API 저장소의 배포 워크플로와 롤백이 바꾼다. gcloud가 남기는 표시도 되돌리지 않는다.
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
    google_storage_bucket_iam_member.media_read_uploads,
    google_storage_bucket_iam_member.media_write_output,
  ]
}

resource "google_cloud_run_v2_service_iam_member" "media_invoker" {
  count    = var.enable_media_processor ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.media[0].name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.media_push[0].email}"
}

resource "google_project_service_identity" "pubsub" {
  provider   = google-beta
  count      = var.enable_media_processor ? 1 : 0
  project    = var.project_id
  service    = "pubsub.googleapis.com"
  depends_on = [google_project_service.api]
}

resource "google_service_account_iam_member" "pubsub_token" {
  count              = var.enable_media_processor ? 1 : 0
  service_account_id = google_service_account.media_push[0].name
  role               = "roles/iam.serviceAccountOpenIdTokenCreator"
  member             = "serviceAccount:${google_project_service_identity.pubsub[0].email}"
}

resource "google_pubsub_topic" "media_uploads" {
  count      = var.enable_media_processor ? 1 : 0
  name       = "media-uploads"
  depends_on = [google_project_service.api]
}

resource "google_pubsub_subscription" "media_push" {
  count = var.enable_media_processor ? 1 : 0
  name  = "media-processor-push"
  topic = google_pubsub_topic.media_uploads[0].id

  # 처리 1회 최대 60초에 응답 여유를 더해 처리 중 재전송을 막는다.
  ack_deadline_seconds = 90

  # 한동안 메시지가 없어도 구독이 자동 삭제되지 않게 한다.
  expiration_policy {
    ttl = ""
  }

  # 없으면 실패한 알림이 바로 다시 와서 인스턴스를 계속 차지한다. 전체 처리 시한 5분 안에 여러 번 시도하도록 짧게 둔다.
  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "60s"
  }

  push_config {
    push_endpoint = "${google_cloud_run_v2_service.media[0].uri}${var.media_push_path}"
    oidc_token {
      service_account_email = google_service_account.media_push[0].email
      audience              = google_cloud_run_v2_service.media[0].uri
    }
    attributes = { x-goog-version = "v1" }
  }
  depends_on = [google_cloud_run_v2_service_iam_member.media_invoker, google_service_account_iam_member.pubsub_token]
}

data "google_storage_project_service_account" "gcs" {
  count      = var.enable_media_processor ? 1 : 0
  project    = var.project_id
  depends_on = [google_project_service.api]
}

resource "google_pubsub_topic_iam_member" "storage_publisher" {
  count  = var.enable_media_processor ? 1 : 0
  topic  = google_pubsub_topic.media_uploads[0].name
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${data.google_storage_project_service_account.gcs[0].email_address}"
}

resource "google_storage_notification" "media_uploads" {
  count          = var.enable_media_processor ? 1 : 0
  bucket         = google_storage_bucket.uploads[0].name
  topic          = google_pubsub_topic.media_uploads[0].id
  payload_format = "JSON_API_V1"
  event_types    = ["OBJECT_FINALIZE"]
  # 구독이 준비되기 전에 알림이 발행되는 것을 피한다.
  depends_on = [google_pubsub_topic_iam_member.storage_publisher, google_pubsub_subscription.media_push]
}
