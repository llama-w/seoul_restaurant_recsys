output "static_ip" {
  description = "고정 공인 IP. DuckDNS 화면의 tastile 에 이 값을 넣는다"
  value       = aws_lightsail_static_ip.this.ip_address
}

output "ssh_command" {
  description = "서버 접속 명령 (terraform output -raw ssh_command)"
  sensitive   = true
  value       = "ssh -i ~/.ssh/tastile -p ${var.ssh_port} deploy@${aws_lightsail_static_ip.this.ip_address}"
}
