# 운영 알림, 웹 업타임 체크와 월 비용 예산. 수치는 초기값이며 운영하며 조정한다.
# 근거: plasurf-docs infrastructure/operations.md "알림 기준"
locals {
  lb_requests  = "\"loadbalancing.googleapis.com/https/request_count\", monitored_resource=\"https_lb_rule\""
  lb_latencies = "\"loadbalancing.googleapis.com/https/backend_latencies_bucket\", monitored_resource=\"https_lb_rule\""
  sql_labels   = "monitored_resource=\"cloudsql_database\", database_id=\"${var.project_id}:plasurf-postgres\""
  job_runs     = "\"run.googleapis.com/job/completed_execution_count\", monitored_resource=\"cloud_run_job\""

  metric_alerts = merge(
    {
      server_errors = {
        name     = "서버 오류(5xx) 증가"
        severity = "CRITICAL"
        # 컨테이너에 닿지 못한 요청도 세도록 Cloud Run이 아닌 로드밸런서의 지표를 쓴다. 요청이 적을 때 한두 건으로 울리지 않게 건수도 함께 본다.
        query    = <<-EOT
          sum by (backend_target_name) (increase({${local.lb_requests}, response_code_class="500"}[5m])) >= 5
          and
          sum by (backend_target_name) (increase({${local.lb_requests}, response_code_class="500"}[5m]))
            / sum by (backend_target_name) (increase({${local.lb_requests}}[5m])) >= 0.05
        EOT
        duration = "0s"
        guide    = "5분 동안 5xx가 5건 이상이고 전체의 5% 이상이다. backend_target_name의 서비스 로그와 최근 배포를 확인하고, 배포 직후면 롤백을 검토한다."
      }
      slow_responses = {
        name     = "응답 지연"
        severity = "WARNING"
        # 요청이 적을 때 콜드 스타트 한 번으로 울리지 않게 10분에 20건 이상일 때만 본다.
        query    = <<-EOT
          histogram_quantile(0.95, sum by (le, backend_target_name) (rate({${local.lb_latencies}}[5m]))) > 3000
          and
          sum by (backend_target_name) (increase({${local.lb_requests}}[10m])) >= 20
        EOT
        duration = "600s"
        guide    = "가장 느린 5%의 응답이 10분 동안 3초를 넘었다. DB CPU와 연결 수, 인스턴스 수를 확인한다."
      }
      database_connections = {
        name     = "DB 연결 수 초과"
        severity = "CRITICAL"
        # 최대 연결 50개 중 서비스와 Job의 연결 예산이 40개다.
        query    = "sum({\"cloudsql.googleapis.com/database/postgresql/num_backends\", ${local.sql_labels}}) > 40"
        duration = "300s"
        guide    = "연결이 5분 동안 예산 40개를 넘었다. 50개에 닿으면 새 연결이 실패한다. 서비스별 인스턴스 수와 오래 걸리는 쿼리를 확인한다."
      }
      database_disk = {
        name     = "DB 디스크 부족"
        severity = "CRITICAL"
        query    = "max({\"cloudsql.googleapis.com/database/disk/utilization\", ${local.sql_labels}}) > 0.9"
        duration = "300s"
        guide    = "디스크를 90% 넘게 쓰고 있다. 자동 증가가 켜져 있으므로 증가가 되지 않는 이유를 확인한다."
      }
      database_cpu = {
        name     = "DB CPU 사용량 높음"
        severity = "WARNING"
        query    = "max({\"cloudsql.googleapis.com/database/cpu/utilization\", ${local.sql_labels}}) > 0.8"
        duration = "900s"
        guide    = "CPU 사용량이 15분 동안 80%를 넘었다. 느린 쿼리를 확인하고, 계속되면 DB 등급을 올린다."
      }
      database_memory = {
        name     = "DB 메모리 사용량 높음"
        severity = "WARNING"
        query    = "max({\"cloudsql.googleapis.com/database/memory/utilization\", ${local.sql_labels}}) > 0.9"
        duration = "900s"
        guide    = "메모리 사용량이 15분 동안 90%를 넘었다. 연결 수와 무거운 쿼리를 확인하고, 계속되면 DB 등급을 올린다."
      }
      job_failed = {
        name     = "Job 실행 실패"
        severity = "CRITICAL"
        query    = "sum by (job_name) (increase({${local.job_runs}, result!=\"succeeded\"}[10m])) > 0"
        duration = "0s"
        guide    = "job_name의 실행 로그에서 원인을 확인한다. 주기 작업은 다음 실행에서 이어서 처리한다."
      }
    },
    # worker-metrics가 15분마다 보내는 값. 한 번 빠져도 이어서 보도록 30분 안의 마지막 값을 쓴다.
    {
      for key, alert in {
        audit_delay = {
          name     = "감사 이벤트 전송 지연"
          gauge    = "plasurf.audit_outbox.oldest_age"
          test     = "> 3600"
          duration = "0s"
          guide    = "가장 오래된 미전송 감사 이벤트가 1시간을 넘었다. plasurf-worker-audit의 로그와 audit 버킷 권한을 확인한다."
        }
        media_deletion_retry = {
          name     = "파일 삭제 재시도 적체"
          gauge    = "plasurf.media_deletion_jobs.retry_wait"
          test     = ">= 10"
          duration = "7200s"
          guide    = "재시도를 기다리는 파일 삭제가 2시간 동안 10건 이상이다. plasurf-worker-media의 로그와 버킷 권한을 확인한다."
        }
        account_purge_retry = {
          name     = "계정 파기 재시도 적체"
          gauge    = "plasurf.account_purge_jobs.retry_wait"
          test     = ">= 1"
          duration = "10800s"
          guide    = "계정 파기가 3시간 동안 재시도 상태다. 개인정보 파기가 늦어지므로 plasurf-worker-purge의 로그를 확인한다."
        }
        # 업로드 주소만 받고 사진을 올리지 않은 건도 세므로 평소에도 0이 아닐 수 있다.
        media_stuck = {
          name     = "처리되지 않은 사진 적체"
          gauge    = "plasurf.media.stuck_pending"
          test     = ">= 20"
          duration = "3600s"
          guide    = "변환이 끝나지 않은 사진이 1시간 동안 20건 이상이다. media-processor의 로그와 Pub/Sub 전달 상태를 확인한다. 업로드하지 않은 건도 포함된다."
        }
        } : key => {
        name     = alert.name
        severity = "WARNING"
        query    = "sum(last_over_time({\"prometheus.googleapis.com/${alert.gauge}/gauge\"}[30m])) ${alert.test}"
        duration = alert.duration
        guide    = alert.guide
      }
    },
    # 앱이 시작한 뒤 쌓은 누적값의 증가분. 인스턴스마다 새 시계열이라 increase는 첫 전송 전에 센 건을 놓친다.
    # 직전 구간에 값이 없던 시계열은 누적값 전체를 증가분으로 본다.
    {
      for key, alert in {
        mail_quota = {
          name     = "메일 발송 한도 소진"
          severity = "CRITICAL"
          series   = "{\"prometheus.googleapis.com/plasurf.mail.provider_limit_exceeded/counter\", limit_type=~\"DAILY_QUOTA|MONTHLY_QUOTA\"}"
          by       = "limit_type"
          window   = "15m"
          minimum  = 1
          guide    = "Resend의 일 또는 월 발송 한도를 모두 썼다. 가입과 비밀번호 설정 메일이 나가지 않으므로 요금제를 확인한다."
        }
        mail_failures = {
          name     = "메일 발송 실패 증가"
          severity = "WARNING"
          series   = "{\"prometheus.googleapis.com/plasurf.mail.sends/counter\", result=~\"FAILED|UNCONFIRMED\"}"
          by       = ""
          window   = "30m"
          minimum  = 3
          guide    = "30분 동안 메일 발송 실패나 접수 미확인이 3건 이상이다. 회원 API와 관리자 API의 로그, Resend 상태를 확인한다."
        }
        media_failures = {
          name     = "사진 변환 실패 증가"
          severity = "WARNING"
          series   = "{\"prometheus.googleapis.com/plasurf.media.conversion_failures/counter\"}"
          by       = ""
          window   = "30m"
          minimum  = 10
          guide    = "30분 동안 사진 변환 실패가 10건 이상이다. 지표의 code와 media-processor의 로그에서 이유를 확인한다."
        }
        login_blocks_member = {
          name     = "회원 로그인 차단 급증"
          severity = "WARNING"
          series   = "{\"prometheus.googleapis.com/plasurf.login.blocks/counter\", realm=\"MEMBER\"}"
          by       = "realm"
          window   = "15m"
          minimum  = 20
          guide    = "15분 동안 로그인 차단이 20건 이상 시작됐다. 비밀번호 대입 시도인지 회원 API의 로그를 확인한다."
        }
        login_blocks_admin = {
          name     = "관리자 로그인 차단 발생"
          severity = "WARNING"
          series   = "{\"prometheus.googleapis.com/plasurf.login.blocks/counter\", realm=\"ADMIN\"}"
          by       = "realm"
          window   = "15m"
          minimum  = 3
          guide    = "15분 동안 관리자 로그인 차단이 3건 이상 시작됐다. 관리자 본인의 시도인지 확인한다."
        }
        oauth_interruptions = {
          name     = "소셜 로그인 중단"
          severity = "WARNING"
          series   = "{\"prometheus.googleapis.com/plasurf.oauth.interruptions/counter\"}"
          by       = ""
          window   = "10m"
          minimum  = 3
          guide    = "10분 동안 DB 오류로 소셜 로그인이 3건 이상 중단됐다. DB 상태와 회원 API의 로그를 확인한다."
        }
        } : key => {
        name     = alert.name
        severity = alert.severity
        query = format(
          "sum by (%[1]s) (clamp_min(last_over_time(%[2]s[%[3]s]) - (last_over_time(%[2]s[%[3]s] offset %[3]s) or last_over_time(%[2]s[%[3]s]) * 0), 0)) >= %[4]d",
          alert.by, alert.series, alert.window, alert.minimum,
        )
        duration = "0s"
        guide    = alert.guide
      }
    },
    # 실패가 아니라 아예 실행되지 않은 경우. 일정이 있는 작업만 본다. 실패한 실행도 실행한 것으로 센다.
    {
      for task in keys(local.scheduled_workers) : "job_missing_${task}" => {
        name     = "주기 작업 미실행: ${task}"
        severity = "CRITICAL"
        # 한 건도 없으면 결과가 비므로 0으로 채운다. 증가분은 보간되어 정수가 아닐 수 있다.
        query    = "(sum(increase({${local.job_runs}, job_name=\"${google_cloud_run_v2_job.worker[task].name}\"}[${local.worker_silence[task]}])) or vector(0)) < 0.5"
        duration = "300s"
        guide    = "plasurf-worker-${task}가 ${local.worker_silence[task]} 동안 한 번도 끝나지 않았다. Cloud Scheduler의 실행 기록과 호출 권한을 확인한다."
      }
    },
  )

  # 작업별로 실행이 없으면 알릴 시간. 하루 한 번 도는 작업도 조회 한도인 25시간 안에서 확인한다.
  worker_silence = { audit = "1h", expire = "25h", media = "2h", metrics = "1h", purge = "3h", sgis = "1h" }

  uptime_hosts = { for target in var.uptime_check_targets : target => { web = var.web_domain, admin = var.admin_domain }[target] }

  alert_channels = [for email in sort(var.alert_emails) : google_monitoring_notification_channel.email[email].id]
}

