output "artifact_registry_repository" {
  value = google_artifact_registry_repository.images.id
}

output "web_ip_address" {
  description = "회원 도메인의 DNS A 레코드에 지정할 주소"
  value       = try(google_compute_global_address.web[0].address, null)
}

output "cloud_sql_private_ip" {
  value = try(google_sql_database_instance.postgres[0].private_ip_address, null)
}

output "cloud_run_urls" {
  value = { for name, service in google_cloud_run_v2_service.web : name => service.uri }
}

output "media_processor_url" {
  value = try(google_cloud_run_v2_service.media[0].uri, null)
}

output "dns_name_servers" {
  description = "Cloud DNS 영역에 할당된 네임서버. 이전 검증 후 가비아에 등록한다."
  value       = try(google_dns_managed_zone.public[0].name_servers, [])
}
