resource "google_sql_database_instance" "postgres" {
  count            = var.enable_database ? 1 : 0
  name             = "plasurf-postgres"
  region           = var.region
  database_version = "POSTGRES_18"

  # Terraform 및 Cloud SQL 양쪽에서 삭제 방지.
  deletion_protection = true

  settings {
    edition                     = "ENTERPRISE"
    tier                        = "db-g1-small"
    availability_type           = "ZONAL"
    disk_type                   = "PD_SSD"
    disk_size                   = 10
    disk_autoresize             = true
    deletion_protection_enabled = true

    ip_configuration {
      ipv4_enabled    = false
      private_network = google_compute_network.main.id
    }

    backup_configuration {
      enabled = true
      # 비워 두면 여러 나라에 걸친 멀티 리전에 저장된다. 회원 정보가 들어 있어 DB와 같은 리전에 둔다.
      location                       = var.region
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = 7
    }
  }

  depends_on = [google_service_networking_connection.private_services]
}

resource "google_sql_database" "plasurf" {
  count    = var.enable_database ? 1 : 0
  name     = "plasurf"
  instance = google_sql_database_instance.postgres[0].name
}

locals {
  # Cloud SQL 내부 IP로 암호화해 접속한다. 데이터베이스를 켠 구성에서만 사용한다.
  database_r2dbc_url = var.enable_database ? "r2dbc:postgresql://${google_sql_database_instance.postgres[0].private_ip_address}:5432/${google_sql_database.plasurf[0].name}?sslMode=require" : null
  database_jdbc_url  = var.enable_database ? "jdbc:postgresql://${google_sql_database_instance.postgres[0].private_ip_address}:5432/${google_sql_database.plasurf[0].name}?sslmode=require" : null
}
