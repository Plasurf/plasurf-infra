variable "project_id" {
  description = "운영 GCP 프로젝트 ID"
  type        = string
}

variable "region" {
  description = "운영 리전"
  type        = string
  default     = "asia-northeast3"
}

variable "enable_github_actions" {
  description = "GitHub Actions의 이미지 업로드 허용 여부"
  type        = bool
  default     = false
}

variable "enable_database" {
  description = "Cloud SQL과 사설 서비스 연결 생성 여부"
  type        = bool
  default     = false
}

variable "enable_web" {
  description = "회원 웹 Cloud Run 서비스 생성 여부"
  type        = bool
  default     = false
}

variable "enable_admin_web" {
  description = "관리자 웹 Cloud Run 서비스 생성 여부. enable_admin_load_balancer를 켜기 전에는 익명 호출을 허용하지 않는다."
  type        = bool
  default     = false
}

variable "enable_web_load_balancer" {
  description = "회원 웹 HTTPS 로드밸런서 생성 여부"
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_web_load_balancer || var.enable_web
    error_message = "회원 웹 로드밸런서는 enable_web이 필요합니다."
  }
}

variable "web_domain" {
  description = "회원 웹 도메인"
  type        = string
  default     = "plasurf.com"
}

variable "enable_cloud_dns" {
  description = "Cloud DNS 공개 영역 생성 여부. 가비아의 네임서버는 별도로 변경한다."
  type        = bool
  default     = false
}

variable "dns_zone_domain" {
  description = "Cloud DNS에서 관리할 공개 영역의 DNS 이름. 끝에 점을 포함한다."
  type        = string
  default     = "plasurf.com."
  validation {
    condition     = endswith(var.dns_zone_domain, ".") && length(var.dns_zone_domain) > 1
    error_message = "dns_zone_domain은 끝에 점이 있는 도메인 이름이어야 합니다."
  }
}

variable "enable_web_dns_record" {
  description = "Cloud DNS의 회원 웹 A 레코드를 로드밸런서 IP로 연결한다. DNS 이전과 별도로 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_web_dns_record || (var.enable_cloud_dns && var.enable_web_load_balancer && ("${var.web_domain}." == var.dns_zone_domain || endswith("${var.web_domain}.", ".${var.dns_zone_domain}")))
    error_message = "회원 웹 DNS 연결에는 Cloud DNS, 회원 웹 로드밸런서, 영역 안에 속한 웹 도메인이 필요합니다."
  }
}

variable "dns_existing_records" {
  description = "이전할 기존 DNS 레코드 집합. 키는 Terraform 관리용 이름이며 name은 끝에 점을 포함한 전체 도메인이다."
  type = map(object({
    name    = string
    type    = string
    ttl     = number
    rrdatas = list(string)
  }))
  default = {}
  validation {
    condition = alltrue([
      for record in values(var.dns_existing_records) :
      endswith(record.name, ".") && (record.name == var.dns_zone_domain || endswith(record.name, ".${var.dns_zone_domain}")) && record.type == upper(record.type) && record.type != "SOA" && !(record.name == var.dns_zone_domain && record.type == "NS") && record.ttl > 0 && length(record.rrdatas) > 0
    ])
    error_message = "레코드는 영역에 속한 FQDN, 양수 TTL, 비어 있지 않은 값을 사용해야 하며 영역 루트 NS와 SOA는 Cloud DNS가 관리합니다."
  }
  validation {
    condition     = length(distinct([for record in values(var.dns_existing_records) : "${lower(record.name)}|${upper(record.type)}"])) == length(var.dns_existing_records)
    error_message = "같은 이름과 타입의 레코드는 하나의 레코드 집합으로 정의해야 합니다."
  }
  validation {
    condition = !var.enable_web_dns_record || alltrue([
      for record in values(var.dns_existing_records) :
      !(record.name == "${var.web_domain}." && record.type == "A")
    ])
    error_message = "회원 웹 A 레코드를 자동 생성할 때 기존 레코드 목록에 같은 A 레코드를 넣을 수 없습니다."
  }
  validation {
    condition = !var.enable_api_dns_record || alltrue([
      for record in values(var.dns_existing_records) :
      !(record.name == "${var.api_domain}." && contains(["A", "CNAME"], record.type))
    ])
    error_message = "회원 API A 레코드를 자동 생성할 때 기존 레코드 목록에 같은 이름의 A 또는 CNAME 레코드를 넣을 수 없습니다."
  }
  validation {
    condition = !var.enable_admin_dns_record || alltrue([
      for record in values(var.dns_existing_records) :
      !(record.name == "${var.admin_domain}." && contains(["A", "CNAME"], record.type))
    ])
    error_message = "관리자 A 레코드를 자동 생성할 때 기존 레코드 목록에 같은 이름의 A 또는 CNAME 레코드를 넣을 수 없습니다."
  }
  validation {
    condition     = var.enable_cloud_dns || length(var.dns_existing_records) == 0
    error_message = "기존 DNS 레코드를 지정하려면 Cloud DNS 영역을 활성화해야 합니다."
  }
}

