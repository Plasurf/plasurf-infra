terraform {
  # 쓰기 전용 속성으로 비밀값을 상태에 남기지 않으려면 1.11 이상이 필요하다.
  required_version = ">= 1.11.0, < 2.0.0"

  required_providers {
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 7.0"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # 사전에 생성된 GCS 버킷을 terraform init -backend-config로 전달한다.
  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# 사용자 계정으로 예산을 만들 때는 요청에 쓸 프로젝트를 지정해야 한다.
provider "google" {
  alias                 = "billing"
  project               = var.project_id
  region                = var.region
  billing_project       = var.project_id
  user_project_override = true
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}
