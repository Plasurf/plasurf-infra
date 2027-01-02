# 앱별 배포 계정과 배포된 이미지 유지. production.tftest.hcl과 상태를 나누려고 파일을 분리했다.
# 가짜 provider로 실행하므로 GCP 계정이 필요 없고 실제 리소스를 만들지 않는다.
mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      member = "serviceAccount:x@test-project.iam.gserviceaccount.com"
      email  = "x@test-project.iam.gserviceaccount.com"
      name   = "projects/test-project/serviceAccounts/x@test-project.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_iam_workload_identity_pool" {
    defaults = { name = "projects/1/locations/global/workloadIdentityPools/github" }
  }
  mock_resource "google_compute_network" {
    defaults = { id = "projects/test-project/global/networks/plasurf-vpc" }
  }
  mock_resource "google_sql_database_instance" {
    defaults = { private_ip_address = "10.0.0.3" }
  }
}
mock_provider "google-beta" {}
mock_provider "google" {
  alias = "billing"
}

variables {
  project_id      = "test-project"
  web_image       = "web:1"
  api_image       = "api:1"
  migrate_image   = "migrate:1"
  admin_web_image = "admin-web:1"
  admin_api_image = "admin-api:1"

  media_processor_image = "api:1"
  uploads_bucket_name   = "uploads-x"
  media_bucket_name     = "media-x"
}

run "deploy_accounts_follow_services" {
  command = plan
  variables {
    enable_github_actions = true
    enable_web            = true
  }
  assert {
    condition     = keys(google_service_account.deploy) == ["plasurf-web"]
    error_message = "켜지 않은 앱의 배포 계정 생성"
  }
}

run "no_deploy_account_without_github" {
  command = plan
  variables { enable_web = true }
  assert {
    condition     = length(google_service_account.deploy) == 0
    error_message = "GitHub 연결 없이 배포 계정 생성"
  }
}

run "no_migrate_account_without_github" {
  command = plan
  variables {
    enable_database    = true
    enable_migrate_job = true
  }
  assert {
    condition     = length(google_service_account.migrate_run) == 0 && length(google_cloud_run_v2_job.migrate) == 1
    error_message = "GitHub 연결 없이 마이그레이션 실행 계정 생성"
  }
}

run "no_migrate_account_without_job" {
  command = plan
  variables { enable_github_actions = true }
  assert {
    condition     = length(google_service_account.migrate_run) == 0
    error_message = "Job 없이 마이그레이션 실행 계정 생성"
  }
}

run "no_media_deploy_without_api" {
  command = plan
  variables {
    enable_github_actions  = true
    enable_database        = true
    enable_web             = true
    enable_media_processor = true
  }
  assert {
    condition     = length(google_cloud_run_v2_service_iam_member.deploy_media) == 0 && length(google_service_account_iam_member.deploy_media_runtime) == 0
    error_message = "회원 API 없이 이미지 처리기 배포 권한 생성"
  }
}

run "no_media_deploy_without_media" {
  command = plan
  variables {
    enable_github_actions = true
    enable_database       = true
    enable_api            = true
  }
  assert {
    condition     = length(google_cloud_run_v2_service_iam_member.deploy_media) == 0 && length(google_service_account_iam_member.deploy_media_runtime) == 0
    error_message = "이미지 처리기 없이 배포 권한 생성"
  }
}

