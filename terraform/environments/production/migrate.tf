# 배포 직전에 실행하는 Flyway Job. Terraform은 Job을 정의만 하고 실행하지 않는다.
resource "google_service_account" "migrate" {
  count        = var.enable_migrate_job ? 1 : 0
  account_id   = "plasurf-migrate"
  display_name = "Plasurf migrate job runtime"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_job" "migrate" {
  count               = var.enable_migrate_job ? 1 : 0
  name                = "plasurf-migrate"
  location            = var.region
  deletion_protection = true

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.migrate[0].email

      # 실패하면 자동으로 다시 실행하지 않고 원인을 확인한다.
      max_retries = 0
      timeout     = "1800s"

      containers {
        image = var.migrate_image

        resources {
          limits = {
            cpu    = "1"
            memory = "1Gi"
          }
        }

        env {
          name  = "FLYWAY_URL"
          value = local.database_jdbc_url
        }
        env {
          name  = "FLYWAY_USER"
          value = "plasurf_migrate"
        }
        # 시작 직후 VPC 연결이 늦어질 수 있어 접속을 다시 시도한다.
        env {
          name  = "FLYWAY_CONNECT_RETRIES"
          value = "5"
        }
        env {
          name = "FLYWAY_PASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.app["db-password-migrate"].secret_id
              version = local.secret_versions["db-password-migrate"]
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

  depends_on = [google_secret_manager_secret_iam_member.reader, google_sql_database.plasurf]
}
