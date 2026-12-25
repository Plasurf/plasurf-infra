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

  depends_on = [google_project_service.api]
}

# 회원 웹의 익명 호출을 허용한다. 관리자 웹은 enable_admin_load_balancer를 켤 때 함께 허용한다.
resource "google_cloud_run_v2_service_iam_member" "web_public" {
  count    = var.enable_web_load_balancer ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.web["web"].name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
