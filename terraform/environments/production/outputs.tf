output "artifact_registry_repository" {
  value = google_artifact_registry_repository.images.id
}

output "web_ip_address" {
  description = "회원 웹·API와 관리자 도메인의 DNS A 레코드에 지정할 주소"
  value       = try(google_compute_global_address.web[0].address, null)
}

output "cloud_sql_private_ip" {
  value = try(google_sql_database_instance.postgres[0].private_ip_address, null)
}

output "cloud_run_urls" {
  value = { for name, service in google_cloud_run_v2_service.web : name => service.uri }
}

output "media_processor_url" {
  value = try(google_cloud_run_v2_service.media[0].uri, null)
}

output "dns_name_servers" {
  description = "Cloud DNS 영역에 할당된 네임서버. 이전 검증 후 가비아에 등록한다."
  value       = try(google_dns_managed_zone.public[0].name_servers, [])
}

output "api_url" {
  description = "회원 API의 Cloud Run 주소. 로드밸런서와 내부 요청만 받는다."
  value       = try(google_cloud_run_v2_service.api[0].uri, null)
}

output "admin_api_url" {
  description = "관리자 API의 Cloud Run 주소. 로드밸런서와 내부 요청만 받는다."
  value       = try(google_cloud_run_v2_service.admin_api[0].uri, null)
}

output "secret_ids" {
  description = "값을 직접 등록해야 하는 Secret Manager 항목"
  value       = sort([for secret in google_secret_manager_secret.app : secret.secret_id])
}

output "storage_signer_accounts" {
  description = "사진 서명용 HMAC 키를 발급할 서비스 계정. member는 회원 API, admin은 관리자 API에 쓴다."
  value       = { for api, account in google_service_account.storage_signer : api => account.email }
}

output "github_actions" {
  description = "이미지를 올리는 저장소마다 Actions 비밀값으로 등록할 값"
  value = var.enable_github_actions ? {
    GCP_WORKLOAD_IDENTITY_PROVIDER = google_iam_workload_identity_pool_provider.github[0].name
    GCP_IMAGE_PUSH_ACCOUNT         = google_service_account.image_push[0].email
    GCP_IMAGE_REPOSITORY           = "${google_artifact_registry_repository.images.location}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
  } : null
}

output "github_deploy_accounts" {
  description = "앱 저장소마다 GCP_DEPLOY_ACCOUNT 비밀값으로 등록할 배포 계정"
  value       = { for app, account in google_service_account.deploy : app => account.email }
}

output "github_migrate_account" {
  description = "plasurf-infra의 production 환경에 GCP_MIGRATE_ACCOUNT 비밀값으로 등록할 계정"
  value       = try(google_service_account.migrate_run[0].email, null)
}