variable "web_image" {
  description = "회원 웹 서비스를 처음 만들 때 쓸 이미지 URI. 이후에는 앱 저장소가 배포한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_web || trimspace(var.web_image) != ""
    error_message = "회원 웹을 활성화하려면 web_image를 지정하세요."
  }
}

variable "admin_web_image" {
  description = "관리자 웹 서비스를 처음 만들 때 쓸 이미지 URI. 이후에는 앱 저장소가 배포한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_admin_web || trimspace(var.admin_web_image) != ""
    error_message = "관리자 웹을 활성화하려면 admin_web_image를 지정하세요."
  }
}

variable "enable_media_processor" {
  description = "media-processor와 Pub/Sub 푸시 연결 생성 여부"
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_media_processor || var.enable_database
    error_message = "media-processor를 활성화하려면 enable_database가 필요합니다."
  }
}

variable "media_processor_image" {
  description = "media-processor를 처음 만들 때 쓸 이미지 URI. 회원 API와 같은 api 이미지를 쓴다. 이후에는 앱 저장소가 배포한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_media_processor || trimspace(var.media_processor_image) != ""
    error_message = "media-processor 이미지가 필요합니다."
  }
}

variable "uploads_bucket_name" {
  description = "미디어 원본 업로드 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_media_processor || trimspace(var.uploads_bucket_name) != ""
    error_message = "media-processor 활성화 시 uploads_bucket_name이 필요합니다."
  }
}

variable "media_bucket_name" {
  description = "변환된 미디어 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_media_processor || (trimspace(var.media_bucket_name) != "" && var.media_bucket_name != var.uploads_bucket_name)
    error_message = "서로 다른 media 및 uploads 버킷 이름이 필요합니다."
  }
}

variable "enable_api_storage_signing" {
  description = "회원 API의 사진 서명 키 연결 여부. 서명 계정의 HMAC 키를 만들어 member-storage-hmac-* 두 항목에 등록한 뒤 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_api_storage_signing || (var.enable_api && var.enable_media_processor)
    error_message = "사진 서명 키를 연결하려면 enable_api와 enable_media_processor가 필요합니다."
  }
}

variable "enable_admin_api_storage_signing" {
  description = "관리자 API의 사진 서명 키 연결 여부. 관리자용 서명 계정의 HMAC 키를 만들어 admin-storage-hmac-* 두 항목에 등록한 뒤 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_api_storage_signing || (var.enable_admin_api && var.enable_media_processor)
    error_message = "관리자 API에 사진 서명 키를 연결하려면 enable_admin_api와 enable_media_processor가 필요합니다."
  }
}

variable "enable_admin_sgis" {
  description = "관리자 API의 SGIS 인증 정보 연결 여부. admin-sgis-consumer-* 두 항목을 등록한 뒤 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_sgis || var.enable_admin_api
    error_message = "SGIS 인증 정보를 연결하려면 enable_admin_api가 필요합니다."
  }
}

variable "enable_legal_bucket" {
  description = "동의 문서 원문 버킷 생성 여부. 회원 API를 켜면 읽기 권한과 버킷 이름도 연결한다."
  type        = bool
  default     = false
}

