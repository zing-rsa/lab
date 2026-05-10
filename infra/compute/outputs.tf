output "server_public_ip" {
  value = aws_instance.server.public_ip
}

output "server_private_ip" {
  value = aws_instance.server.private_ip
}

output "asg_name" {
  value = aws_autoscaling_group.agents.name
}
