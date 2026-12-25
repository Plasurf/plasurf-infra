resource "google_compute_network" "main" {
  name                    = "plasurf-vpc"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.api]
}

# 각 범위는 제안값이다. 다른 네트워크와의 충돌 및 IP 사용량을 적용 전 검토한다.
resource "google_compute_subnetwork" "workloads" {
  for_each = {
    member = "10.10.0.0/24"
    admin  = "10.10.1.0/24"
    worker = "10.10.2.0/24"
    media  = "10.10.3.0/24"
  }

  name                     = "plasurf-${each.key}"
  ip_cidr_range            = each.value
  region                   = var.region
  network                  = google_compute_network.main.id
  private_ip_google_access = true
}

# Private Services Access에서 사용하는 주소 블록은 서브넷이 아니다.
resource "google_compute_global_address" "private_services" {
  count         = var.enable_database ? 1 : 0
  name          = "plasurf-private-services"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
  network       = google_compute_network.main.id
}

resource "google_service_networking_connection" "private_services" {
  count                   = var.enable_database ? 1 : 0
  network                 = google_compute_network.main.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services[0].name]
  depends_on              = [google_project_service.api]
}