variable "legal_bucket_name" {
  description = "동의 문서 원문 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_legal_bucket || (trimspace(var.legal_bucket_name) != "" && !contains([var.uploads_bucket_name, var.media_bucket_name], var.legal_bucket_name))
    error_message = "legal 버킷을 활성화하려면 다른 버킷과 겹치지 않는 legal_bucket_name이 필요합니다."
  }
}

variable "enable_consent_job" {
  description = "동의 문서 등록 Cloud Run Job 생성 여부. 비밀값 등록과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_consent_job || (var.enable_database && var.enable_legal_bucket)
    error_message = "동의 문서 등록 Job을 활성화하려면 enable_database와 enable_legal_bucket이 필요합니다."
  }
}

variable "consent_image" {
  description = "jobs/consent/Dockerfile로 빌드한 이미지 URI"
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_consent_job || trimspace(var.consent_image) != ""
    error_message = "동의 문서 등록 Job을 활성화하려면 consent_image를 지정하세요."
  }
}

variable "consent_job_operators" {
  description = "동의 문서 등록 Job을 실행할 운영자. user:, group:, serviceAccount: 형식으로 지정한다."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for member in var.consent_job_operators : can(regex("^(user|group|serviceAccount):[^@\\s]+@[^@\\s]+$", member))])
    error_message = "운영자는 user:, group:, serviceAccount:로 시작하는 이메일이어야 합니다."
  }
}

variable "enable_imports_bucket" {
  description = "외부 장소 데이터의 원본과 적재 결과를 두는 버킷 생성 여부"
  type        = bool
  default     = false
}

variable "imports_bucket_name" {
  description = "외부 장소 데이터 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_imports_bucket || (trimspace(var.imports_bucket_name) != "" && !contains([var.uploads_bucket_name, var.media_bucket_name, var.legal_bucket_name, var.audit_bucket_name, var.evidence_bucket_name], var.imports_bucket_name))
    error_message = "imports 버킷을 활성화하려면 다른 버킷과 겹치지 않는 imports_bucket_name이 필요합니다."
  }
}

variable "enable_place_import_job" {
  description = "상권정보 첫 적재 Cloud Run Job 생성 여부. 마이그레이션 뒤에 켜고 적재가 끝나면 끈다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_place_import_job || (var.enable_database && var.enable_imports_bucket)
    error_message = "상권정보 적재 Job을 활성화하려면 enable_database와 enable_imports_bucket이 필요합니다."
  }
}

variable "place_import_image" {
  description = "jobs/place-import/Dockerfile로 빌드한 이미지 URI. preview와 apply가 같은 이미지인지 확인하므로 digest로 지정한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_place_import_job || can(regex("^[^@\\s]+@sha256:[0-9a-f]{64}$", var.place_import_image))
    error_message = "상권정보 적재 Job을 활성화하려면 place_import_image를 IMAGE@sha256:... 형식으로 지정하세요."
  }
}

variable "place_import_operators" {
  description = "상권정보 입력을 올리고 적재 Job을 실행할 운영자. user:, group:, serviceAccount: 형식으로 지정한다."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for member in var.place_import_operators : can(regex("^(user|group|serviceAccount):[^@\\s]+@[^@\\s]+$", member))])
    error_message = "운영자는 user:, group:, serviceAccount:로 시작하는 이메일이어야 합니다."
  }
}

variable "enable_evidence_bucket" {
  description = "신고 증빙 사진 버킷 생성 여부. 켜면 회원 API가 사본을 만들기 시작하므로 지우는 작업을 먼저 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_evidence_bucket || (var.enable_worker_media_job && var.enable_worker_expire_job)
    error_message = "evidence 버킷을 활성화하려면 사본을 찾아 지우는 enable_worker_media_job과 enable_worker_expire_job이 필요합니다."
  }
}

variable "evidence_bucket_name" {
  description = "신고 증빙 사진 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_evidence_bucket || (trimspace(var.evidence_bucket_name) != "" && !contains([var.uploads_bucket_name, var.media_bucket_name, var.legal_bucket_name, var.audit_bucket_name], var.evidence_bucket_name))
    error_message = "evidence 버킷을 활성화하려면 다른 버킷과 겹치지 않는 evidence_bucket_name이 필요합니다."
  }
}

