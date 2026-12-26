# 회원 API와 관리자 API가 만드는 사진 열람·업로드 서명 URL의 HMAC 키 전용 계정. 서비스 실행에는 쓰지 않는다.
# 한쪽 키가 새거나 교체할 때 다른 쪽에 영향이 없도록 API마다 나눈다.
# 서명 URL은 이 계정의 권한으로 열리므로 필요한 두 권한만 준다.
# 키를 Terraform으로 만들면 비밀값이 상태에 남으므로 직접 만들어 Secret Manager에 등록한다.
resource "google_service_account" "storage_signer" {
  for_each = var.enable_media_processor ? {
    member = "plasurf-storage-signer"
    admin  = "plasurf-admin-storage-signer"
  } : {}
  account_id   = each.value
  display_name = "Plasurf ${each.key} storage URL signer"
  depends_on   = [google_project_service.api]
}

resource "google_storage_bucket_iam_member" "signer_read_media" {
  for_each = google_service_account.storage_signer
  bucket   = google_storage_bucket.media[0].name
  role     = "roles/storage.objectViewer"
  member   = each.value.member
}

# 생성만 할 수 있어 이미 올라온 원본을 덮어쓰거나 지우지 못한다.
resource "google_storage_bucket_iam_member" "signer_create_uploads" {
  for_each = google_service_account.storage_signer
  bucket   = google_storage_bucket.uploads[0].name
  role     = "roles/storage.objectCreator"
  member   = each.value.member
}
