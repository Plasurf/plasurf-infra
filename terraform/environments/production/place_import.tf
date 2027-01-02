# 외부 장소 데이터의 원본과 상권정보 첫 적재 Job. 운영자가 preview와 apply를 차례로 직접 실행한다.
locals {
  # jobs/place-import/mapping.json의 배포본 기준일과 같은 폴더
  place_import_prefix = "semas/20260930"
}

# 다음 분기 데이터와 비교할 때까지 보관하므로 자동 삭제 규칙을 두지 않는다.
resource "google_storage_bucket" "imports" {
  count                       = var.enable_imports_bucket ? 1 : 0
  name                        = var.imports_bucket_name
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # 잘못 지운 입력과 실행 결과를 7일 안에 복구할 수 있게 한다.
  soft_delete_policy {
    retention_duration_seconds = 604800
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

# 입력을 올리고 결과를 읽는다. 이미 있는 파일은 덮어쓰거나 지울 수 없다.
resource "google_storage_bucket_iam_member" "imports_operator" {
  for_each = var.enable_imports_bucket ? {
    for pair in setproduct(var.place_import_operators, ["roles/storage.objectCreator", "roles/storage.objectViewer"]) :
    "${pair[0]} ${pair[1]}" => { member = pair[0], role = pair[1] }
  } : {}
  bucket = google_storage_bucket.imports[0].name
  role   = each.value.role
  member = each.value.member
}

resource "google_service_account" "place_import" {
  count        = var.enable_place_import_job ? 1 : 0
  account_id   = "plasurf-place-import"
  display_name = "Plasurf place import job runtime"
  depends_on   = [google_project_service.api]
}

# 이 배포본의 입력과 실행 결과만 읽는다.
resource "google_storage_bucket_iam_member" "place_import_read" {
  count  = var.enable_place_import_job ? 1 : 0
  bucket = google_storage_bucket.imports[0].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.place_import[0].member

  condition {
    title      = "semas_input_and_runs"
    expression = "resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.imports[0].name}/objects/${local.place_import_prefix}/\")"
  }
}

# 실행 결과를 새로 만들기만 한다. 입력은 바꿀 수 없다.
resource "google_storage_bucket_iam_member" "place_import_create_runs" {
  count  = var.enable_place_import_job ? 1 : 0
  bucket = google_storage_bucket.imports[0].name
  role   = "roles/storage.objectCreator"
  member = google_service_account.place_import[0].member

  condition {
    title      = "semas_runs"
    expression = "resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.imports[0].name}/objects/${local.place_import_prefix}/runs/\")"
  }
}

resource "google_cloud_run_v2_job" "place_import" {
  count    = var.enable_place_import_job ? 1 : 0
  name     = "plasurf-place-import"
  location = var.region
  # 첫 적재가 끝나면 지운다.
  deletion_protection = false

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.place_import[0].email
      # 실패하면 운영자가 결과를 보고 다시 실행한다. 이미 저장한 장소는 건너뛴다.
      max_retries = 0
      timeout     = "3600s"

      containers {
        image = var.place_import_image

        resources {
          limits = {
            cpu    = "1"
            memory = "2Gi"
          }
        }

        env {
          name  = "IMPORTS_BUCKET"
          value = google_storage_bucket.imports[0].name
        }
        env {
          name  = "TARGET_ENVIRONMENT"
          value = "production"
        }
        # 컨테이너 안에서는 실행 중인 이미지의 digest를 알 수 없어 따로 넘긴다.
        env {
          name  = "IMAGE_DIGEST"
          value = element(split("@", var.place_import_image), 1)
        }
        env {
          name  = "DB_URL"
          value = "postgresql://${google_sql_database_instance.postgres[0].private_ip_address}:5432/${google_sql_database.plasurf[0].name}?sslmode=require"
        }
        env {
          name  = "DB_USERNAME"
          value = "plasurf_import"
        }
        env {
          name = "DB_PASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.app["db-password-import"].secret_id
              version = local.secret_versions["db-password-import"]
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

  depends_on = [
    google_secret_manager_secret_iam_member.reader,
    google_storage_bucket_iam_member.place_import_read,
    google_storage_bucket_iam_member.place_import_create_runs,
  ]
}

# 인자를 바꿔 실행하는 권한과 실행 결과를 보는 권한을 이 Job에만 준다.
resource "google_cloud_run_v2_job_iam_member" "place_import_operator" {
  for_each = var.enable_place_import_job ? {
    for pair in setproduct(var.place_import_operators, ["roles/run.jobsExecutorWithOverrides", "roles/run.viewer"]) :
    "${pair[0]} ${pair[1]}" => { member = pair[0], role = pair[1] }
  } : {}
  name     = google_cloud_run_v2_job.place_import[0].name
  location = google_cloud_run_v2_job.place_import[0].location
  role     = each.value.role
  member   = each.value.member
}
