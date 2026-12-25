# 현재 공개 가능한 회원 웹만 연결한다. 관리자 인증 경계와 API는 추후 추가한다.
resource "google_compute_region_network_endpoint_group" "web" {
  count                 = var.enable_web_load_balancer ? 1 : 0
  name                  = "plasurf-web-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = google_cloud_run_v2_service.web["web"].name
  }
}

resource "google_compute_backend_service" "web" {
  count                 = var.enable_web_load_balancer ? 1 : 0
  name                  = "plasurf-web-backend"
  protocol              = "HTTP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  backend {
    group = google_compute_region_network_endpoint_group.web[0].id
  }
}

resource "google_compute_global_address" "web" {
  count = var.enable_web_load_balancer ? 1 : 0
  name  = "plasurf-web-ip"
}

resource "google_compute_managed_ssl_certificate" "web" {
  count = var.enable_web_load_balancer ? 1 : 0
  name  = "plasurf-web-certificate"
  managed {
    domains = [var.web_domain]
  }
}

resource "google_compute_url_map" "web" {
  count           = var.enable_web_load_balancer ? 1 : 0
  name            = "plasurf-web-url-map"
  default_service = google_compute_backend_service.web[0].id
}

resource "google_compute_target_https_proxy" "web" {
  count            = var.enable_web_load_balancer ? 1 : 0
  name             = "plasurf-web-https"
  url_map          = google_compute_url_map.web[0].id
  ssl_certificates = [google_compute_managed_ssl_certificate.web[0].id]
}

resource "google_compute_global_forwarding_rule" "https" {
  count                 = var.enable_web_load_balancer ? 1 : 0
  name                  = "plasurf-https"
  ip_address            = google_compute_global_address.web[0].id
  ip_protocol           = "TCP"
  port_range            = "443"
  target                = google_compute_target_https_proxy.web[0].id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}

# HTTP 요청은 HTTPS로 전환한다.
resource "google_compute_url_map" "http_redirect" {
  count = var.enable_web_load_balancer ? 1 : 0
  name  = "plasurf-http-redirect"
  default_url_redirect {
    https_redirect = true
    strip_query    = false
  }
}

resource "google_compute_target_http_proxy" "http_redirect" {
  count   = var.enable_web_load_balancer ? 1 : 0
  name    = "plasurf-http-redirect"
  url_map = google_compute_url_map.http_redirect[0].id
}

resource "google_compute_global_forwarding_rule" "http" {
  count                 = var.enable_web_load_balancer ? 1 : 0
  name                  = "plasurf-http"
  ip_address            = google_compute_global_address.web[0].id
  ip_protocol           = "TCP"
  port_range            = "80"
  target                = google_compute_target_http_proxy.http_redirect[0].id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}