resource "google_monitoring_notification_channel" "email" {
  for_each     = var.enable_alerts ? var.alert_emails : []
  display_name = "운영 알림 ${each.key}"
  type         = "email"
  labels       = { email_address = each.key }
  depends_on   = [google_project_service.api]
}

resource "google_monitoring_alert_policy" "metric" {
  for_each              = { for key, alert in local.metric_alerts : key => alert if var.enable_alerts }
  display_name          = each.value.name
  combiner              = "OR"
  severity              = each.value.severity
  notification_channels = local.alert_channels

  conditions {
    display_name = each.value.name
    condition_prometheus_query_language {
      query               = trimspace(each.value.query)
      duration            = each.value.duration
      evaluation_interval = "30s"
      # 아직 한 번도 들어오지 않은 지표가 있어도 만들 수 있게 한다. 지표 이름이 틀려도 오류가 나지 않는다.
      disable_metric_validation = true
    }
  }

  documentation {
    content   = each.value.guide
    mime_type = "text/markdown"
  }
}

# 백업 결과는 지표가 없고 시스템 이벤트 로그에만 남는다. 재시도까지 실패하면 STATUS_FAILED, DB가 멈춰 있어 만들지 않으면 STATUS_SKIPPED다.
resource "google_monitoring_alert_policy" "backup" {
  count                 = var.enable_alerts ? 1 : 0
  display_name          = "DB 백업 실패"
  combiner              = "OR"
  severity              = "CRITICAL"
  notification_channels = local.alert_channels

  conditions {
    display_name = "DB 백업 실패"
    condition_matched_log {
      filter = join(" AND ", [
        "logName=\"projects/${var.project_id}/logs/cloudaudit.googleapis.com%2Fsystem_event\"",
        "resource.type=\"cloudsql_database\"",
        "protoPayload.methodName=\"cloudsql.instances.automatedBackup\"",
        "protoPayload.metadata.windowStatus=(\"STATUS_FAILED\" OR \"STATUS_SKIPPED\")",
      ])
    }
  }

  alert_strategy {
    auto_close = "86400s"
    notification_rate_limit {
      period = "3600s"
    }
  }

  documentation {
    content   = "자동 백업이 실패했거나 건너뛰었다. 로그의 protoPayload.metadata.message에서 원인을 확인하고, 필요하면 수동 백업을 만든다."
    mime_type = "text/markdown"
  }
}

