variable "region" {
  description = "AWS 리전 (서울)"
  type        = string
  default     = "ap-northeast-2"
}

variable "availability_zone" {
  description = "Lightsail 가용 영역"
  type        = string
  default     = "ap-northeast-2a"
}

variable "aws_profile" {
  description = "~/.aws 의 프로필. IAM 사용자 tastile-terraform(lightsail:* 만)의 키"
  type        = string
  default     = "tastile"
}

variable "name" {
  description = "Lightsail 자원 이름 앞부분"
  type        = string
  default     = "tastile"
}

variable "bundle_id" {
  description = "Lightsail 번들. small_3_0 = 2GB(US$12), 메모리가 모자라면 medium_3_0 = 4GB(US$24)"
  type        = string
  default     = "small_3_0"
}

variable "blueprint_id" {
  description = "OS 이미지"
  type        = string
  default     = "ubuntu_24_04"
}

variable "operator_cidr" {
  description = "SSH 포트를 열어 줄 운영자 공인 IPv4 (/32). 예: 203.0.113.7/32. terraform.tfvars 또는 환경변수 TF_VAR_operator_cidr 로 넣는다"
  type        = string
  # 집 IP 가 plan/apply 출력과 화면 공유에 찍히지 않게 가린다
  sensitive = true

  # 운영자 공인 IPv4 한 개(/32)만 받는다. 넓은 대역, IPv6, 사설·루프백 주소는 거부한다
  validation {
    condition = (
      can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])/32$", var.operator_cidr))
      && !can(regex("^(10\\.|127\\.|0\\.|169\\.254\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|100\\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\\.)", var.operator_cidr))
    )
    error_message = "operator_cidr 는 운영자 공인 IPv4 한 개여야 한다 (예: 203.0.113.7/32). 대역(/0~/31), IPv6, 사설 주소는 받지 않는다."
  }
}

variable "ssh_public_key_path" {
  description = "서버에 등록할 공개키 (맥에서 만든 ~/.ssh/tastile.pub)"
  type        = string
  default     = "~/.ssh/tastile.pub"
}

variable "snapshot_time_utc" {
  description = "자동 스냅샷 시각 (UTC, HH:00). 18:00 = 한국 03:00"
  type        = string
  default     = "18:00"
}

variable "ssh_port" {
  description = "SSH 포트. 서버 sshd 도 같은 포트로 듣는다 (README 「SSH 포트 바꾸기」). 22 는 쓰지 않는다. terraform.tfvars 또는 TF_VAR_ssh_port 로만 넣는다 (git 에 남기지 않는다)"
  type        = number
  sensitive   = true

  validation {
    condition     = var.ssh_port >= 1024 && var.ssh_port <= 65535 && floor(var.ssh_port) == var.ssh_port
    error_message = "ssh_port 는 1024~65535 사이의 정수다 (22, 80, 443 같은 낮은 포트는 쓰지 않는다)"
  }
}
