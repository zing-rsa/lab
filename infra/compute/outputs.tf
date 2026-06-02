output "server_public_ip" {
  value = aws_instance.server.public_ip
}

output "server_private_ip" {
  value = aws_instance.server.private_ip
}

output "asg_name" {
  value = aws_autoscaling_group.agents.name
}

output "k8s_api_fqdn" {
  value = aws_route53_record.k8s_api.fqdn
}
