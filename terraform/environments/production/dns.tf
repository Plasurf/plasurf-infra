# Cloud DNS 영역 생성만으로 등록 업체의 네임서버나 기존 트래픽은 변경되지 않는다.
resource "google_dns_managed_zone" "public" {
  count       = var.enable_cloud_dns ? 1 : 0
  name        = "plasurf-public"
  dns_name    = var.dns_zone_domain
  description = "Plasurf 공개 DNS 영역"
  visibility  = "public"

  # 이미 위임한 영역의 실수로 인한 제거를 막는다.
  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

# 기존 DNS 제공업체에서 확인한 레코드를 이전 전에 명시적으로 입력한다.
resource "google_dns_record_set" "existing" {
  for_each = var.enable_cloud_dns ? var.dns_existing_records : {}

  managed_zone = google_dns_managed_zone.public[0].name
  name         = each.value.name
  type         = each.value.type
  ttl          = each.value.ttl
  rrdatas      = each.value.rrdatas
}

# 웹 트래픽 전환은 독립적인 선택이다. 기존 A 레코드와 동시에 정의하지 않는다.
resource "google_dns_record_set" "web" {
  count        = var.enable_web_dns_record ? 1 : 0
  managed_zone = google_dns_managed_zone.public[0].name
  name         = "${var.web_domain}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_global_address.web[0].address]
}

resource "google_dns_record_set" "api" {
  count        = var.enable_api_dns_record ? 1 : 0
  managed_zone = google_dns_managed_zone.public[0].name
  name         = "${var.api_domain}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_global_address.web[0].address]
}

resource "google_dns_record_set" "admin" {
  count        = var.enable_admin_dns_record ? 1 : 0
  managed_zone = google_dns_managed_zone.public[0].name
  name         = "${var.admin_domain}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_global_address.web[0].address]
}
