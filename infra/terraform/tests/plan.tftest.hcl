# infra-deploy-vm.md "Terraform" 절과 인수 조건(고정 IP, SSH 포트 제한, 80/443 공개)을 AWS 없이 확인한다 (mock provider: 자격 증명 불필요, 실제 자원 없음)
mock_provider "aws" {}

variables {
  operator_cidr       = "203.0.113.7/32"
  ssh_public_key_path = "tests/fixtures/test_key.pub"
  # 예시 번호. 실제 포트는 terraform.tfvars 에만 둔다 (git 에 남기지 않는다)
  ssh_port = 2222
}

run "server_is_seoul_2gb_with_auto_snapshot" {
  command = plan

  assert {
    condition     = aws_lightsail_instance.this.availability_zone == "ap-northeast-2a"
    error_message = "서버는 서울 리전에 둔다"
  }
  assert {
    condition     = aws_lightsail_instance.this.bundle_id == "small_3_0"
    error_message = "기본 번들은 2GB(small_3_0)다"
  }
  assert {
    condition     = one(aws_lightsail_instance.this.add_on).type == "AutoSnapshot" && one(aws_lightsail_instance.this.add_on).status == "Enabled"
    error_message = "자동 스냅샷을 켠다"
  }
  assert {
    condition     = aws_lightsail_instance.this.key_pair_name == aws_lightsail_key_pair.this.name
    error_message = "맥에서 만든 공개키로 접속한다"
  }
}

run "static_ip_is_attached_to_the_server" {
  command = plan

  assert {
    condition     = aws_lightsail_static_ip_attachment.this.static_ip_name == aws_lightsail_static_ip.this.name
    error_message = "고정 IP를 붙인다"
  }
  assert {
    condition     = aws_lightsail_static_ip_attachment.this.instance_name == aws_lightsail_instance.this.name
    error_message = "고정 IP는 이 서버에 붙는다"
  }
}

run "firewall_opens_only_ssh_from_operator_and_web_to_all" {
  # 포트 집합에 계산되는 값이 있어 plan 에서는 길이를 모른다. mock provider 라 apply 해도 AWS 에 닿지 않는다
  command = apply

  assert {
    condition     = length(aws_lightsail_instance_public_ports.this.port_info) == 3
    error_message = "열린 포트는 SSH, 80, 443 셋뿐이다"
  }
  assert {
    condition     = length([for p in aws_lightsail_instance_public_ports.this.port_info : p if p.from_port == var.ssh_port && p.to_port == var.ssh_port && p.cidrs == toset(["203.0.113.7/32"]) && length(p.ipv6_cidrs) == 0]) == 1
    error_message = "SSH 는 ssh_port 하나를 운영자 IPv4 에만 연다"
  }
  assert {
    condition     = length([for p in aws_lightsail_instance_public_ports.this.port_info : p if p.from_port <= 22 && p.to_port >= 22]) == 0
    error_message = "22번은 열지 않는다"
  }
  assert {
    condition     = length([for p in aws_lightsail_instance_public_ports.this.port_info : p if contains([80, 443], p.from_port) && contains(p.cidrs, "0.0.0.0/0")]) == 2
    error_message = "80, 443은 모두에게 연다"
  }
}

run "bundle_can_grow_to_4gb_with_one_variable" {
  command = plan

  variables {
    bundle_id = "medium_3_0"
  }

  assert {
    condition     = aws_lightsail_instance.this.bundle_id == "medium_3_0"
    error_message = "변수 하나로 4GB 번들로 바꾼다"
  }
}

run "ssh_open_to_everyone_is_refused" {
  command = plan

  variables {
    operator_cidr = "0.0.0.0/0"
  }

  expect_failures = [var.operator_cidr]
}

run "ssh_wide_ipv4_range_is_refused" {
  command = plan

  variables {
    operator_cidr = "0.0.0.0/1"
  }

  expect_failures = [var.operator_cidr]
}

run "ssh_ipv6_value_is_refused" {
  command = plan

  variables {
    operator_cidr = "2001:db8::1/128"
  }

  expect_failures = [var.operator_cidr]
}

run "ssh_private_address_is_refused" {
  command = plan

  variables {
    operator_cidr = "192.168.45.8/32"
  }

  expect_failures = [var.operator_cidr]
}

run "ssh_port_rejects_web_and_low_ports" {
  command = plan
  variables {
    ssh_port = 443
  }
  expect_failures = [var.ssh_port]
}
