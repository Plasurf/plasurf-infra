locals {
  web_services = merge(
    var.enable_web ? { web = var.web_image } : {},
    var.enable_admin_web ? { admin = var.admin_web_image } : {}
  )
}

resource "google_service_account" "web" {
  for_each     = local.web_services
  account_id   = "plasurf-${each.key}-web"
  display_name = "Plasurf ${each.key} web runtime"
  depends_on   = [google_project_service.api]
}

resource "google_cloud_run_v2_service" "web" {
  for_each = local.web_services
  name     = each.key == "web" ? "plasurf-web" : "plasurf-admin-web"
  location = var.region

  # 외부 트래픽은 로드밸런서를 통해서만 들어온다.
  ingress             = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  deletion_protection = true

  # 도메인을 공개할 때만 익명 호출을 허용한다. 조직 정책이 allUsers 권한을 막으므로 호출 권한 검사를 끈다.
  invoker_iam_disabled = each.key == "web" ? var.enable_web_load_balancer : var.enable_admin_load_balancer

  template {
    service_account = google_service_account.web[each.key].email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    containers {
      image = each.value
    }
  }

  # 이미지와 트래픽은 앱 저장소의 배포 워크플로와 롤백이 바꾼다. gcloud가 남기는 표시도 되돌리지 않는다.
  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
      template[0].labels,
      traffic,
      client,
      client_version,
    ]
  }

  depends_on = [google_project_service.api]
}
