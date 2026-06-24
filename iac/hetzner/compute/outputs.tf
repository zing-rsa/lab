output "control_plane_ips" {
  value = local.control_plane_ips
}

output "first_server_ip" {
  value = local.first_cp_ip
}

output "k3s_version" {
  value = var.k3s_version
}

# Consumed by the cluster stack's cluster-autoscaler (via terraform_remote_state) so
# autoscaled agents can join with the same token. Sensitive: kept out of plan output.
output "k3s_token" {
  value     = random_password.k3s_token.result
  sensitive = true
}
