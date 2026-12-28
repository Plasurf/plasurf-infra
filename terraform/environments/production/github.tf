# GitHub Actions가 장기 키 없이 이미지를 올리도록 GitHub의 OIDC 토큰을 신뢰한다.
locals {
  # 저장소 이름은 바뀌거나 재사용될 수 있어 바뀌지 않는 조직 ID(Plasurf)로 확인한다.
  github_owner_id = "277665445"

  # 이미지를 올릴 수 있는 워크플로 파일과 브랜치. PR에서 실행되면 @ 뒤가 달라져 거절된다.
  # 앱 저장소에서 파일 이름이나 기준 브랜치를 바꾸면 여기도 바꾼다.
  image_push_workflows = toset([
    "Plasurf/plasurf-infra/.github/workflows/ci.yml@refs/heads/main",
    "Plasurf/plasurf-api/.github/workflows/image.yml@refs/heads/main",
    # 회원 API가 main 기준으로 옮기는 동안만 유지한다. main의 첫 업로드를 확인한 뒤 지운다.
    "Plasurf/plasurf-api/.github/workflows/image.yml@refs/heads/dev",
    "Plasurf/plasurf-admin-api/.github/workflows/image.yml@refs/heads/main",
    "Plasurf/plasurf-web/.github/workflows/image.yml@refs/heads/main",
    "Plasurf/plasurf-admin-web/.github/workflows/image.yml@refs/heads/main",
  ])
}

resource "google_iam_workload_identity_pool" "github" {
  count                     = var.enable_github_actions ? 1 : 0
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.api]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  count                              = var.enable_github_actions ? 1 : 0
  workload_identity_pool_id          = google_iam_workload_identity_pool.github[0].workload_identity_pool_id
  workload_identity_pool_provider_id = "plasurf"
  display_name                       = "Plasurf GitHub organization"

  attribute_mapping = {
    "google.subject"         = "assertion.sub"
    "attribute.workflow_ref" = "assertion.workflow_ref"
  }
  attribute_condition = "assertion.repository_owner_id == '${local.github_owner_id}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# 이미지 업로드만 하는 계정. 배포나 Terraform 적용에는 쓰지 않는다.
resource "google_service_account" "image_push" {
  count        = var.enable_github_actions ? 1 : 0
  account_id   = "plasurf-image-push"
  display_name = "Plasurf image push from GitHub Actions"
  depends_on   = [google_project_service.api]
}

resource "google_service_account_iam_member" "image_push_github" {
  for_each           = var.enable_github_actions ? local.image_push_workflows : []
  service_account_id = google_service_account.image_push[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github[0].name}/attribute.workflow_ref/${each.value}"
}

resource "google_artifact_registry_repository_iam_member" "image_push" {
  count      = var.enable_github_actions ? 1 : 0
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.writer"
  member     = google_service_account.image_push[0].member
}
