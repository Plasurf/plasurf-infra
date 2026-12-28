# 주기 작업. 이미지 하나를 작업마다 다른 Job으로 실행한다. 지금은 감사 이벤트 전송만 있다.
resource "google_service_account" "worker_audit" {
  count        = var.enable_worker_audit_job ? 1 : 0
  account_id   = "plasurf-worker-audit"
  display_name = "Plasurf audit worker runtime"
  depends_on   = [google_project_service.api]
}

# 만들기만 허용한다. 저장한 기록을 읽거나 바꾸거나 지울 수 없다.
resource "google_storage_bucket_iam_member" "worker_create_audit" {
  count  = var.enable_worker_audit_job ? 1 : 0
  bucket = google_storage_bucket.audit[0].name
  role   = "roles/storage.objectCreator"
  member = google_service_account.worker_audit[0].member
}

resource "google_cloud_run_v2_job" "worker_audit" {
  count               = var.enable_worker_audit_job ? 1 : 0
  name                = "plasurf-worker-audit"
  location            = var.region
  deletion_protection = true

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.worker_audit[0].email
      # 남은 이벤트는 다음 일정이 처리하므로 바로 다시 실행하지 않는다.
      max_retries = 0
      # 실행 주기 5분과 audit.py의 점유 시간 5분보다 짧아야 한다.
      timeout = "240s"

      containers {
        image = var.worker_image
        args  = ["audit"]

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }

        env {
          name  = "AUDIT_BUCKET"
          value = google_storage_bucket.audit[0].name
        }
        env {
          name  = "DB_URL"
          value = "postgresql://${google_sql_database_instance.postgres[0].private_ip_address}:5432/${google_sql_database.plasurf[0].name}?sslmode=require"
        }
        env {
          name  = "DB_USERNAME"
          value = "plasurf_worker"
        }
        env {
          name = "DB_PASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.app["db-password-worker"].secret_id
              version = local.secret_versions["db-password-worker"]
            }
          }
        }
      }

      vpc_access {
        network_interfaces {
          network    = google_compute_network.main.name
          subnetwork = google_compute_subnetwork.workloads["worker"].name
        }
        egress = "PRIVATE_RANGES_ONLY"
      }
    }
  }

  depends_on = [google_secret_manager_secret_iam_member.reader, google_storage_bucket_iam_member.worker_create_audit]
}

# 일정에 따라 Job을 시작하는 계정. 인자와 환경 변수는 바꿀 수 없다.
resource "google_service_account" "scheduler" {
  count        = var.enable_worker_audit_job ? 1 : 0
  account_id   = "plasurf-scheduler"
  display_name = "Plasurf worker schedule"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_job_iam_member" "scheduler_worker_audit" {
  count    = var.enable_worker_audit_job ? 1 : 0
  name     = google_cloud_run_v2_job.worker_audit[0].name
  location = google_cloud_run_v2_job.worker_audit[0].location
  role     = "roles/run.invoker"
  member   = google_service_account.scheduler[0].member
}

resource "google_cloud_scheduler_job" "worker_audit" {
  count            = var.enable_worker_audit_job ? 1 : 0
  name             = "plasurf-worker-audit"
  region           = var.region
  schedule         = "*/5 * * * *"
  time_zone        = "Asia/Seoul"
  attempt_deadline = "30s"

  # 시작하지 못하면 다음 주기를 기다린다.
  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/jobs/${google_cloud_run_v2_job.worker_audit[0].name}:run"

    oauth_token {
      service_account_email = google_service_account.scheduler[0].email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_project_service.api, google_cloud_run_v2_job_iam_member.scheduler_worker_audit]
}
