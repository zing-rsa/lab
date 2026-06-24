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

# Consumed by compute (CP node ssh_keys, by id) and cluster (autoscaled-node cloud-init,
# by public key) so the admin keys are registered once here and propagated downstream.
output "ssh_key_ids" {
  value = [for k in hcloud_ssh_key.admin : k.id]
}

output "ssh_public_keys" {
  value = [for k in hcloud_ssh_key.admin : k.public_key]
}
