# 회원 웹과 회원 API를 도메인으로 나눈다. 관리자 경로는 추후 추가한다.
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

resource "google_compute_region_network_endpoint_group" "api" {
  count                 = var.enable_api_load_balancer ? 1 : 0
  name                  = "plasurf-api-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = google_cloud_run_v2_service.api[0].name
  }
}

resource "google_compute_backend_service" "api" {
  count                 = var.enable_api_load_balancer ? 1 : 0
  name                  = "plasurf-api-backend"
  protocol              = "HTTP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  backend {
    group = google_compute_region_network_endpoint_group.api[0].id
  }
}

# 도메인을 바꾸면 인증서가 교체되므로, 회원 웹 인증서에 더하지 않고 따로 둔다.
resource "google_compute_managed_ssl_certificate" "api" {
  count = var.enable_api_load_balancer ? 1 : 0
  name  = "plasurf-api-certificate"
  managed {
    domains = [var.api_domain]
  }
}

resource "google_compute_url_map" "web" {
  count           = var.enable_web_load_balancer ? 1 : 0
  name            = "plasurf-web-url-map"
  default_service = google_compute_backend_service.web[0].id

  dynamic "host_rule" {
    for_each = google_compute_backend_service.api
    content {
      hosts        = [var.api_domain]
      path_matcher = "api"
    }
  }

  dynamic "path_matcher" {
    for_each = google_compute_backend_service.api
    content {
      name            = "api"
      default_service = path_matcher.value.id
    }
  }
}

resource "google_compute_target_https_proxy" "web" {
  count   = var.enable_web_load_balancer ? 1 : 0
  name    = "plasurf-web-https"
  url_map = google_compute_url_map.web[0].id
  ssl_certificates = concat(
    google_compute_managed_ssl_certificate.web[*].id,
    google_compute_managed_ssl_certificate.api[*].id,
  )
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