variable "enable_audit_bucket" {
  description = "감사 이벤트 보관 버킷 생성 여부"
  type        = bool
  default     = false
}

variable "audit_bucket_name" {
  description = "감사 이벤트 보관 버킷 이름. 전역 고유 이름이어야 한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_audit_bucket || (trimspace(var.audit_bucket_name) != "" && !contains([var.uploads_bucket_name, var.media_bucket_name, var.legal_bucket_name], var.audit_bucket_name))
    error_message = "audit 버킷을 활성화하려면 다른 버킷과 겹치지 않는 audit_bucket_name이 필요합니다."
  }
}

variable "audit_bucket_viewers" {
  description = "감사 이벤트를 읽을 운영자. user:, group:, serviceAccount: 형식으로 지정한다."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for member in var.audit_bucket_viewers : can(regex("^(user|group|serviceAccount):[^@\\s]+@[^@\\s]+$", member))])
    error_message = "운영자는 user:, group:, serviceAccount:로 시작하는 이메일이어야 합니다."
  }
}

variable "enable_worker_audit_job" {
  description = "감사 이벤트 전송 Job과 15분 주기 일정 생성 여부. plasurf_worker 역할 생성과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_audit_job || (var.enable_database && var.enable_audit_bucket)
    error_message = "감사 이벤트 전송 Job을 활성화하려면 enable_database와 enable_audit_bucket이 필요합니다."
  }
}

variable "enable_worker_media_job" {
  description = "파일 삭제 Job과 30분 주기 일정 생성 여부. plasurf_worker 역할 생성과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_media_job || (var.enable_database && var.enable_media_processor)
    error_message = "파일 삭제 Job을 활성화하려면 enable_database와 enable_media_processor가 필요합니다."
  }
}

variable "enable_worker_expire_job" {
  description = "만료 데이터 정리 Job과 매일 04:00 일정 생성 여부. plasurf_worker 역할 생성과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_expire_job || var.enable_database
    error_message = "만료 데이터 정리 Job을 활성화하려면 enable_database가 필요합니다."
  }
}

variable "enable_worker_purge_job" {
  description = "계정 파기 Job과 매시간 일정 생성 여부. plasurf_worker 역할 생성과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_purge_job || var.enable_worker_media_job
    error_message = "계정 파기 Job은 파일이 모두 지워져야 끝나므로 enable_worker_media_job이 필요합니다."
  }
}

variable "enable_worker_metrics_job" {
  description = "작업 적체 집계 Job과 15분 주기 일정 생성 여부. plasurf_worker 역할 생성과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_metrics_job || var.enable_database
    error_message = "작업 적체 집계 Job을 활성화하려면 enable_database가 필요합니다."
  }
}

variable "enable_worker_sgis_job" {
  description = "SGIS 행정구역 조회 Job 생성 여부. V22 마이그레이션과 admin-sgis-consumer-* 두 항목을 등록한 뒤 켠다. 일정은 만들지 않는다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_sgis_job || var.enable_database
    error_message = "SGIS 행정구역 조회 Job을 활성화하려면 enable_database가 필요합니다."
  }
}

variable "enable_worker_sgis_schedule" {
  description = "SGIS 행정구역 조회 일정 생성 여부. Job을 직접 실행해 1,000건을 시험한 뒤 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_worker_sgis_schedule || var.enable_worker_sgis_job
    error_message = "SGIS 조회 일정을 활성화하려면 enable_worker_sgis_job이 필요합니다."
  }
}

variable "worker_sgis_interval_minutes" {
  description = "SGIS 행정구역 조회 일정의 주기(분). 상권정보 첫 적재분을 처리하는 동안에만 5로 바꾼다."
  type        = number
  default     = 15
  validation {
    condition     = contains([5, 15], var.worker_sgis_interval_minutes)
    error_message = "worker_sgis_interval_minutes는 5 또는 15여야 합니다."
  }
}

