# 신고 증빙 사진의 사본. 회원 API가 신고를 접수할 때 media 버킷에서 복사하고 worker가 삭제 작업에 따라 지운다.
resource "google_storage_bucket" "evidence" {
  count = var.enable_evidence_bucket ? 1 : 0
  name  = var.evidence_bucket_name
  # media 버킷과 위치나 저장 등급이 다르면 복사가 나뉘어 접수 시한 10초를 넘길 수 있다.
  location                    = google_storage_bucket.media[0].location
  storage_class               = google_storage_bucket.media[0].storage_class
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # 삭제 작업이 끝나면 실제로 없어져야 보관 기한과 맞는다.
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  depends_on = [google_project_service.api]
}

# 회원 API는 복사만 한다. 만든 사본을 읽거나 바꾸거나 지울 수 없다.
resource "google_storage_bucket_iam_member" "api_read_media" {
  count  = var.enable_evidence_bucket && var.enable_api ? 1 : 0
  bucket = google_storage_bucket.media[0].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.api[0].member
}

resource "google_storage_bucket_iam_member" "api_create_evidence" {
  count  = var.enable_evidence_bucket && var.enable_api ? 1 : 0
  bucket = google_storage_bucket.evidence[0].name
  role   = "roles/storage.objectCreator"
  member = google_service_account.api[0].member
}

# 증빙 열람 URL 전용 서명 계정. 장소 사진용 서명 계정과 나누며 HMAC 키를 만들지 않는다.
resource "google_service_account" "evidence_signer" {
  count        = var.enable_evidence_bucket ? 1 : 0
  account_id   = "plasurf-evidence-signer"
  display_name = "Plasurf evidence URL signer"
  depends_on   = [google_project_service.api]
}

resource "google_storage_bucket_iam_member" "signer_read_evidence" {
  count  = var.enable_evidence_bucket ? 1 : 0
  bucket = google_storage_bucket.evidence[0].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.evidence_signer[0].member
}

# 기본 역할은 접근 토큰 발급까지 허용하므로 서명만 할 수 있는 역할을 쓴다.
resource "google_project_iam_custom_role" "blob_signer" {
  count       = var.enable_evidence_bucket ? 1 : 0
  role_id     = "plasurfBlobSigner"
  title       = "Plasurf blob signer"
  permissions = ["iam.serviceAccounts.signBlob"]
}

resource "google_service_account_iam_member" "admin_api_sign_evidence" {
  count              = var.enable_evidence_bucket && var.enable_admin_api ? 1 : 0
  service_account_id = google_service_account.evidence_signer[0].name
  role               = google_project_iam_custom_role.blob_signer[0].id
  member             = google_service_account.admin_api[0].member
}
