output "network_id" {
  value = hcloud_network.main.id
}

output "subnet_ip_range" {
  value = hcloud_network_subnet.main.ip_range
}

output "bastion_public_ipv4" {
  value = hcloud_server.bastion.ipv4_address
}

output "bastion_private_ip" {
  value = var.bastion_private_ip
}
