# 운영 서버 (Lightsail) Terraform

스펙: [infra-deploy-vm.md](../../spec/features/infra-deploy-vm.md) "Terraform" 절, 태스크 T3.

만드는 것: 서울 2GB 서버 1대(자동 스냅샷, 한국 03:00), 고정 IP, 방화벽(22는 운영자 IP만, 80·443은 모두), 공개키.
DNS는 DuckDNS 화면에서 `tastile`에 고정 IP를 한 번 넣는다(D2).

## 준비 (한 번)
1. AWS 계정, IAM 사용자 `tastile-terraform`(`lightsail:*`만), `aws configure --profile tastile`
2. SSH 키 `~/.ssh/tastile` (공개키만 서버에 등록된다)
3. `cp terraform.tfvars.example terraform.tfvars` 후 `operator_cidr`에 내 IP를 넣는다 (`curl -s https://checkip.amazonaws.com`)

## 명령
```bash
cd infra/terraform
terraform init
terraform test                 # AWS 없이 규칙 확인 (mock provider)
terraform plan -out tfplan     # 만들 것 확인
terraform apply tfplan         # 서버 생성. 이때부터 과금
terraform output static_ip
```

WARNING: `terraform destroy`는 서버, 고정 IP, **자동 스냅샷까지** 지운다(Lightsail은 인스턴스를 지우면 자동 스냅샷도 지운다). 디스크의 DB도 함께 사라진다. 지우기 전에 콘솔에서 자동 스냅샷을 수동 스냅샷으로 복사하고 맥의 `pg_dump` 사본을 확인한다.

NOTE: 상태 파일(`terraform.tfstate`)은 이 폴더에만 있다. 지우면 Terraform이 서버를 모르게 된다. 커밋하지 않는다.

- 메모리가 모자라면 `bundle_id = "medium_3_0"`(4GB, US$24)로 바꾼다.
- 집 IP가 바뀌면 `operator_cidr`를 고치고 `plan`/`apply`한다. 방화벽만 바뀐다.
