resource "hcloud_network" "main" {
  name     = var.project
  ip_range = var.network_cidr

  labels = {
    project = var.project
  }
}

resource "hcloud_network_subnet" "main" {
  network_id   = hcloud_network.main.id
  type         = "cloud"
  network_zone = var.network_zone
  ip_range     = var.subnet_cidr
}

# Default route for the whole network -> bastion private IP.
# Private-only nodes use this for all internet egress (NAT via the bastion).
resource "hcloud_network_route" "egress" {
  network_id  = hcloud_network.main.id
  destination = "0.0.0.0/0"
  gateway     = var.bastion_private_ip
}
