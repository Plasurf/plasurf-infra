project_id = "REPLACE_WITH_GCP_PROJECT_ID"
region     = "asia-northeast3"

# 실제 배포 준비가 된 항목만 활성화한다.
enable_web               = false
enable_admin_web         = false
enable_web_load_balancer = false
enable_database          = false
enable_media_processor   = false
enable_cloud_dns         = false
enable_web_dns_record    = false

# web_image             = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/web:TAG"
# admin_web_image       = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/admin-web:TAG"
# media_processor_image = "asia-northeast3-docker.pkg.dev/PROJECT_ID/plasurf-images/media-processor:TAG"
# uploads_bucket_name   = "GLOBALLY_UNIQUE_UPLOADS_BUCKET"
# media_bucket_name     = "GLOBALLY_UNIQUE_MEDIA_BUCKET"

# 예시일 뿐이다. 기존 DNS 제공업체에서 확인한 실제 값만 입력한다.
# dns_existing_records = {
#   mail = {
#     name    = "plasurf.com."
#     type    = "MX"
#     ttl     = 300
#     rrdatas = ["10 mail.example.com."]
#   }
# }