variable "worker_sgis_daily_cap" {
  description = "SGIS 배치의 하루 호출 상한. 토큰 발급을 포함한다. 관리자 API와 같은 키를 쓰므로 키의 하루 한도(약관상 50,000회)보다 작게 둔다."
  type        = number
  default     = 30000
  validation {
    condition     = var.worker_sgis_daily_cap >= 1 && var.worker_sgis_daily_cap < 50000 && floor(var.worker_sgis_daily_cap) == var.worker_sgis_daily_cap
    error_message = "worker_sgis_daily_cap은 1 이상 50,000 미만의 정수여야 합니다."
  }
}

variable "worker_image" {
  description = "jobs/worker/Dockerfile로 빌드한 이미지 URI. 주기 작업이 함께 쓴다."
  type        = string
  default     = ""
  validation {
    condition     = !(var.enable_worker_audit_job || var.enable_worker_media_job || var.enable_worker_expire_job || var.enable_worker_metrics_job || var.enable_worker_purge_job || var.enable_worker_sgis_job) || trimspace(var.worker_image) != ""
    error_message = "주기 작업을 활성화하려면 worker_image를 지정하세요."
  }
}

variable "upload_cors_origins" {
  description = "uploads 버킷에 서명 URL로 직접 업로드할 수 있는 웹 출처"
  type        = list(string)
  default     = ["https://plasurf.com", "https://admin.plasurf.com"]
  validation {
    condition     = length(var.upload_cors_origins) > 0 && alltrue([for origin in var.upload_cors_origins : can(regex("^https://[^/*]+$", origin))])
    error_message = "출처는 경로와 와일드카드가 없는 https 주소여야 합니다."
  }
}

variable "media_push_path" {
  description = "media-processor의 Pub/Sub 푸시 엔드포인트"
  type        = string
  default     = "/events/storage"
  validation {
    condition     = startswith(var.media_push_path, "/") && !strcontains(var.media_push_path, "?") && !strcontains(var.media_push_path, "#")
    error_message = "푸시 경로는 /로 시작하고 쿼리나 프래그먼트가 없어야 합니다."
  }
}

variable "enable_migrate_job" {
  description = "마이그레이션 Cloud Run Job 생성 여부. 비밀값을 등록한 뒤 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_migrate_job || var.enable_database
    error_message = "마이그레이션 Job을 활성화하려면 enable_database가 필요합니다."
  }
}

variable "migrate_image" {
  description = "마이그레이션 Job을 처음 만들 때 쓸 이미지 URI. 이후에는 migrate.yml이 바꾼다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_migrate_job || trimspace(var.migrate_image) != ""
    error_message = "마이그레이션 Job을 활성화하려면 migrate_image를 지정하세요."
  }
}

variable "enable_api" {
  description = "회원 API Cloud Run 서비스 생성 여부. 비밀값 등록과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_api || var.enable_database
    error_message = "회원 API를 활성화하려면 enable_database가 필요합니다."
  }
}

variable "api_image" {
  description = "회원 API 서비스를 처음 만들 때 쓸 이미지 URI. 이후에는 앱 저장소가 배포한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_api || trimspace(var.api_image) != ""
    error_message = "회원 API를 활성화하려면 api_image를 지정하세요."
  }
}

variable "api_domain" {
  description = "회원 API 도메인"
  type        = string
  default     = "api.plasurf.com"
  validation {
    condition     = var.api_domain != var.web_domain
    error_message = "회원 API와 회원 웹의 도메인은 달라야 합니다."
  }
}

variable "enable_api_load_balancer" {
  description = "로드밸런서에 회원 API 도메인을 연결하고 익명 호출을 허용한다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_api_load_balancer || (var.enable_api && var.enable_web_load_balancer)
    error_message = "회원 API 연결에는 enable_api와 enable_web_load_balancer가 필요합니다."
  }
}

variable "enable_api_dns_record" {
  description = "Cloud DNS의 회원 API A 레코드를 로드밸런서 IP로 연결한다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_api_dns_record || (var.enable_cloud_dns && var.enable_api_load_balancer && endswith("${var.api_domain}.", ".${var.dns_zone_domain}"))
    error_message = "회원 API DNS 연결에는 Cloud DNS, 회원 API 로드밸런서 연결, 영역 안에 속한 API 도메인이 필요합니다."
  }
}

