# 감사 이벤트를 1년 이상 보관하는 버킷. worker가 만들기만 하고 운영자가 읽는다.
resource "google_storage_bucket" "audit" {
  count                       = var.enable_audit_bucket ? 1 : 0
  name                        = var.audit_bucket_name
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  soft_delete_policy {
    retention_duration_seconds = 0
  }

  # 윤년에도 1년을 채우도록 366일로 둔다. 되돌릴 수 없는 잠금은 동작을 확인한 뒤 따로 적용한다.
  retention_policy {
    retention_period = 31622400
  }

  lifecycle_rule {
    condition {
      age = 366
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

resource "google_storage_bucket_iam_member" "audit_viewer" {
  for_each = var.enable_audit_bucket ? var.audit_bucket_viewers : []
  bucket   = google_storage_bucket.audit[0].name
  role     = "roles/storage.objectViewer"
  member   = each.value
}
