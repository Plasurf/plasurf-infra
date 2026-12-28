# GitHub Actions가 앱을 배포하는 계정. 앱마다 따로 두어 다른 앱의 서비스를 바꿀 수 없게 한다.
# 서비스를 만들 때 함께 생기며, 이후의 이미지 버전은 앱 저장소의 배포 워크플로가 관리한다.
locals {
  # GitHub 저장소 ID. 저장소 이름은 바뀌거나 재사용될 수 있어 ID까지 확인한다.
  app_repository_ids = {
    plasurf-api       = "1489303513"
    plasurf-admin-api = "1492542498"
    plasurf-web       = "1483085719"
    plasurf-admin-web = "1490015735"
  }

  # 배포할 앱(저장소와 서비스 이름이 같다)의 서비스와 실행 계정
  deploy_apps = var.enable_github_actions ? merge(
    var.enable_api ? { plasurf-api = {
      service = google_cloud_run_v2_service.api[0].name
      runtime = google_service_account.api[0].name
    } } : {},
    var.enable_admin_api ? { plasurf-admin-api = {
      service = google_cloud_run_v2_service.admin_api[0].name
      runtime = google_service_account.admin_api[0].name
    } } : {},
    var.enable_web ? { plasurf-web = {
      service = google_cloud_run_v2_service.web["web"].name
      runtime = google_service_account.web["web"].name
    } } : {},
    var.enable_admin_web ? { plasurf-admin-web = {
      service = google_cloud_run_v2_service.web["admin"].name
      runtime = google_service_account.web["admin"].name
    } } : {},
  ) : {}
}

resource "google_service_account" "deploy" {
  for_each     = local.deploy_apps
  account_id   = "${each.key}-deploy"
  display_name = "${each.key} deploy from GitHub Actions"
  depends_on   = [google_project_service.api]
}

# 해당 저장소의 production 환경 작업만 배포 계정을 쓴다. 승인과 v* 태그 제한은 그 환경의 GitHub 설정이 맡는다.
resource "google_service_account_iam_member" "deploy_github" {
  for_each           = local.deploy_apps
  service_account_id = google_service_account.deploy[each.key].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/${google_iam_workload_identity_pool.github[0].name}/subject/repo:Plasurf@${local.github_owner_id}/${each.key}@${local.app_repository_ids[each.key]}:environment:production"
}

resource "google_cloud_run_v2_service_iam_member" "deploy" {
  for_each = local.deploy_apps
  location = var.region
  name     = each.value.service
  role     = "roles/run.developer"
  member   = google_service_account.deploy[each.key].member
}

# 새 리비전을 기존 실행 계정으로 띄우는 데 필요하다. 다른 앱의 실행 계정은 쓸 수 없다.
resource "google_service_account_iam_member" "deploy_runtime" {
  for_each           = local.deploy_apps
  service_account_id = each.value.runtime
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.deploy[each.key].member
}

resource "google_artifact_registry_repository_iam_member" "deploy" {
  for_each   = local.deploy_apps
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.reader"
  member     = google_service_account.deploy[each.key].member
}

# 이미지 처리기는 회원 API와 같은 이미지를 쓰므로 회원 API의 배포 계정이 함께 배포한다.
locals {
  deploy_media = contains(keys(local.deploy_apps), "plasurf-api") && var.enable_media_processor
}

resource "google_cloud_run_v2_service_iam_member" "deploy_media" {
  count    = local.deploy_media ? 1 : 0
  location = var.region
  name     = google_cloud_run_v2_service.media[0].name
  role     = "roles/run.developer"
  member   = google_service_account.deploy["plasurf-api"].member
}

resource "google_service_account_iam_member" "deploy_media_runtime" {
  count              = local.deploy_media ? 1 : 0
  service_account_id = google_service_account.media_runtime[0].name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.deploy["plasurf-api"].member
}
