# Private network created in the network step (infra/hetzner/network).
data "hcloud_network" "main" {
  name = var.project
}

# SSH keys registered in the network step; installed on nodes for debug access
# (reached via `ssh -J root@<bastion> root@<node-private-ip>`).
data "hcloud_ssh_key" "admin" {
  for_each = toset(var.ssh_key_names)
  name     = each.value
}
