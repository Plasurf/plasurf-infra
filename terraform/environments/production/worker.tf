# 주기 작업. 이미지 하나를 작업마다 다른 Job, 계정, 일정으로 실행한다.
locals {
  workers = {
    for task, worker in {
      audit = {
        enabled  = var.enable_worker_audit_job
        schedule = "*/15 * * * *"
        env      = { AUDIT_BUCKET = one(google_storage_bucket.audit[*].name) }
      }
      media = {
        enabled  = var.enable_worker_media_job
        schedule = "*/30 * * * *"
        env = merge(
          {
            MEDIA_BUCKET   = one(google_storage_bucket.media[*].name)
            UPLOADS_BUCKET = one(google_storage_bucket.uploads[*].name)
          },
          var.enable_evidence_bucket ? { EVIDENCE_BUCKET = google_storage_bucket.evidence[0].name } : {},
        )
      }
      expire = {
        enabled  = var.enable_worker_expire_job
        schedule = "0 4 * * *"
        env      = var.enable_evidence_bucket ? { EVIDENCE_BUCKET = google_storage_bucket.evidence[0].name } : {}
      }
      metrics = {
        enabled  = var.enable_worker_metrics_job
        schedule = "*/15 * * * *"
        env      = {}
      }
      purge = {
        enabled  = var.enable_worker_purge_job
        schedule = "0 * * * *"
        env      = {}
      }
      sgis = {
        enabled = var.enable_worker_sgis_job
        # 직접 실행해 시험한 뒤에 일정을 켠다.
        schedule = var.enable_worker_sgis_schedule ? "*/${var.worker_sgis_interval_minutes} * * * *" : null
        env      = { SGIS_DAILY_CAP = tostring(var.worker_sgis_daily_cap) }
        # 하루 호출 한도가 키 단위라 관리자 API와 같은 키를 쓴다.
        secrets = { SGIS_CONSUMER_KEY = "admin-sgis-consumer-key", SGIS_CONSUMER_SECRET = "admin-sgis-consumer-secret" }
      }
    } : task => worker if worker.enabled
  }
  scheduled_workers = { for task, worker in local.workers : task => worker if worker.schedule != null }
}

resource "google_service_account" "worker" {
  for_each     = local.workers
  account_id   = "plasurf-worker-${each.key}"
  display_name = "Plasurf ${each.key} worker runtime"
  depends_on   = [google_project_service.api]
}

# 만들기만 허용한다. 저장한 기록을 읽거나 바꾸거나 지울 수 없다.
resource "google_storage_bucket_iam_member" "worker_create_audit" {
  count  = var.enable_worker_audit_job ? 1 : 0
  bucket = google_storage_bucket.audit[0].name
  role   = "roles/storage.objectCreator"
  member = google_service_account.worker["audit"].member
}

# 삭제할 때 필요한 권한만 준다. 목록 조회는 버킷이 있는지 확인하는 데 쓰며, 파일 내용은 읽거나 바꿀 수 없다.
resource "google_project_iam_custom_role" "object_deleter" {
  count       = var.enable_worker_media_job ? 1 : 0
  role_id     = "plasurfObjectDeleter"
  title       = "Plasurf object deleter"
  permissions = ["storage.objects.delete", "storage.objects.list"]
}

resource "google_storage_bucket_iam_member" "worker_delete_media" {
  for_each = merge(
    var.enable_worker_media_job ? { media = google_storage_bucket.media[0].name, uploads = google_storage_bucket.uploads[0].name } : {},
    var.enable_worker_media_job && var.enable_evidence_bucket ? { evidence = google_storage_bucket.evidence[0].name } : {},
  )
  bucket = each.value
  role   = google_project_iam_custom_role.object_deleter[0].id
  member = google_service_account.worker["media"].member
}

# 연결되지 않은 증빙 사본을 찾을 목록만 본다. 삭제는 media 작업이 한다.
resource "google_project_iam_custom_role" "object_lister" {
  count       = var.enable_evidence_bucket ? 1 : 0
  role_id     = "plasurfObjectLister"
  title       = "Plasurf object lister"
  permissions = ["storage.objects.list"]
}

resource "google_storage_bucket_iam_member" "worker_list_evidence" {
  count  = var.enable_evidence_bucket ? 1 : 0
  bucket = google_storage_bucket.evidence[0].name
  role   = google_project_iam_custom_role.object_lister[0].id
  member = google_service_account.worker["expire"].member
}

resource "google_cloud_run_v2_job" "worker" {
  for_each            = local.workers
  name                = "plasurf-worker-${each.key}"
  location            = var.region
  deletion_protection = true

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.worker[each.key].email
      # 남은 건은 다음 일정이 처리하므로 바로 다시 실행하지 않는다.
      max_retries = 0
      # 가장 짧은 실행 주기 5분(SGIS 첫 적재)과 common.py의 점유 시간 5분보다 짧아야 한다.
      timeout = "240s"

      containers {
        image = var.worker_image
        args  = [each.key]

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }

        dynamic "env" {
          for_each = merge(local.metrics_env, each.value.env)
          content {
            name  = env.key
            value = env.value
          }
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
        dynamic "env" {
          for_each = try(each.value.secrets, {})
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
          subnetwork = google_compute_subnetwork.workloads["worker"].name
        }
        egress = "PRIVATE_RANGES_ONLY"
      }
    }
  }

  depends_on = [google_secret_manager_secret_iam_member.reader, google_storage_bucket_iam_member.worker_create_audit, google_storage_bucket_iam_member.worker_delete_media, google_storage_bucket_iam_member.worker_list_evidence, google_project_iam_member.metrics_writer]
}

# 일정에 따라 Job을 시작하는 계정. 인자와 환경 변수는 바꿀 수 없다.
resource "google_service_account" "scheduler" {
  count        = length(local.scheduled_workers) > 0 ? 1 : 0
  account_id   = "plasurf-scheduler"
  display_name = "Plasurf worker schedule"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_job_iam_member" "scheduler_worker" {
  for_each = local.scheduled_workers
  name     = google_cloud_run_v2_job.worker[each.key].name
  location = var.region
  role     = "roles/run.invoker"
  member   = google_service_account.scheduler[0].member
}

resource "google_cloud_scheduler_job" "worker" {
  for_each         = local.scheduled_workers
  name             = "plasurf-worker-${each.key}"
  region           = var.region
  schedule         = each.value.schedule
  time_zone        = "Asia/Seoul"
  attempt_deadline = "30s"

  # 시작하지 못하면 다음 주기를 기다린다.
  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/jobs/${google_cloud_run_v2_job.worker[each.key].name}:run"

    oauth_token {
      service_account_email = google_service_account.scheduler[0].email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_project_service.api, google_cloud_run_v2_job_iam_member.scheduler_worker]
}
