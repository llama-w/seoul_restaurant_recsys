terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  # 상태 파일은 맥 로컬에만 둔다 (infra-deploy-vm.md "Terraform"). 원격 backend 를 두지 않는다
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile
}
