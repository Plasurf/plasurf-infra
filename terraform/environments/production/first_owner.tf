# 새 환경의 최초 OWNER를 초대하는 수동 실행 Job. 관리자 API와 같은 이미지에서 명령만 실행한다.
resource "google_service_account" "first_owner" {
  count        = var.enable_first_owner_job ? 1 : 0
  account_id   = "plasurf-first-owner"
  display_name = "Plasurf first owner job runtime"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_job" "first_owner" {
  count    = var.enable_first_owner_job ? 1 : 0
  name     = "plasurf-first-owner"
  location = var.region

  # 최초 가동을 마치면 enable_first_owner_job을 꺼서 지운다.
  deletion_protection = false

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.first_owner[0].email

      # 발송 실패나 접수 미확인은 운영자가 원인을 확인한 뒤 다시 실행한다.
      max_retries = 0
      timeout     = "300s"

      containers {
        image = var.admin_api_image

        # 운영자는 실행할 때 인자를 바꿀 수 없다. 재발급은 Terraform에서만 켠다.
        args = concat(["issue-first-owner"], var.first_owner_reissue ? ["--reissue"] : [])

        resources {
          limits = {
            cpu    = "1"
            memory = "1Gi"
          }
        }

        dynamic "env" {
          for_each = {
            DB_R2DBC_URL         = local.database_r2dbc_url
            DB_USERNAME          = "plasurf_admin"
            ADMIN_ALLOWED_ORIGIN = "https://${var.admin_domain}"
            ADMIN_MAIL_SENDER    = "resend"
          }
          content {
            name  = env.key
            value = env.value
          }
        }

        dynamic "env" {
          for_each = {
            DB_PASSWORD             = "db-password-admin"
            ADMIN_RESEND_API_KEY    = "admin-resend-api-key"
            ADMIN_FIRST_OWNER_EMAIL = "admin-first-owner-email"
          }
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
  }

  depends_on = [google_secret_manager_secret_iam_member.reader]
}

# 정해진 내용으로 실행하는 권한과 실행 결과를 보는 권한만 준다. 인자와 환경 변수는 바꿀 수 없다.
resource "google_cloud_run_v2_job_iam_member" "first_owner_operator" {
  for_each = var.enable_first_owner_job ? {
    for pair in setproduct(var.first_owner_job_operators, ["roles/run.invoker", "roles/run.viewer"]) :
    "${pair[0]} ${pair[1]}" => { member = pair[0], role = pair[1] }
  } : {}
  name     = google_cloud_run_v2_job.first_owner[0].name
  location = google_cloud_run_v2_job.first_owner[0].location
  role     = each.value.role
  member   = each.value.member
}
