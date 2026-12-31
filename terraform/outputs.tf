output "instance_ids" {
  value = { for k, v in aws_instance.server : k => v.id }
}

output "private_ips" {
  value = { for k, v in aws_instance.server : k => v.private_ip }
}

output "webhook_url" {
  value = "http://${aws_eip.public["ci"].public_ip}:8080/github-webhook/"
}

output "app_url" {
  value = "http://${aws_eip.public["k8s"].public_ip}:30080/"
}