run "deploy_accounts" {
  command = apply
  variables {
    enable_github_actions = true
    enable_database       = true
    enable_migrate_job    = true
    enable_api            = true
    enable_admin_api      = true
    enable_web            = true
    enable_admin_web      = true

    enable_media_processor = true
  }
  override_resource {
    target = google_service_account.media_runtime[0]
    values = {
      name   = "projects/test-project/serviceAccounts/media-processor@test-project.iam.gserviceaccount.com"
      email  = "media-processor@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:media-processor@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.deploy["plasurf-api"]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-api-deploy@test-project.iam.gserviceaccount.com"
      email  = "plasurf-api-deploy@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-api-deploy@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.api[0]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-api@test-project.iam.gserviceaccount.com"
      email  = "plasurf-api@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-api@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.admin_api[0]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-admin-api@test-project.iam.gserviceaccount.com"
      email  = "plasurf-admin-api@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-admin-api@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.web["web"]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-web@test-project.iam.gserviceaccount.com"
      email  = "plasurf-web@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-web@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.web["admin"]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-admin-web@test-project.iam.gserviceaccount.com"
      email  = "plasurf-admin-web@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-admin-web@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.migrate[0]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-migrate@test-project.iam.gserviceaccount.com"
      email  = "plasurf-migrate@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-migrate@test-project.iam.gserviceaccount.com"
    }
  }
  override_resource {
    target = google_service_account.migrate_run[0]
    values = {
      name   = "projects/test-project/serviceAccounts/plasurf-migrate-run@test-project.iam.gserviceaccount.com"
      email  = "plasurf-migrate-run@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:plasurf-migrate-run@test-project.iam.gserviceaccount.com"
    }
  }
  assert {
    condition = { for app, m in google_service_account_iam_member.deploy_github : app => m.member } == {
      plasurf-api       = "principal://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/subject/repo:Plasurf@277665445/plasurf-api@1489303513:environment:production"
      plasurf-admin-api = "principal://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/subject/repo:Plasurf@277665445/plasurf-admin-api@1492542498:environment:production"
      plasurf-web       = "principal://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/subject/repo:Plasurf@277665445/plasurf-web@1483085719:environment:production"
      plasurf-admin-web = "principal://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/subject/repo:Plasurf@277665445/plasurf-admin-web@1490015735:environment:production"
    }
    error_message = "production 환경이 아닌 작업이나 다른 저장소 허용"
  }
  assert {
    condition     = alltrue([for app, m in google_cloud_run_v2_service_iam_member.deploy : m.name == app && m.role == "roles/run.developer"]) && length(google_cloud_run_v2_service_iam_member.deploy) == 4
    error_message = "다른 앱의 서비스 변경 가능"
  }
  assert {
    condition     = alltrue([for app, m in google_service_account_iam_member.deploy_runtime : m.service_account_id == "projects/test-project/serviceAccounts/${app}@test-project.iam.gserviceaccount.com" && m.role == "roles/iam.serviceAccountUser"]) && length(google_service_account_iam_member.deploy_runtime) == 4
    error_message = "다른 앱의 실행 계정 사용 가능"
  }
  assert {
    condition = { for k, m in google_project_iam_member.metrics_writer : k => [m.project, m.role, m.member] } == {
      admin_api = ["test-project", "roles/telemetry.metricsWriter", "serviceAccount:plasurf-admin-api@test-project.iam.gserviceaccount.com"]
      api       = ["test-project", "roles/telemetry.metricsWriter", google_service_account.api[0].member]
      media     = ["test-project", "roles/telemetry.metricsWriter", "serviceAccount:media-processor@test-project.iam.gserviceaccount.com"]
    }
    error_message = "실행 계정별 지표 쓰기 권한"
  }
  # 위의 두 검사가 앱마다 자기 서비스와 실행 계정만 허용하므로, 이미지 처리기 권한은 아래 두 개뿐이다.
  assert {
    condition     = [for m in google_cloud_run_v2_service_iam_member.deploy_media : [m.name, m.role, m.member]] == [["media-processor", "roles/run.developer", "serviceAccount:plasurf-api-deploy@test-project.iam.gserviceaccount.com"]]
    error_message = "회원 API의 배포 계정만 이미지 처리기를 배포해야 함"
  }
  assert {
    condition     = [for m in google_service_account_iam_member.deploy_media_runtime : [m.service_account_id, m.role, m.member]] == [["projects/test-project/serviceAccounts/media-processor@test-project.iam.gserviceaccount.com", "roles/iam.serviceAccountUser", "serviceAccount:plasurf-api-deploy@test-project.iam.gserviceaccount.com"]]
    error_message = "이미지 처리기의 실행 계정 사용 권한"
  }
  assert {
    condition     = alltrue([for m in google_artifact_registry_repository_iam_member.deploy : m.role == "roles/artifactregistry.reader"])
    error_message = "배포 계정의 이미지 권한"
  }
  assert {
    condition     = google_service_account_iam_member.migrate_run_github[0].member == "principal://iam.googleapis.com/projects/1/locations/global/workloadIdentityPools/github/subject/repo:Plasurf@277665445/plasurf-infra@1490004446:environment:production" && google_service_account_iam_member.migrate_run_github[0].service_account_id == google_service_account.migrate_run[0].name
    error_message = "plasurf-infra의 production 환경이 아닌 작업에 마이그레이션 허용"
  }
  assert {
    condition     = google_cloud_run_v2_job_iam_member.migrate_run[0].name == "plasurf-migrate" && google_cloud_run_v2_job_iam_member.migrate_run[0].role == "roles/run.developer" && google_cloud_run_v2_job_iam_member.migrate_run[0].member == google_service_account.migrate_run[0].member
    error_message = "마이그레이션 Job 실행 권한"
  }
  assert {
    condition     = google_service_account_iam_member.migrate_run_runtime[0].service_account_id == google_service_account.migrate[0].name && google_service_account_iam_member.migrate_run_runtime[0].role == "roles/iam.serviceAccountUser" && google_artifact_registry_repository_iam_member.migrate_run[0].role == "roles/artifactregistry.reader"
    error_message = "마이그레이션 실행 계정이 다른 계정이나 이미지 쓰기 권한을 가짐"
  }
}

# 앞 실행에서 만든 서비스에 다른 이미지를 지정해도 바뀌지 않아야 한다.
run "deployed_images_kept" {
  command = plan
  variables {
    enable_github_actions = true
    enable_database       = true
    enable_migrate_job    = true
    enable_api            = true
    enable_admin_api      = true
    enable_web            = true
    enable_admin_web      = true
    migrate_image         = "migrate:2"
    web_image             = "web:2"
    admin_web_image       = "admin-web:2"
    api_image             = "api:2"
    admin_api_image       = "admin-api:2"

    enable_media_processor = true
    media_processor_image  = "api:2"
  }
  assert {
    condition     = [google_cloud_run_v2_service.web["web"].template[0].containers[0].image, google_cloud_run_v2_service.web["admin"].template[0].containers[0].image, google_cloud_run_v2_service.api[0].template[0].containers[0].image, google_cloud_run_v2_service.admin_api[0].template[0].containers[0].image, google_cloud_run_v2_service.media[0].template[0].containers[0].image] == ["web:1", "admin-web:1", "api:1", "admin-api:1", "api:1"]
    error_message = "배포된 이미지를 되돌림"
  }
  assert {
    condition     = google_cloud_run_v2_job.migrate[0].template[0].template[0].containers[0].image == "migrate:1"
    error_message = "마이그레이션 이미지를 되돌림"
  }
}
