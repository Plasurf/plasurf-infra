# 회원 웹, 회원 API, 관리자 도메인을 나눈다. 관리자 도메인은 /api만 관리자 API로 보낸다.
# 회원 웹과 관리자 도메인은 따로 켤 수 있고, 주소와 프록시는 함께 쓴다.
locals {
  enable_load_balancer = var.enable_web_load_balancer || var.enable_admin_load_balancer
}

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
  count = local.enable_load_balancer ? 1 : 0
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

# 관리자 도메인의 두 서비스. 키는 관리자 웹과 관리자 API를 구분한다.
locals {
  admin_backends = var.enable_admin_load_balancer ? {
    web = google_cloud_run_v2_service.web["admin"].name
    api = google_cloud_run_v2_service.admin_api[0].name
  } : {}
}

resource "google_compute_region_network_endpoint_group" "admin" {
  for_each              = local.admin_backends
  name                  = "plasurf-admin-${each.key}-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = each.value
  }
}

resource "google_compute_backend_service" "admin" {
  for_each              = local.admin_backends
  name                  = "plasurf-admin-${each.key}-backend"
  protocol              = "HTTP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  backend {
    group = google_compute_region_network_endpoint_group.admin[each.key].id
  }
}

resource "google_compute_managed_ssl_certificate" "admin" {
  count = var.enable_admin_load_balancer ? 1 : 0
  name  = "plasurf-admin-certificate"
  managed {
    domains = [var.admin_domain]
  }
}

resource "google_compute_url_map" "web" {
  count           = local.enable_load_balancer ? 1 : 0
  name            = "plasurf-web-url-map"
  default_service = one(google_compute_backend_service.web[*].id)

  # 회원 웹을 열기 전에는 관리자 도메인이 아닌 요청을 보낼 서비스가 없다.
  # 회원 웹을 연 뒤 브라우저에 남지 않도록 임시 이동으로 응답한다.
  dynamic "default_url_redirect" {
    for_each = var.enable_web_load_balancer ? [] : [1]
    content {
      host_redirect          = var.admin_domain
      path_redirect          = "/"
      https_redirect         = true
      redirect_response_code = "FOUND"
      strip_query            = true
    }
  }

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

  dynamic "host_rule" {
    for_each = var.enable_admin_load_balancer ? [1] : []
    content {
      hosts        = [var.admin_domain]
      path_matcher = "admin"
    }
  }

  dynamic "path_matcher" {
    for_each = var.enable_admin_load_balancer ? [1] : []
    content {
      name            = "admin"
      default_service = google_compute_backend_service.admin["web"].id

      path_rule {
        paths   = ["/api", "/api/*"]
        service = google_compute_backend_service.admin["api"].id
      }
    }
  }
}

resource "google_compute_target_https_proxy" "web" {
  count   = local.enable_load_balancer ? 1 : 0
  name    = "plasurf-web-https"
  url_map = google_compute_url_map.web[0].id
  ssl_certificates = concat(
    google_compute_managed_ssl_certificate.web[*].id,
    google_compute_managed_ssl_certificate.api[*].id,
    google_compute_managed_ssl_certificate.admin[*].id,
  )
}

resource "google_compute_global_forwarding_rule" "https" {
  count                 = local.enable_load_balancer ? 1 : 0
  name                  = "plasurf-https"
  ip_address            = google_compute_global_address.web[0].id
  ip_protocol           = "TCP"
  port_range            = "443"
  target                = google_compute_target_https_proxy.web[0].id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}

# HTTP 요청은 HTTPS로 전환한다.
resource "google_compute_url_map" "http_redirect" {
  count = local.enable_load_balancer ? 1 : 0
  name  = "plasurf-http-redirect"
  default_url_redirect {
    https_redirect = true
    strip_query    = false
  }
}

resource "google_compute_target_http_proxy" "http_redirect" {
  count   = local.enable_load_balancer ? 1 : 0
  name    = "plasurf-http-redirect"
  url_map = google_compute_url_map.http_redirect[0].id
}

resource "google_compute_global_forwarding_rule" "http" {
  count                 = local.enable_load_balancer ? 1 : 0
  name                  = "plasurf-http"
  ip_address            = google_compute_global_address.web[0].id
  ip_protocol           = "TCP"
  port_range            = "80"
  target                = google_compute_target_http_proxy.http_redirect[0].id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}
