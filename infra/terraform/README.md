# 운영 서버 (Lightsail) Terraform

스펙: [infra-deploy-vm.md](../../spec/features/infra-deploy-vm.md) "Terraform" 절, 태스크 T3.

만드는 것: 서울 2GB 서버 1대(자동 스냅샷, 한국 03:00), 고정 IP, 방화벽(SSH 5822는 운영자 IP만, 80·443은 모두. 22는 닫는다), 공개키.
DNS는 DuckDNS 화면에서 `tastile`에 고정 IP를 한 번 넣는다(D2).

## 준비 (한 번)
1. AWS 계정, IAM 사용자 `tastile-terraform`(`lightsail:*`만), `aws configure --profile tastile`
2. SSH 키 `~/.ssh/tastile` (공개키만 서버에 등록된다)
3. `cp terraform.tfvars.example terraform.tfvars` 후 `operator_cidr`에 내 IP를 넣는다 (`curl -s https://checkip.amazonaws.com`)
   - 파일 대신 환경변수로 넣어도 된다: `export TF_VAR_operator_cidr="$(curl -s https://checkip.amazonaws.com)/32"`
   - `operator_cidr`는 `sensitive`라서 plan/apply 출력에 찍히지 않는다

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

NOTE: 상태 파일(`terraform.tfstate`)은 이 폴더에만 있다. 지우면 Terraform이 서버를 모르게 된다. 커밋하지 않는다. `apply` 뒤에는 저장소 밖의 비밀값 폴더에 한 벌 복사해 둔다.

## git에 올리는 것과 올리지 않는 것
| 올린다 | 올리지 않는다 (`.gitignore`) |
|---|---|
| `*.tf`, `.terraform.lock.hcl`, `tests/`, `terraform.tfvars.example`, 이 README | `terraform.tfvars`(집 IP), `*.tfstate*`(서버 상태), `tfplan`, `.terraform/`, `*override.tf`, `crash*.log` |

- AWS 키는 저장소에 두지 않는다. `~/.aws/credentials`의 `tastile` 프로필만 쓴다.
- 커밋과 PR마다 gitleaks가 비밀값을 검사한다 (`.github/workflows/secret-scan.yml`, 설정 `.gitleaks.toml`). 로컬에서는 `gitleaks git --config .gitleaks.toml .`로 같은 검사를 한다.

- 메모리가 모자라면 `bundle_id = "medium_3_0"`(4GB, US$24)로 바꾼다.
- 집 IP가 바뀌면 `operator_cidr`를 고치고 `plan`/`apply`한다. 방화벽만 바뀐다.

## SSH 포트 바꾸기

WARNING: 순서를 지키지 않으면 서버에 들어가지 못한다. 방화벽보다 sshd 를 먼저 바꾼다.

1. 서버의 sshd 가 지금 포트와 새 포트를 함께 듣게 한다 (Ubuntu 24.04 는 `ssh.socket` 이 포트를 연다).
   CAUTION: 기본 `ssh.socket` 은 `BindIPv6Only=ipv6-only` 다. 포트 번호만 쓰면(`ListenStream=5822`) IPv6 로만 열려 IPv4 접속이 거절된다. 2026-12-27 이 실수로 서버에 못 들어갔다. 주소를 IPv4·IPv6 둘 다 적는다.
   ```bash
   sudo mkdir -p /etc/systemd/system/ssh.socket.d
   printf '[Socket]\nListenStream=\nListenStream=0.0.0.0:<지금 포트>\nListenStream=[::]:<지금 포트>\nListenStream=0.0.0.0:<새 포트>\nListenStream=[::]:<새 포트>\n' | sudo tee /etc/systemd/system/ssh.socket.d/listen.conf
   sudo systemctl daemon-reload && sudo systemctl restart ssh.socket
   ```
2. 방화벽에 새 포트를 임시로 연다: `aws lightsail open-instance-public-ports --profile tastile --instance-name tastile-prod --port-info fromPort=<새 포트>,toPort=<새 포트>,protocol=tcp,cidrs=<운영자 IP>/32`
3. 새 포트로 접속되는지 확인한다: `ssh -i ~/.ssh/tastile -p <새 포트> deploy@<고정 IP>`
4. `variables.tf` 의 `ssh_port` 기본값(또는 `terraform.tfvars`)을 새 포트로 바꾸고 `terraform apply` 한다. 방화벽은 새 포트만 남는다.
5. 1번의 `listen.conf` 에서 지금 포트 두 줄을 지우고 다시 `daemon-reload`, `restart ssh.socket` 한다. 새 포트로 다시 접속해 확인한다.
