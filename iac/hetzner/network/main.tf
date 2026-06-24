provider "hcloud" {
  token = var.lab_hcloud_token
}

#region NETWORK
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

#endregion

#region BASTION

# Admin SSH keys, one per entry in var.ssh_keys (single source of truth). Consumed by
# compute (CP node ssh_keys) and cluster (autoscaled-node cloud-init) via remote state.
resource "hcloud_ssh_key" "admin" {
  for_each   = var.ssh_keys
  name       = "${var.project}-${each.key}-admin"
  public_key = each.value
}

# Hetzner Cloud Firewalls only govern public traffic. Private network traffic
# (nodes -> bastion) is unaffected, so the nodes still reach the NAT gateway.
resource "hcloud_firewall" "bastion" {
  name = "${var.project}-bastion"

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = [var.home_ip]
  }

  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = [var.home_ip]
  }

  labels = {
    project = var.project
  }
}

resource "hcloud_server" "bastion" {
  name        = "${var.project}-bastion"
  server_type = var.bastion_server_type
  image       = var.bastion_image
  location    = var.location

  ssh_keys     = [for k in hcloud_ssh_key.admin : k.id]
  firewall_ids = [hcloud_firewall.bastion.id]
  user_data    = file("${path.module}/cloud-init/bastion.yaml")

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.main.id
    ip         = var.bastion_private_ip
  }

  labels = {
    project = var.project
    role    = "bastion"
  }

  # The private NIC must exist before cloud-init configures NAT on it.
  depends_on = [hcloud_network_subnet.main]
}

#endregion
