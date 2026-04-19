output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_id" {
  value = aws_subnet.public.id
}

output "nodes_sg_id" {
  value = aws_security_group.nodes.id
}
