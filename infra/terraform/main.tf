# 운영 서버 1대 (spec/features/infra-deploy-vm.md "Terraform" 절, T3)
# 만드는 것: 공개키, 서버(자동 스냅샷), 고정 IP, 방화벽. DNS 는 DuckDNS 화면에서 고정 IP 를 한 번 넣는다 (D2)

resource "aws_lightsail_key_pair" "this" {
  name       = "${var.name}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

resource "aws_lightsail_instance" "this" {
  name              = "${var.name}-prod"
  availability_zone = var.availability_zone
  blueprint_id      = var.blueprint_id
  bundle_id         = var.bundle_id
  key_pair_name     = aws_lightsail_key_pair.this.name

  add_on {
    type          = "AutoSnapshot"
    snapshot_time = var.snapshot_time_utc
    status        = "Enabled"
  }
}

resource "aws_lightsail_static_ip" "this" {
  name = "${var.name}-ip"
}

resource "aws_lightsail_static_ip_attachment" "this" {
  static_ip_name = aws_lightsail_static_ip.this.name
  instance_name  = aws_lightsail_instance.this.name
}

# 이 자원이 서버의 공개 포트 전체를 정한다. 여기에 없는 포트(9000, 5432, 6379 등)는 닫힌다
resource "aws_lightsail_instance_public_ports" "this" {
  instance_name = aws_lightsail_instance.this.name

  port_info {
    protocol   = "tcp"
    from_port  = var.ssh_port
    to_port    = var.ssh_port
    cidrs      = [var.operator_cidr]
    ipv6_cidrs = [] # IPv6 로는 SSH 를 열지 않는다
  }

  port_info {
    protocol   = "tcp"
    from_port  = 80
    to_port    = 80
    cidrs      = ["0.0.0.0/0"]
    ipv6_cidrs = ["::/0"]
  }

  port_info {
    protocol   = "tcp"
    from_port  = 443
    to_port    = 443
    cidrs      = ["0.0.0.0/0"]
    ipv6_cidrs = ["::/0"]
  }
}
