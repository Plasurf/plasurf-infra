# 앱 지표. 회원 API, 관리자 API, 이미지 처리기와 주기 작업이 Telemetry API로 보내 Cloud Monitoring에 쌓는다. 전송에 실패해도 앱은 정상 동작한다.
locals {
  metrics_env = {
    PLASURF_METRICS_ENABLED    = "true"
    PLASURF_METRICS_PROJECT_ID = var.project_id
    PLASURF_METRICS_LOCATION   = var.region
  }

  metrics_writers = merge(
    var.enable_api ? { api = google_service_account.api[0].member } : {},
    var.enable_admin_api ? { admin_api = google_service_account.admin_api[0].member } : {},
    var.enable_media_processor ? { media = google_service_account.media_runtime[0].member } : {},
    { for task, account in google_service_account.worker : "worker_${task}" => account.member },
  )
}

# 지표 쓰기만 허용한다. 로그와 추적 쓰기, 지표 읽기는 포함하지 않는다.
resource "google_project_iam_member" "metrics_writer" {
  for_each = local.metrics_writers
  project  = var.project_id
  role     = "roles/telemetry.metricsWriter"
  member   = each.value
}