variable "enable_admin_api" {
  description = "관리자 API Cloud Run 서비스 생성 여부. 비밀값 등록과 마이그레이션 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_api || var.enable_database
    error_message = "관리자 API를 활성화하려면 enable_database가 필요합니다."
  }
}

variable "enable_api_email" {
  description = "회원 API의 Resend 메일 발송 여부. 발신 도메인 인증, member-resend-api-key 등록, 개인정보 처리방침의 국외 처리위탁 공개 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_api_email || var.enable_api
    error_message = "회원 메일 발송을 활성화하려면 enable_api가 필요합니다."
  }
}

variable "enable_admin_email" {
  description = "관리자 API의 Resend 메일 발송 여부. 발신 도메인 인증과 admin-resend-api-key 등록 뒤에 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_email || var.enable_admin_api
    error_message = "관리자 메일 발송을 활성화하려면 enable_admin_api가 필요합니다."
  }
}

variable "enable_first_owner_job" {
  description = "최초 OWNER 발급 Cloud Run Job 생성 여부. 관리자 메일 발송을 확인하고 승인된 이메일을 등록한 뒤에 켜고, 최초 가동을 마치면 끈다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_first_owner_job || var.enable_admin_email
    error_message = "최초 OWNER 발급 Job을 활성화하려면 enable_admin_email이 필요합니다."
  }
}

variable "first_owner_reissue" {
  description = "유효한 초대 링크가 있어도 다시 보낼지 여부. 재발급할 때만 켜고 실행한 뒤 끈다."
  type        = bool
  default     = false
}

variable "first_owner_job_operators" {
  description = "최초 OWNER 발급 Job을 실행할 운영자. user:, group:, serviceAccount: 형식으로 지정한다."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for member in var.first_owner_job_operators : can(regex("^(user|group|serviceAccount):[^@\\s]+@[^@\\s]+$", member))])
    error_message = "운영자는 user:, group:, serviceAccount:로 시작하는 이메일이어야 합니다."
  }
}

variable "admin_api_image" {
  description = "관리자 API 서비스를 처음 만들 때와 최초 OWNER 발급 Job에 쓸 이미지 URI. 이후 서비스는 앱 저장소가 배포한다."
  type        = string
  default     = ""
  validation {
    condition     = !var.enable_admin_api || trimspace(var.admin_api_image) != ""
    error_message = "관리자 API를 활성화하려면 admin_api_image를 지정하세요."
  }
}

variable "admin_domain" {
  description = "관리자 웹과 관리자 API가 함께 쓰는 도메인"
  type        = string
  default     = "admin.plasurf.com"
  validation {
    condition     = !contains([var.web_domain, var.api_domain], var.admin_domain)
    error_message = "관리자 도메인은 회원 웹·API 도메인과 달라야 합니다."
  }
}

variable "enable_admin_load_balancer" {
  description = "로드밸런서에 관리자 도메인을 연결하고 익명 호출을 허용한다. 관리자 웹이 실제 API를 사용하는 이미지일 때 켠다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_load_balancer || (var.enable_admin_api && var.enable_admin_web && var.enable_web_load_balancer)
    error_message = "관리자 도메인 연결에는 enable_admin_api, enable_admin_web, enable_web_load_balancer가 필요합니다."
  }
}

variable "enable_admin_dns_record" {
  description = "Cloud DNS의 관리자 A 레코드를 로드밸런서 IP로 연결한다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_admin_dns_record || (var.enable_cloud_dns && var.enable_admin_load_balancer && endswith("${var.admin_domain}.", ".${var.dns_zone_domain}"))
    error_message = "관리자 DNS 연결에는 Cloud DNS, 관리자 로드밸런서 연결, 영역 안에 속한 관리자 도메인이 필요합니다."
  }
}

variable "oauth_google_client_id" {
  description = "구글 로그인 클라이언트 ID. 비우면 구글 로그인을 사용하지 않는다."
  type        = string
  default     = ""
}

variable "oauth_kakao_client_id" {
  description = "카카오 로그인 클라이언트 ID. 비우면 카카오 로그인을 사용하지 않는다."
  type        = string
  default     = ""
}

