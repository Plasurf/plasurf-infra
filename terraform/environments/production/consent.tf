# 운영자가 수동으로 실행하는 동의 문서 등록 Job. 문서 정보는 실행할 때 인자로 넘긴다.
resource "google_service_account" "consent" {
  count        = var.enable_consent_job ? 1 : 0
  account_id   = "plasurf-consent"
  display_name = "Plasurf consent job runtime"
  depends_on   = [google_project_service.api]
}

resource "google_storage_bucket_iam_member" "consent_read_legal" {
  count  = var.enable_consent_job ? 1 : 0
  bucket = google_storage_bucket.legal[0].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.consent[0].member
}

resource "google_cloud_run_v2_job" "consent" {
  count               = var.enable_consent_job ? 1 : 0
  name                = "plasurf-consent"
  location            = var.region
  deletion_protection = true

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.consent[0].email
      max_retries     = 0
      # 저장소 연결을 다시 시도하는 시간을 포함한다.
      timeout = "600s"

      containers {
        image = var.consent_image

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }

        env {
          name  = "LEGAL_BUCKET"
          value = google_storage_bucket.legal[0].name
        }
        env {
          name  = "DB_URL"
          value = "postgresql://${google_sql_database_instance.postgres[0].private_ip_address}:5432/${google_sql_database.plasurf[0].name}?sslmode=require"
        }
        env {
          name  = "DB_USERNAME"
          value = "plasurf_consent"
        }
        env {
          name = "DB_PASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.app["db-password-consent"].secret_id
              version = local.secret_versions["db-password-consent"]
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

  depends_on = [google_secret_manager_secret_iam_member.reader, google_storage_bucket_iam_member.consent_read_legal]
}

# 인자를 바꿔 실행하는 권한과 실행 결과를 보는 권한을 이 Job에만 준다.
resource "google_cloud_run_v2_job_iam_member" "consent_operator" {
  for_each = var.enable_consent_job ? {
    for pair in setproduct(var.consent_job_operators, ["roles/run.jobsExecutorWithOverrides", "roles/run.viewer"]) :
    "${pair[0]} ${pair[1]}" => { member = pair[0], role = pair[1] }
  } : {}
  name     = google_cloud_run_v2_job.consent[0].name
  location = google_cloud_run_v2_job.consent[0].location
  role     = each.value.role
  member   = each.value.member
}