# 웹이 직접 응답하는 경로만 점검한다. API를 점검하면 CPU를 항상 할당한 인스턴스가 꺼지지 않아 비용이 계속 나온다.
resource "google_monitoring_uptime_check_config" "web" {
  for_each     = local.uptime_hosts
  display_name = "웹 가동: ${each.value}"
  period       = "300s"
  timeout      = "10s"

  http_check {
    path         = "/"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = each.value
    }
  }

  depends_on = [google_project_service.api]
}

resource "google_monitoring_alert_policy" "uptime" {
  for_each              = google_monitoring_uptime_check_config.web
  display_name          = "웹 접속 실패: ${local.uptime_hosts[each.key]}"
  combiner              = "OR"
  severity              = "CRITICAL"
  notification_channels = local.alert_channels

  conditions {
    display_name = "두 지역 이상에서 접속 실패"
    condition_threshold {
      filter          = "resource.type = \"uptime_url\" AND metric.type = \"monitoring.googleapis.com/uptime_check/check_passed\" AND metric.labels.check_id = \"${each.value.uptime_check_id}\""
      comparison      = "COMPARISON_GT"
      threshold_value = 1
      duration        = "60s"

      aggregations {
        alignment_period     = "1200s"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
        cross_series_reducer = "REDUCE_COUNT_FALSE"
        group_by_fields      = ["resource.label.project_id", "resource.label.host"]
      }
    }
  }

  documentation {
    content   = "두 지역 이상에서 웹 첫 화면이 열리지 않는다. DNS, 인증서, 로드밸런서와 웹 서비스의 최근 배포를 확인한다."
    mime_type = "text/markdown"
  }
}

# 지출을 막지 않고 알리기만 한다. 비용 집계가 늦어 몇 시간 뒤에 알림이 올 수 있다.
resource "google_billing_budget" "monthly" {
  count           = var.enable_budget_alert ? 1 : 0
  provider        = google.billing
  billing_account = var.billing_account_id
  display_name    = "Plasurf 운영 월 비용"

  budget_filter {
    projects        = ["projects/${var.project_number}"]
    calendar_period = "MONTH"
  }

  amount {
    specified_amount {
      # 결제 계정의 통화와 다르면 만들 수 없다.
      currency_code = "KRW"
      units         = "100000"
    }
  }

  # 7만 원 주의, 10만 원 점검
  threshold_rules {
    threshold_percent = 0.7
  }
  threshold_rules {
    threshold_percent = 1.0
  }

  all_updates_rule {
    monitoring_notification_channels = local.alert_channels
    disable_default_iam_recipients   = true
  }

  depends_on = [google_project_service.api]
}