variable "oauth_naver_client_id" {
  description = "네이버 로그인 클라이언트 ID. 비우면 네이버 로그인을 사용하지 않는다. 회원 식별자가 클라이언트 ID마다 달라 회원이 생긴 뒤에는 바꾸지 않는다."
  type        = string
  default     = ""
}

variable "secret_generations" {
  description = "Terraform이 만드는 비밀값의 생성 번호. 번호를 바꾸면 새 버전을 만들지만, 서비스는 secret_versions를 바꿀 때까지 이전 버전을 쓴다."
  type        = map(number)
  default     = {}
  validation {
    condition     = alltrue([for name, generation in var.secret_generations : contains(local.generated_secrets, name) && generation >= 1 && floor(generation) == generation])
    error_message = "secrets.tf의 generated_secrets에 있는 이름과 1 이상의 정수만 지정할 수 있습니다."
  }
}

variable "secret_versions" {
  description = "비밀값별로 사용할 Secret Manager 버전 번호. 지정하지 않은 항목은 1을 사용한다. 값 자체를 넣지 않는다."
  type        = map(string)
  default     = {}
  validation {
    condition     = alltrue([for name, version in var.secret_versions : contains(keys(local.secrets), name) && can(regex("^[1-9][0-9]*$", version))])
    error_message = "secrets.tf에 있는 이름과 숫자 버전만 지정할 수 있습니다."
  }
}

variable "enable_alerts" {
  description = "운영 알림 규칙과 이메일 수신처 생성 여부. 지표가 아직 없는 대상의 규칙도 함께 만든다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_alerts || length(var.alert_emails) > 0
    error_message = "알림을 활성화하려면 alert_emails에 수신 이메일이 필요합니다."
  }
}

variable "alert_emails" {
  description = "운영 알림을 받을 이메일. 공개 저장소에 올리지 않는다."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for email in var.alert_emails : can(regex("^[^@\\s:]+@[^@\\s]+$", email))])
    error_message = "user: 같은 접두사 없이 이메일 주소만 입력해야 합니다."
  }
}

variable "uptime_check_targets" {
  description = "업타임 체크를 켤 웹. web은 회원 웹, admin은 관리자 웹이다. 도메인이 실제로 열린 뒤에 추가한다."
  type        = set(string)
  default     = []
  validation {
    condition     = length(setsubtract(var.uptime_check_targets, ["web", "admin"])) == 0
    error_message = "web과 admin만 지정할 수 있습니다."
  }
  validation {
    condition     = length(var.uptime_check_targets) == 0 || var.enable_alerts
    error_message = "업타임 체크를 활성화하려면 enable_alerts가 필요합니다."
  }
  validation {
    condition     = (!contains(var.uptime_check_targets, "web") || var.enable_web_load_balancer) && (!contains(var.uptime_check_targets, "admin") || var.enable_admin_load_balancer)
    error_message = "업타임 체크를 켤 웹의 로드밸런서가 필요합니다."
  }
}

variable "enable_budget_alert" {
  description = "월 비용 예산 알림 생성 여부. 적용하는 계정에 결제 계정의 예산 생성 권한이 필요하다."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_budget_alert || (var.enable_alerts && var.billing_account_id != "" && var.project_number != "")
    error_message = "예산 알림을 활성화하려면 enable_alerts, billing_account_id, project_number가 필요합니다."
  }
}

variable "billing_account_id" {
  description = "운영 프로젝트에 연결된 결제 계정 ID"
  type        = string
  default     = ""
  validation {
    condition     = var.billing_account_id == "" || can(regex("^[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}$", var.billing_account_id))
    error_message = "결제 계정 ID는 XXXXXX-XXXXXX-XXXXXX 형식이어야 합니다."
  }
}

variable "project_number" {
  description = "운영 GCP 프로젝트 번호. 예산을 이 프로젝트로 한정하는 데 쓴다."
  type        = string
  default     = ""
  validation {
    condition     = var.project_number == "" || can(regex("^[0-9]+$", var.project_number))
    error_message = "프로젝트 번호는 숫자여야 합니다."
  }
}
