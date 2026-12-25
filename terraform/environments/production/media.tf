# 현재는 이미지와 애플리케이션 계약이 준비되기 전까지 비활성화한다.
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
    }
    vpc_access {
      network_interfaces {
        network    = google_compute_network.main.name
        subnetwork = google_compute_subnetwork.workloads["media"].name
      }
      egress = "PRIVATE_RANGES_ONLY"
    }
  }
  depends_on = [google_project_service.api]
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
