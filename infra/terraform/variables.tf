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
  description = "SSH(22)를 열어 줄 운영자 IP. 예: 203.0.113.7/32"
  type        = string

  validation {
    condition     = can(cidrhost(var.operator_cidr, 0)) && !endswith(var.operator_cidr, "/0")
    error_message = "operator_cidr 는 운영자 IP 대역이어야 한다 (예: 203.0.113.7/32). 0.0.0.0/0 처럼 모두에게 열 수 없다."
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
