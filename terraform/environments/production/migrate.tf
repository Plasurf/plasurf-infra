# DB 변경이 있을 때 앱 배포 전에 실행하는 Flyway Job. Terraform은 Job을 정의만 하고 실행하지 않는다.
locals {
  migrate_from_github = var.enable_github_actions && var.enable_migrate_job
}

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

  # 만든 뒤의 이미지는 migrate.yml이 바꾼다. 나머지는 그때 gcloud가 남기는 표시다.
  lifecycle {
    ignore_changes = [template[0].template[0].containers[0].image, template[0].labels, client, client_version]
  }

  depends_on = [google_secret_manager_secret_iam_member.reader, google_sql_database.plasurf]
}

# GitHub Actions에서 Job의 이미지를 바꾸고 실행하는 계정. 앱 배포 계정에는 이 권한을 주지 않는다.
resource "google_service_account" "migrate_run" {
  count        = local.migrate_from_github ? 1 : 0
  account_id   = "plasurf-migrate-run"
  display_name = "Plasurf migrate job run from GitHub Actions"
  depends_on   = [google_project_service.api]
}

# 이 저장소의 production 환경 작업만 쓴다. 승인과 main 제한은 그 환경의 GitHub 설정이 맡는다.
resource "google_service_account_iam_member" "migrate_run_github" {
  count              = local.migrate_from_github ? 1 : 0
  service_account_id = google_service_account.migrate_run[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/${google_iam_workload_identity_pool.github[0].name}/subject/repo:Plasurf@${local.github_owner_id}/plasurf-infra@1490004446:environment:production"
}

resource "google_cloud_run_v2_job_iam_member" "migrate_run" {
  count    = local.migrate_from_github ? 1 : 0
  location = var.region
  name     = google_cloud_run_v2_job.migrate[0].name
  role     = "roles/run.developer"
  member   = google_service_account.migrate_run[0].member
}

# 이미지를 바꿀 때 Job의 실행 계정을 그대로 지정하는 데 필요하다.
resource "google_service_account_iam_member" "migrate_run_runtime" {
  count              = local.migrate_from_github ? 1 : 0
  service_account_id = google_service_account.migrate[0].name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.migrate_run[0].member
}

resource "google_artifact_registry_repository_iam_member" "migrate_run" {
  count      = local.migrate_from_github ? 1 : 0
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.reader"
  member     = google_service_account.migrate_run[0].member
}
