# 동의 문서 원문. 운영자가 {consent_code}/{version}.md로 올리고 회원 API와 등록 Job이 읽는다.
resource "google_storage_bucket" "legal" {
  count                       = var.enable_legal_bucket ? 1 : 0
  name                        = var.legal_bucket_name
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # 잘못 지우거나 덮어쓴 원문을 7일 안에 복구할 수 있게 한다.
  soft_delete_policy {
    retention_duration_seconds = 604800
  }

  # 동의 기록이 참조하는 동안 원문을 유지해야 한다.
  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

# 목록 권한이 없으면 없는 파일도 404가 아닌 403이 되므로 조회와 목록을 모두 허용하는 역할을 쓴다.
resource "google_storage_bucket_iam_member" "api_read_legal" {
  count  = var.enable_legal_bucket && var.enable_api ? 1 : 0
  bucket = google_storage_bucket.legal[0].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.api[0].member
}
